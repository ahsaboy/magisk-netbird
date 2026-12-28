## v1.5.12 — NetBird v0.85.2
- Added battery threshold and power-source automation conditions (`battery<=N`, `battery>=N`, `power:charging`, `power:battery`). Battery/power is queried lazily only when an enabled rule reaches it after higher-priority time/screen gates, reading Linux `power_supply` sysfs first and falling back to `dumpsys battery`; evaluation order is time → screen → battery → peer.
- Updated the WebUI automation editor with battery/power condition controls, validation and hints.
- 自动化新增电量阈值与供电状态条件（`battery<=N`、`battery>=N`、`power:charging`、`power:battery`）。仅在启用规则通过时间/屏幕等高优先级条件后才懒查询，优先读取 Linux `power_supply` sysfs，不可用时回退 `dumpsys battery`；按 时间 → 屏幕 → 电量 → Peer 顺序判定。
- WebUI 自动化编辑器新增电量/供电条件控件、校验与提示。
