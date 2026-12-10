## v1.5.2 — NetBird v0.85.0
- Updated the bundled official NetBird client to v0.85.0 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Carries the upstream client security fixes: a userspace WireGuard buffer could seal a packet for the wrong peer, a malformed STUN response could stop a kernel-mode daemon, and routed IP fragments could bypass the userspace firewall ACLs.
- DNS interception benefits from the upstream resolver changes: staggered upstream failover, demoted bad upstreams, EDE 18 failover, and host resolvers refreshed after a network change.
- Removed the unused `NB_CONFIG` export; NetBird v0.84+ no longer reads it and the daemon still receives `--config` explicitly. Upstream v0.84/v0.85 features such as the embedded VNC server and post-quantum ML-KEM stay opt-in and are not exposed by the module.
- 更新随包官方 NetBird 客户端至 v0.85.0，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。
- 包含上游客户端安全修复：用户态 WireGuard 缓冲区可能把封包发给错误的 peer、畸形 STUN 响应可终止内核态守护进程、转发的 IP 分片可绕过用户态防火墙 ACL。
- DNS 接管受益于上游解析器改动：上游错峰故障切换、坏上游降级、EDE 18 故障切换，以及换网后刷新宿主解析器。
- 移除未使用的 `NB_CONFIG` 导出；NetBird v0.84+ 不再读取该变量，守护进程仍通过 `--config` 显式传入。上游 v0.84/v0.85 的内置 VNC 与后量子 ML-KEM 等能力保持可选，模块不对外暴露。
