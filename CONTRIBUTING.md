# Contributing to Samogon

Samogon aims to stay small, native, performant, and strictly air-gapped (Zero-Trust).
Contributions are accepted under GPL-3.0-or-later unless stated otherwise.

## Getting started

You need macOS 14 or newer, Apple Silicon and the Xcode Command Line Tools.
The project builds with `build.sh`, without an Xcode project or external package dependencies. `Package.swift` supports editor indexing.

```sh
git clone https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS.git
cd "Samogon-Swiss-Knife-for-MacOS"
./build.sh --dev
./build/SamogonDeveloper --selftest
./build.sh --test
```

To install and launch the application, run:
```sh
./build.sh --install
```

### Stable signing

Builds automatically use a local signing identity to ensure macOS Accessibility, Screen Recording, and IOKit permissions persist across updates.

## Scope and implementation

* **Zero-Trust Rule:** No network calls, telemetry, or remote dependencies are allowed. The binary must compile with 0 network symbols and 0 open sockets.
* **Native-First:** Prefer Apple frameworks (AppKit, SwiftUI, CoreGraphics, Vision, IOKit) without third-party dependencies.
* Keep each commit atomic, tested, and verifiable via `./build.sh` and `--selftest`.
