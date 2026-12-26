<div align="center">

<!-- <img src="assets/AOM-Logo.png" width="128" alt="Android Offload Manager icon"> -->

# <img width="64" height="64" alt="AOM-Logo" src="https://github.com/user-attachments/assets/549897f8-ff0a-46ba-8392-a4b2f076e0fc" /> Android Offload Manager

**Free up your Android storage. No ADB, no developer mode, no fuss.**

[![macOS](https://img.shields.io/badge/macOS-14%2B-blue)](https://github.com/Cmalf-Labs/AndroidOffloadManager/releases)
[![Intel](https://img.shields.io/badge/Intel-x86__64-lightgrey)](https://github.com/Cmalf-Labs/AndroidOffloadManager/releases)
[![License](https://img.shields.io/badge/license-MIT-green)](LICENSE)

</div>

Android Offload Manager is a lightweight, reliable macOS tool designed to seamlessly free up storage on your Android device and transfer files between devices. Connect via standard USB (MTP) without enabling USB debugging, developer mode, or complex ADB setup.

<details>
<summary>Preview App</summary>
<img width="940" height="657" alt="Screenshot 2026-12-18 at 21 07 48" src="https://github.com/user-attachments/assets/6dbc9522-3ee7-4672-8edf-e97eda1f895a" />
</details>

## Features

### Core Workflows

- **Android to Mac Offload** — Back up photos, videos, and documents over USB (MTP), verify every copy, and safely delete originals to reclaim storage.
- **Device-to-Device Bridge** — Transfer files between two Android devices via your Mac while preserving the original folder structure.
- **Full Storage Browser** — Navigate the entire device storage and selectively offload files across multiple folders.

### Safety & Reliability

- **Verified Copy & Safe Delete** — Source files are never deleted until the destination copy passes verification.
- **Collision-Safe Naming** — Never overwrites existing files; duplicates are automatically renamed (e.g., `name (1).ext`).

### Convenience & Setup

- **Zero-Setup & Self-Contained** — Bundles `libmtp` and `libusb` internally; no ADB, Developer Mode, Homebrew, or extra dependencies required.
- **Bilingual UI** — Full interface support for English and Bahasa Indonesia.
- **Live Progress** — Byte-based progress with speed, ETA, per-file status, and a clear end-of-transfer summary.
- **Root-Folder Sidebar** — Jump between top-level folders and select a whole folder with one checkbox.
- **Cache-Aware** — Optionally skips `.thumbnails` cache folders so backups stay clean.
- **Built-in Updates** — Automatically checks for new releases via GitHub Releases.

## Requirements

|              |                                                  |
| ------------ | ------------------------------------------------ |
| macOS        | 14.0 or later                                    |
| Architecture | Intel (x86_64) native; Apple Silicon via Rosetta |
| Android      | Any device with MTP File Transfer mode           |
| Cable        | USB data cable (not charge-only)                 |

## Install

1. Download `AndroidOffloadManager.dmg` from [Releases](https://github.com/Cmalf-Labs/AndroidOffloadManager/releases).
2. Drag **Android Offload Manager** to your Applications folder.
3. On first launch, right-click the app and choose **Open** (the app is not notarized by Apple).

## Usage

1. Connect your Android device with a USB data cable and unlock it.
2. In the USB notification, choose **File Transfer** (MTP).
3. Open Android Offload Manager, pick a mode, and click **Connect**.

> **Note:** the storage root is not writable over MTP. For Device to Device transfers, open a destination folder on the receiving device first.

## Build from source

Build-time dependency (not needed to run the released app):

```bash
brew install libmtp
./bundle.sh   # produces Android Offload Manager.app
```

Or open `Package.swift` in Xcode and press Cmd+R.

Contributions are welcome — including an Apple Silicon (arm64) build.

## Support

This app is free. If it helps you, a voluntary donation via PayPal or Binance Pay is available in the app's About window.

## License

MIT — see [LICENSE](LICENSE). Bundles [libmtp](https://github.com/libmtp/libmtp) and [libusb](https://github.com/libusb/libusb) under LGPL-2.1; license texts are included in the app bundle.

© Cmalf-Labs
