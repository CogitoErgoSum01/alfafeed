# koreader-daily-digest

> NOTE: This plugin still on early development phase and is not ready to use yet.

KOReader plugin that builds a daily digest: pulls N articles (3 by default) from configured sources, converts them into a well-formatted EPUB, and lets the reader pick one issue per day like a newspaper.

## The Problem and Solution

Problem: keeping up with feeds on an e-ink reader means juggling RSS apps, send-to-Kindle workarounds, and badly formatted articles.
Solution: a KOReader plugin with a source contract plus an add-source wizard.
References:

- KOReader plugin development (structure, `_meta.lua`, WidgetContainer): https://github.com/koreader/koreader/blob/master/frontend/plugin/README.md
 - KOReader plugins registry (patterns to follow): https://github.com/koreader/koreader/wiki/Plugins
 - Wallabag/omnivore-style readable-article extraction (alternative approach): https://github.com/wallabag/wallabag

## Target

KOReader users who read feeds daily on e-ink

## Scope

In: source contract , add-source wizard skeleton, N=3 default digest, EPUB build, on-device picker, luacheck gate.
Out: scraping sources (later phase), cloud sync, production feed credentials.

## Quickstart

1. Copy `dailydigest.koplugin/` into your KOReader plugins folder (see `docs/03-dev-setup.md`).
2. Copy `.env.example` to `.env`, fill feed values (never commit).
3. Restart KOReader, open the plugin, run the daily digest.
4. Pick one of the N issues and read it.

## Troubleshooting

Plugin does not show: verify the folder ends in `.koplugin` and sits directly under KOReader's plugins folder, then restart KOReader.
Empty digest: check source URLs in `.env` and network access, then rerun.
Bad EPUB formatting: note which converter path produced it (see `docs/02-sources-contract.md`) and file an issue with the source URL.

## Layout

`dailydigest.koplugin/` Lua plugin, `spec/` busted specs, `docs/` guides, `.github/` CI.
Full spec: `docs/01-overview.md`, source contract: `docs/02-sources-contract.md`, setup: `docs/03-dev-setup.md`.
