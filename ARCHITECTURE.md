# CallSearch Architecture & Developer Guide

本文档面向后续开发者与 AI 助手，用于快速定位代码位置、排查 Hook 冲突、理解数据边界与真机排障入口。

---

## 1. 进程与产物边界

打包为一个 `.deb`，包含两个独立 dylib：

| Dylib | Filter 目标 | 职责 |
| --- | --- | --- |
| `nxcallsearch.dylib` | `Bundles: com.apple.mobilephone` (`MobilePhone`) | 搜索、双卡识别、多选批量删除、`(i)` 原生联系人卡片内联往来记录、拨号盘 T9 联想、按需诊断快照 |
| `nxcallkeep.dylib` | `Executables: CallHistorySyncHelper` | 拦截 `CallHistoryDBPrivacyPruner`，阻止系统自动裁剪历史通话 |

---

## 2. 目录地图与模块职责

```text
callsearch/
├── Makefile                                  # Theos 构建配置（头文件搜索路径含 src/*）
├── deploy.sh                                 # 一键构建 + SSH 推送装机 + 重启电话进程
├── diag.sh                                   # 真机诊断脚本（进程/DB行数/按需 JSON 快照/os_log）
├── ARCHITECTURE.md                           # 本文件（架构地图、Hook 清单与诊断指南）
├── README.md                                 # 面向用户的功能与安装说明
└── src/
    ├── Core/                                 # 模型、通用工具、诊断、数据存储与检索引擎
    │   ├── NXCallRecord.{h,m}                # 通话记录/统计模型、号码智能分段格式化(+formatPhoneNumber:)、拼音/搜索索引
    │   ├── NXCallUtils.{h,m}                 # 共享工具：中英本地化(NXLoc)、NXSafeKVC、双卡徽标工厂、外层表格高度同步、多号码删除选择器
    │   ├── NXCallDiag.{h,m}                  # 统一 os_log([CallSearch]) 与 Darwin 按需快照导出(/tmp/nxcallsearch_diag.json)
    │   ├── NXCallHistoryEngine.h             # 引擎对外统一接口（加载/搜索/统计/双卡元数据 + Deletion 分类）
    │   ├── NXCallHistoryEngine_Private.h     # 引擎内部 ivar、常量路径与分类共享声明
    │   ├── NXCallHistoryEngine.m             # 联系人索引、双卡解析(TUCallProviderManager)、重载编排、搜索与单人往来统计
    │   ├── NXCallHistoryEngine+Storage.m     # 系统 CallHistory.storedata 只读加载、CHManager 回退、独立归档库 nx_call_archive.sqlite CRUD
    │   └── NXCallHistoryEngine+Deletion.m    # 按号码删除、按 uniqueId 删归档、批量删除（CHManager + 归档库双删）
    ├── Search/                               # 全量搜索页 UI
    │   ├── NXCallSearchHeaderView.{h,m}      # Recents 顶部搜索入口胶囊
    │   ├── NXCallResultCell.{h,m}            # 搜索结果行渲染、日期格式化、方向图标、双卡徽标、跨空格数字高亮
    │   ├── NXDateRangePickerViewController.{h,m} # 自定义日期范围选择 Sheet（compact UIDatePicker）
    │   └── NXCallSearchResultsViewController.{h,m} # 搜索主控：日期筛选、号卡菜单筛选、未接胶囊、多选批量删、原生 (i) 详情跳转
    ├── Detail/                               # 联系人详情、单条操作与 Recents Hook 协调
    │   ├── NXInlineHistoryCardView.{h,m}     # 可展开往来通话卡片（默认 3 条、Cell 复用、双卡徽标、多号码联系人显示对方号码）
    │   ├── NXContactCallHeaderViewController.{h,m} # 供 CNContactViewController.contactHeaderViewController 使用的轻量容器
    │   ├── NXCallActionPresenter.{h,m}       # 单条详情 ActionSheet（明确展示对方/本机号码）、按号码删除二次确认、拨号/短信跳转
    │   └── NXRecentsHookCoordinator.{h,m}    # 搜索栏挂载、内联历史卡片种子提取/约束改写/刷新、多选 delegate 注入
    ├── MultiSelect/                          # 批量多选
    │   └── NXRecentsMultiSelectController.{h,m} # Recents 与搜索页共用的多选/双指与左缘滑动多选/底部删除工具栏
    ├── T9/                                   # 拨号盘 T9 检索
    │   ├── NXT9SearchEngine.{h,m}            # 通讯录 + 陌生历史号码的 T9 拼音/数字索引与频次排序
    │   ├── NXT9OverlayView.{h,m}             # 拨号盘上方候选浮条（点选拨号、右侧回填号码）
    │   └── NXT9DialerCoordinator.{h,m}       # DialerController 浮条挂载、LCD 数字读取、前后台同步与防重查询
    └── Hooks/                                # Logos Hook 薄胶水层
        ├── Tweak.x                           # MPRecentsTableViewController / MPRecentsContactHeaderViewController / UINavigationController
        ├── T9Hook.x                          # DialerController / PHHandsetDialerLCDView / PHLCDViewTextField
        └── CallKeep.x                        # CallHistoryDBPrivacyPruner 屏蔽裁剪
```

---

## 3. Hook 清单（冲突排查表）

### `nxcallsearch.dylib` → `com.apple.mobilephone`

| 源文件 / Hook 组 | 目标 ObjC 类 | Hook / 注入方法 | 方式 |
| --- | --- | --- | --- |
| `Tweak.x` (`MPRecentsHook`) | `MPRecentsTableViewController` | `-viewDidLoad`, `-viewWillAppear:`, `-viewWillDisappear:`, `-viewDidLayoutSubviews`, `-setEditing:animated:`, `-tableView:didSelectRowAtIndexPath:` | Logos `%hook` |
| `NXRecentsHookCoordinator.m` | `MPRecentsTableViewController` | `-tableView:didDeselectRowAtIndexPath:`, `-tableView:shouldBeginMultipleSelectionInteractionAtIndexPath:`, `-tableView:didBeginMultipleSelectionInteractionAtIndexPath:`, `-tableViewDidEndMultipleSelectionInteraction:` | `class_addMethod` + `method_setImplementation` |
| `Tweak.x` (`MPRecentsHeaderHook`) | `MPRecentsContactHeaderViewController` | `-viewDidLoad`, `-viewWillAppear:`, `-viewDidAppear:` | Logos `%hook` |
| `Tweak.x` (`NavFallbackHook`) | `UINavigationController` | `-viewWillAppear:`（仅当 `topViewController` 类名含 `Recents` 时触发） | Logos `%hook` |
| `T9Hook.x` (`NXT9DialerHook`) | `DialerController` | `-viewDidLoad`, `-viewWillAppear:`, `-viewWillDisappear:`, `-phonePad:appendString:`, `-phonePad:appendString:playDTMFTone:`, `-phonePad:replaceLastDigitWithString:`, `-phonePadDeleteLastDigit:`, `-dialerView:stringWasPasted:`, `-dialerViewTextDidChange:`, `-_clearDisplayIfNecessary`, `-dealloc` | Logos `%hook` |
| `T9Hook.x` (`NXT9LCDHook`) | `PHHandsetDialerLCDView` | `-setText:needsFormat:`, `-setText:needsFormat:name:label:`, `-deleteCharacter` | Logos `%hook` |
| `T9Hook.x` (`NXT9LCDTextFieldHook`) | `PHLCDViewTextField` | `-setText:` | Logos `%hook` |

### `nxcallkeep.dylib` → `CallHistorySyncHelper`

| 源文件 / Hook 组 | 目标 ObjC 类 | Hook 方法 | 方式 |
| --- | --- | --- | --- |
| `CallKeep.x` (`CallKeepHook`) | `CallHistoryDBPrivacyPruner` | `-prune`, `-pruneSync`, `-pruneCallsWithPredicate:` | Logos `%hook` |

---

## 4. 快速定位表（改什么去哪找）

| 修改场景 | 直接打开的文件 |
| --- | --- |
| 号码分段显示规则（`+86`、区号、短号、国际号） | `src/Core/NXCallRecord.m` (`+formatPhoneNumber:`) |
| 搜索匹配规则、拼音索引、日期/号卡/未接过滤 | `src/Core/NXCallHistoryEngine.m`、`src/Core/NXCallRecord.m` |
| 系统 DB 字段读取、双卡 UUID 解析、归档表迁移 | `src/Core/NXCallHistoryEngine+Storage.m`、`src/Core/NXCallHistoryEngine.m` (`-loadSIMIdentities`) |
| 删除逻辑（按号码删、批量删、Recents 同步删归档） | `src/Core/NXCallHistoryEngine+Deletion.m` |
| 统一日志、按需诊断快照与真机排查 | `src/Core/NXCallDiag.{h,m}`、`diag.sh` |
| 搜索页筛选条、占位文案、原生 `(i)` 跳转 | `src/Search/NXCallSearchResultsViewController.m` |
| 搜索结果行样式、高亮逻辑 | `src/Search/NXCallResultCell.m`、`src/Search/NXCallSearchResultsViewController.m` |
| `(i)` 详情页往来卡片行样式、展开高度、多号码显示 | `src/Detail/NXInlineHistoryCardView.m`、`src/Detail/NXRecentsHookCoordinator.m` |
| 单条记录点击后的详情菜单（对方/本机/操作） | `src/Detail/NXCallActionPresenter.m` |
| Recents / 搜索页多选、滑动多选、底部工具栏 | `src/MultiSelect/NXRecentsMultiSelectController.m`、`src/Detail/NXRecentsHookCoordinator.m` |
| 拨号盘 T9 联想、清空同步、回填拨号 | `src/T9/NXT9DialerCoordinator.m`、`src/T9/NXT9SearchEngine.m`、`src/T9/NXT9OverlayView.m` |

---

## 5. 数据与安全边界

1. **只读原生数据库**：`/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata` 始终以 `SQLITE_OPEN_READONLY`（WAL 锁定回退 `immutable=1`）读取，**绝不直接写入或修改原生表结构**。
2. **独立永久归档库**：`/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite`（无写权限时回退 App Documents 目录）。
   - 表名 `nx_call_archive`，以 `unique_key`（优先 `unique_id`）为主键 upsert。
   - 双卡字段 `sim_uuid`、`sim_label`、`sim_short_label` 持久化在归档库中，确保后续拔卡/换卡后仍可还原历史号卡标签。
   - 所有新增字段均采用 `ALTER TABLE ... ADD COLUMN` 平滑迁移。
3. **双库一致删除**：删除操作统一走系统 `CHManager` 删除系统记录，并同步删除 `nx_call_archive.sqlite` 与内存缓存，最后广播 `NXCallHistoryDidChangeNotification`。
4. **Hook 安全性**：给 `MPRecentsTableViewController` 补充 delegate 方法时必须先 `class_addMethod` 再 `method_setImplementation`，避免污染父类 `UITableViewController`。

---

## 6. 诊断与真机观测

- **统一日志**：`os_log` subsystem `com.starmoor.callsearch`，前缀 `[CallSearch]`（`CallKeep` 为 `[CallSearch][CallKeep]`），仅记录注入状态、索引加载与错误，零高频刷屏。
- **按需状态快照**：向 Darwin 通知中心发送 `com.starmoor.callsearch.diag`，`MobilePhone` 立即将当前运行状态（已激活 Hook 组、系统/归档库条数、SIM 列表、最近错误、T9 索引条数）原子写入 `/tmp/nxcallsearch_diag.json`。

```bash
# 一键查看进程、系统/归档库行数与最新运行快照
bash /Users/natexu/MyProjects/iOS/tweaks/callsearch/diag.sh

# 查看最近 5 分钟 [CallSearch] 统一日志
bash /Users/natexu/MyProjects/iOS/tweaks/callsearch/diag.sh --logs
```

---

## 7. 构建与真机部署

```bash
# 一键构建 roothide (arm64e) + 推送安装 + 重启 MobilePhone / CallHistorySyncHelper
bash /Users/natexu/MyProjects/iOS/tweaks/callsearch/deploy.sh

# 手动构建双架构发布包
export THEOS=~/theos-roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```
