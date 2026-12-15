# Sync and the NewsReader integration

Guide: how sync works, and why News Hub has no reader screen of its own.

News Hub is the sync backend. The published **NewsReader** plugin
(`newsreader.koplugin`, `NewsScreen` list + `ReaderUI:showReader`) stays
the reader. News Hub does not build a second reader widget.

Flow:

1. Sources load from the plugin's own `news-hub/feeds.opml` under the
   KOReader data dir. No other plugin's files are read.
2. **Sync** button in the NewsReader top bar loads News Hub
   (`plugins/news-hub.koplugin/main.lua`), instantiates it, and calls
   `sync(news_dir)`.
3. Sync fetches every source (RSS/Atom, up to 20 articles per feed),
   skips dead sources, merges into the persistent cache
   (`<data>/news-hub/cache.lua`) deduplicated by `url`/`link`/`id`/`title`,
   and flushes the offline queue pending in that cache file.
4. Each newly added article is exported as an EPUB with the existing
   `buildEPUB` to `<news_dir>/<Source>/<Title>.epub` — the exact layout
   NewsReader scans (`news_dir` defaults to `<data>/news/`).
5. NewsReader refreshes its list. Tapping an article opens it in the
   KOReader Reader through NewsReader's existing `openArticle`.
6. Re-sync adds zero duplicates and exports zero new EPUBs.

Notes:

- Exported EPUBs carry the feed `content_html` (full `content:encoded`
  when the feed provides it, otherwise the summary/description).
- Issue #12 scope ends at sync + export. Add-source wizard (#5), view
  modes (#6), minutes-to-read (#7), full-height (#8), config (#9),
  filter modal (#10), and burger modal (#11) remain separate issues.
