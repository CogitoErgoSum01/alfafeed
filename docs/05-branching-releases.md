# Branching and releases

AlfaFeed uses trunk-based development: one long-lived branch (`main`),
short-lived work branches, tagged releases from `main`, and a rolling
nightly prerelease built by CI from green `main` pushes only.

## Trunk rules

- `main` is always releasable. The `lint-test` CI job (luacheck + busted)
  must pass before merge; enable it as a required status check in the
  GitHub branch protection settings for `main` (maintainer step).
- Work happens on short-lived branches cut from `main`, one concern per
  pull request: `feat/<slug>`, `fix/<slug>`, `docs/<slug>`,
  `refactor/<slug>`, `chore/<slug>`.
- Delete the branch after merge. Long-lived feature branches are not
  used; if work grows large, land it in reviewable slices instead.

## Releases

- A release is a tag on a `main` merge commit: `vX.Y.Z-beta.N` while in
  beta. Bump `version` in `alfafeed.koplugin/_meta.lua` first; that file
  is the single source of truth the release zip stamps from.
- The GitHub release carries the plugin zip built the same way as
  nightly (plugin folder plus `LICENSE`, `tests/` stripped).
- Storefront tracks tagged releases, so users always receive tested
  code from `main`.

## Nightly (tester channel)

- The `nightly` job in `.github/workflows/ci.yml` runs only after
  `lint-test` passes, and only for `main` pushes or manual dispatch on
  `main`. Pull requests never publish nightly.
- It rebuilds the rolling `nightly` prerelease asset on every green
  push: version stamped `0.0.0-nightly.<date>`, `tests/` stripped.
- Nightly is for testers reporting issues against current `main`; it is
  not a stable release and Storefront stable users never receive it.

## Explicitly not used

- No `develop` branch: a second long-lived branch only adds merge-back
  ceremony and a second candidate source for Storefront.
- No release trains or LTS lines: users take the latest release via
  Storefront, so there is no supported-version matrix to maintain.
  Compatibility across KOReader versions is a Lua 5.1 floor, not a
  branching concern.

Introducing a long-lived branch or a second supported release line
requires an issue and board decision first: the exception gets its own
scope and acceptance criteria.
