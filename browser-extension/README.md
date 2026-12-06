# StreamWelder Browser Extension

The StreamWelder Link Grabber is a Chromium Manifest V3 extension for Google Chrome and Opera GX.

## Current MVP

- Detects network requests ending in `.m3u8`, `.mp4`, or `.webm`, including Videa video hosts.
- Shows detected media URLs in the extension popup.
- Sends detected links to the running StreamWelder desktop application through its loopback bridge at `127.0.0.1:18473`.
- Provides an enable/disable switch and a clear-list action.
- Uses the existing StreamWelder dark purple/pink visual identity.

## Install for testing

1. Extract the StreamWelder Windows x64 package.
2. Open `chrome://extensions` in Chrome or `opera://extensions` in Opera GX.
3. Enable **Developer mode**.
4. Choose **Load unpacked**.
5. Select the included `browser-extension` folder.
6. Start StreamWelder, then open a page that plays a supported video format.
7. Open the StreamWelder extension popup to inspect detected links.

The extension requires access to web requests on visited sites so it can identify media URLs. The browser displays this permission during installation.

## Notes

- Keep the Tampermonkey userscript available as a fallback until the extension has been tested on the same sites and browsers.
- This is an initial development build, not a store-published release.
- The extension and desktop bridge must be running in the same Windows user session.
- DRM-protected media and content protected by access restrictions are not supported.
