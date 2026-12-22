# anyconnect-browser

Runs a Cisco AnyConnect (Cisco Secure Client) VPN for one separate Brave window on macOS. It was written for Maastricht University (UM), but the organisation's details are all in `.env`. Everything else stays on your normal connection, and no root access is needed.

OpenConnect connects to the VPN, ocproxy offers it as a local SOCKS proxy, and a Brave with its own profile uses that proxy. Logins that need a browser and 2FA happen in a small sign-in window (`login.m`).

It works with servers that use a browser-based (SAML) login in an embedded window. Servers that ask for a password directly, use an external browser, or require a device check are not supported. Only UM's server has been tested.

Check that your organisation allows third-party VPN clients.

## Set up

Needs Brave, the Xcode command line tools and Homebrew.

```sh
brew install openconnect ocproxy
cp .env.example .env    # then edit .env
ln -s "$PWD/anyconnect-browser" ~/.local/bin/anyconnect-browser
```

## Use

Run `anyconnect-browser`, then sign in. Quit that Brave with Cmd-Q, or press Ctrl-C, to disconnect. If the VPN is already up, `anyconnect-browser` just opens Brave on it.

Settings are described in `.env.example`. Variables set in the environment take priority, for example `VPN_GROUP=06-AssignedStudents anyconnect-browser`.

If tabs start crashing, Brave has probably updated itself while running: quit it and run `anyconnect-browser` again.

## What is stored

In `~/.local/share/anyconnect-browser`, outside this repository:

- `username`: your username, saved after a successful sign-in. Delete the file to forget it.
- `brave-profile`: the separate Brave profile.
- `last.log`: the latest connection log.
- `anyconnect-browser-login`: the compiled sign-in window.

Passwords and 2FA codes are never stored. While connected, other programs on this Mac can also use the proxy.
