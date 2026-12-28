# Changelog

## v1.5.12 — NetBird v0.85.2
- Added battery threshold and power-source automation conditions (`battery<=N`, `battery>=N`, `power:charging`, `power:battery`). Battery/power is queried lazily only when an enabled rule reaches it after higher-priority time/screen gates, reading Linux `power_supply` sysfs first and falling back to `dumpsys battery`; evaluation order is time → screen → battery → peer.
- Updated the WebUI automation editor with battery/power condition controls, validation and hints.
- 自动化新增电量阈值与供电状态条件（`battery<=N`、`battery>=N`、`power:charging`、`power:battery`）。仅在启用规则通过时间/屏幕等高优先级条件后才懒查询，优先读取 Linux `power_supply` sysfs，不可用时回退 `dumpsys battery`；按 时间 → 屏幕 → 电量 → Peer 顺序判定。
- WebUI 自动化编辑器新增电量/供电条件控件、校验与提示。

## v1.5.11 — NetBird v0.85.2
- Skipped automation results (already connected/disconnected, or daemon not running) are now written to the execution history without sending a system notification; the notification reminder hint reflects that skipped results stay silent.
- 自动化“已跳过”结果（已连接/已断开/守护进程未运行）现在只写入执行记录，不再发送系统通知；同步更新通知提醒提示文案。

## v1.5.10 — NetBird v0.85.2
- Fixed v1.5.9 automation regressions: screen duration tokens are isolated per rule, duration conditions work as levels under all-match for later peer events, range + screen state triggers on state changes inside the window, stale peer snapshots rebuild a baseline after gaps/reboots, per-rule range state handles re-enabling/new rules/restarts, unknown screen reads preserve elapsed time, and rule edits/toggles reset per-rule timers.
- Extended schedule tolerances for long screen durations, stopped any-match schedules from hiding lower-priority peer/screen events inside their tolerance window, added a timeout to dumpsys reads, and broadened window fallback matching.
- 修复 v1.5.9 自动化回归：屏幕时长 token 按规则隔离，全部满足模式下持续时间作为状态条件支持后续 Peer 事件，时间范围 + 屏幕状态支持窗口内状态变化触发；过期 Peer 快照在间隔/重启后重建基准，时间范围状态按规则保存以支持重新启用/新建规则/重启，屏幕读取未知时保留已累计时长，规则编辑与启停会重置对应计时。
- 为长时间屏幕条件扩展日程容忍窗口，修复任一满足模式在容忍窗口内屏蔽低优先级 Peer/屏幕事件的问题；dumpsys 读取增加超时并放宽 window 回退匹配。

## v1.5.9 — NetBird v0.85.2
- Added screen-state automation conditions (screen on/off and sustained duration) plus time-range conditions that support crossing midnight. Screen detection falls back through dumpsys power, window policy and deviceidle; rules are evaluated by priority (time → screen → peer) and only query lower-priority sources when needed, with screen durations accumulated only inside their time window.
- Updated the WebUI automation editor with time-range and screen controls, duration units and clearer hints.
- 自动化新增熄屏/亮屏及持续时长条件，并新增支持跨午夜的时间范围条件；屏幕检测按 dumpsys power → window policy → deviceidle 回退。规则按“时间 → 屏幕 → Peer”优先级短路评估、按需查询，屏幕持续时长仅在时间窗内累计。
- WebUI 自动化编辑器新增时间范围与屏幕条件控件、时长单位和提示。

## v1.5.8 — NetBird v0.85.2
- Added peer-event automation triggers for a specific peer: peer online, peer offline, and connection type change to P2P or Relayed. Peer state is tracked between evaluations so rules fire only on transitions.
- Added a Notify automation action that sends a system notification with the rule name; notify actions do not conflict with connect/disconnect rules in the same minute.
- Updated the WebUI automation editor for peer triggers and the Notify action, and fixed the edit-rule bottom sheet: opening it no longer auto-focuses an input or pops up the keyboard, and keyboard layout uses native viewport resizing instead of per-frame JS viewport updates to avoid lag and page height deformation.
- 自动化触发条件新增指定 Peer 的上线、下线以及连接方式变为 P2P/Relayed；在两次评估之间记录 Peer 状态，仅在状态切换时触发。
- 自动化动作新增“通知”，使用规则名称发送系统通知；通知动作不会与同一分钟的 connect/disconnect 规则冲突。
- WebUI 自动化编辑器适配 Peer 触发条件与通知动作；修复编辑规则 Bottom Sheet：弹出时不再自动聚焦输入框或弹出键盘，键盘布局交由原生视口处理，移除逐帧 JS 视口计算，避免卡顿和页面高度变形。

## v1.5.7 — NetBird v0.85.2
- Added a Management URL row to the WebUI connection details, hidden as `***` by default with a small reveal button. Tapping the address (hidden or visible) opens it in the system browser, or copies it when external opening is unavailable.
- WebUI 连接信息新增"管理地址"一行，默认显示 `***` 隐藏，旁边有小按钮用于查看；点击地址（隐藏或显示状态下）会直接跳转系统浏览器，不支持跳转时改为复制地址。

## v1.5.6 — NetBird v0.85.2
- Improved mirror fallback when the installer downloads the pinned NetBird binary: added more built-in public GitHub proxy mirrors and optional custom mirrors in `/data/adb/netbird/mirrors` (one prefix or `{url}` template per line; `#` comments). Every attempt is still verified against the SHA-256 checksums embedded in the module package.
- 完善安装器下载固定版本 NetBird 二进制时的镜像回退：增加多个内置公共 GitHub 加速镜像，并支持在 `/data/adb/netbird/mirrors` 配置自定义镜像（每行一个前缀或包含 `{url}` 的模板，`#` 开头为注释）；所有下载源仍会使用包内 SHA-256 校验和验证。

## v1.5.5 — NetBird v0.85.2
- Added per-architecture release packages and code-only ("thin") releases: when NetBird is unchanged, packages omit the NetBird binary and the installer reuses a matching installed binary or downloads the pinned version with SHA-256 verification (with mirror fallback). Releases that update NetBird still bundle the matching architecture binary, and a universal code-only ZIP remains available for KernelSU Modules.
- Moved version numbers into the single-source `VERSIONS` file (`tools/version.sh sync`/`check`); the release workflow validates the tag and sync state, derives `versionCode`, and generates update manifests automatically.
- Added installer and version-sync test coverage; fixed minute-boundary flakiness in the automation test.
- 新增按架构发布包和仅代码（瘦身）发布包：NetBird 未更新时不再附带 NetBird 二进制，安装器会复用已安装且版本匹配的二进制，或按固定版本下载并校验 SHA-256（支持镜像回退）；更新 NetBird 的版本仍附带对应架构二进制，同时保留通用仅代码包供 KernelSU Modules 使用。
- 版本号统一由 `VERSIONS` 单一来源管理（`tools/version.sh sync`/`check`）；发布 workflow 会校验 tag 与同步状态、自动推导 `versionCode` 并生成更新清单。
- 新增安装器与版本同步测试覆盖，并修复自动化测试在分钟边界偶发失败的问题。

## v1.5.4 — NetBird v0.85.2
- Fixed automation notifications not appearing: post them as the shell uid (`busybox setuidgid 2000`) instead of root, and detach stdin during rule evaluation so `cmd notification post` succeeds.
- Updated the bundled official NetBird client to v0.85.2 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Includes the upstream `NB_DNS_KEEP_UPSTREAM_ORDER` option to keep the configured DNS upstream order, plus refreshed UBI base images.
- 修复自动化通知不显示的问题：改为以 shell 用户（`busybox setuidgid 2000`）发送通知，避免 root 发送的通知在新版 Android/HyperOS 上被静默丢弃；规则执行时断开 stdin，避免 `cmd notification post` 调用失败。
- 更新随包官方 NetBird 客户端至 v0.85.2，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。
- 包含上游新增的 `NB_DNS_KEEP_UPSTREAM_ORDER` 选项（保持 DNS 上游顺序），以及 UBI 基础镜像刷新。

## v1.5.3 — NetBird v0.85.1
- Updated the bundled official NetBird client to v0.85.1 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Includes upstream client fixes for PTY request bounds and preserving configured preshared keys for idle peers with the kernel backend.
- Added per-rule Android system notifications for automation success, skipped, failed, and conflict outcomes. Legacy rules default to notifications off, and notification failures do not affect network actions.
- Reduced redundant WebUI work in status loading, automation log statistics, and peer sorting; defer network prefetch to idle time and improve long-list rendering.
- 更新随包官方 NetBird 客户端至 v0.85.1，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。
- 包含上游客户端对 PTY 请求长度的检查，以及内核后端保留空闲 Peer 预共享密钥的修复。
- 自动化规则新增独立的 Android 系统通知开关，支持成功、跳过、失败和冲突结果；旧规则默认关闭通知，通知失败不影响网络动作。
- 优化状态加载、自动化日志统计和 Peer 排序中的重复工作；将网络预取延后至空闲时执行，并改善长列表渲染。

## v1.5.2 — NetBird v0.85.0
- Updated the bundled official NetBird client to v0.85.0 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Carries the upstream client security fixes: a userspace WireGuard buffer could seal a packet for the wrong peer, a malformed STUN response could stop a kernel-mode daemon, and routed IP fragments could bypass the userspace firewall ACLs.
- DNS interception benefits from the upstream resolver changes: staggered upstream failover, demoted bad upstreams, EDE 18 failover, and host resolvers refreshed after a network change.
- Removed the unused `NB_CONFIG` export; NetBird v0.84+ no longer reads it and the daemon still receives `--config` explicitly. Upstream v0.84/v0.85 features such as the embedded VNC server and post-quantum ML-KEM stay opt-in and are not exposed by the module.
- 更新随包官方 NetBird 客户端至 v0.85.0，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。
- 包含上游客户端安全修复：用户态 WireGuard 缓冲区可能把封包发给错误的 peer、畸形 STUN 响应可终止内核态守护进程、转发的 IP 分片可绕过用户态防火墙 ACL。
- DNS 接管受益于上游解析器改动：上游错峰故障切换、坏上游降级、EDE 18 故障切换，以及换网后刷新宿主解析器。
- 移除未使用的 `NB_CONFIG` 导出；NetBird v0.84+ 不再读取该变量，守护进程仍通过 `--config` 显式传入。上游 v0.84/v0.85 的内置 VNC 与后量子 ML-KEM 等能力保持可选，模块不对外暴露。

## v1.5.1 — NetBird v0.83.2
- Fixed an Android DNS lifecycle race where Toybox `tr` could spin at 100% CPU if the helper exited while its `/proc/<pid>/cmdline` was being checked; stream the read through `cat` so errors become EOF and cleanup can proceed. ([PR #5](https://github.com/ahsaboy/magisk-netbird/pull/5))
- Made settings PATH setup idempotent, preventing repeated sourcing from duplicating the module and `/system/bin` entries. ([PR #5](https://github.com/ahsaboy/magisk-netbird/pull/5))
- Updated the official NetBird client to v0.83.2 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums. The client now falls back to the system hostname when the device name is empty.
- 修复 Android DNS 生命周期竞态：helper 退出时检查 `/proc/<pid>/cmdline` 可能导致 Toybox `tr` 占满单核；改为通过 `cat` 读取，使读取错误转为 EOF，避免阻塞清理。([PR #5](https://github.com/ahsaboy/magisk-netbird/pull/5))
- 将 settings.sh 中的 PATH 初始化改为幂等，避免重复 source 时反复追加模块路径和 `/system/bin`。([PR #5](https://github.com/ahsaboy/magisk-netbird/pull/5))
- 更新官方 NetBird 客户端至 v0.83.2，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。该版本在设备名为空时回退使用系统主机名。

## v1.5.0 — NetBird v0.83.1
- Added opt-in Android DNS interception for the default network, with a WebUI switch and `netbird.service dns on|off|status|check`. The bundled helper sends peer, custom-zone, and match-domain queries to NetBird, and falls back to the original resolver for names NetBird does not own. DNS interception remains off by default. ([PR #4](https://github.com/ahsaboy/magisk-netbird/pull/4))
- Added IPv4/IPv6 DNS handling, VPN-aware routing, health-based fallback, and ownership-tracked firewall cleanup. Encrypted DNS and non-default networks remain outside the interception scope. ([PR #4](https://github.com/ahsaboy/magisk-netbird/pull/4))
- Updated the bundled official NetBird client to v0.83.1 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- 新增默认关闭的 Android DNS 接管功能，可通过 WebUI 开关或 `netbird.service dns on|off|status|check` 控制。随包提供的 helper 会将 Peer、自定义区域和匹配域名查询交给 NetBird；NetBird 不负责的名称则回退到原解析器。([PR #4](https://github.com/ahsaboy/magisk-netbird/pull/4))
- 新增 IPv4/IPv6 DNS 处理、兼顾 VPN 的路由、健康检查回退及按归属清理防火墙规则；加密 DNS 和非默认网络不在接管范围内。([PR #4](https://github.com/ahsaboy/magisk-netbird/pull/4))
- 更新官方 NetBird 客户端至 v0.83.1，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。

## v1.4.13 — NetBird v0.82.1
- Updated the official NetBird client to v0.82.1 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Hardened SSH authentication and lifecycle handling: reject username changes during JWT authentication, close handshakes and unauthorized sessions, run SFTP through `su`, and default SSH off for stored configs without a peer key.
- Fixed userspace firewall handling of unspecified local addresses, prevented forwarded traffic from exiting its ingress interface, and corrected nftables peer-protocol matching behind IPv6 extension headers.
- Removed peers from the interface when they leave the network map and their lazy connection is idle.
- 更新官方 NetBird 客户端至 v0.82.1，覆盖 x86_64、arm64-v8a 和 armv7；发布时校验上游 SHA-256。
- 加固 SSH 认证与会话管理：拒绝 JWT 认证期间变更用户名，关闭握手中及已失去授权的会话，SFTP 通过 `su` 启动；缺少 peer key 的旧配置默认关闭 SSH。
- 修正用户态防火墙对未指定本地地址的识别，阻止转发流量从入站接口原路发出，并修复 IPv6 扩展头后的 nftables peer 协议匹配。
- peer 离开 network map 且 lazy connection 空闲时，从接口移除该 peer。

## v1.4.12 — NetBird v0.82.0
- Updated the official NetBird client to v0.82.0 for x86_64, arm64-v8a, and armv7; release packaging verifies upstream SHA-256 checksums.
- Fixed Android underlay routing to match NetBird's fwmark, preserving tethered traffic instead of matching every UID 0 packet. Thanks to York Wu for the contribution.
- Compact peer rows and paginated automation history; redesigned automation rules with stable ordering, search/filters, editing, and execution details.
- NetBird updates since v0.81.4 include safer SSH session handling (v0.81.5), more stable HA route selection, `status --table`, and Rosenpass deprecation (v0.82.0).
- 更新 NetBird 官方客户端至 v0.82.0，覆盖 x86_64、arm64-v8a 和 armv7；发布打包时校验上游 SHA-256。
- 修正 Android 下层路由规则，改为匹配 NetBird fwmark，避免 UID 0 规则错误影响热点转发流量。感谢 York Wu 的贡献。
- 精简 Peer 列表并为自动化历史分页；重做规则界面，支持稳定顺序、搜索筛选、编辑和执行详情。
- NetBird 自 v0.81.4 后的更新包括加固 SSH 会话（v0.81.5）、提升 HA 路由稳定性、新增 `status --table` 及弃用 Rosenpass（v0.82.0）。

## v1.4.11 — NetBird v0.81.4
- Added scheduled connect/disconnect rules with priorities and a persistent execution journal.
- Kept the daemon watcher independent from connection state, with 30-second heartbeats and 30/300-second status probes.
- Updated the official NetBird client to v0.81.4 and improved WebUI feedback and mobile behavior.

## v1.4.9 — NetBird v0.81.3

- Updated the bundled official NetBird client from `0.80.0` to `0.81.3` for `x86_64`, `arm64-v8a`, and `armv7` packages, each archive SHA-256 verified against the official release checksums before packaging.
- Carries the upstream v0.81.x client changes: relayed connections in kernel mode no longer require eBPF (replaced by loopback endpoint addressing), one unreachable relay no longer churns the other relay connections, ICE session IDs survive remote restarts with fewer unnecessary reconnects, and the signal stream registration wait is bounded for faster failure detection.
- Re-created the `/dev/netbird` and `/dev/netbird.service` entry-point symlinks on every boot, so the CLI stays reachable after reboot on KernelSU without a mount metamodule (and in late-load mode), where `/dev` is wiped and the module's `system/bin` overlay is not mounted.
- On KernelSU, the dynamic module status is now also published through the `ksud module config` `override.description` key; Magisk and older managers keep reading the periodically refreshed `module.prop`.

## v1.4.8 — NetBird v0.80.0

- Renamed the per-architecture update manifests from `update/` to `updates/` because KernelSU reserves `update` as the pending-update marker.
- Removed the legacy `update/` directory during upgrades so KernelSU does not leave the module in a pending state.
- **Installation recovery (EN):** If installation fails, uninstall the module, back up `/data/adb/netbird/config.json` if it exists, and then install the module again.
- **安装恢复（中文）：** 如果安装失败，请先卸载模块；如存在，请备份 `/data/adb/netbird/config.json`，然后重新安装模块。

## v1.4.7 — NetBird v0.80.0

- Adapted packaging to the KernelSU Modules repository layout and publish one validated universal ZIP for arm64-v8a, armv7, and x86_64.
- Preserved the root update manifest for legacy installs and extended release version parsing to accept prerelease tags.
- Prevented stale diagnostic responses from replacing newer results; forwarding failures now show an error and retry state.

## v1.4.6 — NetBird v0.80.0

- Moved daemon start/stop selection to the module ACTION button with bilingual Volume Up/Down prompts, keeping the WebUI read-only for daemon lifecycle operations.
- Fixed watchdog BusyBox detection and documented the WebUI cgroup workaround.

## v1.4.5 — NetBird v0.80.0

- Streamlined the mobile WebUI with parsed route domains/resolved IPs, automatic peer traffic units, bilingual controls, quieter visuals, and disabled global overscroll stretch.
- Added five-second refresh cooldowns when switching Peers and Networks, while keeping immediate view changes and silent data refreshes.
- Removed Debug actions and the test-only repository directory from the release tree; Network selection controls are integrated into the main Networks card.

## v1.4.4 — NetBird v0.80.0

- Fixed deselection of Network/Route IDs that begin with a dot, such as `.nb.test`.
- Disabled the WebUI page's global overscroll stretch effect while preserving normal scrolling.
- Added regression coverage for Network ID validation and the structured status/Network parsers.

## v1.4.3 — NetBird v0.80.0

- Reworked the KernelSU WebUI into a mobile-first control panel with structured status, peer, network, forwarding, health, profile, state, version, and configuration views.
- Removed the raw log/output panel and replaced command output with parsed cards, lists, badges, empty states, and actionable error messages.
- Added fixed WebUI service actions for Network/Routes selection, health checks, profiles, and stored-state inspection.
- Corrected nested NetBird status JSON parsing for daemon, management, signal, and peer counts; all start controls now require confirmation.
- Fixed Network/Route IDs that begin with a dot, such as `.nb.test`, being rejected when deselecting a route.

## v1.4.2 — NetBird v0.80.0

- Added a KernelSU WebUI control panel with status, start, stop, restart, peers, bounded logs, version, route refresh, and runtime refresh actions.
- Kept the no-argument ACTION entry compatible while adding fixed, validated action dispatch through `action.sh` and `netbird.service`.
- Added `log --once` for non-blocking manager output and propagated route, firewall, CA, daemon, watcher, and cleanup failures through service exit codes.
- Packaged the WebUI in local and GitHub Actions release archives and documented the KernelSU interaction model.

## v1.4.1 — NetBird v0.80.0

- Completed Android IPv4/IPv6 overlay route precedence handling and re-applied root underlay route rules for both families during network changes.
- Added safer Android route-table detection and stale module-rule cleanup across Wi-Fi, cellular, and multi-network configurations.
- Added an automatic userspace firewall and userspace WireGuard fallback for Android kernels without a usable IPv6 `ip6tables` `nat` table, with `NB_FORCE_USERSPACE_FIREWALL` and `NB_WG_KERNEL_DISABLED` overrides.
- Clarified that `NB_DISABLE_IPV6` disables NetBird overlay IPv6 and is not a firewall compatibility workaround.

## v1.4.0 — NetBird v0.80.0

- Updated the bundled official NetBird client from `0.79.0` to `0.80.0` for `x86_64`, `arm64-v8a`, and `armv7` packages. The armv7 package continues to use NetBird's official `linux/armv6` build, which is compatible with the supported 32-bit ARM devices.
- Kept release integrity checks in place: each architecture archive is downloaded from NetBird's official release and verified against its published SHA-256 checksum before packaging.
- Carries the upstream v0.80.0 client fixes for relay disconnect peer notifications, larger daemon IPC responses (up to 16 MiB), safer HTTPS install-script downloads, and Windows service/IPC hardening. Server-side v0.80.0 changes are intentionally not described as module features because this project only bundles the client binary.
- Refreshed the per-architecture Magisk update manifests and legacy arm64 manifest to advertise `v1.4.0-(0.80.0)`.

## v1.3.0 (2026-09-22) — NetBird v0.79.0

- Added a daemon watchdog with configurable consecutive-failure and restart limits, plus a peers/status view for the Magisk module status page.
- Added persistent `.env` configuration for module settings and a configurable NetBird client log-rotation cap, including safer defaults for Android's read-only filesystem layout.
- Fixed stale watcher cleanup, narrowed daemon process matching, escalated failed watcher stops from `TERM` to `KILL`, and corrected watchdog state markers and service-log timestamps.

## v1.2.0 (2026-09-22) — NetBird v0.79.0

- Rebuilt release pipeline: three official-binary builds (`x86_64` / `arm64-v8a` / `armv7`), packaged by GitHub Actions with sha256-verified downloads from the official NetBird releases.
- NetBird 0.74.2 → 0.79.0.
- In-app update banner: install-time per-architecture `updateJson` manifests (`updates/update-*.json`), refreshed on every release.
- Fixes: upgrades now replace the bundled binary; `stop` removes all iptables/ip rules the module added; route rules compare route-table id vs name correctly (no more delete/re-add churn); dynamic `module.prop` description is kept on both the active and staged module directories; added `action.sh` (Magisk v28+ ACTION button).
- Settings: `NB_DISABLE_SSH_CONFIG`, `NB_SKIP_NFTABLES_CHECK`, `NB_SKIP_DNS_PROBE`, `NB_NETWORK_MONITOR`, `NB_STATE_DIR`; opt-in `NB_DISABLE_IPV6` / `NB_DISABLE_FIREWALL`.
- Legacy v1.0.x installs keep working: the root `update.json` now points at the arm64-v8a zip. Re-login may be required after upgrading from the old line.
