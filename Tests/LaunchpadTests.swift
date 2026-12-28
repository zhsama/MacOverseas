#if LAUNCHPAD_TEST
import AppKit
import CoreImage
import QuartzCore

/// Prints exact assertion diagnostics even in `-O` CI builds instead of trapping silently with SIGTRAP (exit 133).
private func precondition(
    _ condition: @autoclosure () -> Bool,
    _ message: @autoclosure () -> String = "",
    file: StaticString = #fileID,
    line: UInt = #line
) {
    if !condition() {
        fputs("FAIL [\(file):\(line)]: \(message())\n", stderr)
        fflush(stderr)
        Foundation.exit(1)
    }
}

@main enum OfficialLaunchpadTests {
    static func main() throws {
        let _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let suite = "MacOverseas.OfficialTest." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        AppLanguageManager.apply(preference: .zhHans, defaults: prefs)
        let board = NSPasteboard.withUniqueName()
        defer {
            board.releaseGlobally()
            prefs.removePersistentDomain(forName: suite)
        }

        // 0. Built-in RegionSpoof bundled file SHA-256 verification & output classifier (zero sudo)
        if CommandLine.arguments.count > 1 {
            let vendorDir = URL(fileURLWithPath: CommandLine.arguments[1])
            try BuiltInRegionSpoofRunner.verifyBundledFiles(in: vendorDir)
            let installScript = try String(contentsOf: vendorDir.appendingPathComponent("install.sh"), encoding: .utf8)
            precondition(installScript.contains("kmutil clear-staging") && installScript.contains("sudo kmutil rebuild"), "install.sh do_uninstall must clear staging and surface AuxKC rebuild guidance")
        }
        if CommandLine.arguments.count > 2 {
            let resDir = URL(fileURLWithPath: CommandLine.arguments[2])
            FeedbackAssetLoader.testResourceDirectory = resDir
            let qrDetector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
            let qqImg = FeedbackAssetLoader.qrImage(named: "qr-qq-channel", ext: "png")
            let wxImg = FeedbackAssetLoader.qrImage(named: "qr-wechat-mp", ext: "jpg")
            let bridgeIcon = FeedbackAssetLoader.bundledImage(named: "icon-multi-ai-bridge", ext: "png")
            let authorAvatar = FeedbackAssetLoader.bundledImage(named: "author-avatar", ext: "jpg")
            let socialIcons = ["icon-social-wechat", "icon-social-bilibili", "icon-social-x", "icon-social-qq"]
                .compactMap { FeedbackAssetLoader.bundledImage(named: $0, ext: "png") }
            precondition(qqImg != nil && wxImg != nil && bridgeIcon != nil && authorAvatar != nil && socialIcons.count == 4, "bundled QR, multi-AI bridge, Xiaoyu author avatar & social dock assets must load")
            let qqCI = CIImage(contentsOf: resDir.appendingPathComponent("qr-qq-channel.png"))!
            let wxCI = CIImage(contentsOf: resDir.appendingPathComponent("qr-wechat-mp.jpg"))!
            let qqDecoded = (qrDetector.features(in: qqCI) as? [CIQRCodeFeature])?.compactMap(\.messageString) ?? []
            let wxDecoded = (qrDetector.features(in: wxCI) as? [CIQRCodeFeature])?.compactMap(\.messageString) ?? []
            precondition(qqDecoded.contains("https://pd.qq.com/s/eeh58lehor?b=5"), "QQ Channel QR must decode cleanly")
            precondition(wxDecoded.contains("http://weixin.qq.com/r/mp/nSfK0jHEA2x8rXWx93KP"), "WeChat MP QR must decode cleanly")
        }
        if case .needsPrivacyApproval = RegionSpoofParser.classify(command: .install, exitCode: 0, rawOutput: "kext 需要你先手动批准一次\ncom.local.RegionSpoof 被阻止") {} else {
            fatalError("expected needsPrivacyApproval")
        }
        let sipBlockedLog = "✗ 当前 SIP 配置仍强制 kext 签名 —— ad-hoc kext 无法加载。"
        let bootPolicyBlockedLog = "✗ 本地启动策略未允许第三方 kext(bputil: 3rd Party Kexts Status: Disabled)。"
        let auxBlockedLog = "! kext 加载被启动策略拦住(第三方 kext 未允许):\nError: auxiliary extensions not allowed"
        let measureRecoveryNoticeHeight: (String) -> CGFloat = { text in
            let tf = NSTextField(wrappingLabelWithString: text)
            tf.font = .systemFont(ofSize: 12.5, weight: .regular)
            tf.alignment = .center
            return ceil(tf.sizeThatFits(NSSize(width: 362, height: 400)).height)
        }
        for (lang, policyNeedle, sipNeedle) in [
            (AppLanguage.zhHans, "启动安全性实用工具", "重置 SIP"),
            (AppLanguage.ja, "起動セキュリティユーティリティ", "リセットされます"),
            (AppLanguage.en, "Startup Security Utility", "resets SIP"),
        ] {
            AppLanguageManager.withLanguage(lang) {
                if case .needsRecoveryMode(let summary, _) = RegionSpoofParser.classify(command: .install, exitCode: 1, rawOutput: bootPolicyBlockedLog) {
                    precondition(summary.contains("3rd Party Kexts: Disabled") && summary.contains(policyNeedle), "boot policy summary missing key guidance in \(lang): \(summary)")
                    precondition(measureRecoveryNoticeHeight(summary) <= 136, "boot policy summary overflows showNotice in \(lang): \(measureRecoveryNoticeHeight(summary))px")
                } else {
                    fatalError("expected needsRecoveryMode for bputil boot policy block in \(lang)")
                }
                if case .needsRecoveryMode(let auxSummary, _) = RegionSpoofParser.classify(command: .install, exitCode: 0, rawOutput: auxBlockedLog) {
                    precondition(auxSummary.contains("3rd Party Kexts: Disabled") && auxSummary.contains(policyNeedle), "aux extension block must route to boot policy guidance in \(lang)")
                } else {
                    fatalError("expected needsRecoveryMode for auxiliary extensions not allowed in \(lang)")
                }
                if case .needsRecoveryMode(let sipSummary, _) = RegionSpoofParser.classify(command: .install, exitCode: 1, rawOutput: sipBlockedLog) {
                    precondition(sipSummary.contains("csrutil enable --without kext") && sipSummary.contains(sipNeedle), "SIP summary missing key guidance in \(lang): \(sipSummary)")
                    precondition(measureRecoveryNoticeHeight(sipSummary) <= 136, "SIP summary overflows showNotice in \(lang): \(measureRecoveryNoticeHeight(sipSummary))px")
                } else {
                    fatalError("expected needsRecoveryMode for SIP block in \(lang)")
                }
            }
        }
        if case .succeeded = RegionSpoofParser.classify(command: .install, exitCode: 0, rawOutput: "Apple 智能已开启! GREYMATTER=4") {} else {
            fatalError("expected succeeded")
        }
        for lang in [AppLanguage.zhHans, .ja, .en] {
            AppLanguageManager.withLanguage(lang) {
                if case .needsReboot(let uninstallSummary, _) = RegionSpoofParser.classify(command: .uninstall, exitCode: 0, rawOutput: "已移除 kext / LaunchDaemon / 加载脚本并清理暂存目录\nAUXKC_REBUILD_HINT") {
                    precondition(uninstallSummary.contains("AuxKC") && uninstallSummary.contains("kmutil rebuild"), "uninstall summary must mention AuxKC and kmutil rebuild in \(lang): \(uninstallSummary)")
                    precondition(measureRecoveryNoticeHeight(uninstallSummary) <= 136, "uninstall summary overflows showNotice in \(lang): \(measureRecoveryNoticeHeight(uninstallSummary))px")
                } else {
                    fatalError("expected needsReboot on uninstall in \(lang)")
                }
            }
        }
        let issue1Log = """
        ==> 刷新 Apple 智能守护进程(清掉旧区域缓存)...
        2026-12-17 23:39:01 FAILED: eligibility files are locked; unlock them first:
        /private/var/db/eligibilityd/eligibility.plist (uchg)
        /private/var/db/os_eligibility/eligibility.plist (uchg)
        ! 本次资格刷新未验证成功，请检查上面的原始错误。
        """
        if case .needsEligibilityUnlock(let summary, let lockedFiles, let hasSys, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 1, rawOutput: issue1Log) {
            precondition(!hasSys, "uchg lock must not be marked system immutable")
            precondition(lockedFiles == ["/private/var/db/eligibilityd/eligibility.plist", "/private/var/db/os_eligibility/eligibility.plist"], "expected exact locked file list: \(lockedFiles)")
            precondition(summary.contains("uchg") && summary.contains("chflags nouchg"), "summary should guide user clearly")
        } else {
            fatalError("expected needsEligibilityUnlock for uchg-locked eligibility files")
        }
        AppLanguageManager.withLanguage(.ja) {
            if case .needsEligibilityUnlock(let jaSummary, _, let hasSys, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 1, rawOutput: issue1Log) {
                precondition(!hasSys && jaSummary.contains("ロック解除"), "Japanese uchg summary should be localized")
            } else {
                fatalError("expected Japanese needsEligibilityUnlock")
            }
        }
        if case .needsEligibilityUnlock(_, let schgFiles, let hasSys, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 1, rawOutput: "FAILED: eligibility files are locked; unlock them first:\n/private/var/db/eligibilityd/eligibility.plist (schg)") {
            precondition(hasSys && schgFiles == ["/private/var/db/eligibilityd/eligibility.plist"], "schg lock must set hasSystemImmutable=true")
        } else {
            fatalError("expected needsEligibilityUnlock for schg lock")
        }
        // Issue #10: chflags nouchg blocked by macOS SIP filesystem protection / Full Disk Access policy
        let issue10RawLog = """
        283:355: execution error: 
          ╔══════════════════════════════════════════════════════════╗
          ║   enableMacosAI · 国行 Mac 开启 Apple 智能  (macOS 27)   ║
          ╚══════════════════════════════════════════════════════════╝
        ==> 解除旧方案只读锁 (uchg): /private/var/db/eligibilityd/eligibility.plist
        ✗ 解除 uchg 锁失败: /private/var/db/eligibilityd/eligibility.plist
        ==> 解除旧方案只读锁 (uchg): /private/var/db/eligibilityd/eligibility_inputs.plist
        ✗ 解除 uchg 锁失败: /private/var/db/eligibilityd/eligibility_inputs.plist
        ==> 解除旧方案只读锁 (uchg): /private/var/db/eligibilityd/datastore.data
        ✗ 解除 uchg 锁失败: /private/var/db/eligibilityd/datastore.data
        ==> 解除旧方案只读锁 (uchg): /private/var/db/eligibilityd/datastore.data-shm
        ✗ 解除 uchg 锁失败: /private/var/db/eligibilityd/datastore.data-shm
        ==> 解除旧方案只读锁 (uchg): /private/var/db/eligibilityd/datastore.data-wal
        ✗ 解除 uchg 锁失败: /private/var/db/eligibilityd/datastore.data-wal
        ==> 解除旧方案只读锁 (uchg): /private/var/db/os_eligibility/eligibility.plist
        ✗ 解除 uchg 锁失败: /private/var/db/os_eligibility/eligibility.plist (1)
        """
        let expectedIssue10Paths = EligibilityUnlockCommandBuilder.allowlistedPaths
        let measureNoticeHeight: (String) -> CGFloat = { text in
            let tf = NSTextField(wrappingLabelWithString: text)
            tf.font = .systemFont(ofSize: 12.5, weight: .regular)
            return ceil(tf.sizeThatFits(NSSize(width: 362, height: 400)).height)
        }
        if case .needsEligibilityUnlock(let zhSummary, let failedPaths, let hasSys, _) = RegionSpoofParser.classify(command: .unlockAndRefresh, exitCode: 1, rawOutput: issue10RawLog) {
            precondition(!hasSys, "Issue #10 uchg failure must not falsely claim schg")
            precondition(failedPaths == expectedIssue10Paths, "Issue #10 must extract all 6 failed paths, got: \(failedPaths)")
            precondition(!zhSummary.contains("一键解锁并刷新资格"), "failed unlock-refresh summary must not tell user to click non-existent one-click button")
            precondition(zhSummary.contains("SIP") && zhSummary.contains("恢复模式") && zhSummary.contains("6 处"), "zh-Hans summary should explain policy block and count")
            precondition(measureNoticeHeight(zhSummary) <= 120, "zh-Hans unlock failure summary must fit cleanly inside showNotice (<=120px)")
            let fullCmd = EligibilityUnlockCommandBuilder.shellCommand(for: failedPaths, includeSystemFlag: false)
            precondition(fullCmd.hasPrefix("sudo chflags nouchg ") && expectedIssue10Paths.allSatisfy { fullCmd.contains($0) }, "copied unlock command must cover all 6 failed paths")
            let copiedDetailZH = AppDelegate.copiedEligibilityUnlockDetails(for: fullCmd, lockedCount: failedPaths.count)
            precondition(measureNoticeHeight(copiedDetailZH) <= 120, "6-file copied unlock details must not overflow showNotice (<=120px)")
        } else {
            fatalError("expected needsEligibilityUnlock for Issue #10 uchg unlock failure")
        }
        AppLanguageManager.withLanguage(.ja) {
            if case .needsEligibilityUnlock(let jaSummary, let failedPaths, let hasSys, _) = RegionSpoofParser.classify(command: .unlockAndRefresh, exitCode: 1, rawOutput: issue10RawLog) {
                precondition(!hasSys && failedPaths == expectedIssue10Paths, "Japanese Issue #10 classification must preserve all 6 paths")
                precondition(jaSummary.contains("SIP") && jaSummary.contains("リカバリモード") && jaSummary.contains("6 件"), "Japanese summary should explain policy block and count")
                precondition(measureNoticeHeight(jaSummary) <= 120, "Japanese unlock failure summary must fit cleanly inside showNotice (<=120px)")
                let fullCmd = EligibilityUnlockCommandBuilder.shellCommand(for: failedPaths, includeSystemFlag: false)
                let copiedDetailJA = AppDelegate.copiedEligibilityUnlockDetails(for: fullCmd, lockedCount: failedPaths.count)
                precondition(measureNoticeHeight(copiedDetailJA) <= 120, "Japanese 6-file copied unlock details must not overflow showNotice (<=120px)")
            } else {
                fatalError("expected Japanese needsEligibilityUnlock for Issue #10")
            }
        }
        AppLanguageManager.withLanguage(.en) {
            if case .needsEligibilityUnlock(let enSummary, let failedPaths, let hasSys, _) = RegionSpoofParser.classify(command: .unlockAndRefresh, exitCode: 1, rawOutput: issue10RawLog) {
                precondition(!hasSys && failedPaths == expectedIssue10Paths, "English Issue #10 classification must preserve all 6 paths")
                precondition(enSummary.contains("SIP") && enSummary.contains("Recovery Mode") && enSummary.contains("6 "), "English summary should explain policy block and count")
                precondition(measureNoticeHeight(enSummary) <= 120, "English unlock failure summary must fit cleanly inside showNotice (<=120px)")
                let fullCmd = EligibilityUnlockCommandBuilder.shellCommand(for: failedPaths, includeSystemFlag: false)
                let copiedDetailEN = AppDelegate.copiedEligibilityUnlockDetails(for: fullCmd, lockedCount: failedPaths.count)
                precondition(measureNoticeHeight(copiedDetailEN) <= 120, "English 6-file copied unlock details must not overflow showNotice (<=120px)")
            } else {
                fatalError("expected English needsEligibilityUnlock for Issue #10")
            }
        }
        // Partial unlock failure with chflags stderr must only report the file(s) that actually failed
        let partialUnlockLog = """
        ==> 解除旧方案只读锁 (uchg): /private/var/db/eligibilityd/eligibility.plist
        ==> 解除旧方案只读锁 (uchg): /private/var/db/os_eligibility/eligibility.plist
        ✗ 解除 uchg 锁失败: /private/var/db/os_eligibility/eligibility.plist (chflags: /private/var/db/os_eligibility/eligibility.plist: Operation not permitted)
        ! 系统策略拦截了 chflags（Operation not permitted）
        """
        if case .needsEligibilityUnlock(_, let partialPaths, let hasSys, _) = RegionSpoofParser.classify(command: .unlockAndRefresh, exitCode: 1, rawOutput: partialUnlockLog) {
            precondition(!hasSys && partialPaths == ["/private/var/db/os_eligibility/eligibility.plist"], "partial unlock failure must only include failed paths, got: \(partialPaths)")
        } else {
            fatalError("expected needsEligibilityUnlock for partial chflags stderr failure")
        }
        let uchgSnap = makeSnapshot(
            region: .spoofedByKext(code: "LL/A"),
            hasSpoofKext: true,
            eligibilityLockedFiles: [EligibilityLockedFile(path: "/private/var/db/eligibilityd/eligibility.plist", flags: "uchg")]
        )
        let uchgState = LaunchpadState(snapshot: uchgSnap, manualConfirmed: [])
        let uchgFirstStep = uchgState.remainingSteps(for: .appleIntelligence).first!
        precondition(uchgState.nextAction(for: uchgFirstStep).destination == .builtInRegionSpoofUnlockAndRefresh, "uchg lock must route ai.step1 to one-click unlock-refresh")
        let extRefreshLog = "! 当前 GREYMATTER 拦截项:\n  OS_ELIGIBILITY_INPUT_EXTERNAL_BOOT_DRIVE = 2\n! 资格已重新计算，但尚未通过"
        if case .failed(let msg, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 2, rawOutput: extRefreshLog),
           msg.contains("外置硬盘启动") && msg.contains("EXTERNAL_BOOT_DRIVE") {} else {
            fatalError("expected clear zh-Hans external boot drive message from RegionSpoofParser")
        }
        AppLanguageManager.withLanguage(.ja) {
            if case .failed(let jaMsg, _) = RegionSpoofParser.classify(command: .refresh, exitCode: 2, rawOutput: extRefreshLog),
               jaMsg.contains("外付けディスク") && jaMsg.contains("EXTERNAL_BOOT_DRIVE") {} else {
                fatalError("expected clear Japanese external boot drive message from RegionSpoofParser")
            }
        }
        let extBootElig = EligibilitySnapshot(
            greymatter: EligibilityDomainInfo(
                domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
                answer: 2,
                status: ["OS_ELIGIBILITY_INPUT_EXTERNAL_BOOT_DRIVE": 2, "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3],
                eligibleSiriLanguage: nil,
                linwoodAvailability: nil
            ),
            americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
            countryLocationCodes: ["US"], countryLocationSetter: "countryd(1)",
            iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
            deviceLocaleInput: "US", linwoodAvailabilityInput: nil
        )
        let extBootSnap = makeSnapshot(region: .spoofedByKext(code: "LL/A"), hasSpoofKext: true, eligibility: extBootElig)
        let extBootState = LaunchpadState(snapshot: extBootSnap, manualConfirmed: [])
        precondition(extBootState.status(for: .appleIntelligence) == .unsupported, "external boot drive must mark Apple Intelligence unsupported")
        precondition(extBootState.status(for: .chatgptExtension) == .unsupported, "external boot drive must mark ChatGPT extension unsupported")
        precondition(extBootState.unsupportedReason(for: .appleIntelligence).contains("外置硬盘启动"), "zh-Hans unsupportedReason explains EXTERNAL_BOOT_DRIVE")
        AppLanguageManager.withLanguage(.ja) {
            precondition(extBootState.unsupportedReason(for: .appleIntelligence).contains("外付けディスク"), "Japanese unsupportedReason explains EXTERNAL_BOOT_DRIVE")
        }
        precondition(extBootState.status(for: .appleNews) != .unsupported, "Apple News remains unlockable on external boot drive")
        precondition(RegionSpoofParser.classify(command: .install, exitCode: 1, rawOutput: "execution error: User canceled. (-128)") == .cancelled)
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "zh-Hans_CN", targetRegion: "US") == "zh-Hans_US")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "zh_Hans_CN", targetRegion: "US") == "zh_Hans_US")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "zh_Hant_TW@calendar=gregorian", targetRegion: "US") == "zh_Hant_US@calendar=gregorian")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "ja_CN", targetRegion: "US") == "ja_US")
        precondition(BuiltInLocaleHelper.targetLocale(currentLocale: "ja_JP@calendar=japanese", targetRegion: "US") == "ja_US@calendar=japanese")
        // P0-1: Strip ICU @rg= and @sd= overrides (macOS 14+ when display language != region) while keeping calendar
        let rgJP = BuiltInLocaleHelper.targetLocale(currentLocale: "en_US@rg=jpzzzz", targetRegion: "US")
        precondition(rgJP == "en_US" && CompanionParsers.extractRegionCode(from: rgJP) == "US", "en_US@rg=jpzzzz must resolve to US, got \(rgJP)")
        let rgCalJP = BuiltInLocaleHelper.targetLocale(currentLocale: "ja_JP@calendar=japanese;rg=jpzzzz", targetRegion: "US")
        precondition(rgCalJP == "ja_US@calendar=japanese" && CompanionParsers.extractRegionCode(from: rgCalJP) == "US", "ja_JP@calendar=japanese;rg=jpzzzz must strip rg and keep calendar, got \(rgCalJP)")
        let rgCN = BuiltInLocaleHelper.targetLocale(currentLocale: "en_US@rg=cnzzzz;sd=cn11", targetRegion: "US")
        precondition(rgCN == "en_US" && CompanionParsers.extractRegionCode(from: rgCN) == "US", "en_US@rg=cnzzzz;sd=cn11 must strip rg and sd, got \(rgCN)")
        // P1-3: Non-CN local Japan user with empty countryd must route Apple News to zero-sudo region switch (never sudo GPS spoof)
        let jpEmptyCountrydSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac16,10", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 15.5 (Build 24F74)",
            regionClass: .nativeOverseas(code: "J/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: nil, detectedProxyAppName: nil, detectedProxyAppPath: nil,
            primaryLanguage: "ja-JP", localeIdentifier: "ja_JP", systemRegionCode: "JP",
            countrydPresent: false, countrydLocked: false, countrydCombined: [], countrydWiFi: [], countrydGeoIP: [],
            geoServicesCountryCode: nil, tileGroupStatus: .international,
            eligibility: .empty, probes: makeProbes(pepGcc: "JP", proxyMode: .directOrRouter)
        )
        let jpNewsState = LaunchpadState(snapshot: jpEmptyCountrydSnap, manualConfirmed: [])
        let jpNewsStep = jpNewsState.remainingSteps(for: .appleNews).first!
        precondition(jpNewsState.nextAction(for: jpNewsStep).destination == .builtInSwitchRegionToUS, "local JP user with empty countryd must use zero-sudo region switch for Apple News")

        // Verify helper partial-failure output parsing never silently reports success
        if case .partialWarning = BuiltInLocationRunner.parseApplyOutput("applied|country_error:已被其他工具锁定", preset: .applePark, localeNote: "") {} else {
            fatalError("expected partialWarning when country_error occurs during apply")
        }
        if case .partialWarning = BuiltInLocationRunner.parseApplyOutput("applied|country_skipped_missing", preset: .applePark, localeNote: "") {} else {
            fatalError("expected partialWarning when countryCodeCache.plist is missing")
        }
        if case .applied = BuiltInLocationRunner.parseApplyOutput("applied|country_applied:US", preset: .applePark, localeNote: "") {} else {
            fatalError("expected applied when both location and country succeed")
        }
        if case .partialWarning = BuiltInLocationRunner.parseRestoreOutput("restored|country_error:无法解锁", localeNote: "") {} else {
            fatalError("expected partialWarning when country restore fails")
        }
        if case .partialWarning = BuiltInLocationRunner.parseRestoreOutput("location_error:读取失败|country_restored", localeNote: "") {} else {
            fatalError("expected partialWarning when location restore fails")
        }
        if case .restored(let msg) = BuiltInLocationRunner.parseRestoreOutput("nothing", localeNote: ""), msg.contains("未检测到") {} else {
            fatalError("expected clear nothing-to-restore message")
        }

        // Verify BuiltInAppleCDNSpeedupRunner restore outcome parser (v1.1.0 only retains safe restore, zero hosts writer)
        if case .restored(let msg) = BuiltInAppleCDNSpeedupRunner.parseRestoreOutcome(exitCode: 0, rawOutput: "cdn_speedup_restored|2"),
           msg.contains("/etc/hosts") {} else {
            fatalError("expected restored outcome for CDN speedup")
        }
        if case .restored(let msg) = BuiltInAppleCDNSpeedupRunner.parseRestoreOutcome(exitCode: 0, rawOutput: "cdn_speedup_nothing"),
           msg.contains("干净") {} else {
            fatalError("expected clean nothing-to-restore outcome for CDN speedup")
        }
        precondition(BuiltInAppleCDNSpeedupRunner.parseRestoreOutcome(exitCode: 1, rawOutput: "User canceled. (-128)") == .cancelled)

        // 0b. AI Assistant catalog deduplication & deep-link prompt prefill tests
        let fakeInstalled: Set<String> = [
            "/Applications/Antigravity.app",
            "/Applications/ChatGPT.app",
            "/Applications/Claude.app",
        ]
        let discovered = AIAssistantCatalog.discoverDesktopTargets(
            fileExists: { fakeInstalled.contains($0) },
            bundleLocator: { bid in
                // Simulate unified ChatGPT.app carrying com.openai.codex bundle ID!
                if bid == "com.openai.codex" { return URL(fileURLWithPath: "/Applications/ChatGPT.app") }
                return nil
            },
            schemesReader: { url in
                switch url.lastPathComponent {
                case "Antigravity.app": return ["antigravity"]
                case "ChatGPT.app": return ["codex"]
                case "Claude.app": return ["claude"]
                default: return []
                }
            }
        )
        // ChatGPT and Codex MUST deduplicate to a single ChatGPT entry!
        precondition(discovered.map(\.id) == [.antigravity, .chatgptDesktop, .claudeDesktop], "dedup failed: \(discovered.map(\.id))")
        precondition(discovered[0].supportsAutoPrefill && !discovered[1].supportsAutoPrefill && discovered[2].supportsAutoPrefill)

        // Distinct Codex.app path SHOULD still appear alongside ChatGPT.app
        let distinctInstalled = fakeInstalled.union(["/Applications/Codex.app"])
        let discoveredDistinct = AIAssistantCatalog.discoverDesktopTargets(
            fileExists: { distinctInstalled.contains($0) },
            bundleLocator: { _ in nil },
            schemesReader: { _ in ["codex"] }
        )
        precondition(discoveredDistinct.contains(where: { $0.id == .chatgptDesktop }) && discoveredDistinct.contains(where: { $0.id == .codexDesktop }))

        // Verify strict RFC-3986 encoding (&, +, =, #, Chinese) and deep link routes
        let trickyPrompt = "iCloud+ & Apple TV+ #1 a=b\n中文测试"
        let agyURL = AIHandoffPayloadBuilder.buildLaunchURL(for: discovered[0], fullPrompt: trickyPrompt, compactPrompt: trickyPrompt, cachedPromptPath: nil)!
        precondition(agyURL.absoluteString.hasPrefix("antigravity://chat?prompt="))
        precondition(!agyURL.absoluteString.contains("&") && !agyURL.absoluteString.contains("#") && !agyURL.absoluteString.contains("+"))

        // ChatGPT desktop does not support official prompt deep link, so buildLaunchURL returns nil (opens .app + clipboard/auto-paste)
        precondition(AIHandoffPayloadBuilder.buildLaunchURL(for: discovered[1], fullPrompt: trickyPrompt, compactPrompt: trickyPrompt, cachedPromptPath: nil) == nil)

        let claudeDesktopURL = AIHandoffPayloadBuilder.buildLaunchURL(for: discovered[2], fullPrompt: trickyPrompt, compactPrompt: trickyPrompt, cachedPromptPath: nil)!
        precondition(claudeDesktopURL.absoluteString.hasPrefix("claude://claude.ai/new?q="))

        let geminiWeb = AIAssistantCatalog.resolveTarget(id: .geminiWeb)!
        precondition(!geminiWeb.supportsAutoPrefill)
        precondition(AIHandoffPayloadBuilder.buildLaunchURL(for: geminiWeb, fullPrompt: trickyPrompt, compactPrompt: trickyPrompt, cachedPromptPath: nil)?.absoluteString == "https://gemini.google.com/app")
        precondition(AIAssistantCatalog.resolveTarget(id: .minimaxWeb)?.webBaseURL?.absoluteString == "https://chat.minimax.io/")
        precondition(AIAssistantCatalog.resolveTarget(id: .kimiWeb)?.webBaseURL?.absoluteString == "https://www.kimi.com/")
        precondition(AIAssistantCatalog.resolveTarget(id: .deepseekWeb)?.webBaseURL?.absoluteString == "https://chat.deepseek.com/")
        precondition(AIAssistantCatalog.resolveTarget(id: .yuanbaoWeb)?.webBaseURL?.absoluteString == "https://yuanbao.tencent.com/")
        precondition(AIAssistantCatalog.resolveTarget(id: .qwenWeb)?.webBaseURL?.absoluteString == "https://chat.qwen.ai/")

        let chatgptWeb = AIAssistantCatalog.resolveTarget(id: .chatgptWeb)!
        precondition(chatgptWeb.supportsAutoPrefill)
        let hugePrompt = String(repeating: "测试Mac外区功能与代理规则配置", count: 400)
        let compactSample = "简短待办：请帮我修 Apple News"
        let cappedWebURL = AIHandoffPayloadBuilder.buildLaunchURL(for: chatgptWeb, fullPrompt: hugePrompt, compactPrompt: compactSample, cachedPromptPath: "/tmp/ai-handoff-latest.md")!
        precondition(cappedWebURL.absoluteString.count <= AIHandoffPayloadBuilder.maxEncodedURLLength)
        precondition(cappedWebURL.absoluteString.hasPrefix("https://chatgpt.com/?q="))

        let cappedLocalURL = AIHandoffPayloadBuilder.buildLaunchURL(for: discovered[0], fullPrompt: hugePrompt, compactPrompt: compactSample, cachedPromptPath: "/Users/test/Library/Caches/MacOverseas/ai-handoff-latest.md")!
        precondition(cappedLocalURL.absoluteString.count <= AIHandoffPayloadBuilder.maxEncodedURLLength)
        precondition(cappedLocalURL.absoluteString.contains("ai-handoff-latest.md"))

        let app = AppDelegate(defaults: prefs, pasteboard: board)
        app.prepareWindow()
        app.window.appearance = NSAppearance(named: .aqua)

        // 1. Overseas Mac with CN countryd -> built-in location destinations (no external MacGPS jump!)
        let overseas = DeviceRegionClass.nativeOverseas(code: "LL/A")
        let snap = makeSnapshot(region: overseas, countrydCombined: ["CN"])
        let state = LaunchpadState(snapshot: snap, manualConfirmed: ["gpt.step2"])
        precondition(state.status(for: .appleNews) == .remaining(1))
        precondition(state.status(for: .intlMaps) == .remaining(1))
        precondition(state.status(for: .chatgptExtension) == .available)
        precondition(state.status(for: .devAndSafety) == .recovery && !state.pendingScenarios.contains(.devAndSafety))

        let newsAct = state.nextAction(for: state.remainingSteps(for: .appleNews).first!)
        precondition(newsAct.destination == .builtInLocation(preset: .applePark, switchRegionToUS: true))
        let mapsAct = state.nextAction(for: state.remainingSteps(for: .intlMaps).first!)
        precondition(mapsAct.destination == .builtInLocation(preset: .sanFrancisco, switchRegionToUS: false))

        let batchPrompt = state.buildAIHandoff(for: nil)!
        precondition(batchPrompt.contains("Apple News") && batchPrompt.contains("国际版地图") && batchPrompt.contains("全程不要关闭 SIP"))
        precondition(!batchPrompt.contains(snap.macGPS!.path))

        // 2. Mainland China (CH/A) Apple Silicon -> in-app Recovery Guide when SIP enabled, 1-click install when SIP allows kext!
        let chLockedSIP = makeSnapshot(region: .chinaMainland(code: "CH/A"), kextDisabled: false, countrydCombined: ["US"])
        let chLockedState = LaunchpadState(snapshot: chLockedSIP, manualConfirmed: [])
        let actLocked = chLockedState.nextAction(for: chLockedState.remainingSteps(for: .appleIntelligence).first!)
        precondition(actLocked.destination == .builtInRecoveryGuide)

        let chUnlockedSIP = makeSnapshot(region: .chinaMainland(code: "CH/A"), kextDisabled: true, countrydCombined: ["US"])
        let chUnlockedState = LaunchpadState(snapshot: chUnlockedSIP, manualConfirmed: [])
        let actUnlocked = chUnlockedState.nextAction(for: chUnlockedState.remainingSteps(for: .appleIntelligence).first!)
        precondition(actUnlocked.destination == .builtInRegionSpoofInstall)

        // Native overseas Mac with amfi_get_out_of_my_way must NOT install RegionSpoof.kext!
        let overseasAMFI = makeSnapshot(region: .nativeOverseas(code: "LL/A"), amfiBypass: true, countrydCombined: ["US"])
        let overseasAMFIState = LaunchpadState(snapshot: overseasAMFI, manualConfirmed: [])
        let actOverseasAMFI = overseasAMFIState.nextAction(for: overseasAMFIState.remainingSteps(for: .appleIntelligence).first!)
        precondition(actOverseasAMFI.destination == .copyBootArgsCleanup, "overseas Mac with AMFI bypass must clean boot-args instead of installing kext")

        // Already-overseas countryd with CN AppleLocale -> zero-sudo one-click region switch for both News and Spotlight!
        let usCountryCNLocale = makeSnapshot(region: overseas, locale: "zh-Hans_CN", regionCode: "CN", countrydCombined: ["US"])
        let localeOnlyState = LaunchpadState(snapshot: usCountryCNLocale, manualConfirmed: [])
        precondition(localeOnlyState.nextAction(for: localeOnlyState.remainingSteps(for: .appleNews).first!).destination == .builtInSwitchRegionToUS)
        precondition(localeOnlyState.nextAction(for: localeOnlyState.remainingSteps(for: .spotlightWeather).first!).destination == .builtInSwitchRegionToUS)

        // 3. Intel Mac -> unsupported only for AI, still supports Apple News / Maps
        let intelState = LaunchpadState(snapshot: makeSnapshot(isArm64: false), manualConfirmed: [])
        precondition(intelState.status(for: .appleIntelligence) == .unsupported && intelState.status(for: .appleNews) == .available)
        precondition(intelState.unsupportedReason(for: .appleIntelligence).contains("Intel"))

        // 3b. macOS version gates (< 15.1 blocks AI & ChatGPT; 15.1 allows AI but blocks ChatGPT < 15.2) + Beta badge
        let os14Snap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 14.7.2 (Build 23H311)",
            regionClass: .chinaMainland(code: "CH/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: .empty, probes: makeProbes()
        )
        let os14State = LaunchpadState(snapshot: os14Snap, manualConfirmed: [])
        precondition(os14State.status(for: .appleIntelligence) == .unsupported && os14State.status(for: .chatgptExtension) == .unsupported)
        precondition(os14State.unsupportedReason(for: .appleIntelligence).contains("15.1"))
        precondition(os14State.status(for: .appleNews) == .available)

        let os151Snap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 15.1 (Build 24B83)",
            regionClass: .nativeOverseas(code: "LL/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: snap.eligibility, probes: makeProbes()
        )
        let os151State = LaunchpadState(snapshot: os151Snap, manualConfirmed: [])
        precondition(os151State.status(for: .appleIntelligence) == .available && os151State.status(for: .chatgptExtension) == .unsupported)
        precondition(os151State.unsupportedReason(for: .chatgptExtension).contains("15.2"))

        let betaSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 27.0 (Build 27A5260k)",
            regionClass: .nativeOverseas(code: "LL/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: snap.eligibility, probes: makeProbes()
        )
        let betaState = LaunchpadState(snapshot: betaSnap, manualConfirmed: [])
        precondition(betaState.compactStatusChipText.contains("Beta"))
        precondition(betaState.availableNote(for: .appleIntelligence).contains("测试版"))

        // 4. Native UI 4x2 8-tile grid (incl. ChatGPT & QwenBridge 27.3+), header recovery button, hit-testing, modal choice, recovery guide & AI copy flow
        let rootView = app.window.contentView!
        let tiles = (rootView as! LaunchpadBackdropView).grid.subviews.compactMap { $0 as? LaunchTileButton }
        precondition(tiles.count == 8, "home launchpad must render 8 tiles in 4x2 grid, got \(tiles.count)")
        precondition(tiles[0].frame.minX == 28 && tiles[3].frame.maxX == 672, "4x2 tile grid must stay symmetric with 28px side margins")
        precondition(tiles[0].frame.width == 152 && tiles[0].frame.height == 122, "4x2 tiles must use 152x122 geometry")
        precondition(tiles[4].frame.minY > tiles[0].frame.maxY, "second row must sit cleanly below first row")
        precondition(tiles[1].tileID == .chatgptExtension && tiles[2].tileID == .qwenBridge && tiles[2].tileID.tileCaption == "Siri 使用任何模型")
        precondition(!GlassMotion.enabled && tiles.allSatisfy { $0.status == .checking })

        // The center must stay fixed even for non-default AppKit anchors and odd panel sizes.
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 455, height: 277)
        for anchor in [CGPoint.zero, CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.2, y: 1)] {
            layer.anchorPoint = anchor
            let x = (0.5 - anchor.x) * layer.bounds.width
            let y = (0.5 - anchor.y) * layer.bounds.height
            for scale: CGFloat in [0.88, 0.94, 0.965, 0.975, 1.06] {
                let transform = GlassMotion.centered(layer, scale: scale, offsetY: 7)
                precondition(abs(transform.m11 - scale) < 0.0001)
                precondition(abs(x * transform.m11 + transform.m41 - x) < 0.0001)
                precondition(abs(y * transform.m22 + transform.m42 - y - 7) < 0.0001)
                precondition(layer.anchorPoint == anchor)
            }
        }

        func findButton(_ title: String, inside parent: NSView) -> NSButton? {
            if let b = parent as? NSButton, b.title == title || b.accessibilityLabel() == title { return b }
            for sub in parent.subviews { if let hit = findButton(title, inside: sub) { return hit } }
            return nil
        }
        func click(_ title: String) {
            let scope = app.overlay?.body ?? (rootView as! LaunchpadBackdropView).grid
            guard let b = findButton(title, inside: scope) else { fatalError("missing button: \(title)") }
            precondition(b.isEnabled && !b.isHidden)
            rootView.layoutSubtreeIfNeeded()
            let center = NSPoint(x: b.bounds.midX, y: b.bounds.midY)
            let pt = b.convert(center, to: rootView.superview)
            precondition(rootView.hitTest(pt) === b, "Hit target mismatch for \(title)")
            b.performClick(nil)
            rootView.layoutSubtreeIfNeeded()
        }

        let grid = (rootView as! LaunchpadBackdropView).grid
        let badge = grid.subviews.compactMap { $0 as? GlassBadgePill }.first!
        let score = findButton("网络体检中…", inside: grid) as! LaunchActionButton
        let recoveryBtn = findButton("安全回退", inside: grid)!
        let batch = findButton("交给 AI 全搞定", inside: grid)!
        precondition(findButton("免 SIP 换大模型", inside: grid) == nil, "QwenBridge now lives as a dedicated 4x2 tile instead of crowding the header row")
        precondition(badge.isLoading && score.isLoading && !score.isEnabled && !recoveryBtn.isEnabled && batch.isHidden)
        precondition(badge.frame.width == 110)

        // Verify non-27.3 CH/A Mac marks QwenBridge tile as 27.3-only and opens 2-card recovery guide in-app cleanly
        precondition(!chLockedSIP.isEligibleForQwenBridgeUI, "macOS 27.2.1 CH/A must not expose 27.3+ QwenBridge setup")
        app.apply(snapshot: chLockedSIP, confirmed: [])
        precondition(!badge.isLoading && !score.isLoading && score.isEnabled && recoveryBtn.isEnabled && !batch.isHidden)
        precondition((110...250).contains(badge.frame.width))
        for button in [recoveryBtn, batch, tiles[0]] {
            let frame = button.frame
            button.highlight(true)
            let center = NSPoint(x: button.bounds.midX, y: button.bounds.midY)
            precondition(button.isHighlighted && button.frame == frame)
            precondition(rootView.hitTest(button.convert(center, to: rootView.superview)) === button)
            button.highlight(false)
            precondition(!button.isHighlighted && button.frame == frame)
        }
        for (tile, id) in zip(tiles, LaunchpadTileID.allCases) {
            precondition(tile.status == chLockedState.status(forTile: id))
        }
        let scriptTestDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacOverseas-273ScriptTest-\(UUID().uuidString)")
        app.testCommandScriptDirectory = scriptTestDir
        defer {
            app.testCommandScriptDirectory = nil
            try? FileManager.default.removeItem(at: scriptTestDir)
        }

        precondition(tiles[2].status == .bridgeOSOnly, "non-27.3 Mac must mark QwenBridge tile as 27.3-only")
        precondition(app.state!.canDownloadMacOS273Installer, "macOS 27.2.1 CH/A Apple Silicon must enable exact 27.3 Terminal downloader")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("保存并启用免 SIP 桥接", inside: app.overlay!.body) == nil, "clicking QwenBridge tile on non-27.3 Mac must show concise 27.3-only notice")
        precondition(findButton("终端下载 27.3", inside: app.overlay!.body) != nil && findButton("改走海外解锁", inside: app.overlay!.body) != nil, "clicking QwenBridge tile on <27.3 CH/A Apple Silicon must offer Terminal 27.3 download and overseas unlock")
        click("改走海外解锁")
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 468, "Overseas Unlock CTA on <27.3 QwenBridge notice must jump directly into 468pt non-27.3 modal")
        click("关闭")

        // Clicking Apple Intelligence first opens the 568x364 OS version selector (macOS 27.3 vs. non-27.3 feature differences)
        let chLockedCards = app.state!.appleIntelligenceVersionCards()
        precondition(chLockedCards.count == 2 && !chLockedCards[0].isCurrentMac && chLockedCards[1].isCurrentMac, "macOS 27.2.1 CH/A must highlight Non-27.3 card as current Mac")
        precondition(chLockedCards[0].badgeText == "仅限 27.3（26C62）" && chLockedCards[1].badgeText == "当前本机 · macOS 27.2.1", "non-27.3 CH/A version cards must display accurate 27.3-only and patch-level badges")

        tiles[0].performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 568 && app.overlay!.body.frame.height == 364, "Apple Intelligence click must open 568x364 OS version selector first")
        precondition(findButton("选择 macOS 27.3", inside: app.overlay!.body) != nil && findButton("选择非 27.3 版本", inside: app.overlay!.body) != nil, "Version selector must expose both macOS 27.3 and Non-27.3 CTAs")
        // Choosing macOS 27.3 on a <27.3 CH/A Mac offers exact 27.3 Terminal downloader (softwareupdate) + direct Non-27.3 continue
        app.lastLaunchedCommandScriptURL = nil
        click("选择 macOS 27.3")
        precondition(findButton("按非 27.3 继续", inside: app.overlay!.body) != nil && findButton("终端下载 27.3", inside: app.overlay!.body) != nil, "Choosing macOS 27.3 on <27.3 CH/A must offer direct continue + Terminal 27.3 download")
        click("终端下载 27.3")
        guard let writtenScriptURL = app.lastLaunchedCommandScriptURL else {
            fatalError("Terminal 27.3 download button must write and launch .command script")
        }
        precondition(writtenScriptURL.lastPathComponent == MacOS273InstallerBuilder.scriptFileName, "script filename must be \(MacOS273InstallerBuilder.scriptFileName)")
        let scriptAttrs = try FileManager.default.attributesOfItem(atPath: writtenScriptURL.path)
        let scriptPerm = (scriptAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        precondition(scriptPerm == 0o700, "generated .command script must be owner-only executable (0700), got \(String(scriptPerm, radix: 8))")
        let scriptBody = try String(contentsOf: writtenScriptURL, encoding: .utf8)
        precondition(scriptBody.contains("/usr/bin/caffeinate -i /usr/sbin/softwareupdate --fetch-full-installer --full-installer-version 27.3 --launch-installer"), "generated .command script must run caffeinate + official softwareupdate 27.3 fetch")
        precondition(findButton("复制命令", inside: app.overlay!.body) != nil, "post-launch confirmation notice must expose Copy Command fallback")
        click("复制命令")
        precondition(board.string(forType: .string) == MacOS273InstallerBuilder.cliCommand, "Copy Command button must copy exact softwareupdate 27.3 command")
        precondition(findButton("已复制命令", inside: app.overlay!.body) != nil, "Copy Command button must confirm copied state")
        click("好的")
        precondition(app.overlay == nil, "OK button on Terminal download confirmation notice must dismiss overlay")

        // Verify symlink-replacement safety & bash -n syntax validity across all 3 languages (zh-Hans / ja / en)
        let decoyTarget = scriptTestDir.appendingPathComponent("decoy-target.txt")
        try "untouched".write(to: decoyTarget, atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: writtenScriptURL)
        try FileManager.default.createSymbolicLink(at: writtenScriptURL, withDestinationURL: decoyTarget)
        for lang in [AppLanguage.zhHans, .ja, .en] {
            let langScriptURL = try MacOS273InstallerBuilder.writeCommandScript(to: scriptTestDir, language: lang)
            let bashCheck = Process()
            bashCheck.executableURL = URL(fileURLWithPath: "/bin/bash")
            bashCheck.arguments = ["-n", langScriptURL.path]
            let errPipe = Pipe()
            bashCheck.standardError = errPipe
            try bashCheck.run()
            bashCheck.waitUntilExit()
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            precondition(bashCheck.terminationStatus == 0, "generated 27.3 .command script failed bash -n in \(lang): \(errText)")
            let content = try String(contentsOf: langScriptURL, encoding: .utf8)
            precondition(content.contains("softwareupdate --fetch-full-installer --full-installer-version 27.3 --launch-installer"), "missing exact 27.3 softwareupdate command in \(lang)")
            precondition(content.contains("MAJOR") && content.contains("FREE_GB"), "missing version and disk-space guards in \(lang)")
        }
        let decoyText = try String(contentsOf: decoyTarget, encoding: .utf8)
        precondition(decoyText == "untouched", "writeCommandScript must atomically replace symlinks without writing through them")

        // Verify Non-27.3 continue path from the same upgrade notice still routes directly to 468pt modal
        tiles[0].performClick(nil)
        click("选择 macOS 27.3")
        click("按非 27.3 继续")
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 468 && findButton("免 SIP 换大模型", inside: app.overlay!.body) == nil, "Continue CTA must route directly into pure 2-card non-27.3 modal")
        click("关闭")

        // Choosing matching Non-27.3 version goes straight to the pure 2-card modal & Recovery Mode guide
        tiles[0].performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 568 && app.overlay!.body.frame.height == 364)
        click("选择非 27.3 版本")
        let previous = app.overlay!
        precondition(previous.body.frame.width == 468 && findButton("免 SIP 换大模型", inside: previous.body) == nil, "non-27.3 CH/A Apple Intelligence modal must stay pure 2-card without QwenBridge")
        click("软件内直接搞定")
        precondition(previous !== app.overlay && previous.superview == nil)
        precondition(previous.hitTest(NSPoint(x: 100, y: 100)) == nil)
        click("查看 3 步恢复模式引导")
        click("复制恢复模式命令")
        precondition(board.string(forType: .string) == "csrutil enable --without kext")
        click("关闭")
        precondition(app.overlay == nil && tiles.allSatisfy { $0.isEnabled } && recoveryBtn.isEnabled)
        let pt = tiles[0].convert(NSPoint(x: 66, y: 61), to: rootView.superview)
        precondition(rootView.hitTest(pt) === tiles[0])

        // Verify overseas batch handoff, emoji-free AI selector buttons (including Gemini / DeepSeek / ChatGPT Web / More AI), & manual confirmation
        app.apply(snapshot: snap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        click("交给 AI 全搞定")
        precondition(board.string(forType: .string) == batchPrompt)
        precondition(findButton("Gemini", inside: app.overlay!.body) != nil)
        precondition(findButton("DeepSeek", inside: app.overlay!.body) != nil)
        precondition(findButton("ChatGPT 网页", inside: app.overlay!.body) != nil)
        precondition(findButton("更多 AI ▾", inside: app.overlay!.body) != nil)
        precondition(findButton("自动 ⌘V：关", inside: app.overlay!.body) != nil || findButton("自动 ⌘V：开", inside: app.overlay!.body) != nil)
        click("关闭")

        let readySnap = makeSnapshot(region: overseas)
        precondition(!readySnap.isEligibleForQwenBridgeUI, "overseas Mac must not expose 27.3 QwenBridge setup")
        app.apply(snapshot: readySnap, confirmed: [])
        tiles[1].performClick(nil)
        click("我花 30 秒自己点")
        click("我已确认完成")
        precondition(app.state!.pendingScenarios.isEmpty)
        // Completing the final pending step triggers the one-time "All Unlocked" Star celebration modal!
        precondition(app.overlay != nil)
        precondition(findButton("前往 GitHub 点 Star 支持作者", inside: app.overlay!.body) != nil)
        precondition(findButton("已就绪，先用起来", inside: app.overlay!.body) != nil)
        click("已就绪，先用起来")
        precondition(app.overlay == nil && findButton("交给 AI 全搞定", inside: rootView)!.isHidden)
        precondition(recoveryBtn.frame.maxX == 672, "recovery button aligns flush to right margin when batch AI is hidden")

        // #21: a ready Mac defaults straight to the first relevant feature (never a disabled item or implicit full export).
        let proxyFeatures = ScenarioID.launchpadTiles.filter(\.needsProxyRules)
        precondition(LaunchpadState(snapshot: readySnap, manualConfirmed: []).pendingProxyScenarios.isEmpty)
        let mapsOnly = makeSnapshot(region: overseas, probes: makeProbes(mapsTile: .timeout))
        precondition(LaunchpadState(snapshot: mapsOnly, manualConfirmed: ["gpt.step2"]).pendingProxyScenarios == [.intlMaps])
        let pccOnly = makeSnapshot(region: overseas, probes: makeProbes(pccRelay: .timeout))
        precondition(LaunchpadState(snapshot: pccOnly, manualConfirmed: ["gpt.step2"]).pendingProxyScenarios == [.appleIntelligence, .chatgptExtension])
        app.showProxyRules()
        let ruleBody = app.overlay!.body
        let pickers = collectSubviews(of: NSPopUpButton.self, inside: ruleBody)
        let scope = pickers.first { $0.itemTitles.contains("全部规则") }!
        let format = pickers.first { $0.itemTitles.contains(ProxyClientKind.clashYAML.shortName) }!
        let code = collectSubviews(of: NSTextView.self, inside: ruleBody).first!
        let copyRules = findButton("仅复制规则", inside: ruleBody)!
        precondition(!scope.itemTitles.contains("当前代理待办"), "no disabled Pending Proxy Steps item when pending is empty")
        precondition(scope.itemTitles.count == proxyFeatures.count + 1)
        precondition(scope.titleOfSelectedItem == ScenarioID.appleIntelligence.tileCaption)
        precondition(code.string == ProxyRuleGenerator.generate(client: .clashYAML, scenarios: [.appleIntelligence]) && copyRules.isEnabled)
        precondition(!code.string.contains("使用说明："), "copied/previewed rules must never contain plain-text instructions")
        func chooseRuleOption(_ picker: NSPopUpButton, _ title: String) {
            picker.selectItem(withTitle: title)
            precondition(picker.titleOfSelectedItem == title)
            precondition(picker.sendAction(picker.action, to: picker.target))
        }
        for feature in proxyFeatures {
            chooseRuleOption(scope, feature.tileCaption)
            for client in ProxyClientKind.allCases {
                chooseRuleOption(format, client.shortName)
                let expected = ProxyRuleGenerator.generate(client: client, scenarios: [feature])
                precondition(!expected.isEmpty && code.string == expected && !code.isEditable)
                precondition(copyRules.isEnabled && copyRules.title == "仅复制规则")
                click("仅复制规则")
                precondition(board.string(forType: .string) == expected && copyRules.title == "已复制")
            }
        }
        chooseRuleOption(scope, "全部规则")
        precondition(code.string == ProxyRuleGenerator.generate(client: .routerTransparent, scenarios: ScenarioID.allCases))
        click("关闭")
        // Pending proxy steps -> item 0 is "当前代理待办" and selected by default
        app.apply(snapshot: mapsOnly, confirmed: ["gpt.step2"])
        app.showProxyRules()
        let pendingBody = app.overlay!.body
        let pendingScope = collectSubviews(of: NSPopUpButton.self, inside: pendingBody).first { $0.itemTitles.contains("全部规则") }!
        precondition(pendingScope.itemTitles.count == proxyFeatures.count + 2 && pendingScope.titleOfSelectedItem == "当前代理待办")
        let pendingText = collectSubviews(of: NSTextView.self, inside: pendingBody).first!.string
        precondition(pendingText == ProxyRuleGenerator.generate(client: .clashYAML, scenarios: [.intlMaps]))
        click("关闭")
        app.apply(snapshot: pccOnly, confirmed: ["gpt.step2"])
        app.showProxyRules()
        let pccPendingText = collectSubviews(of: NSTextView.self, inside: app.overlay!.body).first!.string
        precondition(pccPendingText == ProxyRuleGenerator.generate(client: .clashYAML, scenarios: [.appleIntelligence, .chatgptExtension]))
        click("关闭")
        // Intel Mac with no pending proxy steps defaults directly to Apple News (first Intel-supported feature)
        let intelReadySnap = SystemEnvironmentSnapshot(
            hardwareModel: "MacBookPro16,1", architecture: "Intel (x86_64)", isAppleSilicon: false,
            osVersionString: "Version 15.6", regionClass: overseas,
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "zh-Hans-CN", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: readySnap.eligibility, probes: makeProbes()
        )
        app.apply(snapshot: intelReadySnap, confirmed: [])
        app.showProxyRules()
        let intelScope = collectSubviews(of: NSPopUpButton.self, inside: app.overlay!.body).first { $0.itemTitles.contains("全部规则") }!
        precondition(intelScope.titleOfSelectedItem == ScenarioID.appleNews.tileCaption, "Intel Mac should default to Apple News instead of unsupported Apple Intelligence")
        click("关闭")
        // Trilingual (zh-Hans / ja / en) zero-truncation check for showProxyRules()
        app.apply(snapshot: pccOnly, confirmed: ["gpt.step2"])
        for lang in [AppLanguage.zhHans, .ja, .en] {
            AppLanguageManager.withLanguage(lang) {
                app.showProxyRules()
                let modalBody = app.overlay!.body
                let copyBtn = collectSubviews(of: LaunchActionButton.self, inside: modalBody).first { $0.frame.minY > 280 }!
                let btnFont = copyBtn.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
                let btnTextW = ceil((copyBtn.title as NSString).size(withAttributes: [.font: btnFont]).width)
                let btnAvailW = copyBtn.bounds.width - 20 - (copyBtn.image?.size.width ?? 0) - 5
                precondition(btnTextW <= btnAvailW + 1, "\(lang.rawValue) showProxyRules copy button truncated: '\(copyBtn.title)' \(btnTextW)px > \(btnAvailW)px")
                for tf in modalBody.subviews.compactMap({ $0 as? NSTextField }) where !tf.isHidden && !tf.stringValue.isEmpty {
                    let neededW = ceil((tf.stringValue as NSString).size(withAttributes: [.font: tf.font!]).width)
                    precondition(neededW <= tf.frame.width + 2, "\(lang.rawValue) showProxyRules label truncated: '\(tf.stringValue)' \(neededW)px > \(tf.frame.width)px")
                    if tf.frame.minY > 280 {
                        precondition(tf.frame.maxX + 8 <= copyBtn.frame.minX, "\(lang.rawValue) showProxyRules hint overlaps copy button")
                    }
                }
                click(L("关闭", ja: "閉じる", en: "Close"))
            }
        }
        app.apply(snapshot: readySnap, confirmed: ["gpt.step2"])

        // Verify macOS 27.3 overseas RoW Mac marks QwenBridge tile as 外区无需 and allows optional inspect
        let overseas273Snap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 27.3 (Build 26C62)", regionClass: overseas,
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: readySnap.eligibility, probes: makeProbes()
        )
        let overseas273State = LaunchpadState(snapshot: overseas273Snap, manualConfirmed: ["gpt.step2"])
        precondition(overseas273State.status(forTile: .qwenBridge) == .bridgeNotNeeded && overseas273State.pendingScenarios.isEmpty)
        app.apply(snapshot: overseas273Snap, confirmed: ["gpt.step2"])
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("仍要查看设置", inside: app.overlay!.body) != nil, "27.3 overseas QwenBridge notice offers optional inspect button")
        click("关闭")
        app.apply(snapshot: readySnap, confirmed: ["gpt.step2"])

        // Verify Proxy Cleanliness titlebar pill, modal overlay, metric tiles, Apple CDN strip, and sanitized copy
        click("纯净度 72 · 较纯净")
        precondition(app.overlay != nil)
        precondition(findButton("重新测速体检", inside: app.overlay!.body) != nil)
        precondition(findButton("复制脱敏报告", inside: app.overlay!.body) != nil)
        precondition(findButton("让 AI 帮优化", inside: app.overlay!.body) != nil)
        precondition(findButton("复制直连规则", inside: app.overlay!.body) != nil)
        click("复制脱敏报告")
        let copiedClean = board.string(forType: .string) ?? ""
        precondition(copiedClean.contains("较纯净 · 72 分") && copiedClean.contains("45.78.*.*") && !copiedClean.contains("45.78.76.111") && copiedClean.contains("Apple 模型下载 CDN"))
        precondition(findButton("已复制报告", inside: app.overlay!.body) != nil)
        click("关闭")
        precondition(app.overlay == nil && findButton("纯净度 72 · 较纯净", inside: rootView)!.isEnabled)

        // Verify slow-proxied Apple CDN surfaces notice in Apple Intelligence + Cleanliness modal + Recovery card when hosts active
        let slowCDNSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9",
            architecture: "Apple Silicon (arm64)",
            isAppleSilicon: true,
            osVersionString: "Version 27.2.1",
            regionClass: overseas,
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false,
            amfiBypassDetected: false,
            macGPS: nil,
            detectedProxyClient: .clashYAML,
            detectedProxyAppName: "Clash Verge",
            detectedProxyAppPath: "/Applications/Clash Verge.app",
            primaryLanguage: "en-US",
            localeIdentifier: "zh-Hans_US",
            systemRegionCode: "US",
            countrydPresent: true,
            countrydLocked: true,
            countrydCombined: ["US"],
            countrydWiFi: ["US"],
            countrydGeoIP: ["US"],
            geoServicesCountryCode: "US",
            tileGroupStatus: .international,
            eligibility: readySnap.eligibility,
            probes: makeProbes(appleCDN: AppleCDNProbeSnapshot(
                status: .slowProxied(edgeLabel: "美国洛杉矶边缘", handshakeMs: 1031, fakeIP: true),
                handshakeMs: 1031,
                totalMs: 1400,
                edgeHint: "美国洛杉矶边缘",
                fakeIPDetected: true
            )),
            appleCDNSpeedup: AppleCDNSpeedupState(activeUAFDownloadCount: 1, hostsSpeedupActive: true, hostsSpeedupMarkers: ["# temp-apple-cdn-speedup"])
        )
        app.apply(snapshot: slowCDNSnap, confirmed: ["gpt.step2"])
        precondition(app.state!.shouldShowAppleCDNNotice)
        click("安全回退") // Header recovery button shows restore CDN button when hostsSpeedupActive
        precondition(findButton("一键还原 Apple CDN 临时加速", inside: app.overlay!.body) != nil)
        click("关闭")
        tiles[0].performClick(nil) // Apple Intelligence available modal offers CDN speedup management
        click("模型卡 13%？去提速")
        precondition(findButton("一键还原临时 CDN 加速", inside: app.overlay!.body) != nil)
        precondition(findButton("临时一键提速（旁路由应急）", inside: app.overlay!.body) == nil, "v1.1.0 must never offer 1-click /etc/hosts CDN writer")
        click("复制直连规则（长期治本）")
        precondition((board.string(forType: .string) ?? "").contains("DOMAIN-SUFFIX,cdn-apple.com,DIRECT"))
        click("关闭")

        // Without legacy hosts speedup active: offers Copy Direct Rule + AI Auto-Config, NO /etc/hosts writer
        let slowCDNNoHostsSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 27.2.1", regionClass: overseas,
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: "/Applications/Clash Verge.app",
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["US"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international, eligibility: readySnap.eligibility,
            probes: slowCDNSnap.probes,
            appleCDNSpeedup: AppleCDNSpeedupState(activeUAFDownloadCount: 1, hostsSpeedupActive: false, hostsSpeedupMarkers: [])
        )
        app.apply(snapshot: slowCDNNoHostsSnap, confirmed: ["gpt.step2"])
        tiles[0].performClick(nil)
        click("模型卡 13%？去提速")
        precondition(findButton("复制直连规则（长期治本）", inside: app.overlay!.body) != nil)
        precondition(findButton("让 AI 帮我配好直连规则", inside: app.overlay!.body) != nil)
        precondition(findButton("临时一键提速（旁路由应急）", inside: app.overlay!.body) == nil)
        click("让 AI 帮我配好直连规则")
        let cdnPrompt = board.string(forType: .string)!
        precondition(cdnPrompt.contains("DOMAIN-SUFFIX,cdn-apple.com,DIRECT"))
        precondition(cdnPrompt.contains("Clash Verge"), "CDN AI handoff should mention detected proxy client")
        precondition(!cdnPrompt.contains("PROCESS-NAME,") && !cdnPrompt.contains("ls.apple.com"))
        click("关闭")
        app.apply(snapshot: readySnap, confirmed: ["gpt.step2"])
        precondition(!app.state!.shouldShowAppleCDNNotice, "no CDN clutter when fast and idle")

        // Verify fresh launch never presents an intrusive onboarding Star modal
        precondition(app.overlay == nil, "fresh launch must stay unobstructed without onboarding Star modal")

        // Verify StarPromptCoordinator state machine (Siri AI unlock, All unlocked, cross-reboot, no double-prompt, silent once starred)
        var starredFlags = StarPromptFlags.empty
        starredFlags.hasStarred = true

        let allReadyState = LaunchpadState(snapshot: readySnap, manualConfirmed: ["gpt.step2"])
        let aiReadyNewsPendingState = LaunchpadState(snapshot: usCountryCNLocale, manualConfirmed: ["gpt.step2"])
        precondition(aiReadyNewsPendingState.status(for: .appleIntelligence) == .available && !aiReadyNewsPendingState.pendingScenarios.isEmpty)
        // Already ready on first launch -> do NOT falsely celebrate
        let (firstRunPrompt, _) = StarPromptCoordinator.evaluateUnlockMilestone(previous: nil, current: allReadyState, flags: .empty)
        precondition(firstRunPrompt == nil, "must not celebrate on already-ready first launch")

        // Pending CH/A -> AI unlocked while News still pending -> celebrates .aiUnlocked ONCE
        let (aiPrompt, afterAI) = StarPromptCoordinator.evaluateUnlockMilestone(previous: chLockedState, current: aiReadyNewsPendingState, flags: .empty)
        precondition(aiPrompt == .aiUnlocked && afterAI.promptedAIUnlocked && !afterAI.promptedAllUnlocked)
        let (aiRepeat, _) = StarPromptCoordinator.evaluateUnlockMilestone(previous: chLockedState, current: aiReadyNewsPendingState, flags: afterAI)
        precondition(aiRepeat == nil, "AI unlock celebration must fire at most once")

        // Remaining News fixed -> all unlocked -> celebrates .allUnlocked ONCE
        let (allPrompt, afterAll) = StarPromptCoordinator.evaluateUnlockMilestone(previous: aiReadyNewsPendingState, current: allReadyState, flags: afterAI)
        precondition(allPrompt == .allUnlocked && afterAll.promptedAllUnlocked)
        let (allRepeat, _) = StarPromptCoordinator.evaluateUnlockMilestone(previous: aiReadyNewsPendingState, current: allReadyState, flags: afterAll)
        precondition(allRepeat == nil, "all-unlocked celebration must fire at most once")

        // Simultaneous AI unlock + All unlocked -> fires ONLY .allUnlocked and suppresses subsequent .aiUnlocked
        let (comboPrompt, afterCombo) = StarPromptCoordinator.evaluateUnlockMilestone(previous: chLockedState, current: allReadyState, flags: .empty)
        precondition(comboPrompt == .allUnlocked && afterCombo.promptedAllUnlocked && afterCombo.promptedAIUnlocked)

        // Cross-reboot detection (previous == nil, seenAIPending == true) -> celebrates .aiUnlocked
        var rebootFlags = StarPromptFlags.empty
        rebootFlags.seenAIPending = true
        rebootFlags.seenAnyPending = true
        let (rebootPrompt, _) = StarPromptCoordinator.evaluateUnlockMilestone(previous: nil, current: aiReadyNewsPendingState, flags: rebootFlags)
        precondition(rebootPrompt == .aiUnlocked)

        // Once user has starred -> permanently silent
        let (silentPrompt, _) = StarPromptCoordinator.evaluateUnlockMilestone(previous: chLockedState, current: allReadyState, flags: starredFlags)
        precondition(silentPrompt == nil)

        // GitHub connectivity status badge formatting
        precondition(GitHubConnectivityStatus.checking.badgeText(cachedStars: nil).contains("正在检测 GitHub"))
        precondition(GitHubConnectivityStatus.reachable(latencyMs: 142, stars: 88).badgeText(cachedStars: nil) == "GitHub 连通正常（142ms）· yushu-ing/MacOverseas · 88 Stars")
        precondition(GitHubConnectivityStatus.unreachable(detail: "timeout").badgeText(cachedStars: nil).contains("暂无法连上 GitHub"))

        // Verify post-unlock celebration Star modals (.aiUnlocked / .allUnlocked) & manual support modal badge
        app.showStarSupportModal(context: .aiUnlocked)
        precondition(findButton("前往 GitHub 点 Star 支持作者", inside: app.overlay!.body) != nil)
        precondition(findButton("下次再说", inside: app.overlay!.body) != nil)
        click("下次再说")
        precondition(app.overlay == nil)

        app.showStarSupportModal(context: .allUnlocked)
        precondition(findButton("前往 GitHub 点 Star 支持作者", inside: app.overlay!.body) != nil)
        precondition(findButton("已就绪，先用起来", inside: app.overlay!.body) != nil)
        click("已就绪，先用起来")
        precondition(app.overlay == nil)

        // Verify "MacGPS 定位" titlebar pill, modal overlay, and copy-MacGPS-link action
        click("MacGPS 定位")
        precondition(app.overlay != nil)
        precondition(
            findButton("打开 MacGPS 自由选点", inside: app.overlay!.body) != nil ||
            findButton("前往 GitHub 下载 MacGPS", inside: app.overlay!.body) != nil
        )
        click("复制 MacGPS 链接")
        precondition(board.string(forType: .string) == LocalSystemInspector.macGPSHomeURL)
        precondition(findButton("已复制链接", inside: app.overlay!.body) != nil)
        click("关闭")
        precondition(app.overlay == nil && findButton("MacGPS 定位", inside: rootView)!.isEnabled)

        // Verify "鼓励作者" titlebar button, modal overlay, and copy-repo-link action
        precondition(LocalSystemInspector.projectHomeURL == "https://github.com/yushu-ing/MacOverseas")
        precondition(LocalSystemInspector.projectStarAPIURL == "https://api.github.com/repos/yushu-ing/MacOverseas")
        precondition(LocalSystemInspector.webGuideURL == "https://yushu-ing.github.io/MacOverseas/")
        click("鼓励作者")
        precondition(app.overlay != nil)
        let manualRepoBadge = app.overlay!.body.subviews.compactMap { $0 as? GlassBadgePill }.first!
        precondition(manualRepoBadge.isLoading, "manual Star modal should display GitHub connectivity loading badge")
        precondition(findButton("前往 GitHub 给作者点 Star", inside: app.overlay!.body) != nil)
        precondition(findButton("顺手给 MacGPS 点 Star", inside: app.overlay!.body) != nil)
        click("复制仓库链接")
        precondition(board.string(forType: .string) == "https://github.com/yushu-ing/MacOverseas")
        precondition(findButton("已复制链接", inside: app.overlay!.body) != nil)
        click("关闭")
        precondition(app.overlay == nil && findButton("鼓励作者", inside: rootView)!.isEnabled)

        // Verify topbar non-overlapping pill geometry and "问题反馈" modal (GitHub Issue -> QQ Channel QR -> WeChat MP QR -> X DM)
        precondition(LocalSystemInspector.projectNewIssueURL == "https://github.com/yushu-ing/MacOverseas/issues/new")
        precondition(LocalSystemInspector.feedbackQQChannelID == "XiaoyuBoi001")
        precondition(LocalSystemInspector.feedbackXProfileURL == "https://x.com/xiaoyuboi")
        let feedbackPill = findButton("问题反馈", inside: rootView)!
        let topPills = [
            findButton("MacGPS 定位", inside: rootView)!,
            findButton("纯净度 72 · 较纯净", inside: rootView)!,
            feedbackPill,
            findButton("鼓励作者", inside: rootView)!,
            findButton("关于作者", inside: rootView)!,
            findButton("更多", inside: rootView)!,
        ]
        precondition(findButton("中文", inside: rootView) == nil, "standalone language pill moved into More menu to keep topbar compact")
        precondition(topPills[0].frame.minX >= 84, "topbar must leave clearance for macOS traffic lights")
        for i in 0..<(topPills.count - 1) {
            precondition(topPills[i].frame.maxX + 4 <= topPills[i + 1].frame.minX, "topbar pills must not overlap")
        }
        precondition(topPills.last!.frame.maxX <= rootView.bounds.width - 10)
        for pill in topPills.dropLast() {
            let font = pill.font ?? NSFont.systemFont(ofSize: 12, weight: .medium)
            let textW = ceil((pill.title as NSString).size(withAttributes: [.font: font]).width)
            // macOS 26 renders exclamationmark.bubble at 19 pt, wider than on macOS 27.
            let iconWidth = max(pill.image?.size.width ?? 0, pill === feedbackPill ? 19 : 0)
            let availW = pill.bounds.width - 20 - iconWidth - 5
            precondition(textW <= availW, "Chinese topbar pill truncated: '\(pill.title)' needs \(textW)px > \(availW)px (w=\(pill.bounds.width))")
        }
        for worstZhLabel in ["纯净度 100 · 极纯净", "纯净度 25 · 风险高", "纯净度 25 · 高风险", "网络体检中…", "网络未检测"] {
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let textW = ceil((worstZhLabel as NSString).size(withAttributes: [.font: font]).width)
            let availW = topPills[1].bounds.width - 20 - (topPills[1].image?.size.width ?? 0) - 5
            precondition(textW <= availW, "Chinese cleanliness pill label truncated: '\(worstZhLabel)' needs \(textW)px > \(availW)px (w=\(topPills[1].bounds.width))")
        }

        // Homepage 关于作者 pill opens the 616x372 About & Studio modal directly in 1 click
        click("关于作者")
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 616 && app.overlay!.body.frame.height == 372, "Homepage 关于作者 pill must open 616x372 About modal directly")
        click("关闭")
        precondition(app.overlay == nil && findButton("关于作者", inside: rootView)!.isEnabled)

        click("问题反馈")
        precondition(app.overlay != nil)
        precondition(findButton("前往 GitHub 提交 Issue", inside: app.overlay!.body) != nil)
        precondition(findButton("复制脱敏体检报告", inside: app.overlay!.body) != nil)
        precondition(findButton("复制频道号", inside: app.overlay!.body) != nil)
        precondition(findButton("放大二维码", inside: app.overlay!.body) != nil)
        precondition(findButton("打开 X 私信", inside: app.overlay!.body) != nil)
        click("复制脱敏体检报告")
        let copiedFeedbackReport = board.string(forType: .string) ?? ""
        precondition(copiedFeedbackReport.contains("Mac解锁助手") && !copiedFeedbackReport.contains("45.78.76.111"))
        precondition(findButton("已复制脱敏报告", inside: app.overlay!.body) != nil)
        click("复制频道号")
        precondition(board.string(forType: .string) == "XiaoyuBoi001")
        precondition(findButton("已复制频道号", inside: app.overlay!.body) != nil)
        click("复制链接")
        precondition(board.string(forType: .string) == "https://x.com/xiaoyuboi")
        click("放大 QQ 频道二维码")
        precondition(findButton("返回问题反馈", inside: app.overlay!.body) != nil)
        precondition(findButton("复制频道号", inside: app.overlay!.body) != nil)
        click("返回问题反馈")
        precondition(findButton("前往 GitHub 提交 Issue", inside: app.overlay!.body) != nil)
        click("放大二维码")
        precondition(findButton("返回问题反馈", inside: app.overlay!.body) != nil)
        click("返回问题反馈")
        click("关闭")
        precondition(app.overlay == nil && findButton("问题反馈", inside: rootView)!.isEnabled)

        // Verify More-menu language switcher (4 items: Follow System / zh-Hans / ja / en), zero topbar overlap / text clipping, Japanese & English modals, and full restoration to Chinese
        precondition(app.buildLanguageMenu().items.count == 4, "More menu language submenu must expose Follow System / zh-Hans / ja / en")
        app.setLanguagePreference(.ja)
        rootView.layoutSubtreeIfNeeded()
        precondition(AppLanguageManager.current == .ja && app.window.title == "MacOverseas", "Switching to Japanese via More menu updates window title")

        let jaTopPills: [NSButton] = [
            findButton("MacGPS 位置", inside: rootView)!,
            findButton("清浄度 72 · 良好", inside: rootView)!,
            findButton("お問合せ", inside: rootView)!,
            findButton("Starで応援", inside: rootView)!,
            findButton("作者紹介", inside: rootView)!,
            findButton("その他", inside: rootView)!,
        ]
        precondition(findButton("日本語", inside: rootView) == nil, "standalone Japanese language pill moved into More menu")
        precondition(jaTopPills[0].frame.minX >= 84, "Japanese topbar must leave clearance for traffic lights")
        for i in 0..<(jaTopPills.count - 1) {
            precondition(jaTopPills[i].frame.maxX + 4 <= jaTopPills[i + 1].frame.minX, "Japanese topbar pills must not overlap")
        }
        precondition(jaTopPills.last!.frame.maxX <= rootView.bounds.width - 10)
        // Verify zero text truncation on all Japanese topbar pills (including worst-case 100 score)
        for pill in jaTopPills.dropLast() {
            let font = pill.font ?? NSFont.systemFont(ofSize: 12, weight: .medium)
            let textW = ceil((pill.title as NSString).size(withAttributes: [.font: font]).width)
            let availW = pill.bounds.width - 20 - (pill.image?.size.width ?? 0) - 5
            precondition(textW <= availW, "Japanese topbar pill truncated: '\(pill.title)' needs \(textW)px > \(availW)px (w=\(pill.bounds.width))")
        }
        for worstLabel in ["清浄度 100 · 優秀", "清浄度 25 · 危険", "回線診断中…", "回線未診断"] {
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let textW = ceil((worstLabel as NSString).size(withAttributes: [.font: font]).width)
            let availW = jaTopPills[1].bounds.width - 20 - (jaTopPills[1].image?.size.width ?? 0) - 5
            precondition(textW <= availW, "Japanese cleanliness pill label truncated: '\(worstLabel)' needs \(textW)px > \(availW)px (w=\(jaTopPills[1].bounds.width))")
        }
        for tileID in LaunchpadTileID.allCases {
            let w = ceil((tileID.tileCaption as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width)
            precondition(w <= 136, "Japanese tile caption truncated: '\(tileID.tileCaption)' width=\(w)")
        }

        // Open Japanese modals and verify buttons & copy actions work cleanly
        click("清浄度 72 · 良好")
        precondition(app.overlay != nil)
        precondition(findButton("再計測・診断", inside: app.overlay!.body) != nil)
        precondition(findButton("レポートコピー", inside: app.overlay!.body) != nil)
        precondition(findButton("AI に最適化を依頼", inside: app.overlay!.body) != nil)
        click("閉じる")
        precondition(app.overlay == nil)

        click("お問合せ")
        precondition(app.overlay != nil)
        precondition(findButton("GitHub で Issue を投稿", inside: app.overlay!.body) != nil)
        precondition(findButton("匿名化レポートをコピー", inside: app.overlay!.body) != nil)
        let jaXBtn = findButton("X で DM", inside: app.overlay!.body)!
        let jaQQBtn = findButton("ID をコピー", inside: app.overlay!.body)!
        precondition(
            jaXBtn.convert(jaXBtn.bounds, to: app.overlay!.body).minY < jaQQBtn.convert(jaQQBtn.bounds, to: app.overlay!.body).minY,
            "Japanese feedback modal must promote X DM above QQ/WeChat cards"
        )
        precondition(findButton("QR を拡大", inside: app.overlay!.body) != nil)
        click("閉じる")
        precondition(app.overlay == nil)

        // Verify Japanese web AI order prioritizes global platforms (ChatGPT / Claude / Gemini)
        precondition(
            Array(AIAssistantCatalog.webTargets.prefix(3).map(\.id)) == [.chatgptWeb, .claudeWeb, .geminiWeb],
            "Japanese web AI list must prioritize ChatGPT, Claude, and Gemini"
        )

        // Verify zero-sudo locale restore button surfaces in Recovery modal when AppleLocale backup exists
        prefs.set("ja_JP", forKey: "originalAppleLocaleBackup")
        click("安全な復元")
        rootView.layoutSubtreeIfNeeded()
        precondition(findButton("システム地域のみ復元（パスワード不要）", inside: app.overlay!.body) != nil, "Recovery modal exposes zero-sudo region restore when backed up")
        click("閉じる")
        prefs.removeObject(forKey: "originalAppleLocaleBackup")
        precondition(app.overlay == nil)

        app.apply(snapshot: snap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        click("AI におまかせ")
        precondition(findButton("全文表示 / コピー", inside: app.overlay!.body) != nil)
        precondition(findButton("他の AI ▾", inside: app.overlay!.body) != nil)
        click("閉じる")
        precondition(app.overlay == nil)

        // 1-click topbar "日本語" toggle to English and verify full English layout, zero truncation/overlap, modals & web AI order
        app.apply(snapshot: readySnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        app.setLanguagePreference(.en)
        rootView.layoutSubtreeIfNeeded()
        precondition(AppLanguageManager.current == .en && app.window.title == "MacOverseas", "Switching to English via More menu updates window title")

        let enTopPills: [NSButton] = [
            findButton("MacGPS", inside: rootView)!,
            findButton("Purity 72 · Good", inside: rootView)!,
            findButton("Support", inside: rootView)!,
            findButton("Star Repo", inside: rootView)!,
            findButton("About", inside: rootView)!,
            findButton("More", inside: rootView)!,
        ]
        precondition(findButton("EN", inside: rootView) == nil, "standalone English language pill moved into More menu")
        precondition(enTopPills[0].frame.minX >= 84, "English topbar must leave clearance for traffic lights")
        for i in 0..<(enTopPills.count - 1) {
            precondition(enTopPills[i].frame.maxX + 4 <= enTopPills[i + 1].frame.minX, "English topbar pills must not overlap")
        }
        precondition(enTopPills.last!.frame.maxX <= rootView.bounds.width - 10)
        for pill in enTopPills.dropLast() {
            let font = pill.font ?? NSFont.systemFont(ofSize: 12, weight: .medium)
            let textW = ceil((pill.title as NSString).size(withAttributes: [.font: font]).width)
            let availW = pill.bounds.width - 20 - (pill.image?.size.width ?? 0) - 5
            precondition(textW <= availW, "English topbar pill truncated: '\(pill.title)' needs \(textW)px > \(availW)px (w=\(pill.bounds.width))")
        }
        for worstEnLabel in ["Purity 100 · Good", "Purity 100 · Pure", "Purity 25 · Risk", "Checking Net…", "Net Unchecked"] {
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let textW = ceil((worstEnLabel as NSString).size(withAttributes: [.font: font]).width)
            let availW = enTopPills[1].bounds.width - 20 - (enTopPills[1].image?.size.width ?? 0) - 5
            precondition(textW <= availW, "English cleanliness pill label truncated: '\(worstEnLabel)' needs \(textW)px > \(availW)px (w=\(enTopPills[1].bounds.width))")
        }
        for worstEnLabel in ["Purity 100 · Pure", "Purity 25 · Risk", "Checking Net…", "Not Checked"] {
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let textW = ceil((worstEnLabel as NSString).size(withAttributes: [.font: font]).width)
            let availW = enTopPills[1].bounds.width - 20 - (enTopPills[1].image?.size.width ?? 0) - 5
            precondition(textW <= availW + 1, "English cleanliness pill label truncated: '\(worstEnLabel)' needs \(textW)px > \(availW)px")
        }
        for tileID in LaunchpadTileID.allCases {
            let w = ceil((tileID.tileCaption as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width)
            precondition(w <= 136, "English tile caption truncated: '\(tileID.tileCaption)' width=\(w)")
        }
        precondition(tiles[2].tileID.tileCaption == "Any AI for Siri", "English tile #3 caption must be 'Any AI for Siri'")

        click("Purity 72 · Good")
        precondition(app.overlay != nil)
        precondition(findButton("Recheck", inside: app.overlay!.body) != nil)
        precondition(findButton("Copy Report", inside: app.overlay!.body) != nil)
        precondition(findButton("Fix with AI", inside: app.overlay!.body) != nil)
        click("Close")
        precondition(app.overlay == nil)

        click("Support")
        precondition(app.overlay != nil)
        precondition(findButton("Open GitHub Issue", inside: app.overlay!.body) != nil)
        let enXBtn = findButton("DM on X", inside: app.overlay!.body)!
        let enQQBtn = findButton("Copy ID", inside: app.overlay!.body)!
        precondition(
            enXBtn.convert(enXBtn.bounds, to: app.overlay!.body).minY < enQQBtn.convert(enQQBtn.bounds, to: app.overlay!.body).minY,
            "English feedback modal must promote X DM above QQ/WeChat cards"
        )
        precondition(findButton("Zoom QR", inside: app.overlay!.body) != nil)
        click("Close")
        precondition(app.overlay == nil)

        precondition(
            Array(AIAssistantCatalog.webTargets.prefix(3).map(\.id)) == [.chatgptWeb, .claudeWeb, .geminiWeb],
            "English web AI list must prioritize ChatGPT, Claude, and Gemini"
        )

        prefs.set("en_US", forKey: "originalAppleLocaleBackup")
        click("Restore")
        rootView.layoutSubtreeIfNeeded()
        precondition(findButton("Restore System Region (No Password)", inside: app.overlay!.body) != nil, "English Recovery modal exposes zero-sudo region restore when backed up")
        click("Close")
        prefs.removeObject(forKey: "originalAppleLocaleBackup")

        app.apply(snapshot: snap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        click("Fix with AI")
        precondition(findButton("View / Copy", inside: app.overlay!.body) != nil)
        precondition(findButton("More AI ▾", inside: app.overlay!.body) != nil)
        click("Close")
        precondition(app.overlay == nil)

        // Switch back to Chinese and verify full restoration
        app.setLanguagePreference(.zhHans)
        rootView.layoutSubtreeIfNeeded()
        precondition(AppLanguageManager.current == .zhHans && app.window.title == "Mac解锁助手")
        precondition(findButton("MacGPS 定位", inside: rootView) != nil && findButton("问题反馈", inside: rootView) != nil)

        // Verify star pill always displays "鼓励作者" / "Starで応援" / "Star Repo" even after user has starred
        prefs.set(true, forKey: "hasStarredAuthorV11")
        app.setLanguagePreference(.ja)
        rootView.layoutSubtreeIfNeeded()
        precondition(findButton("Starで応援", inside: rootView) != nil && findButton("応援に感謝", inside: rootView) == nil, "Japanese star pill must keep 'Starで応援' after starring")
        app.setLanguagePreference(.en)
        rootView.layoutSubtreeIfNeeded()
        precondition(findButton("Star Repo", inside: rootView) != nil, "English star pill must keep 'Star Repo' after starring")
        app.setLanguagePreference(.zhHans)
        rootView.layoutSubtreeIfNeeded()
        precondition(findButton("鼓励作者", inside: rootView) != nil && findButton("感谢鼓励", inside: rootView) == nil, "Chinese star pill must keep '鼓励作者' after starring")
        prefs.removeObject(forKey: "hasStarredAuthorV11")

        // Verify macOS 15+ kext privacy approval copy stays single-paragraph & concise (zh-Hans + ja + en)
        func assertCompactNotice(_ text: String, label: String) {
            precondition(!text.contains("\n"), "\(label) must remain a single concise paragraph")
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = .systemFont(ofSize: 12.5, weight: .regular)
            let h = ceil(field.sizeThatFits(NSSize(width: 362, height: 220)).height)
            precondition(h <= 80, "\(label) should stay compact (measured \(h)px): \(text)")
        }
        AppLanguageManager.withLanguage(.zhHans) {
            let detailZh = AppDelegate.privacyApprovalNoticeDetails()
            precondition(detailZh.contains("允许") && detailZh.contains("详细信息") && detailZh.contains("⌘Q"), "zh privacy approval guidance must cover Allow / Details & ⌘Q restart concisely")
            assertCompactNotice(detailZh, label: "zh privacy approval notice")
        }
        AppLanguageManager.withLanguage(.ja) {
            let detailJa = AppDelegate.privacyApprovalNoticeDetails()
            precondition(detailJa.contains("許可") && detailJa.contains("詳細") && detailJa.contains("⌘Q"), "ja privacy approval guidance must cover Allow / Details & ⌘Q restart concisely")
            assertCompactNotice(detailJa, label: "ja privacy approval notice")
        }
        AppLanguageManager.withLanguage(.en) {
            let detailEn = AppDelegate.privacyApprovalNoticeDetails()
            precondition(detailEn.contains("Allow") && detailEn.contains("Details") && detailEn.contains("⌘Q"), "en privacy approval guidance must cover Allow / Details & ⌘Q restart concisely")
            assertCompactNotice(detailEn, label: "en privacy approval notice")
        }

        // Verify macOS 27.3 Qwen -> ChatGPT routing across all hardware/account/cache sub-cases (zh-Hans + ja)
        let bembidionCN = EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_BEMBIDION",
            answer: 4,
            status: ["OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": 2, "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 3, "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 3],
            eligibleSiriLanguage: nil,
            linwoodAvailability: nil
        )
        let bembidionRoW = EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_BEMBIDION",
            answer: 2,
            status: ["OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": 2, "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 3, "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 2],
            eligibleSiriLanguage: nil,
            linwoodAvailability: nil
        )
        let gm273 = EligibilityDomainInfo(
            domain: "OS_ELIGIBILITY_DOMAIN_GREYMATTER",
            answer: 4,
            status: ["OS_ELIGIBILITY_INPUT_DEVICE_CLASS": 3, "OS_ELIGIBILITY_INPUT_DEVICE_LANGUAGE": 3, "OS_ELIGIBILITY_INPUT_SIRI_LANGUAGE": 3],
            eligibleSiriLanguage: "en-US",
            linwoodAvailability: nil
        )
        // (a) CH/A + SIP enabled -> gpt.step0 routes to builtInRecoveryGuide
        let qwenCHLocked = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            kextDisabled: false,
            eligibility: EligibilitySnapshot(
                greymatter: gm273, americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
                bembidion: bembidionCN, aiLabeling: nil, gmsOptedInRegion: "CN",
                countryLocationCodes: ["CN"], countryLocationSetter: "countryd(1)",
                iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
                deviceLocaleInput: "US", linwoodAvailabilityInput: nil
            )
        )
        let qwenCHLockedState = LaunchpadState(snapshot: qwenCHLocked, manualConfirmed: ["gpt.step2"])
        let qwenCHLockedStep = qwenCHLockedState.remainingSteps(for: .chatgptExtension).first!
        precondition(qwenCHLockedStep.id == "gpt.step0" && qwenCHLockedState.nextAction(for: qwenCHLockedStep).destination == .builtInRecoveryGuide, "CH/A locked SIP Qwen Mac must route gpt.step0 to Recovery Guide")

        // (b) CH/A + SIP kext disabled -> gpt.step0 routes to builtInRegionSpoofInstall
        let qwenCHReady = makeSnapshot(region: .chinaMainland(code: "CH/A"), kextDisabled: true, eligibility: qwenCHLocked.eligibility)
        let qwenCHReadyState = LaunchpadState(snapshot: qwenCHReady, manualConfirmed: ["gpt.step2"])
        precondition(qwenCHReadyState.nextAction(for: qwenCHReadyState.remainingSteps(for: .chatgptExtension).first!).destination == .builtInRegionSpoofInstall, "CH/A kext-enabled Qwen Mac must route gpt.step0 to 1-click RegionSpoof install")

        // (c) Spoofed LL/A + stale BEMBIDION=4 -> gpt.step0 routes to builtInRegionSpoofRefresh
        let qwenSpoofedStale = makeSnapshot(
            region: .spoofedByKext(code: "LL/A"),
            kextDisabled: true,
            hasSpoofKext: true,
            eligibility: EligibilitySnapshot(
                greymatter: gm273, americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
                bembidion: EligibilityDomainInfo(domain: "OS_ELIGIBILITY_DOMAIN_BEMBIDION", answer: 4, status: ["OS_ELIGIBILITY_INPUT_COUNTRY_BILLING": 2, "OS_ELIGIBILITY_INPUT_COUNTRY_LOCATION": 3, "OS_ELIGIBILITY_INPUT_DEVICE_REGION_CODE": 2], eligibleSiriLanguage: nil, linwoodAvailability: nil),
                aiLabeling: nil, gmsOptedInRegion: "CN",
                countryLocationCodes: ["CN"], countryLocationSetter: "countryd(1)",
                iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
                deviceLocaleInput: "US", linwoodAvailabilityInput: nil
            )
        )
        let qwenSpoofedState = LaunchpadState(snapshot: qwenSpoofedStale, manualConfirmed: ["gpt.step2"])
        precondition(qwenSpoofedState.nextAction(for: qwenSpoofedState.remainingSteps(for: .chatgptExtension).first!).destination == .builtInRegionSpoofRefresh, "spoofed LL/A Mac with stale BEMBIDION=4 must route gpt.step0 to 1-click AI eligibility refresh")

        // (d) Overseas LL/A with CN App Store + CN countryd -> routes to AppleID settings (zero SIP/kext!)
        let qwenOverseasCN = makeSnapshot(
            region: .nativeOverseas(code: "LL/A"),
            countrydCombined: ["CN"],
            eligibility: EligibilitySnapshot(
                greymatter: gm273, americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
                bembidion: bembidionCN, aiLabeling: nil, gmsOptedInRegion: "CN",
                countryLocationCodes: ["CN"], countryLocationSetter: "countryd(1)",
                iCloudCountryCode: "CN", appStoreCountryCode: "CN", billingCountryCode: "CN",
                deviceLocaleInput: "CN", linwoodAvailabilityInput: nil
            )
        )
        let qwenOverseasState = LaunchpadState(snapshot: qwenOverseasCN, manualConfirmed: ["gpt.step2"])
        let qwenOverseasAct = qwenOverseasState.nextAction(for: qwenOverseasState.remainingSteps(for: .chatgptExtension).first!)
        precondition(qwenOverseasAct.destination == .settings(url: "x-apple.systempreferences:com.apple.systempreferences.AppleIDSettings"), "overseas Mac on Qwen track due to CN billing must route to AppleID settings without SIP")

        // (e) Stale gmsOptedInRegion=CN after BEMBIDION already flipped to 2 -> routes to Siri settings with zero-sudo refreshPCC enabled
        let qwenStaleGms = makeSnapshot(
            region: .spoofedByKext(code: "LL/A"),
            kextDisabled: true,
            hasSpoofKext: true,
            eligibility: EligibilitySnapshot(
                greymatter: gm273, americium: nil, foundationModels: nil, siriWithAppIntents: nil, personalQA: nil,
                bembidion: bembidionRoW, aiLabeling: nil, gmsOptedInRegion: "CN",
                countryLocationCodes: ["US"], countryLocationSetter: "countryd(1)",
                iCloudCountryCode: "US", appStoreCountryCode: "US", billingCountryCode: "US",
                deviceLocaleInput: "US", linwoodAvailabilityInput: nil
            )
        )
        let qwenStaleGmsState = LaunchpadState(snapshot: qwenStaleGms, manualConfirmed: ["gpt.step2"])
        let qwenStaleGmsAct = qwenStaleGmsState.nextAction(for: qwenStaleGmsState.remainingSteps(for: .chatgptExtension).first!)
        precondition(qwenStaleGmsAct.canRefreshPCC && qwenStaleGmsAct.destination == .settings(url: "x-apple.systempreferences:com.apple.Siri-Settings.extension"), "stale CN gms cache after BEMBIDION=2 must offer zero-sudo daemon refresh")
        AppLanguageManager.withLanguage(.ja) {
            let jaState = LaunchpadState(snapshot: qwenSpoofedStale, manualConfirmed: ["gpt.step2"])
            let jaStep = jaState.remainingSteps(for: .chatgptExtension).first!
            let jaAct = jaState.nextAction(for: jaStep)
            precondition(jaStep.title.contains("Qwen") && jaStep.title.contains("ChatGPT") && jaAct.summary.contains("ChatGPT"), "Japanese Qwen -> ChatGPT step & next action must be localized")
        }

        // A prior save, malformed status, or cancelled approval must leave the legacy file intact.
        let legacyFile = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: legacyFile) }
        let marker = Data(UUID().uuidString.utf8)
        try marker.write(to: legacyFile, options: .withoutOverwriting)
        let saveID = UUID()
        var receipt = QwenBridgePublicStatus.notInstalled
        receipt.lastSaveID = UUID()
        for data in [Data(), try JSONEncoder().encode(receipt)] {
            let cleared = try BuiltInQwenBridgeRunner.removeLegacyCache(at: legacyFile, afterSaving: saveID, receipt: data)
            precondition(!cleared)
            let retained = try Data(contentsOf: legacyFile)
            precondition(retained == marker)
        }
        receipt.lastSaveID = saveID
        let confirmed = try BuiltInQwenBridgeRunner.removeLegacyCache(at: legacyFile, afterSaving: saveID, receipt: JSONEncoder().encode(receipt))
        precondition(confirmed)
        precondition(!FileManager.default.fileExists(atPath: legacyFile.path))

        // Verify built-in zero-SIP QwenBridge runner parser, evaluator status, modal & recovery integration (zh-Hans + ja)
        if case .installed(let msg) = BuiltInQwenBridgeRunner.parseOutput(command: "install", exitCode: 0, rawOutput: "installed|pid:1234|model:gpt-5.4"),
           msg.contains("gpt-5.4") {} else {
            fatalError("expected installed outcome from BuiltInQwenBridgeRunner")
        }
        if case .updated(let msg) = BuiltInQwenBridgeRunner.parseOutput(command: "update-config", exitCode: 0, rawOutput: "updated|pid:1234|model:claude-sonnet-4-6"),
           msg.contains("claude-sonnet-4-6") {} else {
            fatalError("expected updated outcome from BuiltInQwenBridgeRunner")
        }
        if case .uninstalled(let msg) = BuiltInQwenBridgeRunner.parseOutput(command: "uninstall", exitCode: 0, rawOutput: "uninstalled"),
           msg.contains("hosts") {} else {
            fatalError("expected uninstalled outcome from BuiltInQwenBridgeRunner")
        }
        precondition(BuiltInQwenBridgeRunner.parseOutput(command: "install", exitCode: 1, rawOutput: "User canceled. (-128)") == .cancelled)
        if case .failed(let err) = BuiltInQwenBridgeRunner.parseOutput(command: "install", exitCode: 1, rawOutput: "error:本机 443 端口已被占用"),
           err.contains("443") {} else {
            fatalError("expected failed outcome stripping error: prefix")
        }
        if case .portConflict(let detail, let copyCmd) = BuiltInQwenBridgeRunner.parseOutput(
            command: "install",
            exitCode: 1,
            rawOutput: "error:port443_conflict|kind:tailscale|name:Tailscale|pid:815|本机 443 端口已被 Tailscale（PID 815）占用"
        ), detail.contains("Tailscale"), detail.contains("815"), detail.contains("tailscale serve reset"),
           let copyCmd, copyCmd.contains("serve reset") {} else {
            fatalError("expected structured Tailscale portConflict outcome with release command")
        }
        if case .portConflict(let detail, let copyCmd) = BuiltInQwenBridgeRunner.parseOutput(
            command: "install",
            exitCode: 1,
            rawOutput: "error:port443_conflict|kind:generic|name:Nginx|pid:2048|本机 443 端口已被 Nginx（PID 2048）占用"
        ), detail.contains("Nginx"), detail.contains("2048"), copyCmd == nil {} else {
            fatalError("expected structured generic portConflict outcome without release command")
        }

        // Verify port-443 conflict modal UX (copy release command updates button + writes isolated pasteboard; generic has 1 button)
        app.presentQwenBridgeOutcome(
            .portConflict(
                detail: "本机 443 端口已被 Tailscale（PID 815）占用，可在终端运行 tailscale serve reset 释放后再试。",
                copyCommand: "tailscale serve reset"
            ),
            isUpdate: false
        )
        precondition(app.overlay != nil, "portConflict notice modal should open")
        let copyReleaseBtn = findButton("复制释放命令", inside: app.overlay!.body)
        precondition(copyReleaseBtn != nil, "Tailscale portConflict modal must expose copy release command button")
        copyReleaseBtn!.performClick(nil)
        precondition(board.string(forType: .string) == "tailscale serve reset", "clicking copy release command must copy command to pasteboard")
        precondition(copyReleaseBtn!.title == "已复制命令", "copy release command button should update title in-place")
        click("好的")

        app.presentQwenBridgeOutcome(
            .portConflict(detail: "本机 443 端口已被 Nginx（PID 2048）占用，请先停止该服务后再试。", copyCommand: nil),
            isUpdate: false
        )
        precondition(app.overlay != nil && findButton("复制释放命令", inside: app.overlay!.body) == nil, "generic portConflict modal must not show copy command button")
        click("好的")

        // Intel CH/A Mac on macOS 27.3 must NOT expose QwenBridge UI (Apple Intelligence is Apple Silicon only)
        let intel273CH = makeSnapshot(region: .chinaMainland(code: "CH/A"), isArm64: false, eligibility: qwenCHLocked.eligibility)
        precondition(!intel273CH.isEligibleForQwenBridgeUI, "Intel Mac must never expose QwenBridge UI")

        // CH/A 27.3 Qwen-track Mac without bridge: dedicated QwenBridge 27.3+ tile shows 免 SIP 可用 AND ChatGPT modal elevates it to #1 primary choice tile
        precondition(qwenCHLocked.isEligibleForQwenBridgeUI, "27.3 CH/A Qwen-track Apple Silicon Mac must expose QwenBridge UI")
        app.apply(snapshot: qwenCHLocked, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeReady, "27.3 CH/A Mac without bridge must show 免 SIP 可用 on QwenBridge 27.3+ tile")
        // Verify zero overlap and zero truncation across heading + header buttons in Chinese
        let headingLabel = grid.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "你要解锁什么？" }!
        let zhHeadingW = ceil((headingLabel.stringValue as NSString).size(withAttributes: [.font: headingLabel.font!]).width)
        precondition(zhHeadingW <= headingLabel.frame.width, "zh heading truncated: \(zhHeadingW) > \(headingLabel.frame.width)")
        precondition(headingLabel.frame.maxX + 8 <= recoveryBtn.frame.minX, "zh heading overlaps recovery button")
        precondition(recoveryBtn.frame.maxX + 4 <= batch.frame.minX && batch.frame.maxX == 672, "zh header buttons misaligned")
        for hdrBtn in [recoveryBtn, batch] {
            let font = hdrBtn.font ?? NSFont.systemFont(ofSize: 12.5, weight: .medium)
            let textW = ceil((hdrBtn.title as NSString).size(withAttributes: [.font: font]).width)
            let availW = hdrBtn.bounds.width - 20 - (hdrBtn.image?.size.width ?? 0) - 5
            precondition(textW <= availW + 1, "zh header button truncated: '\(hdrBtn.title)' needs \(textW)px > \(availW)px")
        }

        // Verify "路线怎么选？" lightweight pill is shown ONLY on uncommitted 27.3 CH/A Mac, with zero overlap & zero truncation
        precondition(app.state?.shouldOfferAIRouteGuide == true, "uncommitted 27.3 CH/A Mac must enable shouldOfferAIRouteGuide")
        precondition(tiles[0].status == .overseasRemaining(1) && tiles[0].status?.label == "海外差 1 步", "uncommitted 27.3 CH/A Apple Intelligence tile must show 海外差 N 步 to distinguish from Zero-SIP bridge")
        let uncommittedBatchPrompt = app.state!.buildAIHandoff(for: nil) ?? ""
        precondition(uncommittedBatchPrompt.contains("动手前先二选一确认") && uncommittedBatchPrompt.contains("免 SIP 千问桥接"), "batch AI handoff on uncommitted 27.3 CH/A must instruct AI to confirm Zero-SIP bridge before Recovery Mode")
        let uncommittedCompactPrompt = app.state!.buildCompactAIHandoff(for: nil)
        precondition(uncommittedCompactPrompt.contains("免 SIP 桥接") && uncommittedCompactPrompt.contains("切勿带我关 SIP"), "compact AI handoff on uncommitted 27.3 CH/A must warn AI not to disable SIP for Qwen Bridge")
        let uncommittedSinglePrompt = CompanionPromptGenerator.aiDoItAllPrompt(snapshot: qwenCHLocked, focusScenario: .appleIntelligence, appVersion: "test")
        precondition(uncommittedSinglePrompt.contains("27.3+ 国行动手前先问清楚") && uncommittedSinglePrompt.contains("Siri 使用任何模型"), "single AI handoff on uncommitted 27.3 CH/A must warn AI not to blindly push Recovery Mode")
        for lang in [AppLanguage.zhHans, AppLanguage.ja, AppLanguage.en] {
            AppLanguageManager.withLanguage(lang) {
                let sFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
                for st in [LaunchTileStatus.overseasRemaining(4), LaunchTileStatus.bridgeCovered] {
                    let tw = ceil((st.label as NSString).size(withAttributes: [.font: sFont]).width)
                    precondition(tw + 14 <= 148, "tile status label truncated in \(lang): '\(st.label)' \(tw + 14)px > 148px")
                }
            }
        }
        let routeGuideBtn = findButton("路线怎么选？", inside: grid)
        precondition(routeGuideBtn != nil && !routeGuideBtn!.isHidden && routeGuideBtn!.isEnabled, "27.3 CH/A uncommitted Mac must show 路线怎么选？ header pill")
        precondition(routeGuideBtn!.frame.maxX <= recoveryBtn.frame.minX - 6, "路线怎么选？ pill must not crowd recovery button")
        do {
            let gf = routeGuideBtn!.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
            let gtw = ceil((routeGuideBtn!.title as NSString).size(withAttributes: [.font: gf]).width)
            let gAvail = routeGuideBtn!.bounds.width - 20 - (routeGuideBtn!.image?.size.width ?? 0) - 5
            precondition(gtw <= gAvail + 1, "路线怎么选？ pill text truncated: \(gtw)px > \(gAvail)px")
        }

        // First Apple Intelligence click on uncommitted exact 27.3 CH/A opens the 568x364 OS version selector highlighting macOS 27.3,
        // and selecting macOS 27.3 flows cleanly into the 544x326 two-route guide modal; dismissing without choosing a route must NOT mark it seen.
        let qwenVersionCards = app.state!.appleIntelligenceVersionCards()
        precondition(qwenVersionCards.count == 2 && qwenVersionCards[0].isCurrentMac && !qwenVersionCards[1].isCurrentMac, "exact 27.3 CH/A Mac must highlight macOS 27.3 card as current Mac")
        precondition(qwenVersionCards[0].badgeText == "当前本机 · macOS 27.3", "exact 27.3 Qwen-track card must show consistent macOS 27.3 current-Mac badge")

        tiles[0].performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 568 && app.overlay!.body.frame.height == 364, "First Apple Intelligence click on 27.3 CH/A must open 568x364 OS version selector first")
        // Choosing Non-27.3 on an exact 27.3 CH/A Mac shows a clear mismatch notice with both 27.3 continuation & direct overseas unlock
        click("选择非 27.3 版本")
        precondition(findButton("按 27.3 继续", inside: app.overlay!.body) != nil && findButton("仍走海外版解锁", inside: app.overlay!.body) != nil, "Choosing Non-27.3 on 27.3 CH/A must offer 27.3 continuation and direct overseas escape")
        click("按 27.3 继续")
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 544 && app.overlay!.body.frame.height == 326, "Continuing 27.3 on uncommitted CH/A must open 544x326 two-route guide modal")
        click("关闭")

        // Verify clicking macOS 27.3 directly from version selector also opens 544x326 two-route guide when not yet chosen
        tiles[0].performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 568 && app.overlay!.body.frame.height == 364)
        click("选择 macOS 27.3")
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 544 && app.overlay!.body.frame.height == 326, "Selecting macOS 27.3 on uncommitted 27.3 CH/A must transition to 544x326 two-route guide modal")
        click("关闭")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 544 && app.overlay!.body.frame.height == 326, "Dismissing route guide without picking must keep showing the guide on next AI tile click")
        let pickNoSIPBtn = findButton("选免 SIP 路线", inside: app.overlay!.body)
        let pickOverseasBtn = findButton("选全套海外路线", inside: app.overlay!.body)
        precondition(pickNoSIPBtn != nil && pickOverseasBtn != nil, "Route guide modal must expose both 选免 SIP 路线 and 选全套海外路线 CTAs")
        pickNoSIPBtn!.performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 560 && app.overlay!.body.frame.height == 356, "选免 SIP 路线 must route straight to 560x356 QwenBridge modal")
        click("关闭")

        // Verify trilingual (zh/ja/en) zero-truncation & zero-vertical-overflow on Apple Intelligence version selector & mismatch notices
        func verifyVersionModalLayout(lang: AppLanguage, expect273Plus: Bool, btn273: String, btnPre273: String, closeTitle: String) {
            app.showAppleIntelligenceVersionModal()
            guard let vBody = app.overlay?.body else { fatalError("expected version selector modal in \(lang)") }
            vBody.layoutSubtreeIfNeeded()
            precondition(vBody.frame.width == 568 && vBody.frame.height == 364, "version modal geometry must be 568x364")
            func collectAll<T: NSView>(of type: T.Type, inside root: NSView) -> [T] {
                var out: [T] = []
                if let v = root as? T { out.append(v) }
                for c in root.subviews { out.append(contentsOf: collectAll(of: type, inside: c)) }
                return out
            }
            for tf in collectAll(of: NSTextField.self, inside: vBody) where !tf.isHidden && !tf.stringValue.isEmpty {
                if tf.lineBreakMode == .byTruncatingTail && tf.frame.height <= 20 {
                    let neededW = ceil((tf.stringValue as NSString).size(withAttributes: [.font: tf.font!]).width)
                    precondition(neededW <= tf.frame.width + 2, "version modal single-line label truncated in \(lang): '\(tf.stringValue)' \(neededW)px > \(tf.frame.width)px")
                } else {
                    let neededH = ceil(tf.sizeThatFits(NSSize(width: tf.frame.width, height: 200)).height)
                    precondition(neededH <= tf.frame.height + 2, "version modal wrapping text clipped vertically in \(lang): '\(tf.stringValue)' \(neededH)px > \(tf.frame.height)px")
                }
            }
            for title in [btn273, btnPre273] {
                guard let btn = findButton(title, inside: vBody) else { fatalError("missing version CTA '\(title)' in \(lang)") }
                let font = btn.font ?? NSFont.systemFont(ofSize: 12.5, weight: .semibold)
                let tw = ceil((btn.title as NSString).size(withAttributes: [.font: font]).width)
                let avail = btn.bounds.width - 20 - (btn.image?.size.width ?? 0) - 5
                precondition(tw <= avail + 1, "version modal CTA truncated in \(lang): '\(title)' \(tw)px > \(avail)px")
            }
            // Click the non-matching version card and verify mismatch notice button widths have zero truncation
            let mismatchCTA = expect273Plus ? btnPre273 : btn273
            findButton(mismatchCTA, inside: vBody)!.performClick(nil)
            guard let noticeBody = app.overlay?.body else { fatalError("expected mismatch notice in \(lang)") }
            for btn in collectAll(of: LaunchActionButton.self, inside: noticeBody) where btn.frame.height >= 30 {
                let font = btn.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
                let tw = ceil((btn.title as NSString).size(withAttributes: [.font: font]).width)
                let avail = btn.bounds.width - 20
                precondition(tw <= avail + 1, "version mismatch notice button truncated in \(lang): '\(btn.title)' \(tw)px > \(avail)px")
            }
            click(closeTitle)
        }
        let overseasPendingPre273 = makeSnapshot(region: overseas, countrydCombined: ["CN"])
        let overseasPending273 = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 27.3 (Build 26C62)", regionClass: overseas,
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .clashYAML, detectedProxyAppName: "Clash Verge", detectedProxyAppPath: nil,
            primaryLanguage: "en-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: false, countrydCombined: ["CN"], countrydWiFi: ["CN"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: .empty, probes: makeProbes()
        )
        let snap2731Pending = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            osVersionString: "Version 27.3.1 (Build 26C91)",
            kextDisabled: false,
            eligibility: qwenCHLocked.eligibility
        )
        let cards2731 = LaunchpadState(snapshot: snap2731Pending, manualConfirmed: []).appleIntelligenceVersionCards()
        precondition(!cards2731[0].isCurrentMac && cards2731[1].isCurrentMac && cards2731[1].badgeText == "当前本机 · macOS 27.3.1" && cards2731[1].bullets[1].isCaution, "27.3.1 CH/A version selector must highlight Non-27.3 card with patch version 27.3.1 and mark bridge as blocked")
        precondition(cards2731[1].subtitle.contains("半关 SIP") && cards2731[1].bullets[2].text.contains("半关 SIP"), "27.3.1 CH/A Non-27.3 card must explicitly highlight half-SIP overseas unlock solution")
        precondition(cards2731[1].bullets[1].text.contains("关 SIP 也无效"), "27.3.1 CH/A Non-27.3 card must clarify disabling SIP alone won't fix bridge")
        AppLanguageManager.withLanguage(.en) {
            precondition(LaunchTileStatus.bridgeOSOnly.label == "27.3 Only", "English bridgeOSOnly tile label must be exact '27.3 Only' without stale '+'")
        }
        let state2731Locked = LaunchpadState(snapshot: snap2731Pending, manualConfirmed: [])
        let aiStep2731 = state2731Locked.remainingSteps(for: .appleIntelligence).first!
        let gptStep2731 = state2731Locked.remainingSteps(for: .chatgptExtension).first!
        precondition(state2731Locked.nextAction(for: aiStep2731).summary.contains("--without kext"), "27.3.1 ai.step1 nextAction must explain half-SIP (--without kext) solution")
        precondition(state2731Locked.nextAction(for: gptStep2731).summary.contains("--without kext"), "27.3.1 gpt.step0 nextAction must explain half-SIP (--without kext) solution")
        let snap2731HalfSIPReady = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            osVersionString: "Version 27.3.1 (Build 26C91)",
            kextDisabled: true,
            eligibility: qwenCHLocked.eligibility
        )
        let state2731HalfSIPReady = LaunchpadState(snapshot: snap2731HalfSIPReady, manualConfirmed: [])
        precondition(state2731HalfSIPReady.nextAction(for: state2731HalfSIPReady.remainingSteps(for: .appleIntelligence).first!).summary.contains("半关 SIP 已放行"), "27.3.1 ai.step1 with kextSigningDisabled must acknowledge half-SIP ready")
        precondition(state2731HalfSIPReady.nextAction(for: state2731HalfSIPReady.remainingSteps(for: .chatgptExtension).first!).summary.contains("半关 SIP 已放行"), "27.3.1 gpt.step0 with kextSigningDisabled must acknowledge half-SIP ready")
        // Clicking matching Non-27.3 card on 27.3.1 CH/A jumps straight to the 468pt overseas choice modal
        app.apply(snapshot: snap2731Pending, confirmed: ["gpt.step2"])
        app.showAppleIntelligenceVersionModal()
        click("选择非 27.3 版本")
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 468, "Selecting Non-27.3 on 27.3.1 CH/A must route directly to 468pt overseas unlock modal")
        click("关闭")
        for (testSnap, isExact273) in [(qwenCHLocked, true), (snap2731Pending, false), (chLockedSIP, false), (overseasPending273, true), (overseasPendingPre273, false)] {
            app.apply(snapshot: testSnap, confirmed: ["gpt.step2"])
            for (lang, btn273, btnOther, closeTitle) in [
                (AppLanguage.zhHans, "选择 macOS 27.3", "选择非 27.3 版本", "关闭"),
                (AppLanguage.ja, "macOS 27.3 を選択", "27.3 以外を選択", "閉じる"),
                (AppLanguage.en, "Choose macOS 27.3", "Choose Non-27.3", "Close"),
            ] {
                AppLanguageManager.withLanguage(lang) {
                    verifyVersionModalLayout(lang: lang, expect273Plus: isExact273, btn273: btn273, btnPre273: btnOther, closeTitle: closeTitle)
                }
            }
        }
        // Verify exact macOS 27.3 downloader gating & trilingual zero-truncation/zero-clipping across all notice surfaces
        let pre151CH = makeSnapshot(region: .chinaMainland(code: "CH/A"), osVersionString: "Version 14.8.10 (Build 23J643)", kextDisabled: false)
        let intelPre273CH = makeSnapshot(region: .chinaMainland(code: "CH/A"), isArm64: false, osVersionString: "Version 27.2.1 (Build 26B131)", kextDisabled: false)
        precondition(LaunchpadState(snapshot: chLockedSIP, manualConfirmed: []).canDownloadMacOS273Installer, "27.2.1 CH/A arm64 must allow 27.3 downloader")
        precondition(LaunchpadState(snapshot: pre151CH, manualConfirmed: []).canDownloadMacOS273Installer, "14.8.10 CH/A arm64 must allow 27.3 downloader")
        precondition(!LaunchpadState(snapshot: qwenCHLocked, manualConfirmed: []).canDownloadMacOS273Installer, "exact 27.3 must not offer 27.3 downloader")
        precondition(!LaunchpadState(snapshot: snap2731Pending, manualConfirmed: []).canDownloadMacOS273Installer, "27.3.1+ must never offer 27.3 downloader (no in-place downgrade)")
        precondition(!LaunchpadState(snapshot: overseasPendingPre273, manualConfirmed: []).canDownloadMacOS273Installer, "overseas <27.3 Mac must not offer 27.3 downloader")
        precondition(!LaunchpadState(snapshot: intelPre273CH, manualConfirmed: []).canDownloadMacOS273Installer, "Intel <27.3 Mac must not offer 27.3 downloader")

        func assertNoticeFitsCleanly(_ body: NSView, lang: AppLanguage, label: String) {
            body.layoutSubtreeIfNeeded()
            for tf in collectSubviews(of: NSTextField.self, inside: body) where !tf.isHidden && !tf.stringValue.isEmpty {
                let neededH = ceil(tf.sizeThatFits(NSSize(width: tf.frame.width, height: 240)).height)
                precondition(neededH <= tf.frame.height, "\(label) text clipped vertically in \(lang): \(neededH)px > \(tf.frame.height)px")
            }
            for btn in collectSubviews(of: LaunchActionButton.self, inside: body) where btn.frame.height >= 30 {
                let font = btn.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
                let tw = ceil((btn.title as NSString).size(withAttributes: [.font: font]).width)
                let avail = btn.bounds.width - 20
                precondition(tw <= avail + 1, "\(label) button truncated in \(lang): '\(btn.title)' \(tw)px > \(avail)px")
            }
        }
        for (lang, dlBtn, copyBtn, okBtn, closeTitle) in [
            (AppLanguage.zhHans, "终端下载 27.3", "复制命令", "好的", "关闭"),
            (AppLanguage.ja, "27.3 を端末取得", "コマンドコピー", "OK", "閉じる"),
            (AppLanguage.en, "Download 27.3", "Copy Command", "OK", "Close"),
        ] {
            AppLanguageManager.withLanguage(lang) {
                app.apply(snapshot: chLockedSIP, confirmed: [])
                tiles[2].performClick(nil)
                assertNoticeFitsCleanly(app.overlay!.body, lang: lang, label: "bridgeOSOnly-273-upgrade")
                findButton(dlBtn, inside: app.overlay!.body)!.performClick(nil)
                assertNoticeFitsCleanly(app.overlay!.body, lang: lang, label: "273-download-launched")
                let launchedDetailFields = collectSubviews(of: NSTextField.self, inside: app.overlay!.body).filter { $0.alignment == .center && $0.stringValue.contains("27.3") && $0.frame.height >= 54 }
                precondition(!launchedDetailFields.isEmpty, "273-download-launched must render a centered detail field sized to centered wrap metrics in \(lang)")
                findButton(copyBtn, inside: app.overlay!.body)!.performClick(nil)
                assertNoticeFitsCleanly(app.overlay!.body, lang: lang, label: "273-download-copied")
                findButton(okBtn, inside: app.overlay!.body)!.performClick(nil)

                app.apply(snapshot: pre151CH, confirmed: [])
                tiles[2].performClick(nil)
                assertNoticeFitsCleanly(app.overlay!.body, lang: lang, label: "bridgeOSOnly-pre151")
                precondition(findButton(dlBtn, inside: app.overlay!.body) != nil && findButton(closeTitle, inside: app.overlay!.body) != nil, "macOS 14.8 CH/A bridgeOSOnly must offer 27.3 download + Close (no overseas AI CTA below 15.1) in \(lang)")
                click(closeTitle)

                app.apply(snapshot: intelPre273CH, confirmed: [])
                tiles[2].performClick(nil)
                assertNoticeFitsCleanly(app.overlay!.body, lang: lang, label: "bridgeOSOnly-intel")
                precondition(findButton(dlBtn, inside: app.overlay!.body) == nil, "Intel <27.3 CH/A must not offer 27.3 Terminal download in \(lang)")
                click(closeTitle)
            }
        }
        // Restore uncommitted 27.3 CH/A snapshot for subsequent route-guide assertions
        app.apply(snapshot: qwenCHLocked, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()

        // Second click on tiles[2] opens QwenBridge modal directly without re-showing the one-time route guide
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 560 && app.overlay!.body.frame.height == 356, "Subsequent QwenBridge 27.3+ tile click must open 560x356 QwenBridge modal directly")
        click("关闭")

        // Clicking 路线怎么选？ header pill reopens the comparison card anytime, and 选全套海外路线 routes into Apple Intelligence flow
        routeGuideBtn!.performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 544 && app.overlay!.body.frame.height == 326, "Header 路线怎么选？ pill must reopen 544x326 comparison card")
        findButton("选全套海外路线", inside: app.overlay!.body)!.performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 520, "选全套海外路线 must route into Apple Intelligence flow without looping guide")
        // Verify Recovery Mode anti-stupid brake on 3-card modal AND on the 3-step Recovery Mode guide modal itself
        let recChoiceTile = findButton("进恢复模式解锁", inside: app.overlay!.body)
        precondition(recChoiceTile != nil, "Uncommitted 27.3 CH/A Apple Intelligence 3-card modal must label Recovery Mode cost explicitly")
        recChoiceTile!.performClick(nil)
        findButton("查看 3 步恢复模式引导", inside: app.overlay!.body)!.performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.height == 344, "27.3 CH/A Recovery Mode guide modal must include Zero-SIP bridge escape brake")
        let escapeToBridgeBtn = findButton("只想给 Siri 换模型？无需关 SIP，点此改用免 SIP 桥接", inside: app.overlay!.body)
        precondition(escapeToBridgeBtn != nil, "Recovery Mode guide modal must expose direct escape CTA to QwenBridge on 27.3 CH/A")
        escapeToBridgeBtn!.performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 560 && app.overlay!.body.frame.height == 356, "Recovery Mode escape CTA must jump directly into QwenBridge modal")
        click("关闭")

        // Verify trilingual (zh/ja/en) zero-truncation on route guide modal CTAs, header pill, recovery brake tile & recovery escape CTA
        for (lang, pillTitle, leftCTA, rightCTA, recTileTitle, escapeTitle, closeTitle) in [
            (AppLanguage.zhHans, "路线怎么选？", "选免 SIP 路线", "选全套海外路线", "进恢复模式解锁", "只想给 Siri 换模型？无需关 SIP，点此改用免 SIP 桥接", "关闭"),
            (AppLanguage.ja, "ルート比較", "SIP 不要ルートを選ぶ", "海外フル解除を選ぶ", "リカバリで解除", "Siri モデル切替だけ？リカバリ不要の SIP 不要ブリッジへ", "閉じる"),
            (AppLanguage.en, "Compare Routes", "Use No-SIP Route", "Use Overseas Route", "Recovery Unlock", "Just want Any AI for Siri? Skip Recovery → No-SIP Bridge", "Close"),
        ] {
            AppLanguageManager.withLanguage(lang) {
                app.showAIRouteGuideModal(originScenario: nil)
                guard let body = app.overlay?.body else { fatalError("expected route guide modal in \(lang)") }
                for ctaTitle in [leftCTA, rightCTA] {
                    guard let btn = findButton(ctaTitle, inside: body) else { fatalError("missing CTA '\(ctaTitle)' in \(lang)") }
                    let font = btn.font ?? NSFont.systemFont(ofSize: 12.5, weight: .semibold)
                    let tw = ceil((btn.title as NSString).size(withAttributes: [.font: font]).width)
                    let avail = btn.bounds.width - 20 - (btn.image?.size.width ?? 0) - 5
                    precondition(tw <= avail + 1, "route guide CTA truncated in \(lang): '\(ctaTitle)' \(tw)px > \(avail)px")
                }
                let pFont = NSFont.systemFont(ofSize: 10.5, weight: .semibold)
                let pTW = ceil((pillTitle as NSString).size(withAttributes: [.font: pFont]).width)
                precondition(pTW + 14 + 28 <= 136, "route guide header pill width exceeded in \(lang): \(pillTitle)")
                findButton(rightCTA, inside: body)!.performClick(nil)
                guard let choiceBody = app.overlay?.body, let rBtn = findButton(recTileTitle, inside: choiceBody) else {
                    fatalError("missing recovery choice tile '\(recTileTitle)' in \(lang)")
                }
                let rFont = rBtn.font ?? NSFont.systemFont(ofSize: 13.5, weight: .semibold)
                let rTW = ceil((rBtn.title as NSString).size(withAttributes: [.font: rFont]).width)
                precondition(rTW <= rBtn.bounds.width - 18, "recovery choice tile truncated in \(lang): '\(recTileTitle)' \(rTW)px > \(rBtn.bounds.width - 18)px")
                rBtn.performClick(nil)
                let stepGuideTitles: [AppLanguage: String] = [
                    .zhHans: "查看 3 步恢复模式引导",
                    .ja: "リカバリ 3 ステップガイドを見る",
                    .en: "View 3-Step Recovery Guide",
                ]
                findButton(stepGuideTitles[lang]!, inside: app.overlay!.body)!.performClick(nil)
                guard let recBody = app.overlay?.body, let escBtn = findButton(escapeTitle, inside: recBody) else {
                    fatalError("missing recovery escape CTA '\(escapeTitle)' in \(lang)")
                }
                let eFont = escBtn.font ?? NSFont.systemFont(ofSize: 12, weight: .semibold)
                let eTW = ceil((escBtn.title as NSString).size(withAttributes: [.font: eFont]).width)
                let eAvail = escBtn.bounds.width - 20 - (escBtn.image?.size.width ?? 0) - 5
                precondition(eTW <= eAvail + 1, "recovery escape CTA truncated in \(lang): '\(escapeTitle)' \(eTW)px > \(eAvail)px")
                click(closeTitle)
            }
        }

        tiles[1].performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 520 && app.overlay!.body.frame.height == 236, "27.3 ChatGPT tile modal should open in balanced 3-card 520x236 layout")
        let qbHeroTile = findButton("免 SIP 换大模型", inside: app.overlay!.body)
        precondition(qbHeroTile != nil && findButton("一键交给 AI 全搞定", inside: app.overlay!.body) != nil && findButton("进恢复模式解锁", inside: app.overlay!.body) != nil, "CH/A 27.3 Qwen-track ChatGPT modal must expose 3 equal first-class choice tiles including 免 SIP 换大模型 and 进恢复模式解锁")
        qbHeroTile!.performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 560 && app.overlay!.body.frame.height == 356, "QwenBridge modal should open at 560x356")
        precondition(findButton("保存并启用免 SIP 桥接", inside: app.overlay!.body) != nil && findButton("测试连通（免密码）", inside: app.overlay!.body) != nil, "QwenBridge install modal buttons must be present")

        // Verify official provider locks baseURL and provides one-click relay switch + model NSComboBox dropdowns
        func collectSubviews<T: NSView>(of type: T.Type, inside root: NSView) -> [T] {
            var res: [T] = []
            if let v = root as? T { res.append(v) }
            for child in root.subviews { res.append(contentsOf: collectSubviews(of: type, inside: child)) }
            return res
        }
        let switchRelayBtn = findButton("切换中转站", inside: app.overlay!.body)
        precondition(switchRelayBtn != nil && !switchRelayBtn!.isHidden, "Official provider must show 切换中转站 guide button")
        let allFields = collectSubviews(of: NSTextField.self, inside: app.overlay!.body)
        let lockedOfficialURLField = allFields.first { $0.stringValue == "https://api.openai.com/v1" }
        precondition(lockedOfficialURLField != nil && !lockedOfficialURLField!.isEditable, "Official provider must lock baseURL field from accidental editing")
        let combos = collectSubviews(of: NSComboBox.self, inside: app.overlay!.body)
        precondition(combos.count == 2 && combos[0].numberOfItems >= 3, "QwenBridge modal must expose chat & image model NSComboBox dropdowns with presets")
        // Verify subtitle fits cleanly inside 516pt without tail ellipsis truncation
        if let subField = allFields.first(where: { $0.stringValue.contains("仅处理千问 3 域名") }) {
            let neededW = ceil(subField.sizeThatFits(NSSize(width: 2000, height: 24)).width)
            precondition(neededW <= subField.frame.width + 2, "QwenBridge subtitle must fit without truncation (needed \(neededW) > \(subField.frame.width))")
        }
        // Clicking 切换中转站 unlocks baseURL, clears official URL, and hides the switch button
        let firstKey = collectSubviews(of: NSSecureTextField.self, inside: app.overlay!.body).first!
        firstKey.stringValue = "only-for-the-first-destination"
        switchRelayBtn!.performClick(nil)
        precondition(firstKey.stringValue.isEmpty, "switching provider must discard the unsaved key")
        precondition(lockedOfficialURLField!.isEditable && lockedOfficialURLField!.stringValue.isEmpty && switchRelayBtn!.isHidden, "Clicking 切换中转站 must unlock baseURL and switch to Custom/Relay")
        firstKey.stringValue = "another-draft"
        lockedOfficialURLField!.stringValue = "https://different.invalid/v1"
        lockedOfficialURLField!.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: lockedOfficialURLField))
        precondition(firstKey.stringValue.isEmpty, "editing a custom destination must discard the previous key")
        let apiFormatPicker = collectSubviews(of: NSPopUpButton.self, inside: app.overlay!.body).first { $0.itemTitles.contains("Google Gemini") && $0.itemTitles.contains("OpenAI Responses") }!
        firstKey.stringValue = "format-draft"
        apiFormatPicker.selectItem(withTitle: "Google Gemini")
        _ = apiFormatPicker.sendAction(apiFormatPicker.action, to: apiFormatPicker.target)
        precondition(firstKey.stringValue.isEmpty, "a format switch may change the effective endpoint")
        firstKey.stringValue = "discard-on-close"
        firstKey.delegate?.controlTextDidEndEditing?(Notification(name: NSControl.textDidEndEditingNotification, object: firstKey))
        precondition(firstKey.stringValue == "discard-on-close", "ending an edit keeps the draft in the field")
        click("关闭")
        precondition(firstKey.stringValue.isEmpty, "dismissing the modal must clear unsaved credentials")

        // Active healthy QwenBridge satisfies gpt.step0 & gpt.step1 on CH/A 27.3 Mac, appears in diagnostic report, and shows Recovery uninstall button
        let healthyBridge = QwenBridgePublicStatus(
            installed: true, running: true, pid: 4321, hostsActive: true, certTrusted: true,
            provider: "openai", apiFormat: "openai_responses", baseURL: "https://api.openai.com/v1",
            model: "gpt-5.4", hasAPIKey: true, imageMode: "follow_chat", imageBaseURL: "",
            imageModel: "gpt-image-1", hasImageAPIKey: false,
            enableChat: true, enableCompose: true, enableVision: true, enableImage: true,
            enableWebSearch: true, enableAccountLabel: true, timeoutSeconds: 60, updatedAt: 1797500000
        )
        let qwenBridgedSnap = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            kextDisabled: false,
            eligibility: qwenCHLocked.eligibility,
            qwenBridge: healthyBridge
        )
        let qwenBridgedState = LaunchpadState(snapshot: qwenBridgedSnap, manualConfirmed: ["gpt.step2"])
        precondition(qwenBridgedState.status(for: .chatgptExtension) == .available, "healthy zero-SIP QwenBridge must satisfy ChatGPT extension on CH/A 27.3 Mac")
        precondition(qwenBridgedState.status(for: .appleIntelligence) == .bridgeCovered && !qwenBridgedState.pendingScenarios.contains(.appleIntelligence), "healthy zero-SIP QwenBridge must mark Apple Intelligence tile as bridgeCovered (桥接无需) and remove it from pendingScenarios")
        let bridgedReport = CompanionPromptGenerator.diagnosticReport(snapshot: qwenBridgedSnap, appVersion: "test")
        precondition(bridgedReport.contains("QwenBridge") && bridgedReport.contains("gpt-5.4"), "diagnostic report must include healthy QwenBridge status")

        app.apply(snapshot: qwenBridgedSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[0].status == .bridgeCovered && tiles[0].status?.label == "桥接无需", "Active QwenBridge must mark Apple Intelligence tile as 桥接无需 instead of orange pending")
        precondition(tiles[2].status == .bridgeRunning, "Active QwenBridge must show green 运行中 status on QwenBridge 27.3+ tile")
        precondition(app.state?.shouldOfferAIRouteGuide == false && routeGuideBtn!.isHidden, "Active QwenBridge must hide the 路线怎么选？ beginner pill")
        // Clicking bridgeCovered Apple Intelligence tile offers Open Siri (primary) + Switch to Overseas escape hatch
        app.lastLaunchedTarget = nil
        tiles[0].performClick(nil)
        precondition(app.overlay != nil && findButton("打开 Siri", inside: app.overlay!.body) != nil && findButton("仍要切海外版", inside: app.overlay!.body) != nil, "bridgeCovered Apple Intelligence notice must offer 打开 Siri and 仍要切海外版")
        findButton("打开 Siri", inside: app.overlay!.body)!.performClick(nil)
        precondition(app.overlay == nil && app.lastLaunchedTarget?.action == .application(path: "/System/Applications/Siri.app", bundleID: "com.apple.siri.launcher"), "Clicking 打开 Siri on bridgeCovered notice must launch Siri.app and dismiss overlay")
        tiles[0].performClick(nil)
        findButton("仍要切海外版", inside: app.overlay!.body)!.performClick(nil)
        precondition(app.overlay != nil && app.overlay!.body.frame.width == 520, "仍要切海外版 must still let user open the overseas flow")
        click("关闭")

        // Issue #28: Available scenarios expose one-click launch CTA (e.g. Apple News direct launch bypassing Spotlight) across zh/ja/en without button truncation
        app.apply(snapshot: readySnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        app.lastLaunchedTarget = nil
        tiles[3].performClick(nil) // Apple News
        precondition(app.overlay != nil && findButton("打开 Apple News", inside: app.overlay!.body) != nil, "Available Apple News notice must expose 打开 Apple News button (Issue #28)")
        findButton("打开 Apple News", inside: app.overlay!.body)!.performClick(nil)
        precondition(app.overlay == nil && app.lastLaunchedTarget?.action == .application(path: "/System/Applications/News.app", bundleID: "com.apple.news"), "Clicking 打开 Apple News must launch /System/Applications/News.app directly")
        precondition(app.state?.availableLaunchTarget(for: .chatgptExtension, chatGPTAppExists: true)?.action == .application(path: "/Applications/ChatGPT.app", bundleID: "com.openai.chat"))
        precondition(app.state?.availableLaunchTarget(for: .chatgptExtension, chatGPTAppExists: false)?.action == .application(path: "/System/Applications/Siri.app", bundleID: "com.apple.siri.launcher"))
        precondition(qwenBridgedState.availableLaunchTarget(for: .chatgptExtension, chatGPTAppExists: true)?.action == .application(path: "/System/Applications/Siri.app", bundleID: "com.apple.siri.launcher"))
        for lang in [AppLanguage.zhHans, AppLanguage.ja, AppLanguage.en] {
            AppLanguageManager.withLanguage(lang) {
                for scenario in ScenarioID.launchpadTiles {
                    guard let target = app.state?.availableLaunchTarget(for: scenario, chatGPTAppExists: true) else {
                        fatalError("missing availableLaunchTarget for \(scenario) in \(lang)")
                    }
                    let font = NSFont.systemFont(ofSize: 13, weight: .medium)
                    let tw = ceil((target.buttonTitle as NSString).size(withAttributes: [.font: font]).width)
                    precondition(tw <= 150, "availableLaunchTarget button truncated in \(lang) for \(scenario): '\(target.buttonTitle)' \(tw)px > 150px")
                }
            }
        }
        app.apply(snapshot: qwenBridgedSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        click("安全回退")
        precondition(app.overlay != nil && findButton("一键停用并清理千问桥接", inside: app.overlay!.body) != nil, "Recovery modal must expose 1-click QwenBridge uninstall button when installed")
        click("关闭")

        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("保存并重启", inside: app.overlay!.body) != nil && findButton("停用并彻底清理", inside: app.overlay!.body) != nil, "Installed QwenBridge tile must open restart & full uninstall modal")
        click("关闭")

        // Healthy QwenBridge + System Settings Qwen disabled -> orange 待开千问 status + direct Siri Settings guidance across tile, ChatGPT step, modal & outcome notice
        let qwenBridgedDisabledSnap = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            kextDisabled: false,
            eligibility: qwenCHLocked.eligibility,
            qwenBridge: healthyBridge,
            systemQwenExtension: .disabled
        )
        let qwenBridgedEnabledSnap = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            kextDisabled: false,
            eligibility: qwenCHLocked.eligibility,
            qwenBridge: healthyBridge,
            systemQwenExtension: .enabled
        )
        precondition(
            LaunchpadState(snapshot: qwenBridgedEnabledSnap, manualConfirmed: []).status(for: .chatgptExtension) == .available,
            "enabled System Qwen with healthy bridge must satisfy ChatGPT tile even with empty manualConfirmed"
        )

        app.apply(snapshot: qwenBridgedDisabledSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeNeedsQwen && tiles[2].status?.label == "待开千问", "running bridge with disabled System Qwen must show orange 待开千问 status")
        precondition(app.state?.status(for: .chatgptExtension) == .remaining(1), "ChatGPT tile must remain 1-step pending when System Qwen is disabled")

        // Clicking ChatGPT tile directly guides to System Settings -> Qwen instead of showing the 3-card chooser
        tiles[1].performClick(nil)
        precondition(app.overlay != nil && findButton("打开 Siri 设置去开千问", inside: app.overlay!.body) != nil, "ChatGPT tile must open direct Siri Settings Qwen guidance when bridge is already running")
        click("关闭")

        // Clicking QwenBridge tile shows orange reminder + inline 打开 Siri 设置 button without truncation
        tiles[2].performClick(nil)
        precondition(app.overlay != nil, "bridgeNeedsQwen tile must still open QwenBridge modal")
        let zhInlineSiriBtn = findButton("打开 Siri 设置", inside: app.overlay!.body)
        precondition(zhInlineSiriBtn != nil, "QwenBridge modal must expose inline 打开 Siri 设置 button when System Qwen is disabled")
        let disabledModalFields = collectSubviews(of: NSTextField.self, inside: app.overlay!.body)
        if let warnSub = disabledModalFields.first(where: { $0.stringValue.contains("还差 1 步") }) {
            let neededW = ceil(warnSub.sizeThatFits(NSSize(width: 2000, height: 24)).width)
            precondition(neededW <= warnSub.frame.width + 2, "zh disabled-Qwen modal subtitle truncated: \(neededW) > \(warnSub.frame.width)")
        } else {
            fatalError("expected orange disabled-Qwen subtitle inside QwenBridge modal")
        }
        click("关闭")

        // Outcome modal when System Qwen is disabled promotes orange final-step guidance with non-truncated primary & secondary buttons
        app.presentQwenBridgeOutcome(.installed(detail: "桥接已启动"), isUpdate: false, qwenExtensionState: .disabled)
        precondition(app.overlay != nil, "disabled-Qwen outcome notice must open")
        let zhGoQwenBtn = findButton("打开 Siri 设置开千问", inside: app.overlay!.body)
        let zhRefBtn = findButton("我已开启，刷新", inside: app.overlay!.body)
        precondition(zhGoQwenBtn != nil && zhRefBtn != nil, "disabled-Qwen outcome notice must show primary 打开 Siri 设置开千问 and secondary 我已开启，刷新")
        for b in [zhGoQwenBtn!, zhRefBtn!] {
            let font = b.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
            let tw = ceil((b.title as NSString).size(withAttributes: [.font: font]).width)
            precondition(tw <= b.frame.width - 14, "zh outcome button truncated: '\(b.title)' \(tw)px > \(b.frame.width - 14)px")
        }
        click("关闭")

        // Verify AIHandoff tilde path redaction prevents leaking /Users/<username> in deep-link prompts
        let expandedHandoffPath = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Caches/MacOverseas/ai-handoff-latest.md")
        precondition(AIHandoffPayloadBuilder.redactedDisplayPath(expandedHandoffPath) == "~/Library/Caches/MacOverseas/ai-handoff-latest.md", "AIHandoffPayloadBuilder must redact NSHomeDirectory() to ~")
        let cursorTarget = ResolvedAITarget(
            id: .cursor,
            displayName: "Cursor",
            shortLabel: "Cursor",
            isDesktop: true,
            appURL: URL(fileURLWithPath: "/Applications/Cursor.app"),
            registeredSchemes: ["cursor"],
            webBaseURL: nil,
            supportsAutoPrefill: true,
            canReadLocalFile: true,
            symbolName: "sparkles"
        )
        let hugeRedactedPrompt = String(repeating: "中文长诊断内容", count: 1500)
        let launchURL = AIHandoffPayloadBuilder.buildLaunchURL(for: cursorTarget, fullPrompt: hugeRedactedPrompt, compactPrompt: "compact", cachedPromptPath: expandedHandoffPath)
        let decodedURL = launchURL?.absoluteString.removingPercentEncoding ?? ""
        precondition(decodedURL.contains("~/Library/Caches/MacOverseas/ai-handoff-latest.md") && !decodedURL.contains(NSHomeDirectory()), "AIHandoff deep link must use ~/ path and never leak NSHomeDirectory(): \(decodedURL.prefix(200))")

        // Verify AppDelegate window delegate & GlassUI wantsUpdateLayer invariants
        precondition(app.window.delegate === app, "AppDelegate must be assigned as window.delegate to prevent busy-close zombie app")
        precondition(GlassSurfaceView().wantsUpdateLayer && GlassBadgePill(text: "OK", tint: .systemGreen).wantsUpdateLayer, "GlassSurfaceView and GlassBadgePill must set wantsUpdateLayer = true")

        // Upgrades require re-entry and never prefill a secret from a previous install.
        let outdatedBridgeSnap = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            kextDisabled: false,
            eligibility: qwenCHLocked.eligibility,
            qwenBridge: healthyBridge,
            systemQwenExtension: .enabled,
            qwenBridgeHelperOutdated: true
        )
        app.apply(snapshot: outdatedBridgeSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeNeedsUpgrade && tiles[2].status?.label == "需更新组件", "outdated helper must surface orange 需更新组件 on QwenBridge tile")
        precondition(tiles[2].toolTip?.contains("gpt-5.4") == true, "running QwenBridge tile tooltip must display active model name")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("保存并升级", inside: app.overlay!.body) != nil, "outdated helper modal must show 保存并升级 primary button")
        let outdatedFields = collectSubviews(of: NSTextField.self, inside: app.overlay!.body)
        if let upSub = outdatedFields.first(where: { $0.stringValue.contains("新版桥接组件") }) {
            let neededW = ceil(upSub.sizeThatFits(NSSize(width: 2000, height: 24)).width)
            precondition(neededW <= upSub.frame.width + 2, "outdated helper subtitle truncated: \(neededW) > \(upSub.frame.width)")
        } else {
            fatalError("expected outdated helper orange subtitle in modal")
        }
        let secureFields = collectSubviews(of: NSSecureTextField.self, inside: app.overlay!.body)
        precondition(secureFields.count == 2 && secureFields.allSatisfy { $0.stringValue.isEmpty })
        precondition(secureFields[1].isHidden)
        let modalPopups = collectSubviews(of: NSPopUpButton.self, inside: app.overlay!.body)
        let imagePopup = modalPopups.first { $0.itemTitles.contains("关闭画图") }!
        precondition(!imagePopup.itemTitles.contains("自定义兼容"), "image mode popup must not expose non-functional 自定义兼容 option")
        let modalCombos = collectSubviews(of: NSComboBox.self, inside: app.overlay!.body)
        imagePopup.selectItem(withTitle: "Google Gemini")
        _ = imagePopup.sendAction(imagePopup.action, to: imagePopup.target)
        precondition(!secureFields[1].isHidden, "another provider requires a separate credential")
        secureFields[1].stringValue = "image-draft"
        imagePopup.selectItem(withTitle: "跟随对话服务商")
        _ = imagePopup.sendAction(imagePopup.action, to: imagePopup.target)
        precondition(secureFields[1].isHidden && secureFields[1].stringValue.isEmpty)
        let imgCombo = modalCombos[1]
        let imgCB = findButton("AI 画图与改图", inside: app.overlay!.body)!
        precondition(imgCB.state == .on && imgCombo.isEnabled, "image checkbox and combo should start enabled")
        imgCB.performClick(nil)
        precondition(imgCB.state == .off && !imgCombo.isEnabled && imagePopup.selectedItem?.title == "关闭画图", "unchecking AI 画图与改图 must switch popup to 关闭画图 and disable image model combo")
        imgCB.performClick(nil)
        precondition(imgCB.state == .on && imgCombo.isEnabled && imagePopup.selectedItem?.title == "跟随对话服务商", "re-checking AI 画图与改图 must restore 跟随对话服务商 and enable image model combo")
        click("关闭")

        // Japanese localization + header geometry check + QwenBridge 27.3+ tile & Recovery button
        app.apply(snapshot: qwenCHLocked, confirmed: ["gpt.step2"])
        app.setLanguagePreference(.ja)
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].tileID.tileCaption == "Siri で任意モデル" && tiles[2].status == .bridgeReady)
        let jaHeadingLabel = grid.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "何を有効にしますか？" }!
        let jaHeadingW = ceil((jaHeadingLabel.stringValue as NSString).size(withAttributes: [.font: jaHeadingLabel.font!]).width)
        let jaRecBtn = findButton("安全な復元", inside: rootView)!
        let jaBatchBtn = findButton("AI におまかせ", inside: rootView)!
        precondition(jaHeadingW <= jaHeadingLabel.frame.width, "ja heading truncated: \(jaHeadingW) > \(jaHeadingLabel.frame.width)")
        precondition(jaHeadingLabel.frame.minX + jaHeadingW + 8 <= jaRecBtn.frame.minX, "ja heading overlaps recovery button")
        precondition(jaRecBtn.frame.maxX + 4 <= jaBatchBtn.frame.minX && jaBatchBtn.frame.maxX == 672, "ja header layout overlaps")
        for hdrBtn in [jaRecBtn, jaBatchBtn] {
            let font = hdrBtn.font ?? NSFont.systemFont(ofSize: 12.5, weight: .medium)
            let textW = ceil((hdrBtn.title as NSString).size(withAttributes: [.font: font]).width)
            let availW = hdrBtn.bounds.width - 20 - (hdrBtn.image?.size.width ?? 0) - 5
            precondition(textW <= availW + 1, "ja header button truncated: '\(hdrBtn.title)' needs \(textW)px > \(availW)px")
        }

        app.apply(snapshot: qwenBridgedSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeRunning)
        click("安全な復元")
        precondition(app.overlay != nil && findButton("Qwen ブリッジを停止・削除", inside: app.overlay!.body) != nil, "Japanese Recovery modal must localize QwenBridge uninstall button")
        click("閉じる")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("保存して反映", inside: app.overlay!.body) != nil && findButton("停止・完全削除", inside: app.overlay!.body) != nil, "Japanese QwenBridge modal buttons must be localized")
        precondition(findButton("中継 API へ", inside: app.overlay!.body) != nil, "Japanese QwenBridge modal must localize relay switch button")
        click("閉じる")

        // Japanese disabled-Qwen guidance check (tile status, modal inline button, outcome notice)
        app.apply(snapshot: outdatedBridgeSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeNeedsUpgrade && tiles[2].status?.label == "更新あり", "Japanese outdated helper status must be 更新あり")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("保存して更新", inside: app.overlay!.body) != nil, "Japanese outdated helper modal must show 保存して更新 button")
        let jaUpFields = collectSubviews(of: NSTextField.self, inside: app.overlay!.body)
        if let jaUpSub = jaUpFields.first(where: { $0.stringValue.contains("新版コンポーネント") }) {
            let neededW = ceil(jaUpSub.sizeThatFits(NSSize(width: 2000, height: 24)).width)
            precondition(neededW <= jaUpSub.frame.width + 2, "ja outdated helper subtitle truncated: \(neededW) > \(jaUpSub.frame.width)")
        } else {
            fatalError("expected Japanese outdated helper subtitle")
        }
        click("閉じる")

        app.apply(snapshot: qwenBridgedDisabledSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeNeedsQwen && tiles[2].status?.label == "Qwen 未有効", "Japanese disabled-Qwen tile status must be Qwen 未有効")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("Siri 設定を開く", inside: app.overlay!.body) != nil, "Japanese QwenBridge modal must show inline Siri 設定を開く button when Qwen is disabled")
        let jaDisabledFields = collectSubviews(of: NSTextField.self, inside: app.overlay!.body)
        if let jaWarnSub = jaDisabledFields.first(where: { $0.stringValue.contains("あと 1 歩") }) {
            let neededW = ceil(jaWarnSub.sizeThatFits(NSSize(width: 2000, height: 24)).width)
            precondition(neededW <= jaWarnSub.frame.width + 2, "ja disabled-Qwen modal subtitle truncated: \(neededW) > \(jaWarnSub.frame.width)")
        } else {
            fatalError("expected Japanese orange disabled-Qwen subtitle inside QwenBridge modal")
        }
        click("閉じる")
        app.presentQwenBridgeOutcome(.installed(detail: "ok"), isUpdate: false, qwenExtensionState: .disabled)
        let jaGoQwenBtn = findButton("Siri 設定を開く", inside: app.overlay!.body)
        let jaRefBtn = findButton("有効化済み・再診断", inside: app.overlay!.body)
        precondition(jaGoQwenBtn != nil && jaRefBtn != nil, "Japanese disabled-Qwen outcome notice must localize both buttons")
        for b in [jaGoQwenBtn!, jaRefBtn!] {
            let font = b.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
            let tw = ceil((b.title as NSString).size(withAttributes: [.font: font]).width)
            precondition(tw <= b.frame.width - 14, "ja outcome button truncated: '\(b.title)' \(tw)px > \(b.frame.width - 14)px")
        }
        click("閉じる")
        let jaPortConflict = BuiltInQwenBridgeRunner.parseOutput(
            command: "install",
            exitCode: 1,
            rawOutput: "error:port443_conflict|kind:tailscale|name:Tailscale|pid:815|fallback"
        )
        if case .portConflict(let jaDetail, let jaCmd) = jaPortConflict,
           jaDetail.contains("ローカル 443 ポート"), jaDetail.contains("Tailscale"), jaCmd != nil {
            app.presentQwenBridgeOutcome(jaPortConflict, isUpdate: false)
            precondition(app.overlay != nil && findButton("解放コマンドをコピー", inside: app.overlay!.body) != nil, "Japanese portConflict modal must localize copy release command button")
            click("OK")
        } else {
            fatalError("expected Japanese localized portConflict outcome")
        }
        // English localization + header geometry + QwenBridge / outdated helper / disabled Qwen / port conflict checks
        app.apply(snapshot: qwenCHLocked, confirmed: ["gpt.step2"])
        app.setLanguagePreference(.en)
        rootView.layoutSubtreeIfNeeded()
        precondition(AppLanguageManager.current == .en && tiles[2].tileID.tileCaption == "Any AI for Siri" && tiles[2].status == .bridgeReady)
        let enHeadingLabel = grid.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "What to unlock?" }!
        let enHeadingW = ceil((enHeadingLabel.stringValue as NSString).size(withAttributes: [.font: enHeadingLabel.font!]).width)
        let enRecBtn = findButton("Restore", inside: rootView)!
        let enBatchBtn = findButton("Fix with AI", inside: rootView)!
        precondition(enHeadingW <= enHeadingLabel.frame.width, "en heading truncated: \(enHeadingW) > \(enHeadingLabel.frame.width)")
        precondition(enHeadingLabel.frame.minX + enHeadingW + 8 <= enRecBtn.frame.minX, "en heading overlaps recovery button")
        precondition(enRecBtn.frame.maxX + 4 <= enBatchBtn.frame.minX && enBatchBtn.frame.maxX == 672, "en header layout overlaps")
        for hdrBtn in [enRecBtn, enBatchBtn] {
            let font = hdrBtn.font ?? NSFont.systemFont(ofSize: 12.5, weight: .medium)
            let textW = ceil((hdrBtn.title as NSString).size(withAttributes: [.font: font]).width)
            let availW = hdrBtn.bounds.width - 20 - (hdrBtn.image?.size.width ?? 0) - 5
            precondition(textW <= availW + 1, "en header button truncated: '\(hdrBtn.title)' needs \(textW)px > \(availW)px")
        }

        app.apply(snapshot: qwenBridgedSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeRunning && tiles[2].status?.label == "Running")
        click("Restore")
        precondition(app.overlay != nil && findButton("Stop & Remove Qwen Bridge", inside: app.overlay!.body) != nil, "English Recovery modal must localize QwenBridge uninstall button")
        click("Close")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("Save & Restart", inside: app.overlay!.body) != nil && findButton("Stop & Remove", inside: app.overlay!.body) != nil, "English QwenBridge modal buttons must be localized")
        precondition(findButton("Use Relay", inside: app.overlay!.body) != nil, "English QwenBridge modal must localize relay switch button")
        click("Close")

        app.apply(snapshot: outdatedBridgeSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeNeedsUpgrade && tiles[2].status?.label == "Update Needed", "English outdated helper status must be Update Needed")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("Save & Upgrade", inside: app.overlay!.body) != nil, "English outdated helper modal must show Save & Upgrade button")
        click("Close")

        app.apply(snapshot: qwenBridgedDisabledSnap, confirmed: ["gpt.step2"])
        rootView.layoutSubtreeIfNeeded()
        precondition(tiles[2].status == .bridgeNeedsQwen && tiles[2].status?.label == "Enable Qwen", "English disabled-Qwen tile status must be Enable Qwen")
        tiles[2].performClick(nil)
        precondition(app.overlay != nil && findButton("Siri Settings", inside: app.overlay!.body) != nil, "English QwenBridge modal must expose inline Siri Settings button when Qwen is disabled")
        click("Close")
        app.presentQwenBridgeOutcome(.installed(detail: "ok"), isUpdate: false, qwenExtensionState: .disabled)
        let enGoQwenBtn = findButton("Open Siri Settings", inside: app.overlay!.body)
        let enRefBtn = findButton("Enabled, Recheck", inside: app.overlay!.body)
        precondition(enGoQwenBtn != nil && enRefBtn != nil, "English disabled-Qwen outcome notice must localize both buttons")
        for b in [enGoQwenBtn!, enRefBtn!] {
            let font = b.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
            let tw = ceil((b.title as NSString).size(withAttributes: [.font: font]).width)
            precondition(tw <= b.frame.width - 14, "en outcome button truncated: '\(b.title)' \(tw)px > \(b.frame.width - 14)px")
        }
        click("Close")
        let enPortConflict = BuiltInQwenBridgeRunner.parseOutput(
            command: "install",
            exitCode: 1,
            rawOutput: "error:port443_conflict|kind:tailscale|name:Tailscale|pid:815|fallback"
        )
        if case .portConflict(let enDetail, let enCmd) = enPortConflict,
           enDetail.contains("443"), enDetail.contains("Tailscale"), enCmd != nil {
            app.presentQwenBridgeOutcome(enPortConflict, isUpdate: false)
            precondition(app.overlay != nil && findButton("Copy Release Cmd", inside: app.overlay!.body) != nil, "English portConflict modal must localize copy release command button")
            click("OK")
        } else {
            fatalError("expected English localized portConflict outcome")
        }

        // Issue #35: macOS 27.3.1 (26C91)+ Anvil System Root TLS enforcement gating across zh/ja/en (uninstalled + installed cleanup + overseas/Intel untouched)
        let snap2731CH = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            osVersionString: "Version 27.3.1 (Build 26C91)",
            kextDisabled: false,
            eligibility: qwenCHLocked.eligibility
        )
        let snap2731Installed = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            osVersionString: "Version 27.3.1 (Build 26C91)",
            kextDisabled: false,
            eligibility: qwenCHLocked.eligibility,
            qwenBridge: healthyBridge,
            systemQwenExtension: .enabled
        )
        let snap2731Overseas = makeSnapshot(
            region: .nativeOverseas(code: "LL/A"),
            osVersionString: "Version 27.3.1 (Build 26C91)"
        )
        let snap2731Intel = makeSnapshot(
            region: .chinaMainland(code: "CH/A"),
            isArm64: false,
            osVersionString: "Version 27.3.1 (Build 26C91)",
            eligibility: qwenCHLocked.eligibility
        )
        precondition(LaunchpadState(snapshot: snap2731Overseas, manualConfirmed: []).status(forTile: .qwenBridge) == .bridgeNotNeeded, "27.3.1 overseas Mac must remain bridgeNotNeeded")
        precondition(LaunchpadState(snapshot: snap2731Intel, manualConfirmed: []).status(forTile: .qwenBridge) == .bridgeOSOnly, "27.3.1 Intel Mac must remain bridgeOSOnly")

        for (lang, blockedLbl, removeLbl, overseasBtnTitle, manageRemoveTitle, stopCleanupTitle, closeTitle, modalSubNeedle) in [
            (AppLanguage.zhHans, "27.3.1 受限", "27.3.1 需清理", "改走海外解锁", "去停用并清理", "停用并彻底清理", "关闭", "拒绝本地 CA"),
            (AppLanguage.ja, "27.3.1 制限", "27.3.1 要削除", "海外解除へ", "停止・削除へ", "停止・完全削除", "閉じる", "独自 CA を拒否"),
            (AppLanguage.en, "27.3.1 Blocked", "Remove (27.3.1)", "Overseas Unlock", "Manage & Remove", "Stop & Remove", "Close", "blocks local CAs"),
        ] {
            AppLanguageManager.withLanguage(lang) {
                // (a) Uninstalled 27.3.1 CH/A: calm blocked badge, no route guide pill, no 3-card bridge chooser, overseas CTA fits cleanly
                app.apply(snapshot: snap2731CH, confirmed: [])
                rootView.layoutSubtreeIfNeeded()
                precondition(tiles[2].status == .bridgeOSBlocked(installed: false) && tiles[2].status?.label == blockedLbl, "27.3.1 uninstalled CH/A tile must show \(blockedLbl) in \(lang)")
                precondition(app.state?.shouldOfferAIRouteGuide == false, "27.3.1 CH/A must disable shouldOfferAIRouteGuide in \(lang)")
                precondition(tiles[0].status == .remaining(1), "27.3.1 CH/A Apple Intelligence tile must use standard remaining(1), not overseasRemaining, in \(lang)")
                let batch2731 = app.state?.buildAIHandoff(for: nil) ?? ""
                precondition(!batch2731.contains("免 SIP 千问桥接") && !batch2731.contains("Zero-SIP Qwen Bridge") && !batch2731.contains("SIP 不要ブリッジを使用"), "27.3.1 batch AI handoff must not recommend blocked QwenBridge in \(lang)")
                tiles[2].performClick(nil)
                guard let blockedBody = app.overlay?.body,
                      let goOverseasBtn = findButton(overseasBtnTitle, inside: blockedBody),
                      let dismissBtn = findButton(closeTitle, inside: blockedBody) else {
                    fatalError("27.3.1 blocked notice missing expected buttons in \(lang)")
                }
                for b in [goOverseasBtn, dismissBtn] {
                    let f = b.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
                    let tw = ceil((b.title as NSString).size(withAttributes: [.font: f]).width)
                    precondition(tw <= b.frame.width - 14, "27.3.1 blocked notice button truncated in \(lang): '\(b.title)' \(tw)px > \(b.frame.width - 14)px")
                }
                let blockedTexts = collectSubviews(of: NSTextField.self, inside: blockedBody).map(\.stringValue).joined(separator: "\n")
                precondition(blockedTexts.contains("--without kext"), "27.3.1 blocked notice must surface half-SIP (--without kext) solution in \(lang)")
                goOverseasBtn.performClick(nil)
                precondition(app.overlay != nil && app.overlay!.body.frame.width == 468, "27.3.1 改走海外解锁 CTA must jump straight to 468pt overseas choice modal in \(lang)")
                click(closeTitle)

                // (b) Installed 27.3.1 CH/A (upgraded from 27.3): orange cleanup badge, AI/ChatGPT no longer falsely satisfied, modal warns cleanly without subtitle truncation
                app.apply(snapshot: snap2731Installed, confirmed: ["gpt.step2"])
                rootView.layoutSubtreeIfNeeded()
                precondition(tiles[2].status == .bridgeOSBlocked(installed: true) && tiles[2].status?.label == removeLbl, "27.3.1 installed CH/A tile must show \(removeLbl) in \(lang)")
                precondition(tiles[0].status != .bridgeCovered, "27.3.1 installed bridge must NOT mark Apple Intelligence as bridgeCovered in \(lang)")
                precondition(tiles[1].status != .available, "27.3.1 installed bridge must NOT mark ChatGPT Extension as available in \(lang)")
                tiles[2].performClick(nil)
                guard let removeBody = app.overlay?.body,
                      let manageBtn = findButton(manageRemoveTitle, inside: removeBody) else {
                    fatalError("27.3.1 installed notice missing '\(manageRemoveTitle)' in \(lang)")
                }
                let mf = manageBtn.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
                let mtw = ceil((manageBtn.title as NSString).size(withAttributes: [.font: mf]).width)
                precondition(mtw <= manageBtn.frame.width - 14, "27.3.1 manage button truncated in \(lang): '\(manageBtn.title)' \(mtw)px > \(manageBtn.frame.width - 14)px")
                manageBtn.performClick(nil)
                guard let modalBody = app.overlay?.body else { fatalError("expected QwenBridge modal from 27.3.1 cleanup notice in \(lang)") }
                precondition(findButton(stopCleanupTitle, inside: modalBody) != nil, "27.3.1 QwenBridge modal must expose '\(stopCleanupTitle)' in \(lang)")
                let modalFields = collectSubviews(of: NSTextField.self, inside: modalBody)
                if let warnSub = modalFields.first(where: { $0.stringValue.contains(modalSubNeedle) }) {
                    let neededW = ceil(warnSub.sizeThatFits(NSSize(width: 2000, height: 24)).width)
                    precondition(neededW <= warnSub.frame.width + 2, "27.3.1 modal subtitle truncated in \(lang): \(neededW) > \(warnSub.frame.width)")
                } else {
                    fatalError("expected 27.3.1 warning subtitle containing '\(modalSubNeedle)' in \(lang)")
                }
                click(closeTitle)
            }
        }

        // Issue #10 follow-up: .needsRecoveryMode must surface gate-specific notice + View Log instead of silently looping back to the 3-step modal
        for (lang, guideBtnTitle, logBtnTitle, modalRetryTitle, closeTitle, summaryNeedle) in [
            (AppLanguage.zhHans, "查看恢复模式 3 步", "查看日志", "已完成上述 2 步？直接一键安装", "关闭", "3rd Party Kexts: Disabled"),
            (AppLanguage.ja, "リカバリ手順を見る", "ログを表示", "手順 1・2 完了済み？直接導入する", "閉じる", "3rd Party Kexts: Disabled"),
            (AppLanguage.en, "View 3-Step Guide", "View Log", "Steps 1–2 Done? Install Now", "Close", "3rd Party Kexts: Disabled"),
        ] {
            AppLanguageManager.withLanguage(lang) {
                let bputilLog = "✗ 本地启动策略未允许第三方 kext(bputil: 3rd Party Kexts Status: Disabled)。"
                let outcome = RegionSpoofParser.classify(command: .install, exitCode: 1, rawOutput: bputilLog)
                app.presentRegionSpoofOutcome(outcome, command: .install, for: .appleIntelligence, wasChinaTrack: false)
                guard let body = app.overlay?.body else { fatalError("expected recovery-blocked notice overlay in \(lang)") }
                let fields = collectSubviews(of: NSTextField.self, inside: body)
                precondition(fields.contains { $0.stringValue.contains(summaryNeedle) }, "recovery-blocked notice must show specific boot-policy reason in \(lang)")
                let guideBtn = findButton(guideBtnTitle, inside: body)
                let logBtn = findButton(logBtnTitle, inside: body)
                precondition(guideBtn != nil && logBtn != nil, "recovery-blocked notice must expose guide + View Log buttons in \(lang)")
                for btn in [guideBtn!, logBtn!] {
                    let font = btn.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
                    let tw = ceil((btn.title as NSString).size(withAttributes: [.font: font]).width)
                    precondition(tw <= btn.frame.width - 14, "recovery-blocked notice button truncated in \(lang): '\(btn.title)' \(tw)px > \(btn.frame.width - 14)px")
                }
                logBtn!.performClick(nil)
                guard let docBody = app.overlay?.body else { fatalError("expected log document overlay after clicking View Log in \(lang)") }
                let textViews = collectSubviews(of: NSTextView.self, inside: docBody)
                precondition(textViews.first?.string.contains("3rd Party Kexts Status: Disabled") == true, "View Log must display full bputil rejection log in \(lang)")

                app.presentRegionSpoofOutcome(outcome, command: .install, for: .appleIntelligence, wasChinaTrack: false)
                findButton(guideBtnTitle, inside: app.overlay!.body)!.performClick(nil)
                guard let guideBody = app.overlay?.body else { fatalError("expected recovery guide modal after clicking guide button in \(lang)") }
                let retryBtn = findButton(modalRetryTitle, inside: guideBody)
                precondition(retryBtn != nil, "recovery guide modal must clarify both Steps 1-2 in \(lang)")
                let retryFont = retryBtn!.font ?? NSFont.systemFont(ofSize: 12.5, weight: .medium)
                let retryTW = ceil((retryBtn!.title as NSString).size(withAttributes: [.font: retryFont]).width)
                precondition(retryTW <= retryBtn!.frame.width - 28, "recovery guide retry button truncated in \(lang): '\(retryBtn!.title)' \(retryTW)px > \(retryBtn!.frame.width - 28)px")
                click(closeTitle)
            }
        }

        app.setLanguagePreference(.zhHans)
        rootView.layoutSubtreeIfNeeded()
        precondition(AppLanguageManager.current == .zhHans && app.window.title == "Mac解锁助手")

        // Issues #25/#27: multi-scenario & compact Shadowrocket AI handoff guardrail (zh/ja/en) + ChatGPT MITM nextAction
        let srMultiSnap = SystemEnvironmentSnapshot(
            hardwareModel: "Mac15,9", architecture: "Apple Silicon (arm64)", isAppleSilicon: true,
            osVersionString: "Version 15.4", regionClass: .nativeOverseas(code: "LL/A"),
            sip: SIPStatusInfo(rawSummary: "Enabled", isEnabled: true, isCustom: false, kextSigningDisabled: false),
            hasRegionSpoofKext: false, amfiBypassDetected: false, macGPS: nil,
            detectedProxyClient: .surgeSGModule, detectedProxyAppName: "Shadowrocket", detectedProxyAppPath: nil,
            primaryLanguage: "zh-Hans-US", localeIdentifier: "zh-Hans_US", systemRegionCode: "US",
            countrydPresent: true, countrydLocked: true, countrydCombined: ["US"], countrydWiFi: ["CN"], countrydGeoIP: ["US"],
            geoServicesCountryCode: "US", tileGroupStatus: .international,
            eligibility: readySnap.eligibility,
            probes: makeProbes(pepGcc: "CN", appleMITMDetected: true, appleTLSIssuer: "Proxy CA", proxyMode: .systemProxyOnly)
        )
        for (lang, needle) in [(AppLanguage.zhHans, "沙盒"), (AppLanguage.ja, "サンドボックス"), (AppLanguage.en, "sandboxed")] {
            AppLanguageManager.withLanguage(lang) {
                let srState = LaunchpadState(snapshot: srMultiSnap, manualConfirmed: [])
                let srBatchPrompt = srState.buildAIHandoff(for: nil) ?? ""
                let srCompactPrompt = srState.buildCompactAIHandoff(for: nil)
                precondition(srBatchPrompt.contains("Shadowrocket") && srBatchPrompt.contains(needle), "multi-scenario AI handoff must include Shadowrocket sandbox guardrail in \(lang)")
                precondition(srCompactPrompt.contains("Shadowrocket") && srCompactPrompt.contains(needle), "compact AI handoff must include Shadowrocket sandbox guardrail in \(lang)")
                let gptStep1 = srState.remainingSteps(for: .chatgptExtension).first { $0.id == "gpt.step1" }!
                precondition(srState.nextAction(for: gptStep1).summary.contains("MITM"), "gpt.step1 nextAction must surface Apple MITM in \(lang)")
            }
        }
        // Opus review follow-up: targeted nextAction copy for ChatGPT PCC-only failure & Private Relay TUN+CN exit
        let gptPCCOnlyState = LaunchpadState(
            snapshot: makeSnapshot(region: overseas, probes: makeProbes(pccRelay: .timeout, chatgpt: .ok(detail: "出口 US"), proxyMode: .tunActive)),
            manualConfirmed: ["gpt.step2"]
        )
        let gptPCCStep = gptPCCOnlyState.remainingSteps(for: .chatgptExtension).first { $0.id == "gpt.step1" }!
        precondition(gptPCCOnlyState.nextAction(for: gptPCCStep).summary.contains("apple-relay"), "gpt.step1 PCC-only failure must point to apple-relay.*")

        let relayTUNCNState = LaunchpadState(
            snapshot: makeSnapshot(region: overseas, probes: makeProbes(pepGcc: "CN", privateRelay: .ok(detail: "连通"), proxyMode: .tunActive)),
            manualConfirmed: []
        )
        let relayStep2 = relayTUNCNState.remainingSteps(for: .privateRelay).first { $0.id == "relay.step2" }!
        precondition(relayTUNCNState.nextAction(for: relayStep2).summary.contains("ls.apple.com"), "relay.step2 TUN+CN exit must point to ls.apple.com")

        // MARK: - Auto-Updater Tests (Magpie-inspired Semver, Mirror, SHA-256, Atomic RENAME_SWAP, Relaunch & Trilingual UI)
        precondition(AppUpdateSemver.isNewer("v1.3.5", than: "1.3.4"), "1.3.5 > 1.3.4")
        precondition(AppUpdateSemver.isNewer("2.0.0", than: "1.9.9"), "2.0.0 > 1.9.9")
        precondition(AppUpdateSemver.isNewer("1.4.0", than: "1.4.0-beta.2"), "stable > prerelease")
        precondition(AppUpdateSemver.isNewer("1.4.0-beta.10", than: "1.4.0-beta.9"), "numeric prerelease ordering")
        precondition(!AppUpdateSemver.isNewer("1.3.4", than: "1.3.4"), "equal versions not newer")
        precondition(!AppUpdateSemver.isNewer("1.3.3", than: "1.3.4"), "older version not newer")
        precondition(AppUpdateSemver.isReleaseVersion("1.3.5"), "normal semver is release")
        precondition(!AppUpdateSemver.isReleaseVersion("1.3.5-dirty"), "dirty build is not release")
        precondition(!AppUpdateSemver.isReleaseVersion("1.3.5-3-g0bcb2cc"), "git describe build is not release")

        // Mirror validation & GitHub-only host rewrite guard
        if case .success(let emptyM) = AppUpdateMirror.normalizeAndValidate("   ") {
            precondition(emptyM.isEmpty, "blank mirror normalizes to empty")
        } else { fatalError("blank mirror must succeed") }
        if case .success(let normM) = AppUpdateMirror.normalizeAndValidate("https://mirror.example") {
            precondition(normM == "https://mirror.example/", "mirror must append trailing slash")
        } else { fatalError("valid https mirror must succeed") }
        if case .failure = AppUpdateMirror.normalizeAndValidate("http://mirror.example/") {} else {
            fatalError("insecure http:// mirror must be rejected")
        }
        if case .failure = AppUpdateMirror.normalizeAndValidate("https://mirror.example/ bad") {} else {
            fatalError("whitespace in mirror must be rejected")
        }
        precondition(
            AppUpdateMirror.apply(prefix: "https://m.example/", to: "https://github.com/yushu-ing/MacOverseas/releases/download/v1.3.5/MacOverseas-1.3.5-macOS-Universal.zip")
                == "https://m.example/https://github.com/yushu-ing/MacOverseas/releases/download/v1.3.5/MacOverseas-1.3.5-macOS-Universal.zip",
            "github.com release download must be prefixed by mirror"
        )
        precondition(
            AppUpdateMirror.apply(prefix: "https://m.example/", to: "https://api.github.com/repos/yushu-ing/MacOverseas/releases/assets/123")
                == "https://api.github.com/repos/yushu-ing/MacOverseas/releases/assets/123",
            "api.github.com must never be rewritten through third-party mirrors"
        )
        precondition(
            AppUpdateMirror.apply(prefix: "https://m.example/", to: "https://example.com/file.zip") == "https://example.com/file.zip",
            "non-GitHub hosts must not be rewritten"
        )

        // GitHub Release JSON + SHA256.txt + Markdown release notes parser
        let sampleZipSHA = "05ef81d5eaceed07f0e775cc8251d691c8895e0e60fb3a634ce3cf611711c379"
        let sampleReleaseJSON = """
        {
          "draft": false,
          "prerelease": false,
          "target_commitish": "abcdef0123456789abcdef0123456789abcdef01",
          "tag_name": "privacy-abcdef012345",
          "name": "MacOverseas 1.3.5 · 隐私修复版 abcdef0",
          "html_url": "https://github.com/zhsama/MacOverseas/releases/tag/privacy-abcdef012345",
          "body": "## 更新亮点\\n\\n### 1. 应用内自动更新\\n- 支持 **SHA-256** 与签名校验\\n- 原子替换并保留 [MacGPS](https://github.com/chuupiAye/macgps) 备份\\n\\n---\\n\\n## SHA-256 校验值\\n```text\\n\(sampleZipSHA)  MacOverseas-privacy.zip\\n```",
          "assets": [
            {
              "name": "MacOverseas-privacy.zip",
              "url": "https://api.github.com/repos/zhsama/MacOverseas/releases/assets/999001",
              "browser_download_url": "https://github.com/zhsama/MacOverseas/releases/download/privacy-abcdef012345/MacOverseas-privacy.zip",
              "size": 4123456,
              "digest": "sha256:\(sampleZipSHA)"
            },
            {
              "name": "SHA256.txt",
              "url": "https://api.github.com/repos/zhsama/MacOverseas/releases/assets/999002",
              "browser_download_url": "https://github.com/zhsama/MacOverseas/releases/download/privacy-abcdef012345/SHA256.txt",
              "size": 208
            }
          ]
        }
        """
        guard let parsedRelease = AppUpdateReleaseParser.parseGitHubReleaseJSON(Data(sampleReleaseJSON.utf8)) else {
            fatalError("failed to parse valid GitHub release JSON")
        }
        precondition(parsedRelease.version == "1.3.5" && parsedRelease.checksumTrustedByGitHub, "parsed release must trust GitHub digest")
        precondition(parsedRelease.zipAsset?.sha256 == sampleZipSHA && parsedRelease.zipAsset?.apiAssetURL?.contains("/releases/assets/999001") == true, "parsed zip asset must preserve digest and API route")
        precondition(!parsedRelease.notes.contains(sampleZipSHA) && parsedRelease.notes.contains("应用内自动更新") && parsedRelease.notes.contains("MacGPS"), "release notes formatter must strip SHA footer and format markdown cleanly")
        precondition(
            AppUpdateReleaseParser.parseSHA256Sums("\(sampleZipSHA)  MacOverseas-1.3.5-macOS-Universal.zip\n", filename: "MacOverseas-1.3.5-macOS-Universal.zip") == sampleZipSHA,
            "SHA256.txt standard format must parse"
        )
        precondition(
            AppUpdateReleaseParser.parseSHA256Sums("\(sampleZipSHA) *MacOverseas-1.3.5-macOS-Universal.zip\n", filename: "MacOverseas-1.3.5-macOS-Universal.zip") == sampleZipSHA,
            "SHA256.txt binary-star format must parse"
        )
        precondition(AppUpdateReleaseParser.parseSHA256Sums("short  MacOverseas-1.3.5-macOS-Universal.zip", filename: "MacOverseas-1.3.5-macOS-Universal.zip") == nil, "malformed SHA must be rejected")
        precondition(parsedRelease.sha256AssetURL?.hasSuffix("/SHA256.txt") == true, "the fork checksum file must be available")
        for (needle, replacement) in [
            ("zhsama/MacOverseas", "yushu-ing/MacOverseas"),
            ("privacy-abcdef012345", "v1.3.5"),
            ("abcdef0123456789", "1111111111111111"),
            ("MacOverseas 1.3.5", "MacOverseas v1.3.5-beta"),
            ("MacOverseas-privacy.zip", "MacOverseas-1.3.5-macOS-Universal.zip"),
            ("download/privacy-abcdef012345/", "download/privacy-000000000000/"),
            ("repos/zhsama/", "repos/yushu-ing/"),
            ("draft\": false", "draft\": true"),
            ("prerelease\": false", "prerelease\": true")
        ] {
            let invalid = sampleReleaseJSON.replacingOccurrences(of: needle, with: replacement)
            precondition(AppUpdateReleaseParser.parseGitHubReleaseJSON(Data(invalid.utf8)) == nil, "must reject mismatched release: \(replacement)")
        }

        // Real filesystem test: mock signed .app bundles -> zip -> stageVerifiedZip -> RENAME_SWAP -> retired cleanup (zero sudo)
        let updTmpRoot = FileManager.default.temporaryDirectory.appendingPathComponent("MacOverseasUpdaterTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: updTmpRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: updTmpRoot) }

        func buildMockSignedBundle(at dir: URL, version: String, bundleID: String = AppBundleUpdater.expectedBundleID, sign: Bool = true) throws -> URL {
            let appURL = dir.appendingPathComponent("Mac解锁助手.app", isDirectory: true)
            let macOSDir = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
            let helpersDir = appURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
            try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: helpersDir, withIntermediateDirectories: true)
            let trueURL = URL(fileURLWithPath: "/usr/bin/true")
            try FileManager.default.copyItem(at: trueURL, to: macOSDir.appendingPathComponent("MacOverseas"))
            try FileManager.default.copyItem(at: trueURL, to: helpersDir.appendingPathComponent("MacLocationHelper"))
            try FileManager.default.copyItem(at: trueURL, to: helpersDir.appendingPathComponent("MacQwenBridgeHelper"))
            let plistXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict>
            <key>CFBundleIdentifier</key><string>\(bundleID)</string>
            <key>CFBundleName</key><string>Mac解锁助手</string>
            <key>CFBundleExecutable</key><string>MacOverseas</string>
            <key>CFBundlePackageType</key><string>APPL</string>
            <key>CFBundleShortVersionString</key><string>\(version)</string>
            <key>CFBundleVersion</key><string>13</string>
            </dict></plist>
            """
            try plistXML.write(to: appURL.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
            if sign {
                let cs = Process()
                cs.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                cs.arguments = ["--force", "--deep", "--sign", "-", appURL.path]
                cs.standardOutput = Pipe()
                cs.standardError = Pipe()
                try cs.run()
                cs.waitUntilExit()
                precondition(cs.terminationStatus == 0, "mock codesign must succeed")
            }
            return appURL
        }

        func zipBundle(_ appURL: URL, to zipURL: URL) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", appURL.path, zipURL.path]
            p.standardOutput = Pipe()
            p.standardError = Pipe()
            try p.run()
            p.waitUntilExit()
            precondition(p.terminationStatus == 0, "mock ditto zip must succeed")
        }

        let liveDir = updTmpRoot.appendingPathComponent("LiveApps", isDirectory: true)
        let buildDir135 = updTmpRoot.appendingPathComponent("Build135", isDirectory: true)
        let buildDirBadID = updTmpRoot.appendingPathComponent("BuildBadID", isDirectory: true)
        let buildDirUnsigned = updTmpRoot.appendingPathComponent("BuildUnsigned", isDirectory: true)
        for d in [liveDir, buildDir135, buildDirBadID, buildDirUnsigned] {
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        let installedBundle = try buildMockSignedBundle(at: liveDir, version: "1.3.4")
        let fresh135Bundle = try buildMockSignedBundle(at: buildDir135, version: "1.3.5")
        let goodZip = updTmpRoot.appendingPathComponent("MacOverseas-1.3.5-macOS-Universal.zip")
        try zipBundle(fresh135Bundle, to: goodZip)
        let goodZipSHA = try AppUpdateDownloader.sha256OfFile(at: goodZip)
        precondition(AppUpdateReleaseParser.isValidSHA256Hex(goodZipSHA), "computed zip SHA-256 must be 64 hex")

        // Negative security checks: mismatched bundle ID, mismatched version, and unsigned bundle must all be refused
        let badIDBundle = try buildMockSignedBundle(at: buildDirBadID, version: "1.3.5", bundleID: "com.evil.impostor")
        let badIDZip = updTmpRoot.appendingPathComponent("bad-id.zip")
        try zipBundle(badIDBundle, to: badIDZip)
        do {
            _ = try AppBundleUpdater.stageVerifiedZip(badIDZip, expectedVersion: "1.3.5", currentBundleURL: installedBundle)
            fatalError("mismatched CFBundleIdentifier must be rejected")
        } catch AppUpdateError.invalidBundle {}

        do {
            _ = try AppBundleUpdater.stageVerifiedZip(goodZip, expectedVersion: "1.3.9", currentBundleURL: installedBundle)
            fatalError("mismatched target version must be rejected")
        } catch AppUpdateError.invalidBundle {}

        let unsignedBundle = try buildMockSignedBundle(at: buildDirUnsigned, version: "1.3.5", sign: false)
        let unsignedZip = updTmpRoot.appendingPathComponent("unsigned.zip")
        try zipBundle(unsignedBundle, to: unsignedZip)
        do {
            _ = try AppBundleUpdater.stageVerifiedZip(unsignedZip, expectedVersion: "1.3.5", currentBundleURL: installedBundle)
            fatalError("unsigned bundle must fail codesign verification")
        } catch AppUpdateError.signatureInvalid {}

        // Positive end-to-end staging -> RENAME_SWAP -> retired slot check -> lsof cleanup
        let goodZipCopy = updTmpRoot.appendingPathComponent("copy-1.3.5.zip")
        try FileManager.default.copyItem(at: goodZip, to: goodZipCopy)
        let stagedPayload = try AppBundleUpdater.stageVerifiedZip(goodZipCopy, expectedVersion: "1.3.5", currentBundleURL: installedBundle)
        precondition(stagedPayload.lastPathComponent == "payload" && stagedPayload.pathExtension.isEmpty, "staged bundle must not end in .app (Magpie #3965)")
        precondition(AppBundleUpdater.readInfoPlistString(in: stagedPayload, key: "CFBundleShortVersionString") == "1.3.5", "staged payload must contain 1.3.5")

        try AppBundleUpdater.installStaged(stagedPayload, replacing: installedBundle)
        precondition(AppBundleUpdater.readInfoPlistString(in: installedBundle, key: "CFBundleShortVersionString") == "1.3.5", "installed bundle must now be 1.3.5 after RENAME_SWAP")
        let retiredSlot0 = liveDir.appendingPathComponent(".macoverseas-old/0")
        precondition(FileManager.default.fileExists(atPath: retiredSlot0.path), "old running bundle must be retired to .macoverseas-old/0 (Magpie #2362/#8280)")
        precondition(AppBundleUpdater.readInfoPlistString(in: retiredSlot0, key: "CFBundleShortVersionString") == "1.3.4", "retired slot 0 must preserve 1.3.4")
        precondition(!FileManager.default.fileExists(atPath: liveDir.appendingPathComponent(".macoverseas-update").path), "staging dir must be cleaned after swap")

        AppBundleUpdater.cleanupRetiredBundles(near: installedBundle)
        precondition(!FileManager.default.fileExists(atPath: liveDir.appendingPathComponent(".macoverseas-old").path), "unused retired bundle must be cleaned up cleanly when no process runs from it")

        // Stuck detection + relaunch script & admin swap script safety
        precondition(AppBundleUpdater.stuckReason(for: URL(fileURLWithPath: "/private/var/folders/xx/AppTranslocation/ABC/d/Mac解锁助手.app")) == .translocated, "AppTranslocation path must be detected")
        let relaunchScript = AppBundleUpdater.buildRelaunchScript(pid: 4242, bundleURL: URL(fileURLWithPath: "/Applications/Mac's 解锁助手.app"), logURL: URL(fileURLWithPath: "/tmp/relaunch.log"))
        precondition(relaunchScript.contains("kill -0 4242") && relaunchScript.contains("/usr/bin/open -n") && relaunchScript.contains("Mac'\\''s 解锁助手.app") && relaunchScript.contains("exec "), "relaunch script must properly quote, retry open -n, and fall back to exec")
        let adminScript = AppBundleUpdater.buildAdminSwapScript(
            stagedPayloadURL: URL(fileURLWithPath: "/tmp/stage/payload"),
            bundleURL: URL(fileURLWithPath: "/Applications/Mac解锁助手.app"),
            oldSlotURL: URL(fileURLWithPath: "/Applications/.macoverseas-old/0"),
            staleRetiredURLs: [URL(fileURLWithPath: "/Applications/.macoverseas-old/1")]
        )
        precondition(adminScript.contains("/usr/bin/ditto") && adminScript.contains("else /bin/mv") && adminScript.contains("/Applications/.macoverseas-old/1"), "admin swap script must copy safely, roll back on error, and prune stale slots")

        // Trilingual UI & Layout Checks for Header Update Pill + Liquid Glass Update Modal (zh-Hans / ja / en)
        let mockNewRelease = AppUpdateRelease(
            tagName: "v1.3.5",
            version: "1.3.5",
            title: "v1.3.5",
            notes: "更新亮点\n• 支持应用内 SHA-256 校验与原子重启更新",
            releasePageURL: "https://github.com/yushu-ing/MacOverseas/releases/tag/v1.3.5",
            zipAsset: AppUpdateAsset(
                name: "MacOverseas-1.3.5-macOS-Universal.zip",
                browserDownloadURL: "https://github.com/yushu-ing/MacOverseas/releases/download/v1.3.5/MacOverseas-1.3.5-macOS-Universal.zip",
                apiAssetURL: "https://api.github.com/repos/yushu-ing/MacOverseas/releases/assets/999001",
                size: 4_123_456,
                sha256: sampleZipSHA
            ),
            sha256AssetURL: nil,
            sha256AssetAPIURL: nil,
            checksumTrustedByGitHub: true,
            discoveredViaMirror: false
        )
        let mockMirrorOnlyRelease = AppUpdateRelease(
            tagName: "v1.3.5",
            version: "1.3.5",
            title: "v1.3.5",
            notes: "",
            releasePageURL: "https://github.com/yushu-ing/MacOverseas/releases/tag/v1.3.5",
            zipAsset: nil,
            sha256AssetURL: nil,
            sha256AssetAPIURL: nil,
            checksumTrustedByGitHub: false,
            discoveredViaMirror: true
        )

        let assertNoModalButtonTruncation: (AppLanguage, String) -> Void = { lang, stateLabel in
            guard let body = app.overlay?.body else { fatalError("expected update modal overlay for \(stateLabel) in \(lang)") }
            for btn in collectSubviews(of: LaunchActionButton.self, inside: body) {
                guard !btn.title.isEmpty else { continue }
                let font = btn.font ?? NSFont.systemFont(ofSize: 13, weight: .medium)
                let tw = ceil((btn.title as NSString).size(withAttributes: [.font: font]).width)
                let iconW = btn.image?.size.width ?? 0
                let gap: CGFloat = (btn.image != nil && !btn.title.isEmpty) ? 5 : 0
                let availW = btn.bounds.width - 20 - iconW - gap
                precondition(tw <= availW + 1, "update modal button truncated in \(lang) [\(stateLabel)]: '\(btn.title)' needs \(tw)px > \(availW)px (width=\(btn.bounds.width))")
            }
        }

        for (lang, pref) in [(AppLanguage.zhHans, AppLanguagePreference.zhHans), (.ja, .ja), (.en, .en)] {
            app.setLanguagePreference(pref)
            app.updater.skippedVersion = nil
            app.updater.mirrorPrefix = ""
            app.testStuckReasonOverride = nil

            // 1) Header pill alongside BOTH statusBadge AND routeGuideButton on 27.3+ China Mac (tightest width scenario!)
            app.apply(snapshot: qwenCHLocked, confirmed: [])
            app.updater.setTestState(.available(mockNewRelease))
            rootView.layoutSubtreeIfNeeded()
            let pills = collectSubviews(of: LaunchActionButton.self, inside: rootView).filter { !$0.isHidden && $0.frame.origin.y == 80 }
            precondition(pills.count == 2, "expected both routeGuideButton and updatePillButton visible at y=80 in \(lang), got \(pills.count)")
            let sortedPills = pills.sorted { $0.frame.minX < $1.frame.minX }
            precondition(sortedPills[0].frame.maxX + 4 <= sortedPills[1].frame.minX, "routeGuideButton and updatePillButton overlap in \(lang)")
            precondition(sortedPills[1].frame.maxX <= 424, "updatePillButton overflows into recoveryButton zone in \(lang): maxX=\(sortedPills[1].frame.maxX)")
            for pill in sortedPills {
                let f = pill.font ?? NSFont.systemFont(ofSize: 10.5, weight: .semibold)
                let tw = ceil((pill.title as NSString).size(withAttributes: [.font: f]).width)
                let avail = pill.bounds.width - 20 - (pill.image?.size.width ?? 0) - 5
                precondition(tw <= avail + 1, "header y=80 pill truncated in \(lang): '\(pill.title)' needs \(tw)px > \(avail)px")
            }

            // 2) Modal states zero truncation check
            app.updater.setTestState(.upToDate(currentVersion: appVersionString, checkedAt: Date()))
            app.openUpdateModal(triggerCheck: false)
            assertNoModalButtonTruncation(lang, "upToDate")

            app.updater.setTestState(.available(mockNewRelease))
            assertNoModalButtonTruncation(lang, "available")

            app.testStuckReasonOverride = .translocated
            app.openUpdateModal(triggerCheck: false)
            assertNoModalButtonTruncation(lang, "available-stuck")
            app.testStuckReasonOverride = nil

            app.updater.setTestState(.available(mockMirrorOnlyRelease))
            assertNoModalButtonTruncation(lang, "available-mirrorOnly")

            app.updater.setTestState(.downloading(release: mockNewRelease, step: .downloading, doneBytes: 1_800_000, totalBytes: 4_123_456, bytesPerSecond: 1_250_000))
            assertNoModalButtonTruncation(lang, "downloading")

            app.updater.setTestState(.readyToInstall(release: mockNewRelease, stagedURL: stagedPayload, bundleURL: installedBundle))
            assertNoModalButtonTruncation(lang, "readyToInstall")

            app.updater.setTestState(.failed(message: AppUpdateError.checksumMismatch(mirrorUsed: "https://m.example/").localizedDescription, release: mockNewRelease, mirrorUsed: "https://m.example/", canRetryDirect: true))
            assertNoModalButtonTruncation(lang, "failed-mirror")

            // 3) Skipping available version hides header pill cleanly
            app.updater.setTestState(.available(mockNewRelease))
            app.updater.skipCurrentAvailableVersion()
            precondition(!app.updater.shouldShowHeaderPill, "skipping v1.3.5 must hide header update pill in \(lang)")

            app.updater.setTestState(.upToDate(currentVersion: appVersionString, checkedAt: Date()))
            click(lang == .zhHans ? "好的" : "OK")

            // 4) Touyin-website-style About Author modal (single Xiaoyu avatar + Bilibili UP badge + topics + full-width 4-col social dock + Yushu Shop amber banner + action pills)
            app.showAbout()
            guard let aboutBody = app.overlay?.body else { fatalError("expected Touyin-style About modal in \(lang)") }
            aboutBody.layoutSubtreeIfNeeded()
            precondition(aboutBody.frame.width == 616 && aboutBody.frame.height == 372, "About modal must fit 700x396 main window cleanly at 616x372 in \(lang)")
            let avatarBtns = collectSubviews(of: AboutAvatarButton.self, inside: aboutBody)
            let biliBadges = collectSubviews(of: AboutBiliBadgeView.self, inside: aboutBody)
            let topicPills = collectSubviews(of: AboutTopicPillView.self, inside: aboutBody)
            let shopBtns = collectSubviews(of: AboutShopBannerButton.self, inside: aboutBody)
            let dockBtns = collectSubviews(of: AboutSocialDockButton.self, inside: aboutBody)
            let linkRows = collectSubviews(of: AboutLinkRowButton.self, inside: aboutBody)
            let aboutTexts = collectSubviews(of: NSTextField.self, inside: aboutBody).map(\.stringValue).joined(separator: "\n")
            precondition(avatarBtns.count == 1 && biliBadges.count == 1 && topicPills.count == 2 && shopBtns.count == 1 && dockBtns.count == 4 && linkRows.isEmpty, "About modal must render single Xiaoyu avatar, 1 Bilibili UP badge, 2 topic pills, 4 social dock buttons, 1 Yushu Shop banner and 0 legacy link rows in \(lang)")
            precondition(!aboutTexts.contains("橘皮阿一") && !aboutTexts.contains("Chuupiayi") && !aboutTexts.contains("sanvalleys"), "About modal must not contain removed Chuupiayi name or contact info in \(lang)")
            precondition(aboutTexts.contains("UID: 82363089"), "About modal must show Xiaoyu UID in \(lang)")
            assertNoModalButtonTruncation(lang, "about")
            for badge in biliBadges {
                precondition(badge.badgeDisplayWidth >= badge.badgeNeededWidth, "About Bilibili UP badge truncated in \(lang): \(badge.badgeNeededWidth)px > \(badge.badgeDisplayWidth)px")
            }
            for topic in topicPills {
                precondition(topic.topicDisplayWidth >= topic.topicNeededWidth, "About topic pill truncated in \(lang): \(topic.topicNeededWidth)px > \(topic.topicDisplayWidth)px")
            }
            for shop in shopBtns {
                precondition(shop.shopTitleDisplayWidth >= shop.shopTitleNeededWidth, "About shop banner title truncated in \(lang): \(shop.shopTitleNeededWidth)px > \(shop.shopTitleDisplayWidth)px")
                precondition(shop.shopTagDisplayWidth >= shop.shopTagNeededWidth, "About shop banner tag truncated in \(lang): \(shop.shopTagNeededWidth)px > \(shop.shopTagDisplayWidth)px")
                precondition(shop.shopDomainDisplayWidth >= shop.shopDomainNeededWidth, "About shop banner domain truncated in \(lang): \(shop.shopDomainNeededWidth)px > \(shop.shopDomainDisplayWidth)px")
                precondition(shop.shopSubDisplayWidth >= shop.shopSubNeededWidth, "About shop banner subtitle truncated in \(lang): \(shop.shopSubNeededWidth)px > \(shop.shopSubDisplayWidth)px")
                precondition(shop.shopCTADisplayWidth >= shop.shopCTANeededWidth, "About shop banner CTA truncated in \(lang): \(shop.shopCTANeededWidth)px > \(shop.shopCTADisplayWidth)px")
            }
            for dock in dockBtns {
                precondition(dock.dockTitleDisplayWidth + 1 >= dock.dockTitleNeededWidth, "About social dock title truncated in \(lang): \(dock.dockTitleNeededWidth)px > \(dock.dockTitleDisplayWidth)px")
                precondition(dock.dockSubDisplayWidth + 1 >= dock.dockSubNeededWidth, "About social dock subtitle truncated in \(lang): \(dock.dockSubNeededWidth)px > \(dock.dockSubDisplayWidth)px")
            }
            let actionButtons = collectSubviews(of: LaunchActionButton.self, inside: aboutBody)
                .filter { $0.frame.minY >= 295 }
                .sorted { $0.frame.minX < $1.frame.minX }
            precondition(actionButtons.count == 4, "About modal bottom action strip must render 4 pills in \(lang), got \(actionButtons.count)")
            for i in 1..<actionButtons.count {
                precondition(actionButtons[i].frame.minX >= actionButtons[i - 1].frame.maxX + 6, "About bottom action pills overlapped in \(lang)")
            }
            dockBtns[0].performClick(nil)
            precondition(board.string(forType: .string) == LocalSystemInspector.authorWechatAccount, "About WeChat dock must copy 小宇黑科技")
            dockBtns[3].performClick(nil)
            precondition(board.string(forType: .string) == LocalSystemInspector.authorQQNumber, "About QQ dock must copy 1362771823")
            app.lastOpenedExternalURL = nil
            avatarBtns[0].performClick(nil)
            precondition(app.lastOpenedExternalURL == LocalSystemInspector.authorBilibiliURL, "Clicking Xiaoyu avatar in About modal must open Bilibili profile in \(lang)")
            app.lastOpenedExternalURL = nil
            actionButtons[0].performClick(nil)
            precondition(app.lastOpenedExternalURL == LocalSystemInspector.projectHomeURL, "Clicking GitHub pill in About modal must open project repo in \(lang)")
            app.lastOpenedExternalURL = nil
            actionButtons[1].performClick(nil)
            precondition(app.lastOpenedExternalURL == LocalSystemInspector.studioWebsiteURL, "Clicking Studio Website pill in About modal must open yushu.ing in \(lang)")
            actionButtons[2].performClick(nil)
            precondition(board.string(forType: .string) == LocalSystemInspector.authorFeedbackEmail, "About email pill must copy hi@yushu.ing in \(lang)")
            click(lang == .zhHans ? "关闭" : (lang == .ja ? "閉じる" : "Close"))

            // 5) Star Support modal -> Software Idea / Request modal (jpay38324@yushu.ing): zero truncation, copy email, pre-filled mailto URL & back to Star Support
            app.showStarSupportModal(context: .manualSupport)
            guard let starBody = app.overlay?.body else { fatalError("expected Star Support modal in \(lang)") }
            starBody.layoutSubtreeIfNeeded()
            precondition(starBody.frame.width == 456 && starBody.frame.height == 334, "Star Support modal must render at 456x334 with idea submission strip in \(lang)")
            let starIdeaRows = collectSubviews(of: AboutLinkRowButton.self, inside: starBody)
            precondition(starIdeaRows.count == 1 && starIdeaRows[0].rowMeta.contains(LocalSystemInspector.ideaSubmissionEmail), "Star Support modal must expose software idea row with jpay38324@yushu.ing in \(lang)")
            precondition(starIdeaRows[0].titleDisplayWidth >= starIdeaRows[0].titleNeededWidth, "Star Support idea row title truncated in \(lang): '\(starIdeaRows[0].rowTitle)' needs \(starIdeaRows[0].titleNeededWidth)px > \(starIdeaRows[0].titleDisplayWidth)px")
            precondition(starIdeaRows[0].metaDisplayWidth >= starIdeaRows[0].metaNeededWidth, "Star Support idea row meta truncated in \(lang): '\(starIdeaRows[0].rowMeta)' needs \(starIdeaRows[0].metaNeededWidth)px > \(starIdeaRows[0].metaDisplayWidth)px")
            starIdeaRows[0].performClick(nil)
            guard let ideaBody = app.overlay?.body else { fatalError("expected Idea Submission modal in \(lang)") }
            ideaBody.layoutSubtreeIfNeeded()
            precondition(ideaBody.frame.width == 452 && ideaBody.frame.height == 248, "Idea Submission modal must render at 452x248 in \(lang)")
            assertNoModalButtonTruncation(lang, "idea-submission")
            let copyIdeaBtn = findButton(lang == .zhHans ? "复制邮箱" : (lang == .ja ? "メールコピー" : "Copy Email"), inside: ideaBody)!
            copyIdeaBtn.performClick(nil)
            precondition(board.string(forType: .string) == LocalSystemInspector.ideaSubmissionEmail, "Idea Submission copy button must copy jpay38324@yushu.ing in \(lang)")
            app.lastOpenedExternalURL = nil
            let sendIdeaBtn = findButton(lang == .zhHans ? "打开邮件发送" : (lang == .ja ? "メールで送る" : "Send via Mail"), inside: ideaBody)!
            sendIdeaBtn.performClick(nil)
            precondition(app.lastOpenedExternalURL?.hasPrefix("mailto:\(LocalSystemInspector.ideaSubmissionEmail)?subject=") == true, "Idea Submission send button must open pre-filled mailto:jpay38324@yushu.ing in \(lang), got \(app.lastOpenedExternalURL ?? "nil")")
            let backIdeaBtn = findButton(lang == .zhHans ? "返回" : (lang == .ja ? "戻る" : "Back"), inside: ideaBody)!
            backIdeaBtn.performClick(nil)
            precondition(app.overlay?.body.frame.width == 456 && app.overlay?.body.frame.height == 334, "Idea Submission back button must return to 456x334 Star Support modal in \(lang)")
            click(lang == .zhHans ? "关闭" : (lang == .ja ? "閉じる" : "Close"))

            // 6) Issue #37: Apple Silicon AuxKC residual RegionSpoof badge + Recovery card + AuxKC cleanup modal (zh/ja/en)
            let auxKCResidualSnap = makeSnapshot(
                region: .spoofedByKext(code: "LL/A"),
                hasSpoofKext: true,
                regionSpoofAuxKCResidual: true,
                countrydLocked: false
            )
            app.apply(snapshot: auxKCResidualSnap, confirmed: [])
            rootView.layoutSubtreeIfNeeded()
            let expectedSpoofBadge = lang == .zhHans ? "已伪装 LL/A" : (lang == .ja ? "偽装済 LL/A" : "Spoofed LL/A")
            let forbiddenNativeBadge = lang == .zhHans ? "外版 LL/A" : (lang == .ja ? "グローバル LL/A" : "Global LL/A")
            let topFields = collectSubviews(of: NSTextField.self, inside: rootView)
            precondition(topFields.contains { $0.stringValue.contains(expectedSpoofBadge) }, "AuxKC residual must display '\(expectedSpoofBadge)' badge in \(lang)")
            precondition(!topFields.contains { $0.stringValue.contains(forbiddenNativeBadge) }, "AuxKC residual must NOT falsely display '\(forbiddenNativeBadge)' in \(lang)")
            click(lang == .zhHans ? "安全回退" : (lang == .ja ? "安全な復元" : "Restore"))
            guard let recBody = app.overlay?.body else { fatalError("expected Recovery modal for AuxKC residual in \(lang)") }
            let recFields = collectSubviews(of: NSTextField.self, inside: recBody)
            precondition(recFields.contains { $0.stringValue.contains("AuxKC") }, "Recovery modal must explain AuxKC residual in \(lang)")
            let auxBtnTitle = lang == .zhHans ? "清理区码缓存残留（AuxKC）" : (lang == .ja ? "AuxKC 残留をクリーンアップ" : "Clean Up RegionSpoof AuxKC")
            let auxBtn = findButton(auxBtnTitle, inside: recBody)
            precondition(auxBtn != nil, "Recovery modal must show '\(auxBtnTitle)' button in \(lang)")
            assertNoModalButtonTruncation(lang, "recovery-auxkc-residual")
            auxBtn!.performClick(nil)
            guard let auxModalBody = app.overlay?.body else { fatalError("expected AuxKC cleanup modal in \(lang)") }
            assertNoModalButtonTruncation(lang, "auxkc-cleanup-modal")
            let auxDetailFields = collectSubviews(of: NSTextField.self, inside: auxModalBody)
            precondition(auxDetailFields.contains { $0.stringValue.contains("/Library/Extensions/RegionSpoof.kext") && $0.stringValue.contains("csrutil enable") }, "AuxKC cleanup modal must include kext path and Recovery csrutil enable guidance in \(lang)")
            let copyRebuildTitle = lang == .zhHans ? "复制终端清理命令" : (lang == .ja ? "再構築コマンドをコピー" : "Copy Rebuild Cmd")
            let copyRebuildBtn = findButton(copyRebuildTitle, inside: auxModalBody)!
            copyRebuildBtn.performClick(nil)
            precondition(board.string(forType: .string) == RegionSpoofParser.auxKCRebuildShellCommand, "AuxKC cleanup copy button must copy '\(RegionSpoofParser.auxKCRebuildShellCommand)' in \(lang)")
            let backAuxBtn = findButton(lang == .zhHans ? "返回" : (lang == .ja ? "戻る" : "Back"), inside: auxModalBody)!
            backAuxBtn.performClick(nil)
            precondition(app.overlay != nil && findButton(auxBtnTitle, inside: app.overlay!.body) != nil, "AuxKC cleanup Back button must return to Recovery modal in \(lang)")
            click(lang == .zhHans ? "关闭" : (lang == .ja ? "閉じる" : "Close"))
        }
        app.setLanguagePreference(.zhHans)

        print("PASS: all-in-one SHA-256 verification, RegionSpoof parser, built-in location/CH-A flows, star milestone flows, auto-updater (semver/mirror/SHA-256/RENAME_SWAP/relaunch/trilingual UI), trilingual (zh/ja/en) i18n/layout checks, and 8-tile 4x2 (incl. QwenBridge) + header recovery UI tests passed.")
        print("PASS: centered transforms, loading states, immediate result visibility, modal replacement and synchronous hit testing.")
    }
}
#endif
