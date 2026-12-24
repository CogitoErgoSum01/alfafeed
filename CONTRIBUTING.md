# Contributing

Small PRs, one concern each. English docs, KOReader/Lua terms stay verbatim.
Run `luacheck alfafeed.koplugin/sync.lua alfafeed.koplugin/_meta.lua` and `busted spec` before pushing. Never commit `.env`, keys, or feed credentials.
Branching and release policy (trunk-based, nightly gated on CI): see `docs/05-branching-releases.md`.

## CodeRabbit review

CodeRabbit reviews pull requests automatically when the review is enabled. It is advisory only: it never blocks a merge and never replaces the test gate above. If automatic review is skipped, trigger it manually with an `@coderabbitai review` comment on the pull request.
