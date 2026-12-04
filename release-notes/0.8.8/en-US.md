# ScrapeFun 0.8.8

Version 0.8.8 brings the Docker, Linux, Windows, and Android server releases together.

## Fixes

- A normal server shutdown updates its online status in the account server list.
- First-time setup downloads the complete runtime for local read-aloud. Upgrades also restore files missing from older installs.
- On Windows, installing comic image enhancement also installs its required runtime files.
- On Android Server, you can resume installing a downloaded update after dismissing the system installer. Google Play installs can update through the store.

## Before updating

- The server may restart during the update, briefly interrupting playback and background tasks.
