import AppKit
import CryptoKit
import Darwin
import Foundation

// MARK: - Semver Parsing & Comparison (Modeled on Magpie internal/update)

struct AppUpdateSemver: Equatable, Comparable {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: String

    static func parse(_ raw: String) -> AppUpdateSemver? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let plusIdx = s.firstIndex(of: "+") {
            s = String(s[..<plusIdx])
        }
        let core: String
        let pre: String
        if let dashIdx = s.firstIndex(of: "-") {
            core = String(s[..<dashIdx])
            pre = String(s[s.index(after: dashIdx)...])
        } else {
            core = s
            pre = ""
        }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let major = Int(parts[0]), major >= 0,
              let minor = Int(parts[1]), minor >= 0,
              let patch = Int(parts[2]), patch >= 0 else {
            return nil
        }
        return AppUpdateSemver(major: major, minor: minor, patch: patch, prerelease: pre)
    }

    static func < (lhs: AppUpdateSemver, rhs: AppUpdateSemver) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        return comparePrerelease(lhs.prerelease, rhs.prerelease) < 0
    }

    /// SemVer 2.0.0 §11 prerelease ordering: empty (stable) > any prerelease; numeric compared numerically.
    private static func comparePrerelease(_ a: String, _ b: String) -> Int {
        if a == b { return 0 }
        if a.isEmpty { return 1 }
        if b.isEmpty { return -1 }
        let xs = a.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let ys = b.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        for i in 0..<min(xs.count, ys.count) {
            let xi = xs[i], yi = ys[i]
            let xm = UInt64(xi), ym = UInt64(yi)
            switch (xm, ym) {
            case let (m?, n?):
                if m != n { return m < n ? -1 : 1 }
            case (.some, .none):
                return -1
            case (.none, .some):
                return 1
            case (.none, .none):
                if xi != yi { return xi < yi ? -1 : 1 }
            }
        }
        if xs.count == ys.count { return 0 }
        return xs.count < ys.count ? -1 : 1
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let c = parse(candidate), let cur = parse(current) else { return false }
        return c > cur
    }

    static func isReleaseVersion(_ raw: String) -> Bool {
        guard let v = parse(raw) else { return false }
        if v.prerelease.contains("dirty") { return false }
        // Reject git-describe suffixes like "3-g0bcb2cc"
        if let dash = v.prerelease.firstIndex(of: "-") {
            let before = v.prerelease[..<dash]
            let after = v.prerelease[v.prerelease.index(after: dash)...]
            if !before.isEmpty, before.allSatisfy(\.isNumber), after.hasPrefix("g") {
                return false
            }
        }
        return true
    }

    var normalizedString: String {
        prerelease.isEmpty ? "\(major).\(minor).\(patch)" : "\(major).\(minor).\(patch)-\(prerelease)"
    }
}

// MARK: - Mirror Prefix Validation (Zero-Trust HTTPS Prefix Only)

enum AppUpdateMirror {
    static func normalizeAndValidate(_ raw: String) -> Result<String, AppUpdateError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success("") }
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let comps = URLComponents(string: trimmed),
              comps.scheme?.lowercased() == "https",
              let host = comps.host, !host.isEmpty else {
            return .failure(.invalidMirrorURL(trimmed))
        }
        return .success(trimmed.hasSuffix("/") ? trimmed : trimmed + "/")
    }

    static func isGitHubDownloadHost(_ host: String) -> Bool {
        let h = host.lowercased()
        // Never rewrite api.github.com through third-party download mirrors
        if h == "api.github.com" { return false }
        return h == "github.com" || h.hasSuffix(".github.com") || h.hasSuffix(".githubusercontent.com")
    }

    static func apply(prefix: String, to rawURL: String) -> String {
        let clean = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let u = URL(string: rawURL),
              let host = u.host,
              isGitHubDownloadHost(host) else {
            return rawURL
        }
        let normalized = clean.hasSuffix("/") ? clean : clean + "/"
        if rawURL.hasPrefix(normalized) { return rawURL }
        return normalized + rawURL
    }
}

// MARK: - Release Models & Parsers

struct AppUpdateAsset: Equatable {
    let name: String
    let browserDownloadURL: String
    let apiAssetURL: String?
    let size: Int64
    var sha256: String
}

struct AppUpdateRelease: Equatable {
    let tagName: String
    let version: String
    let title: String
    let notes: String
    let releasePageURL: String
    let zipAsset: AppUpdateAsset?
    let sha256AssetURL: String?
    let sha256AssetAPIURL: String?
    /// True only when the SHA-256 checksum came directly from GitHub (API digest or direct SHA256.txt), never from an untrusted mirror.
    let checksumTrustedByGitHub: Bool
    let discoveredViaMirror: Bool
}

enum AppUpdateStuckReason: Equatable {
    case notInAppBundle
    case translocated
    case readOnlyVolume

    var localizedGuidance: String {
        switch self {
        case .notInAppBundle:
            return L(
                "当前不是从 .app 应用包运行（开发构建模式），暂不支持原地替换；请前往发布页下载正式版。",
                ja: "現在は .app バンドル外（開発ビルド）から実行中のため自動置換できません。リリースページから正式版を入手してください。",
                en: "Running outside an .app bundle (development build). Download a packaged release from GitHub instead."
            )
        case .translocated:
            return L(
                "当前应用位于系统临时隔离路径（未移出「下载」文件夹），macOS 不允许原地覆盖。请先将 Mac解锁助手 拖入「应用程序」文件夹后再使用自动更新。",
                ja: "アプリが一時隔離パス（App Translocation）で起動中のため自動更新できません。一度「アプリケーション」フォルダへ移動してから起動してください。",
                en: "macOS launched this app from a translocated temporary path. Move MacOverseas to /Applications first to enable automatic updates."
            )
        case .readOnlyVolume:
            return L(
                "当前正直接从只读磁盘映像（DMG）运行，无法原地更新。请先把 Mac解锁助手 拖入「应用程序」文件夹再打开。",
                ja: "読み取り専用のディスクイメージ（DMG）から直接起動中のため更新できません。「アプリケーション」フォルダへコピーしてから開いてください。",
                en: "Running directly from a read-only disk image (DMG). Drag MacOverseas into /Applications first to enable automatic updates."
            )
        }
    }
}

enum AppUpdateStep: Equatable {
    case downloading
    case retrying(attempt: Int)
    case switchingToAPIRoute
    case verifyingChecksum
    case unpackingAndVerifying

    var localizedLabel: String {
        switch self {
        case .downloading:
            return L("正在下载更新包…", ja: "アップデートをダウンロード中…", en: "Downloading update…")
        case .retrying(let attempt):
            return L("连接中断，断点续传第 \(attempt) 次重试…", ja: "接続が中断されました。レジューム再試行中（\(attempt)回目）…", en: "Connection dropped — resuming (retry \(attempt))…")
        case .switchingToAPIRoute:
            return L("直连通道繁忙，自动切换 GitHub API 通道…", ja: "通常ルート混雑中・GitHub API 経由へ切替中…", en: "Download route busy — switching to GitHub API route…")
        case .verifyingChecksum:
            return L("正在校验 SHA-256 完整性…", ja: "SHA-256 チェックサムを検証中…", en: "Verifying SHA-256 integrity…")
        case .unpackingAndVerifying:
            return L("正在解压并验证应用签名…", ja: "展開およびコード署名を検証中…", en: "Unpacking and verifying signature…")
        }
    }
}

enum AppUpdateState: Equatable {
    case idle
    case checking
    case upToDate(currentVersion: String, checkedAt: Date)
    case available(AppUpdateRelease)
    case downloading(release: AppUpdateRelease, step: AppUpdateStep, doneBytes: Int64, totalBytes: Int64, bytesPerSecond: Double)
    case readyToInstall(release: AppUpdateRelease, stagedURL: URL, bundleURL: URL)
    case installing(release: AppUpdateRelease)
    case failed(message: String, release: AppUpdateRelease?, mirrorUsed: String?, canRetryDirect: Bool)
}

enum AppUpdateError: LocalizedError, Equatable {
    case invalidMirrorURL(String)
    case missingChecksum
    case untrustedMirrorOnly
    case network(String, mirrorUsed: String?)
    case httpStatus(Int, mirrorUsed: String?)
    case checksumMismatch(mirrorUsed: String?)
    case unpackFailed(String)
    case invalidBundle(String)
    case signatureInvalid(String)
    case teamIdentifierMismatch(expected: String, actual: String)
    case stuck(AppUpdateStuckReason)
    case needsAdmin
    case adminCancelled
    case installFailed(String)
    case relaunchFailed(String)
    case cancelled

    var mirrorUsed: String? {
        switch self {
        case .network(_, let m), .httpStatus(_, let m), .checksumMismatch(let m):
            return m
        default:
            return nil
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidMirrorURL:
            return L(
                "镜像地址必须是完整的 https:// 网址（如 https://mirror.example/），不支持 http:// 或空格。",
                ja: "ミラーは https:// で始まる完全な URL（例：https://mirror.example/）を入力してください。",
                en: "Mirror must be a valid https:// URL (e.g. https://mirror.example/) with no spaces."
            )
        case .missingChecksum:
            return L(
                "该版本未提供 SHA-256 校验值，为安全起见已拒绝自动安装；请前往 GitHub 发布页手动核对下载。",
                ja: "このリリースには SHA-256 チェックサムがないため安全上インストールを中止しました。GitHub から手動で入手してください。",
                en: "This release does not publish a SHA-256 checksum; refused to install automatically. Download manually from GitHub."
            )
        case .untrustedMirrorOnly:
            return L(
                "当前仅经镜像探测到新版本，未能直连 GitHub 获取官方 SHA-256 校验值。为防镜像篡改，请开启代理后重试，或点下方手动下载。",
                ja: "ミラー経由でのみ新バージョンを検出しましたが、GitHub 公式の SHA-256 を検証できません。安全のためプロキシ経由で再試行するかブラウザからダウンロードしてください。",
                en: "Release was discovered only via mirror without direct GitHub SHA-256 verification. Enable your proxy and retry, or download manually."
            )
        case .network(let detail, let mirror):
            if let mirror, !mirror.isEmpty {
                return L(
                    "通过镜像（\(mirror)）下载失败：\(detail)。可尝试直连 GitHub 或更换镜像。",
                    ja: "ミラー（\(mirror)）経由のダウンロードに失敗：\(detail)。GitHub へ直接接続して再試行できます。",
                    en: "Download via mirror (\(mirror)) failed: \(detail). Try direct GitHub or change mirror."
                )
            }
            return L(
                "连接 GitHub 失败：\(detail)。可检查网络/代理，或点击「加速镜像」填写自备 https:// 镜像前缀后重试。",
                ja: "GitHub への接続に失敗しました：\(detail)。ネットワーク／プロキシを確認するか、ミラーを設定して再試行してください。",
                en: "Couldn't reach GitHub: \(detail). Check your network/proxy or configure an https:// mirror."
            )
        case .httpStatus(let code, let mirror):
            if let mirror, !mirror.isEmpty {
                return L(
                    "镜像返回 HTTP \(code)（\(mirror)）。建议切换为直连 GitHub 重试。",
                    ja: "ミラーが HTTP \(code) を返しました（\(mirror)）。GitHub 直結での再試行をおすすめします。",
                    en: "Mirror returned HTTP \(code) (\(mirror)). Try switching back to direct GitHub."
                )
            }
            return L(
                "GitHub 返回 HTTP \(code)，请稍后重试或前往发布页手动下载。",
                ja: "GitHub から HTTP \(code) が返されました。しばらくしてから再試行するかリリースページから入手してください。",
                en: "GitHub returned HTTP \(code). Retry later or download from the Releases page."
            )
        case .checksumMismatch(let mirror):
            if let mirror, !mirror.isEmpty {
                return L(
                    "镜像下载的文件 SHA-256 与 GitHub 官方校验值不一致，已自动拦截并丢弃！请改用直连 GitHub 重试。",
                    ja: "ミラー経由のファイルの SHA-256 が GitHub 公式値と一致しないため破棄しました。GitHub 直結で再試行してください。",
                    en: "Downloaded file from mirror failed GitHub SHA-256 verification and was discarded. Retry direct from GitHub."
                )
            }
            return L(
                "下载包 SHA-256 完整性校验不匹配，已自动丢弃未安装，请重试。",
                ja: "ダウンロードしたファイルの SHA-256 検証に失敗したため破棄しました。再試行してください。",
                en: "Downloaded archive failed SHA-256 verification and was discarded. Please retry."
            )
        case .unpackFailed(let detail):
            return L("解压更新包失败：\(detail)", ja: "更新パッケージの展開に失敗しました：\(detail)", en: "Failed to unpack update archive: \(detail)")
        case .invalidBundle(let detail):
            return L("更新包结构校验未通过（未安装）：\(detail)", ja: "アプリバンドル検証に失敗（未適用）：\(detail)", en: "Update bundle validation failed (not installed): \(detail)")
        case .signatureInvalid(let detail):
            return L("更新包代码签名校验失败（未安装）：\(detail)", ja: "コード署名検証に失敗しました（未適用）：\(detail)", en: "Code signature verification failed (not installed): \(detail)")
        case .teamIdentifierMismatch(let expected, let actual):
            return L(
                "更新包开发者签名团队不匹配（预期 \(expected)，实际 \(actual.isEmpty ? "未签名/Ad-hoc" : actual)），已拒绝安装。",
                ja: "署名チーム ID が一致しないため適用を中止しました（期待：\(expected)、実際：\(actual.isEmpty ? "Ad-hoc" : actual)）。",
                en: "Developer Team ID mismatch (expected \(expected), got \(actual.isEmpty ? "Ad-hoc" : actual)); refused to install."
            )
        case .stuck(let reason):
            return reason.localizedGuidance
        case .needsAdmin:
            return L("当前安装目录需要管理员权限才能替换应用。", ja: "現在のインストール先フォルダの置換には管理者権限が必要です。", en: "Administrator permission is required to update the app in this folder.")
        case .adminCancelled:
            return L("已取消管理员授权，当前版本保持不变。", ja: "管理者認証がキャンセルされたため、現在のバージョンのまま維持しました。", en: "Administrator authorization cancelled; current version unchanged.")
        case .installFailed(let detail):
            return L("替换应用失败（原版本未受影响）：\(detail)", ja: "アプリの置換に失敗しました（旧版は維持されています）：\(detail)", en: "Couldn't replace the app (current version preserved): \(detail)")
        case .relaunchFailed(let detail):
            return L("新版本已安装完成，但自动重启启动器未就绪（\(detail)）；请手动退出后重新打开应用。", ja: "新バージョンは配置済みですが自動再起動に失敗しました（\(detail)）。一度終了して手動で開き直してください。", en: "Update installed, but auto-relaunch couldn't start (\(detail)). Quit and reopen the app manually.")
        case .cancelled:
            return L("已取消下载更新。", ja: "ダウンロードをキャンセルしました。", en: "Update download cancelled.")
        }
    }
}

enum AppUpdateReleaseParser {
    private struct GitHubReleaseDTO: Decodable {
        struct AssetDTO: Decodable {
            let name: String
            let url: String?
            let browser_download_url: String
            let size: Int64?
            let digest: String?
        }
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String
        let draft: Bool?
        let prerelease: Bool?
        let assets: [AssetDTO]?
    }

    static func parseSHA256Digest(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("sha256:") {
            s = String(s.dropFirst("sha256:".count))
        }
        return isValidSHA256Hex(s) ? s : nil
    }

    static func isValidSHA256Hex(_ hex: String) -> Bool {
        hex.count == 64 && hex.unicodeScalars.allSatisfy { sc in
            (sc.value >= 48 && sc.value <= 57) || (sc.value >= 97 && sc.value <= 102)
        }
    }

    static func parseSHA256Sums(_ text: String, filename: String) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            var name = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            if name.hasPrefix("*") { name.removeFirst() }
            if name == filename && isValidSHA256Hex(hash) {
                return hash
            }
        }
        return nil
    }

    static func parseGitHubReleaseJSON(_ data: Data) -> AppUpdateRelease? {
        guard let dto = try? JSONDecoder().decode(GitHubReleaseDTO.self, from: data),
              dto.draft != true,
              let semver = AppUpdateSemver.parse(dto.tag_name) else {
            return nil
        }
        let version = semver.normalizedString
        let assets = dto.assets ?? []
        let expectedZipName = "MacOverseas-\(version)-macOS-Universal.zip"
        let zipDTO = assets.first(where: { $0.name == expectedZipName })
            ?? assets.first(where: { $0.name.lowercased().hasSuffix(".zip") && $0.name.lowercased().contains("macos") })
            ?? assets.first(where: { $0.name.lowercased().hasSuffix(".zip") })
        let shaDTO = assets.first(where: { $0.name.uppercased().contains("SHA256") && $0.name.lowercased().hasSuffix(".txt") })

        let zipAsset: AppUpdateAsset? = zipDTO.map { a in
            let apiURL = (a.url?.hasPrefix("https://api.github.com/") == true) ? a.url : nil
            return AppUpdateAsset(
                name: a.name,
                browserDownloadURL: a.browser_download_url,
                apiAssetURL: apiURL,
                size: max(0, a.size ?? 0),
                sha256: parseSHA256Digest(a.digest) ?? ""
            )
        }

        let shaAPI = (shaDTO?.url?.hasPrefix("https://api.github.com/") == true) ? shaDTO?.url : nil
        return AppUpdateRelease(
            tagName: dto.tag_name,
            version: version,
            title: (dto.name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? dto.tag_name,
            notes: formatReleaseNotes(dto.body ?? ""),
            releasePageURL: dto.html_url,
            zipAsset: zipAsset,
            sha256AssetURL: shaDTO?.browser_download_url,
            sha256AssetAPIURL: shaAPI,
            checksumTrustedByGitHub: !(zipAsset?.sha256.isEmpty ?? true),
            discoveredViaMirror: false
        )
    }

    static func extractTagFromRedirectLocation(_ location: String) -> String? {
        guard let range = location.range(of: "/releases/tag/") else { return nil }
        let tail = String(location[range.upperBound...])
        let tag = tail.split(whereSeparator: { $0 == "?" || $0 == "#" || $0 == "/" }).first.map(String.init) ?? ""
        guard !tag.isEmpty, AppUpdateSemver.parse(tag) != nil else { return nil }
        return tag
    }

    /// Formats GitHub release markdown cleanly for native AppKit text display, removing raw SHA-256 footer blocks.
    static func formatReleaseNotes(_ rawMarkdown: String) -> String {
        let normalized = rawMarkdown.replacingOccurrences(of: "\r\n", with: "\n")
        var lines: [String] = []
        var skippingSHAFooter = false
        var inCodeFence = false
        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("## ") && (trimmed.localizedCaseInsensitiveContains("SHA-256") || trimmed.localizedCaseInsensitiveContains("Checksum")) {
                skippingSHAFooter = true
                continue
            }
            if skippingSHAFooter { continue }
            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                continue
            }
            if trimmed == "---" || trimmed == "***" {
                continue
            }
            if inCodeFence {
                lines.append("  " + trimmed)
                continue
            }
            var clean = line
            if trimmed.hasPrefix("### ") {
                clean = "• " + String(trimmed.dropFirst(4))
            } else if trimmed.hasPrefix("## ") {
                clean = String(trimmed.dropFirst(3))
            } else if trimmed.hasPrefix("# ") {
                clean = String(trimmed.dropFirst(2))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                clean = "  · " + String(trimmed.dropFirst(2))
            }
            clean = clean.replacingOccurrences(of: "**", with: "")
            clean = clean.replacingOccurrences(of: "`", with: "")
            // Strip simple markdown links [label](url) -> label
            while let openB = clean.firstIndex(of: "["),
                  let closeB = clean[openB...].firstIndex(of: "]"),
                  clean.index(after: closeB) < clean.endIndex,
                  clean[clean.index(after: closeB)] == "(",
                  let closeP = clean[clean.index(after: closeB)...].firstIndex(of: ")") {
                let label = String(clean[clean.index(after: openB)..<closeB])
                clean.replaceSubrange(openB...closeP, with: label)
            }
            if clean.trimmingCharacters(in: .whitespaces).isEmpty {
                if lines.last?.isEmpty == false { lines.append("") }
            } else {
                lines.append(clean)
            }
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Resumable Multi-Route Downloader with Stall Guard & SHA-256 Check

final class AppUpdateDownloader: NSObject, URLSessionDataDelegate {
    typealias ProgressHandler = (AppUpdateStep, Int64, Int64, Double) -> Void

    private static let stallTimeout: TimeInterval = 30
    private static let retryBackoffs: [TimeInterval] = [2, 4, 8]
    private static let busyStatuses: Set<Int> = [429, 500, 502, 503, 504]

    private let lock = NSLock()
    private var cancelled = false
    private var activeTask: URLSessionDataTask?
    private var activeSession: URLSession?
    private var idleTimer: DispatchSourceTimer?

    private var fileHandle: FileHandle?
    private var destinationURL: URL?
    private var expectedHave: Int64 = 0
    private var currentDone: Int64 = 0
    private var currentTotal: Int64 = 0
    private var attemptStartTime: CFAbsoluteTime = 0
    private var lastProgressEmit: CFAbsoluteTime = 0
    private var attemptResult: Result<Void, Error>?
    private var attemptSemaphore: DispatchSemaphore?
    private var activeProgress: ProgressHandler?
    private var allowLoopbackHTTP: Bool = false
    private var activeMirrorLabel: String?
    private var receivedRangeRetryNeeded = false

    func cancel() {
        lock.lock()
        cancelled = true
        let task = activeTask
        let timer = idleTimer
        let sem = attemptSemaphore
        if attemptResult == nil {
            attemptResult = .failure(AppUpdateError.cancelled)
        }
        lock.unlock()
        timer?.cancel()
        task?.cancel()
        sem?.signal()
    }

    private func isCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func downloadVerified(
        asset: AppUpdateAsset,
        to destination: URL,
        mirrorPrefix: String,
        allowLoopbackHTTP: Bool = false,
        progress: @escaping ProgressHandler
    ) throws {
        guard AppUpdateReleaseParser.isValidSHA256Hex(asset.sha256.lowercased()) else {
            throw AppUpdateError.missingChecksum
        }
        self.allowLoopbackHTTP = allowLoopbackHTTP
        let fm = FileManager.default
        try? fm.removeItem(at: destination)

        let cleanMirror = mirrorPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let primaryURL = cleanMirror.isEmpty ? asset.browserDownloadURL : AppUpdateMirror.apply(prefix: cleanMirror, to: asset.browserDownloadURL)
        let mirrorUsedForPrimary: String? = (primaryURL != asset.browserDownloadURL) ? cleanMirror : nil

        // Routes:
        // - With user mirror: try mirror only (on error, surface MirrorError so UI offers one-click direct GitHub retry)
        // - Direct GitHub: browser download URL -> automatic switch to GitHub API asset route on busy/stall/timeout (Magpie apiroute.go)
        struct Route {
            let url: String
            let acceptOctetStream: Bool
            let mirrorLabel: String?
            let isAPIFallback: Bool
        }
        var routes: [Route] = [
            Route(url: primaryURL, acceptOctetStream: false, mirrorLabel: mirrorUsedForPrimary, isAPIFallback: false)
        ]
        if mirrorUsedForPrimary == nil, let apiURL = asset.apiAssetURL, !apiURL.isEmpty {
            routes.append(Route(url: apiURL, acceptOctetStream: true, mirrorLabel: nil, isAPIFallback: true))
        }

        var lastError: Error = AppUpdateError.network(L("未知网络错误", ja: "不明なネットワークエラー", en: "Unknown network error"), mirrorUsed: mirrorUsedForPrimary)
        var routeIndex = 0
        var totalRetries = 0

        while routeIndex < routes.count {
            let route = routes[routeIndex]
            if route.isAPIFallback {
                progress(.switchingToAPIRoute, currentBytesOnDisk(destination), asset.size, 0)
            }
            var routeAttempt = 0
            let maxAttemptsOnRoute = route.isAPIFallback ? 2 : (Self.retryBackoffs.count + 1)

            while routeAttempt < maxAttemptsOnRoute {
                if isCancelled() {
                    try? fm.removeItem(at: destination)
                    throw AppUpdateError.cancelled
                }
                if routeAttempt > 0 {
                    totalRetries += 1
                    progress(.retrying(attempt: totalRetries), currentBytesOnDisk(destination), asset.size, 0)
                    let backoff = Self.retryBackoffs[min(routeAttempt - 1, Self.retryBackoffs.count - 1)]
                    if !sleepInterruptible(seconds: backoff) {
                        try? fm.removeItem(at: destination)
                        throw AppUpdateError.cancelled
                    }
                }
                progress(.downloading, currentBytesOnDisk(destination), asset.size, 0)

                do {
                    try runSingleAttempt(
                        urlString: route.url,
                        acceptOctetStream: route.acceptOctetStream,
                        mirrorLabel: route.mirrorLabel,
                        expectedSize: asset.size,
                        expectedSHA256: asset.sha256,
                        destination: destination,
                        progress: progress
                    )
                    // Full file received; verify SHA-256 across entire file on disk.
                    progress(.verifyingChecksum, asset.size, asset.size, 0)
                    let actualHash = try Self.sha256OfFile(at: destination)
                    guard actualHash.lowercased() == asset.sha256.lowercased() else {
                        try? fm.removeItem(at: destination)
                        throw AppUpdateError.checksumMismatch(mirrorUsed: route.mirrorLabel)
                    }
                    return
                } catch let err as AppUpdateError {
                    lastError = err
                    switch err {
                    case .cancelled, .checksumMismatch, .invalidMirrorURL, .missingChecksum:
                        try? fm.removeItem(at: destination)
                        throw err
                    case .httpStatus(let code, _):
                        if Self.busyStatuses.contains(code) {
                            // Busy / 504 on github.com -> switch promptly to API route when available (Magpie leaveRoute)
                            if routeIndex + 1 < routes.count {
                                routeAttempt = maxAttemptsOnRoute
                            } else {
                                routeAttempt += 1
                            }
                        } else {
                            try? fm.removeItem(at: destination)
                            throw err
                        }
                    case .network(_, _):
                        // Switch early to API route if stalled/timed out and API route is available
                        if routeIndex + 1 < routes.count && routeAttempt >= 1 {
                            routeAttempt = maxAttemptsOnRoute
                        } else {
                            routeAttempt += 1
                        }
                    default:
                        try? fm.removeItem(at: destination)
                        throw err
                    }
                } catch {
                    lastError = AppUpdateError.network(error.localizedDescription, mirrorUsed: route.mirrorLabel)
                    routeAttempt += 1
                }
            }
            routeIndex += 1
        }

        try? fm.removeItem(at: destination)
        throw lastError
    }

    private func currentBytesOnDisk(_ url: URL) -> Int64 {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let sz = attrs[.size] as? NSNumber else { return 0 }
        return sz.int64Value
    }

    private func sleepInterruptible(seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if isCancelled() { return false }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return !isCancelled()
    }

    private func isPermittedURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased()
        if scheme == "https" { return true }
        if allowLoopbackHTTP && scheme == "http" {
            let host = url.host?.lowercased() ?? ""
            return host == "127.0.0.1" || host == "localhost" || host == "::1"
        }
        return false
    }

    private func runSingleAttempt(
        urlString: String,
        acceptOctetStream: Bool,
        mirrorLabel: String?,
        expectedSize: Int64,
        expectedSHA256: String,
        destination: URL,
        progress: @escaping ProgressHandler
    ) throws {
        guard let url = URL(string: urlString), isPermittedURL(url) else {
            throw AppUpdateError.network("Blocked non-HTTPS URL", mirrorUsed: mirrorLabel)
        }
        var have = currentBytesOnDisk(destination)
        if expectedSize > 0 && have >= expectedSize {
            if have == expectedSize,
               let h = try? Self.sha256OfFile(at: destination),
               h.lowercased() == expectedSHA256.lowercased() {
                progress(.downloading, have, have, 0)
                return
            }
            try? FileManager.default.removeItem(at: destination)
            have = 0
        }

        for restartPass in 0..<2 {
            if isCancelled() { throw AppUpdateError.cancelled }
            let passHave = (restartPass == 0) ? have : 0
            if restartPass > 0 {
                try? FileManager.default.removeItem(at: destination)
            }
            let sem = DispatchSemaphore(value: 0)
            let cfg = URLSessionConfiguration.ephemeral
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.timeoutIntervalForRequest = Self.stallTimeout
            cfg.timeoutIntervalForResource = 0 // No hard total cap; idle stall timer guards slow/hung streams (Magpie #5572)

            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(configuration: cfg, delegate: self, delegateQueue: queue)

            var req = URLRequest(url: url)
            req.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
            if passHave > 0 {
                req.setValue("bytes=\(passHave)-", forHTTPHeaderField: "Range")
            }
            if acceptOctetStream {
                req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
            }

            lock.lock()
            self.destinationURL = destination
            self.expectedHave = passHave
            self.currentDone = passHave
            self.currentTotal = expectedSize
            self.attemptStartTime = CFAbsoluteTimeGetCurrent()
            self.lastProgressEmit = 0
            self.attemptResult = nil
            self.attemptSemaphore = sem
            self.activeProgress = progress
            self.activeMirrorLabel = mirrorLabel
            self.receivedRangeRetryNeeded = false
            self.fileHandle = nil
            self.activeSession = session
            let task = session.dataTask(with: req)
            self.activeTask = task
            lock.unlock()

            armIdleTimer()
            task.resume()
            sem.wait()

            disarmIdleTimer()
            session.invalidateAndCancel()

            lock.lock()
            let fh = self.fileHandle
            self.fileHandle = nil
            self.activeTask = nil
            self.activeSession = nil
            self.attemptSemaphore = nil
            let res = self.attemptResult
            let needsWholeRestart = self.receivedRangeRetryNeeded
            lock.unlock()

            if let fh {
                _ = Darwin.fsync(fh.fileDescriptor)
                try? fh.close()
            }

            if needsWholeRestart && restartPass == 0 && passHave > 0 {
                continue
            }
            switch res {
            case .success:
                return
            case .failure(let err):
                throw err
            case .none:
                throw AppUpdateError.network(L("下载提前中断", ja: "ダウンロードが中断されました", en: "Download interrupted"), mirrorUsed: mirrorLabel)
            }
        }
    }

    private func armIdleTimer() {
        lock.lock()
        idleTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + Self.stallTimeout)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let task = self.activeTask
            let mirror = self.activeMirrorLabel
            if self.attemptResult == nil {
                self.attemptResult = .failure(AppUpdateError.network(L("下载长时间无数据响应（超时）", ja: "データの受信がタイムアウトしました", en: "Download stalled with no data"), mirrorUsed: mirror))
            }
            self.lock.unlock()
            task?.cancel()
        }
        idleTimer = timer
        lock.unlock()
        timer.resume()
    }

    private func disarmIdleTimer() {
        lock.lock()
        let t = idleTimer
        idleTimer = nil
        lock.unlock()
        t?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url, isPermittedURL(url) else {
            completionHandler(nil)
            return
        }
        var forwarded = request
        // Preserve Range header across GitHub -> S3/CDN redirect (strip Accept: octet-stream if moving off api.github.com)
        if let origRange = task.originalRequest?.value(forHTTPHeaderField: "Range"),
           forwarded.value(forHTTPHeaderField: "Range") == nil {
            forwarded.setValue(origRange, forHTTPHeaderField: "Range")
        }
        if url.host?.lowercased() != "api.github.com" {
            forwarded.setValue(nil, forHTTPHeaderField: "Accept")
        }
        completionHandler(forwarded)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        armIdleTimer()
        guard let http = response as? HTTPURLResponse else {
            finishAttempt(.failure(AppUpdateError.network("Invalid HTTP response", mirrorUsed: activeMirrorLabel)))
            completionHandler(.cancel)
            return
        }
        lock.lock()
        let dest = destinationURL
        let have = expectedHave
        let mirror = activeMirrorLabel
        lock.unlock()

        guard let dest else {
            finishAttempt(.failure(AppUpdateError.network("Missing destination", mirrorUsed: mirror)))
            completionHandler(.cancel)
            return
        }

        if http.statusCode == 416 && have > 0 {
            lock.lock()
            receivedRangeRetryNeeded = true
            lock.unlock()
            completionHandler(.cancel)
            return
        }

        let contentRange = http.value(forHTTPHeaderField: "Content-Range") ?? ""
        let isValidPartial = http.statusCode == 206 && have > 0 && contentRange.hasPrefix("bytes \(have)-")
        if http.statusCode == 206 && !isValidPartial {
            lock.lock()
            receivedRangeRetryNeeded = true
            lock.unlock()
            completionHandler(.cancel)
            return
        }

        guard isValidPartial || http.statusCode == 200 else {
            finishAttempt(.failure(AppUpdateError.httpStatus(http.statusCode, mirrorUsed: mirror)))
            completionHandler(.cancel)
            return
        }

        do {
            let fm = FileManager.default
            let handle: FileHandle
            let effectiveHave: Int64
            if isValidPartial {
                handle = try FileHandle(forWritingTo: dest)
                try handle.seekToEnd()
                effectiveHave = have
            } else {
                fm.createFile(atPath: dest.path, contents: nil, attributes: [.posixPermissions: 0o644])
                handle = try FileHandle(forWritingTo: dest)
                effectiveHave = 0
            }
            let contentLen = http.expectedContentLength > 0 ? (http.expectedContentLength + effectiveHave) : currentTotal
            lock.lock()
            self.fileHandle = handle
            self.currentDone = effectiveHave
            self.currentTotal = max(0, contentLen)
            let cb = self.activeProgress
            lock.unlock()
            cb?(.downloading, effectiveHave, max(0, contentLen), 0)
            completionHandler(.allow)
        } catch {
            finishAttempt(.failure(AppUpdateError.installFailed(error.localizedDescription)))
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        armIdleTimer()
        lock.lock()
        let fh = fileHandle
        let mirror = activeMirrorLabel
        lock.unlock()
        guard let fh else { return }
        do {
            try fh.write(contentsOf: data)
            let now = CFAbsoluteTimeGetCurrent()
            lock.lock()
            currentDone += Int64(data.count)
            let done = currentDone
            let total = currentTotal
            let elapsed = max(0.05, now - attemptStartTime)
            let receivedInPass = max(0, done - expectedHave)
            let speed = Double(receivedInPass) / elapsed
            let shouldEmit = (now - lastProgressEmit) >= 0.12 || (total > 0 && done >= total)
            if shouldEmit { lastProgressEmit = now }
            let cb = activeProgress
            lock.unlock()
            if shouldEmit {
                cb?(.downloading, done, total, speed)
            }
        } catch {
            finishAttempt(.failure(AppUpdateError.installFailed(error.localizedDescription)))
            dataTask.cancel()
        }
        _ = mirror
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        disarmIdleTimer()
        lock.lock()
        let alreadySet = attemptResult != nil
        let wasCancelled = cancelled
        let mirror = activeMirrorLabel
        lock.unlock()
        if alreadySet {
            attemptSemaphore?.signal()
            return
        }
        if wasCancelled {
            finishAttempt(.failure(AppUpdateError.cancelled))
            return
        }
        if let error {
            finishAttempt(.failure(AppUpdateError.network(error.localizedDescription, mirrorUsed: mirror)))
        } else {
            finishAttempt(.success(()))
        }
    }

    private func finishAttempt(_ result: Result<Void, Error>) {
        lock.lock()
        if attemptResult == nil {
            attemptResult = result
        }
        let sem = attemptSemaphore
        lock.unlock()
        sem?.signal()
    }

    static func sha256OfFile(at url: URL) throws -> String {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        var hasher = SHA256()
        while true {
            let chunk = try fh.read(upToCount: 256 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Release Metadata Fetcher (GitHub API -> GitHub Redirect -> Optional Mirror Discovery)

enum AppUpdateClient {
    static let repoSlug = "yushu-ing/MacOverseas"
    static let latestAPIURL = "https://api.github.com/repos/\(repoSlug)/releases/latest"
    static let latestWebURL = "https://github.com/\(repoSlug)/releases/latest"
    static let releasesPageURL = "https://github.com/\(repoSlug)/releases"

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    static func fetchLatestRelease(
        mirrorPrefix: String,
        timeout: TimeInterval = 8
    ) -> Result<AppUpdateRelease, AppUpdateError> {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 4
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        var directFailure: AppUpdateError?

        // 1) Primary: Direct GitHub Releases API (returns JSON + native SHA-256 digest + API asset route)
        if let apiURL = URL(string: latestAPIURL) {
            var req = URLRequest(url: apiURL)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
            switch syncFetch(session: session, request: req, maxBytes: 4 * 1024 * 1024) {
            case .success(let (data, status)):
                if status == 200, var rel = AppUpdateReleaseParser.parseGitHubReleaseJSON(data) {
                    if let zip = rel.zipAsset, zip.sha256.isEmpty {
                        if let fetchedHash = fetchDirectSHA256FromSums(
                            session: session,
                            browserURL: rel.sha256AssetURL,
                            apiURL: rel.sha256AssetAPIURL,
                            filename: zip.name
                        ) {
                            var updatedZip = zip
                            updatedZip.sha256 = fetchedHash
                            rel = AppUpdateRelease(
                                tagName: rel.tagName,
                                version: rel.version,
                                title: rel.title,
                                notes: rel.notes,
                                releasePageURL: rel.releasePageURL,
                                zipAsset: updatedZip,
                                sha256AssetURL: rel.sha256AssetURL,
                                sha256AssetAPIURL: rel.sha256AssetAPIURL,
                                checksumTrustedByGitHub: true,
                                discoveredViaMirror: false
                            )
                        }
                    }
                    return .success(rel)
                } else {
                    directFailure = .httpStatus(status, mirrorUsed: nil)
                }
            case .failure(let err):
                directFailure = .network(err.localizedDescription, mirrorUsed: nil)
            }
        }

        // 2) Fallback: Direct github.com /releases/latest redirect (survives api.github.com 403/429 rate limits)
        if let tag = probeLatestTag(urlString: latestWebURL, timeout: timeout) {
            let semver = AppUpdateSemver.parse(tag)?.normalizedString ?? tag
            let zipName = "MacOverseas-\(semver)-macOS-Universal.zip"
            let zipURL = "https://github.com/\(repoSlug)/releases/download/\(tag)/\(zipName)"
            let shaURL = "https://github.com/\(repoSlug)/releases/download/\(tag)/MacOverseas-\(semver)-SHA256.txt"
            let fetchedHash = fetchDirectSHA256FromSums(session: session, browserURL: shaURL, apiURL: nil, filename: zipName) ?? ""
            let zipAsset = AppUpdateAsset(
                name: zipName,
                browserDownloadURL: zipURL,
                apiAssetURL: nil,
                size: 0,
                sha256: fetchedHash
            )
            return .success(
                AppUpdateRelease(
                    tagName: tag,
                    version: semver,
                    title: tag,
                    notes: "",
                    releasePageURL: "https://github.com/\(repoSlug)/releases/tag/\(tag)",
                    zipAsset: zipAsset,
                    sha256AssetURL: shaURL,
                    sha256AssetAPIURL: nil,
                    checksumTrustedByGitHub: !fetchedHash.isEmpty,
                    discoveredViaMirror: false
                )
            )
        }

        // 3) Read-only discovery fallback via user-configured mirror (never blindly trusted for binary swap)
        let cleanMirror = mirrorPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanMirror.isEmpty {
            let mirroredLatest = AppUpdateMirror.apply(prefix: cleanMirror, to: latestWebURL)
            if let tag = probeLatestTag(urlString: mirroredLatest, timeout: timeout) {
                let semver = AppUpdateSemver.parse(tag)?.normalizedString ?? tag
                let zipName = "MacOverseas-\(semver)-macOS-Universal.zip"
                let zipURL = "https://github.com/\(repoSlug)/releases/download/\(tag)/\(zipName)"
                return .success(
                    AppUpdateRelease(
                        tagName: tag,
                        version: semver,
                        title: tag,
                        notes: "",
                        releasePageURL: "https://github.com/\(repoSlug)/releases/tag/\(tag)",
                        zipAsset: AppUpdateAsset(name: zipName, browserDownloadURL: zipURL, apiAssetURL: nil, size: 0, sha256: ""),
                        sha256AssetURL: nil,
                        sha256AssetAPIURL: nil,
                        checksumTrustedByGitHub: false,
                        discoveredViaMirror: true
                    )
                )
            }
        }

        return .failure(directFailure ?? .network(L("无法连接到 GitHub", ja: "GitHub に接続できません", en: "Unable to reach GitHub"), mirrorUsed: nil))
    }

    private static func fetchDirectSHA256FromSums(
        session: URLSession,
        browserURL: String?,
        apiURL: String?,
        filename: String
    ) -> String? {
        let candidates: [(String, Bool)] = [
            browserURL.map { ($0, false) },
            apiURL.map { ($0, true) },
        ].compactMap { $0 }
        for (urlStr, isAPI) in candidates {
            guard let url = URL(string: urlStr), url.scheme?.lowercased() == "https" else { continue }
            var req = URLRequest(url: url)
            req.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
            if isAPI { req.setValue("application/octet-stream", forHTTPHeaderField: "Accept") }
            if case .success(let (data, status)) = syncFetch(session: session, request: req, maxBytes: 128 * 1024),
               status == 200,
               let text = String(data: data, encoding: .utf8),
               let hash = AppUpdateReleaseParser.parseSHA256Sums(text, filename: filename) {
                return hash
            }
        }
        return nil
    }

    private static func probeLatestTag(urlString: String, timeout: TimeInterval) -> String? {
        guard let url = URL(string: urlString), url.scheme?.lowercased() == "https" else { return nil }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 2
        let del = NoRedirectDelegate()
        let session = URLSession(configuration: cfg, delegate: del, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("MacOverseas/\(appVersionString)", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var resolvedTag: String?
        session.dataTask(with: req) { data, resp, _ in
            if let http = resp as? HTTPURLResponse {
                if let loc = http.value(forHTTPHeaderField: "Location"),
                   let tag = AppUpdateReleaseParser.extractTagFromRedirectLocation(loc) {
                    resolvedTag = tag
                } else if let finalURL = http.url?.absoluteString,
                          let tag = AppUpdateReleaseParser.extractTagFromRedirectLocation(finalURL) {
                    resolvedTag = tag
                } else if let data, !data.isEmpty,
                          let snippet = String(data: data.prefix(64 * 1024), encoding: .utf8),
                          let range = snippet.range(of: "/\(repoSlug)/releases/tag/"),
                          let tag = AppUpdateReleaseParser.extractTagFromRedirectLocation(String(snippet[range.lowerBound...])) {
                    resolvedTag = tag
                }
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + timeout + 2)
        return resolvedTag
    }

    private static func syncFetch(
        session: URLSession,
        request: URLRequest,
        maxBytes: Int
    ) -> Result<(Data, Int), Error> {
        let sem = DispatchSemaphore(value: 0)
        var outcome: Result<(Data, Int), Error> = .failure(URLError(.timedOut))
        session.dataTask(with: request) { data, resp, err in
            if let err {
                outcome = .failure(err)
            } else if let http = resp as? HTTPURLResponse {
                let bytes = data ?? Data()
                if bytes.count > maxBytes {
                    outcome = .failure(URLError(.dataLengthExceedsMaximum))
                } else {
                    outcome = .success((bytes, http.statusCode))
                }
            } else {
                outcome = .failure(URLError(.badServerResponse))
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + (session.configuration.timeoutIntervalForResource + 2))
        return outcome
    }
}

// MARK: - macOS Atomic Bundle Staging, Verification, Swap, Retirement & Detached Relaunch (Magpie-grade)

enum AppBundleUpdater {
    static let expectedBundleID = "com.chuupiaye.macoverseas"
    static let expectedExecutable = "MacOverseas"
    static let stageDirName = ".macoverseas-update"
    static let retiredDirName = ".macoverseas-old"
    static let stagedPayloadName = "payload"
    static let retiredSlots = 64
    private static let lsregisterPath = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    private static let relaunchWaits = ["0.5", "1", "1", "2", "2", "3", "4"]

    static func currentBundleURL() -> URL? {
        let bundleURL = Bundle.main.bundleURL.resolvingSymlinksInPath()
        guard bundleURL.pathExtension == "app" else { return nil }
        guard let exeURL = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let expectedMacOSDir = bundleURL.appendingPathComponent("Contents/MacOS").path
        guard exeURL.deletingLastPathComponent().path == expectedMacOSDir else { return nil }
        return bundleURL
    }

    static func isReadOnlyVolume(at url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    static func stuckReason(for bundleURL: URL?) -> AppUpdateStuckReason? {
        guard let bundleURL else { return .notInAppBundle }
        if bundleURL.path.contains("/AppTranslocation/") {
            return .translocated
        }
        if isReadOnlyVolume(at: bundleURL) {
            return .readOnlyVolume
        }
        return nil
    }

    static func isWritable(directory: URL) -> Bool {
        let probe = directory.appendingPathComponent(".macoverseas-probe-\(UUID().uuidString)")
        let fd = Darwin.open(probe.path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        Darwin.close(fd)
        Darwin.unlink(probe.path)
        return true
    }

    static func stageDirectory(for bundleURL: URL) -> URL {
        let parent = bundleURL.deletingLastPathComponent()
        if isWritable(directory: parent) {
            return parent.appendingPathComponent(stageDirName, isDirectory: true)
        }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return caches.appendingPathComponent("MacOverseas/update", isDirectory: true)
    }

    static func retiredDirectory(near bundleURL: URL) -> URL {
        bundleURL.deletingLastPathComponent().appendingPathComponent(retiredDirName, isDirectory: true)
    }

    static func retiredSlotURL(near bundleURL: URL) -> URL {
        let dir = retiredDirectory(near: bundleURL)
        for slot in 0..<retiredSlots {
            let candidate = dir.appendingPathComponent("\(slot)", isDirectory: true)
            var st = Darwin.stat()
            if Darwin.lstat(candidate.path, &st) != 0 && errno == ENOENT {
                return candidate
            }
        }
        return dir.appendingPathComponent("\(getpid())-\(UUID().uuidString.prefix(8))", isDirectory: true)
    }

    /// Unpacks a SHA-256 verified zip next to `bundleURL` (or in caches when admin elevation will be used),
    /// renames the extracted `.app` to `payload` (no `.app` suffix -> avoids Spotlight ghosts per Magpie #3965),
    /// validates Info.plist, helpers, codesign integrity, TeamIdentifier compatibility, and clears quarantine.
    static func stageVerifiedZip(
        _ zipURL: URL,
        expectedVersion: String,
        currentBundleURL: URL,
        stageBaseDir: URL? = nil,
        requireBundledHelpers: Bool = true
    ) throws -> URL {
        let fm = FileManager.default
        let stageDir = stageBaseDir ?? stageDirectory(for: currentBundleURL)
        let unzipDir = stageDir.appendingPathComponent("unzip", isDirectory: true)
        let payloadURL = stageDir.appendingPathComponent(stagedPayloadName, isDirectory: true)

        try? fm.removeItem(at: unzipDir)
        try? fm.removeItem(at: payloadURL)
        try fm.createDirectory(at: unzipDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])

        let dittoRes = runTool("/usr/bin/ditto", args: ["-x", "-k", zipURL.path, unzipDir.path], timeout: 60)
        guard dittoRes.exitCode == 0 else {
            try? fm.removeItem(at: unzipDir)
            throw AppUpdateError.unpackFailed(dittoRes.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // Find the single top-level .app directory (reject symlinks)
        let topEntries = (try? fm.contentsOfDirectory(at: unzipDir, includingPropertiesForKeys: [.isSymbolicLinkKey, .isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        let appBundles = topEntries.filter { url in
            guard url.pathExtension == "app" else { return false }
            let vals = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            return vals?.isSymbolicLink != true && vals?.isDirectory == true
        }
        guard appBundles.count == 1, let extractedApp = appBundles.first else {
            try? fm.removeItem(at: unzipDir)
            throw AppUpdateError.invalidBundle("Expected single .app bundle in archive, found \(appBundles.count)")
        }

        // Rename away from .app immediately so LaunchServices / Spotlight never registers a duplicate ghost entry
        do {
            try fm.moveItem(at: extractedApp, to: payloadURL)
        } catch {
            try? fm.removeItem(at: unzipDir)
            throw AppUpdateError.unpackFailed(error.localizedDescription)
        }
        try? fm.removeItem(at: unzipDir)
        unregisterLaunchServicesPath(extractedApp.path)

        do {
            try verifyStagedPayload(
                at: payloadURL,
                expectedVersion: expectedVersion,
                currentBundleURL: currentBundleURL,
                requireBundledHelpers: requireBundledHelpers
            )
            // Only remove quarantine AFTER SHA-256 + codesign + bundle identity checks all succeeded
            _ = runTool("/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", payloadURL.path], timeout: 10)
            try? fm.removeItem(at: zipURL)
            return payloadURL
        } catch {
            try? fm.removeItem(at: payloadURL)
            throw error
        }
    }

    static func verifyStagedPayload(
        at payloadURL: URL,
        expectedVersion: String,
        currentBundleURL: URL,
        requireBundledHelpers: Bool = true
    ) throws {
        let infoPlistURL = payloadURL.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            throw AppUpdateError.invalidBundle("Missing or unreadable Contents/Info.plist")
        }

        let currentBundleID = readInfoPlistString(in: currentBundleURL, key: "CFBundleIdentifier") ?? expectedBundleID
        let stagedBundleID = (plist["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard stagedBundleID == currentBundleID else {
            throw AppUpdateError.invalidBundle("CFBundleIdentifier mismatch: \(stagedBundleID)")
        }

        let stagedExe = (plist["CFBundleExecutable"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard stagedExe == expectedExecutable, !stagedExe.contains("/") else {
            throw AppUpdateError.invalidBundle("Unexpected CFBundleExecutable: \(stagedExe)")
        }

        let stagedVersion = (plist["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let expectedNormalized = AppUpdateSemver.parse(expectedVersion)?.normalizedString ?? expectedVersion
        let stagedNormalized = AppUpdateSemver.parse(stagedVersion)?.normalizedString ?? stagedVersion
        guard stagedNormalized == expectedNormalized else {
            throw AppUpdateError.invalidBundle("Version mismatch: expected \(expectedNormalized), got \(stagedVersion)")
        }

        // Main executable must be a regular non-symlink executable file
        let exePath = payloadURL.appendingPathComponent("Contents/MacOS/\(stagedExe)")
        guard isRegularExecutableNonSymlink(exePath) else {
            throw AppUpdateError.invalidBundle("Missing or invalid executable Contents/MacOS/\(stagedExe)")
        }

        if requireBundledHelpers {
            for helperName in ["MacLocationHelper", "MacQwenBridgeHelper"] {
                let helperURL = payloadURL.appendingPathComponent("Contents/Helpers/\(helperName)")
                guard isRegularExecutableNonSymlink(helperURL) else {
                    throw AppUpdateError.invalidBundle("Missing or invalid helper Contents/Helpers/\(helperName)")
                }
            }
        }

        // Strict deep signature verification across all architectures (arm64 + x86_64)
        let verifyRes = runTool("/usr/bin/codesign", args: ["--verify", "--deep", "--strict", "--all-architectures", payloadURL.path], timeout: 25)
        guard verifyRes.exitCode == 0 else {
            throw AppUpdateError.signatureInvalid(verifyRes.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // TeamIdentifier continuity check (Magpie sameSigner):
        // If current installed app is Developer-ID signed, require the exact same TeamIdentifier (prevents downgrade to Ad-hoc or foreign team).
        // If current app is Ad-hoc (team == ""), allow Ad-hoc or valid Developer ID upgrade.
        let currentTeam = readTeamIdentifier(of: currentBundleURL)
        let stagedTeam = readTeamIdentifier(of: payloadURL)
        if !currentTeam.isEmpty && stagedTeam != currentTeam {
            throw AppUpdateError.teamIdentifierMismatch(expected: currentTeam, actual: stagedTeam)
        }
    }

    private static func isRegularExecutableNonSymlink(_ url: URL) -> Bool {
        var st = Darwin.stat()
        guard Darwin.lstat(url.path, &st) == 0 else { return false }
        let isReg = (st.st_mode & S_IFMT) == S_IFREG
        let isExec = (st.st_mode & 0o111) != 0
        return isReg && isExec
    }

    static func readInfoPlistString(in bundleURL: URL, key: String) -> String? {
        let url = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let val = dict[key] as? String else { return nil }
        return val.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func readTeamIdentifier(of bundleURL: URL) -> String {
        let res = runTool("/usr/bin/codesign", args: ["-dv", bundleURL.path], timeout: 10)
        for line in res.output.split(whereSeparator: \.isNewline) {
            let s = String(line)
            if s.hasPrefix("TeamIdentifier=") {
                let team = String(s.dropFirst("TeamIdentifier=".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return team == "not set" ? "" : team
            }
        }
        return ""
    }

    /// Atomically swaps `stagedPayloadURL` into `bundleURL` using APFS/HFS+ `renamex_np(RENAME_SWAP)` (Magpie swap_darwin.go),
    /// preserving the old running bundle in `.macoverseas-old/<slot>` so macOS 13+ `syspolicyd` never blocks relaunch (#2362/#4983).
    static func installStaged(
        _ stagedPayloadURL: URL,
        replacing bundleURL: URL
    ) throws {
        cleanupRetiredBundles(near: bundleURL)
        let oldSlot = retiredSlotURL(near: bundleURL)
        let retiredParent = oldSlot.deletingLastPathComponent()
        let fm = FileManager.default

        do {
            try fm.createDirectory(at: retiredParent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        } catch {
            if isPermissionOrCrossDevice(error) { throw AppUpdateError.needsAdmin }
            throw AppUpdateError.installFailed(error.localizedDescription)
        }

        // Primary path: single-syscall atomic swap via renamex_np(..., RENAME_SWAP)
        let swapRC = Darwin.renamex_np(stagedPayloadURL.path, bundleURL.path, UInt32(RENAME_SWAP))
        if swapRC == 0 {
            syncDirectory(bundleURL.deletingLastPathComponent())
            // Old running bundle is now located at stagedPayloadURL; move it into retired slot
            if Darwin.rename(stagedPayloadURL.path, oldSlot.path) != 0 {
                // Non-fatal: new version is already live at bundleURL; old copy stays in stage dir until next launch
                _ = Darwin.rmdir(retiredParent.path)
            } else {
                try? fm.removeItem(at: stagedPayloadURL.deletingLastPathComponent())
            }
            return
        }

        let swapErr = errno
        if swapErr == EACCES || swapErr == EPERM || swapErr == EROFS || swapErr == EXDEV {
            _ = Darwin.rmdir(retiredParent.path)
            throw AppUpdateError.needsAdmin
        }

        // Fallback path for filesystems without RENAME_SWAP (ENOTSUP / EINVAL / ENOSYS): 2-step rename with rollback
        if swapErr == ENOTSUP || swapErr == EINVAL || swapErr == ENOSYS {
            if Darwin.rename(bundleURL.path, oldSlot.path) != 0 {
                let e = errno
                _ = Darwin.rmdir(retiredParent.path)
                if e == EACCES || e == EPERM || e == EXDEV { throw AppUpdateError.needsAdmin }
                throw AppUpdateError.installFailed(String(cString: strerror(e)))
            }
            if Darwin.rename(stagedPayloadURL.path, bundleURL.path) != 0 {
                let e = errno
                _ = Darwin.rename(oldSlot.path, bundleURL.path) // Rollback!
                _ = Darwin.rmdir(retiredParent.path)
                if e == EACCES || e == EPERM || e == EXDEV { throw AppUpdateError.needsAdmin }
                throw AppUpdateError.installFailed(String(cString: strerror(e)))
            }
            syncDirectory(bundleURL.deletingLastPathComponent())
            try? fm.removeItem(at: stagedPayloadURL.deletingLastPathComponent())
            return
        }

        _ = Darwin.rmdir(retiredParent.path)
        throw AppUpdateError.installFailed(String(cString: strerror(swapErr)))
    }

    static func buildAdminSwapScript(
        stagedPayloadURL: URL,
        bundleURL: URL,
        oldSlotURL: URL,
        staleRetiredURLs: [URL]
    ) -> String {
        let s = shellQuote(stagedPayloadURL.path)
        let b = shellQuote(bundleURL.path)
        let o = shellQuote(oldSlotURL.path)
        let d = shellQuote(oldSlotURL.deletingLastPathComponent().path)
        // Copy across volumes safely if staged is in ~/Library/Caches and target is /Applications:
        // ditto into sibling temp on target volume first, then atomic mv (prevents partial half-copy on power cut).
        let siblingTmp = shellQuote(bundleURL.deletingLastPathComponent().appendingPathComponent(".macoverseas-admin-tmp-\(getpid())").path)
        var script = "set -e; /bin/mkdir -p \(d) && /bin/rm -rf \(siblingTmp) && /usr/bin/ditto \(s) \(siblingTmp) && ( /bin/mv \(b) \(o) || { /bin/rm -rf \(siblingTmp); exit 1; } ) && if /bin/mv \(siblingTmp) \(b); then :; else /bin/mv \(o) \(b); /bin/rm -rf \(siblingTmp); exit 1; fi"
        if !staleRetiredURLs.isEmpty {
            let quoted = staleRetiredURLs.map { shellQuote($0.path) }.joined(separator: " ")
            script = "{ \(script); } || exit 1; /bin/rm -rf \(quoted) 2>/dev/null || true; exit 0"
        }
        return script
    }

    static func installStagedAsAdmin(
        _ stagedPayloadURL: URL,
        replacing bundleURL: URL
    ) throws {
        let oldSlot = retiredSlotURL(near: bundleURL)
        let stale = unusedRetiredBundles(near: bundleURL)
        let script = buildAdminSwapScript(
            stagedPayloadURL: stagedPayloadURL,
            bundleURL: bundleURL,
            oldSlotURL: oldSlot,
            staleRetiredURLs: stale
        )
        let prompt = L(
            "Mac解锁助手正在安装新版本更新。",
            ja: "MacOverseas が新しいバージョンをインストールしています。",
            en: "MacOverseas is installing a software update."
        )
        let appleScript = "do shell script \"\(escapeAppleScript(script))\" with prompt \"\(escapeAppleScript(prompt))\" with administrator privileges"
        let res = runTool("/usr/bin/osascript", args: ["-e", appleScript], timeout: 120)
        if res.exitCode != 0 {
            if res.output.contains("(-128)") || res.output.localizedCaseInsensitiveContains("User canceled") {
                throw AppUpdateError.adminCancelled
            }
            throw AppUpdateError.installFailed(res.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        try? FileManager.default.removeItem(at: stagedPayloadURL.deletingLastPathComponent())
    }

    /// Removes previously retired `.macoverseas-old/<slot>` bundles that no running process still executes from (Magpie retire.go).
    static func cleanupRetiredBundles(near bundleURL: URL) {
        let fm = FileManager.default
        for unused in unusedRetiredBundles(near: bundleURL) {
            try? fm.removeItem(at: unused)
        }
        let dir = retiredDirectory(near: bundleURL)
        _ = Darwin.rmdir(dir.path) // succeeds only if empty
    }

    static func cleanupRetiredBundlesOnLaunch() {
        guard let bundleURL = currentBundleURL() else { return }
        DispatchQueue.global(qos: .background).async {
            cleanupRetiredBundles(near: bundleURL)
        }
    }

    static func unusedRetiredBundles(near bundleURL: URL) -> [URL] {
        let dir = retiredDirectory(near: bundleURL)
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: []
        ) else { return [] }
        var unused: [URL] = []
        for entry in entries {
            let vals = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard vals?.isDirectory == true, vals?.isSymbolicLink != true else { continue }
            if !isAnyProcessRunningFrom(appDir: entry) {
                unused.append(entry)
            }
        }
        return unused
    }

    private static func isAnyProcessRunningFrom(appDir: URL) -> Bool {
        let macOSDir = appDir.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: macOSDir.path) else { return false }
        guard let bins = try? fm.contentsOfDirectory(
            at: macOSDir,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: []
        ) else { return true }
        let paths = bins.compactMap { url -> String? in
            let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return (v?.isRegularFile == true && v?.isSymbolicLink != true) ? url.path : nil
        }
        guard !paths.isEmpty else { return false }
        let res = runTool("/usr/sbin/lsof", args: ["-F", "p", "--"] + paths, timeout: 6)
        // lsof exits 1 with empty output when NO process has any of those executables open
        return !(res.exitCode == 1 && res.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// Builds the Magpie-grade detached relaunch shell script:
    /// waits for `pid` to exit -> retries `open -n` over backoff intervals (defeats LaunchServices -600 procNotFound)
    /// -> falls back to direct `exec` of bundle executable (survives locked screens).
    static func buildRelaunchScript(pid: Int32, bundleURL: URL, logURL: URL?) -> String {
        let exeName = readInfoPlistString(in: bundleURL, key: "CFBundleExecutable") ?? expectedExecutable
        let exePath = bundleURL.appendingPathComponent("Contents/MacOS/\(exeName)").path
        let logPath = logURL?.path ?? "/dev/null"
        let qLog = shellQuote(logPath)
        let qBundle = shellQuote(bundleURL.path)
        let qExe = shellQuote(exePath)
        let waits = relaunchWaits.joined(separator: " ")

        return """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        log=\(qLog)
        note() { echo "$(/bin/date '+%Y-%m-%d %H:%M:%S %z') $*" >> "$log" 2>/dev/null; }
        try_open() { n=$((n+1)); e=$(/usr/bin/open -n \(qBundle) 2>&1 >/dev/null); s=$?; note "open try $n: exit $s $(printf '%s' "$e" | /usr/bin/tr '\\n' ' ')"; return $s; }
        n=0
        note "MacOverseas pid \(pid) exited; reopening \(bundleURL.lastPathComponent)"
        for w in \(waits); do try_open && exit 0; /bin/sleep "$w"; done
        try_open && exit 0
        note "open gave up after $n tries; falling back to direct exec"
        [ -x \(qExe) ] || { note "executable missing"; exit 1; }
        exec \(qExe) </dev/null >/dev/null 2>&1
        """
    }

    static func relaunchLogURL() -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("MacOverseas", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let logURL = dir.appendingPathComponent("relaunch.log")
        if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
           let sz = attrs[.size] as? NSNumber, sz.int64Value > 64 * 1024 {
            let oldURL = dir.appendingPathComponent("relaunch.log.old")
            try? FileManager.default.removeItem(at: oldURL)
            try? FileManager.default.moveItem(at: logURL, to: oldURL)
        }
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        return logURL
    }

    /// Spawns `/bin/sh` in its own POSIX session (`POSIX_SPAWN_SETSID`) and waits for a 1-byte readiness handshake
    /// over fd 3 before returning — guaranteeing the relaunch helper is actually alive before we quit (Magpie #2362/#4983).
    static func scheduleDetachedRelaunch(bundleURL: URL, pid: Int32 = getpid()) throws {
        let body = buildRelaunchScript(pid: pid, bundleURL: bundleURL, logURL: relaunchLogURL())
        let fullScript = "printf . >&3; exec 3>&-; " + body

        var fds: [Int32] = [-1, -1]
        guard Darwin.pipe(&fds) == 0 else {
            throw AppUpdateError.relaunchFailed("pipe() failed (\(errno))")
        }
        let readFD = fds[0]
        let writeFD = fds[1]
        defer { Darwin.close(readFD) }

        // Ensure readFD is CLOEXEC; writeFD must survive into child if writeFD == 3
        _ = Darwin.fcntl(readFD, F_SETFD, FD_CLOEXEC)
        if writeFD == 3 {
            _ = Darwin.fcntl(writeFD, F_SETFD, 0)
        }

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        posix_spawn_file_actions_addopen(&fileActions, STDIN_FILENO, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addclose(&fileActions, readFD)
        if writeFD != 3 {
            posix_spawn_file_actions_adddup2(&fileActions, writeFD, 3)
            posix_spawn_file_actions_addclose(&fileActions, writeFD)
        }

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))

        let argvStrings = ["/bin/sh", "-c", fullScript]
        let cArgv: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) } + [nil]
        defer { cArgv.forEach { if let p = $0 { free(p) } } }

        let envStrings = ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
        let cEnvp: [UnsafeMutablePointer<CChar>?] = envStrings.map { strdup($0) } + [nil]
        defer { cEnvp.forEach { if let p = $0 { free(p) } } }

        var childPid: pid_t = 0
        let spawnRC = Darwin.posix_spawn(&childPid, "/bin/sh", &fileActions, &attr, cArgv, cEnvp)
        Darwin.close(writeFD)
        guard spawnRC == 0 else {
            throw AppUpdateError.relaunchFailed("posix_spawn failed (\(spawnRC))")
        }

        var pfd = pollfd(fd: readFD, events: Int16(POLLIN), revents: 0)
        let pollRC = Darwin.poll(&pfd, 1, 5000)
        if pollRC > 0 {
            var byte: UInt8 = 0
            let n = Darwin.read(readFD, &byte, 1)
            if n == 1 { return }
        }
        Darwin.kill(childPid, SIGKILL)
        var status: Int32 = 0
        _ = Darwin.waitpid(childPid, &status, 0)
        throw AppUpdateError.relaunchFailed("relaunch shell terminated before running")
    }

    private static func isPermissionOrCrossDevice(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSPOSIXErrorDomain {
            return ns.code == Int(EACCES) || ns.code == Int(EPERM) || ns.code == Int(EROFS) || ns.code == Int(EXDEV)
        }
        if ns.domain == NSCocoaErrorDomain {
            return ns.code == NSFileWriteNoPermissionError || ns.code == NSFileWriteVolumeReadOnlyError
        }
        return false
    }

    private static func syncDirectory(_ dir: URL) {
        let fd = Darwin.open(dir.path, O_RDONLY)
        if fd >= 0 {
            _ = Darwin.fsync(fd)
            Darwin.close(fd)
        }
    }

    private static func unregisterLaunchServicesPath(_ path: String) {
        guard FileManager.default.isExecutableFile(atPath: lsregisterPath) else { return }
        _ = runTool(lsregisterPath, args: ["-u", path], timeout: 5)
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func escapeAppleScript(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func runTool(_ path: String, args: [String], timeout: TimeInterval) -> (exitCode: Int32, output: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        let sem = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in sem.signal() }
        do {
            try proc.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        var data = Data()
        let readerGroup = DispatchGroup()
        readerGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            data = pipe.fileHandleForReading.readDataToEndOfFile()
            readerGroup.leave()
        }
        if sem.wait(timeout: .now() + timeout) == .timedOut {
            proc.terminate()
            _ = sem.wait(timeout: .now() + 2)
            return (-2, "Command timed out")
        }
        _ = readerGroup.wait(timeout: .now() + 2)
        return (proc.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}

// MARK: - Main-Thread Update Coordinator (State Machine & Preferences)

final class AppUpdateCoordinator {
    static let autoCheckDefaultsKey = "autoCheckUpdatesV1"
    static let skippedVersionDefaultsKey = "skippedUpdateVersionV1"
    static let mirrorPrefixDefaultsKey = "updateMirrorPrefixV1"
    private static let periodicCheckInterval: TimeInterval = 6 * 60 * 60

    private let defaults: UserDefaults
    private var periodicTimer: Timer?
    private var activeDownloader: AppUpdateDownloader?
    private var checkToken = 0

    private(set) var state: AppUpdateState = .idle {
        didSet {
            if state != oldValue {
                onStateChange?(state)
            }
        }
    }

    var onStateChange: ((AppUpdateState) -> Void)?

    var currentVersion: String {
        if let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           AppUpdateSemver.parse(v) != nil {
            return v
        }
        return appVersionString
    }

    var autoCheckEnabled: Bool {
        get {
            if defaults.object(forKey: Self.autoCheckDefaultsKey) == nil { return true }
            return defaults.bool(forKey: Self.autoCheckDefaultsKey)
        }
        set {
            defaults.set(newValue, forKey: Self.autoCheckDefaultsKey)
        }
    }

    var skippedVersion: String? {
        get {
            let s = defaults.string(forKey: Self.skippedVersionDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (s?.isEmpty == false) ? s : nil
        }
        set {
            if let v = newValue, !v.isEmpty {
                defaults.set(v, forKey: Self.skippedVersionDefaultsKey)
            } else {
                defaults.removeObject(forKey: Self.skippedVersionDefaultsKey)
            }
        }
    }

    var mirrorPrefix: String {
        get {
            defaults.string(forKey: Self.mirrorPrefixDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                defaults.removeObject(forKey: Self.mirrorPrefixDefaultsKey)
            } else {
                defaults.set(trimmed, forKey: Self.mirrorPrefixDefaultsKey)
            }
        }
    }

    var shouldShowHeaderPill: Bool {
        switch state {
        case .available(let rel):
            return skippedVersion != rel.version
        case .readyToInstall:
            return true
        default:
            return false
        }
    }

    var headerPillVersion: String? {
        switch state {
        case .available(let rel): return skippedVersion == rel.version ? nil : rel.version
        case .readyToInstall(let rel, _, _): return rel.version
        default: return nil
        }
    }

    var isReadyToRestart: Bool {
        if case .readyToInstall = state { return true }
        return false
    }

    var isBusyInstalling: Bool {
        if case .installing = state { return true }
        return false
    }

    var isDownloading: Bool {
        if case .downloading = state { return true }
        return false
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    deinit {
        periodicTimer?.invalidate()
    }

    func startScheduledChecks() {
        guard AppUpdateSemver.isReleaseVersion(currentVersion) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            guard let self, self.autoCheckEnabled else { return }
            self.checkForUpdates(silent: true)
        }
        periodicTimer?.invalidate()
        periodicTimer = Timer.scheduledTimer(withTimeInterval: Self.periodicCheckInterval, repeats: true) { [weak self] _ in
            guard let self, self.autoCheckEnabled else { return }
            self.checkForUpdates(silent: true)
        }
    }

    func skipCurrentAvailableVersion() {
        if case .available(let rel) = state {
            skippedVersion = rel.version
            onStateChange?(state)
        }
    }

    func checkForUpdates(silent: Bool, bypassMirror: Bool = false) {
        switch state {
        case .checking, .downloading, .installing:
            return
        case .readyToInstall(let rel, _, _):
            if silent { return }
            // Keep already staged version ready if user opens dialog again unless it's no longer newer
            if AppUpdateSemver.isNewer(rel.version, than: currentVersion) {
                onStateChange?(state)
                return
            }
        default:
            break
        }

        checkToken += 1
        let token = checkToken
        let mirror = bypassMirror ? "" : mirrorPrefix
        let curVer = currentVersion
        if !silent {
            state = .checking
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            let res = AppUpdateClient.fetchLatestRelease(mirrorPrefix: mirror)
            DispatchQueue.main.async { [weak self] in
                guard let self, token == self.checkToken else { return }
                switch res {
                case .success(let rel):
                    if AppUpdateSemver.isNewer(rel.version, than: curVer) {
                        self.state = .available(rel)
                    } else if !silent {
                        self.state = .upToDate(currentVersion: curVer, checkedAt: Date())
                    }
                case .failure(let err):
                    if !silent {
                        self.state = .failed(
                            message: err.localizedDescription,
                            release: nil,
                            mirrorUsed: err.mirrorUsed,
                            canRetryDirect: err.mirrorUsed != nil
                        )
                    }
                }
            }
        }
    }

    func startDownloadAndStage(release: AppUpdateRelease, bypassMirror: Bool = false) {
        guard !isDownloading && !isBusyInstalling else { return }

        guard let bundleURL = AppBundleUpdater.currentBundleURL() else {
            state = .failed(message: AppUpdateStuckReason.notInAppBundle.localizedGuidance, release: release, mirrorUsed: nil, canRetryDirect: false)
            return
        }
        if let stuck = AppBundleUpdater.stuckReason(for: bundleURL) {
            state = .failed(message: stuck.localizedGuidance, release: release, mirrorUsed: nil, canRetryDirect: false)
            return
        }
        guard release.checksumTrustedByGitHub else {
            let err = release.discoveredViaMirror ? AppUpdateError.untrustedMirrorOnly : AppUpdateError.missingChecksum
            state = .failed(message: err.localizedDescription, release: release, mirrorUsed: nil, canRetryDirect: release.discoveredViaMirror)
            return
        }
        guard let zipAsset = release.zipAsset, AppUpdateReleaseParser.isValidSHA256Hex(zipAsset.sha256.lowercased()) else {
            state = .failed(message: AppUpdateError.missingChecksum.localizedDescription, release: release, mirrorUsed: nil, canRetryDirect: false)
            return
        }

        let effectiveMirror = bypassMirror ? "" : mirrorPrefix
        let downloader = AppUpdateDownloader()
        activeDownloader = downloader
        state = .downloading(release: release, step: .downloading, doneBytes: 0, totalBytes: zipAsset.size, bytesPerSecond: 0)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let stageDir = AppBundleUpdater.stageDirectory(for: bundleURL)
            do {
                try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
                let zipDest = stageDir.appendingPathComponent(zipAsset.name)
                try downloader.downloadVerified(
                    asset: zipAsset,
                    to: zipDest,
                    mirrorPrefix: effectiveMirror
                ) { step, done, total, speed in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.activeDownloader === downloader else { return }
                        self.state = .downloading(release: release, step: step, doneBytes: done, totalBytes: total, bytesPerSecond: speed)
                    }
                }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.activeDownloader === downloader else { return }
                    self.state = .downloading(release: release, step: .unpackingAndVerifying, doneBytes: zipAsset.size, totalBytes: zipAsset.size, bytesPerSecond: 0)
                }
                let payloadURL = try AppBundleUpdater.stageVerifiedZip(
                    zipDest,
                    expectedVersion: release.version,
                    currentBundleURL: bundleURL,
                    stageBaseDir: stageDir
                )
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.activeDownloader === downloader else { return }
                    self.activeDownloader = nil
                    self.state = .readyToInstall(release: release, stagedURL: payloadURL, bundleURL: bundleURL)
                }
            } catch let err as AppUpdateError {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.activeDownloader === downloader else { return }
                    self.activeDownloader = nil
                    if case .cancelled = err {
                        self.state = .available(release)
                    } else {
                        self.state = .failed(
                            message: err.localizedDescription,
                            release: release,
                            mirrorUsed: err.mirrorUsed,
                            canRetryDirect: err.mirrorUsed != nil
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.activeDownloader === downloader else { return }
                    self.activeDownloader = nil
                    self.state = .failed(message: error.localizedDescription, release: release, mirrorUsed: nil, canRetryDirect: false)
                }
            }
        }
    }

    func cancelDownload() {
        activeDownloader?.cancel()
    }

    /// Installs the already staged & verified bundle, schedules a detached relaunch shell, and triggers termination on success.
    func installAndRestart(completion: @escaping (Result<Void, AppUpdateError>) -> Void) {
        guard case .readyToInstall(let release, let stagedURL, let bundleURL) = state else {
            completion(.failure(.installFailed("No staged update ready")))
            return
        }
        state = .installing(release: release)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                do {
                    try AppBundleUpdater.installStaged(stagedURL, replacing: bundleURL)
                } catch AppUpdateError.needsAdmin {
                    try AppBundleUpdater.installStagedAsAdmin(stagedURL, replacing: bundleURL)
                }
                try AppBundleUpdater.scheduleDetachedRelaunch(bundleURL: bundleURL)
                DispatchQueue.main.async {
                    completion(.success(()))
                }
            } catch let err as AppUpdateError {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if case .adminCancelled = err {
                        self.state = .readyToInstall(release: release, stagedURL: stagedURL, bundleURL: bundleURL)
                    } else {
                        self.state = .failed(message: err.localizedDescription, release: release, mirrorUsed: nil, canRetryDirect: false)
                    }
                    completion(.failure(err))
                }
            } catch {
                let wrapped = AppUpdateError.installFailed(error.localizedDescription)
                DispatchQueue.main.async { [weak self] in
                    self?.state = .failed(message: wrapped.localizedDescription, release: release, mirrorUsed: nil, canRetryDirect: false)
                    completion(.failure(wrapped))
                }
            }
        }
    }

    /// Magpie-style silent swap on normal app quit when an update was already staged & verified and parent dir is writable (never prompts password on quit).
    func installStagedQuietlyOnQuitIfWritable() {
        guard case .readyToInstall(_, let stagedURL, let bundleURL) = state else { return }
        guard FileManager.default.fileExists(atPath: stagedURL.path),
              AppBundleUpdater.isWritable(directory: bundleURL.deletingLastPathComponent()) else {
            return
        }
        try? AppBundleUpdater.installStaged(stagedURL, replacing: bundleURL)
    }

    #if LAUNCHPAD_TEST
    func setTestState(_ newState: AppUpdateState) {
        state = newState
    }
    #endif
}
