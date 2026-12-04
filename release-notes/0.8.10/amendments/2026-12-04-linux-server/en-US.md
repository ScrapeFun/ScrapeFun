# ScrapeFun 0.8.10

Linux Server 0.8.10 improves hardware diagnostics in the web interface, library loading, and Jellyfin playback.

## Improvements

- In Advanced settings under Video transcoding, view the server's selected hardware decoder and encoder and rerun the hardware checks.
- Reduced server overhead when loading home recommendations and paging through large libraries.
- Improved direct play, transcoding, and resume compatibility for Jellyfin clients. Web playback also preserves pause after recovering from an HLS error.

## Before updating

- The native package is for Linux amd64. The update restarts the server. Back up your data before installing.
- If the web interface asks you to update the host management tools, run the current Linux Server installer on the host and retain the existing configuration and data directory.
