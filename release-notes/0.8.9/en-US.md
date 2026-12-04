# ScrapeFun 0.8.9

Docker Server 0.8.9 improves video hardware acceleration, Jellyfin client compatibility, and recovery from failed web updates.

## Improvements

- In Advanced settings under Video transcoding, the server hardware test shows which decoder and encoder the server selected. You can also run the hardware checks again.
- Reduced server overhead when loading home recommendations and paging through large libraries.
- About & Support shows the installed version, the available version, and installation progress. After reconnecting, you can see the result of the same update. The new updater creates a recovery point before installation. If the new version fails to start properly, the updater attempts to restore the prior version, data, and deployment configuration, and shows the recovery result in the web interface.

## Fixes

- Fixed an issue that could prevent NVIDIA hardware decoding and encoding from being detected on Windows Docker Desktop with WSL2. This release also improves transcoding compatibility for 10-bit and 12-bit HEVC, with software transcoding available when the hardware cannot handle the format.
- Web playback restores the previous session if switching bitmap subtitles fails. A paused video stays paused when playback recovers from an HLS error.
- Improved direct play, transcoding, and resume compatibility for Jellyfin clients.

## Before updating

- Updating restarts the server and may briefly interrupt playback and background tasks. Recovery protection is available once this release's Docker updater is active.
- If you pass a GPU through with additional Compose files, keep them in the deployment directory where the updater can access them.
