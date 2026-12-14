# Dev setup

Requirements: KOReader dev install, Lua 5.1, luarocks with luacheck and busted.

Link the plugin: place or symlink `alfa-news-hub.koplugin/` into KOReader's plugins folder, then restart KOReader.

Copy `.env.example` to `.env` and fill feed values. Run `luacheck alfa-news-hub.koplugin` and `busted spec` before pushing.
