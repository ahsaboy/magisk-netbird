# 版本号与发布

## 单一来源

所有版本号都来自仓库根目录的 `VERSIONS`：

```
MODULE=<module-version>
NETBIRD=<netbird-version>
```

`MODULE` 是模块版本（与 git tag `vX.Y.Z` 对应），`NETBIRD` 是随包固定
的 NetBird 版本。不要手动修改下面这些派生位置，统一运行：

```sh
sh tools/version.sh sync
```

同步脚本会根据 `VERSIONS` 自动更新：

- `module/module.prop` 的 `version`（`v<MODULE>-<NETBIRD>`）和 `versionCode`
  （公式 `MAJOR*10000 + MINOR*100 + PATCH`，要求 minor/patch 在 0–99）；
- `module/netbird/netbird.version`；
- `README.md` 的 `currently v<NETBIRD>` 与 `README.zh-CN.md` 的 `当前 v<NETBIRD>`；
- `CHANGELOG.md` 顶部的 `## Unreleased` 标题 → `## v<MODULE> — NetBird v<NETBIRD>`。

`sh tools/version.sh check` 只校验不写入，CI 在发布前会执行它；版本不一致会
直接失败。其他查看命令：

```sh
sh tools/version.sh show
sh tools/version.sh module-version
sh tools/version.sh netbird-version
sh tools/version.sh version-code
```

## 发布步骤

1. 修改 `VERSIONS`：升级模块版本时改 `MODULE`，上游 NetBird 更新时改
   `NETBIRD`（两个版本彼此独立，可以只改其中一个）。
2. 在 `CHANGELOG.md` 顶部新增 `## Unreleased` 段落，写入本次变更（标题里
   不用手写版本号）。
3. 运行 `sh tools/version.sh sync`，确认 `sh tools/version.sh check` 通过。
4. 跑测试，提交并打 tag `v<MODULE>`（例如 `v1.5.5`）推送。
5. `release.yml` 会校验 tag 与 `VERSIONS` 一致、重新生成
   `release-notes.md` 和按架构的 `update-*.json` 清单，并发布完整/瘦身包；
   发布完成后由 bot 提交 `release-notes.md`、`update.json`、
   `module/update.json`、`module/updates/*.json`。

以下文件永远由 CI/脚本生成，不要手写版本号：

- `release-notes.md`
- `update.json`、`module/update.json`、`module/updates/*.json`
- 发布资产名里的 `<versionCode>-<displayVersion>`（自动来自 `VERSIONS`）

## 发布包的二进制策略

- `NETBIRD` 与上一个已发布清单的版本相同 → 仅代码瘦身包（不包含 NetBird
  二进制；安装时复用已安装的版本，否则按 `NETBIRD` 下载并校验 SHA-256）。
- `NETBIRD` 变化 → 按架构生成包含对应 NetBird 二进制的完整包。
- 每次发布还会生成一个通用仅代码包 `magisk-netbird-<versionCode>-<version>.zip`，
  它是唯一匹配 `module.yaml` 中 `assetPattern` 的资源，供 KernelSU Modules 使用。
