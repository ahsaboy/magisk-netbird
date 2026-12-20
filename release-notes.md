## v1.5.8 — NetBird v0.85.2
- Added peer-event automation triggers for a specific peer: peer online, peer offline, and connection type change to P2P or Relayed. Peer state is tracked between evaluations so rules fire only on transitions.
- Added a Notify automation action that sends a system notification with the rule name; notify actions do not conflict with connect/disconnect rules in the same minute.
- Updated the WebUI automation editor for peer triggers and the Notify action, and fixed the edit-rule bottom sheet: opening it no longer auto-focuses an input or pops up the keyboard, and keyboard layout uses native viewport resizing instead of per-frame JS viewport updates to avoid lag and page height deformation.
- 自动化触发条件新增指定 Peer 的上线、下线以及连接方式变为 P2P/Relayed；在两次评估之间记录 Peer 状态，仅在状态切换时触发。
- 自动化动作新增“通知”，使用规则名称发送系统通知；通知动作不会与同一分钟的 connect/disconnect 规则冲突。
- WebUI 自动化编辑器适配 Peer 触发条件与通知动作；修复编辑规则 Bottom Sheet：弹出时不再自动聚焦输入框或弹出键盘，键盘布局交由原生视口处理，移除逐帧 JS 视口计算，避免卡顿和页面高度变形。
