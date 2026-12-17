# Settings screen

The gear glyph (`appbar.settings`) in the top bar's right-side cluster
opens the settings screen, pushed over the current AlfaFeed screen.
Tapping it lists every configuration area in one place:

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

Navigation from settings:

- Device Back (where bound) pops the settings state and returns to
  the previous screen. The pop never empties the navigation stack, so
  it cannot exit KOReader.
- The home button returns to the sources home as everywhere else.
- The close button keeps its existing behaviour on every screen
  (tracked separately in #31).
