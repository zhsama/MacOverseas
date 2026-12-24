#!/usr/bin/env python3
"""Deterministic PR CI-wait, auto-merge & Universal 2 GitHub Release publisher for MacOverseas Loops (v3).

Safeguards:
- NEVER merges external community fork PRs, Draft PRs, non-loop/* branches, or PRs with CHANGES_REQUESTED.
- Re-runs `check_automerge_policy.py` against the actual PR commit before merging.
- Waits for GitHub Actions `build-and-test` to finish with `conclusion == "success"`.
- After merge, fetches `origin/main`, re-verifies no unreleased high-risk binary changes slipped in,
  builds Universal 2 DMG + ZIP + SHA256.txt in a clean detached temp worktree (`SKIP_DMG_LAYOUT=1`),
  verifies `shasum -a 256 -c`, publishes `gh release create`, and logs to `~/.yushu/macoverseas-loop/reports/auto-releases.jsonl`.
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

DEFAULT_REPO = "yushu-ing/MacOverseas"
DEFAULT_STATE_DIR = Path.home() / ".yushu" / "macoverseas-loop"
REQUIRED_CHECK_NAME = "build-and-test"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_automerge_policy as policy_mod  # noqa: E402


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def run_cmd(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None, timeout: int = 120) -> tuple[int, str, str]:
    proc = subprocess.run(cmd, cwd=str(cwd) if cwd else None, env=env, capture_output=True, text=True, timeout=timeout)
    return proc.returncode, proc.stdout, proc.stderr


def gh_json(endpoint: str) -> Any:
    rc, out, err = run_cmd(["gh", "api", endpoint], timeout=30)
    if rc != 0:
        raise RuntimeError(f"gh api {endpoint} failed ({rc}): {err.strip()}")
    return json.loads(out)


def wait_for_ci_green(repo: str, head_sha: str, timeout_s: int, poll_s: int) -> tuple[bool, dict[str, Any]]:
    deadline = time.monotonic() + timeout_s
    last_summary: dict[str, Any] = {"head_sha": head_sha, "required_check": REQUIRED_CHECK_NAME, "runs": []}
    while True:
        data = gh_json(f"repos/{repo}/commits/{head_sha}/check-runs?per_page=30")
        runs = data.get("check_runs", []) if isinstance(data, dict) else []
        matching = [r for r in runs if r.get("name") == REQUIRED_CHECK_NAME]
        last_summary = {
            "head_sha": head_sha,
            "required_check": REQUIRED_CHECK_NAME,
            "runs": [
                {
                    "name": r.get("name"),
                    "status": r.get("status"),
                    "conclusion": r.get("conclusion"),
                    "details_url": r.get("details_url") or r.get("html_url"),
                }
                for r in runs
            ],
        }
        if matching:
            latest = matching[-1]
            status = latest.get("status")
            conclusion = latest.get("conclusion")
            if status == "completed":
                return conclusion == "success", last_summary
        if time.monotonic() >= deadline:
            return False, {**last_summary, "error": f"Timed out after {timeout_s}s waiting for {REQUIRED_CHECK_NAME}"}
        time.sleep(poll_s)


def verify_pr_and_merge(
    repo: str,
    repo_dir: Path,
    pr_num: int,
    ci_timeout: int,
    poll_interval: int,
    dry_run: bool,
) -> dict[str, Any]:
    pr = gh_json(f"repos/{repo}/pulls/{pr_num}")
    if pr.get("state") != "open":
        return {"ok": False, "stage": "precheck", "error": f"PR #{pr_num} is not open (state={pr.get('state')})"}
    if pr.get("draft"):
        return {"ok": False, "stage": "precheck", "error": f"PR #{pr_num} is a Draft PR; refusing auto-merge"}

    head = pr.get("head") or {}
    head_repo = ((head.get("repo") or {}).get("full_name") or "").strip()
    head_ref = str(head.get("ref") or "").strip()
    head_sha = str(head.get("sha") or "").strip()
    if head_repo.lower() != repo.lower():
        return {"ok": False, "stage": "precheck", "error": f"Refusing external fork PR #{pr_num} ({head_repo})"}
    if not head_ref.startswith("loop/"):
        return {"ok": False, "stage": "precheck", "error": f"Refusing non-loop/* branch '{head_ref}'"}

    # Check latest reviews per reviewer for CHANGES_REQUESTED
    reviews = gh_json(f"repos/{repo}/pulls/{pr_num}/reviews?per_page=100")
    latest_by_user: dict[str, str] = {}
    if isinstance(reviews, list):
        for rv in reviews:
            st = str(rv.get("state") or "").upper()
            login = str((rv.get("user") or {}).get("login") or "").lower()
            if login and st in ("APPROVED", "CHANGES_REQUESTED", "DISMISSED"):
                latest_by_user[login] = st
    blockers = [u for u, st in latest_by_user.items() if st == "CHANGES_REQUESTED"]
    if blockers:
        return {"ok": False, "stage": "precheck", "error": f"PR #{pr_num} has CHANGES_REQUESTED from: {', '.join(blockers)}"}

    # Fetch origin/main and PR head commit to run deterministic policy check locally
    rc, _, err = run_cmd(["git", "-C", str(repo_dir), "fetch", "origin", "main", f"pull/{pr_num}/head"], timeout=45)
    if rc != 0:
        return {"ok": False, "stage": "precheck", "error": f"git fetch failed: {err.strip()}"}

    pol = policy_mod.evaluate_policy(
        repo_dir=repo_dir,
        base_ref="origin/main",
        head_ref=head_sha,
        max_code_lines=350,
        require_loop_branch=False,
        allow_missing_tests=False,
    )
    if not pol.get("auto_merge_allowed"):
        return {
            "ok": False,
            "stage": "policy",
            "error": "PR blocked by check_automerge_policy",
            "policy": pol,
        }

    ci_ok, ci_summary = wait_for_ci_green(repo, head_sha, ci_timeout, poll_interval)
    if not ci_ok:
        return {"ok": False, "stage": "ci", "error": "CI build-and-test did not succeed", "ci": ci_summary}

    # Refresh mergeable flag (GitHub computes lazily)
    for _ in range(4):
        pr_fresh = gh_json(f"repos/{repo}/pulls/{pr_num}")
        if pr_fresh.get("mergeable") is not None:
            pr = pr_fresh
            break
        time.sleep(3)
    if pr.get("mergeable") is False or pr.get("mergeable_state") == "dirty":
        return {"ok": False, "stage": "merge", "error": f"PR #{pr_num} has merge conflicts (state={pr.get('mergeable_state')})"}

    if dry_run:
        return {"ok": True, "dry_run": True, "stage": "merge", "pr": pr_num, "head_sha": head_sha, "ci": ci_summary, "policy": pol}

    rc_m, out_m, err_m = run_cmd(
        ["gh", "pr", "merge", str(pr_num), "-R", repo, "--squash"],
        timeout=60,
    )
    if rc_m != 0:
        return {"ok": False, "stage": "merge", "error": f"gh pr merge failed ({rc_m}): {err_m.strip() or out_m.strip()}"}

    # Best-effort remote branch cleanup (avoids gh --delete-branch failing when checked out in a local worktree)
    run_cmd(["gh", "api", "-X", "DELETE", f"repos/{repo}/git/refs/heads/{head_ref}"], timeout=20)

    return {"ok": True, "stage": "merged", "pr": pr_num, "head_sha": head_sha, "ci": ci_summary, "policy": pol}


def extract_changelog_highlights(changelog_text: str, version: str, fallback_title: str) -> str:
    m = re.search(rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?:\n## \[|\Z)", changelog_text, flags=re.S | re.M)
    if m:
        sec = m.group(1)
        m2 = re.search(r"### 更新内容\s*\n(.*?)(?:\n### |\n---\s*\n|\Z)", sec, flags=re.S)
        if m2 and m2.group(1).strip():
            return f"## 更新亮点（Highlights）\n\n{m2.group(1).strip()}\n"
    return f"## 更新亮点（Highlights）\n\n- {fallback_title or f'例行问题修复与稳定性优化（v{version}）'}\n"


def package_and_publish_release(
    repo: str,
    repo_dir: Path,
    state_dir: Path,
    expected_version: str,
    title: str,
    notes_file: str,
    pr_num: int | None,
    allow_unreleased_high_risk: bool,
    dry_run: bool,
) -> dict[str, Any]:
    rc, _, err = run_cmd(["git", "-C", str(repo_dir), "fetch", "origin", "main", "--tags"], timeout=45)
    if rc != 0:
        return {"ok": False, "stage": "release_fetch", "error": f"git fetch origin main failed: {err.strip()}"}

    rc_sha, main_sha, _ = run_cmd(["git", "-C", str(repo_dir), "rev-parse", "origin/main"], timeout=15)
    main_sha = main_sha.strip()
    if rc_sha != 0 or not main_sha:
        return {"ok": False, "stage": "release_fetch", "error": "Failed to resolve origin/main SHA"}

    rc_pl, plist_raw, err_pl = run_cmd(["git", "-C", str(repo_dir), "show", "origin/main:Info.plist"], timeout=15)
    if rc_pl != 0:
        return {"ok": False, "stage": "release_version", "error": f"Failed to read origin/main:Info.plist: {err_pl.strip()}"}
    plist = plistlib.loads(plist_raw.encode("utf-8"))
    version = str(plist.get("CFBundleShortVersionString") or "").strip()
    if not version:
        return {"ok": False, "stage": "release_version", "error": "origin/main Info.plist missing CFBundleShortVersionString"}
    if expected_version and version != expected_version:
        return {
            "ok": False,
            "stage": "release_version",
            "error": f"Version mismatch: expected {expected_version}, origin/main Info.plist has {version}",
        }

    tag = f"v{version}"
    rc_rel, _, _ = run_cmd(["gh", "release", "view", tag, "-R", repo, "--json", "tagName"], timeout=20)
    if rc_rel == 0:
        return {"ok": False, "stage": "release_exists", "error": f"GitHub Release {tag} already exists"}

    # TOCTOU re-check: verify origin/main has no unreleased high-risk binary changes since previous tag
    prev_tag, unreleased_hr = policy_mod.check_unreleased_high_risk_on_base(repo_dir, "origin/main")
    if unreleased_hr and not allow_unreleased_high_risk:
        return {
            "ok": False,
            "stage": "release_blocked_unreleased_high_risk",
            "error": (
                f"origin/main contains unreleased high-risk binary changes since {prev_tag}: "
                f"{', '.join(unreleased_hr)}; pausing auto-release for maintainer confirmation"
            ),
            "version": version,
            "merged_sha": main_sha,
            "unreleased_high_risk_files": unreleased_hr,
        }

    if dry_run:
        return {"ok": True, "dry_run": True, "stage": "release", "tag": tag, "merged_sha": main_sha}

    tmp_root = Path(tempfile.mkdtemp(prefix=f"macoverseas-release-{version}-"))
    wt_dir = tmp_root / "worktree"
    out_dir = tmp_root / "dist"
    out_dir.mkdir(parents=True, exist_ok=True)
    wt_added = False

    try:
        rc_wt, _, err_wt = run_cmd(["git", "-C", str(repo_dir), "worktree", "add", "--detach", str(wt_dir), main_sha], timeout=60)
        if rc_wt != 0:
            return {"ok": False, "stage": "worktree", "error": f"git worktree add failed: {err_wt.strip()}"}
        wt_added = True

        # Deterministic release consistency audit on exact merged commit
        rc_aud, aud_out, aud_err = run_cmd(
            ["python3", str(wt_dir / "Tools" / "loop" / "audit_repo.py"), "--ci", "--repo-dir", str(wt_dir)],
            timeout=60,
        )
        if rc_aud != 0:
            return {
                "ok": False,
                "stage": "release_audit",
                "error": f"audit_repo.py --ci failed on origin/main ({main_sha[:8]}): {(aud_err or aud_out).strip()[:400]}",
            }

        # Package Universal 2 DMG + ZIP + SHA256 (headless, zero Finder popup)
        pkg_env = dict(os.environ)
        pkg_env["SKIP_DMG_LAYOUT"] = "1"
        rc_pkg, pkg_out, pkg_err = run_cmd(
            ["bash", str(wt_dir / "Tools" / "package.sh"), str(out_dir)],
            cwd=wt_dir,
            env=pkg_env,
            timeout=600,
        )
        if rc_pkg != 0:
            return {
                "ok": False,
                "stage": "package",
                "error": f"Tools/package.sh failed ({rc_pkg}): {(pkg_err or pkg_out).strip()[-600:]}",
            }

        dmg = out_dir / f"MacOverseas-{version}-macOS-Universal.dmg"
        zipf = out_dir / f"MacOverseas-{version}-macOS-Universal.zip"
        shaf = out_dir / f"MacOverseas-{version}-SHA256.txt"
        for fpath in (dmg, zipf, shaf):
            if not fpath.exists() or fpath.stat().st_size == 0:
                return {"ok": False, "stage": "package_verify", "error": f"Missing or empty artifact: {fpath.name}"}

        rc_sha_v, _, err_sha_v = run_cmd(["shasum", "-a", "256", "-c", shaf.name], cwd=out_dir, timeout=60)
        if rc_sha_v != 0:
            return {"ok": False, "stage": "package_verify", "error": f"SHA-256 verification failed: {err_sha_v.strip()}"}

        sha_contents = shaf.read_text(encoding="utf-8").strip()
        if notes_file and Path(os.path.expanduser(notes_file)).exists():
            base_notes = Path(os.path.expanduser(notes_file)).read_text(encoding="utf-8").strip()
        else:
            cl_text = (wt_dir / "CHANGELOG.md").read_text(encoding="utf-8")
            base_notes = extract_changelog_highlights(cl_text, version, title).strip()

        final_notes = f"{base_notes}\n\n---\n\n## SHA-256 校验值\n\n```text\n{sha_contents}\n```\n"
        final_notes_path = tmp_root / "release-notes.md"
        final_notes_path.write_text(final_notes, encoding="utf-8")

        rel_title = f"{tag} — {title.strip()}" if title.strip() else f"{tag} — 稳定性修复与维护更新"
        rc_pub, pub_out, pub_err = run_cmd(
            [
                "gh",
                "release",
                "create",
                tag,
                str(dmg),
                str(zipf),
                str(shaf),
                "--repo",
                repo,
                "--target",
                main_sha,
                "--title",
                rel_title,
                "--notes-file",
                str(final_notes_path),
            ],
            timeout=180,
        )
        if rc_pub != 0:
            return {"ok": False, "stage": "release_publish", "error": f"gh release create failed ({rc_pub}): {pub_err.strip() or pub_out.strip()}"}

        rc_chk, chk_out, _ = run_cmd(["gh", "release", "view", tag, "-R", repo, "--json", "tagName,url,assets"], timeout=30)
        rel_info = json.loads(chk_out) if rc_chk == 0 else {"tagName": tag, "url": pub_out.strip(), "assets": []}
        assets_names = [a.get("name") for a in rel_info.get("assets", []) if isinstance(a, dict)]

        # Append local audit record
        log_path = state_dir / "reports" / "auto-releases.jsonl"
        log_path.parent.mkdir(parents=True, exist_ok=True)
        record = {
            "published_at": utc_now_iso(),
            "tag": tag,
            "version": version,
            "pr": pr_num,
            "merged_sha": main_sha,
            "title": rel_title,
            "url": rel_info.get("url"),
            "assets": assets_names,
        }
        with log_path.open("a", encoding="utf-8") as lf:
            lf.write(json.dumps(record, ensure_ascii=False) + "\n")

        return {"ok": True, "stage": "released", **record}
    finally:
        if wt_added:
            run_cmd(["git", "-C", str(repo_dir), "worktree", "remove", "--force", str(wt_dir)], timeout=30)
        shutil.rmtree(tmp_root, ignore_errors=True)


def main() -> int:
    default_root = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description="Wait for CI, merge Loop PR & optionally publish Universal 2 GitHub Release.")
    parser.add_argument("--mode", choices=("merge-only", "merge-and-release", "release-only"), required=True)
    parser.add_argument("--pr", type=int, default=0, help="GitHub PR number (required for merge-only / merge-and-release)")
    parser.add_argument("--repo", default=DEFAULT_REPO)
    parser.add_argument("--repo-dir", default=str(default_root))
    parser.add_argument("--state-dir", default=str(DEFAULT_STATE_DIR))
    parser.add_argument("--version", default="", help="Expected release version X.Y.Z")
    parser.add_argument("--title", default="", help="Short Chinese release title suffix")
    parser.add_argument("--notes-file", default="", help="Path to markdown highlights file")
    parser.add_argument("--ci-timeout", type=int, default=900, help="Seconds to wait for build-and-test CI (default 900)")
    parser.add_argument("--poll-interval", type=int, default=20, help="Seconds between CI polls (default 20)")
    parser.add_argument("--allow-unreleased-high-risk", action="store_true", help="Override unreleased high-risk guard")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    repo_dir = Path(os.path.expanduser(args.repo_dir)).resolve()
    state_dir = Path(os.path.expanduser(args.state_dir)).resolve()

    merge_res: dict[str, Any] | None = None
    if args.mode in ("merge-only", "merge-and-release"):
        if args.pr <= 0:
            print(json.dumps({"ok": False, "error": "--pr is required for merge modes"}, ensure_ascii=False))
            return 1
        merge_res = verify_pr_and_merge(
            repo=args.repo,
            repo_dir=repo_dir,
            pr_num=args.pr,
            ci_timeout=args.ci_timeout,
            poll_interval=args.poll_interval,
            dry_run=args.dry_run,
        )
        if not merge_res.get("ok"):
            print(json.dumps(merge_res, ensure_ascii=False, indent=2))
            return 1
        if args.mode == "merge-only":
            print(json.dumps(merge_res, ensure_ascii=False, indent=2))
            return 0

    rel_res = package_and_publish_release(
        repo=args.repo,
        repo_dir=repo_dir,
        state_dir=state_dir,
        expected_version=args.version,
        title=args.title,
        notes_file=args.notes_file,
        pr_num=args.pr if args.pr > 0 else None,
        allow_unreleased_high_risk=args.allow_unreleased_high_risk,
        dry_run=args.dry_run,
    )
    out = {"ok": rel_res.get("ok", False), "merge": merge_res, "release": rel_res}
    print(json.dumps(out, ensure_ascii=False, indent=2))
    return 0 if rel_res.get("ok") else 1


if __name__ == "__main__":
    sys.exit(main())
