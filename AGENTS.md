# Instructions for agents

- Never commit personal data or credentials: usernames, emails, passwords, VPN cookies, assigned IP addresses, logs, or anything from `~/.local/share/anyconnect-browser`. Personal settings belong in `.env`, which is ignored; keep `.env.example` generic.
- Before each commit, read `git diff --cached` and check file contents, the commit message and branch name for personal data.
- Never print, log or store passwords, 2FA codes or the VPN session cookie. Refuse invalid server certificates.
- `.env` is parsed, not executed. Keep it that way.
