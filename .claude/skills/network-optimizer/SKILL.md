---
name: network-optimizer
description: Diagnose and optimize this Mac and the user's own devices — network (slow internet, lag, Wi-Fi, bufferbloat, DNS, bandwidth hogs, LAN devices) plus memory, CPU, battery and energy use, and a focus mode that dedicates the computer to one app or task, including devices plugged in by USB-C (Mac, Linux/Pi, Android, iPhone/iPad). Use when the user asks to check, speed up, fix or optimize their network, a device, a slow/hot computer, battery life, or wants to focus the computer on one task (game, render, export, call, build), or plugs a device in by cable.
---

# Network & System Optimizer

Diagnose first, then propose fixes, then apply only what the user approves.

## 1. Measure

Run the read-only snapshot on this machine (memory, CPU, energy, then network):

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/diagnose.sh"          # ~20s
bash "${CLAUDE_SKILL_DIR}/scripts/diagnose.sh" --speed  # adds ~20s throughput/bufferbloat test
```

Use `--speed` when the complaint is a slow or laggy connection. Skip it when the question is only about memory, CPU or battery.

## 2. Reach the user's other devices

Devices live in `devices.conf` in the project root, one per line: `name  ssh-target  notes`
(e.g. `nas  admin@192.168.1.20  Synology`). If it doesn't exist, show the LAN list from step 1
and ask the user which ones are theirs and how to log in (Macs answer at `<name>.local`, shown in
their Settings → General → Sharing). Only add devices the user confirms are theirs.

Run the same snapshot remotely — key auth only, never type a password:

```bash
ssh -o BatchMode=yes -o ConnectTimeout=5 <ssh-target> 'bash -s' < "${CLAUDE_SKILL_DIR}/scripts/diagnose.sh"
```

If BatchMode fails, tell the user to set up a key themselves (`ssh-copy-id <ssh-target>`); don't work around it.
Routers/phones/TVs without SSH: report what you can see from the LAN (latency via ping) and give the
user steps to do in the device's own admin page or app.

## 3. Read the results

| Symptom | Likely cause | Fix to propose |
|---|---|---|
| Gateway ping >10 ms or loss | Weak Wi-Fi / interference | Move closer, 5/6 GHz band, less crowded channel, wired Ethernet, mesh node |
| Gateway 100% loss but internet works | Router blocks ping | Not a problem; judge by the 1.1.1.1 numbers |
| Gateway fine, 1.1.1.1 bad | ISP / modem | Reboot modem, call ISP with the ping numbers |
| Signal worse than -70 dBm, low Tx rate | Range | Same as row 1 |
| Responsiveness "Low" / RPM < 200 under load | Bufferbloat | Turn on SQM / Smart Queue / QoS in the router |
| DNS lookups >100 ms | Slow resolver | Switch DNS to 1.1.1.1 / 9.9.9.9 / 8.8.8.8 |
| One process dominates bytes | Bandwidth hog | Pause/limit it (cloud sync, updates, torrents) |
| MTU not 1500 on Ethernet/Wi-Fi | Misconfig | Reset to 1500 unless VPN/PPPoE needs less |
| Memory free under 20%, or swap used over half | Memory pressure | Quit or restart the biggest apps in "Top memory" (browsers with many tabs first) |
| One process high in "Top memory" that keeps growing (re-run to compare) | Memory leak | Restart that app |
| Load average above core count, or a process pinned near 100% CPU | CPU hog / runaway | Quit or restart it; if it's a system process (mds, photoanalysisd, kernel_task), explain: indexing, analysis or heat, usually temporary |
| High "Top energy impact" on battery | Battery drain | Quit the app, or check its settings (background sync, video, GPU) |
| Unexpected entries in "Apps keeping the Mac awake" | Sleep blocked | Quit that app or turn off its keep-awake setting |
| Battery Condition not Normal, or Maximum Capacity under 80% | Worn battery | Tell the user; Apple service. Not fixable in software |
| Thermal warnings recorded | Overheating, CPU throttled | Fix CPU hogs, hard flat surface, clean vents |

Summarize: what's wrong, evidence (numbers), and a ranked list of fixes — biggest win first.

## 4. Apply (only with a clear yes, per change)

Before any change, record the current value so it can be undone, and tell the user exactly what
will change. Examples on macOS (`networksetup -listallnetworkservices` for the service name):

- DNS: `networksetup -setdnsservers Wi-Fi 1.1.1.1 1.0.0.1` — undo: `networksetup -setdnsservers Wi-Fi empty`
- Flush DNS cache: `sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder`
- Renew DHCP: `sudo ipconfig set en0 DHCP`
- Quit an app politely: `osascript -e 'quit app "Name"'` (lets it save). Only `kill <pid>` if it is hung, and say unsaved work may be lost.
- Low Power Mode: `sudo pmset -a lowpowermode 1` — undo: `sudo pmset -a lowpowermode 0`
- Login items that start at boot: point the user to System Settings → General → Login Items; don't remove them yourself.

Never quit or kill system processes (owned by root, or kernel_task, WindowServer, launchd).

`sudo` commands: give the user the command to run themselves in their terminal — never enter their password.
Never change router settings, firewall rules or another device's config without the user approving that specific change.
Re-run step 1 afterwards and show before/after numbers.

## 5. Focus mode: dedicate the computer to one task (macOS)

When the user wants everything going to one app or task (a game, render, export, video call, build):

1. Make sure the target app is running, then with the user's OK:
   ```bash
   bash "${CLAUDE_SKILL_DIR}/scripts/focus.sh" start "<App name>"
   ```
   This puts every other app of theirs at background priority (it gets CPU, disk and network only
   when the target doesn't need them) and keeps the Mac awake until the target quits. It needs no sudo
   and quits nothing. Claude and the terminal stay at normal priority.
2. Free memory: the script lists the biggest memory users. Offer to quit specific ones (ask per app,
   quit politely with `osascript -e 'quit app "Name"'`), heaviest first: browsers, Messages, Mail, chat apps.
3. Give the user these to run themselves if they apply (sudo):
   - Low Power Mode is on → `sudo pmset -a lowpowermode 0` (turn it back on afterwards)
   - Time Machine backup could start → `sudo tmutil disable` (afterwards: `sudo tmutil enable`)
   - Plug into power: on battery the Mac holds back performance.
   - Turn on a Focus / Do Not Disturb in Control Center to stop notifications.
4. For a network-heavy task (game, call, upload): from the bandwidth list, pause sync apps
   (iCloud Drive, Dropbox, OneDrive, Google Drive have pause buttons) and downloads, and suggest Ethernet.
5. When the task is done, or the user asks:
   ```bash
   bash "${CLAUDE_SKILL_DIR}/scripts/focus.sh" stop
   ```
   and remind them to undo anything from step 3. `focus.sh status` shows whether it is on.

## 6. Devices plugged in by USB-C

Find what's connected:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/usb.sh" scan
```

- **Another Mac**: the cable creates a Thunderbolt Bridge link; the peer shows under "Cable network links"
  or as `<name>.local`. The other Mac needs Remote Login on (System Settings → General → Sharing) and the
  user's SSH key. Then use step 2 as for any device, focus mode included:
  `ssh -o BatchMode=yes <user>@<name>.local 'bash -s start "App Name"' < "${CLAUDE_SKILL_DIR}/scripts/focus.sh"`
  (stop with `'bash -s stop'`).
- **Linux PC / Raspberry Pi**: works when the device runs USB Ethernet gadget mode (Pi Zero/4/5 can) or the
  two are linked with a USB-C network adapter. Shows as a peer under "Cable network links"; then step 2.
- **Android**: `usb.sh android [serial]` (needs adb: ask before running `brew install android-platform-tools`;
  the user enables Developer options → USB debugging and accepts the prompt on the phone).
  Fixes, each only with a yes:
  - Stop an app: `adb shell am force-stop <package>` (find package with `adb shell pm list packages | grep <name>`)
  - Battery saver: `adb shell settings put global low_power 1` (undo: `0`)
  - Background restriction for a battery hog: `adb shell cmd appops set <package> RUN_ANY_IN_BACKGROUND ignore` (undo: `allow`)
  Never uninstall or clear app data.
- **iPhone / iPad**: `usb.sh ios [udid]` (needs libimobiledevice: ask before `brew install libimobiledevice`;
  the user unlocks the device and taps Trust). Read-only: Apple allows no changes over USB, so give the
  user steps to do in Settings (Low Power Mode, Background App Refresh, Battery → app usage).
- **iPhone as hotspot over cable**: it shows under "Cable network links" as iPhone USB; the normal network
  checks in step 1 then measure that connection.
