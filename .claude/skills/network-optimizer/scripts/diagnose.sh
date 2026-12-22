#!/bin/bash
# Read-only system + network snapshot for macOS or Linux (Windows: hands off to diagnose.ps1). Changes no settings;
# a local run saves its numbers in ~/.local/state/network-optimizer so the next run can show what changed.
# Usage: diagnose.sh [--speed]   (--speed adds a ~40s throughput/bufferbloat test)
# Runs locally, or on a remote device: ssh host 'bash -s' < diagnose.sh

case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
  exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$(dirname "$0")")\\diagnose.ps1" ${1:+-Speed};; esac

OS=$(uname -s)
T=$(mktemp -d) || exit 1; trap 'rm -rf "$T"' EXIT
sec() { printf '\n=== %s ===\n' "$1"; }
mac() { [ "$OS" = Darwin ]; }
# Run section functions side by side, each into its own file, so the slowest one sets the time.
par() { local f; for f in "$@"; do "$f" > "$T/$f" 2>/dev/null & done; wait; }

if mac; then
  IF=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
  GW=$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')
else
  IF=$(ip route show default 2>/dev/null | awk '{print $5; exit}')
  GW=$(ip route show default 2>/dev/null | awk '{print $3; exit}')
fi

# --- processes -------------------------------------------------------------------------------------
# One 3s-average sample feeds all three tables: a 1s reading flags harmless blips as CPU hogs.
# Lines are "pid cpu energy mem command"; energy exists on macOS only.
sample() {
  if mac; then  # top under-reads %CPU in its 2nd sample (58% for a 100% loop); the 3rd is accurate.
    top -l 3 -s 3 -stats pid,cpu,power,mem,command | awk '/^PID/{n++; next} n==3 && $5!="top"'
  else          # ps %cpu is an average since the process started, so it misses a new hog; top's 2nd sample doesn't.
    top -b -w 200 -n 2 -d 3 | awk '/^ *PID/{n++; next} n==2 && $12!="top" {print $1, $9, "-", "-", $12}'
  fi
}
table() {  # stdin: sample lines, already sorted
  printf '%-7s %6s %7s %7s %12s  %s\n' PID %CPU ENERGY MEM RUNNING COMMAND
  head -8 | while read -r pid cpu pow mem cmd; do
    [ "$mem" = - ] && mem=$(ps -o rss= -p "$pid" | awk '{printf "%dM", $1/1024}')
    printf '%-7s %6s %7s %7s %12s  %s\n' "$pid" "$cpu" "$pow" "${mem%[+-]}" "$(ps -o etime= -p "$pid" | tr -d ' ')" "$cmd"
  done
}
top_cpu()    { sec "Top CPU (3s average, % of one core)"; sort -k2,2rn "$T/sample" | table; }
top_energy() { mac && { sec "Top energy impact"; sort -k3,3rn "$T/sample" | table; }; }
top_mem()    { sec "Top memory"
  if mac; then sort -k4,4rh "$T/sample" | table
  else ps -eo pid=,rss=,comm= --sort=-rss | awk '{print $1, "-", "-", int($2/1024) "M", $3}' | table; fi; }

# --- system ----------------------------------------------------------------------------------------
host() { sec "Host"; echo "$(hostname) ($OS), $(uptime | sed -E 's/.*(up .*), +[0-9]+ users?.*/\1/; s/  +/ /g')"; }
memory() {
  sec "Memory"
  if mac; then memory_pressure -Q | tail -1; echo "swap: $(sysctl -n vm.swapusage)"
  else free -h; grep -E 'MemAvailable|SwapFree' /proc/meminfo; fi
}
load() {
  if mac; then sec "CPU load (1/5/15 min, $(sysctl -n hw.ncpu) cores)"; sysctl -n vm.loadavg
  else sec "CPU load (1/5/15 min, $(nproc) cores)"; cut -d' ' -f1-3 /proc/loadavg; fi
}
power() {
  sec "Power"
  if mac; then
    pmset -g batt | tail -n +2
    system_profiler SPPowerDataType | grep -E 'Cycle Count|Condition|Maximum Capacity'
    pmset -g | grep -E 'lowpowermode|powermode'
    pmset -g therm | grep -v 'No .* recorded'
    sec "Apps keeping the Mac awake"
    pmset -g assertions | awk '/Listed by owning process/{f=1;next} /kernel assertions/{f=0} f && /pid/' | grep -v UserIsActive
  else
    for b in /sys/class/power_supply/BAT*; do [ -d "$b" ] && echo "$(basename "$b"): $(cat "$b"/capacity)% $(cat "$b"/status)"; done
    sed 's/^/power profile: /' /sys/firmware/acpi/platform_profile
    for z in /sys/class/thermal/thermal_zone*/temp; do [ -f "$z" ] && echo "$z $(( $(cat "$z") / 1000 ))C"; done | head -4
  fi
}
startup() {
  sec "Starts at login"
  if mac; then
    # perl's alarm gives up after 8s if macOS is waiting on a permission prompt nobody can see (SSH).
    perl -e 'alarm shift; exec @ARGV' 8 osascript -e 'set o to ""' -e 'tell application "System Events" to repeat with i in login items' \
      -e 'set o to o & (name of i) & "  " & (path of i) & linefeed' -e 'end repeat' -e 'return o' | grep . || echo "no login items, or not allowed to list them"
    ls ~/Library/LaunchAgents /Library/LaunchAgents | grep '\.plist$' | sort -u | sed 's/^/background: /'
  else ls ~/.config/autostart | grep . || echo "no autostart apps"; fi
}
security() {
  mac || return
  sec "Security"
  spctl --status 2>&1 | sed 's/assessments/Gatekeeper (checks apps from unknown developers):/'
  /usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate
}

# --- network ---------------------------------------------------------------------------------------
link() {
  sec "Default route"; echo "interface=$IF gateway=$GW"
  sec "Interface"
  if mac; then ifconfig "$IF" | grep -E 'inet |media|status|mtu'
  else ip -brief addr show "$IF"; sed 's/^/mtu /' "/sys/class/net/$IF/mtu"; fi
}
wifi() {
  sec "Wi-Fi"
  if mac; then system_profiler SPAirPortDataType | awk '/Current Network Information:/{f=1} f&&/PHY Mode|Channel|Signal|Transmit Rate|Security/{print} /Other Local Wi-Fi Networks:/{exit}'
  else (iw dev "$IF" link || echo "not Wi-Fi / iw missing") | grep -E 'SSID|signal|bitrate|freq|[Nn]ot'; fi
}
latency() {
  sec "Latency (gateway = local link, 1.1.1.1 = internet)"
  local h; for h in "$GW" 1.1.1.1; do [ -n "$h" ] && ping -c 10 -i 0.2 "$h" | tail -2 | grep . | sed "s/^/$h: /"; done
}
dns() {
  sec "DNS servers"
  if mac; then scutil --dns | awk '/nameserver\[/{print $3}' | sort -u; else resolvectl dns || grep nameserver /etc/resolv.conf; fi
  sec "DNS lookup time"
  command -v dig >/dev/null || { echo "dig not installed; skipped"; return; }
  # dig's own timer: timing the command from outside adds ~40ms of program start-up.
  local d; for d in google.com apple.com cloudflare.com; do echo "$d $(dig +noall +stats +time=2 +tries=1 "$d" | awk '/Query time/{print $4" ms"; f=1} END{if(!f) print "no answer"}')"; done
  sec "DNS interception"
  # 192.0.2.53 is a reserved documentation address that never runs DNS: an answer means the
  # router or ISP answers all DNS itself, so changing DNS servers has no effect on this network.
  if dig +short +time=2 +tries=1 example.com @192.0.2.53 | grep -qE '^[0-9.]+$'; then
    echo "INTERCEPTED: DNS queries to any server are answered by the router/ISP"
  else echo "not intercepted"; fi
}
conns() { grep -o '(("[^"]*"' | tr -d '("' | sort | uniq -c | sort -rn | head -8; }  # stdin: ss -p output
bandwidth() {
  if mac; then
    sec "Top bandwidth users (bytes in/out, 2s sample)"
    # -L 2 prints two samples; the last line per process wins, which is the 2s delta.
    nettop -P -d -L 2 -s 2 -J bytes_in,bytes_out -x | awk -F, '$1!="" && $2 ~ /^[0-9]+$/ {in_[$1]=$2; out[$1]=$3}
      END {for (p in in_) if (in_[p]+out[p]>0) printf "%d %s in=%.1fKB out=%.1fKB\n", in_[p]+out[p], p, in_[p]/1024, out[p]/1024}' | sort -rn | head -8 | cut -d' ' -f2-
  else
    local n; n=$(command -v nethogs >/dev/null && sudo -n nethogs -t -c 2 | tail -10)
    if [ -n "$n" ]; then sec "Top bandwidth users (KB/s sent, received)"; echo "$n"
    else sec "Top network users (open connections per process)"; ss -tunp | conns; fi
  fi
}
lan() { sec "Devices on this LAN"; if mac; then arp -an | grep -v incomplete; else ip neigh | grep -v FAILED; fi; }
speed() {
  sec "Throughput + responsiveness (bufferbloat)"
  if command -v networkQuality >/dev/null; then networkQuality -s 2>&1
  else  # no built-in test on Linux: time a 25 MB download from Cloudflare
    curl -s -o /dev/null -w '%{speed_download}\n' 'https://speed.cloudflare.com/__down?bytes=25000000' | awk '{printf "download: %.1f Mbit/s\n", $1*8/1e6}'
  fi
}

# --- compare with the last run ----------------------------------------------------------------------
metrics() {  # "name<TAB>value" for each number worth tracking; reads the finished section files
  cd "$T" || return
  printf 'time since restart\t%s\n' "$(sed -nE 's/.*, up (.*)/\1/p' host)"
  awk '/free percentage/{print "memory free\t" $NF} /MemAvailable/{a=$2} END{if(a) printf "memory available\t%d MB\n", a/1024}' memory
  awk '/^swap:/{for(i=1;i<NF;i++) if($i=="used") print "swap used\t" $(i+2)} /^Swap:/{print "swap used\t" $3}' memory
  awk '$1 ~ /^[0-9]+$/{m=$4; $1=$2=$3=$4=$5=""; sub(/^ +/,""); print "biggest app\t" m " " $0; exit}' top_mem
  printf 'router\t%s\n' "$GW"
  awk -v gw="$GW:" '{n=($1==gw)?"router":"internet"} /packet loss/{for(i=1;i<=NF;i++) if($i ~ /%/) print n " packet loss\t" $i}
    /min\/avg/{split($0,a,"/"); printf "%s ping\t%.0f ms\n", n, a[5]}' latency
  awk '/ ms$/{s+=$2; n++} END{if(n) printf "DNS lookup\t%.0f ms\n", s/n}' dns
  awk -F': ' '/Signal/{split($2,a," /"); print "Wi-Fi signal\t" a[1]} /signal:/{print "Wi-Fi signal\t" $2}' wifi
  [ -f speed ] && awk '/^Downlink capacity|^download/{print "download\t" $(NF-1) " " $NF} /^Uplink capacity/{print "upload\t" $(NF-1) " " $NF}
    /Responsiveness/ && match($0,/[0-9]+ RPM/) {printf "lag during %s\t%.0f ms\n", ($1=="Uplink")?"upload":"download", 60000/substr($0,RSTART,RLENGTH-4)}' speed
}
compare() {  # each number keeps its own date, so a run without --speed doesn't lose the last speed result
  local h="${XDG_STATE_HOME:-$HOME/.local/state}/network-optimizer/last.tsv"
  mkdir -p "$(dirname "$h")" && touch "$h" || return
  metrics > "$T/now"
  sec "Compared with the last run"
  awk -F'\t' -v new="$T/new" -v now="$(date '+%b %d %H:%M')" '
    FILENAME==ARGV[1] {v[$1]=$2; d[$1]=$3; next}  # not NR==FNR: the file is empty on the first run
    {if ($1 in v) {printf "%-22s %18s -> %-18s (was %s)\n", $1, v[$1], $2, d[$1]; n++}; print $1 "\t" $2 "\t" now > new; seen[$1]=1}
    END {if (!n) print "first run on this computer; nothing to compare yet"
         for (k in v) if (!(k in seen)) print k "\t" v[k] "\t" d[k] > new}' "$h" "$T/now"
  [ -s "$T/new" ] && cp "$T/new" "$h"
}

# Quiet readings first, so the script's own busier checks don't show up in them; the speed test runs alone.
par sample latency bandwidth load
par host memory top_cpu top_mem top_energy power startup security link wifi dns lan
[ "$1" = --speed ] && par speed
for f in host memory load top_cpu top_mem top_energy power startup security link wifi dns latency bandwidth lan speed; do
  [ -f "$T/$f" ] && cat "$T/$f"
done
# Over SSH the script arrives on stdin, not as a file: leave nothing behind on that device.
[ -f "$0" ] && compare
exit 0
