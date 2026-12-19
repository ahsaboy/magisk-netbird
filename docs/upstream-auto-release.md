# 上游 NetBird 更新自动检查与发布（构想记录）

状态：构想 / 未实现
记录时间：2026-12-20

## 目标

每天或每周定时检查上游 `netbirdio/netbird` 是否发布了新的二进制版本：

1. 有更新时启动一个 Agent 审查上游改动，判断是否影响本模块对 NetBird 的适配。
2. 没有阻塞问题且测试通过 → 自动发布一个新的小版本。
3. 需要人工介入 → 返回错误（GitHub Actions 失败邮件），并停止自动发布。
4. 同一个上游版本只通知一次：下一次定时检查如果上游没有更新（或该版本已处理/已通知过），不再发邮件。

## 建议流程

由独立 workflow（例如 `.github/workflows/upstream-check.yml`）实现，触发方式：
- `schedule`：每天或每周定时检查；
- `workflow_dispatch`：手动触发，可带强制重跑选项。

### 1. 检测上游更新

- 通过 GitHub API 查询 `netbirdio/netbird` 最新 stable release（忽略 draft / prerelease）。
- 当前随包版本从 `VERSIONS` 的 `NETBIRD` 值解析（`module/netbird/netbird.version` 等是 `tools/version.sh sync` 生成的副本）。
- 与状态文件中已处理的上游版本比较：相同则直接退出 0，不启动 Agent、不发邮件。

### 2. Agent 评审（仅新版本）

把上游变更与模块依赖的 NetBird 接口清单交给 Agent 只读分析：

- `module/netbird/scripts/netbird.service` 用到的 `netbird` 子命令、参数与环境变量
  （`service run`、`--config`、`--daemon-addr`、`--log-file`、`up/down`、`NB_*` 等）；
- `status --json` 与 `status` 输出字段（`module-status.sh`、WebUI 依赖）；
- daemon socket / PID / 日志约定、DNS 相关行为（`dns.sh`、`tools/nb-dns`）；
- 上游 release notes 与相关代码 diff（GitHub compare API 或浅克隆）。

Agent 只输出结构化结果（不直接改仓库或推 tag），例如：

```json
{"verdict": "safe | needs_review", "blocking": ["..."], "summary": "..."}
```

上游 diff 与 release notes 视为不可信输入，防止 prompt injection；Agent 无仓库写权限。

### 3. 确定性门禁与发布

- 无论 Agent 结论如何，先跑现有测试：`go test`、`tests/dns.test.sh`、`tests/automation.test.sh`、UI test/build。
- 测试通过且 Agent 判定 `safe`：
  - 只改 `VERSIONS`（`MODULE` 和/或 `NETBIRD`）并在 `CHANGELOG.md` 顶部写 `## Unreleased` 段落；
  - 运行 `sh tools/version.sh sync`，自动同步 `module.prop`、`netbird.version`、README、CHANGELOG 标题；
  - `release-notes.md` 和更新清单由发布 workflow/bot 自动生成，不要手写；
  - commit、打 tag、触发/调用发布 workflow。
- 否则：
  - 记录该上游版本为 `blocked`（含原因、run 链接）；
  - 以非 0 退出让 workflow 失败，触发 GitHub 失败邮件通知。
- 保守策略建议：Agent 犹豫即 `needs_review`；上游大版本必须人工；只有 patch/minor 才允许自动发布。

### 4. 去重状态

在仓库中提交状态文件（例如 `.github/upstream-state.json`），由 bot 更新：

```json
{
  "upstream_version": "<netbird-version>",
  "status": "released | blocked",
  "run_url": "https://github.com/.../actions/runs/...",
  "reason": "..."
}
```

- 同一上游版本已 `blocked` → 下次定时检查直接跳过并退出 0，不重复发邮件。
- 只有上游出现更新版本，或手动 `workflow_dispatch` 强制重跑时才重新评审。

## 注意事项 / 已知坑

- **GITHUB_TOKEN 推的 tag 不会触发新的 workflow run**。需要把 `release.yml` 改为可 `workflow_call` 由检查 workflow 直接调用，或使用 PAT / GitHub App token 推 tag。
- **版本必须固定为本次评审过的版本**：`VERSIONS` 是唯一版本来源，`release.yml` 从 `tools/version.sh` 读取并校验，不再在构建时动态取 latest。自动发布只需改 `VERSIONS` 并运行 `sh tools/version.sh sync`；仅改代码而不改 `NETBIRD` 时会自动生成不含 NetBird 二进制的瘦身包。详见 `docs/releasing.md`。
- **GitHub 定时任务不可靠**：可能延迟或丢弃运行；公开仓库 60 天无活动会被禁用 schedule；失败邮件默认发给最后修改 cron 的人（且未运行的 schedule 不会发任何邮件）。可额外开 issue 或显式邮件兜底。
- **CI + Agent 无法覆盖真机 Android 行为**（网络、DNS、socket 等）。自动发布应保守，旧版本 release 需保留以便回滚。
- **凭据**：Agent API key 放 GitHub Actions secret；Agent 只读分析，版本号、测试、tag、发布等写操作全部由确定性脚本执行。

## 待定

- 检查频率（每日 / 每周）。
- Agent 使用的模型/API。
- 安全时是直接自动发布，还是先开 PR 自动合并。
- 失败通知方式：仅 workflow 失败邮件，还是同时开 issue / 发显式邮件。
