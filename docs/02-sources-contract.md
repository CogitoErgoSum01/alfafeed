# Sources contract

Every source provides: id, display name, fetch function returning article list, and per-article fields (title, url, author, published_at, content_html).

Article list items carry title, url, and optional summary. Fetch honors timeout and returns empty on failure so one dead source never blocks the digest.

## Add Feed form (basic)

The initial add-source form shows only what the user must touch or
frequently changes: Feed URL (required, validated), Name (auto-filled
from the fetched feed's `<title>` after validation, editable;
host-derived fallback when the probe fails), Category (from the
category map, empty means Uncategorized), Icon (auto-pulled from the
feed `<image>` else the site favicon, downloaded at save and shown in
the feeds list), and Enabled (on). A field whose default is auto or
off belongs in Advanced instead.

## Advanced per-feed settings (edit dialog)

Stored per source in the overrides record (`sources.lua`); records
written by older builds load with these defaults:

| Field | Default |
|---|---|
| Source type | URL (stored; only type today) |
| Content mode | Summary (feed content as-is) or Plain text (tags stripped) |
| Date preference | Published first (fallback updated), or updated first |
| Connection timeout | 30 s (feed fetch only) |
| Show title / author / date / image / description | On (EPUB body; title, description and image also gate list rows) |
| Report as broken if empty | On (3 consecutive empty fetches mark the source broken in the feeds list) |
| Max items to keep | 100 per source (cache retention, distinct from the per-fetch cap) |
| Articles per sync | 20 per source (fetch cap in both transports; cycle 5/10/20/50/100/200 in Advanced) |
| Keyword blacklist / whitelist | None (substring match on title, summary and content) |
| Tags | None (stored, shown in the editor) |

## Reading-time estimate

At export, each article's word count (tags, script and style stripped)
is stored in `wordcounts.lua` in the plugin data dir, keyed by EPUB
relpath. Each sync also backfills counts for cached articles exported
before this field existed. List and blog meta lines show `N min read`
(`ceil(words / 200)`, minimum 1) when a count is stored.

## Server account transport

A source fetches either directly (`transport = "direct"`, the default) or via the configured self-hosted server account (`transport = "account"`, Google Reader-compatible API). Account sources carry `server_id` (the server stream id, e.g. `feed/<feed-url>`) in the overrides record; exactly one transport per source, and records without these fields load as direct.

Account credentials (server URL, username, password) live in the plugin settings on device only. Account sync downloads unread-only items (read items excluded server-side) through the same store/image/export path as direct sources. Opening an account article queues its server id in `read_marks_pending` (persisted in the cache file, deduped) and flushes the queue immediately on the next tick; sync retries any marks still queued, and failure keeps them queued, so marks made offline still reach the server. Every article row shows an envelope icon badge in the list and blog views: an open envelope on gray when opened, a closed envelope on white while unopened. Opening an article through AlfaFeed records its path as opened in the plugin settings (`opened_articles`) and the badge flips to the open state on return to the list; the local opened record is set at open time, while the server read mark flushes as described above (immediately when online, otherwise at the next sync). Read state syncs separately from article sync: opening AlfaFeed while online, or Wi-Fi connecting while the list is open, automatically flushes queued read marks and imports server read ids (one reading-list `stream/items/ids` call with the read tag), recording matching downloaded articles as opened. Cached articles downloaded before server ids existed (direct OPML/URL fetches) are healed automatically when they belong to a feed on the configured server: a first pass matches reading-list contents by exact or normalized URL (scheme, host case, `www.`, trailing slash, fragment, and tracking parameters ignored; ambiguous matches skipped), then a targeted pass fetches only the matching feed streams (selected by account source name, subscription title, or subscription feed host, paginated to exhaustion). An account fetch of an article already cached from a direct fetch likewise assigns its server id to the existing cache entry instead of storing a duplicate. Articles the server no longer holds cannot be healed; their local opened badge still works offline. Read marks are resilient to connectivity: opening an article queues its mark persistently and flushes immediately when online; queued marks flush on the next Wi-Fi reconnect or list open when they were queued offline, and an article opened before healing assigned its id is queued automatically once a later read-state sync heals it. It fetches no articles and shows no summary; the article Sync button only downloads articles. Sources also carry an `origin` field (`url` by default, `opml` when imported from a file, `account` when fetched via server) shown as a badge in the Feeds list.

Feeds can also be imported from an OPML file (Feeds screen, + button, OPML file): the picked file is parsed and validated before anything is wired, and duplicate or invalid entries are skipped and counted.

Planned, not yet implemented (no dead toggles shipped): per-feed
refresh interval (#105), fetch full articles (#106), fetch comments
(#107), HTTP auth/custom headers/proxy (#108), post-processing
command (#109), display order and HTTP/2 preference (#110).

The filter dialog has a Source folders row; tapping it opens a picker modal (5 entries per page with Prev/Next, search filter, Back) listing sources, and selecting an entry applies the filter and closes both modals.
