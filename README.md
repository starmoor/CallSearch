# CallSearch

English | [简体中文](README_CN.md)

Full-history call log search, permanent retention, dual-SIM filtering, native contact history cards, batch multi-select delete, and dialpad T9 search for the iOS Phone app (**roothide** & **rootless**).

## Compatibility

- **iOS**: 15.0+ (verified on iOS 17.2)
- **Jailbreak**: roothide (`iphoneos-arm64e`) & rootless (`iphoneos-arm64`)
- **Localization**: English & Simplified Chinese (auto-follows system language)

## Features

- **Full-History Search & Filters** — Adds a search entry above Recents backed by the complete system call database and local archive. Search by contact name, Pinyin (full/initials), phone number (with cross-space highlighting), or SIM label, with date range presets (`All / Today / 7d / 30d / Custom`), a `Missed` toggle, and a `SIM` dropdown filter on dual-SIM devices.
- **Permanent Retention & Dual-SIM Archive** — Prevents `CallHistorySyncHelper` from pruning old calls and persists history + SIM labels in an independent SQLite archive (`nx_call_archive.sqlite`), keeping `CallHistory.storedata` strictly read-only and preserving line labels even after SIM removal.
- **Inline History Card on `(i)` Detail** — Embeds a collapsible call log card directly inside the native `CNContactViewController` showing total call count, cumulative duration, dual-SIM badges, and per-call peer numbers for multi-number contacts.
- **Multi-Select & Drag-Select Deletion** — Supports native-style multi-select, two-finger & left-edge drag-select in Recents and Search, plus one-tap deletion of all calls for a specific number (synced across both system DB via `CHManager` and local archive).
- **Dialpad T9 Search** — Displays a candidate bar above the dialpad matching Contacts and unknown call-history numbers by Pinyin initials, full Pinyin prefix, or digits, ranked by recency and call frequency, and auto-clears in sync with the dialer LCD after hangup.

## Installation

### Sileo / Zebra Repo

Add the repository:

```text
https://repo.rusti.cc/ios/
```

Install `CallSearch (roothide)` or `CallSearch (rootless)` according to your jailbreak environment.

### GitHub Releases

Download the matching `.deb` (`iphoneos-arm64e` for roothide, `iphoneos-arm64` for rootless) from [Releases](https://github.com/starmoor/CallSearch/releases).

## Build from Source

See [ARCHITECTURE.md](ARCHITECTURE.md) for module layout and data boundaries.

```bash
export THEOS=~/theos-roothide

# roothide (arm64e)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# rootless (arm64)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

Restart `MobilePhone` (and `CallHistorySyncHelper` on first install) after installing the `.deb`.
