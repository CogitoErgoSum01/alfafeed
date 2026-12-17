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
