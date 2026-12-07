# StreamWelder Browser Extension

The StreamWelder Link Grabber is a Chromium Manifest V3 extension for Google Chrome and Opera GX, included with the StreamWelder 1.3.0 Windows x64 release.

## Features

- Detects supported network requests ending in `.m3u8`, `.mp4` or `.webm`, including supported Videa video hosts.
- Displays detected media links in the extension popup.
- Provides a floating Grabber on supported pages.
- Sends links to the running StreamWelder desktop application through the local bridge at `127.0.0.1:18473`.
- Provides enable/disable and clear-list controls.
- Supports configurable duplicate-link handling.
- Uses the StreamWelder dark purple/pink visual identity.

Automatic handoff is disabled by default. Users can choose their preferred handoff and duplicate-link behavior.

## Install from the release package

1. Download and extract the latest StreamWelder Windows x64 release.
2. Open `chrome://extensions` in Chrome or `opera://extensions` in Opera GX.
3. Enable **Developer mode**.
4. Choose **Load unpacked**.
5. Select the included `browser-extension` folder.
6. Start StreamWelder.
7. Open a page that plays a supported video format and use the extension popup or floating Grabber to inspect detected links.

## Permissions and local communication

The extension requires browser permissions to inspect supported web requests and display its page-level Grabber. The browser shows the requested permissions during installation.

The extension communicates with the desktop application through a loopback connection on the user's own computer at `127.0.0.1:18473`. Both must run in the same Windows user session.

## Notes

- The Tampermonkey userscript remains available as an alternative integration.
- The extension is included in the StreamWelder 1.3.0 release package; it is not currently published through the Chrome Web Store or Opera add-ons store.
- DRM-protected media and content protected by access restrictions are not supported.
