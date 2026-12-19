## v1.5.5 — NetBird v0.85.2
- Added per-architecture release packages and code-only ("thin") releases: when NetBird is unchanged, packages omit the NetBird binary and the installer reuses a matching installed binary or downloads the pinned version with SHA-256 verification (with mirror fallback). Releases that update NetBird still bundle the matching architecture binary, and a universal code-only ZIP remains available for KernelSU Modules.
- Moved version numbers into the single-source `VERSIONS` file (`tools/version.sh sync`/`check`); the release workflow validates the tag and sync state, derives `versionCode`, and generates update manifests automatically.
- Added installer and version-sync test coverage; fixed minute-boundary flakiness in the automation test.
- 新增按架构发布包和仅代码（瘦身）发布包：NetBird 未更新时不再附带 NetBird 二进制，安装器会复用已安装且版本匹配的二进制，或按固定版本下载并校验 SHA-256（支持镜像回退）；更新 NetBird 的版本仍附带对应架构二进制，同时保留通用仅代码包供 KernelSU Modules 使用。
- 版本号统一由 `VERSIONS` 单一来源管理（`tools/version.sh sync`/`check`）；发布 workflow 会校验 tag 与同步状态、自动推导 `versionCode` 并生成更新清单。
- 新增安装器与版本同步测试覆盖，并修复自动化测试在分钟边界偶发失败的问题。
