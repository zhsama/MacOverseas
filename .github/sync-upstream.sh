#!/usr/bin/env bash
# Run from a disposable, full checkout. The workflow copies this file outside the tree first.
set -euo pipefail
umask 077
branch=fix/gateway-privacy
old=$(git rev-parse "refs/remotes/origin/$branch")
mirror=$(git rev-parse refs/remotes/origin/main)
target=$(git rev-parse refs/remotes/upstream/main)

printf 'Upstream main: %s\nFork main: %s\nPrivacy branch: %s\n' "$target" "$mirror" "$old"

fail() {
  echo "::error::$1" >&2
  echo "$1" >> "$GITHUB_STEP_SUMMARY"
  exit 1
}

[[ "$GITHUB_SHA" == "$old" ]] || fail "Privacy branch changed since this run started. Retry on its new tip."
git merge-base --is-ancestor "$mirror" "$target" || fail "origin/main diverged from upstream. No branches updated."
# Never accept upstream changes to the privileged job, its signer or the workflows it can run.
git diff --quiet "$old...$target" -- .github/workflows .github/sync-upstream.sh .github/rebase-signers ||
  fail "Upstream changed the automation. Review it before syncing."

if [[ "$mirror" != "$target" ]]; then
  git push origin "$target:refs/heads/main"
fi
echo "origin/main is at $target." >> "$GITHUB_STEP_SUMMARY"

[[ -n "${REBASE_SIGNING_KEY:-}" ]] || fail "Missing the dedicated rebase signing key."
tmp=$(mktemp -d "$RUNNER_TEMP/rebase.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
printf '%s\n' "$REBASE_SIGNING_KEY" > "$tmp/key"
unset REBASE_SIGNING_KEY
cp .github/rebase-signers "$tmp/signers"
public=$(ssh-keygen -y -P '' -f "$tmp/key" | cut -d' ' -f1,2)
[[ "$(cut -d' ' -f3,4 "$tmp/signers")" == "$public" ]] ||
  fail "The CI signing key does not match the pinned public key."
echo "Verified the CI signing key." >> "$GITHUB_STEP_SUMMARY"

# A previous run may have updated the mirror and then failed during rebase.
if git merge-base --is-ancestor "$target" "$old"; then
  echo "Privacy branch is up to date." | tee -a "$GITHUB_STEP_SUMMARY"
  # A package can fail after a successful push. The full checkout includes all release tags.
  if ! git show-ref --verify --quiet "refs/tags/privacy-${old:0:12}"; then
    echo "No release for this revision. Retrying the build." | tee -a "$GITHUB_STEP_SUMMARY"
    echo "revision=$old" >> "$GITHUB_OUTPUT"
  fi
  exit 0
fi

git config user.name "MacOverseas Sync"
git config user.email "sync@macoverseas.invalid"
git config gpg.format ssh
git config user.signingkey "$tmp/key"
git config gpg.ssh.allowedSignersFile "$tmp/signers"

git switch --detach "$old"
if ! git rebase --gpg-sign --no-fork-point "$target"; then
  git diff --name-only --diff-filter=U | sed 's/^/    /' | tee -a "$GITHUB_STEP_SUMMARY"
  git rebase --abort || true
  fail "Rebase failed. The privacy branch was not updated. See the log for conflicts or signing errors."
fi

git merge-base --is-ancestor "$target" HEAD
git rev-list "$target..HEAD" | while read -r commit; do
  git verify-commit "$commit"
done
git diff --quiet "$old" HEAD -- .github/workflows .github/sync-upstream.sh .github/rebase-signers ||
  fail "Rebase changed the trusted automation. The privacy branch was not updated."
git push --force-with-lease="refs/heads/$branch:$old" origin "HEAD:refs/heads/$branch"
revision=$(git rev-parse HEAD)
echo "Rebased $branch from $old to $revision." >> "$GITHUB_STEP_SUMMARY"
echo "revision=$revision" >> "$GITHUB_OUTPUT"
