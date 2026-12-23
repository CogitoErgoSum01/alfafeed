<div align="center">
  <img src="docs/assets/logo-prototype.svg" alt="AlfaFeed logo" width="160">
  <h1>AlfaFeed</h1>
  <p>AlfaFeed is a KOReader plugin that lets you explore, organize and read your RSS feed news on your e-ink device.</p>
</div>

## Main features

- **Direct RSS sync**: feeds by URL, OPML import or server account; articles download as EPUBs and stay available offline.
- **Resilient fetching**: dead feeds time out and are skipped, so one bad source never blocks the rest of your news.
- **Two ways to browse**: List and Blog cards; imageless articles get a dummy cover. Meta lines show source, minutes-to-read and age, and the footer shows the article count and pager.
- **View & filters**: switch List/Blog, order by date, feed, name, random or read state, and filter by feed. Your last view, order and filter are remembered, with reset to defaults in one tap.
- **Feeds management**: browse every feed with its enabled state, add by URL, OPML or server account, and edit per feed (category, fetch transport, image fetching, Advanced limits and keyword filters).
- **Read-state sync**: opened articles are marked in list and blog views, and read state syncs to your server account.
- **Reading comfort**: minutes-to-read estimate in every meta line, plus KOReader's font, size and spacing settings in the full-height article reader.
- **End-of-article navigation**: at the last page, jump to the Previous or Next article, or go back to the AlfaFeed list.
- **Article actions**: open, delete, or show any article in the file manager.
- **Works where KOReader works**: e-ink devices (Kindle, Kobo) and desktop KOReader, with the same plugin.

## Screenshots

<table>
  <tr>
    <td align="center">
      <img src="docs/screenshots/blog-cards.png" alt="Blog cards view: article cards with covers and minutes-to-read in the meta line" width="100%">
      <br><em>Blog cards view: articles with covers and preview text for quick scanning.</em>
    </td>
    <td align="center">
      <img src="docs/screenshots/list.png" alt="List view: every article as a title and meta line with minutes-to-read" width="100%">
      <br><em>List view: all articles as compact title and meta lines, with the article count and pager in the footer.</em>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img src="docs/screenshots/view-and-filters.png" alt="View and filters dialog: View, Order by and Feed filtering sections" width="100%">
      <br><em>View &amp; filters: switch views, order articles and filter by feed.</em>
    </td>
    <td align="center">
      <img src="docs/screenshots/feeds.png" alt="Feeds list: every configured feed with its enabled state" width="100%">
      <br><em>Feeds: every source at a glance, enabled or disabled.</em>
    </td>
  </tr>
  <tr>
    <td align="center">
      <img src="docs/screenshots/edit-feed.png" alt="Edit feed screen: per-feed name, category, transport and toggles, with Advanced settings" width="100%">
      <br><em>Edit feed: per-feed settings, with Advanced limits and keyword filters.</em>
    </td>
    <td align="center">
      <img src="docs/screenshots/add-feed.png" alt="Add feed dialog: add by feed URL, OPML file or server account" width="100%">
      <br><em>Add feed: by URL, OPML file or server account.</em>
    </td>
  </tr>
  <tr>
    <td align="center" colspan="2">
      <img src="docs/screenshots/end-of-article.png" alt="End of article dialog: Previous article, Next article, Back to AlfaFeed, Close" width="50%">
      <br><em>End of article: move to the previous or next article, or back to the list.</em>
    </td>
  </tr>
</table>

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
