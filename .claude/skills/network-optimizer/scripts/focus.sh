#!/bin/bash
# Focus mode (macOS): put every other app of this user in background priority
# (CPU, disk and network get throttled) and keep the Mac awake while the target runs.
# Needs no sudo, quits nothing, and "stop" undoes it all.
# Usage: focus.sh start "<App or process name>" | stop | status
# shortcut: apps launched after "start" aren't backgrounded; run start again to catch them.

STATE="${TMPDIR:-/tmp}/focus-mode.state"
# Never background these: the UI shell, and Claude/terminals so the session stays responsive.
KEEP='Finder|Dock|loginwindow|SystemUIServer|ControlCenter|WindowManager|NotificationCenter|Claude|Terminal|iTerm|Ghostty|Warp|bash|zsh|ssh|sshd|caffeinate|ps|awk|grep'

case "$1" in
start)
  T="$2"; [ -z "$T" ] && { echo "usage: $0 start \"App Name\""; exit 1; }
  [ -f "$STATE" ] && { echo "Focus mode already on (target: $(head -1 "$STATE")). Run stop first."; exit 1; }
  # every process whose command line matches: the app, its helpers (path is inside the .app bundle)
  TPS=" $(pgrep -if -- "$T" | tr '\n' ' ')"; TP=$(echo $TPS | cut -d' ' -f1)
  [ -z "$TP" ] && { echo "No running process matches \"$T\". Open it first."; exit 1; }

  echo "$T" > "$STATE"
  nohup caffeinate -dimsu -w "$TP" </dev/null >/dev/null 2>&1 &  # detached so it survives an SSH session ending
  echo "caffeinate $!" >> "$STATE"

  n=0
  while read -r pid pri path; do
    name=$(basename "$path")
    # skip the target and its helpers, the keep-list and this script
    case "$TPS" in *" $pid "*) continue ;; esac
    echo "$name" | grep -qE "^($KEEP)" && continue
    [ "$pid" = $$ ] || [ "$pid" = "$PPID" ] && continue
    # already background (priority <=4)? leave it, so "stop" doesn't change its original state
    [ "${pri:-0}" -le 4 ] && continue
    taskpolicy -b -p "$pid" 2>/dev/null && { echo "bg $pid" >> "$STATE"; n=$((n+1)); }
  done < <(ps -U "$(id -u)" -o pid=,pri=,comm=)

  echo "Focus on: $T (pid $TP)"
  echo "Backgrounded $n other processes. Mac stays awake until $T quits."
  echo "Biggest memory users you could quit to free RAM:"
  ps -U "$(id -u)" -o rss=,comm= | sort -rn | while read -r rss path; do
    n=$(basename "$path"); echo "$n" | grep -qiE -- "^($KEEP)|$T" || printf "  %5d MB  %s\n" $((rss/1024)) "$n"
  done | head -6
  ;;
stop)
  [ -f "$STATE" ] || { echo "Focus mode is not on."; exit 0; }
  n=0
  while read -r kind pid; do
    case "$kind" in
      bg) taskpolicy -B -p "$pid" 2>/dev/null && n=$((n+1)) ;;
      caffeinate) kill "$pid" 2>/dev/null ;;
    esac
  done < <(tail -n +2 "$STATE")
  echo "Focus mode off (was: $(head -1 "$STATE")). Restored $n processes; sleep back to normal."
  rm -f "$STATE"
  ;;
status)
  if [ -f "$STATE" ]; then echo "On, target: $(head -1 "$STATE"), $(grep -c '^bg ' "$STATE") processes backgrounded"
  else echo "Off"; fi
  ;;
*) echo "usage: $0 start \"App Name\" | stop | status"; exit 1 ;;
esac
