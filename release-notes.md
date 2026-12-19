## v1.5.4 — NetBird v0.85.2
- Fixed automation notifications not appearing: post them as the shell uid (`busybox setuidgid 2000`) instead of root, and detach stdin during rule evaluation so `cmd notification post` succeeds.
- Updated the bundled official NetBird client to v0.85.2 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Includes the upstream `NB_DNS_KEEP_UPSTREAM_ORDER` option to keep the configured DNS upstream order, plus refreshed UBI base images.
- 修复自动化通知不显示的问题：改为以 shell 用户（`busybox setuidgid 2000`）发送通知，避免 root 发送的通知在新版 Android/HyperOS 上被静默丢弃；规则执行时断开 stdin，避免 `cmd notification post` 调用失败。
- 更新随包官方 NetBird 客户端至 v0.85.2，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。
- 包含上游新增的 `NB_DNS_KEEP_UPSTREAM_ORDER` 选项（保持 DNS 上游顺序），以及 UBI 基础镜像刷新。
