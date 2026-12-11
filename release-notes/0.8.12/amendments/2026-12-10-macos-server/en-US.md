# ScrapeFun 0.8.12

Choose scraper sources for each library or folder and keep WebDAV playback working when a redirect is unavailable.

## New features

- Edit and try custom scrapers or import scraper packages from the scraper sources page.
- Set a default scraper queue for a media library and override it for individual folders.
- Manage multiple file versions of an episode and use storage names to identify their sources.

## Improvements and fixes

- Fixed HTTP 302 redirects for WebDAV video playback. Playback falls back to the server proxy when there is no usable redirect URL.
- Improved page-by-page loading and prefetching for comic archives to reduce waits while turning pages.
- Fixed an issue that could prevent Jellyfin playback from recovering on retry after cached information became stale.

## Before updating

- Installing the update restarts the server and may briefly interrupt playback and background tasks.
- This DMG is for Apple Silicon Macs running macOS 27.0 or later. It is not notarized by Apple, so you may need to allow the app to open in System Settings.
