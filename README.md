# StreamWelder 1.0.0

StreamWelder is a Windows PowerShell-based M3U8 download manager with Tampermonkey integration.

## Features

- Receives M3U8 URLs from the Tampermonkey userscript
- Manually add direct M3U8 links
- Manage and reorder multiple download tasks
- Configurable download threads and parallel tasks
- Download speed and estimated time remaining
- Download history and error information
- Persistent settings and interrupted-task recovery
- Hungarian and English user interface

## Requirements

- Windows 10/11
- Windows PowerShell 5.1
- Opera or another Chromium-based browser with the Tampermonkey extension
- N_m3u8DL-RE for Windows x64

## Obtaining the download engine

StreamWelder does not include the N_m3u8DL-RE executable. It is a separate project with its own license and releases.

1. Open the [official N_m3u8DL-RE Releases page](https://github.com/nilaoda/N_m3u8DL-RE/releases).
2. Select the Windows x64 package.
3. Extract `N_m3u8DL-RE.exe`.
4. Copy it into the StreamWelder folder, next to `StreamWelder.ps1`.

StreamWelder currently looks for `N_m3u8DL-RE.exe` in its own folder. The download engine is not updated automatically; compatibility should be tested before switching to a newer engine version.

N_m3u8DL-RE is a separate project. Check its [official repository](https://github.com/nilaoda/N_m3u8DL-RE) for its license, releases, and terms of use.

## Installation

1. Download and extract the StreamWelder release to a folder of your choice.
2. Obtain the N_m3u8DL-RE engine by following the instructions above.
3. Copy `N_m3u8DL-RE.exe` into the StreamWelder folder.
4. Install `StreamWelder_Watcher.user.js` in Tampermonkey.
5. Launch the application using `StreamWelder_Launch.bat`.

The application stores its settings, download history, and interrupted-task information in its own folder.

## Important limitations

- StreamWelder is designed to handle standard, accessible M3U8 streams.
- It does not support downloading DRM-protected content or content protected by other access restrictions.
- Some websites do not expose their M3U8 URLs to the watcher.
- Only download content that you are authorized to access and download under the applicable rules.

## Updates

The built-in automatic updater is not available in version 1.0.0. An update system for future releases will be developed and tested separately.

## Reporting issues

For bug reports or feature suggestions, open a GitHub Issue in the StreamWelder repository.
