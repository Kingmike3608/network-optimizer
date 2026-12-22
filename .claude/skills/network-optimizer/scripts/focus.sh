#!/bin/bash
# Focus mode: put every other app of this user at low priority and keep the computer awake
# while the target runs. Quits nothing; "stop" undoes it.
#   macOS: background policy (CPU, disk, network throttled), no sudo.
#   Linux: nice 10 + idle disk priority, no sudo; restoring nice needs sudo (see stop).
#   Windows (Git Bash): hands off to focus.ps1.
# Usage: focus.sh start "<App or process name>" | stop | status
# shortcut: apps launched after "start" aren't lowered; run start again to catch them.

case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*)
  exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$(dirname "$0")")\\focus.ps1" "$@";; esac
OS=$(uname -s)

STATE="${TMPDIR:-/tmp}/focus-mode.state"
# Never lower these: the desktop shell/audio, and Claude/terminals so the session stays responsive.
KEEP='Finder|Dock|loginwindow|SystemUIServer|ControlCenter|WindowManager|NotificationCenter|gnome-shell|kwin|plasmashell|Xorg|Xwayland|pipewire|wireplumber|pulseaudio|systemd|dbus|Claude|claude|Terminal|iTerm|Ghostty|Warp|gnome-terminal|konsole|bash|zsh|ssh|sshd|caffeinate|systemd-inhibit|tail|ps|awk|grep'

if [ "$OS" = Darwin ]; then
  PSF=pid=,pri=,comm=
  is_low() { [ "${1:-0}" -le 4 ]; }                       # pri <=4 = already background
  lower() { taskpolicy -b -p "$1" 2>/dev/null; }
  restore() { taskpolicy -B -p "$1" 2>/dev/null; }
  keep_awake() { nohup caffeinate -dimsu -w "$1" </dev/null >/dev/null 2>&1 & echo $!; }
else
  PSF=pid=,ni=,comm=
  is_low() { [ "${1:-0}" -gt 0 ]; }                       # nice >0 = already lowered
  lower() { renice -n 10 -p "$1" >/dev/null 2>&1 && { ionice -c3 -p "$1" 2>/dev/null; true; }; }
  # Unprivileged users can raise nice but not lower it back: try sudo without a prompt, else report.
  restore() { ionice -c0 -p "$1" 2>/dev/null; renice -n 0 -p "$1" >/dev/null 2>&1 || sudo -n renice -n 0 -p "$1" >/dev/null 2>&1 || { NEED_SUDO="$NEED_SUDO $1"; return 0; }; }
  keep_awake() {
    if command -v systemd-inhibit >/dev/null; then
      nohup systemd-inhibit --what=idle:sleep --who=focus-mode --why="Focus mode" tail --pid="$1" -f /dev/null </dev/null >/dev/null 2>&1 & echo $!
    else echo none; fi
  }
fi

case "$1" in
start)
  T="$2"; [ -z "$T" ] && { echo "usage: $0 start \"App Name\""; exit 1; }
  [ -f "$STATE" ] && { echo "Focus mode already on (target: $(head -1 "$STATE")). Run stop first."; exit 1; }
  # every process whose command line matches: the app, its helpers (path is inside the .app bundle)
  TPS=" $(pgrep -if -- "$T" | tr '\n' ' ')"; TP=$(echo $TPS | cut -d' ' -f1)
  [ -z "$TP" ] && { echo "No running process matches \"$T\". Open it first."; exit 1; }

  echo "$T" > "$STATE"
  # detached (nohup, no stdio) so it survives an SSH session ending
  echo "awake $(keep_awake "$TP")" >> "$STATE"

  n=0
  while read -r pid prio path; do
    name=$(basename "$path")
    # skip the target and its helpers, the keep-list and this script
    case "$TPS" in *" $pid "*) continue ;; esac
    echo "$name" | grep -qE "^($KEEP)" && continue
    [ "$pid" = $$ ] || [ "$pid" = "$PPID" ] && continue
    # already low? leave it, so "stop" doesn't change its original state
    is_low "$prio" && continue
    lower "$pid" && { echo "bg $pid" >> "$STATE"; n=$((n+1)); }
  done < <(ps -U "$(id -u)" -o $PSF)

  echo "Focus on: $T (pid $TP)"
  echo "Lowered $n other processes. Computer stays awake until $T quits."
  grep -q '^awake none' "$STATE" && echo "(no systemd-inhibit here, so sleep is not blocked)"
  echo "Biggest memory users you could quit to free RAM:"
  ps -U "$(id -u)" -o rss=,comm= | sort -rn | while read -r rss path; do
    n=$(basename "$path"); echo "$n" | grep -qiE -- "^($KEEP)|$T" || printf "  %5d MB  %s\n" $((rss/1024)) "$n"
  done 2>/dev/null | head -6
  ;;
stop)
  [ -f "$STATE" ] || { echo "Focus mode is not on."; exit 0; }
  n=0
  while read -r kind pid; do
    case "$kind" in
      bg) restore "$pid" && n=$((n+1)) ;;
      awake) [ "$pid" != none ] && kill "$pid" 2>/dev/null ;;
    esac
  done < <(tail -n +2 "$STATE")
  echo "Focus mode off (was: $(head -1 "$STATE")). Restored $n processes; sleep back to normal."
  [ -n "$NEED_SUDO" ] && echo "Linux needs root to raise priority back. Run: sudo renice -n 0 -p$NEED_SUDO  (or restart those apps)"
  rm -f "$STATE"
  ;;
status)
  if [ -f "$STATE" ]; then echo "On, target: $(head -1 "$STATE"), $(grep -c '^bg ' "$STATE") processes backgrounded"
  else echo "Off"; fi
  ;;
*) echo "usage: $0 start \"App Name\" | stop | status"; exit 1 ;;
esac
