# CallSearch

[常见问题](#常见问题) · [English](#english) · [截图](#截图--screenshots)

iOS 电话 App 增强插件，补全全量通话记录检索、永久保留、T9 拨号联想与双卡体验。

### 兼容环境

- **系统**：iOS 15.0+（iOS 17.2 实测通过）
- **越狱**：roothide（`arm64e`）与 rootless（`arm64`）
- **语言**：简体中文 / 英文 / 俄语（自动跟随系统）

### 功能

- **全量通话搜索** — iOS 18 以下原生电话 App 缺乏通话记录检索能力；CallSearch 提供按姓名、拼音、号码的全量检索，并支持日期范围（`全部 / 今天 / 近7天 / 近30天 / 自定义`）与 `未接` 开关。
- **记录永久保留** — iOS 默认仅保留最近约 1000 条通话记录并会自动裁剪旧记录；CallSearch 突破此限制实现永久保存。
- **联系人往来卡片** — 原生 `(i)` 详情页仅展示最近寥寥几条且无汇总统计；CallSearch 提供可展开的完整往来记录、累计次数与总时长。
- **批量多选删除** — 原生「最近通话」只能单条左滑删除或全部清空；CallSearch 支持多选、滑动多选批量删除，以及按号码一键清理。
- **拨号盘 T9 联想** — iOS 18 以下原生拨号盘不支持 T9 匹配；CallSearch 在输入数字时于拨号盘上方实时匹配通讯录与近期通话号码，支持中文拼音、英文及俄语九键布局。
- **双卡体验优化** — 原生列表对双卡信息展示有限且拔卡后易丢失标识；CallSearch 支持按号卡搜索与筛选，并在拔卡或换卡后仍可识别历史号卡。
- **无障碍与自动化友好** — 核心交互控件补全 VoiceOver 语义标签、选中态与跨语言稳定的 `callsearch.*` 无障碍标识，兼顾读屏操作与无障碍自动化点击。

### 安装

- **Sileo / Zebra 源**：添加 `https://repo.rusti.cc/ios/`，按越狱类型安装 `CallSearch (roothide)` 或 `CallSearch (rootless)`。
- **GitHub Releases**：前往 [Releases](https://github.com/starmoor/CallSearch/releases) 下载对应架构的 `.deb`。

### 命令行工具（CLI）

安装插件后自动附带 `/usr/local/bin/callsearch-cli`，与电话 App 共用底层核心，支持终端内检索、统计、导出、同步、删改及运行态诊断，提供 `--json` 结构化输出、`--mask` 号码脱敏与 `--dry-run` 演练，方便脚本自动化或直接交给 AI Agent 调用。完整用法运行 `callsearch-cli --help` 查看。

### 常见问题

**Q：双卡 / 主副卡如何适配？改名、切换 eSIM 或拔卡后记录会乱吗？**

会同时读取系统通话库中的 `ZLOCALPARTICIPANTUUID` 与 `ZOUTGOINGLOCALPARTICIPANTUUID`，并与 `TUCallProviderManager` 的活跃号卡做优先回退匹配，再将 `sim_uuid`、号卡全称与简称同步写入本地永久归档库 `nx_call_archive.sqlite`。运行期间修改号卡名称或切换 eSIM 时会自动刷新标签并回写归档；即使之后移除实体卡或停用 eSIM，历史记录的号卡徽标与筛选依然可识别。当某张历史号卡的记录被全部删除后，筛选状态也会自动重置回全部号卡。

**Q：记录攒到几千甚至上万条，滚动列表和搜索会不会卡顿？**

不会。原生「最近通话」列表仅挂载了固定高度的搜索入口与 O(1) 集合缓存的拖拽多选手势；搜索结果列表与联系人详情卡片均采用固定行高虚拟化 `UITableView`，滚动时不触发逐行 AutoLayout 动态算高。带关键词滚动时会对分词结果做缓存，未命中高亮的行直接走纯文本渲染；搜索本身在后台串行队列异步执行并支持新输入实时中止旧查询，重载时会复用未变更记录的拼音索引，冷启动后也会按 256 条分块低优先级后台预热。

**Q：永久保留记录会破坏系统原库吗？删除的通话记录会不会“复活”？**

不会修改苹果原生 `CallHistory.storedata` 的表结构。永久保留由两部分协作完成：`nxcallkeep` 阻止 `CallHistorySyncHelper` 自动裁剪旧记录，`nxcallsearch` 额外维护独立的本地归档库 `nx_call_archive.sqlite`。删除记录时会同时清理系统库与归档库，并加入 30 秒删除墓碑窗口，防止系统异步落盘期间把刚删掉的记录重新同步回来。

**Q：拨号盘 T9 联想支持中文多音字姓氏和陌生号码吗？**

支持。T9 索引同时覆盖通讯录联系人与通话记录中的陌生号码，支持全拼、首字母、音节前缀与号码子串匹配，并内置常见中文多音姓氏映射（如曾、单、解、仇、区、查、重、乐、柏、盖、朴、翟、缪等），避免系统拼音转换误读导致搜不到。

**Q：插件是否联网或上传隐私数据？卸载后会删除通话记录吗？**

完全离线运行，无任何网络请求与数据上报，归档数据库仅保存在本机 `/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite`。无论是常规卸载还是 `apt purge`，卸载脚本仅清理临时诊断文件，不会删除系统原生通话库，也不会自动删除 `nx_call_archive.sqlite`，日后重装可直接恢复历史归档；若确认不再需要，可手动删除该文件。需要注意：卸载后 `nxcallkeep` 不再阻止系统自动裁剪，原生「最近通话」会恢复 iOS 默认约 1000 条的上限，超出上限的更早记录会被系统从原生列表裁掉，但仍完整保存在归档库中。

**Q：如何确认插件已正常注入或排查异常？**

在设备端直接运行 `callsearch-cli doctor --runtime --json`，即可查看数据库、归档状态以及 `MobilePhone` 运行态的 Hook 分组、双卡与 T9 索引快照。开发调试时也可在 Mac 端通过仓库自带的 `bash diag.sh`（支持 `--launch` / `--logs`）远程采集。

### 构建

架构与开发说明见 [ARCHITECTURE.md](ARCHITECTURE.md)。

```bash
export THEOS=~/theos-roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # 或 rootless
```

推送 `v1.2.3` 格式的 tag 会自动构建 roothide 与 rootless 安装包并创建 GitHub Release；tag 版本会写入发布包版本号。带 `-` 的预发布 tag（如 `v1.2.3-rc.1`）会创建预发布版本。

---

## English

[FAQ](#faq) · [Screenshots](#截图--screenshots)

Enhances the stock iOS Phone app with full-history call search, permanent retention, T9 dialpad, and dual-SIM support.

### Compatibility

- **iOS**: 15.0+ (tested on iOS 17.2)
- **Jailbreak**: roothide (`arm64e`) & rootless (`arm64`)
- **Language**: English, Simplified Chinese & Russian

### Features

- **Full-History Search** — Stock Phone below iOS 18 lacks call history search; CallSearch adds full-history search by name, Pinyin, or number, with date range presets (`All / Today / 7d / 30d / Custom`) and a `Missed` toggle.
- **Permanent Retention** — iOS normally prunes call history to roughly the most recent 1,000 entries; CallSearch removes that limit so all history is kept.
- **Contact History Card** — Stock iOS only shows the few most recent calls on the contact detail page without totals; CallSearch embeds a collapsible card with full history, call count, and total duration.
- **Batch Multi-Select Delete** — Stock Recents only supports deleting one entry at a time (or clearing all); CallSearch adds multi-select and drag-select in Recents and Search, plus one-tap deletion of all calls for a number.
- **Dialpad T9 Search** — Stock dialpad below iOS 18 lacks T9 matching; CallSearch shows matching contacts and recent numbers above the dialpad as you type, supporting Chinese Pinyin, English, and Russian (Cyrillic) T9 layouts.
- **Dual-SIM Optimization** — Stock Recents shows minimal line info and loses labels once a SIM is removed; CallSearch adds line filtering and preserves historical line labels even after SIM removal.
- **Accessibility & Automation Ready** — Key controls include VoiceOver labels, selection traits, and locale-independent `callsearch.*` accessibility identifiers for screen readers and UI automation.

### Installation

- **Sileo / Zebra**: Add `https://repo.rusti.cc/ios/` and install `CallSearch (roothide)` or `CallSearch (rootless)`.
- **GitHub Releases**: Download the `.deb` for your jailbreak from [Releases](https://github.com/starmoor/CallSearch/releases).

### CLI

Installing the package includes `/usr/local/bin/callsearch-cli`, sharing the same core as the Phone app for terminal search, stats, export, sync, batch management, and runtime diagnostics—with `--json`, `--mask`, and `--dry-run` ready for scripts and AI agents. Run `callsearch-cli --help` for full usage.

### FAQ

**Q: How is Dual-SIM handled? What happens if I rename a line, toggle an eSIM, or remove a SIM?**

CallSearch reads both `ZLOCALPARTICIPANTUUID` and `ZOUTGOINGLOCALPARTICIPANTUUID`, resolves them against active `TUCallProviderManager` lines with fallback matching, and persists `sim_uuid`, line label, and short label into the local `nx_call_archive.sqlite` archive. Line renames and eSIM changes refresh automatically and sync back to the archive; removed SIMs keep their saved labels for badges and filtering, and stale line filters reset automatically if all calls for a removed line are deleted.

**Q: Does scrolling or searching lag with thousands of archived calls?**

No. Stock Recents only receives a fixed-height search header and an O(1)-cached drag-select gesture. Both Search results and Contact Detail cards use virtualized `UITableView` instances with fixed row heights to avoid per-cell AutoLayout height solving while scrolling. Search query tokens are cached across cells with a plain-text fast path when unmatched; queries run asynchronously on a background serial queue with generation-based cancellation, reuse existing Pinyin indexes across reloads, and warm up cold-start indexes in low-priority chunks of 256 records.

**Q: Does permanent retention alter the stock database, and can deleted calls reappear?**

The stock `CallHistory.storedata` schema is never modified. `nxcallkeep` prevents `CallHistorySyncHelper` from auto-pruning old entries, while `nxcallsearch` syncs records into a separate `nx_call_archive.sqlite` file. Deletions remove entries from both stores and apply a 30-second in-memory tombstone window so delayed system writes do not resurrect just-deleted calls.

**Q: Does T9 dialpad search support polyphonic Chinese surnames and unknown numbers?**

Yes. The T9 index covers both Contacts and unknown numbers from call history, matching full Pinyin, initials, syllable prefixes, and phone substrings, plus a built-in polyphonic Chinese surname map so common surnames like 曾, 单, 解, 仇, 区, 查, 重, 乐, 柏, 盖, 朴, 翟, and 缪 match accurately.

**Q: Does CallSearch send any data over the network? Will uninstalling delete my call history?**

No network requests or telemetry—everything stays local on-device. Neither regular removal nor `apt purge` deletes your stock call database or the local archive at `/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite` (the maintainer script only removes temporary diagnostic files), so reinstalling restores your archived calls immediately, or you can delete the archive file manually if no longer needed. Note that once uninstalled, `nxcallkeep` stops blocking `CallHistorySyncHelper`, so stock Recents resumes iOS's ~1,000-entry pruning while older entries remain intact inside `nx_call_archive.sqlite`.

**Q: How can I verify the tweak is active or inspect runtime state?**

Run `callsearch-cli doctor --runtime --json` on-device to inspect database/archive health alongside a live `MobilePhone` snapshot (hook groups, SIM state, and T9 index counts). During development, `bash diag.sh` (`--launch` / `--logs`) wraps this over SSH from macOS.

### Build

See [ARCHITECTURE.md](ARCHITECTURE.md) for developer documentation.

```bash
export THEOS=~/theos-roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # or rootless
```

Push a tag such as `v1.2.3` to automatically build roothide and rootless packages and create a GitHub Release. The tag version is applied to the packages; tags with a `-` suffix (for example, `v1.2.3-rc.1`) create prereleases.

---

## 截图 / Screenshots

<p align="center">
  <img src="screenshots/search.png" width="300" alt="CallSearch Screenshot" />
</p>
