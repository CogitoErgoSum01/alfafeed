# AlfaFeed

> KOReader plugin — fast RSS reader with fetch, article cards, and reading-time.

## The Problem and Solution

Problem: reading feeds on e-ink means juggling apps, send-to-Kindle workarounds, and truncated summaries.
Solution: a KOReader plugin that fetches RSS directly, caches articles offline, and presents them in a clean, full-height reader.

References:
- KOReader plugin development (structure, `_meta.lua`, WidgetContainer): https://github.com/koreader/koreader/blob/master/frontend/plugin/README.md
- KOReader plugins registry (patterns to follow): https://github.com/koreader/koreader/wiki/Plugins

## Target

KOReader users who read RSS daily on e-ink (Kindle, Kobo, desktop).

## Scope

In: RSS fetch (OPML), offline cache, thumbnail cards, article reader with font/size/spacing, view modes, minutes-to-read, full-height layout, settings.
Out: cloud sync, scraping beyond RSS, production feed credentials (via `.env`).

## Quickstart

1. Copy `news-hub.koplugin/` into your KOReader plugins folder (see `docs/03-dev-setup.md`).
2. Copy `.env.example` to `.env`, fill feed values (never commit).
3. Restart KOReader, open **AlfaFeed**, tap **Sync** in its top bar.
4. Synced articles land in the NewsReader list; tap a card and read.

## Troubleshooting

Plugin does not show: verify the folder ends in `.koplugin` and sits directly under KOReader's plugins folder, then restart KOReader.
Empty list: check feed URLs in `news-hub/feeds.opml` under the KOReader data dir or `.env` and network, then fetch again.
Bad formatting: file an issue with the feed URL and expected vs actual rendering.

## Layout

`alfafeed.koplugin/` Lua plugin (reader + sync), `spec/` busted specs, `docs/` guides, `.github/` CI.
Full spec: `docs/01-overview.md`, source contract: `docs/02-sources-contract.md`, setup: `docs/03-dev-setup.md`.

## Releases

Channels (also visible in Storefront's Versions tab):

- **Stable** (`v0.1.0` style) — full GitHub release with the Latest badge. Published only when smoke-clean.
- **Beta** (`v0.1.0-beta.1` style) — GitHub prerelease, for wider testing before stable.
- **Nightly** — rolling prerelease rebuilt from `main` on every push; assets are always the newest build, version stamped `0.0.0-nightly.YYYYMMDD` inside the zips. Testers only.

Until 1.0 every release is pre-stable by definition. Each plugin's `_meta.lua` version matches its release channel.
