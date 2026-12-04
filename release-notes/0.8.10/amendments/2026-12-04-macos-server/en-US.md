# ScrapeFun 0.8.10

macOS Server 0.8.10 improves hardware diagnostics in the web interface, library loading, and Jellyfin playback.

## Improvements

- In Advanced settings under Video transcoding, view the server's selected hardware decoder and encoder and rerun the hardware checks.
- Reduced server overhead when loading home recommendations and paging through large libraries.
- Improved direct play, transcoding, and resume compatibility for Jellyfin clients. Web playback also preserves pause after recovering from an HLS error.

## Before updating

- The manual DMG requires Apple Silicon and macOS 27.0 or later. It is not notarized by Apple, and macOS may ask for confirmation on first launch.
- Back up your data and stop the existing server before downloading and installing the DMG from the product's Releases page.
