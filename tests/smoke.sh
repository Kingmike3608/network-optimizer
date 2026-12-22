#!/bin/bash
# Quick check that the scripts work on this system: macOS, Linux, or Windows (Git Bash).
# GitHub runs it on all three (.github/workflows/test.yml). ~40s; briefly lowers other apps' priority, then restores it.
S="$(cd "$(dirname "$0")/.." && pwd)/.claude/skills/network-optimizer/scripts"
export XDG_STATE_HOME=$(mktemp -d)   # keep test numbers out of the real run history
OS=$(uname -s); case "$OS" in MINGW*|MSYS*|CYGWIN*) OS=Windows;; esac
FAIL=0; PIDS=()
trap 'kill "${PIDS[@]}" 2>/dev/null; bash "$S/focus.sh" stop >/dev/null 2>&1; rm -rf "$XDG_STATE_HOME"' EXIT
check() { if eval "$2"; then echo "  PASS: $1"; else echo "  FAIL: $1"; FAIL=$((FAIL+1)); fi; }
sect() { echo "$OUT" | awk -v s="=== $1" 'index($0,s)==1{f=1;next} /^=== /{f=0} f'; }

echo "== diagnose on $OS"
bash -c 'while :; do :; done' & HOG=$!; PIDS+=($HOG)
OUT=$(bash "$S/diagnose.sh" 2>&1 | tr -d '\r'); kill $HOG
echo "$OUT"; echo "== checks"
check "host line shows uptime" 'sect Host | grep -q "up [0-9]"'
for s in Memory "CPU load" "Top CPU" "Top memory" "Starts at login" "Default route" "DNS servers" "DNS lookup time" "DNS interception" "Latency"; do
  check "$s has content" '[ -n "$(sect "$s" | tr -d "[:space:]")" ]'
done
check "default route found a gateway" 'sect "Default route" | grep -qE "gateway=[0-9]"'
check "busy loop near the top of Top CPU, 70% or more" 'sect "Top CPU" | grep -i bash | grep -oE "[0-9]+(\.[0-9]+)?" | awk "\$1>=70 && \$1<=130{f=1} END{exit !f}"'
check "no script errors in the output" '! echo "$OUT" | grep -qE "command not found|syntax error|CategoryInfo|ParserError"'
if [ "$OS" != Windows ]; then
  check "first run has nothing to compare" 'sect "Compared" | grep -q "first run"'
  OUT=$(bash "$S/diagnose.sh" 2>&1)
  check "second run compares with a dated first run" 'sect "Compared" | grep -qE "^router .*-> .*\(was [A-Z][a-z]+ [0-9]+"'
fi

echo "== focus mode"
prio() { case $OS in
  Windows) powershell.exe -NoProfile -Command "(Get-Process perl | Select-Object -First 1).PriorityClass" | tr -d '\r';;
  Darwin) ps -o pri= -p $BY | tr -d ' ';; *) ps -o ni= -p $BY | tr -d ' ';; esac; }
sleep 90 & PIDS+=($!); perl -e 'select(undef,undef,undef,90)' & BY=$!; PIDS+=($BY); sleep 1
# GitHub's Windows machines start programs at low priority, which focus mode rightly leaves alone.
[ "$OS" = Windows ] && powershell.exe -NoProfile -Command "Get-Process perl | ForEach-Object { \$_.PriorityClass = 'Normal' }"
BEFORE=$(prio)
START=$(bash "$S/focus.sh" start sleep 2>&1); DURING=$(prio); echo "$START"
check "no errors from focus mode" '! echo "$START" | grep -qiE "error|not found"'
check "status says on" 'bash "$S/focus.sh" status | grep -qi "on.*target"'
check "other app lowered ($BEFORE -> $DURING)" '[ -n "$DURING" ] && [ "$DURING" != "$BEFORE" ]'
bash "$S/focus.sh" stop; AFTER=$(prio)
check "other app restored ($AFTER)" '[ "$AFTER" = "$BEFORE" ]'
check "stop again is harmless" 'bash "$S/focus.sh" stop | grep -q "not on"'

echo; echo "Result on $OS: $FAIL failed"; [ $FAIL = 0 ]
