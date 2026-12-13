# StreamWelder Browser Extension

The StreamWelder Link Grabber is a Chromium Manifest V3 extension for Google Chrome, Microsoft Edge and Opera GX.

## How it works

- Detects supported media URLs from browser network requests: `.m3u8`, `.mp4`, `.webm`, and supported Videa hosts.
- Shows detected media URLs in the extension popup and floating grabber.
- Sends selected links to the StreamWelder desktop application through Chrome Native Messaging.
- The Native Messaging host forwards messages to the desktop application over a Windows named pipe restricted to the current Windows user.
- The extension does not require Tampermonkey or localhost HTTP access for handoff.

## Development installation

1. Publish `src/StreamWelder.App/StreamWelder.App.csproj` and `src/StreamWelder.NativeHost/StreamWelder.NativeHost.csproj` into the same Windows x64 output directory.
2. Load this directory as an unpacked extension from `chrome://extensions`.
3. Register the Native Messaging host for the extension ID with the included `install-native-host.ps1` script.
4. Start StreamWelder or send a detected media URL. The host can start the desktop application if it is not already running.

## Store submission requirements

- The final extension ID assigned by the Chrome Web Store must be registered in the Native Messaging host manifest's `allowed_origins`.
- The Windows installer must register the Native Messaging host manifest under the browser's Native Messaging registry key.
- Broad website access is requested because the extension observes media requests across supported sites. The store listing and privacy disclosure must clearly explain this function.
- DRM-protected media and content protected by access restrictions are not supported. Users must have the right to download media they submit.

This is a development build. Publication is not complete until the store extension ID, installation flow, privacy disclosures, and browser review requirements have been verified.
