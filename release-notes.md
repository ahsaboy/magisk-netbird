## v1.5.3 — NetBird v0.85.1
- Updated the bundled official NetBird client to v0.85.1 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Includes upstream client fixes for PTY request bounds and preserving configured preshared keys for idle peers with the kernel backend.
- Added per-rule Android system notifications for automation success, skipped, failed, and conflict outcomes. Legacy rules default to notifications off, and notification failures do not affect network actions.
- Reduced redundant WebUI work in status loading, automation log statistics, and peer sorting; defer network prefetch to idle time and improve long-list rendering.
- 更新随包官方 NetBird 客户端至 v0.85.1，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。
- 包含上游客户端对 PTY 请求长度的检查，以及内核后端保留空闲 Peer 预共享密钥的修复。
- 自动化规则新增独立的 Android 系统通知开关，支持成功、跳过、失败和冲突结果；旧规则默认关闭通知，通知失败不影响网络动作。
- 优化状态加载、自动化日志统计和 Peer 排序中的重复工作；将网络预取延后至空闲时执行，并改善长列表渲染。
