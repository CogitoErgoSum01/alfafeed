<div align="center">
  <img src="docs/assets/logo-prototype.svg" alt="AlfaFeed logo" width="160">
  <h1>AlfaFeed</h1>
  <p>AlfaFeed is a KOReader plugin that lets you explore, organize and read your RSS feed news on your e-ink device.</p>
</div>

## Main features

- **Direct RSS sync**: add feeds by URL or import an OPML subscription file, then tap Sync in the AlfaFeed top bar. Articles download as EPUBs and stay available offline.
- **Resilient fetching**: every feed is a standard RSS/Atom URL; dead feeds time out and are skipped, so one bad source never blocks the rest of your news.
- **Three ways to browse**: Folders, List (all files), and Blog cards with thumbnails. Read by source, or scan everything quickly in one list.
- **View & filters**: filter the list by category or by source folder and clear the filter in one tap. Your last view and filter are remembered.
- **Settings screen**: tap the gear in the top bar to reach every configuration area in one list (areas land per linked issue; unwired ones say so).
- **Reading comfort**: full-height article reader with estimated minutes-to-read, plus KOReader's font, size and spacing settings.
- **End-of-article navigation**: at the last page, jump to the Previous or Next article, or go back to the AlfaFeed list.
- **Article actions**: open, delete, or show any article in the file manager.
- **Works where KOReader works**: e-ink devices (Kindle, Kobo) and desktop KOReader, with the same plugin.

## Screenshots

<img src="docs/screenshots/blog-cards.png" alt="Blog cards view: articles with preview text" width="500">

*Blog cards view: articles with preview text for quick scanning.*

<img src="docs/screenshots/folders.png" alt="Folders view: news sources grouped by category, with article counts" width="500">

*Folders view: sources grouped by category, with the active filter noted.*

<img src="docs/screenshots/list.png" alt="List view: every article as a title and meta line" width="500">

*List view: all articles as compact title and meta lines.*


<img src="docs/screenshots/view-and-filters.png" alt="View and filters dialog: view modes, clear filter, categories and sources" width="500">

*View & filters: switch views and filter by category or source.*

<img src="docs/screenshots/end-of-article.png" alt="End of article dialog: Previous article, Next article, Back to AlfaFeed, Close" width="500">

*End of article: move to the previous or next article, or back to the list.*

## Installation

- The easiest way to install it is via Storefront or ZenPM: search for AlfaFeed and fetch the plugin from there.
- Alternatively, download the latest release zip from [GitHub Releases](https://github.com/bytesofjose/alfafeed/releases), unzip it, and drop the `alfafeed.koplugin` folder directly into KOReader's `plugins` folder (`koreader/plugins/` on a device, `~/.config/koreader/plugins/` on desktop). Restart KOReader, then open AlfaFeed.
- Release channels are published on GitHub Releases and visible in Storefront's Versions tab: **Stable** for normal use, **Beta** for wider testing before a stable release, and **Nightly** rebuilt from `main` on every push for testers only.

## ZenOS navbar tab

On ZenOS/ZenUI, AlfaFeed can live in the file browser navbar like a built-in destination:

1. Go to **Settings > Interface > Navbar > Tabs** and tap **Add**.
2. In the add sheet, choose **Plugin Menu** (the Plugin tab type).
3. Pick **AlfaFeed** in the plugin picker.
4. Tap the AlfaFeed tab in the navbar to open the article list; close it (the X button) to return to the file browser.

This needs a ZenOS/ZenUI build with custom navbar tabs (verified on ZenOS 4.4.1). On plain KOReader nothing changes: open AlfaFeed from the menu as usual. The logo also appears in the AlfaFeed screen header; KOReader's plugin manager and the Storefront/ZenPM listings do not accept plugin-supplied icons, so no logo appears there.

## Troubleshooting

- Plugin does not show: make sure the folder name ends in `.koplugin` and sits directly under KOReader's `plugins` folder, then restart KOReader.
- Empty list: check your feed URLs and network connection, then tap Sync again.
- Bad formatting: file an issue with the feed URL and the expected versus actual rendering.

## Contribute

Helpful links for dev contributors:

- [Contributing guide](CONTRIBUTING.md): how to run the tests and the contribution rules.
- [Development setup](docs/03-dev-setup.md): get the plugin running locally in KOReader.
- [Overview](docs/01-overview.md) and [sources contract](docs/02-sources-contract.md): how AlfaFeed fetches and presents feeds.
- [KOReader plugin development](https://github.com/koreader/koreader/blob/master/frontend/plugin/README.md): the upstream plugin structure this follows.
- [KOReader plugins registry](https://github.com/koreader/koreader/wiki/Plugins): patterns from other plugins worth following.
- Bugs and ideas go through [GitHub Issues](https://github.com/bytesofjose/alfafeed/issues), with templates for bug reports, feature requests and planned tasks.

AlfaFeed is free and open source software under the MIT license. See [LICENSE](LICENSE).
