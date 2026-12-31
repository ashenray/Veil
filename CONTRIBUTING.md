# Contributing to Veil

Contributions, bug reports, and macOS compatibility feedback are welcome!

## Reporting Issues

- **Bug reports:** Use the [Bug Report](https://github.com/ashenray/Veil/issues/new?template=bug_report.yml) template and include your macOS version, Mac model (notched MacBook / desktop Mac), and display setup.
- **General Q&A & ideas:** Use [GitHub Discussions](https://github.com/ashenray/Veil/discussions).

## Building Locally

Requires Xcode Command Line Tools (`xcode-select --install`):
```zsh
./build.sh
```

## Design Principles

1. **Zero sensitive permissions:** Do not introduce features that require Screen Recording (e.g., floating icon-capture bars) or Accessibility permissions.
2. **Zero third-party dependencies:** Pure Swift / SwiftUI / AppKit targeting macOS 12+ (Universal Binary).
3. **Localization parity:** Keep `Resources/en.lproj`, `Resources/zh-Hans.lproj`, and `Resources/zh-Hant.lproj` keys identical.
4. **Verify before opening a PR:** Run `./build.sh` and `plutil -lint Info.plist Resources/*/Localizable.strings` locally; CI verifies every pull request automatically.
