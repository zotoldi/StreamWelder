# StreamWelder

**StreamWelder 1.0.0** is a Windows PowerShell-based M3U8 download manager with a Tampermonkey browser watcher.

## Features

- Detect M3U8 URLs in supported browser pages with the Tampermonkey Watcher
- Send a selected M3U8 URL to the desktop application
- Add direct M3U8 links manually
- Queue, reorder, and manage download tasks
- Configure threads per video and parallel downloads
- Monitor download progress, current speed, average speed, and estimated time remaining
- Browse download history and categorized error details
- Save application settings and recover information about interrupted tasks
- English and Hungarian interface

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1
- Opera or another supported Chromium-based browser
- Tampermonkey browser extension
- N_m3u8DL-RE for Windows x64

## Download engine

StreamWelder does **not** include the N_m3u8DL-RE executable.

1. Visit the [official N_m3u8DL-RE releases page](https://github.com/nilaoda/N_m3u8DL-RE/releases).
2. Download and extract the Windows x64 release.
3. Copy `N_m3u8DL-RE.exe` into the StreamWelder application folder, next to `StreamWelder.ps1`.

N_m3u8DL-RE is a separate project with its own license and release cycle. StreamWelder does not automatically update the download engine. Check the upstream project for its terms and documentation.

## Installation

1. Download and extract the StreamWelder package.
2. Place `N_m3u8DL-RE.exe` in the same folder as `StreamWelder.ps1`.
3. Install `StreamWelder_Watcher.user.js` in Tampermonkey.
4. Launch the application with `StreamWelder_Launch.bat`.

The application stores its settings and download history in its application folder.

## Limitations

- StreamWelder is intended for standard M3U8 streams that are accessible to the user.
- It does not bypass DRM, authentication, paywalls, or other access restrictions.
- Some websites may not expose an M3U8 URL in a way the Watcher can detect.
- Expiring URLs, cookies, authentication, and special request headers may affect whether a stream can be downloaded.
- Only download content you are authorized to access and save.

## Updates

Version 1.0.0 does not include an in-app automatic updater. Future releases will be published through this GitHub repository.

## Support

Please report bugs and request features through [GitHub Issues](https://github.com/zotoldi/StreamForge/issues).
