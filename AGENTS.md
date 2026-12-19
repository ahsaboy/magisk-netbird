# Agent 开发指南

本仓库是 Magisk / KernelSU 的 NetBird 模块。代码由 Agent 维护，下面这些约定必须遵守，改完代码后先过对应测试。

## 版本号：只改一个地方

版本号唯一来源是仓库根目录的 `VERSIONS`：

```
MODULE=1.5.4
NETBIRD=0.85.2
```

- `MODULE`：模块版本，对应 git tag `vX.Y.Z`。
- `NETBIRD`：随包固定的上游 NetBird 版本。

修改版本后运行：

```sh
sh tools/version.sh sync
sh tools/version.sh check
```

`sync` 会自动更新以下派生文件，**不要手动编辑它们**：

- `module/module.prop` 的 `version` 与 `versionCode`
  （versionCode = `MAJOR*10000 + MINOR*100 + PATCH`，minor/patch 必须 0–99）
- `module/netbird/netbird.version`
- `README.md` 的 `currently v<NETBIRD>`、`README.zh-CN.md` 的 `当前 v<NETBIRD>`
- `CHANGELOG.md` 顶部的 `## Unreleased` → `## v<MODULE> — NetBird v<NETBIRD>`

发布相关文件永远由 CI/bot 生成，不要手写版本号：

- `release-notes.md`
- `update.json`、`module/update.json`、`module/updates/*.json`

完整发布步骤见 [docs/releasing.md](docs/releasing.md)。

## 发布流程速览

- 修改 `VERSIONS`，在 `CHANGELOG.md` 顶部写 `## Unreleased` 段落，运行
  `sh tools/version.sh sync`，提交后打 tag `v<MODULE>` 并 push。
- `.github/workflows/release.yml` 会校验 tag 与 `VERSIONS`、同步状态和测试，然后
  打包、校验并发布：
  - `NETBIRD` 未变化 → 仅代码瘦身包（不含 NetBird 二进制）；
  - `NETBIRD` 变化 → 按架构附带对应 NetBird 二进制的完整包；
  - 每次都会生成通用仅代码包 `magisk-netbird-<versionCode>-<version>.zip`，它是
    唯一匹配 `module.yaml` 中 `release.assetPattern`（`magisk-netbird-*.zip`）的资源；
    按架构包命名为 `magisk-netbird_<arch>-<versionCode>-<version>.zip`，不要改成
    会被该 glob 匹配的名字，否则 KernelSU Modules 的“恰好一个匹配资源”校验会失败。
- 版本号规则、标签校验、不同包的行为都在 `docs/releasing.md` 与
  `module/customize.sh` 顶部注释中有说明。

## 安装器约定（module/customize.sh）

- 持久目录是 `/data/adb/netbird`；`module/customize.sh` 必须兼容 Magisk/KernelSU
  安装环境（busybox/toybox `sh`、`unzip`、`wget`、`tar`、`sha256sum`）。
- 所有持久文件先暂存到 `$NB_DIR/.install.$$`，二进制下载/校验成功后才写入正式
  目录，失败必须保持旧安装完整。
- 仅代码包没有内置二进制：先看 `$NB_BIN_DIR/netbird.version` 标记，再尝试
  `netbird version`；匹配固定版本就复用，否则按 `NETBIRD` 下载对应架构归档并用
  包内 `netbird/netbird_checksums.txt` 校验 SHA-256。下载顺序：官方 GitHub 源 →
  `/data/adb/netbird/mirrors` 自定义镜像 → `customize.sh` 里的
  `NETBIRD_MIRROR_PREFIXES` 内置公共镜像；自定义镜像每行一个前缀
  （`https://mirror.example/`）或含 `{url}` 的模板，`#` 开头为注释。所有源在
  使用前都必须通过 SHA-256 校验。
- 修改 `customize.sh` 后先跑 `sh tests/install.test.sh`（包含模拟安装器测试）。

## 测试

改完代码至少运行与改动相关的测试：

```sh
sh tests/version.test.sh
sh tests/install.test.sh
sh tests/automation.test.sh
sh tests/dns.test.sh
```

工具改动（`tools/nb-dns`）还要在 `tools/nb-dns` 下跑 `go test -race ./...`；
WebUI 改动在 `ui/` 下跑 `npm test` 与 `npm run build`。真机破坏性测试需要
`NETBIRD_DEVICE_TESTS=1`（见 `tests/device-lifecycle.test.sh`）。

## 其他

- 不要提交 `.pi/`、`dist/`、`*.zip`、`adb.log`、本地生成的
  `module/netbird/bin/`、`module/netbird/netbird_checksums.txt` 和 `/module-*/`。
- 上游 NetBird 自动检查/自动发布的构想记录在
  [docs/upstream-auto-release.md](docs/upstream-auto-release.md)（尚未实现）。
- 通知功能在 Android 上必须以 shell uid（`busybox setuidgid 2000`）调用
  `cmd notification post`，并断开 stdin（`</dev/null`）；root uid 0 的通知会被
  新版 Android/HyperOS 静默丢弃。
