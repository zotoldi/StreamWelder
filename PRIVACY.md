# StreamWelder Privacy Policy

**Effective date:** 2026-12-07  
**Project:** StreamWelder  
**Repository:** https://github.com/zotoldi/StreamWelder

## Summary

StreamWelder is a free and open-source Windows desktop application. It does not include project-operated analytics, advertising trackers, or telemetry that sends usage statistics to the project maintainer.

The application processes media URLs that the user enters or chooses to send from a browser integration. Those URLs are used to download the requested media.

## Information processed on the user's device

Depending on how the software is used, StreamWelder and its browser integrations may process media URLs, page titles and request metadata needed for downloads, download settings, task state, local logs, download history, browser-extension preferences, detected-link lists and floating Grabber position. These items are used locally and are not automatically uploaded to the project maintainer.

## Browser integration and local communication

StreamWelder 1.4.0 supports two browser-integration methods:

- **Native Chromium Manifest V3 extension:** for Google Chrome, Microsoft Edge and Opera GX. It detects supported media requests and communicates with the desktop application through the browser's Native Messaging API. A small local Native Messaging host forwards the message to the desktop application over a Windows named pipe restricted to the current Windows user. No media URLs are sent to the StreamWelder maintainer.
- **Tampermonkey userscript:** remains available as an alternative and communicates with the desktop application through the legacy loopback bridge at `127.0.0.1:18473`.

The extension requests browser permissions needed to inspect supported web requests and display its page-level Grabber. The browser presents the relevant permissions during installation. Detected media links and related request metadata may be passed to the local desktop application when the user chooses to hand them off.

The Native Messaging communication and named pipe are local to the user's computer. The legacy loopback communication used by the Tampermonkey userscript is also local. Neither method transfers media URLs to the StreamWelder maintainer or to a project-operated analytics service. Automatic handoff is disabled by default; users can choose how duplicate links are handled.

## Network connections made for downloads

When a user starts a download, StreamWelder and its bundled N_m3u8DL-RE engine connect to the media host or hosts specified by the supplied media URL. Depending on the media source, the downloader may request playlists, media segments, keys or related resources. Destination servers may independently receive ordinary connection information such as the user's IP address and HTTP request headers; their handling of that information is governed by their own privacy policies.

## Updates and project website

The 1.3.0 release does not send usage data to GitHub or to the project maintainer. Users can visit the public repository and releases page themselves. Any future update-check functionality will be documented here if and when it is introduced.

## Data sharing and retention

The project maintainer does not receive users' download URLs, settings, logs or download history through the application. StreamWelder does not operate a user account service or a central server for collecting this information. Users control local files created by the application. Browser extension preferences and detected-link state are stored using the browser's extension storage.

## Third-party software

StreamWelder bundles N_m3u8DL-RE, a separately developed open-source downloader component. When used, that component makes network requests needed to retrieve the media selected by the user. See the README and included third-party license notice for details.

## Contact

For privacy questions or to report a concern, open an issue at https://github.com/zotoldi/StreamWelder/issues.

## Changes to this policy

This policy may be updated when StreamWelder's behavior changes. The current version is published in the project's public repository.
