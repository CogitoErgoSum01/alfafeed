# Module layout audit

Status: refactor complete (P0-P9 shipped); phase 0 audit; P1 (`util/*`), P2 (`ui/*`), P3
(`screens/modals.lua`, `screens/news.lua`, `screens/filters.lua`), P4
(`screens/settings.lua`, including the clean confirms), P5 (feed
screens), P6 (`core/*` + article end), P7 (`sync/parser.lua`) and P8
(`sync/images`, `sync/greader`, `sync/epub`, `sync/store`,
`sync/sources`, `sync/readstate`, `sync/identity`) extracted. This doc
now describes the shipped layout: module tables name the current
files, line ranges refer to the pre-split basis commit where each
definition lived, and the phase plan below is the historical record of
how the split landed. Every extraction phase below was a separate, independently
mergeable change with the gates from issue #94 (busted + harness +
luacheck + e2e/smoke) green before merge.

## Basis

- Basis commit: `a3e2ba3` (merge of PR #168, #167 pagination).
- `alfafeed.koplugin/main.lua`: 4,706 lines, sha256
  `467bc5ebb9df6f3890cdc397c155d49e26819cc6897a484fff7c73a4e16bd0f5`.
- `alfafeed.koplugin/sync.lua`: 2,451 lines, sha256
  `b9a08cb653d200717014611e36882b8b77e3ce14912b95c4ff2ae6874bc7e9fe`.
- Method: column-0 definition inventory of both files (`function`
  definitions and widget `:extend` classes), line spans measured to the
  next definition. Nested closures are counted inside their enclosing
span, not as separate definitions. `main.lua` has 128 such definitions
(122 functions plus 6 widget class extends: 74 `AlfaFeed` methods,
8 `NewsScreen` methods, 3 `Row` methods, 2 each for `SettingsRow`,
`SettingsScreen` and `FeedFormScreen`, and 31 plain local functions).
`sync.lua` has 102 (89 `AlfaFeedSync`
  methods, 13 plain locals).
- At filing time (2026-12-17) the files were 1,647 and 937 lines. Both
  have grown roughly 2.6-2.9x since, which is why this audit inventories
  the current file in full instead of only the areas named in the issue.

## Current shape

The plugin directory holds `main.lua`, `sync.lua`, `_meta.lua`,
`logo.svg` and `icons/`. There are no submodules yet (acceptance
criterion 1 of #94 is unmet).

Loading mechanics that any split must preserve:

- `sync.lua` is **not** loaded with `require`. `AlfaFeed:loadSyncPlugin`
  (`main.lua:1508`) loads it with
  `pcall(dofile, self.path .. "/sync.lua")` and returns `nil, err` on
  failure. This keeps the plugin working regardless of `package.path`
  and lets the component harness substitute stubbed KOReader modules.
- `sync.lua` itself carries a headless fallback: lines 1-27 define a
  minimal `WidgetContainer:extend/new` shim when the real
  `ui/widget/container/widgetcontainer` cannot be required, so the
  harness and busted specs can load the file outside KOReader.
- Screens reach everything through the plugin instance (`self`):
  navigation (`push`/`closeScreen`/`refresh`/`goHome`), settings,
  sync loading, and callbacks such as `show_parent = self` on rows.

## SOLID findings

Lua/KOReader code has no classes in the Java sense, so the principles
are applied to modules and tables: one responsibility per file, depend
on narrow interfaces, and let the UI depend on injected callbacks
rather than on the whole plugin object.

| Principle | Finding | Evidence |
|---|---|---|
| Single responsibility | `AlfaFeed` owns plugin lifecycle, settings persistence, category map, filtering/ordering, server account, read-state sync triggers, sync progress UI, storage screens, OPML import, feed manager, source editor, server picker, search, filters, end-of-article flow and delete confirmation: 74 methods across lines 48-4706. | Definition inventory below |
| Open/closed | Adding an option or screen means editing giant methods with many nested closures (`cycleValue`, `fail`, `finish_save`, `close_dialog`, `show_page`, `walk` callbacks). | `openSourceEditor` 424 lines (3598-4021), `FeedFormScreen:build` 243 (2983-3225), `syncNow` 257 (1577-1833) |
| Liskov substitution | No shared screen contract: each screen is opened, closed and refreshed through ad-hoc `AlfaFeed` helpers, and `Row` renders both list and blog layouts behind flag combinations in one 135-line `init`. | `Row:init` 375-509; navigation helpers 1113-1168, 1834-1861 |
| Interface segregation | Every screen and row receives the whole plugin instance to use a handful of callbacks. Tests and screens therefore depend on the god-object instead of narrow interfaces (save callback, navigation callback, sync loader). | `show_parent = self` on rows; `self` passed through `makeScreen` |
| Dependency inversion | `syncNow` mixes the progress widget lifecycle, transport calls and the summary dialog in one method; screens construct concrete KOReader widgets and call the sync implementation directly. | `syncNow` 1577-1833; `buildNavBar` 566-674 |

Two patterns already in the code point the way out and should be kept:

- `_showOptionScreen` (4066-4272) takes a builder function and renders
  paginated option rows for View, Order by and Feed filtering. It is the
  template for screen modules that receive callbacks instead of `self`.
- `runtime_require` nil-guards in `sync.lua` (115-122, also used in
  `main.lua` thinking) let modules load under harness stubs. New modules
  must keep that property: require through the same guard or through
  KOReader modules the harness already stubs.

## Dependency rules for the split

1. Direction: `main.lua` (entry) -> `core/*` -> `screens/*` -> `ui/*`
   -> `util/*`. `sync/*` is standalone (KOReader runtime only) and never
   requires UI code. Screens never require `sync/*` directly; they call
   host callbacks supplied by `main.lua`/`core/*`.
2. Loading: keep the proven `dofile` pattern. Generalize
   `loadSyncPlugin` into a small loader
   (`dofile(self.path .. "/<module>.lua")` with `pcall` + error return)
   instead of introducing `package.path` assumptions. Decide the
   `sync/*` path anchor in phase 7 (options: pass the plugin directory
   into `AlfaFeedSync:new{}` from `loadSyncPlugin`, or derive it from
   `debug.getinfo` source of    `sync.lua`). The audit does not decide it. (P1 shipped the chunk-path
   variant for `util/*` in `main.lua`; the `sync/*` anchor remains a
   phase 7 decision.)
3. Move-only diffs: extraction phases relocate code without behavior
   changes. Any repair found along the way goes to its own issue, per
   the #94 scope. No user-visible strings, settings keys or on-disk
   formats (`cache.lua`, `sources.lua`, `wordcounts.lua`, EPUB output)
   are renamed.
4. Harness first: a module that cannot load under the harness stubs
   (`alfafeed.koplugin/tests/endofbook_harness.lua`) or busted specs
   (`spec/`) cannot land. That is the phase gate, not an afterthought.
5. Packaging: subdirectory layout (`util/`, `ui/`, `screens/`,
   `core/`, `sync/`) is proposed below. Phase 1 must verify the nightly
   zip and the e2e sandbox copy include subdirectories before merge.

## Module map: main.lua (every definition)

Line spans are at the basis commit. "Move" means the definition relocates
as-is; "callbacks" means the move also replaces `self` god-object access
with constructor/callback parameters (the only non-mechanical part).

### util/paths.lua (pure)

| Lines | Definition |
|---|---|
| 62-68 | `normalizePath` |
| 69-69 | `basename` |
| 70-70 | `dirname` |
| 71-71 | `lower` |
| 72-73 | `stripExt` |
| 74-78 | `isNewsFile` |
| 79-83 | `fileMtime` |

### util/dates.lua (pure)

| Lines | Definition |
|---|---|
| 120-143 | `order_tz_offset` |
| 144-156 | `order_days_from_civil` |
| 157-165 | `order_epoch_from_parts` |
| 166-202 | `parse_published_epoch` |

### util/order.lua (pure)

| Lines | Definition |
|---|---|
| 100-119 | `normalize_order_by` |
| 203-217 | `random_seed_value` |
| 1257-1299 | `arrange_random_no_adjacent` |

### util/snippets.lua (text extraction; file IO via lfs only)

| Lines | Definition |
|---|---|
| 84-99 | `ageText` |
| 218-222 | `contains` |
| 223-237 | `cleanSnippet` |
| 238-265 | `epubSnippet` |
| 305-323 | `readSnippetFromFile` |
| 338-342 | `ensureItemSnippet` |

### ui/covers.lua (image widgets; confirm body-level split in phase 1)

| Lines | Definition |
|---|---|
| 266-304 | `epubCoverImage` |
| 324-337 | `findSidecarImage` |
| 343-349 | `ensureItemCover` |
| 350-364 | `makeImage` |

### ui/row.lua

| Lines | Definition |
|---|---|
| 365-374 | `Row` class |
| 375-509 | `Row:init` |
| 510-516 | `Row:onTap` |
| 517-523 | `Row:onHold` |

### ui/nav.lua

| Lines | Definition |
|---|---|
| 524-541 | `fileIcon` |
| 542-565 | `iconBtn` |
| 566-674 | `buildNavBar` |

### ui/settings_row.lua

| Lines | Definition |
|---|---|
| 1862-1870 | `SettingsRow` class |
| 1871-1911 | `SettingsRow:init` |
| 1912-1918 | `SettingsRow:onTap` |

### screens/news.lua (callbacks: open article, sync, settings, filters)

| Lines | Definition |
|---|---|
| 675-693 | `NewsScreen` class |
| 694-704 | `NewsScreen:init` |
| 705-858 | `NewsScreen:build` |
| 859-867 | `NewsScreen:gotoPage` |
| 868-878 | `NewsScreen:onSwipe` |
| 879-883 | `NewsScreen:onShowingReader` |
| 884-887 | `NewsScreen:onCloseWidget` |
| 888-891 | `NewsScreen:onShow` |
| 892-897 | `NewsScreen:paintTo` |

### screens/settings.lua (callbacks: open feeds/storage/server screens)

| Lines | Definition |
|---|---|
| 1919-1928 | `SettingsScreen` class |
| 1929-1936 | `SettingsScreen:init` |
| 1937-1996 | `SettingsScreen:build` |
| 1997-2036 | `AlfaFeed:showSettings` |
| 2037-2076 | `AlfaFeed:showServersList` |
| 2077-2198 | `AlfaFeed:showServerAccount` |
| 2199-2258 | `AlfaFeed:_testServerConnection` |
| 2259-2305 | `AlfaFeed:showStorage` |
| 2306-2348 | `AlfaFeed:showStorageUsage` |
| 2349-2353 | `AlfaFeed:_storageUsageBack` |
| 2372-2441 | `AlfaFeed:confirmCleanSource` |
| 2442-2476 | `AlfaFeed:confirmCleanCache` |

### screens/modals.lua

| Lines | Definition |
|---|---|
| 2354-2362 | `bold_modal_title` |
| 2363-2371 | `close_modal` |
| 2477-2566 | `modal_row` |

### screens/add_feed.lua (callbacks: open editor, reload sources)

| Lines | Definition |
|---|---|
| 2567-2679 | `AlfaFeed:_showAddFeedChooser` |
| 2680-2714 | `AlfaFeed:_openServerPicker` |
| 2715-2718 | `AlfaFeed:_pickServerFeedForAdd` |
| 2719-2767 | `AlfaFeed:_pickOpmlFile` |
| 2768-2897 | `AlfaFeed:_confirmImportOpml` |

### screens/feed_manager.lua

| Lines | Definition |
|---|---|
| 2898-2951 | `AlfaFeed:showFeedManager` |

### screens/feed_form.lua

| Lines | Definition |
|---|---|
| 2952-2974 | `FeedFormScreen` class |
| 2975-2982 | `FeedFormScreen:init` |
| 2983-3225 | `FeedFormScreen:build` |

### screens/server_picker.lua

| Lines | Definition |
|---|---|
| 3226-3597 | `AlfaFeed:_pickServerFeed` |

### screens/source_editor.lua

| Lines | Definition |
|---|---|
| 3598-4021 | `AlfaFeed:openSourceEditor` |

### screens/filters.lua (callbacks: apply filter/order/view, open search)

| Lines | Definition |
|---|---|
| 4022-4026 | `AlfaFeed:showSources` |
| 4027-4032 | `AlfaFeed:showAllArticles` |
| 4033-4044 | `AlfaFeed:showSearchResults` |
| 4045-4065 | `AlfaFeed:openSearch` |
| 4066-4272 | `AlfaFeed:_showOptionScreen` |
| 4273-4494 | `AlfaFeed:openViewFilterDialog` |

### screens/article_end.lua

| Lines | Definition |
|---|---|
| 4495-4502 | `AlfaFeed:isNewsEpub` |
| 4503-4531 | `AlfaFeed:neighborArticlePaths` |
| 4532-4536 | `AlfaFeed:nextArticlePath` |
| 4537-4541 | `AlfaFeed:prevArticlePath` |
| 4542-4549 | `AlfaFeed:backToNewsList` |
| 4550-4568 | `AlfaFeed:closeEndDocumentWidgets` |
| 4569-4610 | `AlfaFeed:showEndOfArticleDialog` |
| 4611-4623 | `AlfaFeed:onEndOfBook` |
| 4624-4642 | `AlfaFeed:openArticle` |
| 4643-4652 | `AlfaFeed:openFolderInFM` |
| 4653-4688 | `AlfaFeed:showArticleActions` |
| 4689-4706 | `AlfaFeed:confirmDelete` |

### core/articles.lua (data assembly over sync cache; no widgets)

| Lines | Definition |
|---|---|
| 969-983 | `AlfaFeed:loadCategoryMap` |
| 984-994 | `AlfaFeed:saveCategoryMap` |
| 995-1017 | `AlfaFeed:saveCategoryForSource` |
| 1018-1032 | `AlfaFeed:_openedArticlePaths` |
| 1033-1043 | `AlfaFeed:_markArticleOpened` |
| 1044-1049 | `AlfaFeed:_applyReadPaths` |
| 1050-1055 | `AlfaFeed:categoryForSource` |
| 1056-1071 | `AlfaFeed:sourceDisplayFlags` |
| 1072-1081 | `AlfaFeed:availableCategories` |
| 1082-1092 | `AlfaFeed:itemMatchesFilter` |
| 1093-1098 | `AlfaFeed:filterLabel` |
| 1169-1198 | `AlfaFeed:listSources` |
| 1199-1212 | `AlfaFeed:_readingTimeLabel` |
| 1213-1256 | `AlfaFeed:collectArticles` |
| 1300-1306 | `AlfaFeed:_clearRandomOrder` |
| 1307-1441 | `AlfaFeed:collectAllArticles` |

### core/server_account.lua (pure checks + account shape; injectable in tests)

| Lines | Definition |
|---|---|
| 921-937 | `AlfaFeed:_diskServerTrio` |
| 938-948 | `AlfaFeed:_refreshServerAccount` |
| 1442-1466 | `valid_server_url` |
| 1467-1475 | `AlfaFeed:_tcp_connect` |
| 1476-1493 | `AlfaFeed:_hostReachable` |
| 1494-1507 | `AlfaFeed:_serverAccount` |

### core/readstate.lua (thin triggers; transport stays in sync)

| Lines | Definition |
|---|---|
| 1519-1526 | `AlfaFeed:_networkOnline` |
| 1527-1551 | `AlfaFeed:_runReadStateSync` |
| 1552-1557 | `AlfaFeed:_flushPendingReadMarks` |
| 1558-1572 | `AlfaFeed:_scheduleReadStateSync` |
| 1573-1576 | `AlfaFeed:onNetworkConnected` |

### core/sync_ui.lua (progress widget + summary only)

| Lines | Definition |
|---|---|
| 1577-1833 | `AlfaFeed:syncNow` |

### main.lua (thin entry: lifecycle, settings persistence, navigation)

| Lines | Definition |
|---|---|
| 48-61 | `AlfaFeed` class |
| 898-916 | `AlfaFeed:init` |
| 917-920 | `AlfaFeed:detectDefaultDir` |
| 949-968 | `AlfaFeed:saveSettings` |
| 1099-1106 | `AlfaFeed:addToMainMenu` |
| 1107-1112 | `AlfaFeed:open` |
| 1113-1137 | `AlfaFeed:closeScreen` |
| 1138-1145 | `AlfaFeed:closeSettings` |
| 1146-1158 | `AlfaFeed:refresh` |
| 1159-1163 | `AlfaFeed:push` |
| 1164-1168 | `AlfaFeed:goHome` |
| 1508-1518 | `AlfaFeed:loadSyncPlugin` (generalized loader lives here) |
| 1834-1861 | `AlfaFeed:makeScreen` |

Coverage check: 7 + 4 + 3 + 6 + 4 + 4 + 3 + 3 + 9 + 12 + 3 + 5 + 1 + 3 +
1 + 1 + 6 + 12 + 16 + 6 + 5 + 1 + 13 = 128 definitions. Every
column-0 definition in `main.lua` appears exactly once above.

## Module map: sync.lua (range blocks)

`sync.lua` (2,451 lines, 102 definitions) splits along its existing
seams. Submodules return method tables that the orchestration file
composes onto `AlfaFeedSync`; shared helpers (`runtime_require` 115-122,
`_log` 403-416, `_report` 698-704, `init` 189-202) stay in `sync.lua`.

| Lines | Target module | Contents |
|---|---|---|
| 60-114, 428-598 | `sync/sources.lua` | source defaults/options, OPML parse/load, source edit save/add/import |
| 123-188, 1538-1565, 1609-1650, 1697-1706 | `sync/parser.lua` | XML helpers, probe, `parse_feed`, `normalize_article` (issue phase 1) |
| 599-697, 705-817 | `sync/images.lua` | image URL extraction, localization, binary fetch, pending cleanup, kept-image fetch (issue phase 3); `download_icon`/`icon_path` 1566-1608 move here too |
| 873-918 (except identity note), 929-1278 | `sync/greader.lua` | account, auth, requests, subscriptions, stream items, account fetch, read ids, stream contents, transport dispatch |
| 882-928 near-duplicate note | `sync/identity.lua` (candidate) | URL identity matching: `normalize_url_key` 882-928 with `_find_existing_article` 1335-1360 and `_assign_server_ids` 1361-1393, shared by read-state heal paths |
| 1279-1537 | `sync/readstate.lua` | read-mark queue/flush, server-id assignment, targeted heal, `sync_read_state` |
| 1957-1979, 1990-2100 | `sync/epub.lua` | `export_articles`, `buildEPUB` |
| 203-402, 417-427, 1742-1854, 1980-1989, 2101-2173, 2174-2451 | `sync/store.lua` | cache/wordcount persistence, store/trim, paths, picker items source, storage usage + scans + clean operations |
| 1661-1696, 1651-1660 | `sync.lua` orchestration helpers | `fetch_feed`, keyword matching, `_cap_fetched` |
| 1707-1741 | `sync.lua` (compat surface) | legacy `addSource`/digest/fetchArticles entry points, kept until callers are audited |
| 1811-1815 edge, 1855-1935, 1936-1956 | `sync.lua` orchestration | `sync()` pipeline and missing-epub prep; `init`, `_log`, `_report`, `runtime_require` stay here |

## Risks and unknowns

- **Closure capture.** The giant methods (`openSourceEditor`,
  `_pickServerFeed`, `FeedFormScreen:build`, `syncNow`,
  `openViewFilterDialog`) close over many locals (`cycleValue`, `fail`,
  `finish_save`, `close_dialog`, `show_page`, `walk`). Moving them
  requires hoisting shared locals into the module or passing them
  explicitly; a text-only cut will break in non-obvious ways. The
  builder-function pattern in `_showOptionScreen` is the proven shape
  for rebuilt screens.
- **Navigation cycles.** Screens call back into `AlfaFeed` navigation
  (`push`/`closeScreen`/`refresh`). The split breaks the cycle by
  passing a narrow host table at construction (navigation + the 2-3
  callbacks each screen needs), never the plugin instance. This is the
  interface-segregation work; budget it per screen phase.
- **Harness stubs.** `tests/endofbook_harness.lua` (3,421 lines) stubs
  KOReader widgets with real UIManager dispatch semantics
  (`docs/03-dev-setup.md`). UI modules must load under those stubs.
  `spec/main_spec.lua` (1,312 lines) and `spec/greader_spec.lua`
  (509 lines) load sync/main code paths directly; module path changes
  in specs are allowed by AC2 only for new module paths.
- **Packaging.** Nightly/stable zips (`docs/05-branching-releases.md`)
  and the e2e sandbox copy the plugin tree. Phase 1 verifies
  subdirectories survive both, by listing the built zip and running the
  emulator harness, before any screen moves.
- **sync path anchor.** `sync.lua` submodules need a reliable way to
  find sibling files when `sync.lua` itself was `dofile`d. Decision
  recorded in phase 7 (see dependency rule 2).
- **Persisted formats.** `cache.lua`, `sources.lua` overrides,
  `wordcounts.lua`, settings and EPUB output must read unchanged
  (AC4). No phase renames keys or files.

Resolution: every risk above materialized as anticipated and was handled
per phase — closure capture avoided by whole-chunk moves, navigation
cycles broken with the attach pattern, harness stubs verified per
phase, zip/sandbox subdirectory inclusion verified at P1, sync
submodule anchor resolved as chunk-path `dofile` at P7, and persisted
formats left untouched (harness fixtures + e2e green at every phase).

## Phase plan (each phase independently mergeable)

| Phase | Touch | Gate beyond the standard suite |
|---|---|---|
| P0 (this doc) | `docs/07-module-layout.md` only | doc review; busted+harness sanity (no code touched) |
| P1 | `util/*` extraction, loader helper | busted spec (pure logic), zip/sandbox subdir verification — done: chunk-path `dofile` loader, `spec/util_spec.lua` |
| P2 | `ui/*` (row, nav, settings_row, covers) | harness widget checks, emulator list/blog screenshot — done: sibling-`dofile` ui modules, harness standalone-load check |
| P3 | `screens/news.lua`, `screens/filters.lua` | e2e defaults incl. `filter_pagination`, emulator home/filters smoke — done: modals primitives extracted first (P3a), filters attach to the `AlfaFeed` class at load (P3c) |
| P4 | `screens/settings.lua`, `screens/modals.lua` | emulator settings/storage/modals smoke — done: confirms shipped in `screens/settings.lua` (storage-usage actions; avoids double-loading modals for class attach), `valid_server_url` moved with its only callers |
| P5 | `screens/feed_form.lua`, `screens/source_editor.lua`, `screens/server_picker.lua`, `screens/feed_manager.lua`, `screens/add_feed.lua` | emulator editor/picker/OPML import smoke — done: editor sibling-dofiles feed_form; attach order in main loader after class |
| P6 | `core/*` + thin `main.lua` | full e2e defaults, desktop smoke of every flow (AC3) — done: `core/articles`, `core/server_account`, `core/readstate`, `core/sync_ui` and `screens/article_end` extracted; `main.lua` keeps only lifecycle, settings persistence, navigation, loader and `makeScreen` |
| P7 | `sync/parser.lua` (+ identity decision) | busted parser specs, harness sync checks — done: parser locals + attached methods, `spec/parser_spec.lua`; identity module deferred to P8 with its greader/readstate consumers |
| P8 | `sync/images.lua`, `sync/greader.lua`, `sync/epub.lua`, `sync/store.lua`, `sync/readstate.lua` | busted greader specs, e2e sync scenarios, EPUB asserts — done: plus `sync/sources.lua` and `sync/identity.lua` (identity decision from P7); `sync.lua` keeps orchestration only (init, log/report, transport fetch, sync loop, compat surface) |
| P9 | docs/README references (`docs/04-sync.md`, README, `docs/03` if test paths moved) | AC1 measurement: per-file line counts listed in PR body; close #94 — done: `docs/04`/`docs/06` references aligned, this doc finalized to shipped state, counts in AC traceability above |

Standard suite per phase (from `CONTRIBUTING.md` / `docs/03-dev-setup.md`):
`luacheck alfafeed.koplugin/sync.lua alfafeed.koplugin/_meta.lua`
(extended to new module files as they appear), `busted spec`,
`lua5.1 alfafeed.koplugin/tests/endofbook_harness.lua`, e2e via
`ALFAFEED_KO_EMULATOR=<AppImage> ./tests/e2e/run.sh`, gitleaks clean.

## Acceptance-criteria traceability

| AC | Satisfied by |
|---|---|
| 1. Smaller `main.lua`/`sync.lua`; parser, sync pipeline, screens, editor in dedicated modules | P1-P8; measured at P9: `main.lua` 4,706 -> 273 lines, `sync.lua` 2,451 -> 419 lines, largest shipped file `sync/store.lua` 738 lines, 33 plugin Lua files totaling 8,006 lines (was 3 files, 7,164 lines) |
| 2. Suites pass per phase without weakened assertions | Every phase gate; spec/harness path updates only |
| 3. Desktop smoke unchanged | Per-phase emulator smoke of touched screens; full AC3 sweep at P6 |
| 4. Persisted state reads unchanged, no migration | Move-only diffs (rule 3); harness persisted-state fixtures per phase |
| 5. Docs/README match new layout | P9 |

## Decisions recorded during the split

1. Subdirectory layout shipped as proposed (`util/`, `ui/`, `screens/`,
   `core/`, `sync/`), loaded via chunk-path `dofile`; zip and e2e
   sandbox inclusion of subdirectories verified at P1.
2. This doc stays at `docs/07-module-layout.md` as the permanent module
   map (kept aligned per phase, finalized at P9).
3. P1 (`util/*`) was the first extraction, as proposed.
4. Sync submodule anchor shipped at P7: `sync.lua` derives its plugin
   directory from `debug.getinfo` chunk source and dofiles
   `sync/<module>.lua`; submodules are plain local functions attached
   back onto `AlfaFeedSync`.
