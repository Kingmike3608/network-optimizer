---
name: network-optimizer
description: Diagnose and optimize this computer (macOS, Windows or Linux) and the user's own devices — network (slow internet, lag, Wi-Fi, bufferbloat, DNS, bandwidth hogs, LAN devices) plus memory, CPU, battery and energy use, and a focus mode that dedicates the computer to one app or task, including devices plugged in by USB-C (Mac, Windows/Linux PC, Raspberry Pi, Android, iPhone/iPad). Use when the user asks to check, speed up, fix or optimize their network, a device, a slow/hot computer, battery life, or wants to focus the computer on one task (game, render, export, call, build), or plugs a device in by cable.
---

# Network & System Optimizer

Diagnose first, then propose fixes, then apply only what the user approves.

Scripts are bash and run on macOS and Linux. On Windows they hand off to the matching `.ps1` when run
from Git Bash (Claude Code's shell on Windows); from PowerShell, run the `.ps1` directly:
`powershell -NoProfile -ExecutionPolicy Bypass -File "<skill dir>\scripts\diagnose.ps1" [-Speed]`
(same for `focus.ps1 start "App" | stop | status`).

## 1. Measure

Run the read-only snapshot on this machine (memory, CPU, energy, then network):

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/diagnose.sh"          # ~11s
bash "${CLAUDE_SKILL_DIR}/scripts/diagnose.sh" --speed  # ~40s more: adds a throughput test (and bufferbloat on macOS)
```

Use `--speed` when the complaint is a slow or laggy connection. Skip it when the question is only about memory, CPU or battery.

On macOS and Linux the output ends with "Compared with the last run" (each number with the date it was last measured).
Use it for before/after tables. If "router" changed, the network numbers are from two different networks: don't compare them.
Runs over SSH aren't saved, so compare those from the conversation.

## 2. Reach the user's other devices

Devices live in `devices.conf` in the project root, one per line: `name  ssh-target  os  notes`
(e.g. `nas  admin@192.168.1.20  linux  Synology`). If it doesn't exist, show the LAN list from step 1
and ask the user which ones are theirs, their OS and how to log in (Macs answer at `<name>.local`, shown in
their Settings → General → Sharing). Only add devices the user confirms are theirs.

Run the same snapshot remotely — key auth only, never type a password:

```bash
# macOS / Linux device
ssh -o BatchMode=yes -o ConnectTimeout=5 <ssh-target> 'bash -s' < "${CLAUDE_SKILL_DIR}/scripts/diagnose.sh"
# Windows device (OpenSSH Server enabled in Settings → System → Optional features)
scp -o BatchMode=yes "${CLAUDE_SKILL_DIR}/scripts/diagnose.ps1" <ssh-target>:diagnose.ps1 && \
  ssh -o BatchMode=yes <ssh-target> powershell -NoProfile -ExecutionPolicy Bypass -File diagnose.ps1
```

If BatchMode fails, tell the user to set up a key themselves (`ssh-copy-id <ssh-target>`, or on Windows add the
key to `C:\Users\<user>\.ssh\authorized_keys`); don't work around it.
Routers/phones/TVs without SSH: report what you can see from the LAN (latency via ping) and give the
user steps to do in the device's own admin page or app.

## 3. Read the results

| Symptom | Likely cause | Fix to propose |
|---|---|---|
| Gateway ping >10 ms or loss | Weak Wi-Fi / interference | Move closer, 5/6 GHz band, less crowded channel, wired Ethernet, mesh node |
| Gateway 100% loss but internet works | Router blocks ping | Not a problem; judge by the 1.1.1.1 numbers |
| Gateway fine, 1.1.1.1 bad | ISP / modem | Reboot modem, call ISP with the ping numbers |
| Signal worse than -70 dBm (or under 50% on Windows), low Tx rate | Range | Same as row 1 |
| Responsiveness "Low" / RPM < 200 under load | Bufferbloat | Turn on SQM / Smart Queue / QoS in the router. One reading proves little (the same line measured 46 ms, then 299 ms, seven minutes apart): run `networkQuality -s` once more first |
| DNS lookups >100 ms, and "DNS interception" says not intercepted | Slow resolver | Switch DNS to 1.1.1.1 / 9.9.9.9 / 8.8.8.8 |
| "DNS interception" says INTERCEPTED | Router/ISP answers all DNS itself | Don't propose a DNS server change: it has no effect. If lookups are slow, suggest the browser's secure DNS (DNS over HTTPS) setting, which bypasses the interception, or the router's own DNS settings |
| A big download/upload running while browsing is slow | Bandwidth contention | Focus mode on the browser (tested: page loads 2-3x faster with a competing download), or pause the transfer |
| One process dominates bytes or connections | Bandwidth hog | Pause/limit it (cloud sync, updates, torrents) |
| MTU not 1500 on Ethernet/Wi-Fi | Misconfig | Reset to 1500 unless VPN/PPPoE needs less |
| Memory free under 20%, or swap/page file used over half | Memory pressure | Quit or restart the biggest apps in "Top memory" (browsers with many tabs first) |
| One process high in "Top memory" that keeps growing (re-run to compare) | Memory leak | Restart that app |
| WindowServer over ~2 GB, usually after weeks without a restart | macOS's screen drawing process has bloated | Restart the Mac: the only fix (tested: 6.3 GB → 0.4 GB, swap 2.7 GB → almost none). Save work first; it closes Claude too |
| `com.apple.WebKit` large and RUNNING for days | One Safari page that never lets go of its images or video | Close that tab (reloading may not free it). Smaller fix than quitting Safari. The page's address isn't visible to you: ask, or point to Activity Monitor |
| Load above core count / CPU near 100%, or a process pinned near 100% | CPU hog / runaway | Quit or restart it; if it's a system process (mds, kernel_task, MsMpEng, SearchIndexer, Windows Update, kswapd), explain: indexing, scanning, updates or heat, usually temporary. Check again a minute later before calling it a problem; `ps -o etime,time -p <pid>` shows whether it has been busy all along |
| High "Top energy impact" on battery | Battery drain | Quit the app, or check its settings (background sync, video, GPU) |
| Unexpected entries in "Apps keeping the Mac awake" | Sleep blocked | Quit that app or turn off its keep-awake setting |
| Battery health / Maximum Capacity under 80% | Worn battery | Tell the user; needs a battery service. Not fixable in software |
| Apps in "Starts at login" the user may not need, or listed twice | Memory and CPU used from every login | Offer to remove them from login (step 4); the app stays installed |
| Gatekeeper disabled, Defender or firewall off | Security check turned off, maybe on purpose | Mention it once and say where to turn it on (System Settings → Privacy & Security; Windows Security). Leave the change to the user |
| Thermal warnings recorded | Overheating, CPU throttled | Fix CPU hogs, hard flat surface, clean vents |
| Windows power plan "Power saver" while plugged in | Throttled on purpose | Switch to Balanced / Best performance |

Summarize: what's wrong, evidence (numbers), and a ranked list of fixes — biggest win first.

## 4. Apply (only what the user approves)

Ask once: name every fix you propose and exactly what each will change. A yes covers the whole list, and a user who
already asked for a specific fix has approved it. Then carry them all out, and report minor side effects instead of
stopping to ask again. Ask again only for something that wasn't on the list, or if a step could cause serious harm the
user doesn't know about, such as losing unsaved work or cutting off access to a device.

Before each change, record the current value so it can be undone.

**macOS** (`networksetup -listallnetworkservices` for the service name):
- DNS: `networksetup -setdnsservers Wi-Fi 1.1.1.1 1.0.0.1` — undo: `networksetup -setdnsservers Wi-Fi empty`
- Flush DNS cache: `sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder`
- Quit an app politely: `osascript -e 'quit app "Name"'`
- Low Power Mode: `sudo pmset -a lowpowermode 1` — undo: `sudo pmset -a lowpowermode 0`
- Stop an app opening at login: `osascript -e 'tell application "System Events" to delete login item "Name"'`. Then check the
  app's own "launch at startup" setting (often in `~/Library/Application Support/<App>/`): if it stays on, the app puts itself back.
  Undo: add it again in System Settings → General → Login Items. Entries marked "background:" are managed there too.

**Windows** (PowerShell):
- DNS (admin): `Set-DnsClientServerAddress -InterfaceAlias "Wi-Fi" -ServerAddresses 1.1.1.1,1.0.0.1` — undo: `-ResetServerAddresses`
- Flush DNS cache: `ipconfig /flushdns`
- Quit an app politely: `(Get-Process <name>).CloseMainWindow()`
- Power plan: `powercfg /setactive SCHEME_BALANCED` (or `SCHEME_MIN` = high performance, `SCHEME_MAX` = power saver); note the current one from step 1 to undo.
- Startup apps: Settings → Apps → Startup, or Task Manager → Startup apps.

**Linux** (NetworkManager):
- DNS: `nmcli con mod "<connection>" ipv4.dns "1.1.1.1 1.0.0.1" ipv4.ignore-auto-dns yes && nmcli con up "<connection>"` — undo: `ipv4.dns "" ipv4.ignore-auto-dns no`
- Flush DNS cache: `resolvectl flush-caches`
- Quit an app politely: `kill -TERM <pid>` (lets it save)
- Power profile: `powerprofilesctl set performance|balanced|power-saver`

Only force-kill (`kill -9`, `Stop-Process -Force`) a hung app, and say unsaved work may be lost.
Never quit or kill system processes (owned by root/SYSTEM, or kernel_task, WindowServer, launchd, csrss, dwm, explorer, systemd, Xorg).
`sudo` / admin commands: give the user the command to run themselves in their terminal — never enter their password.
Never change router settings, firewall rules or another device's config without the user approving that specific change:
each needs its own yes, even when the user approved a list.
Re-run step 1 afterwards and show before/after numbers. After a restart, ask the user to say "run it again": the saved numbers survive it.

## 5. Focus mode: dedicate the computer to one task

When the user wants everything going to one app or task (a game, render, export, video call, build):

1. Make sure the target app is running, then start focus mode. A user who asked for it has already approved it; ask
   first only when it's your suggestion:
   ```bash
   bash "${CLAUDE_SKILL_DIR}/scripts/focus.sh" start "<App name>"
   ```
   Every other app of theirs drops to low priority, and the computer stays awake until the target quits.
   Quits nothing, no sudo/admin. Claude, the terminal and the desktop shell stay at normal priority.
   - macOS: background policy (CPU, disk and network throttled).
   - Windows: others BelowNormal, the target High.
   - Linux: others nice 10 + idle disk priority; sleep blocked with systemd-inhibit where available.
2. Free memory: the script lists the biggest memory users. Ask in one question which of them to quit, naming each app,
   heaviest first (browsers, chat apps, mail), then quit the ones the user picks politely, as in step 4.
3. Give the user these to do themselves if they apply:
   - macOS: Low Power Mode on → `sudo pmset -a lowpowermode 0`; Time Machine → `sudo tmutil disable` (undo: `enable`); Focus / Do Not Disturb in Control Center.
   - Windows: power mode → Best performance (Settings → System → Power); pause Windows Update (Settings → Windows Update → Pause); Do not disturb in notifications.
   - Linux: `powerprofilesctl set performance`; desktop Do Not Disturb.
   - Plug into power: on battery, laptops hold back performance.
4. For a network-heavy task (game, call, upload): from the bandwidth list, pause sync apps
   (iCloud Drive, OneDrive, Dropbox, Google Drive have pause buttons) and downloads, and suggest Ethernet.
5. When the task is done, or the user asks:
   ```bash
   bash "${CLAUDE_SKILL_DIR}/scripts/focus.sh" stop
   ```
   and remind them to undo anything from step 3. `focus.sh status` shows whether it is on.
   On Linux, if stop prints a `sudo renice` command, give it to the user to run (or they can restart those apps).

## 6. Devices plugged in by USB-C

Find what's connected (works on macOS, Linux, and Windows via Git Bash):

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/usb.sh" scan
```

- **Another computer (Mac, Windows, Linux)**: a Thunderbolt/USB4 cable creates a network link (Thunderbolt Bridge
  on Mac, "Thunderbolt Networking" on Windows, `thunderbolt0` on Linux); a Raspberry Pi or Linux board in USB
  Ethernet gadget mode does the same. The peer shows under "Cable network links" (Macs also as `<name>.local`).
  The other machine needs SSH on (Mac: Remote Login in Settings → General → Sharing; Windows: OpenSSH Server)
  and the user's key. Then use step 2 for that OS. Focus mode remotely:
  - macOS / Linux: `ssh -o BatchMode=yes <target> 'bash -s start "App Name"' < "${CLAUDE_SKILL_DIR}/scripts/focus.sh"` (stop with `'bash -s stop'`)
  - Windows: `scp` focus.ps1 over as in step 2, then `ssh <target> powershell -NoProfile -ExecutionPolicy Bypass -File focus.ps1 start "App Name"`
- **Android**: `usb.sh android [serial]` (needs adb: ask before installing it; the scan prints the install command
  for this OS. The user enables Developer options → USB debugging and accepts the prompt on the phone).
  Fixes, each only with a yes:
  - Stop an app: `adb shell am force-stop <package>` (find package with `adb shell pm list packages | grep <name>`)
  - Battery saver: `adb shell settings put global low_power 1` (undo: `0`)
  - Background restriction for a battery hog: `adb shell cmd appops set <package> RUN_ANY_IN_BACKGROUND ignore` (undo: `allow`)
  Never uninstall or clear app data.
- **iPhone / iPad**: `usb.sh ios [udid]` (needs libimobiledevice: ask before installing it; the user unlocks the
  device and taps Trust). Read-only: Apple allows no changes over USB, so give the user steps to do in Settings
  (Low Power Mode, Background App Refresh, Battery → app usage).
- **Phone as hotspot over cable** (iPhone USB, Android USB tethering): it shows under "Cable network links";
  the normal network checks in step 1 then measure that connection.
