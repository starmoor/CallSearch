# CallSearch Architecture & Developer Guide

本文档面向后续开发者与 AI 助手，用于快速定位代码位置、理解数据流与设计约束，避免在修改功能时反复通读全仓。

---

## 1. 进程与产物边界

打包为一个 `.deb`，包含两个独立 dylib：

| Dylib | 注入目标 | 职责 |
| --- | --- | --- |
| `nxcallsearch.dylib` | `com.apple.mobilephone` (`MobilePhone`) | 搜索、双卡识别、多选批量删除、`(i)` 原生联系人卡片内联往来记录、拨号盘 T9 联想 |
| `nxcallkeep.dylib` | `CallHistorySyncHelper` | 拦截 `CallHistoryDBPrivacyPruner`，阻止系统自动裁剪历史通话 |

---

## 2. 目录地图与模块职责

```text
callsearch/
├── Makefile                                  # Theos 构建配置（头文件搜索路径含 src/*）
├── deploy.sh                                 # 一键构建 + SSH 推送装机 + 重启电话进程
├── ARCHITECTURE.md                           # 本文件（架构地图与扩展指南）
├── README.md                                 # 面向用户的功能与安装说明
└── src/
    ├── Core/                                 # 模型、通用工具、数据存储与检索引擎
    │   ├── NXCallRecord.{h,m}                # 通话记录/统计模型、号码智能分段格式化(+formatPhoneNumber:)、拼音/搜索索引
    │   ├── NXCallUtils.{h,m}                 # 共享工具：NXSafeKVC、双卡徽标工厂、卡片嵌入检测与外层表格高度同步、多号码删除选择器
    │   ├── NXCallHistoryEngine.h             # 引擎对外统一接口（加载/搜索/统计/双卡元数据 + Deletion 分类）
    │   ├── NXCallHistoryEngine_Private.h     # 引擎内部 ivar、常量路径与分类共享声明
    │   ├── NXCallHistoryEngine.m             # 联系人索引、双卡解析(TUCallProviderManager)、重载编排、搜索与单人往来统计
    │   ├── NXCallHistoryEngine+Storage.m     # 系统 CallHistory.storedata 只读加载、CHManager 回退、独立归档库 nx_call_archive.sqlite CRUD
    │   └── NXCallHistoryEngine+Deletion.m    # 按号码删除、按 uniqueId 删归档、批量删除（CHManager + 归档库双删）
    ├── Search/                               # 全量搜索页 UI
    │   ├── NXCallSearchHeaderView.{h,m}      # Recents 顶部搜索入口胶囊
    │   ├── NXCallResultCell.{h,m}            # 搜索结果行（方向图标、双卡徽标、号码与时长、跨空格数字高亮）
    │   ├── NXDateRangePickerViewController.{h,m} # 自定义日期范围选择 Sheet（compact UIDatePicker）
    │   └── NXCallSearchResultsViewController.{h,m} # 搜索主控：日期筛选、号卡菜单筛选、未接胶囊、多选批量删、原生 (i) 详情跳转
    ├── Detail/                               # 联系人详情与单条操作
    │   ├── NXInlineHistoryCardView.{h,m}     # 可展开往来通话卡片（默认 3 条、Cell 复用、双卡徽标、多号码联系人显示对方号码）
    │   ├── NXContactCallHeaderViewController.{h,m} # 供 CNContactViewController.contactHeaderViewController 使用的轻量容器
    │   └── NXCallActionPresenter.{h,m}       # 单条详情 ActionSheet（明确展示对方/本机号码）、按号码删除二次确认、拨号/短信跳转
    ├── MultiSelect/                          # 批量多选
    │   └── NXRecentsMultiSelectController.{h,m} # Recents 与搜索页共用的多选/双指与左缘滑动多选/底部删除工具栏
    ├── T9/                                   # 拨号盘 T9 检索
    │   ├── NXT9SearchEngine.{h,m}            # 通讯录 + 陌生历史号码的 T9 拼音/数字索引与频次排序
    │   └── NXT9OverlayView.{h,m}             # 拨号盘上方候选浮条（点选拨号、右侧回填号码）
    └── Hooks/                                # Logos Hook 薄胶水层
        ├── Tweak.x                           # MPRecentsTableViewController（搜索栏、多选）与 MPRecentsContactHeaderViewController（内联卡片）
        ├── T9Hook.x                          # DialerController 与 PHHandsetDialerLCDView / PHLCDViewTextField 文本变化监视
        └── CallKeep.x                        # CallHistoryDBPrivacyPruner 屏蔽裁剪
```

---

## 3. 快速定位表（改什么去哪找）

| 修改场景 | 直接打开的文件 |
| --- | --- |
| 号码分段显示规则（`+86`、区号、短号、国际号） | `src/Core/NXCallRecord.m` (`+formatPhoneNumber:`) |
| 搜索匹配规则、拼音索引、日期/号卡/未接过滤 | `src/Core/NXCallHistoryEngine.m`、`src/Core/NXCallRecord.m` |
| 系统 DB 字段读取、双卡 UUID 解析、归档表迁移 | `src/Core/NXCallHistoryEngine+Storage.m`、`src/Core/NXCallHistoryEngine.m` (`-loadSIMIdentities`) |
| 删除逻辑（按号码删、批量删、Recents 同步删归档） | `src/Core/NXCallHistoryEngine+Deletion.m` |
| 搜索页筛选条、占位文案、原生 `(i)` 跳转 | `src/Search/NXCallSearchResultsViewController.m` |
| 搜索结果行样式、高亮逻辑 | `src/Search/NXCallResultCell.m`、`src/Search/NXCallSearchResultsViewController.m` |
| `(i)` 详情页往来卡片行样式、展开高度、多号码显示 | `src/Detail/NXInlineHistoryCardView.m`、`src/Detail/NXContactCallHeaderViewController.m` |
| 单条记录点击后的详情菜单（对方/本机/操作） | `src/Detail/NXCallActionPresenter.m` |
| Recents / 搜索页多选、滑动多选、底部工具栏 | `src/MultiSelect/NXRecentsMultiSelectController.m`、`src/Hooks/Tweak.x` |
| 拨号盘 T9 联想、清空同步、回填拨号 | `src/Hooks/T9Hook.x`、`src/T9/NXT9SearchEngine.m`、`src/T9/NXT9OverlayView.m` |

---

## 4. 数据与安全边界

1. **只读原生数据库**：`/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata` 始终以 `SQLITE_OPEN_READONLY`（WAL 锁定回退 `immutable=1`）读取，**绝不直接写入或修改原生表结构**。
2. **独立永久归档库**：`/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite`（无写权限时回退 App Documents 目录）。
   - 表名 `nx_call_archive`，以 `unique_key`（优先 `unique_id`）为主键 upsert。
   - 双卡字段 `sim_uuid`、`sim_label`、`sim_short_label` 持久化在归档库中，确保后续拔卡/换卡后仍可还原历史号卡标签。
   - 所有新增字段均采用 `ALTER TABLE ... ADD COLUMN` 平滑迁移。
3. **双库一致删除**：删除操作统一走系统 `CHManager` 删除系统记录，并同步删除 `nx_call_archive.sqlite` 与内存缓存，最后广播 `NXCallHistoryDidChangeNotification`。
4. **Hook 安全性**：给 `MPRecentsTableViewController` 补充 delegate 方法时必须先 `class_addMethod` 再 `method_setImplementation`，避免污染父类 `UITableViewController`。

---

## 5. 设计原则与 UI 约定

- **文案克制**：不堆砌解释性文案，不虚标不可靠的搜索维度（例如归属地因系统 `ZLOCATION` 缺失率高，已从搜索框 placeholder 移除）。
- **原生优先**：优先复用 iOS 原生组件与交互（如 `CNContactViewController` + `contactHeaderViewController`、`UIButton.menu`、compact `UIDatePicker`、系统多选圆圈）。
- **渐进显露**：单卡设备隐藏所有双卡徽标与号卡筛选；单号码联系人保持 38pt 单行卡片，仅多号码联系人展开显示每条记录对应的对方号码。
- **响应式状态同步**：拨号盘 T9 监听 LCD 视图文本变化，而非枚举零散按钮事件，避免挂断返回时状态残留。

---

## 6. 下一步规划：通话录音与备忘录联动（已对齐的方向，待细化实施）

在进入实现前，已与产品方向对齐以下核心共识：

1. **核心场景**：从通话记录条目与 `(i)` 往来卡片中快速回溯过往通话内容（录音回放 + 关联笔记）。
2. **进程解耦 + 元数据联动**：
   - 通话录音运行在 `InCallService` + 音频管线（`mediaserverd` / `audiomxd`），建议作为独立模块/Tweak，避免影响 `MobilePhone` 稳定性；
   - 录音与笔记的关联元数据以 `callUniqueId`（及时间戳/号码兜底）为键写入共享存储，供 `CallSearch` 读取。
3. **录音提示音**：仅需两档——**开**（告知对方正在录音）/ **关**（静默记录），支持设置页永久默认 + 通话中单次临时覆盖。
4. **交互与原生复用**：
   - 录音入口对齐 iOS 18（通话界面左上角），不挤占右上角已有原生按钮；
   - 优先考虑参考 iOS 18 复用系统原生**备忘录**承载通话笔记与录音附件（同时评估语音备忘录归档选项），避免重复造编辑器。
5. **CallSearch 侧预留扩展点**：
   - `NXCallRecord`：可扩展关联录音路径 / 备忘录标识字段；
   - `NXCallResultCell` & `NXInlineHistoryCardView`：可在行内展示录音/笔记小图标；
   - `NXCallActionPresenter`：可在单条详情 Sheet 中直接增加“播放录音”“查看备忘录”动作。

---

## 7. 构建与真机部署

```bash
# 一键构建 roothide (arm64e) + 推送安装 + 重启 MobilePhone / CallHistorySyncHelper
bash /Users/natexu/MyProjects/iOS/callsearch/deploy.sh

# 手动构建双架构发布包
export THEOS=/Users/natexu/MyProjects/iOS/build/tslite/theos
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```
