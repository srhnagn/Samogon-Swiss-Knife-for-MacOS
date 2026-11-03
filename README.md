<p align="center">
  <img src="Samogon-Logo.png" alt="Samogon Logo" width="140" height="140">
</p>

<h1 align="center">Samogon — Swiss Knife for MacOS</h1>

<p align="center">
  <strong>Air-Gapped · Zero-Trust · Native macOS Notch, Display & Power Utility</strong><br>
  The power of dozens of essential macOS utilities unified under a single native menu bar and dynamic notch.
</p>

<p align="center">
  <a href="https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS"><img src="https://img.shields.io/badge/Status-Air--Gapped%20Zero--Trust-000000?style=for-the-badge&logo=apple&logoColor=32EB8C" alt="Air-Gapped Zero-Trust"></a>
  <a href="https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS"><img src="https://img.shields.io/badge/Platform-macOS%2014%2B%20Apple%20Silicon-black?style=for-the-badge" alt="macOS 14+ Apple Silicon"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-blue?style=for-the-badge" alt="License GPL 3.0 or later"></a>
</p>

---

## 🛡️ Air-Gapped & Zero-Trust Security Architecture

Samogon is an ultra-hardened, native macOS utility engineered to the highest privacy and security standards, strictly stripped of all network access (**Air-Gapped**):

* **0 Network Symbols:** The compiled binary contains zero references to `URLSession`, `CFNetwork`, `NSURLConnection`, `socket`, `getaddrinfo`, or any HTTP/network transport symbols (verified via `nm -u`).
* **0 Open Sockets:** The process does not open or listen on any TCP/UDP sockets on the system (verified via `lsof -i`).
* **Fail-Closed Privacy:** Telemetry, analytics, external pings, and background network calls are entirely non-existent. Your system data and clipboard content never leave your Mac.

---

## ⚡ Core Capabilities

### 🖥️ External Display HiDPI & Resolution Manager (BetterDisplay-Grade)
* **Pure HiDPI Scaling:** Keeps the physical hardware signal locked at native 4K (`3840×2160`) resolution on external 4K monitors, preventing hardware blurriness or downsampling artifacts.
* **Retina UI Slider:** Dynamically scales user interface elements and text with crystal-clear Retina points (`1280×720`, `1920×1080 2x`, `2048×1152`, `2560×1440`, `3840×2160 Native`), adhering to macOS System Settings and BetterDisplay scaling architecture.
* **High Resolution (HiDPI) Lock:** Filters out low-resolution non-Retina modes, ensuring only pristine HiDPI modes are selectable.
* **DDC/CI Hardware Brightness:** Directly regulates external monitor backlight luminance via native DDC/CI commands from the menu panel or keyboard brightness keys.

### 📸 Smart Scrolling Screenshot (Shottr-Grade)
* **Autonomous Scrolling (Auto-Scroll):** Automatically captures long web pages, chats, and code files by scrolling the viewport and seamlessly stitching frames together with sub-pixel precision using Apple's Vision framework (`VNTranslationalImageRegistrationRequest`).
* **Comprehensive Capture Suite:** Area, window, full-screen, and scrolling captures accessible via one-click triggers or global shortcuts.

### 🖱️ Advanced Mouse & Gesture System (Mac Mouse Fix Alternative)
* **Middle Click (Wheel Tap):** Triggers macOS Native Lookup & Quick Look (System Event 33).
* **Middle Double-Click:** Activates macOS Smart Zoom (System Event 32).
* **Middle Click + Drag:** Navigates Spaces and toggles Mission Control.
* **Cmd + Scroll Smooth Zoom:** Delivers smooth, GPU-accelerated micro-step zoom in browsers and document viewers.
* **Independent / Reverse Scroll:** Independently configures trackpad and external mouse scroll directions without altering macOS global preferences.

### 🏝️ Dynamic Notch (Notch Shelf) & Clipboard
* **Dynamic Notch HUD:** Expands around the MacBook camera notch (or simulates a notch on external displays) with integrated media playback controls, volume sliders, and hardware status indicators.
* **Drag-and-Drop Shelf:** Provides a transient cursor-side shelf to park files, URLs, and text snippets during multitasking.
* **Clipboard Manager:** Preserves copied text, code snippets, and images in a local, encrypted SQLite store with instant fuzzy search and history recall (Maccy replacement).

### 🛠️ Built-in System Utilities
* **Keep Awake (Amphetamine alternative):** Prevents display sleep and system idle sleep on customizable timers or when clamshell lid is closed.
* **Window Snapping:** Quickly tiles windows to halves, thirds, or corners via hotkeys or edge drag.
* **Keyboard Cleaning Mode:** Temporarily suppresses keyboard input for physical cleaning without accidental triggers.
* **App Uninstaller (AppCleaner-grade):** Completely purges applications alongside their caches, preference plists, and application support directories.

---

## 🚀 Installation & Compilation

Samogon compiles cleanly with pure Swift and native macOS frameworks (AppKit, SwiftUI, Vision, IOKit), with zero third-party package dependencies or CocoaPods:

```sh
# Clone the repository
git clone https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS.git
cd "Samogon-Swiss-Knife-for-MacOS"

# Compile, assemble bundle, and install into /Applications
./build.sh --install
```

### System Requirements
* Apple Silicon (M1 / M2 / M3 / M4 family Mac)
* macOS 14 Sonoma or newer
* Xcode Command Line Tools (`xcode-select --install`)

---

## 🔒 Privacy & Safety Guarantee

1. **Zero Egress:** Samogon is strictly local-only and fully air-gapped.
2. **Zero Trackers / Zero Ads:** No telemetry, metrics collection, or tracking logic exists in the codebase.
3. **Transparent Permissions:** Accessibility and Screen Recording permissions are utilized exclusively for local window management and screen capture routines.

---

## 📜 License

This project is licensed under the [GPL-3.0-or-later](LICENSE) terms.
Copyright (C) 2026 Samogon.
