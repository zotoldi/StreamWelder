# Changelog

## 1.4.0 – automatic updates and task-list stability

- Added a stable-release update checker with Hungarian and English notifications.
- Added a separate updater helper to safely replace application files after the main application closes.
- Verify downloaded release packages against the GitHub-provided SHA-256 digest before installation.
- Added update staging and archive validation, including path traversal, symbolic-link, file-count and size checks.
- Added backup and rollback handling so an unsuccessful update can restore the previous application.
- Wait for active and queued downloads to finish before applying an update.
- Preserve user settings, download history, output folder and logs during updates.
- Fixed completed download tasks not repainting immediately in the task list.
- Reduced task-list flickering by repainting only rows whose visible content changes.
- Preserved task selection and multi-selection behavior.

### Known limitations

- Rare residual task-list flickering may still occur; a full task-list redesign is deferred to version 2.0.
- Updating from version 1.3.0 to 1.4.0 must be done manually because version 1.3.0 does not include the update checker. Subsequent stable updates can use the built-in updater.
- Code signing is not yet enabled.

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
