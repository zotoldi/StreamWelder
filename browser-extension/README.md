# StreamWelder Browser Extension

The StreamWelder Link Grabber is a Chromium Manifest V3 extension for Google Chrome, Microsoft Edge and Opera GX.

## How it works

- Detects supported media URLs from browser network requests: `.m3u8`, `.mp4`, `.webm`, and supported Videa hosts.
- Shows detected media URLs in the extension popup and floating grabber.
- Sends selected links to the StreamWelder desktop application through Chrome Native Messaging.
- The Native Messaging host forwards messages to the desktop application over a Windows named pipe restricted to the current Windows user.
- The extension does not require Tampermonkey or a localhost HTTP permission.

## Install for development

1. Build and publish both `StreamWelder.App` and `StreamWelder.NativeHost` into the same output directory.
2. Load the `browser-extension` directory as an unpacked extension from `chrome://extensions`.
3. Register the Native Messaging host for the extension ID using the included `install-native-host.ps1` script (see the repository's Windows installation instructions).
4. Start StreamWelder or select a detected media URL. The Native Messaging host can start the desktop application if it is not already running.

## Store submission notes

- The final extension ID assigned by the Chrome Web Store must be added to the Native Messaging host manifest's `allowed_origins`.
- The Windows installer must register the Native Messaging host manifest under the browser's Native Messaging registry key.
- The extension requests broad website access because media URLs must be observed across supported sites. This purpose must be clearly explained in the store listing and privacy disclosure.
- DRM-protected media and content protected by access restrictions are not supported. Users must have the right to download the media they submit.

This is a development build. Store publication is not complete until the extension ID, installation flow, privacy disclosures, and browser review requirements have been verified.
