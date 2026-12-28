# MacOverseas 错题本与经验档案（LESSONS.md）

记录自动化迭代、PR 审查与人工维护中踩过的坑，防止未来 Agent 重复犯错。

## 升规规则（3-Strikes Promotion Rule）

- 每条教训必须记录：`id`、`category`、`occurrences`（**去重后的不同日期列表 `YYYY-MM-DD`**）、`status`（`watching` | `promoted`）、根因、防线。
- **同一条教训若累计在 ≥ 3 个不同日期出现**，Loop 3 必须创建 Draft PR 将其升级写入仓库根目录 [`AGENTS.md`](../AGENTS.md) 的「已升规永久门禁」章节，并将本文件对应条目标记为 `status: promoted`。
- 本文件位于公开仓库，**严禁写入任何个人隐私、密钥、飞书 ID 或挂人式的贡献者用户名黑名单**（低质量账号黑名单统一维护在本机私有目录 `~/.yushu/macoverseas-loop/blacklist.json`）。

---

## 已升规永久门禁（Promoted）

### L-002 · 首页顶栏胶囊严禁跨语种固定宽度，须自适应测量并覆盖三语/多 Locale 零截断与老窗体迁移
- **category**: `ui-layout`
- **status**: `promoted`
- **occurrences**: `["2026-12-16", "2026-12-18", "2026-12-24"]`（3/3，已升规至 `AGENTS.md` §7 `P-001`）
- **根因**：
  - `2026-12-16` / `2026-12-18`：顶栏新增「问题反馈」「中/日」等液态玻璃胶囊后沿用旧窗体宽度，导致红绿灯与多枚胶囊拥挤或文本截断，且老用户已持久化的 `window frame` 未迁移仍会继续截断；
  - `2026-12-24`（CI Run `#51544417103` → PR #38 `d79f819`）：将「关于作者」提至首页顶栏并收回 `700×396` 时（`d0ce5d6` / `ded20f8`），沿用跨三语固定宽度（`feedbackButton=90pt`、`starButton=102pt`），导致中文开发机通过但在英文 `macos-26` CI 系统字体回退度量下出现 `1–3px` 溢出截断，且 Swift `-O` 下标准库 `precondition` 静默触发 `SIGTRAP (exit 133)` 掩盖具体断言。
- **防线**：已触发三振升规，永久写入 [`AGENTS.md`](../AGENTS.md) §7「已升规永久门禁（`P-001`）」：顶栏一律走实时测量自适应布局（`layoutTopbarPills()`）并核验 `700×396` 与老用户窗体迁移；`Tests/LaunchpadTests.swift` 保持 `-O` 友好诊断 `precondition` 并在三语 + `zh-Hans`/`en`/`ja` 系统 Locale 下执行严格 `textW <= availW` 零截断断言。

---

## 活跃观察条目（Watching）

### P-001 · 桥接凭据须绑定服务商和完整目的地址
- **category**: `security-keychain`
- **status**: `watching`
- **occurrences**: `["2026-12-20"]`（1/3）
- **根因**：只按服务商缓存会让不同自定义地址共用密钥，独立绘图服务也可能沿用对话密钥。保存后续的证书授权和服务启动还可能单独失败。
- **防线**：仅在显式保存时写入系统钥匙串，按服务商、地址和用途匹配。以本次保存且读回成功的凭据回执判断能否清理旧缓存，用临时文件验证旧回执和取消路径。

### P-002 · 上游新增的流式绘图路径必须共用本地发送限制
- **category**: `privacy`
- **status**: `watching`
- **occurrences**: `["2026-12-21"]`（1/3）
- **根因**：上游 1.3.1 在输出前言后可直接处理绘图工具，原先只在普通回复入口校验的参考图限制无法覆盖新路径。
- **防线**：在调用绘图服务前统一校验参数和目标，用离线测试同时覆盖普通回复与已输出文本的流式回复，确认拒绝时外发次数为零。

### L-001 · 图标生成禁止直接依赖 CoreGraphics 解析带滤镜 SVG
- **category**: `build-assets`
- **status**: `watching`
- **occurrences**: `["2026-12-16"]`（1/3）
- **根因**：包含 `feGaussianBlur` 等复杂滤镜的 SVG 在 CoreGraphics / `NSImage` 下无法可靠还原，容易产出糊图或透明通道异常。
- **防线**：仓库同时保留矢量源文件 `Tools/AppIcon.svg` 与 1024×1024 主栅格 `Tools/AppIcon-1024.png`；`Tools/make-icon.swift` 只从主 PNG 派生 iconset，生成后需用 `iconutil` 解包核验 10 个尺寸透明通道。

### L-003 · 发版前后必须核验 README 下载链接、下载按钮图、Info.plist 版本与 Release 3 份附件一致性
- **category**: `release-consistency`
- **status**: `watching`
- **occurrences**: `["2026-12-17", "2026-12-20"]`（2/3）
- **根因**：仓库文档先行指向 `/releases` 或新版本号而未同步执行 `Tools/package.sh` 上传附件，或升版后漏掉重新生成首页下载主按钮图（`assets/btn-download*.png`，导致 `v1.3.0`/`v1.3.1` 页面一度仍显示旧版 `v1.2.3` 按钮图）。
- **防线**：发版前必须运行 `swift Tools/make-download-btn.swift` 从 `Info.plist` 自动重渲三语下载按钮图（`assets/btn-download{,-ja,-en}.png`），并同步核验 `Info.plist`（`CFBundleShortVersionString`）、三语 `README` 下载直链与按钮图、3 份 Release 附件（`.dmg` / `.zip` / `SHA256.txt`）及 `CHANGELOG.md` 一一对应。

### L-004 · X（Twitter）全站搜索短时间连发会立即触发 HTTP 429 限流
- **category**: `loop-ops`
- **status**: `watching`
- **occurrences**: `["2026-12-17"]`（1/3）
- **根因**：通过 `opencli twitter search` 在同一分钟内连续发起多次 `SearchTimeline` 请求会被 X 会话配额立即 429 限流（冷却 15～30 分钟）。
- **防线**：Loop 2 每轮最多只执行 1 次合并关键词的 `twitter search`，巡检间隔保持 ≥ 90 分钟；同时对 `@xiaoyuboi` 主题帖回复优先走 `twitter tweets` + `twitter thread` 路线，并确保 429 时优雅降级不中断主流程。

### L-005 · macOS 提权证书信任与叶私钥加载严禁走无头 `osascript` 或持久化 `System.keychain` ACL
- **category**: `security-keychain`
- **status**: `watching`
- **occurrences**: `["2026-12-18"]`（1/3）
- **根因**：`osascript ... with administrator privileges` 会剥离 Aqua 图形会话，导致 `security add-trusted-cert -d` 触发 `-60008`（无法交互）；同时 `SecPKCS12Import` 若未设 `kSecImportToMemoryOnly`，会将叶私钥写入 `System.keychain` 并把 ACL 绑定到初版 ad-hoc 二进制 CDHash，覆盖升级 Helper 后 TLS 握手在 BoringSSL 报 `-25308`（`CSSMERR_CSP_NO_USER_INTERACTION`）导致登录直接断连。
- **防线**：root 提权仅负责写入 `System.keychain` 证书与 `0644` 公开指纹镜像，Admin 信任授权/移除统一在活跃 Aqua GUI 会话调用 `SecTrustSettingsSetTrustSettings` / `RemoveTrustSettings`；守护进程加载 `leaf.p12` 必须启用 macOS 15+ `kSecImportToMemoryOnly` 并持续在 `Tests/QwenBridgeTests.swift` 校验零钥匙串私钥泄漏。

### L-006 · 透明 HTTP/1.1 TLS 转发须规范剥离逐跳头与重复 `Content-Length` 并兼容非标 5xx 报错
- **category**: `network-relay`
- **status**: `watching`
- **occurrences**: `["2026-12-18"]`（1/3）
- **根因**：透明转发原始请求头时未先过滤 `Content-Length` / `Host` 及逐跳头即追加第二份 `Content-Length`，导致阿里 SLB 按 RFC 7230 §3.3.2 拒绝 OAuth `POST` 报 `HTTP 400`；此外上游网关 `302 Location: http://...` 会导向未监听的 80 端口，Cloudflare 瞬时 502 返回 RFC 7807 JSON / HTML 也会污染 Siri 卡片。
- **防线**：旧版透传逻辑已移除。未识别的请求、外部登录与重定向都在本机终止，网络失败只能在用户选择的目标内处理。

### L-007 · 新增提权/外连子系统或重构 UI 后须同轮同步三语 README 披露与清理废弃 UI 死代码
- **category**: `docs-and-hygiene`
- **status**: `watching`
- **occurrences**: `["2026-12-18"]`（1/3）
- **根因**：功能快速迭代（如 `4×2` 首页改版、快捷键 `⌘8→⌘0`、新增 `QwenBridge` 提权与外连端点）后，容易遗留旧版未引用的 UI 类死代码（如 `Sources/GlassUI.swift` 遗留 6 个旧控件类共 424 行）及 `README.md` / `README.ja.md` 权限边界、外部端点披露与旧快捷键漂移。
- **防线**：凡引入新提权路径、外部网络端点或改版 UI/快捷键，合并前须同步核对中/日/英三份 README 的权限边界与隐私披露章节（对齐 `AGENTS.md` §1.4），并在 Loop 3 每日巡检中扫描零引用死代码及时清理。

### L-008 · 自动化 Loop 切分支必须加 `--no-track` 并显式推送 `HEAD:refs/heads/loop/<slug>` 防止误推 `origin/main`
- **category**: `loop-ops`
- **status**: `watching`
- **occurrences**: `["2026-12-19"]`（1/3）
- **根因**：当本地 Git 仓库配置了 `push.default = upstream` 时，若自动化 Loop 从 `origin/main` 切出 `loop/*` 分支未显式加 `--no-track`，新分支会自动绑定 `origin/main` 为上游；随后执行隐式 `git push` 或 `git push origin HEAD` 会直接将提交推上 `origin/main`，触发 `AGENTS.md` §5 严禁自动推送主干的半自动红线。
- **防线**：自动化 Loop 创建分支或临时 worktree 一律使用 `git worktree add --no-track -b loop/<slug> <dir> origin/main`（或 `git checkout --no-track -b ...`），推送前核验无 `origin/main` 上游跟踪并始终使用显式完整 refspec `git push -u origin HEAD:refs/heads/loop/<slug>`，推送后复核 `origin/main` 指针未变动。

### L-009 · 单元测试必须显式锁定确定性基线语言且 GitHub Actions CI Runner 须匹配 macOS 26 SDK
- **category**: `ci-and-tests`
- **status**: `watching`
- **occurrences**: `["2026-12-21"]`（1/3）
- **根因**：首次接入 `.github/workflows/ci.yml` 时连续出现 2 次 CI 失败：`Tests/main.swift` 与 `Tests/LaunchpadTests.swift` 未显式锁定测试基线语言，隐式继承宿主机 `Locale.preferredLanguages`，导致中文开发机全绿但在英文 CI / 海外 Mac 报 `FAIL: US allowed`；随后 `macos-15` Runner 因缺少 macOS 26 SDK 中的 `NSGlassEffectView` / `NSGlassEffectContainerView` 符号编译报错。
- **防线**：所有测试入口必须显式锁定确定性基线语言（`AppLanguageManager.withLanguage(.zhHans)` / `.apply(preference: .zhHans)`，多语断言单独显式切换），禁止隐式依赖宿主机系统语言；`.github/workflows/ci.yml` 固定运行在 `macos-26`（或更高含 Liquid Glass SDK 的 Runner），引入新版 macOS SDK 符号前须同步核验 CI Runner SDK 版本。

### L-010 · 增量巡检游标 `ack --refresh` 严禁全量覆盖实时快照，防止并发窗口新 Issue 或外部评论被静默吞单
- **category**: `loop-ops`
- **status**: `watching`
- **occurrences**: `["2026-12-22"]`（1/3）
- **根因**：Loop 1 `Tools/loop/fetch_github_delta.py` 的 `ack --refresh` 曾直接拉取实时全量 Open Issues/PR 覆写 `github-cursor.json`，导致 `check` 到 `ack` 并发窗口内新开 Issue（如 #27）、外部新评论或单次超 10 条（`keep_last`）截断突发评论被静默吞单，且刷新遇瞬时 GitHub API 抖动时会直接中断游标确认。
- **防线**：增量巡检游标 `ack --refresh` 一律采用基于待确认快照的安全 merge-refresh——严禁把并发窗口新开外部 Issue/PR 写入游标，仅在既有 Issue 标题与正文未变且 `0 < delta_count <= len(raw_comments)` 区间内全部新评论均为内部自回复时才推进计数器，刷新失败时须 `try/except` 优雅降级保留待确认快照提交并持续用沙盒并发回归单测覆盖。

### L-011 · 多行 NSTextField 高度预测量须与实际对齐方式一致并在英文系统 Locale 下交叉验测
- **category**: `ui-layout`
- **status**: `watching`
- **occurrences**: `["2026-12-26"]`（1/3）
- **根因**：`Sources/main.swift` 的 `showNotice(...)` 在预测量多行 `details` 高度时未为 `measureField` 设置 `alignment = .center`（默认 `.natural`），而随后 `body.addText(...)` 以 `.center` 居中渲染；在中文开发机上居中与左对齐同为 5 行（`75px`），但在英文系统 Locale（如 GitHub Actions `macos-26` CI 的 `Locale.preferredLanguages = ["en"]`）的日文字体回退与居中折行下会多折出 1 行（`90px > 79px`），导致 `v1.4.6` 主干 CI（Run `#51780587342`）在 `LaunchpadTests.swift:1575` 报垂直裁切失败且真实影响英文系统下的日文弹窗显示。
- **防线**：任何用于计算布局高度的临时 `NSTextField(wrappingLabelWithString:)` 与测试辅助测量函数，必须复制渲染控件的完整字体与 `alignment` 属性；涉及多语弹窗文案或测量逻辑改动时，须在 `-AppleLanguages '(en)'` / `'(ja)'` / `'(zh-Hans)'` 三套系统 Locale 下交叉验测 `ui-tests` 确保严格零裁切。
