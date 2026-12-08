# Sources contract

Every source provides: id, display name, fetch function returning article list, and per-article fields (title, url, author, published_at, content_html).

Article list items carry title, url, and optional summary. Fetch honors timeout and returns empty on failure so one dead source never blocks the digest.

The add-source wizard collects: source type (rss/api), endpoint URL,
credentials reference (env key, never pasted values), and max articles.
