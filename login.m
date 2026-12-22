// Shows the VPN's SSO page in a WebKit window and prints the resulting VPN
// session for `openconnect --cookie-on-stdin`. Passwords and 2FA codes go only
// to the sign-in page. Only the username is remembered, in
// ~/.local/share/anyconnect-browser/username (delete that file to forget it); the web
// session itself is ephemeral.
// Usage: anyconnect-browser-login VPN_HOST GROUP LOGIN_HOST USERNAME_FIELD NAME
// GROUP and LOGIN_HOST may be empty: server default, and no remembered username.
#import <Cocoa/Cocoa.h>
#import <WebKit/WebKit.h>
#include <openconnect.h>
#include <stdarg.h>

static struct openconnect_info *vpn;
static const char *group;
static dispatch_semaphore_t done;
static int ssoResult = 1; // non-zero means cancelled
static BOOL ssoFinished = NO;
static int formsSeen = 0;

// The username script runs only on this host and touches only its username field.
static NSString *loginHost, *usernameField, *vpnName;
static NSString *const usernameJS = @"(() => {"
    "const [host, selector, saved] = %@;"
    "if (location.hostname !== host) return;"
    "const field = document.querySelector(selector);"
    "if (!field) return;"
    "const post = m => webkit.messageHandlers.username.postMessage(m);"
    "const send = () => post({name: field.value});"
    "if (!field.value && saved) { field.value = saved; post({filled: true});"
    "  document.querySelector('input[type=password]')?.focus(); }"
    "field.addEventListener('input', send); field.addEventListener('change', send);"
    "addEventListener('pagehide', send); send();"
    "})()";
static NSString *usernamePath(void) {
    return [@(getenv("HOME") ?: "") stringByAppendingPathComponent:@".local/share/anyconnect-browser/username"];
}
static NSString *savedUsername(void) {
    NSString *s = [NSString stringWithContentsOfFile:usernamePath() encoding:NSUTF8StringEncoding error:nil];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"";
}

@interface Login : NSObject <NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver, WKScriptMessageHandler>
@property NSWindow *window;
@property WKWebView *web;
@property NSString *username;
@end

@implementation Login
- (void)open:(NSString *)uri {
    WKWebViewConfiguration *c = [WKWebViewConfiguration new];
    c.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
    NSString *json = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:@[loginHost, usernameField, savedUsername()] options:0 error:nil]
                                           encoding:NSUTF8StringEncoding];
    WKContentWorld *world = WKContentWorld.defaultClientWorld; // isolated from the page's own scripts
    [c.userContentController addScriptMessageHandler:self contentWorld:world name:@"username"];
    [c.userContentController addUserScript:[[WKUserScript alloc]
        initWithSource:[NSString stringWithFormat:usernameJS, json]
        injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES inContentWorld:world]];
    self.web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 560, 720) configuration:c];
    self.web.navigationDelegate = self;
    self.web.UIDelegate = self;
    [c.websiteDataStore.httpCookieStore addObserver:self];
    self.window = [[NSWindow alloc] initWithContentRect:self.web.frame
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
        backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed = NO;
    self.window.delegate = self;
    self.window.contentView = self.web;
    self.window.title = [vpnName stringByAppendingString:@" sign-in"];
    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:uri]]];
}
- (void)userContentController:(WKUserContentController *)u didReceiveScriptMessage:(WKScriptMessage *)m {
    if (![m.frameInfo.securityOrigin.host isEqualToString:loginHost] || ![m.body isKindOfClass:NSDictionary.class]) return;
    if (m.body[@"filled"]) fprintf(stderr, "Filled in your saved username\n");
    NSString *name = m.body[@"name"];
    if ([name isKindOfClass:NSString.class] && name.length && name.length < 255) self.username = name;
}
// Called only after a successful sign-in, so typos are not remembered.
- (void)saveUsername {
    if (!self.username || [self.username isEqualToString:savedUsername()]) return;
    BOOL ok = [NSFileManager.defaultManager createFileAtPath:usernamePath()
        contents:[self.username dataUsingEncoding:NSUTF8StringEncoding] attributes:@{NSFilePosixPermissions: @0600}];
    fprintf(stderr, ok ? "Saved your username for next time\n" : "Could not save your username\n");
}
- (void)finish:(int)result {
    if (ssoFinished) return;
    if (result == 0) [self saveUsername];
    ssoFinished = YES;
    ssoResult = result;
    [self.window orderOut:nil];
    dispatch_semaphore_signal(done);
}
- (void)check {
    if (ssoFinished) return;
    [self.web.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *all) {
        NSURL *url = self.web.URL;
        if (ssoFinished || !url) return;
        const char **cookies = calloc(all.count * 2 + 1, sizeof(char *));
        const char *headers[] = { NULL };
        size_t n = 0;
        for (NSHTTPCookie *k in all) {
            NSString *domain = [k.domain hasPrefix:@"."] ? [k.domain substringFromIndex:1] : k.domain;
            if (![url.host isEqualToString:domain] && ![url.host hasSuffix:[@"." stringByAppendingString:domain]]) continue;
            cookies[n++] = k.name.UTF8String;
            cookies[n++] = k.value.UTF8String;
        }
        struct oc_webview_result r = { url.absoluteString.UTF8String, cookies, headers };
        int rc = openconnect_webview_load_changed(vpn, &r);
        free(cookies);
        if (rc == 0) [self finish:0];
    }];
}
- (void)webView:(WKWebView *)w didFinishNavigation:(WKNavigation *)n {
    self.window.title = [NSString stringWithFormat:@"%@ sign-in – %@", vpnName, w.URL.host];
    fprintf(stderr, "Sign-in page: %s\n", w.URL.host.UTF8String);
    [self check];
}
- (void)webView:(WKWebView *)w didFailProvisionalNavigation:(WKNavigation *)n withError:(NSError *)e {
    if (e.code != NSURLErrorCancelled) fprintf(stderr, "Page failed to load: %s\n", e.localizedDescription.UTF8String);
}
- (void)cookiesDidChangeInCookieStore:(WKHTTPCookieStore *)s { [self check]; }
// Open pop-ups in the same window.
- (WKWebView *)webView:(WKWebView *)w createWebViewWithConfiguration:(WKWebViewConfiguration *)c
   forNavigationAction:(WKNavigationAction *)a windowFeatures:(WKWindowFeatures *)f {
    [w loadRequest:a.request];
    return nil;
}
- (void)windowWillClose:(NSNotification *)n { [self finish:1]; }
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)a { exit(1); }
@end

static Login *login;

static int openWebview(struct openconnect_info *v, const char *uri, void *priv) {
    NSString *s = @(uri);
    dispatch_async(dispatch_get_main_queue(), ^{ [login open:s]; });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    return ssoResult;
}
// Only called when normal certificate validation has failed: always refuse.
static int badCert(void *p, const char *reason) {
    fprintf(stderr, "Refusing VPN server certificate: %s\n", reason);
    return -1;
}
static int ignoreConfig(void *p, const char *buf, int len) { return 0; }
static void progress(void *p, int level, const char *fmt, ...) {
    if (level > PRG_ERR) return;
    va_list a; va_start(a, fmt); vfprintf(stderr, fmt, a); va_end(a);
}
static int authForm(void *p, struct oc_auth_form *form) {
    if (form->error && *form->error) fprintf(stderr, "Server: %s\n", form->error);
    if (++formsSeen > 6) return OC_FORM_RESULT_ERR;
    struct oc_form_opt_select *g = form->authgroup_opt;
    if (g && *group) {
        int i;
        for (i = 0; i < g->nr_choices; i++)
            if (!strcmp(g->choices[i]->name, group) || !strcmp(g->choices[i]->label, group)) break;
        if (i == g->nr_choices) { fprintf(stderr, "VPN group '%s' not offered\n", group); return OC_FORM_RESULT_ERR; }
        openconnect_set_option_value(&g->form, g->choices[i]->name);
        if (i != form->authgroup_selection) return OC_FORM_RESULT_NEWGROUP;
    }
    for (struct oc_form_opt *o = form->opts; o; o = o->next)
        if (!(o->flags & OC_FORM_OPT_IGNORE) && (o->type == OC_FORM_OPT_TEXT || o->type == OC_FORM_OPT_PASSWORD)) {
            fprintf(stderr, "Server asked for '%s' instead of browser sign-in; unsupported\n", o->label ?: o->name);
            return OC_FORM_RESULT_ERR;
        }
    return OC_FORM_RESULT_OK;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 6) { fprintf(stderr, "usage: %s VPN_HOST GROUP LOGIN_HOST USERNAME_FIELD NAME\n", argv[0]); return 2; }
        group = argv[2];
        loginHost = @(argv[3]); usernameField = @(argv[4]); vpnName = @(argv[5]);
        done = dispatch_semaphore_create(0);
        openconnect_init_ssl();
        vpn = openconnect_vpninfo_new("AnyConnect-compatible OpenConnect VPN Agent", badCert, ignoreConfig, authForm, progress, NULL);
        openconnect_set_webview_callback(vpn, openWebview);
        if (openconnect_parse_url(vpn, argv[1])) return 2;

        [NSApplication sharedApplication];
        NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
        login = [Login new];
        NSApp.delegate = login;
        NSMenu *bar = [NSMenu new], *app = [NSMenu new], *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
        [app addItemWithTitle:@"Quit" action:@selector(terminate:) keyEquivalent:@"q"];
        [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
        [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
        [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
        [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
        for (NSMenu *m in @[app, edit]) { NSMenuItem *i = [NSMenuItem new]; i.submenu = m; [bar addItem:i]; }
        NSApp.mainMenu = bar;

        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            int rc = openconnect_obtain_cookie(vpn);
            if (rc) { fprintf(stderr, rc > 0 ? "Sign-in cancelled\n" : "Sign-in failed\n"); exit(1); }
            printf("COOKIE=%s\nCONNECT_URL=%s\nFINGERPRINT=%s\nRESOLVE=%s:%s\n",
                   openconnect_get_cookie(vpn), openconnect_get_connect_url(vpn),
                   openconnect_get_peer_cert_hash(vpn), openconnect_get_dnsname(vpn), openconnect_get_hostname(vpn));
            fflush(stdout);
            exit(0);
        });
        [NSApp run];
    }
}
