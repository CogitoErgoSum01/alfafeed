# Settings screen

The gear glyph (`appbar.settings`) in the top bar's right-side cluster
opens a dedicated settings widget over the current AlfaFeed screen.
It is not a feed-explorer screen: full-width rows with a leading icon,
the entry name and a trailing chevron, divider lines between rows,
and no pagination footer.

Entries:

| Entry | Delivered by | Status |
|---|---|---|
| Add source | #5 | placeholder |
| Import/export OPML | #30 | placeholder |
| Article expiration | #27 | placeholder |
| View & manage feeds | #29 | placeholder |
| Fetch-time tag/category filtering | #26 | placeholder |
| Storage usage | #24 | placeholder |
| Credits & sponsorship | #28 | placeholder |

Placeholder entries show a "coming soon" message naming their issue.
Each linked issue replaces its entry's placeholder callback with the
real feature; the list shape does not change, so entries land
independently without breaking the screen.

Closing settings:

- The close button and the device Back key (where bound) close only
  the settings widget. The AlfaFeed screen underneath is untouched,
  so closing settings can never exit KOReader or disturb the
  navigation stack.
- Every other AlfaFeed screen keeps its existing close behaviour
  (tracked separately in #31).
