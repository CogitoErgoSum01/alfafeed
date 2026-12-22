# Settings screen

Every AlfaFeed screen's top bar comes from one shared builder
(`buildNavBar` in `main.lua`): each screen declares its action set -
home: logo or home glyph at left, Sync, search and settings centered
in the top bar where the title was (no title label, dot separators
with wide margins between the centered icons), close at right, with
tightened outer edge margins on the home bar only,
with the item count at the footer's left corner and the view-mode
(filter) funnel button at the footer's right corner, the pagination
chevrons and page indicator centered between them;
settings: back, title (no count) and close; feeds list: back, title,
Add source and close. Back returns to the parent screen (feeds list
to settings, settings to the home list) without disturbing the
navigation stack. Search results keep their title and the funnel
button in the top bar; only the home list uses the centered actions
and footer placement.

The gear glyph (`appbar.settings`) in the top bar's right-side cluster
opens a dedicated settings widget in place of the current AlfaFeed
screen: the list screen closes underneath and is recreated on return.
It is not a feed-explorer screen: full-width rows with a leading icon,
the entry name and a trailing chevron, divider lines between rows,
and no pagination footer.

Entries:

| Entry | Delivered by | Status |
|---|---|---|
| Import/export OPML | #30 | placeholder |
| Article expiration | #27 | placeholder |
| View & manage feeds | #29 | feeds list with Add source action + edit modal delivered by #48; health info and remove pending |
| Fetch-time tag/category filtering | #26 | placeholder |
| Storage | #24, #17 | storage screen: usage view placeholder (#24), Clean cache action (#17) |
| Credits & sponsorship | #28 | placeholder |

Placeholder entries show a "coming soon" message naming their issue.
Each linked issue replaces its entry's placeholder callback with the
real feature; the list shape does not change, so entries land
independently without breaking the screen.

The Storage entry opens a storage screen listing the read-only
Storage usage view (#24, placeholder for now) and the Clean cache
action (#17). Clean cache asks for confirmation first; confirming
wipes the article cache, cache keys and offline queue (persisted
empty), deletes the exported EPUBs and removes the source folders
left empty, then reports the counts deleted. Feed configuration is
not touched, and the next sync fetches everything fresh. Closing
the storage screen returns to settings.

The feeds list shows each configured source with its name, URL,
enabled/disabled state and images on/off state. Its first item is
the Add source action, which opens the same editor in create mode.
Tapping a source row opens the edit modal (name, URL, Enabled and
Fetch images toggles); Save persists the per-source overrides
described in `docs/04-sync.md`.
Closing the feeds list returns to settings. Health info and removing
a feed remain pending under #29.

Closing settings:

- The close button closes the settings widget and recreates the
  AlfaFeed list screen (scroll resets to top; filter persists).
  Navigation stack depth is unchanged, so closing settings can never
  exit KOReader. The device Back key has no handler on either screen
  yet, so it does not close settings today.
- Every other AlfaFeed screen keeps its existing close behaviour
  (tracked separately in #31).
