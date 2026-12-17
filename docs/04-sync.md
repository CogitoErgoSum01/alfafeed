# Sync inside AlfaFeed

Guide: how sync works inside the single `alfafeed.koplugin` plugin.
The list UI lives in `main.lua`; the sync backend is the `sync.lua`
module in the same plugin folder.

Flow:

1. Sources load from the plugin's own `feeds.opml` under
   `<data>/alfafeed/` in the KOReader data dir.
2. The **Sync** button in the AlfaFeed list loads `sync.lua` from the
   plugin folder (`plugins/alfafeed.koplugin/sync.lua` as fallback),
   instantiates `AlfaFeedSync`, and calls `sync(news_dir)`.
3. Sync fetches every source (RSS/Atom, up to 20 articles per feed),
   skips dead sources, merges into the persistent cache
   (`<data>/alfafeed/cache.lua`) deduplicated by
   `url`/`link`/`id`/`title`, and flushes
   the offline queue pending in that cache file.
4. Each newly added article is exported as an EPUB with `buildEPUB`
   to `<news_dir>/<Source>/<Title>.epub` — the exact layout the
   AlfaFeed list scans (`news_dir` defaults to
   `<data>/alfafeed_downloads/`).
5. AlfaFeed refreshes its list. Tapping an article opens it in the
   KOReader Reader through AlfaFeed's `openArticle`.
6. Re-sync adds zero duplicates and exports zero new EPUBs.

Notes:

- Exported EPUBs carry the feed `content_html` (full `content:encoded`
  when the feed provides it, otherwise the summary/description).
- Per-source edits made in the Feed Manager edit modal persist as
  overrides in `<data>/alfafeed/sources.lua`, keyed by the source's
  OPML URL, with fields `name`, `url`, `enabled` and `fetch_images`.
  The OPML file itself is never rewritten, so hand-edits there keep
  working. An override whose key has no OPML entry is a source added
  in the Feed Manager and loads as a regular source; adding a URL
  that already exists is rejected. Hand-editing an OPML URL leaves
  its old override loading as a separate added source; remove that
  record from `sources.lua` if unwanted.
- Sync skips sources with `enabled` off entirely. For enabled
  sources with `fetch_images` on, sync calls
  `fetch_source_images(source, articles)` in `sync.lua`; that seam
  is currently a no-op and the image pipeline (#47) fills it in.
  With `fetch_images` off the seam is not called for that source.
- Modal saves validate first: name must be non-empty and URL must
  be `http://` or `https://`. Invalid input shows an error and
  stores nothing, so the previous configuration stays in effect.
