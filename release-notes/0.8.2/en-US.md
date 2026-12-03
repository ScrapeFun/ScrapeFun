# ScrapeFun 0.8.2

Server settings now direct you to the update path for your installation.

## Fixes

- The Windows Store edition opens Microsoft Store from the tray, management window, and web settings. Microsoft Store handles automatic updates.
- Android Server lets you retry installation of a downloaded update after canceling the system installer. Installations from Google Play can finish updating in the store.
- Linux Server verifies the version you install from the web interface. Docker Server can confirm the outcome after a brief disconnect during an update.
- The manual macOS edition opens the releases page so you can download and install the update.

## Before updating

- An update may restart the server and briefly interrupt playback or background tasks. The manual macOS edition requires installing the DMG on the Mac running the server. Apple has not notarized this build.
