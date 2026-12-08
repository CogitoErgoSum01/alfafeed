# Dev setup

Requirements: KOReader dev install, Lua 5.1, luarocks with luacheck and busted.

Link the plugin: place or symlink `dailydigest.koplugin/` into KOReader's plugins folder, then restart KOReader.

Copy `.env.example` to `.env` and fill feed values. Run `luacheck dailydigest.koplugin` and `busted spec` before pushing.
