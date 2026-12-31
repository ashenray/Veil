# Security Policy

## Reporting a Vulnerability

If you discover a security issue in **Veil**, please report it privately using GitHub's **[Private Vulnerability Reporting](https://github.com/ashenray/Veil/security/advisories/new)** or open a minimal issue requesting private contact—please do not disclose exploit details publicly before a fix is available.

## Privacy & Permissions Guarantee

- **Zero sensitive permissions:** Veil uses only standard AppKit `NSStatusItem` mechanics and never requests Screen Recording or Accessibility permissions.
- **Zero telemetry:** Veil collects no usage data. The only outbound network request is an optional, read-only check against GitHub Releases (`api.github.com/repos/ashenray/Veil/releases/latest`) to notify you of updates.
- **Verifiable builds:** Official release binaries are built cleanly on GitHub-hosted runners directly from this repository's tagged source (`SHA256SUMS.txt` and GitHub Build Provenance attestations included starting with future releases).
