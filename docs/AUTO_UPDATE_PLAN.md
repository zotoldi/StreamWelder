# StreamWelder 1.4.0 – automatic update design

## Goal

Add an opt-in-by-action update flow that checks the public GitHub Releases endpoint at application startup, informs the user when a newer stable release is available, and installs it only after explicit confirmation.

The update flow must never silently interrupt downloads. Existing download behavior, queue handling, speed measurement, browser bridge, and user settings must remain unchanged.

## Current baseline (main)

- Desktop app: .NET 10 Windows Forms, self-contained Windows x64.
- Current application version: 1.3.0 (currently declared in the project file and repeated in the main window caption/header).
- Public release repository: https://github.com/zotoldi/StreamWelder
- Release packaging: GitHub Actions workflow `.github/workflows/build-windows.yml`.
- Settings and history are currently stored beside the application executable.
- Closing the application while downloads are active currently requires confirmation and terminates those downloads. The updater must not use that path to force an update.

## Proposed user experience

1. On startup, start a non-blocking update check after the main window is ready.
2. Query the latest non-draft, non-prerelease GitHub Release. Compare its semantic version with the running application version.
3. If there is no newer stable release, show nothing by default. Network/API failures are non-fatal and must not prevent the downloader from starting.
4. If a newer version exists, show its version, publication date, release notes, and an **Update / Later** choice.
5. Choosing **Later** leaves the application untouched; the user can check again from a menu/button.
6. Choosing **Update** while downloads are active must not terminate them. Explain that installation can begin only after the active queue is idle, then offer **Wait for downloads / Cancel update**.
7. Once all active and queued tasks have finished, download the matching Windows x64 ZIP to a temporary update directory.
8. Verify the archive using the SHA-256 digest published for the release asset (or a trusted checksum asset if GitHub does not expose a digest). Reject missing or mismatched integrity data; never execute an unverified package.
9. Extract to a staging directory and validate required package entries before installation.
10. Launch a small external updater helper, pass only validated local paths and the target process ID, then close the application cleanly. The helper waits for the application process to exit before replacing application files.
11. Preserve user data: settings, download history, user-selected output files, logs needed for diagnosis, and any user-created files must not be deleted or overwritten.
12. Relaunch StreamWelder after a successful update and clean up temporary staging files. On failure, retain the previous working installation and show a useful error.

## Safety and compatibility requirements

- HTTPS only; use the official repository's Releases API and assets.
- Stable releases only; do not install prereleases unless a future explicit setting is added.
- Validate repository identity, asset name, architecture, archive structure, and SHA-256 before installation.
- Do not run downloaded scripts or binaries before integrity validation.
- Never overwrite the currently running executable in-process.
- Do not start installation while any download is queued or active.
- Respect cancellation and allow the user to defer indefinitely.
- Handle rate limits, offline mode, timeouts, malformed release metadata, missing assets, insufficient disk space, locked files, and failed relaunch gracefully.
- Keep the existing download engine and speed-measurement code untouched.
- Do not require administrator privileges for a per-user installation. If the application is installed in a protected directory, explain that manual installation may be required.
- Do not automatically migrate or delete settings/history as part of the update.

## Implementation progress

- [x] Milestone 1: non-blocking startup check against the latest stable GitHub Release.
- [x] Manual **Check updates** action.
- [x] Hungarian and English update prompts with version, publication date, and release notes.
- [x] No-update and network-error behavior; the startup check fails silently and never blocks downloads.
- [x] Milestone 2: download the Windows x64 package and verify its SHA-256 digest.
- [x] Milestone 3: wait for queued and active downloads to finish before installation.
- [x] Milestone 3: extract the verified archive into a validated staging directory.
- [x] Milestone 3: launch a separate updater helper after the application exits.
- [x] Milestone 3: back up replaced files and roll back if replacement fails.
- [x] Preserve settings, history, logs, output files, and unrelated user files by updating package files in place without deleting unknown files.

The first three milestones now detect a stable update, ask for confirmation, wait for the queue to become idle, download the exact versioned Windows x64 ZIP, verify its size and SHA-256 digest, validate archive paths and required files, and install through a separate helper process. The helper waits for the main application to exit, backs up every replaced file, and restores backups if replacement fails. It does not delete files that are absent from the package, so settings, history, output files, logs, and unrelated user files remain untouched. The helper is included in future release packages.

## Implementation sequence

1. Add a small update service for release metadata lookup, semantic version comparison, asset selection, download, and SHA-256 verification.
2. Add a localized update prompt and a manual **Check for updates** action.
3. Add a queue-idle gate that waits for both queued and active tasks to reach zero; never call the current forced-exit path to make room for an update.
4. Add a dedicated updater helper or narrowly scoped helper process for post-exit file replacement.
5. Update the Windows x64 release workflow to produce a versioned package and publish release assets with integrity metadata.
6. Add tests for version comparison, release selection, malformed metadata, hash mismatch, cancellation, and update deferral.
7. Run the existing download regression checks, especially parallel downloads, speed/average-speed reporting, browser bridge handoff, and interrupted-download behavior.

## Out of scope for the first update milestone

- Silent/background installation.
- Automatic installation without user confirmation.
- Prerelease/nightly updates.
- Forced updates or deadlines.
- Changes to download engine behavior or speed calculations.
- Cloud-hosted settings or telemetry.

## Acceptance criteria

- Startup check never delays or blocks the downloader UI.
- No update is offered when the running version is current or newer.
- The user can defer an update.
- Active or queued downloads are never interrupted by the updater.
- A bad/missing checksum prevents installation.
- A failed update leaves the previous application usable.
- User settings and download history survive an update.
- Both Hungarian and English UI strings are provided.
- Existing download and speed measurement behavior passes regression testing.
