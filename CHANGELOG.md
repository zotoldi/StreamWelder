# Changelog

## 1.3.0 – browser integration and localization

- Added a native Chromium Manifest V3 browser extension for Chrome and Opera GX.
- Added detection of M3U8, MP4 and WEBM media requests by the browser extension.
- Added the extension popup and floating Grabber, with saved floating-button position.
- Added optional handoff from the extension to the desktop application; automatic handoff is off by default.
- Added duplicate-link handling preferences for asking, allowing or rejecting repeated links.
- Kept the Tampermonkey Link Grabber available as an alternative browser integration.
- Expanded Hungarian and English localization across the desktop application's interface, download states and error messages.
- Added multi-selection of download tasks.
- Improved task-list selection behavior while the list refreshes.

## 1.2.0 – first .NET release

- Replaced the previous PowerShell interface with a native .NET 10 / Windows Forms application.
- Integrated the N_m3u8DL-RE engine for M3U8/HLS downloads.
- Bundled the official N_m3u8DL-RE v0.6.0-beta Windows x64 release with its MIT license.
- Added direct MP4 and WEBM downloads.
- Added full file-size probing and percentage progress for MP4/WEBM when supported by the server.
- Added download speed indicators.
- Added Hungarian and English user interfaces.
- Updated Tampermonkey Link Grabber 1.9.1 to detect MP4, WEBM, M3U8 and Videa media URLs.
- Added download queue management, parallel tasks, cancellation and temporary-file cleanup.
- Added persistent settings and output folder.

### Known limitations

- Full migration of download history from the previous PowerShell version is not yet available.
- Percentage progress cannot be displayed when the server hides the total file size.

## 1.1.0 – development preview

- Added direct MP4 and Videa WebM downloads alongside the previously tested HLS/M3U8 support.
- Made the Link Grabber draggable and persisted its position per website.
- Extended task removal to completed, failed and cancelled items.
- Added GitHub homepage button and “FORGED TOGETHER.” branding.

## 1.0.0

- First public release.
- Based on StreamWelder 2.2.1.2, tested by the user.
- The download engine was installed separately from the official N_m3u8DL-RE Releases page.
