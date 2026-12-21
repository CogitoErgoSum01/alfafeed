# Dev setup

Requirements: KOReader dev install, Lua 5.1, luarocks with luacheck and busted.

Link the plugin: place or symlink `alfafeed.koplugin/` into KOReader's plugins folder, then restart KOReader.

Run `luacheck alfafeed.koplugin/sync.lua alfafeed.koplugin/_meta.lua` and `busted spec` before pushing.

## Tests

- `busted spec` — unit specs for sync/parsing logic.
- `lua5.1 alfafeed.koplugin/tests/endofbook_harness.lua` — component harness with stubbed KOReader modules. Its `UIManager` stub dispatches events with real UIManager semantics:
  - `show` inserts the widget on the stack, then dispatches `Show` (`onShow`).
  - `close` dispatches `FlushSettings` then `CloseWidget` while the widget is still on the stack, then removes it.
  - `press_close_key()` simulates a device Back key press: it resolves the top widget's `Close` key binding (`seq.event` or `"Close"`) and calls the matching handler.
- Deliberate simplifications: no modal/toast stack reordering, no container event propagation to children, and key matching is reduced to the `Close` binding.
- Regression guard: a check recreates the PR #66 failure shape (navigation side effect inside `onCloseWidget`) and asserts the landing check detects it, so close-behaviour regressions fail in the harness instead of on device.
- Known gap documented by a harness check: `NewsScreen` and `SettingsScreen` bind the Close key but define no `onClose` handler, so device Back is currently unhandled on those screens.

## E2E (emulator)

`tests/e2e/run.sh` runs the kept-after-cancel scenario (#115, issue #116) inside a real KOReader emulator runtime: a throwaway sandbox home with a copy of `alfafeed.koplugin` plus a test-only driver plugin, a loopback fixture feed server, then deterministic asserts on the produced EPUBs (embedded images, well-formed XHTML). The dev emulator install is never mutated; the sandbox is deleted afterwards unless `ALFAFEED_E2E_KEEP=1`.

```sh
ALFAFEED_KO_EMULATOR=/path/to/koreader-x86_64.AppImage ./tests/e2e/run.sh
```

Pinned runtime for the baseline: KOReader v2026.07.1 emulator (same version as the #115 device report). Optional env: `ALFAFEED_E2E_PORT` (loopback fixture port, default 18765), `ALFAFEED_E2E_TIMEOUT` (seconds, default 240). Monitor a run with `ALFAFEED_E2E_KEEP=1` and `tail -f <sandbox>/emu.log`.

The harness runs two scenarios per invocation: kept-after-cancel (cancel during Images, then Keep export) and completed (full sync, no cancel), with the same EPUB asserts on both. CI runs the same harness as the `e2e-smoke` job (pinned v2026.07.1 runtime tarball, cached, under Xvfb, sandbox uploaded as an artifact). It was red on `main` as the #115 baseline proof and turns green with the #115 fix; flipping it to a required check is a branch-protection setting for the maintainer after that fix merges. The portable `busted spec` gate above stays mandatory either way.
