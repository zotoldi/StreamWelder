# StreamWelder Code Signing Policy

**Project:** StreamWelder  
**Repository:** https://github.com/zotoldi/StreamWelder  
**License:** MIT  
**Maintainer:** Zoli (GitHub: [@zotoldi](https://github.com/zotoldi))

## Purpose

This policy describes how StreamWelder source code is reviewed, built, released, and—if accepted by the SignPath Foundation program—submitted for code signing.

StreamWelder is a free and open-source Windows desktop application. All features remain available to every user at no cost. Voluntary donations, if accepted, do not unlock features or provide special privileges.

## Project roles and responsibilities

StreamWelder is currently maintained by one individual. The following responsibilities are therefore held by the same maintainer:

| Role | Responsible person | Responsibility |
|---|---|---|
| Author / Developer | Zoli (@zotoldi) | Authors and maintains the StreamWelder source code |
| Code Reviewer | Zoli (@zotoldi) | Reviews proposed changes and checks the resulting source before merge |
| Release Approver | Zoli (@zotoldi) | Approves release contents and initiates publication |
| Signing Request Approver | Zoli (@zotoldi) | Manually reviews and approves each eligible signing request in SignPath |

There is currently no separate organization, paid development team, or independent reviewer. This policy will be updated if project roles change.

## Source code and change review

- The canonical source repository is the public GitHub repository linked above.
- Changes are developed on branches and proposed through pull requests where practical.
- Changes are reviewed by the project maintainer before being merged into the stable branch.
- The stable branch and published release tags are treated as release sources.
- The project is licensed under the MIT License.

## Build and release process

- Windows x64 release builds are produced using GitHub Actions on GitHub-hosted Windows runners.
- The workflow checks out the public repository, installs the .NET SDK, and publishes the Windows application from source.
- Release packages are assembled by the workflow and published through GitHub Releases.
- Release artifacts are reviewed by the maintainer before publication.
- Each signing request will be manually reviewed. No release will be signed automatically without an authorized approval.
- The project will retain the source revision and build workflow associated with each release.

## Third-party components

The release package includes the separately developed **N_m3u8DL-RE** executable by nilaoda. It is an upstream MIT-licensed component, distributed with its license notice. StreamWelder does not claim authorship of this component. Third-party executables will not be signed using a certificate issued to StreamWelder; only eligible binaries produced from StreamWelder's own source code will be submitted for signing.

## Signing provider attribution

If StreamWelder is accepted into the SignPath Foundation program and code signing is enabled, the project will display the following attribution on its project and download pages:

> Free code signing provided by SignPath.io, certificate by SignPath Foundation

The certificate subject identifies the SignPath Foundation, not the individual project maintainer. Signing is subject to SignPath Foundation approval and its applicable terms.

## Security and user privacy

StreamWelder does not include user analytics or telemetry. The application downloads media only from URLs supplied by the user or passed to it through the user's browser integration. The browser integration communicates with the desktop application through a local loopback connection on the user's own computer. See the [Privacy Policy](PRIVACY.md) for details.

The project will disclose any future change that introduces additional data collection, remote data transfer, or system-level changes before that change is released.

## Policy changes

This policy will be updated when the project's maintainers, build process, signing provider, or privacy-relevant behavior changes.

**Last updated:** 2026-12-06
