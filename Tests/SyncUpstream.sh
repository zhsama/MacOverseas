#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C
export GIT_CONFIG_GLOBAL=/dev/null
# Exercise real pushes and merges against disposable repositories, with no network or personal keys.
script=$(cd "$(dirname "$0")/.." && pwd)/.github/sync-upstream.sh
lab=$(mktemp -d "${TMPDIR:-/tmp}/sync-test.XXXXXXXX")
trap 'rm -rf "$lab"' EXIT
mirror="$lab/origin.git"
branch=fix/gateway-privacy
export RUNNER_TEMP="$lab" GITHUB_OUTPUT="$lab/output" GITHUB_STEP_SUMMARY="$lab/summary"
git init -q -b main --bare "$mirror"
git init -q -b main "$lab/source"
cd "$lab/source"
ssh-keygen -q -t ed25519 -N '' -f "$lab/robot" -C test-robot
ssh-keygen -q -t ed25519 -N '' -f "$lab/other" -C wrong-key
git config user.name "Lab"
git config user.email lab@example.invalid
git config gpg.format ssh
git config user.signingkey "$lab/other"
git config commit.gpgsign true
git remote add origin "$mirror"
echo original >example
git add example
git commit -qm root
root=$(git rev-parse HEAD)
git push -q origin HEAD
git switch -qc "$branch"
mkdir -p .github/workflows
echo fixture > .github/workflows/sync.yml
awk '{print "sync@macoverseas.invalid namespaces=\"git\"", $1, $2}' "$lab/robot.pub" >.github/rebase-signers
echo privacy >example
git add .
git commit -qm privacy
echo 'ci' >.github/workflows/package.yml
git add .
git commit -qm automation
git push -q origin HEAD
old=$(git rev-parse HEAD)
tip() { git --git-dir="$mirror" rev-parse "refs/heads/$1"; }

runjob() {
  local job target signing
  target=$1
  signing=${2:-robot}
  job=$(mktemp -d "$lab/job.XXXXXXXX")
  : >"$GITHUB_OUTPUT"
  : >"$GITHUB_STEP_SUMMARY"
  git clone -q -b "$branch" "$mirror" "$job"
  git -C "$job" fetch -q --no-tags "$lab/source" "$target:refs/remotes/upstream/main"
  export GITHUB_SHA
  GITHUB_SHA=$(git -C "$job" rev-parse HEAD)
  # Push from a second checkout after the runner has captured the old tip.
  if [[ "$signing" == 'race' ]]; then
    git push -q origin "$concurrent:refs/heads/$branch"
    signing=robot
  fi
  if [[ "$signing" == 'stale' ]]; then
    GITHUB_SHA="$root"
    signing=robot
  fi
  (cd "$job" && REBASE_SIGNING_KEY="$(cat "$lab/$signing")" bash "$script")
}

expect_failure() {
  if runjob "$@" >"$lab/failure.log" 2>&1; then
    echo 'Expected the sync to stop' >&2
    exit 1
  fi
  test ! -s "$GITHUB_OUTPUT"
  test -z "$(find "$lab" -maxdepth 1 -type d -name 'rebase.*')"
}

runjob "$root"
test "$(tip "$branch")" = "$old"
test "$(cat "$GITHUB_OUTPUT")" = "revision=$old"
echo "PASS retry an unpublished build without another merge"

git tag "privacy-${old:0:12}" "$old"
git push -q origin "refs/tags/privacy-${old:0:12}"
runjob "$root"
test "$(tip "$branch")" = "$old"
test ! -s "$GITHUB_OUTPUT"
echo "PASS an already published revision skips packaging"

git switch -q main
echo fresh >extra
git add .
git commit -qm upstream
target=$(git rev-parse HEAD)
expect_failure "$target" stale
test "$(tip main)" = "$root"
test "$(tip "$branch")" = "$old"
echo "PASS stale workflow does not write"
expect_failure "$target" other
test "$(tip main)" = "$target"
test "$(tip "$branch")" = "$old"
echo "PASS invalid signing key stops publication"
runjob "$target"
merged=$(tip "$branch")
test "$(tip main)" = "$target"
test "$merged" != "$old"
test "$(cat "$GITHUB_OUTPUT")" = "revision=$merged"
git fetch -q origin
test "$(git rev-parse "$merged^1")" = "$old"
test "$(git rev-parse "$merged^2")" = "$target"
test "$(git show "$merged:example")" = privacy
test "$(git show "$merged:extra")" = fresh
git show "$old:.github/rebase-signers" >"$lab/source-signer"
git -c gpg.ssh.allowedSignersFile="$lab/source-signer" verify-commit "$merged"
echo "PASS signed merge after failed sync outputs exact package revision"

git switch -q --detach "$merged"
echo human >human
git add .
git commit -qm concurrent
concurrent=$(git rev-parse HEAD)
git switch -q main
echo another >>extra
git commit -qam another
target=$(git rev-parse HEAD)
expect_failure "$target" race
grep -q "rejected" "$lab/failure.log"
test "$(tip "$branch")" = "$concurrent"
test "$(tip main)" = "$target"
echo "PASS concurrent human push survives a non-fast-forward rejection"
runjob "$target"
merged=$(tip "$branch")
test "$(git --git-dir="$mirror" show "$merged:human")" = human
test "$(git --git-dir="$mirror" rev-parse "$merged^1")" = "$concurrent"
test "$(git --git-dir="$mirror" rev-parse "$merged^2")" = "$target"
echo "PASS retry retains new human commit"

echo conflict >example
git commit -qam conflict
target=$(git rev-parse HEAD)
for _ in 1 2; do
  expect_failure "$target"
  grep -q '    example' "$GITHUB_STEP_SUMMARY"
  test "$(tip main)" = "$target"
  test "$(tip "$branch")" = "$merged"
done
echo 'PASS conflicts report files, preserve branch and retry even after main advanced'
expect_failure "$root"
test "$(tip main)" = "$target"
test "$(tip "$branch")" = "$merged"
echo 'PASS diverged mirror stops before writes'
mkdir -p .github/workflows
echo different >.github/workflows/new.yml
git add .
git commit -qm workflows
expect_failure "$(git rev-parse HEAD)"
test "$(tip main)" = "$target"
test "$(tip "$branch")" = "$merged"
echo 'PASS unreviewed workflow changes blocked'
