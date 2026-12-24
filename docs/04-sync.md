# Sync inside AlfaFeed

Guide: how sync works inside the single `alfafeed.koplugin` plugin.
The plugin entry is `main.lua` (lifecycle, settings, navigation) with
screens in `screens/`, widgets in `ui/` and data assembly in `core/`;
the sync backend entry is `sync.lua` (orchestration) with submodules in
`sync/` (`parser`, `images`, `greader`, `epub`, `store`, `sources`,
`readstate`, `identity`). See `docs/07-module-layout.md` for the map.

Flow:

1. Sources load from the plugin's own `feeds.opml` under
   `<data>/alfafeed/` in the KOReader data dir.
2. The **Sync** button in the AlfaFeed list loads `sync.lua` from the
   plugin folder (`plugins/alfafeed.koplugin/sync.lua` as fallback),
   instantiates `AlfaFeedSync`, and calls `sync(news_dir)`.
3. Sync fetches every source (RSS/Atom or account), skips dead sources,
   and merges up to the configured number of new articles per feed (20 by
   default) into the persistent cache
   (`<data>/alfafeed/cache.lua`) deduplicated by
   `url`/`link`/`id`/`title`, and flushes
   the offline queue pending in that cache file.
4. Each newly added article is exported as an EPUB with `buildEPUB`
   to `<news_dir>/<Source>/<Title>.epub` — the exact layout the
   AlfaFeed list scans (`news_dir` defaults to
   `<data>/alfafeed_downloads/`).
5. AlfaFeed refreshes its list. Tapping an article opens it in the
   KOReader Reader through AlfaFeed's `openArticle`.
6. Re-sync skips cached duplicates and can pick up additional articles from
   the same feed response until all have been stored, subject to retention limits.
   Articles evicted by retention are remembered in a bounded dedup history
   persisted beside the cache, so a stable feed settles instead of re-importing
   evicted articles. Retention file deletions are deferred until export and
   cache save complete, so cancel + Rollback keeps previously downloaded books.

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
  sources with `fetch_images` on, sync downloads article images
  (`fetch_source_images` in `sync/images.lua`): remote images are fetched,
  validated (JPEG/PNG/GIF/WebP, 2MB cap), embedded in the EPUB, and
  chapter references rewritten to the embedded files, so articles
  render offline. Images that fail to fetch are dropped from the
  chapter and counted in the sync result (`images_failed`, shown in
  the sync confirmation when above zero). With `fetch_images` off
  no images are downloaded and remote image references are stripped
  from   the chapter instead of rendering as broken placeholders.
- Sync runs stages (fetch per source, images per article, EPUB
  build per article) with live progress text and a tap-to-cancel
  prompt (see #89). Cancelling asks whether to keep the articles
  downloaded so far (remaining articles are built and the cache
  saved) or roll back (EPUBs built by this run are deleted, temp
  images cleaned, cache file left as it was before the sync).
  On Keep, missing article images are fetched first for the kept
  set (`fetch_kept_images` in `sync/images.lua`, sources with
  `fetch_images` on only), so kept EPUBs embed images exactly like
  completed-sync EPUBs. EPUB body HTML is escaped for stray
  ampersands and less-than signs that do not form entities or tags
  before export, so summary-derived text renders as text instead
  of invalid markup in both paths. Summaries that themselves
  contain markup are not rendered as a text paragraph, so feeds
  with HTML descriptions do not show escaped tags at the top of
  the article.
- Modal saves validate first: name must be non-empty and URL must
  be `http://` or `https://`. Invalid input shows an error and
  stores nothing, so the previous configuration stays in effect.
- Clean cache (Settings > Storage) purges cached articles, cache
  keys and the offline queue, deletes exported EPUBs under the news
  folder, and removes source folders left empty, persisting the
  empty cache so the next sync re-fetches everything. Feed
  configuration (`sources.lua`, `feeds.opml`) is untouched.
- Feeds usage (Settings > Storage) walks the news folder each time
  it opens and lists every source folder with its article count
  and size on disk, largest first, plus a root row for loose
  files. The total sits in the footer left corner; per-source rows
  sum to it. `cache.lua` is not listed (Clean cache owns it). The
  screen has no sync/search/settings or funnel buttons, only back
  and close buttons. Every configured feed is listed, even at
  zero: cleaning a source keeps its row at "0 articles · 0 B"
  until the feed itself is deleted. Tapping a source opens a
  "Clean data from {feed}?" confirmation modal listing exactly
  what will be deleted (EPUB files with embedded images, sidecar
  folders, other files, and cached/queued entries for the source),
  one icon-prefixed line per data set; confirming deletes only
  that source and refreshes the list. Clean cache remains the
  whole-library purge.
- List building is lazy (#43): collectors scan filenames and mtimes
  only; snippets and covers are extracted when a row is rendered
  (blog view also extracts covers) and memoized on the item, and
  search extracts snippets on demand. The end-of-article dialog
  resolves previous/next with a single paths-only scan instead of
  two full collections. Desktop baseline (120 synthetic EPUBs,
  warm cache): full extraction for every article took ~0.03-0.05 s of
  archive work; the lazy scan plus first page took ~0.002 s.

## Logging

Sync and account operations log through KOReader's `logger` module
into the KOReader crash log; there is no plugin log file. Lines are
loaded with a nil guard, so sync behaves identically when the logger
module is unavailable. Levels in use:

- `dbg`: per-feed start, fetch byte count, parse count, per-feed
  fetched/stored/dropped counts, per-source image counts, server
  request method+path, account fetch item count, source saves,
  article opens. Suppressed unless KOReader debug logging is on.
- `info`: final sync totals, read-state sync counts, OPML import
  counts, clean cache counts, server connection result.
- `warn`: feed failures (name + error/code), server request
  failures (path + error), read-state pull/send failures, image
  fetch failures, failed server connection test.
- `err`: EPUB export failures, with the article path.

Log lines carry names, paths, counts and codes only. Passwords,
tokens, auth headers, article content and search text are never
logged. When reporting a sync problem, attach the KOReader crash
log covering the sync run.
