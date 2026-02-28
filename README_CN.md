# CallSearch

[English](README.md) | 简体中文

面向 iOS 越狱环境（支持 **roothide** / **rootless**）的电话 App 增强插件，补足系统原生通话记录在全量检索、双卡筛选、永久保留、批量清理和拨号盘 T9 联想上的不足。

## 兼容环境

- **系统**：iOS 15.0+（iOS 17.2 实测通过）
- **越狱**：roothide（`iphoneos-arm64e`）与 rootless（`iphoneos-arm64`）
- **多语言**：内置简体中文与英文（自动跟随系统语言）

## 核心特性

- **全量通话记录搜索与筛选** — 在「最近通话」顶部增加搜索入口，检索完整系统通话库与本地永久归档。支持联系人姓名、拼音全拼/首字母、号码（跨空格高亮）与号卡名搜索；内置日期范围筛选（`全部 / 今天 / 近7天 / 近30天 / 自定义`）、`未接` 开关及双卡设备专属 `号卡` 下拉菜单。
- **通话记录永久保留与双卡持久化** — 拦截 `CallHistorySyncHelper` 防止旧记录被系统裁剪；全程只读系统 `CallHistory.storedata`，在独立归档库（`nx_call_archive.sqlite`）中持久化历史记录与号卡标签，拔卡/换卡后仍可还原历史号卡信息。
- **`(i)` 详情页内联往来记录卡片** — 在原生 `CNContactViewController` 联系人详情页顶部嵌入可展开往来记录卡片，展示累计次数、总时长与双卡徽标；多号码联系人自动显示每条记录对应的对方号码，点击单条可查看明确的「对方 / 本机」详情。
- **多选与滑动批量删除** — 「最近通话」与搜索结果页均支持原生圆圈多选、双指与左缘滑动多选批量删除，以及按指定号码彻底清理（通过 `CHManager` 同步清理系统库与本地归档）。
- **拨号盘 T9 联想搜索** — 拨号键盘输入数字时在上方展示候选浮条，覆盖通讯录与陌生历史号码并按近期频次排序；监视拨号盘 LCD 变化并在挂断返回后自动清空，支持点选直拨与右侧回填号码。

## 安装方式

### 通过 Sileo / Zebra 源安装

添加软件源：

```text
https://repo.rusti.cc/ios/
```

根据越狱类型安装 `CallSearch (roothide)` 或 `CallSearch (rootless)`。

### 通过 GitHub Release 安装

前往 [Releases](https://github.com/starmoor/CallSearch/releases) 下载对应架构的 `.deb`（roothide 选 `iphoneos-arm64e`，rootless 选 `iphoneos-arm64`）。

## 从源码构建

模块布局与数据边界详见 [ARCHITECTURE.md](ARCHITECTURE.md)。

```bash
export THEOS=~/theos-roothide

# roothide (arm64e)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# rootless (arm64)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

安装完成后重启 `MobilePhone`（首次安装或更新 `CallKeep.x` 时一并重启 `CallHistorySyncHelper`）即可生效。
