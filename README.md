# um-vpn

Runs a Cisco AnyConnect (Cisco Secure Client) VPN for one separate Brave window on macOS. Everything else stays on your normal connection, and no root access is needed.

OpenConnect connects to the VPN, ocproxy offers it as a local SOCKS proxy, and a Brave with its own profile uses that proxy. Logins that need a browser and 2FA happen in a small sign-in window (`login.m`).

Check that your organisation allows third-party VPN clients.

## Set up

Needs Brave, the Xcode command line tools and Homebrew.

```sh
brew install openconnect ocproxy
cp .env.example .env    # then edit .env
ln -s "$PWD/um-vpn" ~/.local/bin/um-vpn
```

## Use

Run `um-vpn`, then sign in. Quit that Brave with Cmd-Q, or press Ctrl-C, to disconnect. If the VPN is already up, `um-vpn` just opens Brave on it.

Settings are described in `.env.example`. Variables set in the environment take priority, for example `UM_VPN_GROUP=06-AssignedStudents um-vpn`.

If tabs start crashing, Brave has probably updated itself while running: quit it and run `um-vpn` again.

## What is stored

In `~/.local/share/um-vpn`, outside this repository:

- `username`: your username, saved after a successful sign-in. Delete the file to forget it.
- `brave-profile`: the separate Brave profile.
- `last.log`: the latest connection log.
- `um-vpn-login`: the compiled sign-in window.

Passwords and 2FA codes are never stored. While connected, other programs on this Mac can also use the proxy.
