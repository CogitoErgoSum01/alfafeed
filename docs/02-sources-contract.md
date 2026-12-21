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
| Keyword blacklist / whitelist | None (substring match on title, summary and content) |
| Tags | None (stored, shown in the editor) |

Planned, not yet implemented (no dead toggles shipped): per-feed
refresh interval (#105), fetch full articles (#106), fetch comments
(#107), HTTP auth/custom headers/proxy (#108), post-processing
command (#109), display order and HTTP/2 preference (#110).

The filter dialog has a Source folders row; tapping it opens a picker modal (5 entries per page with Prev/Next, search filter, Back) listing sources, and selecting an entry applies the filter and closes both modals.
