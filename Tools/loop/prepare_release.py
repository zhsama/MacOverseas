#!/usr/bin/env python3
"""Deterministic release preparation script for MacOverseas Loops (v3).

Automates every version-sync and homepage asset update cleanly in one shot:
1. Bumps CFBundleShortVersionString (patch/minor/explicit) & CFBundleVersion (+1) in Info.plist.
2. Syncs appVersionString & appAgent in Sources/NetworkProber.swift.
3. Regenerates trilingual @3x (1140x228) Liquid Glass homepage download buttons via Tools/make-download-btn.swift:
   - assets/btn-download.png
   - assets/btn-download-ja.png
   - assets/btn-download-en.png
4. Syncs version badges, DMG download URLs, button alts, Quick Start DMG names & shasum commands
   across README.md, README.ja.md, and README.en.md.
5. Syncs softwareVersion in docs/index.html and Latest Release in docs/llms.txt.
6. Promotes CHANGELOG.md `## [Unreleased]` -> `## [X.Y.Z] - YYYY-MM-DD` (CST) and optionally writes
   GitHub Release notes markdown to `--notes-out`.
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import struct
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

SEMVER_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
README_FILES = ("README.md", "README.ja.md", "README.en.md")
DOWNLOAD_BTN_FILES = (
    "assets/btn-download.png",
    "assets/btn-download-ja.png",
    "assets/btn-download-en.png",
)


def parse_semver(raw: str) -> tuple[int, int, int]:
    cleaned = raw.strip().lstrip("vV")
    m = SEMVER_RE.match(cleaned)
    if not m:
        raise ValueError(f"Invalid semantic version: {raw!r}")
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


def format_semver(v: tuple[int, int, int]) -> str:
    return f"{v[0]}.{v[1]}.{v[2]}"


def read_png_dimensions(path: Path) -> tuple[int, int] | None:
    try:
        header = path.read_bytes()[:24]
        if len(header) < 24 or header[:8] != b"\x89PNG\r\n\x1a\n":
            return None
        return struct.unpack(">II", header[16:24])
    except Exception:
        return None


def highest_git_tag_version(repo_dir: Path) -> tuple[int, int, int] | None:
    proc = subprocess.run(
        ["git", "-C", str(repo_dir), "tag", "--list", "v*"],
        capture_output=True,
        text=True,
        timeout=15,
    )
    if proc.returncode != 0:
        return None
    best: tuple[int, int, int] | None = None
    for line in proc.stdout.splitlines():
        tag = line.strip()
        try:
            sv = parse_semver(tag)
        except ValueError:
            continue
        if best is None or sv > best:
            best = sv
    return best


def tag_exists(repo_dir: Path, tag: str) -> bool:
    proc = subprocess.run(
        ["git", "-C", str(repo_dir), "rev-parse", "--verify", f"refs/tags/{tag}"],
        capture_output=True,
        text=True,
        timeout=10,
    )
    return proc.returncode == 0


def replace_exact_count(text: str, old: str, new: str, *, min_count: int = 1, label: str) -> str:
    cnt = text.count(old)
    if cnt < min_count:
        raise RuntimeError(f"{label}: expected at least {min_count} occurrence(s) of {old!r}, found {cnt}")
    return text.replace(old, new)


def update_info_plist(root: Path, old_ver: str, new_ver: str, old_build: str, new_build: str) -> None:
    path = root / "Info.plist"
    txt = path.read_text(encoding="utf-8")
    txt = replace_exact_count(
        txt,
        f"<key>CFBundleShortVersionString</key><string>{old_ver}</string>",
        f"<key>CFBundleShortVersionString</key><string>{new_ver}</string>",
        min_count=1,
        label="Info.plist CFBundleShortVersionString",
    )
    txt = replace_exact_count(
        txt,
        f"<key>CFBundleVersion</key><string>{old_build}</string>",
        f"<key>CFBundleVersion</key><string>{new_build}</string>",
        min_count=1,
        label="Info.plist CFBundleVersion",
    )
    path.write_text(txt, encoding="utf-8")


def update_network_prober(root: Path, old_ver: str, new_ver: str) -> None:
    path = root / "Sources" / "NetworkProber.swift"
    txt = path.read_text(encoding="utf-8")
    txt = replace_exact_count(
        txt,
        f'let appVersionString = "{old_ver}"',
        f'let appVersionString = "{new_ver}"',
        min_count=1,
        label="NetworkProber.swift appVersionString",
    )
    txt = replace_exact_count(
        txt,
        f'let appAgent = "MacOverseas/{old_ver} (macOS companion guide)"',
        f'let appAgent = "MacOverseas/{new_ver} (macOS companion guide)"',
        min_count=1,
        label="NetworkProber.swift appAgent",
    )
    path.write_text(txt, encoding="utf-8")


def update_readmes(root: Path, old_ver: str, new_ver: str) -> None:
    for fname in README_FILES:
        path = root / fname
        txt = path.read_text(encoding="utf-8")
        # 1. Shield badge
        txt = replace_exact_count(
            txt,
            f"Version-v{old_ver}-EA580C",
            f"Version-v{new_ver}-EA580C",
            min_count=1,
            label=f"{fname} version badge",
        )
        txt = replace_exact_count(
            txt,
            f'alt="Version v{old_ver}"',
            f'alt="Version v{new_ver}"',
            min_count=1,
            label=f"{fname} version badge alt",
        )
        # 2. Download link URL
        txt = replace_exact_count(
            txt,
            f"releases/download/v{old_ver}/MacOverseas-{old_ver}-macOS-Universal.dmg",
            f"releases/download/v{new_ver}/MacOverseas-{new_ver}-macOS-Universal.dmg",
            min_count=1,
            label=f"{fname} download URL",
        )
        # 3. Download button alt text
        txt = re.sub(
            rf'(<img\s+src="assets/btn-download[^"]*"\s+alt="[^"]*?)v{re.escape(old_ver)}([^"]*")',
            rf"\g<1>v{new_ver}\g<2>",
            txt,
            count=1,
        )
        # 4. DMG filename mentions (Quick Start & shasum verification)
        txt = replace_exact_count(
            txt,
            f"MacOverseas-{old_ver}-macOS-Universal.dmg",
            f"MacOverseas-{new_ver}-macOS-Universal.dmg",
            min_count=2,
            label=f"{fname} DMG filename mentions",
        )
        path.write_text(txt, encoding="utf-8")


def update_web_docs(root: Path, old_ver: str, new_ver: str) -> None:
    index_path = root / "docs" / "index.html"
    if index_path.exists():
        txt = index_path.read_text(encoding="utf-8")
        if f'"softwareVersion": "{old_ver}"' in txt:
            txt = txt.replace(f'"softwareVersion": "{old_ver}"', f'"softwareVersion": "{new_ver}"', 1)
            index_path.write_text(txt, encoding="utf-8")

    llms_path = root / "docs" / "llms.txt"
    if llms_path.exists():
        txt = llms_path.read_text(encoding="utf-8")
        if f"**Latest Release:** v{old_ver}" in txt:
            txt = txt.replace(f"**Latest Release:** v{old_ver}", f"**Latest Release:** v{new_ver}", 1)
            llms_path.write_text(txt, encoding="utf-8")


def regenerate_download_buttons(root: Path, new_ver: str) -> list[str]:
    script = root / "Tools" / "make-download-btn.swift"
    proc = subprocess.run(
        ["swift", str(script), new_ver],
        cwd=str(root),
        capture_output=True,
        text=True,
        timeout=60,
    )
    if proc.returncode != 0:
        raise RuntimeError(f"make-download-btn.swift failed ({proc.returncode}): {proc.stderr.strip() or proc.stdout.strip()}")
    generated: list[str] = []
    for rel in DOWNLOAD_BTN_FILES:
        p = root / rel
        dims = read_png_dimensions(p)
        if dims != (1140, 228):
            raise RuntimeError(f"Generated {rel} has invalid dimensions {dims} != (1140, 228)")
        generated.append(rel)
    return generated


def update_changelog_and_extract_notes(root: Path, new_ver: str, summary: str) -> str:
    path = root / "CHANGELOG.md"
    txt = path.read_text(encoding="utf-8")
    cst_date = datetime.now(timezone(timedelta(hours=8))).strftime("%Y-%m-%d")
    release_heading = f"## [{new_ver}] - {cst_date}"

    unreleased_m = re.search(r"^## \[Unreleased\]\s*$", txt, flags=re.M)
    existing_ver_m = re.search(rf"^## \[{re.escape(new_ver)}\][^\n]*$", txt, flags=re.M)

    if existing_ver_m:
        start = existing_ver_m.end()
        next_h = re.search(r"^## \[", txt[start:], flags=re.M)
        section_body = txt[start : start + next_h.start()] if next_h else txt[start:]
        return build_release_notes_from_section(section_body, new_ver, summary)

    if unreleased_m:
        start = unreleased_m.end()
        next_h = re.search(r"^## \[", txt[start:], flags=re.M)
        section_body = txt[start : start + next_h.start()] if next_h else txt[start:]
        if section_body.strip():
            updated = txt[: unreleased_m.start()] + release_heading + txt[unreleased_m.end() :]
            path.write_text(updated, encoding="utf-8")
            return build_release_notes_from_section(section_body, new_ver, summary)

    # No populated [Unreleased] section: insert fresh section before first `## [` heading.
    bullet = summary.strip() or f"例行问题修复与稳定性优化（v{new_ver}）"
    new_block = (
        f"{release_heading}\n\n"
        f"### 更新内容\n"
        f"- {bullet}\n\n"
        f"### 验证方式\n"
        f"- 通过本地 `build.sh` 全量单测、Universal 2 验签、`audit_repo.py --ci` 及 GitHub Actions `macos-26` CI 验收。\n\n"
    )
    first_h = re.search(r"^## \[", txt, flags=re.M)
    if first_h:
        updated = txt[: first_h.start()] + new_block + txt[first_h.start() :]
    else:
        updated = txt.rstrip() + "\n\n" + new_block
    path.write_text(updated, encoding="utf-8")
    return build_release_notes_from_section(new_block, new_ver, summary)


def build_release_notes_from_section(section_body: str, new_ver: str, summary: str) -> str:
    # Prefer the `### 更新内容` subsection for crisp GitHub Release notes; fallback to full summary.
    m = re.search(r"### 更新内容\s*\n(.*?)(?:\n### |\n---\s*\n|\Z)", section_body, flags=re.S)
    highlights = m.group(1).strip() if m else ""
    if not highlights:
        highlights = f"- {summary.strip() or f'问题修复与稳定性维护（v{new_ver}）'}"
    return f"## 更新亮点（Highlights）\n\n{highlights}\n"


def main() -> int:
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description="Bump version, sync trilingual download buttons/READMEs/docs & CHANGELOG.")
    parser.add_argument("--repo-dir", default=str(default_root))
    parser.add_argument("--bump", choices=("patch", "minor"), default="patch", help="Semver bump type when --version omitted")
    parser.add_argument("--version", default="", help="Explicit target version X.Y.Z")
    parser.add_argument("--summary", default="", help="Short release summary if CHANGELOG lacks [Unreleased] entry")
    parser.add_argument("--notes-out", default="", help="Optional path to write GitHub Release notes markdown")
    parser.add_argument("--dry-run", action="store_true", help="Compute target version/build without modifying files")
    args = parser.parse_args()

    root = Path(os.path.expanduser(args.repo_dir)).resolve()
    plist_path = root / "Info.plist"
    with plist_path.open("rb") as f:
        plist = plistlib.load(f)

    old_ver = str(plist.get("CFBundleShortVersionString") or "").strip()
    old_build = str(plist.get("CFBundleVersion") or "").strip()
    cur_sv = parse_semver(old_ver)
    tag_sv = highest_git_tag_version(root)
    base_sv = max(cur_sv, tag_sv) if tag_sv else cur_sv

    if args.version:
        next_sv = parse_semver(args.version)
        if next_sv <= base_sv:
            print(
                json.dumps(
                    {
                        "ok": False,
                        "error": f"Target version {args.version} must be greater than current/tag base {format_semver(base_sv)}",
                    },
                    ensure_ascii=False,
                )
            )
            return 1
    else:
        if args.bump == "minor":
            next_sv = (base_sv[0], base_sv[1] + 1, 0)
        else:
            next_sv = (base_sv[0], base_sv[1], base_sv[2] + 1)

    new_ver = format_semver(next_sv)
    new_build = str(int(old_build) + 1)

    if tag_exists(root, f"v{new_ver}"):
        print(json.dumps({"ok": False, "error": f"Git tag v{new_ver} already exists"}, ensure_ascii=False))
        return 1

    if args.dry_run:
        print(
            json.dumps(
                {
                    "ok": True,
                    "dry_run": True,
                    "old_version": old_ver,
                    "old_build": old_build,
                    "new_version": new_ver,
                    "new_build": new_build,
                    "highest_tag": format_semver(tag_sv) if tag_sv else None,
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return 0

    try:
        update_info_plist(root, old_ver, new_ver, old_build, new_build)
        update_network_prober(root, old_ver, new_ver)
        buttons = regenerate_download_buttons(root, new_ver)
        update_readmes(root, old_ver, new_ver)
        update_web_docs(root, old_ver, new_ver)
        notes_md = update_changelog_and_extract_notes(root, new_ver, args.summary)
        if args.notes_out:
            notes_path = Path(os.path.expanduser(args.notes_out)).resolve()
            notes_path.parent.mkdir(parents=True, exist_ok=True)
            notes_path.write_text(notes_md, encoding="utf-8")
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False, indent=2))
        return 1

    print(
        json.dumps(
            {
                "ok": True,
                "old_version": old_ver,
                "old_build": old_build,
                "new_version": new_ver,
                "new_build": new_build,
                "regenerated_buttons": buttons,
                "notes_out": args.notes_out or None,
            },
            ensure_ascii=False,
            indent=2,
        )
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
