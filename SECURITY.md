# Security

## Supported versions

Latest stable release and current `main` (nightly). Older releases do not receive backported fixes.

## Reporting a vulnerability

Do not open a public issue. Report privately via [GitHub private vulnerability reporting](https://github.com/bytesofjose/alfafeed/security/advisories/new), or email the maintainer at josegarcia.dev@gmail.com as fallback.

Include the affected commit or release tag, reproduction steps, and the impact (what an attacker could read or change). Expect a first reply within 7 days. Please do not disclose details publicly until a fix ships or we agree a date; reporters are credited in release notes on request.

## Secrets handling

No real feed credentials, API keys, or personal reading data in issues, PRs, or logs. `.env` is git-ignored; CI uses placeholder values only.
