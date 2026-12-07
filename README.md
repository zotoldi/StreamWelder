# StreamWelder 1.3.0

StreamWelder is a native .NET 10 WinForms video download manager for Windows 10/11, with integrated browser media detection and desktop handoff.

## Features

- M3U8/HLS downloads powered by the N_m3u8DL-RE engine
- Direct MP4 and WEBM downloads
- Native Chromium Manifest V3 extension for Chrome and Opera GX
- Browser media detection for M3U8, MP4 and WEBM requests
- Extension popup and floating Grabber
- Optional extension-to-desktop handoff, disabled by default
- Duplicate-link handling preferences
- Tampermonkey Link Grabber remains available as an alternative
- Download queue management, reordering, multi-selection and parallel downloads
- Download percentage, downloaded/total size and speed indicators when the server provides the required information
- Hungarian and English user interface
- Persistent download settings and output folder
- Automatic cleanup of temporary files after interrupted downloads

## Requirements

- Windows 10 or Windows 11, 64-bit
- Chrome or Opera GX for the native browser extension, or Tampermonkey in a supported browser for userscript integration

The Windows x64 N_m3u8DL-RE engine is bundled with the StreamWelder package. No separate download is required.

## Installation

1. Extract the StreamWelder 1.3.0 Windows x64 ZIP to a writable folder.
2. Run `StreamWelder.exe`.
3. For native browser integration, load the included `browser-extension` folder as an unpacked extension in Chrome or Opera GX.
4. Alternatively, install the included `StreamWelder_Watcher.user.js` file in Tampermonkey.
5. Follow the included Tampermonkey installation guide:
   - Hungarian: `TAMPERMONKEY_INSTALL_HU.html`
   - English: `TAMPERMONKEY_INSTALL_EN.html`

The guides walk through installing Tampermonkey, installing the StreamWelder Link Grabber userscript, and enabling Chrome's **Allow User Scripts** setting.

No additional installation is needed for direct MP4/WEBM downloads or the M3U8/HLS engine. Settings are stored in the application folder, so extract StreamWelder somewhere your Windows user account can write to.

## Third-party components and licenses

StreamWelder includes the following separately developed component:

- **N_m3u8DL-RE v0.6.0-beta** by nilaoda. Original project: [GitHub](https://github.com/nilaoda/N_m3u8DL-RE). Licensed under the MIT License. The complete license text is included in the package as `N_m3u8DL-RE-LICENSE.txt`.

N_m3u8DL-RE is an unmodified third-party component distributed by its original author. The StreamWelder project does not claim authorship or maintenance of that component.

## Known limitations

- File size and percentage progress are shown only when the server makes the full file size available.
- Some websites do not expose their media URLs in a way that the Link Grabber can detect.
- Full migration of download history from the previous PowerShell version is not included in this release.
- DRM-protected content and content protected by other access restrictions are not supported.
- Only download content you are authorized to access and download under applicable rules.

## Privacy

StreamWelder does not include user analytics or telemetry. Media URLs are processed locally and used to retrieve content requested by the user. The Tampermonkey integration communicates with the desktop application through a local loopback connection on the user's computer. See the [Privacy Policy](PRIVACY.md) for details.

## Code signing

The project is preparing an application to the SignPath Foundation code signing program. Code signing is not yet active for the published 1.3.0 release and is subject to acceptance by the SignPath Foundation program.

The project's signing process and responsible roles are documented in the [Code Signing Policy](docs/CODE_SIGNING_POLICY.md).

If accepted and signing is enabled, the project will display this attribution on its download pages:

> Free code signing provided by SignPath.io, certificate by SignPath Foundation

## Bugs and suggestions

Open an issue on [GitHub Issues](https://github.com/zotoldi/StreamWelder/issues) and include the application log whenever possible.
