# CallSearch

一个面向 iOS 越狱环境（支持 roothide / rootless）的电话 App 增强插件，用于补足系统原生通话记录在检索、双卡筛选、保留、批量清理和拨号联想上的限制。

## 功能说明

### 1. 全量通话记录搜索与筛选
- 在「最近通话」顶部增加搜索入口，直接读取完整通话数据库与本地永久归档库，而非仅搜当前滚动加载的行。
- 支持按联系人姓名、拼音全拼/首字母、号码（支持跨空格高亮）、号卡名称进行多关键词搜索。
- 顶部提供日期范围筛选（`全部 / 今天 / 近7天 / 近30天 / 自定义`）、`未接` 快捷开关以及双卡设备专属的 `号卡` 下拉筛选菜单。
- 号码统一智能分段展示（`+86 178 5417 6686`、`0531 6686269`、`+86 10086` 等），点击 `(i)` 或左滑「详情」直接打开原生 `CNContactViewController` 联系人详情页并内嵌完整往来记录。

### 2. 通话记录永久保留与双卡持久化
- 拦截 `CallHistorySyncHelper` 中的 `CallHistoryDBPrivacyPruner`，阻止系统自动裁剪旧记录。
- 在独立 SQLite 归档库（`nx_call_archive.sqlite`）中持久化历史记录及双卡标签（`sim_uuid` / `sim_label` / `sim_short_label`），全程只读系统原生 `CallHistory.storedata`，拔卡或换卡后仍可还原历史号卡标识。

### 3. `(i)` 详情页内联往来记录卡片
- 在最近通话与搜索结果的 `(i)` 原生联系人页面中，按时间倒序展示与该联系人的全部历史记录、累计次数与总时长。
- 默认显示最近 3 条，可一键展开并在卡片内复用滚动；双卡设备自动显示紧凑短标签徽标；当同一联系人包含多个号码/账号时，每条记录自动展示对应对方号码，点击单条可查看明确的「对方 / 本机」号码详情。

### 4. 多选与滑动批量删除
- 「最近通话」左上角 `编辑 → 选择` 支持原生风格圆圈多选、双指及左侧边缘单指滑动多选与底部批量删除工具栏。
- 搜索结果页同样支持 `选择` 批量多选删除（含全选）以及按指定号码一键彻底清理；所有删除均通过系统 `CHManager` 同步清理系统库与本地归档库。

### 5. 拨号盘 T9 联想搜索
- 拨号键盘输入数字时在上方展示候选浮条，支持拼音首字母、全拼前缀及号码片段匹配，同时覆盖通讯录与陌生历史号码并按近期频次排序。
- 直接监视拨号盘 LCD 文本变化，挂断返回自动清空；点击候选直接拨号，点右侧按钮回填号码以便双卡选号或编辑。

## 代码结构

详见开发者架构文档：[ARCHITECTURE.md](ARCHITECTURE.md)。

```text
src/
├── Core/         # 数据模型、号码格式化、通用工具、存储与检索引擎
├── Search/       # 搜索入口、结果行、日期范围选择与搜索主界面
├── Detail/       # (i) 内联往来卡片、原生联系人 Header 容器与单条操作
├── MultiSelect/  # Recents 与搜索页共用的多选与滑动多选控制器
├── T9/           # 拨号盘 T9 检索引擎与候选浮条
└── Hooks/        # Logos Hook 入口（Tweak.x / T9Hook.x / CallKeep.x）
```

## 安装与构建

### 通过 Sileo / Zebra 源安装

添加软件源：

```text
https://repo.rusti.cc/ios/
```

源内同时提供 `CallSearch (roothide)` 与 `CallSearch (rootless)`。

### 从源码构建

```bash
export THEOS=/path/to/theos

# roothide (arm64e)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# rootless (arm64)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

生成的 `.deb` 位于 `packages/` 目录。安装完成后重启 `MobilePhone`（首次安装或更新 `CallKeep.x` 时一并重启 `CallHistorySyncHelper`）即可生效。
