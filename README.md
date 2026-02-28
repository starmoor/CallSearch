# CallSearch

[English](#english) · [截图](#截图--screenshots)

iOS 电话 App 增强插件，补全全量通话记录检索、永久保留、T9 拨号联想与双卡体验。

### 兼容环境

- **系统**：iOS 15.0+（iOS 17.2 实测通过）
- **越狱**：roothide（`arm64e`）与 rootless（`arm64`）
- **语言**：简体中文 / 英文（自动跟随系统）

### 功能

- **全量通话搜索** — iOS 18 以下原生电话 App 缺乏通话记录检索能力；CallSearch 提供按姓名、拼音、号码的全量检索，并支持日期范围（`全部 / 今天 / 近7天 / 近30天 / 自定义`）与 `未接` 开关。
- **记录永久保留** — iOS 默认仅保留最近约 1000 条通话记录并会自动裁剪旧记录；CallSearch 突破此限制实现永久保存。
- **联系人往来卡片** — 原生 `(i)` 详情页仅展示最近寥寥几条且无汇总统计；CallSearch 提供可展开的完整往来记录、累计次数与总时长。
- **批量多选删除** — 原生「最近通话」只能单条左滑删除或全部清空；CallSearch 支持多选、滑动多选批量删除，以及按号码一键清理。
- **拨号盘 T9 联想** — iOS 18 以下原生拨号盘不支持 T9 匹配；CallSearch 在输入数字时于拨号盘上方实时匹配通讯录与近期通话号码。
- **双卡体验优化** — 原生列表对双卡信息展示有限且拔卡后易丢失标识；CallSearch 支持按号卡搜索与筛选，并在拔卡或换卡后仍可识别历史号卡。

### 安装

- **Sileo / Zebra 源**：添加 `https://repo.rusti.cc/ios/`，按越狱类型安装 `CallSearch (roothide)` 或 `CallSearch (rootless)`。
- **GitHub Releases**：前往 [Releases](https://github.com/starmoor/CallSearch/releases) 下载对应架构的 `.deb`。

### 构建

架构与开发说明见 [ARCHITECTURE.md](ARCHITECTURE.md)。

```bash
export THEOS=~/theos-roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # 或 rootless
```

---

## English

[Screenshots](#截图--screenshots)

Enhances the stock iOS Phone app with full-history call search, permanent retention, T9 dialpad, and dual-SIM support.

### Compatibility

- **iOS**: 15.0+ (tested on iOS 17.2)
- **Jailbreak**: roothide (`arm64e`) & rootless (`arm64`)
- **Language**: English & Simplified Chinese

### Features

- **Full-History Search** — Stock Phone below iOS 18 lacks call history search; CallSearch adds full-history search by name, Pinyin, or number, with date range presets (`All / Today / 7d / 30d / Custom`) and a `Missed` toggle.
- **Permanent Retention** — iOS normally prunes call history to roughly the most recent 1,000 entries; CallSearch removes that limit so all history is kept.
- **Contact History Card** — Stock iOS only shows the few most recent calls on the contact detail page without totals; CallSearch embeds a collapsible card with full history, call count, and total duration.
- **Batch Multi-Select Delete** — Stock Recents only supports deleting one entry at a time (or clearing all); CallSearch adds multi-select and drag-select in Recents and Search, plus one-tap deletion of all calls for a number.
- **Dialpad T9 Search** — Stock dialpad below iOS 18 lacks T9 matching; CallSearch shows matching contacts and recent numbers above the dialpad as you type.
- **Dual-SIM Optimization** — Stock Recents shows minimal line info and loses labels once a SIM is removed; CallSearch adds line filtering and preserves historical line labels even after SIM removal.

### Installation

- **Sileo / Zebra**: Add `https://repo.rusti.cc/ios/` and install `CallSearch (roothide)` or `CallSearch (rootless)`.
- **GitHub Releases**: Download the `.deb` for your jailbreak from [Releases](https://github.com/starmoor/CallSearch/releases).

### Build

See [ARCHITECTURE.md](ARCHITECTURE.md) for developer documentation.

```bash
export THEOS=~/theos-roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # or rootless
```

---

## 截图 / Screenshots

<p align="center">
  <img src="screenshots/search.jpg" width="280" alt="CallSearch Screenshot" />
</p>
