# CallSearch

English | [简体中文](README_CN.md)

Brings call search (introduced in iOS 18) and Phone app enhancements to jailbroken devices below iOS 18 (**roothide** & **rootless**).

## Compatibility

- **iOS**: 15.0+ (tested on iOS 17.2)
- **Jailbreak**: roothide (`arm64e`) & rootless (`arm64`)
- **Language**: English & Simplified Chinese

## Features

- **Full-History Search** — iOS didn't add call history search until iOS 18; CallSearch adds full-history search by name, Pinyin, or number, with date range presets (`All / Today / 7d / 30d / Custom`) and a `Missed` toggle.
- **Permanent Retention** — iOS normally prunes call history to roughly the most recent 1,000 entries; CallSearch removes that limit so all history is kept.
- **Contact History Card** — Stock iOS only shows the few most recent calls on the contact detail page without totals; CallSearch embeds a collapsible card with full history, call count, and total duration.
- **Batch Multi-Select Delete** — Stock Recents only supports deleting one entry at a time (or clearing all); CallSearch adds multi-select and drag-select in Recents and Search, plus one-tap deletion of all calls for a number.
- **Dialpad T9 Search** — iOS didn't add dialpad T9 matching until iOS 18; CallSearch shows matching contacts and recent numbers above the dialpad as you type.
- **Dual-SIM Optimization** — Stock Recents shows minimal line info and loses labels once a SIM is removed; CallSearch adds line filtering and preserves historical line labels even after SIM removal.

## Installation

### Sileo / Zebra

Add the repository:

```text
https://repo.rusti.cc/ios/
```

Install `CallSearch (roothide)` or `CallSearch (rootless)` based on your jailbreak.

### GitHub Releases

Download the `.deb` for your jailbreak from [Releases](https://github.com/starmoor/CallSearch/releases).

## Build

See [ARCHITECTURE.md](ARCHITECTURE.md) for developer documentation.

```bash
export THEOS=~/theos-roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # or rootless
```
