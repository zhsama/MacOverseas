// QwenBridgeMain.swift
// System configuration and credential provisioning run separately from request processing.

import Darwin
import Foundation
import Security

private var activeServer: QwenBridgeTLSServer?
private var activeSignalSources: [DispatchSourceSignal] = []

@main
struct MacQwenBridgeHelperCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first else {
            fputs("Usage: MacQwenBridgeHelper <install|update-config|uninstall|status|serve>\n", stderr)
            exit(2)
        }
        do {
            switch cmd {
            case "install", "update-config":
                let transfer = try parseTransfer(args)
                try runInstall(id: transfer.id, owner: transfer.owner, deferTrust: args.contains("--defer-trust"))
            case "save-profile", "delete-profile":
                try runProfileOperation(args)
            case "uninstall":
                let skipTrustRemove = args.dropFirst().contains("--skip-trust-remove")
                try runUninstall(skipTrustRemove: skipTrustRemove)
            case "status":
                try runStatus()
            case "serve":
                try runServe()
            default:
                fputs("Unknown subcommand: \(cmd)\n", stderr)
                exit(2)
            }
        } catch {
            fputs("error:\(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func parseTransfer(_ args: [String]) throws -> (id: UUID, owner: uid_t) {
        guard args.count >= 3, let id = UUID(uuidString: args[1]), let uid = uid_t(args[2]), uid > 0 else {
            throw QwenCredentialError.transfer
        }
        return (id, uid)
    }

    private static func requireRoot() throws {
        guard geteuid() == 0 else {
            throw QwenBridgeCertError.commandFailed("此操作需要管理员（root）权限。")
        }
    }

    private static func verifyParentDirectoriesSecure() throws {
        let fm = FileManager.default
        for dir in ["/Library", "/Library/Application Support", "/Library/Application Support/MacOverseas"] {
            var st = stat()
            if lstat(dir, &st) == 0 {
                guard (st.st_mode & S_IFMT) == S_IFDIR else {
                    throw QwenBridgeCertError.commandFailed("拒绝操作非目录或符号链接路径：\(dir)")
                }
                guard st.st_uid == 0 else {
                    throw QwenBridgeCertError.commandFailed("目录 \(dir) 属主非 root（uid=\(st.st_uid)），已中止以防提权风险。")
                }
            } else if dir == "/Library/Application Support/MacOverseas" {
                try fm.createDirectory(atPath: dir, withIntermediateDirectories: false)
                chown(dir, 0, 0)
                chmod(dir, 0o755)
            }
        }
    }

    private static func ensureNoSymlink(_ path: String) throws {
        var st = stat()
        if lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK {
            throw QwenBridgeCertError.commandFailed("拒绝写入符号链接：\(path)")
        }
    }

    private static func checkPort443Conflict() throws {
        if let conflict = QwenBridgePortInspector.detectLivePort443Conflict() {
            throw QwenBridgeCertError.commandFailed(conflict.encodedHelperError())
        }
    }

    private static func writeAtomic(_ data: Data, to path: String, mode: mode_t) throws {
        try ensureNoSymlink(path)
        let dir = (path as NSString).deletingLastPathComponent
        let tmp = (dir as NSString).appendingPathComponent(".tmp-\(UUID().uuidString)")
        let fd = open(tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode)
        guard fd >= 0 else {
            throw QwenBridgeCertError.commandFailed("创建临时文件失败（errno=\(errno)）：\(path)")
        }
        var fdOpen = true
        var writeSucceeded = false
        defer {
            if fdOpen {
                _ = close(fd)
            }
            if !writeSucceeded {
                unlink(tmp)
            }
        }
        try data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var written = 0
            while written < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: written), rawBuf.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw QwenBridgeCertError.commandFailed("写入文件失败（errno=\(errno)）：\(path)")
                }
                written += n
            }
        }
        guard fchown(fd, 0, 0) == 0, fchmod(fd, mode) == 0 else { throw QwenCredentialError.identity }
        if fsync(fd) != 0 {
            throw QwenBridgeCertError.commandFailed("同步文件落盘失败（errno=\(errno)）：\(path)")
        }
        fdOpen = false
        if close(fd) != 0 {
            throw QwenBridgeCertError.commandFailed("关闭文件失败（errno=\(errno)）：\(path)")
        }
        if rename(tmp, path) != 0 {
            throw QwenBridgeCertError.commandFailed("原子替换文件失败（errno=\(errno)）：\(path)")
        }
        writeSucceeded = true
        let dirFD = open(dir, O_RDONLY)
        if dirFD >= 0 {
            _ = fsync(dirFD)
            _ = close(dirFD)
        }
    }

    private static func withHostsFileLock<T>(_ body: () throws -> T) throws -> T {
        let lockDir = "/Library/Application Support/MacOverseas"
        try? FileManager.default.createDirectory(atPath: lockDir, withIntermediateDirectories: true)
        let lockPath = (lockDir as NSString).appendingPathComponent(".hosts.lock")
        let fd = open(lockPath, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw QwenBridgeCertError.commandFailed("无法打开 hosts 锁文件（errno=\(errno)）。")
        }
        defer { _ = close(fd) }
        guard flock(fd, LOCK_EX) == 0 else {
            throw QwenBridgeCertError.commandFailed("无法锁定 hosts 文件（errno=\(errno)）。")
        }
        return try body()
    }

    private static func flushDNSCache() {
        _ = runShell("/usr/bin/dscacheutil", ["-flushcache"])
        _ = runShell("/usr/bin/killall", ["-HUP", "mDNSResponder"])
    }

    private static func daemonPID() -> Int32? {
        let (_, processes) = runShell("/usr/bin/pgrep", QwenBridgeRuntime.processArguments)
        return QwenBridgeRuntime.readPID(processes: processes)
    }

    private static func findSystemCAs() -> (Int32, String) {
        runShell("/usr/bin/security", ["find-certificate", "-a", "-Z", "-c", "MacOverseas QwenBridge Local CA", "/Library/Keychains/System.keychain"])
    }

    private static func isExistingCertMaterialHealthy() -> Bool {
        let fm = FileManager.default
        let existingSHA1 = (try? String(contentsOfFile: QwenBridgeConstants.caSHA1Path, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased() ?? ""
        guard fm.fileExists(atPath: QwenBridgeConstants.caCertPath),
              fm.fileExists(atPath: QwenBridgeConstants.leafP12Path),
              fm.fileExists(atPath: QwenBridgeConstants.p12PassPath),
              existingSHA1.count == 40,
              isCertInSystemKeychain(sha1: existingSHA1) else {
            return false
        }
        guard QwenBridgeCertTool.isCertificateValid(atPEMPath: QwenBridgeConstants.caCertPath, minRemainingDays: 30) else {
            return false
        }
        let pass = (try? String(contentsOfFile: QwenBridgeConstants.p12PassPath, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return QwenBridgeCertTool.isPKCS12LeafValid(atP12Path: QwenBridgeConstants.leafP12Path, passphrase: pass, minRemainingDays: 30)
    }

    private static func isCertInSystemKeychain(sha1: String) -> Bool {
        guard sha1.count == 40 else { return false }
        let (code, out) = findSystemCAs()
        return code == 0 && out.uppercased().contains(sha1.uppercased())
    }

    private static func isCertTrustedInSystemKeychain() -> Bool {
        QwenBridgeTrustTool.hasVerifiedPublicTrust(isPresent: isCertInSystemKeychain)
    }

    private static func mirrorPublicCertFiles() throws {
        let caData = try Data(contentsOf: URL(fileURLWithPath: QwenBridgeConstants.caCertPath))
        let sha1Data = try Data(contentsOf: URL(fileURLWithPath: QwenBridgeConstants.caSHA1Path))
        try writeAtomic(caData, to: QwenBridgeConstants.publicCACertPath, mode: 0o644)
        try writeAtomic(sha1Data, to: QwenBridgeConstants.publicCASHA1Path, mode: 0o644)
    }

    private static func hostsBlockActive() -> Bool {
        guard let (content, _) = try? QwenBridgeHostsBlock.readHostsFileLossless(at: "/private/etc/hosts") else { return false }
        return QwenBridgeHostsBlock.containsBlock(in: content)
    }

    // MARK: - install

    private static func runInstall(id: UUID, owner: uid_t, deferTrust: Bool) throws {
        try requireRoot()
        try verifyParentDirectoriesSecure()
        try checkPort443Conflict()
        // Reject edited or partial markers before disturbing the existing installation.
        _ = try QwenBridgeHostsBlock.applyBlock(to: QwenBridgeHostsBlock.readHostsFileLossless().content)

        let fm = FileManager.default
        let lock = try lockInstallation()
        defer { close(lock) }
        try stopService()
        try installBinary()
        try provision(["save-profile", id.uuidString, String(owner)])
        try ensureNoSymlink(QwenBridgeConstants.certsDirectory)
        try fm.createDirectory(atPath: QwenBridgeConstants.certsDirectory, withIntermediateDirectories: true)
        guard chown(QwenBridgeConstants.certsDirectory, 0, 0) == 0,
              chmod(QwenBridgeConstants.certsDirectory, 0o700) == 0 else { throw QwenCredentialError.identity }

        // Reuse existing per-machine constrained CA + leaf cert only if intact, present in System.keychain, and >= 30 days valid.
        let hasExistingCertMaterial = isExistingCertMaterialHealthy()

        if !hasExistingCertMaterial {
            try revokeExistingCAIfPresent(skipTrustRemove: deferTrust)
            let mat = try QwenBridgeCertTool.generateConstrainedCertificates(in: QwenBridgeConstants.certsDirectory)
            chown(mat.caCertPath, 0, 0); chmod(mat.caCertPath, 0o644)
            chown(mat.leafP12Path, 0, 0); chmod(mat.leafP12Path, 0o600)
            try writeAtomic(Data(mat.p12Passphrase.utf8), to: QwenBridgeConstants.p12PassPath, mode: 0o600)
            try writeAtomic(Data(mat.caSHA1Hex.utf8), to: QwenBridgeConstants.caSHA1Path, mode: 0o644)
            try mirrorPublicCertFiles()

            if deferTrust {
                // Add cert to System.keychain headlessly as root; the GUI app applies Admin Trust Settings
                // in its interactive Aqua session via SecTrustSettingsSetTrustSettings (avoids osascript -60008).
                if !isCertInSystemKeychain(sha1: mat.caSHA1Hex) {
                    let (ac, aout) = runShell("/usr/bin/security", [
                        "add-certificates", "-k", "/Library/Keychains/System.keychain", mat.caCertPath,
                    ])
                    guard ac == 0 else {
                        throw QwenBridgeCertError.commandFailed("写入系统钥匙串证书失败：\(aout)")
                    }
                }
            } else {
                let (tc, tout) = runShell("/usr/bin/security", [
                    "add-trusted-cert", "-d", "-r", "trustRoot",
                    "-k", "/Library/Keychains/System.keychain",
                    mat.caCertPath,
                ])
                guard tc == 0 else {
                    throw QwenBridgeCertError.commandFailed("写入系统级 CA 信任失败：\(tout)")
                }
            }
        } else {
            try mirrorPublicCertFiles()
            if !deferTrust && !isCertTrustedInSystemKeychain() {
                let (tc, tout) = runShell("/usr/bin/security", [
                    "add-trusted-cert", "-d", "-r", "trustRoot",
                    "-k", "/Library/Keychains/System.keychain",
                    QwenBridgeConstants.caCertPath,
                ])
                guard tc == 0 else {
                    throw QwenBridgeCertError.commandFailed("写入系统级 CA 信任失败：\(tout)")
                }
            }
        }

        // Clean up any legacy leaf cert/key imported into System.keychain by older builds (before
        // kSecImportToMemoryOnly) so System.keychain stays spotless and never holds stale ACL keys.
        cleanupLegacyLeafIdentityFromSystemKeychain()

        // Install & bootstrap LaunchDaemon.
        let plistDict: [String: Any] = [
            "Label": QwenBridgeConstants.daemonLabel,
            "ProgramArguments": [QwenBridgeConstants.helperInstallPath, "serve"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "StandardOutPath": QwenBridgeConstants.logPath,
            "StandardErrorPath": QwenBridgeConstants.logPath,
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plistDict, format: .xml, options: 0)
        try writeAtomic(plistData, to: QwenBridgeConstants.daemonPlistPath, mode: 0o644)

        let readyPath = QwenBridgeConstants.readyPath
        do {
            try bootstrap(plist: QwenBridgeConstants.daemonPlistPath, signalPath: readyPath)
            guard let pid = daemonPID(), let status = readStatus() else { throw QwenCredentialError.identity }
            // Only start routing after both loopback listeners are ready. Existing mappings stay
            // local on a failed update so the system cannot silently resume external service.
            try updateHosts(enabled: true)
            let needTrustFlag = (deferTrust && !isCertTrustedInSystemKeychain()) ? 1 : 0
            print("installed|pid:\(pid)|model:\(status.model)|need_trust:\(needTrustFlag)")
        } catch {
            try stopService()
            throw error
        }
    }

    private static func updateHosts(enabled: Bool) throws {
        try withHostsFileLock {
            let path = "/private/etc/hosts"
            let (original, encoding) = try QwenBridgeHostsBlock.readHostsFileLossless(at: path)
            let next = try enabled ? QwenBridgeHostsBlock.applyBlock(to: original) : QwenBridgeHostsBlock.removeBlock(from: original)
            if next != original {
                let bytes = QwenBridgeHostsBlock.encodeHostsContent(next, encoding: encoding)
                try writeAtomic(bytes, to: path, mode: 0o644)
                flushDNSCache()
            }
        }
    }

    private static func lockInstallation() throws -> Int32 {
        let path = QwenBridgeConstants.baseDirectory
        try ensureNoSymlink(path)
        guard mkdir(path, 0o755) == 0 || errno == EEXIST else { throw QwenCredentialError.identity }
        var st = stat()
        guard lstat(path, &st) == 0, st.st_uid == 0, (st.st_mode & S_IFMT) == S_IFDIR,
              st.st_mode & 0o022 == 0, chmod(path, 0o755) == 0 else { throw QwenCredentialError.identity }
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw QwenCredentialError.identity }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw QwenBridgeCertError.commandFailed("桥接配置正在更新，请稍后重试。")
        }
        return fd
    }

    private static func installBinary() throws {
        let selfData = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[0]))
        try writeAtomic(selfData, to: QwenBridgeConstants.helperInstallPath, mode: 0o755)
    }

    private static func stopService() throws {
        let job = "system/" + QwenBridgeConstants.daemonLabel
        let (code, _) = runShell("/bin/launchctl", ["bootout", job])
        if code != 0 && runShell("/bin/launchctl", ["print", job]).0 == 0 {
            throw QwenBridgeCertError.commandFailed("无法停止原桥接服务。")
        }
        if FileManager.default.fileExists(atPath: QwenBridgeConstants.daemonPlistPath) {
            try FileManager.default.removeItem(atPath: QwenBridgeConstants.daemonPlistPath)
        }
        try writeAtomic(Data(), to: QwenBridgeConstants.readyPath, mode: 0o644)
    }

    // Acknowledgement comes from the job itself, not the mere appearance of a process.
    private static func bootstrap(plist: String, signalPath: String) throws {
        let fd = open(signalPath, O_EVTONLY | O_NOFOLLOW)
        guard fd >= 0 else { throw QwenCredentialError.transfer }
        let sem = DispatchSemaphore(value: 0)
        let event = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend], queue: .global())
        event.setEventHandler { sem.signal() }
        event.setCancelHandler { close(fd) }
        event.resume()
        defer { event.cancel() }
        guard runShell("/bin/launchctl", ["bootstrap", "system", plist]).0 == 0 else {
            throw QwenBridgeCertError.commandFailed("系统无法启动桥接组件。")
        }
        var st = stat()
        let deadline = DispatchTime.now() + 15
        while true {
            guard fstat(fd, &st) == 0 else { throw QwenCredentialError.transfer }
            if st.st_size > 0 { return }
            guard sem.wait(timeout: deadline) == .success else {
                throw QwenBridgeCertError.commandFailed("桥接启动超时，请检查系统钥匙串、权限或 443 端口。")
            }
        }
    }

    // Use the same installed binary and system launchd context for all SecItem operations.
    // This transient job never listens for model traffic and is not registered at boot.
    private static let receipt = QwenBridgeConstants.baseDirectory + "/.profile-result"

    private static func provision(_ arguments: [String]) throws {
        let label = QwenBridgeConstants.daemonLabel + ".profile"
        let path = QwenBridgeConstants.baseDirectory + "/.profile.plist"
        _ = runShell("/bin/launchctl", ["bootout", "system/" + label])
        let job: [String: Any] = ["Label": label, "RunAtLoad": true,
                                  "ProgramArguments": [QwenBridgeConstants.helperInstallPath] + arguments]
        let plist = try PropertyListSerialization.data(fromPropertyList: job, format: .xml, options: 0)
        try writeAtomic(plist, to: path, mode: 0o600)
        defer { unlink(path); unlink(receipt) }
        try writeAtomic(Data(), to: receipt, mode: 0o600)
        defer { _ = runShell("/bin/launchctl", ["bootout", "system/" + label]) }
        try bootstrap(plist: path, signalPath: receipt)
        let result = try String(contentsOfFile: receipt, encoding: .utf8)
        guard result == "OK" else {
            throw QwenBridgeCertError.commandFailed(result.isEmpty ? "系统钥匙串操作失败。" : result)
        }
    }

    private static func runProfileOperation(_ args: [String]) throws {
        try requireRoot()
        let result: String
        do {
            if args.first == "save-profile" {
                let transfer = try parseTransfer(args)
                let profile = try QwenBridgeTransfer.receive(id: transfer.id, owner: transfer.owner)
                let config = try QwenBridgeKeychain.system.save(profile)
                var publicStatus = config.toPublicSummary(running: false, pid: nil, hostsActive: false, certTrusted: false)
                publicStatus.lastSaveID = transfer.id
                try writeAtomic(JSONEncoder().encode(publicStatus), to: QwenBridgeConstants.statusPath, mode: 0o644)
                // Never import a legacy secret. Remove it only after a verified replacement.
                if FileManager.default.fileExists(atPath: QwenBridgeConstants.configPath) {
                    guard QwenBridgeTrustTool.isRegularRootOwnedFile(QwenBridgeConstants.configPath),
                          unlink(QwenBridgeConstants.configPath) == 0 else { throw QwenCredentialError.identity }
                }
            } else {
                try QwenBridgeKeychain.system.delete()
                // A later hosts or CA failure must not advertise a credential that no longer exists.
                guard unlink(QwenBridgeConstants.statusPath) == 0 || errno == ENOENT else {
                    throw QwenCredentialError.identity
                }
            }
            result = "OK"
        } catch let error as QwenCredentialError {
            result = error.localizedDescription
        } catch {
            result = "保存配置失败，请重新输入 API Key 后重试。"
        }
        let fd = open(receipt, O_WRONLY | O_NOFOLLOW)
        guard fd >= 0 else { throw QwenCredentialError.transfer }
        defer { close(fd) }
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: Data(result.utf8))
    }

    // MARK: - uninstall

    private static func cleanupLegacyLeafIdentityFromSystemKeychain() {
        let (code, out) = runShell("/usr/bin/security", [
            "find-certificate", "-a", "-Z", "-c", QwenBridgeConstants.siriHost, "-p",
            "/Library/Keychains/System.keychain",
        ])
        guard code == 0 else { return }
        let sha1s = QwenBridgeCertTool.extractMacOverseasLeafCertSHA1s(fromSecurityFindOutput: out)
        for sha1 in sha1s {
            let (idCode, _) = runShell("/usr/bin/security", [
                "delete-identity", "-Z", sha1, "/Library/Keychains/System.keychain",
            ])
            if idCode != 0 {
                _ = runShell("/usr/bin/security", [
                    "delete-certificate", "-Z", sha1, "/Library/Keychains/System.keychain",
                ])
            }
        }
    }

    private static func revokeExistingCAIfPresent(skipTrustRemove: Bool) throws {
        let path = QwenBridgeConstants.caCertPath
        let shaPath = QwenBridgeConstants.caSHA1Path
        let files = [path, shaPath, QwenBridgeConstants.publicCACertPath, QwenBridgeConstants.publicCASHA1Path]
        if files.contains(where: { FileManager.default.fileExists(atPath: $0) }) {
            guard let cert = QwenBridgeTrustTool.loadCertificate(fromPEMPath: path) else {
                throw QwenBridgeCertError.invalidMaterial("本机 CA 已损坏。")
            }
            let sha = try QwenBridgeTrustTool.verifiedDigest(cert: cert, fingerprint: try? String(contentsOfFile: shaPath, encoding: .utf8))
            func grantsRootTrust() throws -> Bool {
                guard let settings = try QwenBridgeTrustTool.adminSettings(cert) else { return false }
                return QwenBridgeTrustTool.trustSettingsArrayGrantsRootTrust(settings)
            }
            // Preserve an explicit denial. Only a remaining grant prevents cleanup.
            if !skipTrustRemove, try grantsRootTrust() {
                _ = runShell("/usr/bin/security", ["remove-trusted-cert", "-d", path])
            }
            guard try !grantsRootTrust() else {
                throw QwenBridgeCertError.commandFailed("本机 CA 信任尚未撤销。")
            }
            _ = runShell("/usr/bin/security", ["delete-certificate", "-Z", sha, "/Library/Keychains/System.keychain"])
        }
        // A missing local copy is not proof that the system copy was removed.
        let (code, output) = findSystemCAs()
        try QwenBridgeTrustTool.confirmCARemoval(exitCode: code, searchOutput: output)
    }

    private static func runUninstall(skipTrustRemove: Bool) throws {
        try requireRoot()
        try verifyParentDirectoriesSecure()
        let lock = try lockInstallation()
        defer { close(lock) }
        try stopService()
        let fm = FileManager.default
        var failures = [String]()
        do {
            try installBinary()
            try provision(["delete-profile"])
        } catch {
            failures.append("系统钥匙串密钥删除失败。")
        }
        do { try updateHosts(enabled: false) } catch { failures.append(error.localizedDescription) }
        cleanupLegacyLeafIdentityFromSystemKeychain()
        do { try revokeExistingCAIfPresent(skipTrustRemove: skipTrustRemove) } catch { failures.append(error.localizedDescription) }
        guard failures.isEmpty else {
            throw QwenBridgeCertError.commandFailed(failures.joined() + "桥接已停止，请重试清理。")
        }

        if fm.fileExists(atPath: QwenBridgeConstants.logPath) {
            try? fm.removeItem(atPath: QwenBridgeConstants.logPath)
        }
        if fm.fileExists(atPath: QwenBridgeConstants.baseDirectory) {
            try fm.removeItem(atPath: QwenBridgeConstants.baseDirectory)
        }
        print("uninstalled")
    }

    // MARK: - status

    private static func readStatus() -> QwenBridgePublicStatus? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: QwenBridgeConstants.statusPath)) else { return nil }
        return try? JSONDecoder().decode(QwenBridgePublicStatus.self, from: data)
    }

    private static func runStatus() throws {
        var summary = readStatus() ?? .notInstalled
        summary.hostsActive = hostsBlockActive()
        summary.installed = FileManager.default.fileExists(atPath: QwenBridgeConstants.helperInstallPath)
            || FileManager.default.fileExists(atPath: QwenBridgeConstants.daemonPlistPath) || summary.hostsActive
        summary.pid = daemonPID()
        summary.running = summary.pid != nil
        summary.certTrusted = isCertTrustedInSystemKeychain()
        print(String(decoding: try JSONEncoder().encode(summary), as: UTF8.self))
    }

    // MARK: - serve

    private static func runServe() throws {
        try requireRoot()
        let fd = open(QwenBridgeConstants.readyPath, O_WRONLY | O_NOFOLLOW | O_TRUNC | O_CLOEXEC)
        guard fd >= 0 else { throw QwenCredentialError.identity }
        let config = try QwenBridgeKeychain.system.load()
        let pass = try String(contentsOfFile: QwenBridgeConstants.p12PassPath, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let identity = try QwenBridgeCertTool.loadSecIdentity(p12Path: QwenBridgeConstants.leafP12Path, passphrase: pass)
        let server = QwenBridgeTLSServer(identity: identity, orchestrator: QwenBridgeOrchestrator(config: config))
        server.onListenerFailure = { exit(1) }
        try server.start(port: 443, bindIPv6: true, beforeServing: QwenBridgePrivileges.drop)
        activeServer = server
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: Data(String(getpid()).utf8))
        close(fd)

        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler {
            activeServer?.stop()
            exit(0)
        }
        termSource.resume()
        activeSignalSources = [termSource]
        dispatchMain()
    }

    @discardableResult
    private static func runShell(_ executable: String, _ args: [String]) -> (Int32, String) {
        let proc = Process()
        let pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return (1, error.localizedDescription)
        }
    }
}
