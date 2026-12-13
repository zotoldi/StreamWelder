# StreamWelder 1.4.0

StreamWelder is a free, open-source Windows video download manager built with .NET 10 and Windows Forms. It supports M3U8/HLS, MP4 and WEBM downloads, with native Chromium browser integration for Google Chrome and Opera GX.

## Features

- M3U8/HLS downloads powered by the bundled N_m3u8DL-RE engine
- Direct MP4 and WEBM downloads
- Native Chromium Manifest V3 extension for Google Chrome, Microsoft Edge and Opera GX
- Browser media detection for M3U8, MP4 and WEBM requests, including supported Videa media URLs
- Extension popup and floating Grabber
- Optional extension-to-desktop handoff; automatic handoff is disabled by default
- Duplicate-link handling preferences
- Tampermonkey Link Grabber remains available as an alternative integration
- Download queue management, reordering, multi-selection and parallel downloads
- Download percentage, downloaded/total size and speed indicators when the server provides the required information
- Hungarian and English desktop user interface
- Persistent download settings and output folder
- Temporary-file cleanup after interrupted downloads

## Requirements

- Windows 10 or Windows 11, 64-bit
- Google Chrome, Microsoft Edge or Opera GX for the native browser extension
- Alternatively, Tampermonkey in a supported browser for userscript integration

The Windows x64 N_m3u8DL-RE engine is bundled with the release package. No separate engine download is required.

## Updating from 1.3.0

The automatic updater is introduced in version 1.4.0. Because StreamWelder 1.3.0 does not contain the update checker, users currently running 1.3.0 must perform this first update manually:

1. Close StreamWelder.
2. Download the latest Windows x64 ZIP from [GitHub Releases](https://github.com/zotoldi/StreamWelder/releases).
3. Make a backup of the existing StreamWelder folder.
4. Extract the new package into the same folder as the existing installation and allow Windows to replace the application files. Do not delete the folder first; keeping it preserves local settings and other files that are not part of the release package.
5. Start the new `StreamWelder.exe`. Future stable releases can then be checked and installed from inside the application.

If you prefer a clean installation, extract the package to a new writable folder and configure the application again.

## Installation

1. Download the latest Windows x64 package from [GitHub Releases](https://github.com/zotoldi/StreamWelder/releases).
2. Extract the ZIP to a folder where your Windows user account has write permission.
3. Run `StreamWelder.exe`.
4. For native browser integration, open the browser's extension page (`chrome://extensions` in Chrome or `opera://extensions` in Opera GX), enable **Developer mode**, choose **Load unpacked**, and select the included `browser-extension` folder.
5. Copy the extension ID shown by the browser, then run `install-native-host.ps1` from the extracted application folder with `-ChromeExtensionId "YOUR_EXTENSION_ID"` (add `-EdgeExtensionId` or `-OperaExtensionId` when applicable).
6. Restart the browser. The Native Messaging host will start StreamWelder automatically when the extension sends its first link.
7. Alternatively, install `StreamWelder_Watcher.user.js` in Tampermonkey; the userscript remains available as a fallback.
8. The package includes Hungarian and English setup guides for both integrations.

Settings are stored locally in the application folder. Extract the application to a writable location.

## Third-party components and licenses

StreamWelder bundles **N_m3u8DL-RE v0.6.0-beta** by nilaoda. The original project is available at [github.com/nilaoda/N_m3u8DL-RE](https://github.com/nilaoda/N_m3u8DL-RE) and is licensed under the MIT License. The complete license text is included as `N_m3u8DL-RE-LICENSE.txt`.

N_m3u8DL-RE is a separately developed third-party component. StreamWelder does not claim authorship or maintenance of that component.

## Known limitations

- File size and percentage progress are shown only when the server makes the full file size available.
- Some websites do not expose media URLs in a way that the browser integrations can detect.
- Full migration of download history from the previous PowerShell version is not included.
- DRM-protected media and content protected by access restrictions are not supported.
- Only download content you are authorized to access and download under applicable rules.

## Privacy

StreamWelder does not include user analytics or telemetry. Media URLs, settings, logs and download history are processed locally. The Manifest V3 browser extension communicates with the desktop application through Native Messaging and a current-user-only Windows named pipe. The legacy Tampermonkey userscript continues to use the local loopback bridge. See [PRIVACY.md](PRIVACY.md).

## Code signing

Code signing is not enabled for the 1.3.0 release. The project is preparing an application to the SignPath Foundation code signing program; acceptance and activation are not guaranteed.

The project's signing process and responsible roles are documented in [docs/CODE_SIGNING_POLICY.md](docs/CODE_SIGNING_POLICY.md).

## Bugs and suggestions

Please open an issue on [GitHub Issues](https://github.com/zotoldi/StreamWelder). Include the application log when relevant, but remove any private media URLs or personal information first.
