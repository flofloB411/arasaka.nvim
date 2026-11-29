#!/bin/sh
# All tests: headless suites (Lua) and terminal suites (Python + pty).
# Usage: scripts/test.sh [headless|pty|all]   - test data only under /tmp, removed afterwards.
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WHAT=${1:-all}
# NVIM=/path/to/nvim scripts/test.sh headless: test another Neovim build
NVIM=${NVIM:-nvim}
# clean PATH like a fresh login shell; CI passes its own (TEST_PATH=$PATH)
TEST_PATH=${TEST_PATH:-/usr/local/sbin:/usr/local/bin:/usr/bin:/bin}
# also test the optional folder index helpers when this machine has them
# (ARASAKA_INTEGRATIONS=0 forces them off, e.g. to mimic CI)
INTEG=0
[ -x "$HOME/.local/bin/dirfind" ] && [ -f "$HOME/.cache/dirindex/dirs.txt" ] && INTEG=1
[ "${ARASAKA_INTEGRATIONS:-}" = 0 ] && INTEG=0
export ARASAKA_INTEGRATIONS=$INTEG
FAIL=0
BASE=$(mktemp -d /tmp/ak-test.XXXXXX)  # name without "arasaka": tests look for that word in output
trap 'rm -rf "$BASE"' EXIT INT TERM

run_headless() {
  suite=$1
  T="$BASE/$(basename "$suite" .lua)"
  mkdir -p "$T/data" "$T/state" "$T/cache" "$T/config" "$T/work"
  timeout -s KILL 120 env -i HOME="$HOME" USER="${USER:-test}" TERM=xterm-256color \
    PATH="$TEST_PATH" LANG=C.UTF-8 XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" \
    XDG_DATA_HOME="$T/data" XDG_STATE_HOME="$T/state" XDG_CACHE_HOME="$T/cache" XDG_CONFIG_HOME="$T/config" \
    TESTDIR="$T/work" REPO="$ROOT" ARASAKA_INTEGRATIONS="$INTEG" \
    "$NVIM" --headless -u "$ROOT/tests/minimal_init.lua" -i NONE -c "luafile $suite" >"$T/out.txt" 2>&1
  code=$?
  ok=$(grep -c '^OK' "$T/out.txt")
  bad=$(grep -c '^FAIL' "$T/out.txt")
  printf '%-28s %4s OK  %3s FAIL  (exit %s)\n' "$(basename "$suite")" "$ok" "$bad" "$code"
  grep -E '^(FAIL|ABORT|LUA)' "$T/out.txt" | sed 's/^/    /'
  if [ "$bad" != 0 ] || [ "$code" != 0 ] || [ "$ok" = 0 ]; then FAIL=1; fi
}

if [ "$WHAT" = headless ] || [ "$WHAT" = all ]; then
  for s in "$ROOT"/tests/headless/test_*.lua; do run_headless "$s"; done
fi
if [ "$WHAT" = pty ] || [ "$WHAT" = all ]; then
  for s in "$ROOT"/tests/pty/*test.py; do
    out="$BASE/$(basename "$s").txt"
    mkdir -p "$BASE/pty-$(basename "$s" .py)"
    timeout -s KILL 300 python3 -I "$s" "$BASE/pty-$(basename "$s" .py)" >"$out" 2>&1
    code=$?
    ok=$(grep -c '^OK' "$out"); bad=$(grep -c '^FAIL' "$out")
    printf '%-28s %4s OK  %3s FAIL  (exit %s)\n' "$(basename "$s")" "$ok" "$bad" "$code"
    grep -E '^(FAIL|ABORT|Traceback)' "$out" | sed 's/^/    /'
    if [ "$bad" != 0 ] || [ "$code" != 0 ] || [ "$ok" = 0 ]; then FAIL=1; fi
  done
fi
exit $FAIL
