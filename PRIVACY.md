# StreamWelder Privacy Policy

**Effective date:** 2026-12-06  
**Project:** StreamWelder  
**Repository:** https://github.com/zotoldi/StreamWelder  
**Maintainer:** Zoli (GitHub: [@zotoldi](https://github.com/zotoldi))

## Summary

StreamWelder is a free and open-source Windows desktop application. It does not contain user analytics, advertising trackers, or telemetry that sends usage statistics to the project maintainer.

The application processes media URLs that the user enters or chooses to send from the browser integration. Those URLs are used to download the requested media.

## Information processed on the user's device

Depending on how the user operates the software, StreamWelder may process:

- Media URLs entered directly by the user or forwarded from the browser integration.
- Page title and request metadata (such as referer, origin, and user-agent) supplied by the browser integration when available and needed for a download.
- Download settings, task state, local logs, and download history.

Settings, logs, and download history are stored locally in the application's folder or the user-selected download folder. They are not automatically uploaded to the project maintainer.

## Browser integration and local communication

The released StreamWelder 1.2.0 package includes the StreamWelder Tampermonkey userscript.

The userscript detects supported media URLs on pages where the user has enabled it. When a user sends a detected link to StreamWelder, the userscript communicates with the desktop application through a local HTTP listener bound to `127.0.0.1` on port `18473`. This communication stays on the user's own computer; it is not a transfer to the StreamWelder maintainer or to a third-party analytics service.

The userscript may pass the selected media URL and related page/request metadata to the local desktop application so that the download can be started.

## Network connections made for downloads

When a user starts a download, StreamWelder and its bundled N_m3u8DL-RE engine connect to the media host or hosts specified by the supplied media URL. Depending on the media source, the downloader may request playlists, media segments, keys, or related resources required by that source.

These requests are necessary to retrieve the content requested by the user. The destination servers may independently receive ordinary connection information such as the user's IP address and HTTP request headers. Their handling of that information is governed by their own privacy policies.

## Updates and project website

The released 1.2.0 application does not currently perform automatic update checks or send usage data to GitHub. Users may visit the public GitHub repository and releases page themselves.

The project may introduce an update-check feature in a future version. If that happens, this policy will be updated to explain the data and network requests involved before that feature is released.

## Data sharing and retention

The project maintainer does not receive users' download URLs, settings, logs, or download history through the application. StreamWelder does not operate a user account service or a central server for collecting this information.

Users control local files created by the application and can delete them from their device.

## Third-party software

StreamWelder bundles N_m3u8DL-RE, a separately developed open-source downloader component. When used, that component makes network requests needed to retrieve the media selected by the user. See the project's README and the included third-party license notice for component details.

## Contact

For privacy questions or to report a concern, open an issue in the public repository:

https://github.com/zotoldi/StreamWelder/issues

## Changes to this policy

This policy may be updated when StreamWelder's behavior changes. The current version will be published in the project's public repository.
