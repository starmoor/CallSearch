# CallSearch

一个面向 iOS 越狱环境（支持 roothide / rootless）的电话 App 增强插件，用于补足系统原生通话记录在检索、保留和清理上的限制。

## 解决的问题

iOS 原生电话 App 有几个日常使用中不太方便的地方：

1. 「最近通话」列表只加载部分记录，且不支持搜索。
2. 系统会按数量或时间自动清理旧通话记录。
3. 点开某条记录右侧的 `(i)`，只能看到最近一次聚合的通话，看不到与对方更早的往来记录。
4. 拨号键盘不支持按拼音或号码片段快速联想联系人。
5. 删除某个号码的全部历史记录时，只能逐条手动左滑。

这个插件围绕上面五点做了针对性补充。

## 功能说明

### 1. 全量通话记录搜索
- 在「最近通话」顶部增加搜索入口，直接读取完整的通话数据库，而不是只搜当前已滚动加载的行。
- 支持按号码、联系人姓名、拼音全拼、拼音首字母、归属地、公司/昵称、日期进行多关键词搜索，并可按「全部 / 未接 / 呼出 / 呼入」筛选。
- 点击搜索结果直接拨号；左滑可查看往来记录或删除该号码全部记录；点 `(i)` 可查看精确时间、复制号码、发短信或跳转联系人。

### 2. 通话记录永久保留
- 拦截 `CallHistorySyncHelper` 中的 `CallHistoryDBPrivacyPruner`，阻止系统自动清理旧记录。
- 在本地维护一份只增不减的 SQLite 归档库（`nx_call_archive.sqlite`），同步保存已读到的历史通话，避免系统偶发清理导致记录丢失。

### 3. `(i)` 详情页本页展开全部记录
- 在最近通话 `(i)` 联系人详情页中，替换原生只显示最近一次通话的卡片，改为按时间倒序展示与该联系人的全部历史记录及累计次数、时长。
- 默认显示最近 3 条，点击底部按钮可展开至最大可视高度并在卡片内部滚动浏览全部记录（使用 Cell 复用，记录较多时也能保持流畅），不需要跳转到新页面。

### 4. 拨号盘 T9 联想搜索
- 在拨号键盘输入数字时，在键盘上方显示浮动候选栏，支持拼音首字母、全拼前缀及号码片段匹配，同时检索通讯录联系人和历史陌生号码，并按近期通话频率排序。
- 点击候选行直接拨号；点击右侧填充按钮可将完整号码填入拨号栏，方便双卡选号或修改后再拨。

### 5. 按电话号码批量删除
- 在 `(i)` 详情卡片顶栏、单条记录操作菜单、搜索结果左滑及详情菜单中，均可按指定电话号码删除全部通话记录。
- 删除前会二次确认并提示受影响的条数；确认后会通过系统 `CHManager` 删除系统通话记录，同时清理本地归档库中的对应记录，避免删除后重新出现。
- 自动兼容 `+86`、`0086`、空格、连字符等同一号码的不同格式。

## 代码结构

插件最终打包为一个 `.deb`，包含两个 dylib：

- `nxcallsearch.dylib`（注入 `com.apple.mobilephone`）
  - `Tweak.x`：最近通话顶部搜索入口、`(i)` 详情页内联卡片挂载与外层表格高度同步。
  - `T9Hook.x`：拨号盘 `DialerController` 的输入监听与 T9 浮层联动。
  - `NXCallRecord.{h,m}`：通话记录与统计数据模型、号码归一化、拼音转换与拨号/短信 URL 构造。
  - `NXCallHistoryEngine.{h,m}`：只读读取系统 `CallHistory.storedata`（含 `CHManager` 回退）、本地归档库读写、全量检索、单人聚合统计及按号码双库删除。
  - `NXCallActionPresenter.{h,m}`：复用的拨号、短信、单条详情菜单及按号码删除二次确认弹窗。
  - `NXCallSearchResultsViewController.{h,m}`：全屏搜索界面与结果高亮展示。
  - `NXCallPeerHistoryViewController.{h,m}`：从搜索结果进入的联系人往来记录页。
  - `NXInlineHistoryCardView.{h,m}`：`(i)` 详情页内的原生风格渐进展开卡片。
  - `NXT9SearchEngine.{h,m}` / `NXT9OverlayView.{h,m}`：拨号盘 T9 检索与浮动候选视图。
- `nxcallkeep.dylib`（注入 `CallHistorySyncHelper`）
  - `CallKeep.x`：屏蔽系统的隐私清理逻辑（`CallHistoryDBPrivacyPruner`）。

## 运行环境与数据路径

- 测试环境：iPhone 15 Pro，iOS 17.2，roothide Dopamine 3（`arm64e`）。
- 系统数据库（只读读取，删除走 `CHManager`）：
  `/private/var/mobile/Library/CallHistoryDB/CallHistory.storedata`
- 本地归档库：
  `/private/var/mobile/Library/CallHistoryDB/nx_call_archive.sqlite`（如无目录写权限则回退到 App Documents 目录）。

## 安装

### 通过 Sileo / Zebra 源安装

添加软件源：

```text
https://repo.rusti.cc/ios/
```

源内同时提供 `CallSearch (roothide)` 与 `CallSearch (rootless)`，按你的越狱环境选择安装即可。

### 从源码构建

依赖 Theos 及对应 iOS SDK：

```bash
export THEOS=/path/to/theos

# roothide (arm64e)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# rootless (arm64)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

生成的 `.deb` 位于 `packages/` 目录。安装完成后重启 `MobilePhone`（首次安装或更新 `CallKeep.x` 时一并重启 `CallHistorySyncHelper`）即可生效。
