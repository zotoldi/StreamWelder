# StreamForge 1.0.0

A Windows PowerShell-based M3U8 download manager with Tampermonkey integration.

## Features
- Receive M3U8 links from the Tampermonkey userscript
- Add direct M3U8 links manually
- Queue and reorder download jobs
- Configure download threads and parallel jobs
- View download speed and estimated remaining time
- Download history and categorized error details
- Persist settings and interrupted-job information
- Hungarian and English interface

## Requirements
- Windows 10/11
- Windows PowerShell 5.1
- Tampermonkey in a supported Chromium-based browser
- N_m3u8DL-RE Windows x64 release

## Download engine
StreamForge does not bundle N_m3u8DL-RE. Download it from the [official releases page](https://github.com/nilaoda/N_m3u8DL-RE/releases), extract `N_m3u8DL-RE.exe`, and place it next to `StreamForge.ps1`.

The engine is a separate project with its own license and release cycle. StreamForge currently looks for the executable in its own folder and does not automatically replace or update it.

## Installation
1. Download and extract the StreamForge release.
2. Download the Windows x64 N_m3u8DL-RE release as described above.
3. Place `N_m3u8DL-RE.exe` next to `StreamForge.ps1`.
4. Install `StreamForge_Tampermonkey.user.js` in Tampermonkey.
5. Start `StreamForge_inditas.bat`.

## Limitations
- StreamForge is intended for accessible, conventional M3U8 streams.
- It does not bypass DRM or access restrictions.
- Some websites do not expose an M3U8 URL to the userscript.
- Only download content you are authorized to access and save.

## Updates
The automatic updater is not included in 1.0.0. It is planned for a future release.

## Support
Please report bugs and feature requests through GitHub Issues.
