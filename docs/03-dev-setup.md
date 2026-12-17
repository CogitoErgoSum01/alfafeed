# Dev setup

Requirements: KOReader dev install, Lua 5.1, luarocks with luacheck and busted.

Link the plugin: place or symlink `alfafeed.koplugin/` into KOReader's plugins folder, then restart KOReader.

Run `luacheck alfafeed.koplugin/sync.lua alfafeed.koplugin/_meta.lua` and `busted spec` before pushing.
