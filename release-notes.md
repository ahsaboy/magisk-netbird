## v1.5.6 — NetBird v0.85.2
- Improved mirror fallback when the installer downloads the pinned NetBird binary: added more built-in public GitHub proxy mirrors and optional custom mirrors in `/data/adb/netbird/mirrors` (one prefix or `{url}` template per line; `#` comments). Every attempt is still verified against the SHA-256 checksums embedded in the module package.
- 完善安装器下载固定版本 NetBird 二进制时的镜像回退：增加多个内置公共 GitHub 加速镜像，并支持在 `/data/adb/netbird/mirrors` 配置自定义镜像（每行一个前缀或包含 `{url}` 的模板，`#` 开头为注释）；所有下载源仍会使用包内 SHA-256 校验和验证。
