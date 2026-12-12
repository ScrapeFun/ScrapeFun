# ScrapeFun 0.9.0

This update improves WebDAV movie scans and adds server update options.

## Improvements and fixes

- Limit concurrent requests to each WebDAV source and retry temporary directory timeouts.
- Continue discovering movies when a subfolder is missing and record a warning for that folder.
- Manage update checks in Settings and choose a maintenance window on platforms that support automatic installation.
- Improve recovery after remote connection interruptions.

## Before updating

- Installing the update restarts the server and may briefly interrupt playback and background tasks.
