<div align="center">

<p>
  <a href="https://shop.xiaoyu.ing/?utm_source=github&amp;utm_medium=readme_top&amp;utm_campaign=macoverseas&amp;utm_content=en"><picture><source
    media="(prefers-color-scheme: dark)" srcset="assets/studio/shop.svg#dark" /><img
    src="assets/studio/shop.svg" width="20%" height="76" alt="Yushu Shop · AI Subscriptions &amp; Community" /></picture></a><a href="assets/qr-wechat.png"><picture><source
    media="(prefers-color-scheme: dark)" srcset="assets/studio/wechat.svg#dark" /><img
    src="assets/studio/wechat.svg" width="16%" height="76" alt="WeChat · QR Code" /></picture></a><a href="https://space.bilibili.com/82363089"><picture><source
    media="(prefers-color-scheme: dark)" srcset="assets/studio/bilibili.svg#dark" /><img
    src="assets/studio/bilibili.svg" width="16%" height="76" alt="Bilibili · @xiaoyuboi" /></picture></a><a href="https://x.com/xiaoyuboi"><picture><source
    media="(prefers-color-scheme: dark)" srcset="assets/studio/x.svg#dark" /><img
    src="assets/studio/x.svg" width="16%" height="76" alt="X · @xiaoyuboi" /></picture></a><a href="https://github.com/yushu-ing/.github/blob/main/profile/QQ.md"><picture><source
    media="(prefers-color-scheme: dark)" srcset="assets/studio/qq.svg#dark" /><img
    src="assets/studio/qq.svg" width="16%" height="76" alt="QQ · Channel &amp; Contact" /></picture></a><a href="https://t.me/xiaoyu_tech"><picture><source
    media="(prefers-color-scheme: dark)" srcset="assets/studio/telegram.svg#dark" /><img
    src="assets/studio/telegram.svg" width="16%" height="76" alt="Telegram · @xiaoyu_tech" /></picture></a>
</p>

<img src="assets/icon.png" alt="MacOverseas (Mac解锁助手) — macOS Apple Ecosystem Unlock App Icon" width="96" />

# MacOverseas

<p>
  <a href="README.md">简体中文</a> · <a href="README.ja.md">日本語</a> · <b>English</b>
</p>

**[Privacy fork](https://github.com/zhsama/MacOverseas/releases/latest)** · [DMG](https://github.com/zhsama/MacOverseas/releases/latest/download/MacOverseas-privacy.dmg) · [ZIP](https://github.com/zhsama/MacOverseas/releases/latest/download/MacOverseas-privacy.zip) · [Checksums](https://github.com/zhsama/MacOverseas/releases/latest/download/SHA256.txt)<br>
<sub>The blue button below downloads the upstream build.</sub>

**Native macOS cross-region Apple ecosystem diagnostics & unlock launchpad.**

Diagnose &amp; unlock **Apple Intelligence** · **ChatGPT Extension** · **Any AI for Siri (27.3)** · **Apple News** · **Global Maps** · **Spotlight &amp; Weather** · **iCloud+ Private Relay** · **TV+**<br>
<sub>Password-free read-only check on launch · Built-in location &amp; region engine · AI features require Apple Silicon (Intel supports the other 5 SIP-free features)</sub>

<p>
  <img src="https://img.shields.io/badge/macOS-13%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-2563EB?style=flat-square" alt="Universal 2" />
  <img src="https://img.shields.io/badge/Version-v1.4.8-EA580C?style=flat-square" alt="Version v1.4.8" />
  <img src="https://img.shields.io/badge/License-GPL--3.0%20%2F%20Apache--2.0-16A34A?style=flat-square" alt="License GPL-3.0 / Apache-2.0" />
</p>

<p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/holiday-christmas-en.svg#dark" />
    <img src="assets/holiday-christmas-en.svg" alt="Merry Christmas 2026 · Warm Holiday Wishes from Yushu Studio" width="520" />
  </picture>
</p>

<p>
  <a href="https://github.com/yushu-ing/MacOverseas/releases/download/v1.4.8/MacOverseas-1.4.8-macOS-Universal.dmg"><img src="assets/btn-download-en.png" alt="Download Latest Release v1.4.8 (Universal 2 DMG)" width="368" /></a>
</p>

[📦 All Releases / ZIP](https://github.com/yushu-ing/MacOverseas/releases) · [🌐 Web Guide](https://yushu-ing.github.io/MacOverseas/) · [🌍 Who Is It For?](#who-is-macoverseas-for) · [✨ 8 Scenarios](#8-launchpad-scenarios--one-click-restore) · [🚀 Quick Start](#quick-start) · [🛡 Permissions & Privacy](#permissions-risks-and-privacy) · [💬 Feedback](#feedback-and-community)

<img src="assets/preview-home-en.png" alt="MacOverseas English Launchpad: 8 cross-region Apple features, Any AI for Siri, toolbar EN switch, Restore and Fix with AI" width="760" />

</div>

## Who Is MacOverseas For?

1. **Mac users outside the US / UK / CA / AU** *(Europe/EU, Japan, South Korea, Hong Kong, Taiwan, Singapore, New Zealand, and worldwide)*  
   Apple News & News+ are restricted to just 4 countries (**US, UK, Canada, Australia**). MacOverseas unlocks **Apple News** and other region-gated Apple services in one click **while keeping your native macOS UI language — with ZERO SIP changes and ZERO kernel extensions**.
2. **China Mainland (`CH/A`) Macs & travelers / expats in China**  
   Instant read-only diagnostics for hardware region codes, `countryd` Wi-Fi location locks, 6-axis proxy purity, 13% Apple Intelligence model-download stall rescue, Global Apple Maps (removing the AutoNavi/Amap lock & restoring 3D / Look Around), **Any AI for Siri** (zero-SIP Qwen-track bridge on `macOS 27.3 (26C62)` only), and guided **half-SIP (`csrutil enable --without kext`) + `RegionSpoof.kext`** Apple Intelligence / ChatGPT Extension unlocking (Apple Silicon `CH/A` only — works on `macOS 15.1–27.3.1+`).
3. **Security & Trust Boundaries Up Front**  
   - **100% read-only & password-free on launch** — no background daemon on startup, no telemetry, no analytics or ad SDKs.
   - **Non-China Macs NEVER modify SIP or install any kext** — only China Mainland (`CH/A`) Macs explicitly clicking the Apple Intelligence hardware unlock touch `RegionSpoof.kext`.
   - **One-click Restore (`⌘0`)** — backs up original location and `countryd` settings automatically before the first change so you can cleanly revert anytime (and prep for macOS updates).

> [!IMPORTANT]
> **macOS says the app "is damaged" or "cannot verify the developer" on first launch?**  
> MacOverseas is free, open-source, and signed locally with an Ad-hoc signature (no paid Apple Developer notarization), so Gatekeeper blocks first launch. **Starting with macOS 15, right-click → Open alone no longer bypasses this.** Use either method once:
> - **Option 1 (Terminal, fastest):** Drag the app into `Applications`, then copy and run this exact command (Finder displays `MacOverseas` in English macOS, while the underlying `.app` folder name is `Mac解锁助手.app`):
>   ```sh
>   xattr -dr com.apple.quarantine /Applications/Mac解锁助手.app
>   ```
> - **Option 2 (System Settings):** Double-click once and click **Done**, then open **System Settings → Privacy & Security**, scroll to the bottom, click **Open Anyway**, and authenticate.
> - **Upgrading from older `Mac外区伴侣.app`:** Simply replace the old app — existing settings and system backups carry over automatically. If you enabled desktop AI auto-paste (`⌘V`), toggle `MacOverseas` off and back on under **Privacy & Security → Accessibility**.

---

## Interface Preview

<table>
  <tr>
    <td align="center" width="33%">
      <img src="assets/preview-qwenbridge.png" alt="Any AI for Siri: Zero-SIP bridge on macOS 27.3 (26C62) connecting Siri to Claude, DeepSeek, GPT, and Gemini" width="100%" /><br />
      <sub><b>Any AI for Siri (No SIP · 27.3 Only)</b><br />Claude · DeepSeek · GPT · Gemini &amp; Image</sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/preview-purity.png" alt="6-axis network purity diagnostics and Apple CDN 13% stall fix" width="100%" /><br />
      <sub><b>6-Axis Network Purity (⌘K)</b><br />Egress consistency · Leak check · 13% stall fix</sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/preview-rollback.png" alt="Safe Restore and macOS update preparation" width="100%" /><br />
      <sub><b>Safe Restore &amp; Update Prep (⌘0)</b><br />Restore location/country · Remove bridge/kext</sub>
    </td>
  </tr>
</table>

---

## 8 Launchpad Scenarios + One-Click Restore

Stop disabling SIP just to open Apple News or Global Maps, and stop breaking Siri with fragile legacy `wloc` MITM certificates:

| Scenario | System Requirements | How It Works | Disable SIP? |
|---|---|---|---|
| **Apple Intelligence** | **Apple Silicon only (no Intel)** + **macOS 15.1+** (CN/JA **15.4+**, incl. **`27.3.1+`**) | For `CH/A` Macs: built-in **half-SIP (`--without kext`) + `enableMacosAI`** (`LL/A` spoof) + overseas location lock + overseas Apple Account + TUN/PCC proxy (also the recommended `27.3.1+` `CH/A` AI route) | Only `CH/A` (half-SIP `--without kext`); **No on overseas Macs** |
| **ChatGPT Extension** | **Apple Silicon only (no Intel)** + **macOS 15.2+** (incl. **`27.3.1+`**) | Requires Apple Intelligence + OpenAI-supported egress node (avoid HK/CN) + TUN routing | Same as above |
| **Any AI for Siri** | **Apple Silicon** + **`macOS 27.3 (26C62)` only** *(blocked on `27.3.1+`, even with SIP off)* | Zero-SIP local bridge turning macOS 27.3's China Qwen Siri extension into **Claude / DeepSeek / GPT / Gemini / any custom OpenAI or Anthropic model** with real-time SSE streaming. Local authorization only. Disabled or unknown requests are rejected locally. **Trade-off:** requires the China region track (pauses Apple News, Global Maps & native ChatGPT — see FAQ below for overseas workaround & open research call) | **No SIP changes** |
| **Apple News & News+** | macOS 13+ | Built-in US region & location switch (keeps your native UI language) + US/GB/CA/AU egress check | **No SIP changes** |
| **Global Maps & 3D** | macOS 13+ | Built-in overseas location lock unlocking Global Apple Maps, 3D buildings, Look Around & transit (removes AutoNavi lock) | **No SIP changes** |
| **Spotlight & Weather** | macOS 13+ | Overseas system region & `countryd` + proxy routing for `*.smoot.apple.com` | **No SIP changes** |
| **iCloud+ Private Relay** | macOS 13+ | Non-GCBD overseas iCloud+ primary account + proxy rules for `mask.icloud.com` / `*.apple-dns.net` | **No SIP changes** |
| **TV+ & Media** | macOS 13+ | Switch only **Media & Purchases** to an overseas Apple Account (keep main iCloud; mind Apple's 90-day cooldown) | **No SIP changes** |

- **Header Action — `Restore` (`⌘0`)**: One-click rollback of location/`countryd`, map caches, Qwen Bridge, and optional `RegionSpoof.kext` before macOS / Beta upgrades (**No SIP changes**).
- **Header Action — `Fix with AI` (`⇧⌘P`)**: Packages your redacted environment snapshot & pending steps into a prompt for your installed desktop or web AI assistant (never auto-sends).

> [!TIP]
> **Works seamlessly with [MacGPS](https://github.com/chuupiAye/macgps):** Use **MacOverseas** for daily cross-region diagnostics and one-click unlocks; click **`MacGPS`** (`⌘L`) in the toolbar whenever you need interactive map pinning, GCJ-02 correction, or Apple/Google/Amap link parsing. Both apps share the exact same original restore backup at `/var/db/mac-location-preferences-probe/`.

---

## Quick Start

1. Download the latest `MacOverseas-1.4.8-macOS-Universal.dmg` using the button above (or grab the `.zip` + SHA-256 checksums on **[Releases](https://github.com/yushu-ing/MacOverseas/releases)**) and drag the app into `Applications`.
2. Approve first launch using the Gatekeeper steps above. MacOverseas immediately runs a **password-free, read-only check** showing your hardware region (`CH/A` / spoofed / overseas), macOS compatibility, 6-axis network purity, and status of all 8 tiles.
3. **Switching Languages:** MacOverseas automatically follows your macOS language (defaulting to **English** for all non-Chinese/Japanese locales). Open **`…` → Language** (or **Actions → Language** in the menu bar) anytime to hot-switch between **English / 简体中文 / 日本語** or return to **Follow System** without restarting.
4. **Unlocking Apple News / Global Maps / Spotlight & Weather (Zero SIP):** Just click the tile and follow the one-click region/location prompt — no SIP changes, no kexts, and your macOS UI stays in your language.
5. **China `CH/A` Apple Intelligence & ChatGPT Extension (incl. `macOS 27.3.1+` half-SIP route; Apple Silicon only):** Open the **Apple Intelligence** tile (or click **Overseas Unlock** from the `27.3.1+` notice) for the guided 3-step **half-SIP** Recovery Mode flow (`csrutil enable --without kext` — narrow kext exception only, not full SIP disable), then click **Install Region Unlock**. Need proxy rule help? Press `⇧⌘P` (**Fix with AI**) to hand a redacted diagnostic prompt to ChatGPT, Claude, Gemini, Cursor, or any local AI.

---

## Key Highlights

- **Read-Only Diagnostics + 6-Axis Purity + 13% Stall Rescue:** Detects Apple Silicon (including under Rosetta), macOS version/Beta, 3-state hardware region code, `eligibilityd` (`GREYMATTER` / `AMERICIUM` / `BEMBIDION`), `countryd` locks, and legacy `wloc` HTTPS MITM interception. Click **`Purity`** (`⌘K`) for a `0–100` egress score and one-click `DOMAIN-SUFFIX,cdn-apple.com,DIRECT` rule to stop Apple Intelligence model downloads from stalling at 13%.
- **Native Trilingual UI (`English` / `简体中文` / `日本語`) + Global AI Handoff (`⇧⌘P`):** Automatically orders ChatGPT, Claude, Gemini, Grok, and Perplexity first in English/Japanese modes, writes redacted handoff prompts locally (`0600`), and supports deep links or optional `⌘V` paste (**never auto-sends**).
- **Hardened Execution Boundary:** All bundled location, Qwen Bridge, and `enableMacosAI` binaries/scripts have build-time pinned SHA-256 digests verified before and after privilege elevation, reject symlinks and unexpected files, and install China kext boot loaders under root-owned `/Library/Application Support/MacOverseas/` (never writable `/usr/local/bin`).

---

## Frequently Asked Questions (FAQ)

<details>
<summary>Click to expand: Troubleshooting, research notes & safety FAQ (macOS 27.3.1+ Qwen Bridge System Root TLS block / No-CN-phone sign-in / Why native ChatGPT can't be swapped zero-SIP yet & call for contributors / Apple News "Feed Unavailable" / ChatGPT sign-in / Does rebooting reset it / Overseas & Japan Mac safety / "Details…" missing / Legacy uchg unlock failure / iPhone & iPad support / External SSD / Warranty / Timezone / macOS updates)</summary>

- **Why does "Any AI for Siri (Qwen Bridge)" fail sign-in (`Code 4`) or report Siri unavailable after updating to `macOS 27.3.1 (26C91)`+?**
  - **Confirmed OS-level change (#35):** Starting in `macOS 27.3.1 (26C91)` and `iOS 27.3.1 (24C101)` (released Dec 21, 2026), Apple updated `com.apple.anvil` (`HTTPClient`) to strictly require TLS chains anchored to a built-in read-only **System Root** (`Rejecting TLS chain not anchored to a system root`, error `-999`). Even when the local CA is trusted in System Keychain and the WebView sign-in sheet succeeds, both OAuth token exchange (`SiriPreferenceExtension` → `oauth2-open.qianwen.com`) and post-login Siri inference (`BlackPowderInferenceExtension` → `prod-yabuli.qianwen.com`) are rejected by the OS.
  - **Honest boundary, SIP-off note & `27.3.1+` solution:** `SystemRootCertificates.keychain` is protected by SSV and SIP, so **neither an app update nor simply disabling SIP (`csrutil disable`) makes a local CA count as a built-in System Root** (breaking SSV or disabling AMFI breaks macOS OTA updates and Apple Intelligence PCC and will never be shipped here; Zero-SIP Qwen Bridge works **only on `macOS 27.3 (26C62)`**). (1) If you already installed the bridge before updating to `27.3.1+`, click **Stop & Remove** in Bridge Settings or **Restore (`⌘0`)** to return to official Qwen; (2) **do not downgrade to `27.3`** (`27.3.1` patches critical BoringSSL security issues including `CVE-2026-114015`); (3) **Upgrading a pre-`27.3` China Apple Silicon Mac to exact `27.3 (26C62)`:** the **Apple Intelligence OS selector → macOS 27.3** and **Any AI for Siri (`27.3 Only`)** notices include a built-in **Download 27.3** launcher that runs Apple's official `softwareupdate --fetch-full-installer --full-installer-version 27.3 --launch-installer` in Terminal (~18 GB, auto-launches the installer; turn off **Install macOS updates** afterward to stay on `27.3`); (4) **`macOS 27.3.1+` `CH/A` solution:** use the **Apple Intelligence** tile's built-in **half-SIP (`csrutil enable --without kext`, not full SIP off) + `RegionSpoof`** route to switch to the overseas track (`LL/A`) and run Global Apple Intelligence + native ChatGPT without relying on local-CA MITM.
- **Can I use "Any AI for Siri" without a China Mainland (`+86`) phone number? And how can overseas Macs try it right now?**  
  - The extension keeps its Qwen name. The bridge handles authorization, account labels and locally generated images on this Mac. It rejects external tokens, official Qwen sign-in and other image URLs. Disable the bridge to use official sign-in. These rules cover only requests reaching the bridge. Other system and app connections are outside its control.
  - Keep your original keys available before upgrading. Re-enter them and explicitly save. The service discards legacy plaintext settings only after verifying the new System Keychain entry. The app then removes this user's entire legacy key cache. Cancelling administrator approval leaves keys untouched. If later setup fails, the new entry may already exist. Existing domain mappings stay local on a failed update. Retry or remove the bridge.
  - Saving replaces the active profile, restarts the service and clears conversation and image memory. The service reads the System Keychain on startup. Other local processes and users may be able to consume your API quota through the loopback port. Avoid enabling it on untrusted shared Macs.
  - **Temporary Zero-SIP Workaround for Overseas Macs (`LL/A`, `J/A`, EU, etc. on `macOS 27.3 (26C62)` only):** Per macOS 27.3's `OSEligibility` (`ChinaPolicy`), a non-China Mac enters the Qwen track **without disabling SIP** when both `countryd` location is locked to `CN` and **Media & Purchases** billing is set to `CN` (or signed out), followed by a reboot — and Apple's `ChinaAILanguages` allowlist natively permits English macOS (`en-US`, `en-GB`, `en-AU`, `en-CA`, etc.). Pair that with **Instant Local Sign-In** above to route Siri to Claude/DeepSeek/Gemini/GPT. **Honest trade-off:** while on the China track, Apple News, Global Apple Maps, and native ChatGPT are unavailable, and signing back into a non-CN App Store flips eligibility back to the global track.
- **Why can't overseas Macs swap the native ChatGPT Extension directly without disabling SIP? ("SIP + AMFI Disabled" research note & Call for Contributors!)**  
  - **Root technical blocker:** Read-only inspection of macOS 27.3's `Anvil.framework` and Apple's signed `NSPConfiguration` shows why Qwen and ChatGPT behave differently: Qwen (`prod-yabuli.qianwen.com`) sets `set_usesNWLoader(false)` over standard HTTPS, enabling zero-SIP local bridging. In contrast, the global ChatGPT extension (`com.apple.openai.chatgpt`) hardcodes `set_usesNWLoader(true)` and Apple's signed `NSPConfiguration` pins `api.chatgpt.com`, `auth.openai.com`, and `api.openai.com` to **Cloudflare's OHTTP encrypted gateway (`oai-gateway.cloudflare.com`)** via `apple-relay` — HPKE-encrypting payloads before leaving `BlackPowderInferenceExtension` so `/etc/hosts` and local CAs cannot intercept them, while `Anvil`'s built-in `Overrides` are gated behind `isInternalInstall` (Apple internal builds only).
  - **The "Both Disabled" (`SIP + AMFI`) research path — and why we do NOT ship it:** Currently, the only known way to directly redirect the native global ChatGPT extension itself is to disable **both SIP (`csrutil disable`) AND AMFI (`nvram boot-args="amfi_get_out_of_my_way=1"`)** in Recovery Mode and inject/hook `BlackPowderInferenceExtension` at runtime to bypass OHTTP or override the base URL. However, disabling AMFI fails Apple's device attestation (`deviceIsInsecure`), **breaks Apple Intelligence Private Cloud Compute (PCC)**, and significantly weakens macOS security — so **MacOverseas intentionally does NOT automate or recommend this route**.
  - **Help us crack this cleanly!** Apple has already refactored `GenerativePartnerService` in macOS 27.3 into a multi-provider `ExternalProviderService` architecture. If you are a macOS / security / reverse-engineering researcher with ideas for a **SIP-safe, PCC-safe** way to bring custom LLMs to the global Siri track, we'd love to build this together — please join the discussion via **[GitHub Issues](https://github.com/yushu-ing/MacOverseas/issues)** or open a PR!

- **Apple News opens, but shows "Feed Unavailable (There may be a problem with the server or network)"?**  
  Opening without "not supported in your current region" confirms the region unlock succeeded; `Feed Unavailable` usually means split-routing missed the CloudKit gateway (`com.apple.news.public`) or a News API endpoint. Check in order: (1) temporarily switch your proxy to **Global** with a **US / GB / CA / AU** node and quit/reopen News (`⌘Q`) to separate rule issues from node issues; (2) in rule mode (Clash / Surge / Shadowrocket / OpenWrt PassWall), pin **`DOMAIN,gateway.icloud.com`** (exact host only — never touches `*.icloud.com.cn` or heavy iCloud Drive/Photos blobs), **`ls.apple.com`**, **`news-edge.apple.com`**, **`news-todayconfig-edge.apple.com`**, **`news-client.apple.com`**, **`news-client-search.apple.com`**, **`news-events.apple.com`**, **`news-sports-events.apple.com`**, **`news-assets.apple.com`**, **`news.apple.com`**, and **`apple.news`** above all `Apple DIRECT` / `geosite:apple-cn` / `GEOIP,CN` rules; (3) **on transparent routers (e.g., OpenWrt PassWall2 + Sing-Box) where rules are already pinned at the top:** check direct DNS IPSet/NFTSet caching (such as PassWall2's option to write direct DNS results into IPSet) — shared Apple/iCloud edge IPs cached from other direct Apple domains, combined with News's ODoH resolution differences, can bypass proxy domain rules at the firewall layer even when `pep/gcc` still shows US; temporarily disable that option and clear the NFTSet cache to test (note this may affect direct routing for other LAN devices); (4) if using a China iCloud (`iCloud=CN`) with a US App Store account, test both **Today** and **News+** (paid **News+** requires an active US/GB/CA/AU subscription, and toggling off News under **System Settings → Apple Account → iCloud** avoids CN CloudKit sync conflicts); (5) if it persists, quit News, clear `~/Library/Containers/com.apple.news/Data/Library/Caches/`, or try a cleaner residential/native US node.
- **ChatGPT Extension opens the browser and signs in, but System Settings says "Unable to sign in: There was a problem signing in to your account"?**  
  Your browser uses the system HTTP proxy so web login succeeds, whereas System Settings completes the OAuth callback via a background extension daemon that ignores ordinary HTTP proxy settings. Try in order: (1) pick a clean **US / JP / SG** node and temporarily enable **Global + TUN / Enhanced Mode**; (2) temporarily set **Safari** as default browser and turn off **iCloud Private Relay** and any legacy Apple MITM; (3) completely quit System Settings (`⌘Q`), reopen, and sign in again (if still rate-limited, check **`Purity` (`⌘K`)** and switch to a cleaner node; switch back to Rule mode once linked); (4) if you don't need an account, anonymous "Use ChatGPT" mode works without signing in.
- **Do I have to redo everything after rebooting my Mac? Why do tiles turn orange or Maps revert to China Maps after a restart?**  
  **No reinstall or re-unlock is needed.** Your simulated location, `countryd` lock, system region, China `RegionSpoof` kext, and zero-SIP Qwen Bridge all persist across normal reboots via system preferences and LaunchDaemons. If tiles turn orange or proxy-based features stop working right after a reboot, check three things: (1) **Proxy / TUN auto-start** — Clash Verge (without Service Mode), FlClash, and Mac Shadowrocket often disconnect or disable TUN after a restart; enable Launch at Login + Service Mode (or reconnect TUN manually) and click **Recheck**; (2) **Boot-window Maps cache overwrite** — if macOS `geod` connects to a China network before your proxy/TUN comes up, it can overwrite Maps cache back to AutoNavi; once TUN is active, click **Reset Maps Cache** (no password) in MacOverseas to switch right back; (3) **Background Items** — ensure related background items were not toggled off in **System Settings → General → Login Items & Extensions → Allow in the Background** (for China `CH/A` Macs whose region code still reverts after reboot, check `/var/log/region-kext.log` or share a redacted diagnostic report).
- **On an overseas / Japan / EU / US Mac, does installing MacOverseas change SIP, install a kext, or run a root background daemon?**  
  **No.** Launch and all diagnostics are 100% read-only, zero-`sudo`, and register zero background daemons. `RegionSpoof.kext` and `csrutil enable --without kext` are **strictly limited to China Mainland (`CH/A`) Macs** when explicitly clicking the Apple Intelligence unlock — non-China Macs never touch SIP or install any kext (even switching Apple News / Spotlight system region is password-free). You can also inspect the full open-source code and build locally with `bash build.sh`.
- **I don't see "Some system software requires your attention → Details…" or an "Allow" button in Privacy & Security?**  
  On macOS 15+, Apple replaced the old single "Allow" button with **Some system software requires your attention → Details…**. Check: (1) you must click **Install Region Unlock** inside MacOverseas first (`kmutil load` triggers the row); (2) quit System Settings completely (`⌘Q`) and reopen it; (3) make sure the two Recovery Mode steps were done in order (first set **Reduced Security → Allow user management of kernel extensions** in Startup Security Utility, **then** run `csrutil enable --without kext` in Terminal, then reboot); (4) if already approved once, the row disappears — just reboot (the first AuxKC build may auto-reboot twice).
- **"Unlock & Refresh Eligibility" fails to clear legacy `uchg` locks or Terminal reports `Operation not permitted`?**  
  Older scripts that patched `eligibility.plist` often left `uchg` immutable flags on `/private/var/db/eligibilityd/*` and `/private/var/db/os_eligibility/eligibility.plist`. Under the recommended `csrutil enable --without kext` setup, macOS **SIP Filesystem Protections stay enabled**, so the kernel may reject `chflags nouchg` from normal desktop mode (`Operation not permitted` even with admin rights). Unlock in two steps: (1) grant **Full Disk Access** to Terminal in **System Settings → Privacy & Security → Full Disk Access** and run the `sudo chflags nouchg ...` command copied from the app; (2) if `Operation not permitted` persists, boot into **Recovery Mode → Utilities → Terminal**, temporarily run `csrutil disable`, reboot to desktop to run `sudo chflags nouchg /private/var/db/eligibilityd/* /private/var/db/os_eligibility/eligibility.plist` (or unlock offline with Data volume mounted in Recovery), then restore `csrutil enable --without kext` in Recovery and click **Recheck**.
- **Does MacOverseas support iPhone or iPad (iOS / iPadOS)?**<br>
  **No, and there are currently no plans for an iOS / iPadOS version.** MacOverseas is built exclusively for native macOS: admin-authorized writes to `locationd` and `countryd` enable persistent, jailbreak-free, hardware-free unlocking on Mac, whereas iOS / iPadOS app sandboxing blocks standard apps from modifying system-level location or country-code caches (if you hit `Feed Unavailable` in Apple News on iPhone/iPad via external tools, the Apple News proxy domain list in the FAQ above applies there too).
- **Why can't Macs booted from an external SSD enable Apple Intelligence?**  
  Apple's system policy (`EXTERNAL_BOOT_DRIVE`) blocks Apple Intelligence and the ChatGPT Extension on external boot drives even on native US Macs (unrelated to `RegionSpoof.kext`). Boot from the Mac's **internal drive** for Apple Intelligence. All SIP-free features (Apple News, Global Maps, Spotlight & Weather, etc.) still work from external drives.
- **Does it alter my hardware serial number, void warranty, or break iOS apps on Mac?**  
  **Never touches your serial number.** Everything is pure software configuration and reversible via **`Restore` (`⌘0`)**, with zero impact on hardware warranty. All SIP-free features (Apple News, Global Maps, Spotlight & Weather, Private Relay, TV+, Any AI for Siri) have **zero impact on running iPhone/iPad apps on Mac**. Only `CH/A` Apple Intelligence unlock uses `csrutil enable --without kext` + Reduced Security (which pauses iOS/iPadOS apps while enabled; uninstall via `Restore` and switch back to Full Security + `csrutil enable` anytime).
- **Will locking overseas location affect my timezone or other apps?**  
  MacOverseas writes simulated `locationd` coordinates and locks `countryd`, and **does not directly change your timezone**. However, if **System Settings → General → Date & Time → Set time zone automatically using your current location** is on, macOS may follow the simulated location — turn that toggle off to keep your local timezone fixed. Only CoreLocation-based apps read the simulated location; revert anytime via **`Restore` (`⌘0`)**.
- **Why does my Mac still show `LL/A` after uninstalling `RegionSpoof` and rebooting?**<br>
  On Apple Silicon Macs, approved third-party kexts are prelinked into the **Auxiliary Kernel Collection (AuxKC)** on the Preboot volume. Deleting `/Library/Extensions/RegionSpoof.kext` does not immediately strip the extension from AuxKC, so macOS can still auto-load `com.local.RegionSpoof` from the cached AuxKC on reboot. To fully revert to factory `CH/A`, use either official method: (1) **Desktop AuxKC rebuild:** run `sudo kmutil clear-staging && sudo kmutil rebuild` in Terminal, confirm/authorize the rebuild, and restart; or (2) **Full factory security (recommended):** boot into Recovery Mode → Startup Security Utility → switch back to **Full Security**, run `csrutil enable` in Recovery Terminal (and optionally `kmutil trigger-panic-medic --volume-root "/Volumes/Macintosh HD"` to purge all third-party kext approvals), then restart.
- **Will macOS updates break it? Should I disable automatic updates?**  
  No need to disable security updates long-term. Aside from Zero-SIP Qwen Bridge being limited to `macOS 27.3 (26C62)` (blocked on `27.3.1+` even with SIP off — `CH/A` Macs on `27.3.1+` should use the built-in **half-SIP `csrutil enable --without kext` + `RegionSpoof`** overseas route for Global Apple Intelligence & native ChatGPT), the other 7 features usually stay intact across minor updates. Before a major macOS or Beta upgrade, click **`Restore` (`⌘0`)** to cleanly revert location/`countryd` (and kext if installed), then re-apply after updating.
- **Why does Siri show the glowing border animation, or why do Apple Intelligence models stall at 13%?**  
  The edge-glow animation is the new Apple Intelligence Siri UI; enable the ChatGPT extension in **System Settings → Apple Intelligence & Siri** with a non-HK/CN OpenAI node to route complex queries. If model downloads stall at 13%, open **`Purity` (`⌘K`)** and copy the `DOMAIN-SUFFIX,cdn-apple.com,DIRECT` rule so static model assets download at full speed.

</details>

---

## Permissions, Risks, and Privacy

<details>
<summary>Click to expand: Admin paths modified, side effects, network endpoints, and redaction rules</summary>

### 1. When Is Admin Password Requested & What Paths Are Modified?

- **Launch & all diagnostics:** 100% read-only — **no admin password requested**.
- **Only when you explicitly click and confirm:**
  - **Apply Overseas Location / One-Click Restore:** Modifies `/var/db/locationd` and `/private/var/db/com.apple.countryd/countryCodeCache.plist` (automatically backed up to `/var/db/mac-location-preferences-probe/` before the first edit — do not delete).
  - **Any AI for Siri (`macOS 27.3 (26C62)` China Qwen track only, when explicitly enabled):** Installs or removes the SHA-256-verified local bridge helper under `/Library/Application Support/MacOverseas/QwenBridge/`, `/Library/LaunchDaemons/com.chuupiaye.macoverseas.qwenbridge.plist`, a per-machine local CA in System Keychain with critical X.509 `nameConstraints` (**strictly limited to 3 Qwen hostnames**; `ca.key` is zero-shredded immediately), and a dedicated `# MacOverseas-QwenBridge-BEGIN/END` block in `/etc/hosts`. The service binds to loopback and drops privileges to `nobody` before accepting requests. Explicit saves use a one-time local socket to provision the System Keychain entry. Removal deletes the entry.
  - **China `CH/A` Region Unlock Install / Refresh / Uninstall:** Writes or removes `/Library/Extensions/RegionSpoof.kext`, `/Library/Application Support/MacOverseas/region-kext-load.sh`, and `/Library/LaunchDaemons/com.local.regionkext.plist`.
  - **Legacy Apple CDN `/etc/hosts` Cleanup:** Only removes marked entries written by older versions (v1.1.0+ never writes CDN entries to `/etc/hosts`).

### 2. Risks & Side Effects

- China Mainland (`CH/A`) Apple Intelligence unlocking requires **Reduced Security → Allow user management of kernel extensions** and `csrutil enable --without kext` in Recovery Mode. While enabled, **iOS / iPadOS apps cannot launch on Mac**. To restore stock security, uninstall via **`Restore` (`⌘0`)**, then switch back to **Full Security** in Startup Security Utility and run `csrutil enable`.
- Unlocking **Apple News, Global Maps, Spotlight & Weather, Private Relay, TV+ & Media, and Any AI for Siri** requires **no SIP changes and has none of the side effects above**.
- Cross-region access to online services may be affected by Apple's Terms of Service, regional policies, or server-side changes. Always keep a **Time Machine backup** before changing system settings or upgrading macOS / Betas. Provided for personal learning and cross-region development/testing.

### 3. Network Requests & Privacy

- Zero telemetry, zero analytics SDKs, zero ads; no personal information is collected or uploaded.
- During read-only diagnostics and update checks, MacOverseas sends requests solely to: `api.github.com` / `github.com` (reachability, star count, and [zhsama/MacOverseas](https://github.com/zhsama/MacOverseas/releases) privacy-only GitHub Releases version/asset downloads with mandatory GitHub SHA-256 and code-signature verification; if you explicitly configure a custom `https://` download mirror prefix, downloads still enforce GitHub's SHA-256), public Apple probe hosts (`ls.apple.com`, `guzzoni.apple.com`, `gs-loc.apple.com`, `apple-relay.*`, `mask-api.icloud.com`, `updates.cdn-apple.com`), `cp4.cloudflare.com` (DNS-only Fake-IP check), `chatgpt.com/cdn-cgi/trace`, and `my.ippure.com` (falls back to `ipinfo.io` if unreachable) to compute egress purity.
- Model refresh and connection tests use the key entered for that action without saving it. Chat, writing and vision requests go only to the selected endpoint. OpenAI uses `https://api.openai.com/v1` with `store: false`. [OpenAI retention policies](https://developers.openai.com/api/docs/guides/your-data) still apply. The bridge rejects redirects, unknown requests and disabled features without falling back to Qwen.
- A separate image provider requires its own key and receives image prompts. Reference images stay with the chat provider. The bridge accepts inline image data and refuses downloads from returned URLs.
- Full public IPs are compared strictly in memory, immediately masked to `a.b.*.*`, and discarded. Neither the UI, exported diagnostic reports, nor AI prompts ever contain full IPs, raw coordinates, passwords, API keys, or proxy subscription URLs (ASN/ISP/city are also hidden for `CN` or direct local broadband egress).
- **`Fix with AI` (`⇧⌘P`)** writes the redacted prompt locally to `~/Library/Caches/MacOverseas/ai-handoff-latest.md` with strict `0600` permissions (current user only). Only if you explicitly click a web AI target (ChatGPT / Claude / Gemini / Grok / Perplexity) is the redacted prompt passed via URL parameter.

</details>

---

## Build from Source

<details>
<summary>Click to expand: Local build, unit tests, Universal 2 packaging, and SHA-256 verification (macOS 13+)</summary>

Requires macOS 13+ and Xcode Command Line Tools. From the repository root:

```sh
bash build.sh                 # Runs all unit tests and builds a Universal 2 (arm64 + x86_64) .app
bash Tools/package.sh         # Builds Universal 2 DMG, ZIP, and SHA-256 checksums
```

After building, copy `dist/Mac解锁助手.app` into `/Applications` to run the latest `main` build directly (Finder displays `MacOverseas` when macOS is set to English).

To verify a downloaded Release artifact:

```sh
shasum -a 256 MacOverseas-1.4.8-macOS-Universal.dmg
```

</details>

<details>
<summary>Use-Case Index &amp; Comparison with Single-Purpose Tools (incl. llms.txt)</summary>

### Common Problems Solved

- **Enable Apple Intelligence & ChatGPT Extension on China Mainland (`CH/A`) Apple Silicon Macs (incl. `macOS 27.3.1+` half-SIP route):** Guided narrow half-SIP `csrutil enable --without kext` flow (not full SIP disable) with SHA-256-pinned `RegionSpoof`, overseas location lock, and TUN/PCC diagnostics.
- **Connect Siri & Writing Tools to Any LLM Without Disabling SIP (`macOS 27.3 (26C62)` only):** Zero-SIP Qwen-track bridge streaming **Claude, DeepSeek, GPT, Gemini, Grok, or any custom OpenAI/Anthropic API** into Siri — with 1-click **Instant Local Sign-In** (no China `+86` phone needed) and a domain-constrained local CA (`nameConstraints`). Blocked on `27.3.1+` even with SIP off; use the half-SIP overseas route above instead.
- **Unlock Apple News & News+, Global 3D Apple Maps (Look Around), Spotlight, International Weather, iCloud+ Private Relay & TV+ Without Touching SIP:** Works on both Apple Silicon and Intel Macs worldwide while keeping your native macOS UI language, including fixes for Apple News `Feed Unavailable` and China AutoNavi map locks.
- **Fix Apple Intelligence Downloads Stuck at 13% & Proxy Split-Routing:** Built-in 6-axis Purity check (`⌘K`) with one-click `DOMAIN-SUFFIX,cdn-apple.com,DIRECT` direct rule, plus redacted `Fix with AI` (`⇧⌘P`) handoff for Clash Verge/Mihomo, Surge, Shadowrocket, and OpenWrt.
- **Safe Rollback Before macOS Upgrades:** One-click `Restore` (`⌘0`) reverts location/`countryd`, map caches, bridge, or optional kext cleanly while sharing the original backup with [MacGPS](https://github.com/chuupiAye/macgps).

### Comparison With Related Open-Source Tools

| Tool | Scope | Interface | SIP Requirement | Diagnostics & Rollback |
|---|---|---|---|---|
| **MacOverseas** | All-in-one 8 scenarios (Apple Intelligence, Any AI for Siri, Apple News, Global Maps, Spotlight, Private Relay, TV+) | Native Swift/AppKit GUI (Liquid Glass · EN / 中文 / 日本語) | **Zero SIP** for 7/8 scenarios; narrow `--without kext` only for `CH/A` Apple Intelligence | Zero-`sudo` startup diagnostics, 6-axis purity, 13% stall rescue, 1-click Restore (`⌘0`), AI handoff (`⇧⌘P`) |
| `SkyBlue997/enableMacosAI` | China `CH/A` region-code spoof (`RegionSpoof.kext`) | CLI script | Requires `--without kext` | Focused region unlock; bundled inside MacOverseas with build-time SHA-256 verification |
| `SirilLM/siri-llm` | macOS 27.3 Qwen Siri → custom LLM proxy | Script / manual setup | Zero SIP | MacOverseas builds on its SSE wire reference with native GUI, `nameConstraints` CA, and no-`+86` local sign-in |
| `chuupiAye/macgps` | Interactive map pinning, GCJ-02 correction & map link parser | Native macOS GUI | Zero SIP | Complementary companion app (`⌘L`) sharing `/var/db/mac-location-preferences-probe/` backup |
| Legacy `wloc` HTTPS MITM scripts | Older Apple Maps / News unlock via MITM certs | Proxy scripts | Zero SIP | Often breaks Siri & Private Cloud Compute via cert pinning; MacOverseas detects and warns about it |

> Machine-readable documentation for AI discovery & reviewers: [llms.txt](https://yushu-ing.github.io/MacOverseas/llms.txt) · Interactive Web Guide: [yushu-ing.github.io/MacOverseas](https://yushu-ing.github.io/MacOverseas/)

</details>

---

## Feedback and Community

Found a bug, false positive, or compatibility issue? **GitHub Issues** (ideal for attaching reproduction steps and redacted diagnostic reports), **Telegram (`@xiaoyu_tech`)**, and **X (`@xiaoyuboi`)** are the fastest channels for global users. Chinese-speaking users can also reach the author via QQ Channel or WeChat:

<table>
  <tr>
    <td align="center" width="34%">
      <b>Global Channels (Recommended)</b><br /><br />
      <a href="https://github.com/yushu-ing/MacOverseas/issues"><img src="https://img.shields.io/badge/GitHub-Open%20an%20Issue-2563EB?style=for-the-badge&logo=github&logoColor=white" alt="Open a GitHub Issue" /></a><br /><br />
      <a href="https://t.me/xiaoyu_tech"><img src="https://img.shields.io/badge/TG-@xiaoyu__tech-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Telegram @xiaoyu_tech" /></a><br /><br />
      <a href="https://x.com/xiaoyuboi"><img src="https://img.shields.io/badge/Follow-@xiaoyuboi-111827?style=for-the-badge&logo=x&logoColor=white" alt="X @xiaoyuboi" /></a><br /><br />
      <sub>Bug reports · Releases &amp; updates</sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/qr-qq-channel.png" alt="QQ Channel QR: XiaoyuBoi001" width="148" /><br />
      <b>QQ Channel (CN)</b><br />
      <sub>ID: <code>XiaoyuBoi001</code></sub>
    </td>
    <td align="center" width="33%">
      <img src="assets/qr-wechat.png" alt="WeChat Official Account QR" width="148" /><br />
      <b>WeChat Official Account (CN)</b><br />
      <sub>Tutorials &amp; updates</sub>
    </td>
  </tr>
</table>

> **Support Us (Yushu Studio Official Shop)**: Looking for curated AI services and studio perks? Feel free to explore our self-operated **[Yushu Shop (shop.xiaoyu.ing)](https://shop.xiaoyu.ing/?utm_source=github&utm_medium=readme_footer&utm_campaign=macoverseas&utm_content=en)** — every bit of support helps keep MacOverseas free and actively maintained.
>
> **Submit a Software Idea**: Have another tool idea or custom software request? Send us an email at [`jpay38324@yushu.ing`](mailto:jpay38324@yushu.ing) (or open **Star Repo → Have another app idea? Pitch us** inside the app to compose with a pre-filled template or copy the address).

---

## Credits & License

- Location, `countryd`, and safe rollback engine: **[chuupiAye/macgps](https://github.com/chuupiAye/macgps)** (MIT License)
- Bundled China Mainland (`CH/A`) Apple Intelligence region unlock component (`RegionSpoof.kext`, `install.sh`): **[SkyBlue997/enableMacosAI](https://github.com/SkyBlue997/enableMacosAI)** (Apache License 2.0 — full license and modification notices are included in `Vendor/enableMacosAI/LICENSE`, `Vendor/enableMacosAI/NOTICE.txt`, and inside the App Bundle)
- macOS 27.3 Qwen extension SSE wire-protocol compatibility reference: **[SirilLM/siri-llm](https://github.com/SirilLM/siri-llm)** (MIT License — full attribution notice included in `Helper/NOTICE-QwenBridge.txt` and inside the App Bundle)

To prevent closed-source repackaging, resale, or bundling commercial proxies/relays, original code in this repository is licensed under the **[GNU General Public License v3.0 (GPL-3.0)](LICENSE)** (historical releases `v1.2.3` and earlier remain under MIT; any modified or redistributed derivatives must also be open-sourced under GPL-3.0 with attribution). The bundled third-party component `enableMacosAI` remains under its original [Apache-2.0 License](Vendor/enableMacosAI/LICENSE).
