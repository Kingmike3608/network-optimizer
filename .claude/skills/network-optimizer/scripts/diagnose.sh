#!/bin/bash
# Read-only system + network snapshot for macOS or Linux (Windows: hands off to diagnose.ps1). Changes nothing.
# Usage: diagnose.sh [--speed]   (--speed adds a ~20s throughput/bufferbloat test)
# Runs locally, or on a remote device: ssh host 'bash -s' < diagnose.sh

case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
  exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$(dirname "$0")")\\diagnose.ps1" ${1:+-Speed};; esac

sec() { printf '\n=== %s ===\n' "$1"; }
OS=$(uname -s)

sec "Host"; echo "$(hostname) ($OS)"

if [ "$OS" = Darwin ]; then
  sec "Memory"
  memory_pressure -Q 2>/dev/null | tail -1
  echo "swap: $(sysctl -n vm.swapusage)"
  sec "CPU load (1/5/15 min, $(sysctl -n hw.ncpu) cores)"; sysctl -n vm.loadavg
  # top under-reads %CPU/power in its 2nd sample (58% for a 100% loop); the 3rd is accurate.
  sec "Top CPU"; top -l 3 -s 1 -n 8 -o cpu -stats pid,command,cpu,mem 2>/dev/null | awk '/^PID/{n++} n==3'
  sec "Top memory"; top -l 1 -n 8 -o mem -stats pid,command,mem,cpu 2>/dev/null | awk '/^PID/{f=1} f'
  sec "Top energy impact"; top -l 3 -s 1 -n 8 -o power -stats pid,command,power,cpu 2>/dev/null | awk '/^PID/{n++} n==3'
  sec "Power"
  pmset -g batt | tail -n +2
  system_profiler SPPowerDataType 2>/dev/null | grep -E 'Cycle Count|Condition|Maximum Capacity'
  pmset -g | grep -E 'lowpowermode|powermode'
  pmset -g therm | grep -v 'No .* recorded'
  sec "Apps keeping the Mac awake"
  pmset -g assertions | awk '/Listed by owning process/{f=1;next} /kernel assertions/{f=0} f && /pid/' | grep -v UserIsActive
else
  sec "Memory"; free -h; grep -E 'MemAvailable|SwapFree' /proc/meminfo
  sec "CPU load (1/5/15 min, $(nproc) cores)"; cut -d' ' -f1-3 /proc/loadavg
  sec "Top CPU"; ps -eo pid,comm,%cpu,%mem --sort=-%cpu | head -9
  sec "Top memory"; ps -eo pid,comm,%mem,rss --sort=-%mem | head -9
  sec "Power"
  for b in /sys/class/power_supply/BAT*; do [ -d "$b" ] && echo "$(basename "$b"): $(cat "$b"/capacity)% $(cat "$b"/status)"; done
  cat /sys/firmware/acpi/platform_profile 2>/dev/null | sed 's/^/power profile: /'
  for z in /sys/class/thermal/thermal_zone*/temp; do [ -f "$z" ] && echo "$z $(( $(cat "$z") / 1000 ))C"; done 2>/dev/null | head -4
fi

if [ "$OS" = Darwin ]; then
  IF=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
  GW=$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')
  sec "Default route"; echo "interface=$IF gateway=$GW"
  sec "Interface"; ifconfig "$IF" 2>/dev/null | grep -E 'inet |media|status|mtu'
  sec "Wi-Fi"
  # shortcut: system_profiler takes a few seconds; fine for an on-demand check.
  system_profiler SPAirPortDataType 2>/dev/null | awk '/Current Network Information:/{f=1} f&&/PHY Mode|Channel|Signal|Transmit Rate|Security/{print} /Other Local Wi-Fi Networks:/{exit}'
  sec "DNS servers"; scutil --dns | awk '/nameserver\[/{print $3}' | sort -u
else
  IF=$(ip route show default 2>/dev/null | awk '{print $5; exit}')
  GW=$(ip route show default 2>/dev/null | awk '{print $3; exit}')
  sec "Default route"; echo "interface=$IF gateway=$GW"
  sec "Interface"; ip -brief addr show "$IF" 2>/dev/null; cat /sys/class/net/"$IF"/mtu 2>/dev/null | sed 's/^/mtu /'
  sec "Wi-Fi"; (iw dev "$IF" link 2>/dev/null || echo "not Wi-Fi / iw missing") | grep -E 'SSID|signal|bitrate|freq|not'
  sec "DNS servers"; (resolvectl dns 2>/dev/null || grep nameserver /etc/resolv.conf)
fi

sec "Latency (gateway = local link, 1.1.1.1 = internet)"
for h in "$GW" 1.1.1.1; do
  [ -n "$h" ] && ping -c 10 -i 0.2 "$h" 2>/dev/null | tail -2 | sed "s/^/$h: /"
done

sec "DNS lookup time"
for d in google.com apple.com cloudflare.com; do
  t0=$(date +%s%N 2>/dev/null); (host "$d" >/dev/null 2>&1 || nslookup "$d" >/dev/null 2>&1); t1=$(date +%s%N 2>/dev/null)
  # macOS date has no %N; fall back to "ok"
  case "$t0" in *N) echo "$d ok";; *) echo "$d $(( (t1-t0)/1000000 )) ms";; esac
done

sec "DNS interception"
# 192.0.2.53 is a reserved documentation address that never runs DNS: an answer means the
# router or ISP answers all DNS itself, so changing DNS servers has no effect on this network.
if command -v dig >/dev/null; then
  if [ -n "$(dig +short +time=2 +tries=1 example.com @192.0.2.53 2>/dev/null | grep -E '^[0-9.]+$')" ]; then
    echo "INTERCEPTED: DNS queries to any server are answered by the router/ISP"
  else echo "not intercepted"; fi
else echo "dig not installed; skipped"; fi

sec "Top bandwidth users (bytes in/out, 2s sample)"
if [ "$OS" = Darwin ]; then
  # -L 2 prints two samples; the last line per process wins, which is the 2s delta.
  nettop -P -d -L 2 -s 2 -J bytes_in,bytes_out -x 2>/dev/null | awk -F, '$1!="" && $2 ~ /^[0-9]+$/ {in_[$1]=$2; out[$1]=$3}
    END {for (p in in_) if (in_[p]+out[p]>0) printf "%d %s in=%.1fKB out=%.1fKB\n", in_[p]+out[p], p, in_[p]/1024, out[p]/1024}' | sort -rn | head -8 | cut -d' ' -f2-
else
  (command -v nethogs >/dev/null && sudo -n nethogs -t -c 2 2>/dev/null | tail -10) || ss -tunp 2>/dev/null | awk 'NR>1{print $7}' | sort | uniq -c | sort -rn | head -8
fi

sec "Devices on this LAN"
if [ "$OS" = Darwin ]; then arp -an | grep -v incomplete; else ip neigh | grep -v FAILED; fi

if [ "$1" = --speed ]; then
  sec "Throughput + responsiveness (bufferbloat)"
  if command -v networkQuality >/dev/null; then networkQuality -s 2>&1
  else  # no built-in test on Linux: time a 25 MB download from Cloudflare
    curl -s -o /dev/null -w 'download: %{speed_download} bytes/s\n' 'https://speed.cloudflare.com/__down?bytes=25000000' \
      | awk '{printf "download: %.1f Mbit/s\n", $2*8/1e6}'
  fi
fi
