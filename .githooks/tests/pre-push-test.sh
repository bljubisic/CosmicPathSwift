#!/usr/bin/env bash
#
# pre-push-test.sh — tests for .githooks/pre-push.
#
# Every case gets its own temporary repo, a local bare remote and a fake
# `opencode`, so nothing here calls a model or touches the real remote.
# Usage: .githooks/tests/pre-push-test.sh

set -uo pipefail

HOOKS_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE AI_REVIEW
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
failures=0

# Creates a repo whose main branch is pushed, then checks out `feature`.
new_repo() {
  CASE_DIR="$WORK_DIR/$1"
  mkdir -p "$CASE_DIR/bin" "$CASE_DIR/repo"
  cat > "$CASE_DIR/bin/opencode" <<'STUB'
#!/usr/bin/env bash
echo called >> "$STUB_LOG"
for last; do :; done
cp "$last" "$STUB_LOG.diff"
case "$STUB_MODE" in
  pass) printf 'Looks fine.\n\nVERDICT: PASS\n' ;;
  block) printf 'HIGH a.swift:1 bug\nVERDICT: BLOCK\n' ;;
  garbage) echo 'no idea' ;;
  quoted) printf 'VERDICT: PASS\nBut I found a bug.\n' ;;
  error) echo 'VERDICT: PASS'; exit 1 ;;
  hang) exec sleep 20 ;;
  stubborn) trap '' TERM; exec sleep 20 ;;
esac
STUB
  chmod +x "$CASE_DIR/bin/opencode"
  export STUB_LOG="$CASE_DIR/calls" STUB_MODE=pass
  cd "$CASE_DIR/repo" || exit 1
  git init -q -b main
  git init -q --bare "$CASE_DIR/remote.git"
  git remote add origin "$CASE_DIR/remote.git"
  commit_file base.swift 'let base = 1'
  git push -q origin main
  git config core.hooksPath "$HOOKS_DIR"
  git config ai-review.lint false
  git switch -q -c feature
}

commit_file() {
  mkdir -p "$(dirname "$1")"
  echo "$2" > "$1"
  git add -A
  git commit -q -m "change $1"
}

push() { PATH="$CASE_DIR/bin:$PATH" git push origin "${1:-feature}" > "$CASE_DIR/out" 2>&1; }
calls() { if [ -f "$STUB_LOG" ]; then wc -l < "$STUB_LOG" | tr -d ' '; else echo 0; fi; }

check() {
  local name="$1"; shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name"; sed 's/^/     /' "$CASE_DIR/out"; failures=$((failures + 1)); fi
}
rejected() { ! push "$@"; }
said() { grep -q -- "$1" "$CASE_DIR/out"; }
called() { [ "$(calls)" = "$1" ]; }

new_repo pass; commit_file a.swift 'let a = 1'
check 'PASS lets the push through' push
check 'reviewer sees the change' grep -q 'let a = 1' "$STUB_LOG.diff"

new_repo block; commit_file a.swift 'let a = 1'; STUB_MODE=block
check 'BLOCK rejects the push' rejected
check 'findings are printed' said 'HIGH a.swift:1 bug'
check 'nothing reached the remote' test -z "$(git ls-remote origin feature)"
check 'second BLOCK rejects' rejected
check 'no stop message before the limit' eval '! said "ask the user"'
check 'third BLOCK rejects' rejected
check 'third BLOCK says to ask the user' said 'ask the user'
STUB_MODE=pass
check 'PASS after blocks goes through' push
commit_file b.swift 'let b = 1'; STUB_MODE=block
check 'BLOCK after a PASS rejects' rejected
check 'PASS reset the round counter' said 'round 1 of 3'

for mode in garbage quoted error; do
  new_repo "$mode"; commit_file a.swift 'let a = 1'; STUB_MODE=$mode
  check "$mode reviewer output fails closed" rejected
done

new_repo hang; commit_file a.swift 'let a = 1'; STUB_MODE=hang; git config ai-review.timeout 1
check 'a hanging reviewer fails closed' rejected
check 'timeout is explained' said 'timed out'

# OpenCode itself ignores SIGTERM, so the time limit must end in a SIGKILL.
new_repo stubborn; commit_file a.swift 'let a = 1'; STUB_MODE=stubborn; git config ai-review.timeout 1
started=$SECONDS
check 'a reviewer that ignores SIGTERM fails closed' rejected
check 'it is killed soon after the time limit' test $((SECONDS - started)) -lt 15
check 'its timeout is explained too' said 'timed out'

new_repo unittests; commit_file a.swift 'let a = 1'; git config ai-review.simulator TEST-UDID
printf '#!/bin/sh\necho "error: a test broke"\nexit 65\n' > "$CASE_DIR/bin/xcodebuild"; chmod +x "$CASE_DIR/bin/xcodebuild"
check 'failing unit tests reject the push' rejected
check 'the failing test is shown' said 'a test broke'
check 'no review is spent on failing tests' called 0
printf '#!/bin/sh\nexit 0\n' > "$CASE_DIR/bin/xcodebuild"
check 'passing unit tests go on to the review' push
check 'the review then ran' called 1

# Sleep pauses the time limit and drops the connection to GitHub.
new_repo awake; commit_file a.swift 'let a = 1'
printf '#!/bin/sh\necho "$@" > "%s/awake"\n' "$CASE_DIR" > "$CASE_DIR/bin/caffeinate"; chmod +x "$CASE_DIR/bin/caffeinate"
check 'push with caffeinate available goes through' push
# The hook starts it in the background, so give it a moment to report.
for _ in 1 2 3 4 5; do [ -s "$CASE_DIR/awake" ] && break; sleep 1; done
check 'the Mac is kept awake while the hook runs' grep -qE '^-i -w [0-9]+$' "$CASE_DIR/awake"

new_repo skip; commit_file a.swift 'let a = 1'; export AI_REVIEW=skip
check 'AI_REVIEW=skip pushes' push
check 'AI_REVIEW=skip calls no reviewer' called 0
unset AI_REVIEW

new_repo delete; commit_file a.swift 'let a = 1'; push
check 'deleting a branch needs no review' push :feature
check 'deletion made no extra call' called 1

new_repo excluded; commit_file App.xcodeproj/project.pbxproj 'noise'
check 'project-file-only change pushes' push
check 'project-file-only change is not reviewed' called 0

new_repo incremental; commit_file a.swift 'let a = 1'; push; commit_file b.swift 'let b = 1'
check 'second push goes through' push
check 'second push reviews only new commits' eval '! grep -q "let a = 1" "$STUB_LOG.diff"'

new_repo cached; commit_file a.swift 'let a = 1'; push
git -C "$CASE_DIR/remote.git" update-ref -d refs/heads/feature; git fetch -q --prune
check 'retry of a reviewed push goes through' push
check 'retry reuses the earlier PASS' called 1

new_repo toolarge; commit_file a.swift 'let a = 1'; git config ai-review.max-bytes 10
check 'an oversized diff fails closed' rejected
check 'oversized diff is not sent' called 0

echo
[ "$failures" -eq 0 ] && echo 'All tests passed.' || echo "$failures test(s) failed."
[ "$failures" -eq 0 ]
