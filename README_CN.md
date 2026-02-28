# CallSearch

[English](README.md) | 简体中文

为未升级到 iOS 18 的越狱设备（**roothide** / **rootless**）补全通话记录搜索与拨号增强体验。

## 兼容环境

- **系统**：iOS 15.0+（iOS 17.2 实测通过）
- **越狱**：roothide（`arm64e`）与 rootless（`arm64`）
- **语言**：简体中文 / 英文（自动跟随系统）

## 功能

- **全量通话搜索** — iOS 直到 iOS 18 才引入通话搜索；CallSearch 为旧系统补齐按姓名、拼音、号码的全量检索，并提供日期范围（`全部 / 今天 / 近7天 / 近30天 / 自定义`）与 `未接` 开关。
- **记录永久保留** — iOS 默认仅保留最近约 1000 条通话记录并会自动裁剪旧记录；CallSearch 突破此限制实现永久保存。
- **联系人往来卡片** — 原生 `(i)` 详情页仅展示最近寥寥几条且无汇总统计；CallSearch 提供可展开的完整往来记录、累计次数与总时长。
- **批量多选删除** — 原生「最近通话」只能单条左滑删除或全部清空；CallSearch 支持多选、滑动多选批量删除，以及按号码一键清理。
- **拨号盘 T9 联想** — iOS 直到 iOS 18 才支持拨号盘 T9 匹配；CallSearch 在输入数字时于拨号盘上方实时匹配通讯录与近期通话号码。
- **双卡体验优化** — 原生列表对双卡信息展示有限且拔卡后易丢失标识；CallSearch 支持按号卡搜索与筛选，并在拔卡或换卡后仍可识别历史号卡。

## 安装

### Sileo / Zebra 源

添加软件源：

```text
https://repo.rusti.cc/ios/
```

根据越狱类型安装 `CallSearch (roothide)` 或 `CallSearch (rootless)`。

### GitHub Releases

前往 [Releases](https://github.com/starmoor/CallSearch/releases) 下载对应架构的 `.deb`。

## 构建

架构与开发说明见 [ARCHITECTURE.md](ARCHITECTURE.md)。

```bash
export THEOS=~/theos-roothide
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide   # 或 rootless
```
