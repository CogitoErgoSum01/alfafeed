# Changelog

All notable changes to AlfaFeed are documented in this file. The format
is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Infinite pagination wrap-around in article lists: previous from the
  first page goes to the last, next from the last page goes to the
  first (chevrons and swipes); single-page lists are unchanged (#97).

## [1.0.0] - 2026-12-23

First stable release. AlfaFeed is a single KOReader plugin for reading
synced RSS articles in list or blog-card views, with sync built in.

### Added

- Minutes-to-read estimate in article list meta (fixed 200 WPM,
  persisted per-document word counts).
- Per-feed articles-per-sync limit in the feed editor.
- Built-in sync logger writing to the KOReader log.
- Storage screen with per-source usage sizes, clean-source and
  clean-cache actions.
- Server account transport (GReader-compatible), read-state sync with
  orphan healing and a Wi-Fi-resilient offline queue.
- Views & filters screen: list/blog view toggle, Order by (date added,
  date published, feed, name, random, read, unread) and feed filtering,
  with a Reset-to-defaults action.
- Paginated option screens (Feed filtering, View, Order by) with
  chevron pager and swipe page turns instead of scrolling.
- Dummy cover for imageless blog cards.
- Contributor Covenant 2.1 code of conduct and security policy with
  private vulnerability reporting.

### Changed

- Home screen menu controls redistributed (centered sync/search/
  settings actions, footer article count and filter button).
- Picker modal with pagination and search; per-field feed editor
  dialogs with instant-save Zen-style form.
- Internal refactor (#94): `main.lua` and `sync.lua` split into focused
  modules under `util/`, `ui/`, `screens/`, `core/` and `sync/`
  (no behavior or persisted-format changes).
- README screenshots and features synced with the shipped UI.

### Fixed

- Swipe gestures in option screens crash KOReader fixed (gesture
  argument contract, #169).
- Search results preserve the home navbar/footer layering (#173).
- Feed editor X button returns to the AlfaFeed home screen (#178).
- Editor toggles repaint in place and Feeds close returns home
  (#92, #143).
- Kept-after-cancel EPUBs keep images and valid XHTML; sync modal and
  repeat-sync performance fixes.
- Single-article EPUBs use article headlines as titles (#50).

### Credits

- **M4aXim** (`@M4aXim`) — contributor: PR #50, single-article EPUB
  titles from article headlines.

## [0.1.0-beta.2] - 2026-12-16

- Second beta. Single-plugin packaging (reader and sync in one folder;
  beta.1 shipped as two plugins).

## [0.1.0-beta.1] - 2026-12-16

- First beta release.
