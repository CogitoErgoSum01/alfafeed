# Contributing

Small PRs, one concern each. English docs, KOReader/Lua terms stay verbatim.
Run `luacheck alfafeed.koplugin/sync.lua alfafeed.koplugin/_meta.lua` and `busted spec` before pushing. Never commit `.env`, keys, or feed credentials.
Branching and release policy (trunk-based, nightly gated on CI): see `docs/05-branching-releases.md`.
