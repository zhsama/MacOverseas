#!/usr/bin/env python3
"""Deterministic auto-merge & auto-release eligibility gate for MacOverseas Loops (v3).

Enforces a strict default-deny policy separating:
- Small/medium reproducible fixes (eligible for PR -> CI green -> auto-merge -> optional auto-release)
- Important/high-risk/structural changes (MUST stay Draft PR + email maintainer, NEVER auto-merge)

Zero LLM tokens, zero sudo, zero external dependencies.
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import subprocess
import sys
from pathlib import Path
from typing import Any

# Hard-blocked paths: ANY change here requires human approval + email notification.
BLOCKED_PREFIXES = (
    "Helper/",
    "Vendor/",
    "Tools/",
    ".github/",
)
BLOCKED_EXACT = {
    "Sources/BuiltInEngines.swift",
    "Sources/AppUpdater.swift",
    "Sources/AIHandoff.swift",
    "Entitlements.plist",
    "build.sh",
    "AGENTS.md",
    "LICENSE",
}

# Files permitted ONLY when the diff touches exclusively pure version-bump lines.
VERSION_ONLY_FILES = {
    "Info.plist",
    "Sources/NetworkProber.swift",
}

# Default-deny allowlist of safe files/prefixes for Loop-authored auto-merge PRs.
SAFE_EXACT = {
    "Sources/CompanionCore.swift",
    "Sources/LaunchpadLogic.swift",
    "Sources/LaunchpadViews.swift",
    "Sources/GlassUI.swift",
    "Sources/Localization.swift",
    "Sources/main.swift",
    "Sources/GeneratedRules.swift",
    "rules.json",
    "docs/rules.generated.js",
    "docs/engine.js",
    "docs/app.js",
    "docs/style.css",
    "docs/index.html",
    "docs/llms.txt",
    "docs/sitemap.xml",
    "docs/robots.txt",
    "README.md",
    "README.ja.md",
    "README.en.md",
    "CHANGELOG.md",
    ".agent/LESSONS.md",
    "assets/btn-download.png",
    "assets/btn-download-ja.png",
    "assets/btn-download-en.png",
}

SAFE_TEST_PREFIX = "Tests/"

# Shipped app inputs that require cutting a new binary release when changed.
APP_RELEASE_TRIGGERS = {
    "Sources/CompanionCore.swift",
    "Sources/LaunchpadLogic.swift",
    "Sources/LaunchpadViews.swift",
    "Sources/GlassUI.swift",
    "Sources/Localization.swift",
    "Sources/main.swift",
    "Sources/GeneratedRules.swift",
    "rules.json",
}

# Files counted toward the non-generated production code diff line cap.
PROD_CODE_LINE_COUNT_FILES = {
    "Sources/CompanionCore.swift",
    "Sources/LaunchpadLogic.swift",
    "Sources/LaunchpadViews.swift",
    "Sources/GlassUI.swift",
    "Sources/Localization.swift",
    "Sources/main.swift",
    "rules.json",
    "docs/engine.js",
    "docs/app.js",
    "docs/style.css",
}

# Shipped binary high-risk paths whose unreleased presence on origin/main should pause auto-release
# so a small fix never prematurely ships an unreviewed major feature already sitting on main.
UNRELEASED_HIGH_RISK_BINARY_PREFIXES = (
    "Helper/",
    "Vendor/enableMacosAI/",
)
UNRELEASED_HIGH_RISK_BINARY_EXACT = {
    "Sources/BuiltInEngines.swift",
    "Sources/AppUpdater.swift",
    "Entitlements.plist",
}

# Known/disclosed URL host suffixes allowed in Sources/*.swift without triggering an undisclosed-endpoint block.
ALLOWED_URL_HOST_SUFFIXES = (
    "github.com",
    "githubusercontent.com",
    "yushu-ing.github.io",
    "yushu.ing",
    "shop.xiaoyu.ing",
    "apple.com",
    "icloud.com",
    "apple-dns.net",
    "apple.news",
    "chatgpt.com",
    "openai.com",
    "oaistatic.com",
    "claude.ai",
    "anthropic.com",
    "deepseek.com",
    "gemini.google.com",
    "generativelanguage.googleapis.com",
    "google.com",
    "x.com",
    "x.ai",
    "grok.com",
    "perplexity.ai",
    "bilibili.com",
    "cloudflare.com",
    "ippure.com",
    "ipinfo.io",
    "qianwen.com",
    "kimi.moonshot.cn",
    "kimi.com",
    "doubao.com",
    "yuanbao.tencent.com",
    "chatglm.cn",
    "minimaxi.com",
    "localhost",
    "127.0.0.1",
)

INFO_PLIST_VERSION_LINE_RE = re.compile(
    r"^\s*(?:"
    r"<key>CFBundleShortVersionString</key><string>[0-9]+\.[0-9]+\.[0-9]+</string>"
    r"|<key>CFBundleVersion</key><string>[0-9]+</string>"
    r"|<string>[0-9]+(?:\.[0-9]+\.[0-9]+)?</string>"
    r")\s*$"
)
NETWORK_PROBER_VERSION_LINE_RE = re.compile(
    r'^\s*let\s+(?:'
    r'appVersionString\s*=\s*"[0-9]+\.[0-9]+\.[0-9]+"'
    r'|appAgent\s*=\s*"MacOverseas/[0-9]+\.[0-9]+\.[0-9]+\s+\(macOS companion guide\)"'
    r')\s*$'
)
URL_RE = re.compile(r"https?://([A-Za-z0-9.-]+)(?::\d+)?(?:/[^\s\"'`<>)]*)?")


def run_git(repo_dir: Path, args: list[str]) -> tuple[int, str, str]:
    proc = subprocess.run(["git", "-C", str(repo_dir), *args], capture_output=True, text=True, timeout=30)
    return proc.returncode, proc.stdout, proc.stderr


def is_allowed_host(host: str) -> bool:
    h = host.lower().strip(".")
    for suffix in ALLOWED_URL_HOST_SUFFIXES:
        if h == suffix or h.endswith("." + suffix):
            return True
    return False


def diff_changed_lines(repo_dir: Path, diff_range: str, rel_path: str) -> list[tuple[str, str]]:
    rc, out, _ = run_git(repo_dir, ["diff", "-U0", diff_range, "--", rel_path])
    if rc != 0:
        return [("!", f"git diff failed for {rel_path}")]
    changed: list[tuple[str, str]] = []
    for line in out.splitlines():
        if line.startswith(("+++", "---", "@@", "diff ", "index ")):
            continue
        if line.startswith("+"):
            changed.append(("+", line[1:]))
        elif line.startswith("-"):
            changed.append(("-", line[1:]))
    return changed


def is_pure_version_bump(repo_dir: Path, base_ref: str, head_ref: str, diff_range: str, rel_path: str) -> tuple[bool, list[str]]:
    lines = diff_changed_lines(repo_dir, diff_range, rel_path)
    if not lines:
        return True, []
    pattern = INFO_PLIST_VERSION_LINE_RE if rel_path == "Info.plist" else NETWORK_PROBER_VERSION_LINE_RE
    bad: list[str] = []
    for sign, content in lines:
        if sign == "!":
            bad.append(content)
            continue
        if not pattern.match(content):
            bad.append(f"{sign}{content.strip()[:120]}")
    if rel_path == "Info.plist" and not bad:
        rc_b, raw_b, _ = run_git(repo_dir, ["show", f"{base_ref}:Info.plist"])
        rc_h, raw_h, _ = run_git(repo_dir, ["show", f"{head_ref}:Info.plist"])
        if rc_b != 0 or rc_h != 0:
            bad.append("Failed to load base/head Info.plist for structural check")
        else:
            try:
                pb = dict(plistlib.loads(raw_b.encode("utf-8")))
                ph = dict(plistlib.loads(raw_h.encode("utf-8")))
                new_ver = str(ph.get("CFBundleShortVersionString") or "")
                new_bld = str(ph.get("CFBundleVersion") or "")
                if not re.match(r"^\d+\.\d+\.\d+$", new_ver):
                    bad.append(f"Invalid CFBundleShortVersionString: {new_ver!r}")
                if not new_bld.isdigit():
                    bad.append(f"Invalid CFBundleVersion: {new_bld!r}")
                for k in ("CFBundleShortVersionString", "CFBundleVersion"):
                    pb.pop(k, None)
                    ph.pop(k, None)
                if pb != ph:
                    bad.append("Info.plist changed keys outside CFBundleShortVersionString/CFBundleVersion")
            except Exception as exc:
                bad.append(f"Failed to parse Info.plist: {exc}")
    return len(bad) == 0, bad


def check_unreleased_high_risk_on_base(repo_dir: Path, base_ref: str) -> tuple[str | None, list[str]]:
    rc, out, _ = run_git(repo_dir, ["describe", "--tags", "--abbrev=0", "--match", "v*", base_ref])
    if rc != 0 or not out.strip():
        return None, []
    latest_tag = out.strip()
    rc2, diff_out, _ = run_git(repo_dir, ["diff", "--name-only", f"{latest_tag}..{base_ref}"])
    if rc2 != 0:
        return latest_tag, []
    hits: list[str] = []
    for raw in diff_out.splitlines():
        path = raw.strip()
        if not path:
            continue
        if path in UNRELEASED_HIGH_RISK_BINARY_EXACT or any(
            path.startswith(p) for p in UNRELEASED_HIGH_RISK_BINARY_PREFIXES
        ):
            hits.append(path)
    return latest_tag, hits


def evaluate_policy(
    repo_dir: Path,
    base_ref: str,
    head_ref: str,
    max_code_lines: int,
    require_loop_branch: bool,
    allow_missing_tests: bool,
) -> dict[str, Any]:
    diff_range = f"{base_ref}...{head_ref}"
    rc, name_status_out, err = run_git(repo_dir, ["diff", "--name-status", diff_range])
    if rc != 0:
        return {
            "ok": False,
            "auto_merge_allowed": False,
            "needs_app_release": False,
            "auto_release_allowed": False,
            "error": f"git diff failed ({diff_range}): {err.strip()}",
        }

    rc_num, numstat_out, _ = run_git(repo_dir, ["diff", "--numstat", diff_range])
    line_stats: dict[str, tuple[int, int]] = {}
    if rc_num == 0:
        for line in numstat_out.splitlines():
            parts = line.split("\t")
            if len(parts) >= 3:
                a = int(parts[0]) if parts[0].isdigit() else 0
                d = int(parts[1]) if parts[1].isdigit() else 0
                line_stats[parts[-1]] = (a, d)

    blocking_reasons: list[str] = []
    warnings: list[str] = []
    changed_files: list[dict[str, str]] = []
    touches_app_code = False
    has_test_changes = False
    has_version_bump = False
    prod_code_changed_lines = 0

    if require_loop_branch:
        _, cur_branch, _ = run_git(repo_dir, ["rev-parse", "--abbrev-ref", head_ref])
        cur_branch = cur_branch.strip()
        if cur_branch and cur_branch != "HEAD" and not cur_branch.startswith("loop/"):
            blocking_reasons.append(f"Branch '{cur_branch}' is not a loop/* automation branch")

    for line in name_status_out.splitlines():
        if not line.strip():
            continue
        parts = line.split("\t")
        status = parts[0].strip()
        if status.startswith(("R", "C")) and len(parts) >= 3:
            old_path, rel_path = parts[1].strip(), parts[2].strip()
            changed_files.append({"status": status, "path": rel_path, "old_path": old_path})
            blocking_reasons.append(f"Rename/Copy ({status}: {old_path} -> {rel_path}) requires human review")
            continue
        rel_path = parts[1].strip() if len(parts) >= 2 else ""
        if not rel_path:
            continue
        changed_files.append({"status": status, "path": rel_path})

        # 1. Hard-blocked high-risk / governance / build paths
        if rel_path in BLOCKED_EXACT or any(rel_path.startswith(p) for p in BLOCKED_PREFIXES):
            blocking_reasons.append(f"High-risk/protected path touched: {rel_path}")
            continue

        # 2. Conditional version-bump-only paths
        if rel_path in VERSION_ONLY_FILES:
            if status != "M":
                blocking_reasons.append(f"Non-modification ({status}) on {rel_path} requires human review")
                continue
            pure, bad_lines = is_pure_version_bump(repo_dir, base_ref, head_ref, diff_range, rel_path)
            if not pure:
                blocking_reasons.append(
                    f"Non-version logic changed in {rel_path}: {'; '.join(bad_lines[:3])}"
                )
            else:
                has_version_bump = True
            continue

        # 3. Allowlisted Tests/*.swift
        if rel_path.startswith(SAFE_TEST_PREFIX):
            if not rel_path.endswith(".swift"):
                blocking_reasons.append(f"Unexpected non-Swift file under Tests/: {rel_path}")
            else:
                has_test_changes = True
            continue

        # 4. Default-deny allowlist check
        if rel_path not in SAFE_EXACT:
            blocking_reasons.append(f"Path outside auto-merge allowlist (requires human review): {rel_path}")
            continue

        # 5. Disallow adding/deleting Swift modules under Sources/
        if rel_path.startswith("Sources/") and status != "M":
            blocking_reasons.append(f"Structural change ({status}) on {rel_path} requires human review")
            continue

        if rel_path in APP_RELEASE_TRIGGERS:
            touches_app_code = True

        if rel_path in PROD_CODE_LINE_COUNT_FILES:
            a, d = line_stats.get(rel_path, (0, 0))
            prod_code_changed_lines += a + d

        # 6. Check newly added external URLs inside Sources/*.swift
        if rel_path.startswith("Sources/") and rel_path != "Sources/GeneratedRules.swift":
            for sign, content in diff_changed_lines(repo_dir, diff_range, rel_path):
                if sign != "+":
                    continue
                stripped = content.strip()
                if stripped.startswith("//"):
                    continue
                for m in URL_RE.finditer(content):
                    host = m.group(1)
                    if not is_allowed_host(host):
                        blocking_reasons.append(
                            f"Unrecognized external URL host '{host}' added in {rel_path} (AGENTS.md §1.4)"
                        )

    if not changed_files:
        blocking_reasons.append("No file changes found between base and head")

    if prod_code_changed_lines > max_code_lines:
        blocking_reasons.append(
            f"Production code diff too large ({prod_code_changed_lines} lines > {max_code_lines} limit); requires human review"
        )

    if touches_app_code and not has_test_changes and not allow_missing_tests:
        blocking_reasons.append(
            "App code/rules changed without regression unit tests in Tests/*.swift (violates reproduce-and-test gate)"
        )

    latest_tag, unreleased_hr_files = check_unreleased_high_risk_on_base(repo_dir, base_ref)
    unreleased_hr = len(unreleased_hr_files) > 0
    if unreleased_hr and touches_app_code:
        warnings.append(
            f"Base '{base_ref}' contains unreleased high-risk binary changes since {latest_tag}: "
            f"{', '.join(unreleased_hr_files)}; auto-merge is allowed, but auto-release is paused for maintainer sign-off"
        )

    auto_merge_allowed = len(blocking_reasons) == 0
    needs_app_release = touches_app_code
    auto_release_allowed = auto_merge_allowed and needs_app_release and (not unreleased_hr)

    return {
        "ok": True,
        "base_ref": base_ref,
        "head_ref": head_ref,
        "changed_files_count": len(changed_files),
        "changed_files": changed_files,
        "prod_code_changed_lines": prod_code_changed_lines,
        "max_code_lines": max_code_lines,
        "touches_app_code": touches_app_code,
        "has_test_changes": has_test_changes,
        "has_version_bump": has_version_bump,
        "latest_base_tag": latest_tag,
        "unreleased_high_risk_on_base": unreleased_hr,
        "unreleased_high_risk_files": unreleased_hr_files,
        "auto_merge_allowed": auto_merge_allowed,
        "needs_app_release": needs_app_release,
        "auto_release_allowed": auto_release_allowed,
        "important_requires_review": not auto_merge_allowed,
        "blocking_reasons": blocking_reasons,
        "warnings": warnings,
    }


def main() -> int:
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description="Check whether a Loop branch qualifies for auto-merge & auto-release.")
    parser.add_argument("--repo-dir", default=str(default_root))
    parser.add_argument("--base", default="origin/main", help="Base git ref (default: origin/main)")
    parser.add_argument("--head", default="HEAD", help="Head git ref (default: HEAD)")
    parser.add_argument("--max-code-lines", type=int, default=350, help="Max changed prod code lines for auto-merge")
    parser.add_argument("--require-loop-branch", action="store_true", help="Require head ref to be a loop/* branch")
    parser.add_argument("--allow-missing-tests", action="store_true", help="Bypass Tests/*.swift check (not recommended)")
    parser.add_argument("--strict", action="store_true", help="Exit 1 when auto_merge_allowed is false")
    args = parser.parse_args()

    repo_dir = Path(os.path.expanduser(args.repo_dir)).resolve()
    result = evaluate_policy(
        repo_dir=repo_dir,
        base_ref=args.base,
        head_ref=args.head,
        max_code_lines=args.max_code_lines,
        require_loop_branch=args.require_loop_branch,
        allow_missing_tests=args.allow_missing_tests,
    )
    print(json.dumps(result, ensure_ascii=False, indent=2))
    if not result.get("ok"):
        return 1
    if args.strict and not result.get("auto_merge_allowed"):
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
