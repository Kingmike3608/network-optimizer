#!/bin/bash
# Controlled experiments for the skill on macOS. Plants known problems, checks the scripts catch them,
# and measures whether focus mode speeds up a CPU-bound target under load. Cleans up after itself.
# Usage: bash tests/macos-experiments.sh        (~2 min, briefly loads every CPU core)
S="$(cd "$(dirname "$0")/.." && pwd)/.claude/skills/network-optimizer/scripts"
PASS=0; FAIL=0
export XDG_STATE_HOME=$(mktemp -d)   # keep the planted hogs out of the real run history
ok()   { echo "  PASS: $1"; PASS=$((PASS+1)); }
bad()  { echo "  FAIL: $1"; FAIL=$((FAIL+1)); }
check(){ if eval "$2"; then ok "$1"; else bad "$1"; fi; }
PIDS=(); cleanup() { kill "${PIDS[@]}" 2>/dev/null; bash "$S/focus.sh" stop >/dev/null 2>&1; rm -rf "$XDG_STATE_HOME"; }
trap cleanup EXIT

echo "== Exp 1: diagnose.sh detects planted hogs"
python3 -c "while True: pass" cpuhog & CPU=$!; PIDS+=($CPU)
python3 -c "import time; b=bytearray(1024*1024*1024); [b.__setitem__(i,1) for i in range(0,len(b),4096)]; time.sleep(300)" memhog & MEM=$!; PIDS+=($MEM)
# Cloudflare caps a request somewhere between 25 MB and 100 MB, so loop 25 MB downloads.
(while :; do curl -s -o /dev/null --max-time 20 'https://speed.cloudflare.com/__down?bytes=25000000'; done) & NET=$!; PIDS+=($NET)
sleep 6   # let the memory fill and the download get going
OUT=$(bash "$S/diagnose.sh" 2>&1)
sect() { echo "$OUT" | awk -v s="=== $1" 'index($0,s)==1{f=1;next} /^=== /{f=0} f'; }
check "CPU hog (pid $CPU) in Top CPU" '[ -n "$(sect "Top CPU" | awk -v p=$CPU "\$1==p")" ]'
check "CPU hog near 100%" '[ "$(sect "Top CPU" | awk -v p=$CPU "\$1==p{print int(\$2)}")" -ge 80 ]'
check "Memory hog (pid $MEM) in Top memory" '[ -n "$(sect "Top memory" | awk -v p=$MEM "\$1==p")" ]'
check "Download (curl) in Top bandwidth" 'sect "Top bandwidth" | grep -q "^curl\."'
check "Download is the top bandwidth user" 'sect "Top bandwidth" | head -1 | grep -q "^curl\."'
check "Latency section has numbers" 'sect "Latency" | grep -q "round-trip"'
check "DNS timings present" 'sect "DNS lookup" | grep -qE "[0-9]+ ms"'
check "Wi-Fi signal reported" 'sect "Wi-Fi" | grep -q "Signal"'
check "Battery reported" 'sect "Power" | grep -q "InternalBattery\|AC Power"'
kill $CPU $MEM $NET 2>/dev/null; pkill -f "speed.cloudflare.com/__down" 2>/dev/null; wait 2>/dev/null

echo "== Exp 2: focus mode speeds up the target under full CPU load"
N=$(( $(sysctl -n hw.ncpu) * 2 ))
for i in $(seq $N); do python3 -c "while True: pass" loadhog & PIDS+=($!); done
# Target: counts loop iterations, prints "<epoch> <count>" each second for 36s.
# Phases are compared by timestamp because focus start/stop take a second or two.
LOG=$(mktemp)
python3 -u -c "
import time,sys
end=time.time()+36
while time.time()<end:
    n=0; t=time.time()+1
    while time.time()<t: n+=1
    print(int(t), n, flush=True)" focustarget > "$LOG" & TGT=$!; PIDS+=($TGT)
sleep 12; bash "$S/focus.sh" start focustarget >/dev/null; T1=$(date +%s)
sleep 12; T2=$(date +%s); bash "$S/focus.sh" stop >/dev/null; T3=$(date +%s)
wait $TGT
# average of the seconds strictly inside (from, to), skipping 1s at each edge
rate() { awk -v a=$1 -v b=$2 '$1>a+1 && $1<b-1 {s+=$2; n++} END{printf "%d", n?s/n:0}' "$LOG"; }
T0=$(head -1 "$LOG" | cut -d' ' -f1); TE=$(tail -1 "$LOG" | cut -d' ' -f1)
B=$(rate $T0 $((T1-2))); F=$(rate $T1 $T2); A=$(rate $T3 $TE)
echo "  target iterations/s: before=$B  focus=$F  after=$A"
check "Focus at least 1.5x faster than before" '[ $((F*10)) -ge $((B*15)) ]'
check "Speed drops back after stop (within 30% of before)" '[ $((A*10)) -le $((B*13)) ]'
for p in "${PIDS[@]}"; do kill $p 2>/dev/null; done; wait 2>/dev/null; PIDS=(); rm -f "$LOG"

echo "== Exp 3: focus mode edge cases and full restore"
check "start with no matching app refuses" 'bash "$S/focus.sh" start no-such-app-xyz | grep -q "No running process"'
check "stop when off is harmless" 'bash "$S/focus.sh" stop | grep -q "not on"'
check "no state left behind" '[ ! -f "${TMPDIR:-/tmp}/focus-mode.state" ]'
python3 -c "import time; time.sleep(60)" focustarget & TGT=$!; PIDS+=($TGT)
python3 -c "import time; time.sleep(60)" bystander & BY=$!; PIDS+=($BY)
sleep 0.5; BEFORE=$(ps -o pri= -p $BY)
bash "$S/focus.sh" start focustarget >/dev/null
check "second start refuses" 'bash "$S/focus.sh" start focustarget | grep -q "already on"'
check "bystander lowered" '[ "$(ps -o pri= -p $BY)" -le 4 ]'
check "target not lowered" '[ "$(ps -o pri= -p $TGT)" -gt 4 ]'
check "caffeinate watching target" 'pgrep -f "caffeinate -dimsu -w $TGT" >/dev/null'
kill $TGT; sleep 1.5
check "caffeinate exits when target quits" '! pgrep -f "caffeinate -dimsu -w $TGT" >/dev/null'
bash "$S/focus.sh" stop >/dev/null
check "bystander restored to original priority" '[ "$(ps -o pri= -p $BY)" -eq "$BEFORE" ]'
check "state file removed" '[ ! -f "${TMPDIR:-/tmp}/focus-mode.state" ]'

echo; echo "Result: $PASS passed, $FAIL failed"
[ $FAIL = 0 ]
