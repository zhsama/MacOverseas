# MacOverseas 自动化维护 Loop 工具链（v3 分级全自动 · 安全加固版）

参考 yetone（Magpie）的「3 条 Loop + 3 项底座」工作流，针对 `Mac解锁助手（MacOverseas）` 升级为 **真 0-Token 事件驱动 + 外部 PR 沙盒 CI 隔离 + 分级全自动（小/中已复现 Bug 自动修→PR→CI 绿灯→合并→发版→同步主页下载按钮图；重要/高危/外部 PR 仍人工审批并邮件提醒）** 架构。

## 1. 三条 Loop 分工、自动发版边界与静默邮件原则

| Loop | 触发方式 | 核心职责 | 安全红线与邮件提醒边界 |
|---|---|---|---|
| **Loop 1** | **GitHub Webhook 实时触发**（HMAC-SHA256 验签 + 45s 防抖合并 + 过滤维护者自评）+ 本机公众号 `WatchPaths` 自动桥接 + 每日 02:30 CST 兜底对账 | 巡检 GitHub Issues / PR / Release 回访与本机 QQ/公众号投喂箱；明确疑问/排障求助直发 `gh issue comment`；**先复现再修**小/中 Bug，通过 `check_automerge_policy.py` 后调用 `prepare_release.py`（自动升版 + 重渲主页三语 `@3x` 下载按钮图 + 同步三语 README/docs/CHANGELOG）与 `merge_and_release.py`（等 `macos-26` CI 绿灯 → `gh pr merge` → 打包 Universal 2 DMG/ZIP/SHA256 → 发布 GitHub Release → 回访 Issue） | **严禁在宿主机对 `[外部社区]` Fork PR 执行 `bash build.sh` 或自动合并**；严禁直推 `main`、自动关 Issue；常规答疑与小/中自动合入发版静默归档，**仅高危/重要 Draft PR、外部 PR、P0 恶性、未发布高危阻塞、广告争议或 CI/发版失败时发邮件** |
| **Loop 2** | **已独立迁出（不再隶属 MacOverseas）** | 原 X / `@yushubot` 社媒运营升级为工作室级独立 **「宇数DevRel · X 运营 Loop」**（`~/.yushu/x-ops/` + `com.yushu.x-ops-gate` + 独立 T3 Webhook），面向 `@xiaoyuboi` 全部公开主帖与 `yushu-ing` 公开开源生态 | 纯只读零代码侵入；同步收紧为**仅重要问题发邮件**（风控/验证码、高价值严重 Bug、商务争议、死信/异常），常规已回复与入队静默归档 |
| **Loop 3** | 每日北京时间 03:00 | 先跑确定性 `audit_repo.py --ci --local-ops --prune-worktrees`（核验 `rules.json` 零漂移、发版与三语按钮图/网页版本一致性 `L-003`、安全红线、旧品牌名与 `TODO`、`LESSONS.md` 三振计数、清理 `[gone]` 历史 `loop/*` worktree/分支、聚类高频 FAQ）；主干隔离跑 `build.sh`；小清理/FAQ/错题本观察项经 `check_automerge_policy.py` 与 CI 绿灯后自动合入（仅改文档/错题本不切空版本） | 外部 PR 不落宿主机执行；**三振升规修改 `AGENTS.md`** 及触碰高危路径的重构一律停在 Draft PR 并发邮件；全绿与小清理自动合入静默归档不发邮件 |

## 2. 仓库公有文件 vs 本机私有状态目录

所有密钥、游标、队列、草稿与本机桥接脚本均存放在私有目录 `~/.yushu/macoverseas-loop/`（权限 `0600`），绝不进入公开仓库：

- **公开仓库（Git 版本控制）**：
  - `.github/workflows/ci.yml` — GitHub Actions `macos-26` 沙盒 CI（只读权限，验证 `sync-rules`、`build.sh` 全量单测与 `audit_repo.py --ci`）
  - `AGENTS.md` — 产品品味、先复现再修门禁、安全提权红线、v3 分级全自动放权边界与三振升规规范
  - `.agent/LESSONS.md` — 技术错题本（3 个不同日期复发触发升规）
  - `Tools/loop/check_automerge_policy.py` — **v3 默认拒绝策略门禁**（硬拦截 `Helper/`、`Vendor/`、`BuiltInEngines.swift`、`AppUpdater.swift`、`AIHandoff.swift`、`NetworkProber.swift` 非版本号、`Info.plist` 非版本号、`Entitlements.plist`、`build.sh`、`Tools/`、`.github/`、`AGENTS.md`、`LICENSE`、净代码 >350 行、结构增删、未声明域名、缺回归单测 `Tests/*.swift`；并检测 `origin/main` 是否存在未发布高危二进制改动）
  - `Tools/loop/prepare_release.py` — **v3 确定性发版与主页下载图同步脚本**（递增 `Info.plist` 版本/Build、同步 `NetworkProber.swift`、运行 `swift Tools/make-download-btn.swift` 重渲 `assets/btn-download{,-ja,-en}.png`、同步三语 `README*.md` / `docs/index.html` / `docs/llms.txt` / `CHANGELOG.md` 并输出 Release Notes）
  - `Tools/loop/merge_and_release.py` — **v3 确定性 CI 等待 + 自动合入 + Universal 2 打包发版脚本**（复验策略与非外部/非 Draft/无 `CHANGES_REQUESTED`、等待 `build-and-test` 绿灯、`gh pr merge --squash`、干净临时 worktree 跑 `audit_repo.py --ci` + `SKIP_DMG_LAYOUT=1 bash Tools/package.sh` + `shasum -c`、发布 GitHub Release 3 份附件并落盘 `reports/auto-releases.jsonl`）
  - `Tools/loop/fetch_github_delta.py` — Loop 1 增量拉取脚本（`fcntl.flock`、`snapshot_id` 强校验 `ack --id --refresh`、心跳、全量分页评论/文件、PR Reviews、CI Check-Runs、自评防回弹）
  - `Tools/loop/audit_repo.py` — CI 与 Loop 3 共用的确定性静态审计、发版/按钮图/网页版本一致性检查、`LESSONS.md` 计数、残余 worktree 清理、FAQ 聚类与空闲速退
  - `Tools/loop/install_git_guard.sh` — 一键安装本地 Git `pre-push` 防误推 `main` 钩子（`L-008` 兜底）
  - `Tools/loop/notify_feishu.py` — 飞书邮箱 SMTP / Webhook / `feishu_mcp` 通知分发器（仅重要/高危/外部 PR/异常事项调用）
  - `Tools/loop/fetch_x_delta.py` / `Tools/loop/x_reply_guard.py` — 原 Loop 2 历史模板（现役 X 运营已独立迁至 `~/.yushu/x-ops/`）
- **本机私有状态目录（`~/.yushu/macoverseas-loop/`）**：
  - `github-cursor.json` / `github-pending-snapshot.json` — GitHub 增量游标与待确认快照
  - `heartbeat/*.json` & `pending-triggers/*.json` — 各 Loop 存活心跳与 Webhook 失败本地回退队列
  - `webhook-config.json`（`0600`）— T3 Webhook URL 与 HMAC-SHA256 密钥
  - `bin/mp_to_loop1_bridge.py` & `bin/watchdog.py` — 公众号留言自动桥接与每小时 0-Token 外部存活监控（Dead Man's Switch）
  - `blacklist.json` / `team-identities.json` / `notify-config.json` — 黑名单、内部身份补充与通知配置
  - `manual-inbox.md` — QQ 频道与自动桥接的公众号留言收件箱
  - `drafts/`（`github/`、`mp/`）& `reports/`（含 `audit-*.md` 与 `auto-releases.jsonl`）— 静默归档、公众号可审草稿与自动发版台账

## 3. 常用手动验证命令

```bash
# 安装/核验本地防误推 main 的 pre-push 钩子
bash Tools/loop/install_git_guard.sh

# 仅只读检测 GitHub 增量（支持 ack --id <id> --refresh）
python3 Tools/loop/fetch_github_delta.py check

# 校验当前分支是否符合 v3 自动合入与自动发版策略（严格默认拒绝）
python3 Tools/loop/check_automerge_policy.py --base origin/main

# 预演发版版本号计算（--dry-run 不改文件）
python3 Tools/loop/prepare_release.py --bump patch --dry-run

# 正式升版并同步主页三语下载按钮图、README、docs 与 CHANGELOG
python3 Tools/loop/prepare_release.py --bump patch --summary "简短发版亮点" --notes-out /tmp/release-notes.md

# 等待 CI 绿灯并自动合入 + 打包发布 Universal 2 Release（可加 --dry-run）
python3 Tools/loop/merge_and_release.py --pr <NUM> --mode merge-and-release --version <X.Y.Z> --title "简短发版亮点" --notes-file /tmp/release-notes.md

# 运行确定性仓库审计 + 本地运维检查
python3 Tools/loop/audit_repo.py --ci --local-ops

# 全量测试与 Universal 2 编译验签门禁
bash build.sh /tmp/MacOverseas-verify.app && rm -rf /tmp/MacOverseas-verify.app
```
