## v1.5.9 — NetBird v0.85.2
- Added screen-state automation conditions (screen on/off and sustained duration) plus time-range conditions that support crossing midnight. Screen detection falls back through dumpsys power, window policy and deviceidle; rules are evaluated by priority (time → screen → peer) and only query lower-priority sources when needed, with screen durations accumulated only inside their time window.
- Updated the WebUI automation editor with time-range and screen controls, duration units and clearer hints.
- 自动化新增熄屏/亮屏及持续时长条件，并新增支持跨午夜的时间范围条件；屏幕检测按 dumpsys power → window policy → deviceidle 回退。规则按“时间 → 屏幕 → Peer”优先级短路评估、按需查询，屏幕持续时长仅在时间窗内累计。
- WebUI 自动化编辑器新增时间范围与屏幕条件控件、时长单位和提示。
