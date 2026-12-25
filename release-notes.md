## v1.5.10 — NetBird v0.85.2
- Fixed v1.5.9 automation regressions: screen duration tokens are isolated per rule, duration conditions work as levels under all-match for later peer events, range + screen state triggers on state changes inside the window, stale peer snapshots rebuild a baseline after gaps/reboots, per-rule range state handles re-enabling/new rules/restarts, unknown screen reads preserve elapsed time, and rule edits/toggles reset per-rule timers.
- Extended schedule tolerances for long screen durations, stopped any-match schedules from hiding lower-priority peer/screen events inside their tolerance window, added a timeout to dumpsys reads, and broadened window fallback matching.
- 修复 v1.5.9 自动化回归：屏幕时长 token 按规则隔离，全部满足模式下持续时间作为状态条件支持后续 Peer 事件，时间范围 + 屏幕状态支持窗口内状态变化触发；过期 Peer 快照在间隔/重启后重建基准，时间范围状态按规则保存以支持重新启用/新建规则/重启，屏幕读取未知时保留已累计时长，规则编辑与启停会重置对应计时。
- 为长时间屏幕条件扩展日程容忍窗口，修复任一满足模式在容忍窗口内屏蔽低优先级 Peer/屏幕事件的问题；dumpsys 读取增加超时并放宽 window 回退匹配。
