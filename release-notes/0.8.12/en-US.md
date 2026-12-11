# ScrapeFun 0.8.12

Choose scraper sources for each library or folder and keep reading comics while upcoming pages load ahead of time.

## New features

- Edit and try custom scrapers or import scraper packages from the scraper sources page.
- Set a default scraper queue for a media library and override it for individual folders.
- Manage multiple file versions of the same episode. Storage paths show the storage name so you can identify the source.

## Improvements and fixes

- Improved page-by-page loading and prefetching for comic archives to reduce waits while turning pages.
- Fixed HTTP 302 redirects for WebDAV video playback. Playback falls back to the server proxy when there is no usable redirect URL.
- Fixed an issue that could prevent Jellyfin playback from recovering on retry after cached information became stale.

## Before updating

- If you still use updater 0.8.8, or use updater 0.8.9 on Docker Desktop with a Windows drive mounted, follow the [updater upgrade guide](https://github.com/ScrapeFun/ScrapeFun/blob/main/DOCKER_UPDATER_UPGRADE.en.md) to back up your data and update the updater on the Docker host first.
- Installing the update restarts the server and may briefly interrupt playback and background tasks.
