# Network Optimizer

[![test](https://github.com/Kingmike3608/network-optimizer/actions/workflows/test.yml/badge.svg)](https://github.com/Kingmike3608/network-optimizer/actions/workflows/test.yml)

A [Claude Code](https://claude.com/claude-code) skill that diagnoses and optimizes your computer (macOS, Windows or Linux) and your own devices:

- **Network**: Wi-Fi signal and channel, latency and packet loss, DNS speed, throughput, bandwidth hogs, devices on your LAN.
- **System**: time since restart, memory pressure and swap, CPU hogs, battery health, power plan, energy impact and apps keeping the computer awake (macOS), thermal throttling, apps that start at login, and whether Gatekeeper, Defender or the firewall is off.
- **Before and after**: each run shows what changed since the last one, even across a restart (macOS and Linux).
- **Your other devices**: runs the same checks over SSH (key auth only) on Macs, Windows PCs and Linux boxes you list.
- **USB-C**: plug in another computer, a Raspberry Pi, an Android phone or an iPhone/iPad and check it over the cable.
- **Focus mode**: dedicates the computer to one app (game, render, export, call). Every other app drops to low priority and the computer stays awake; one command undoes it.

Diagnostics change no settings; a local run saves its numbers in `~/.local/state/network-optimizer` for the next comparison. Claude proposes fixes ranked by impact and applies only the ones you approve; one yes can cover the whole list. Router, firewall and other-device changes each need their own yes. It never types your password: `sudo` and admin commands are handed to you to run.

## Platform support

| Feature | macOS | Windows | Linux |
|---|---|---|---|
| Network + system diagnostics | Yes | Yes (PowerShell) | Yes |
| Speed test | Built-in `networkQuality` (adds bufferbloat) | 25 MB download from Cloudflare | 25 MB download from Cloudflare |
| Per-app bandwidth | Bytes per app | Open connections per app | Connections per app (bytes with `nethogs`) |
| Comparison with the last run | Yes | No | Yes |
| Focus mode | Yes | Yes | Yes (restoring priority needs sudo) |
| USB-C scan, Android, iPhone | Yes | Yes (from Git Bash) | Yes |
| Automated tests on every push | Yes | Yes | Yes |
| Tested on a personal computer | Yes | **Not yet** | **Not yet** |

## Install

macOS / Linux:

```bash
git clone https://github.com/Kingmike3608/network-optimizer.git
mkdir -p ~/.claude/skills
cp -R network-optimizer/.claude/skills/network-optimizer ~/.claude/skills/
```

Windows (PowerShell):

```powershell
git clone https://github.com/Kingmike3608/network-optimizer.git
New-Item -ItemType Directory -Force "$HOME\.claude\skills" | Out-Null
Copy-Item -Recurse network-optimizer\.claude\skills\network-optimizer "$HOME\.claude\skills\"
```

Or just open Claude Code inside the cloned folder; the skill is picked up from `.claude/skills/`.

## Use

In Claude Code, ask things like:

- "Why is my internet slow?" / "Optimize my network"
- "My computer is slow / hot / draining battery"
- "Focus my computer on Final Cut" / "Stop focus mode"

Or type `/network-optimizer`.

To include other devices, create `devices.conf` in the folder you run Claude from, one device per line:

```
nas      admin@192.168.1.20    linux    Synology
desktop  me@gaming-pc.local    windows  Gaming PC
```

You can also run the scripts directly. macOS, Linux, or Git Bash on Windows:

```bash
bash .claude/skills/network-optimizer/scripts/diagnose.sh [--speed]
bash .claude/skills/network-optimizer/scripts/focus.sh start "App Name" | stop | status
```

Windows PowerShell:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .claude\skills\network-optimizer\scripts\diagnose.ps1 [-Speed]
powershell -NoProfile -ExecutionPolicy Bypass -File .claude\skills\network-optimizer\scripts\focus.ps1 start "App Name"
```

## USB-C devices

Plug the device in, then ask Claude to "check the device I just plugged in", or run:

```bash
bash .claude/skills/network-optimizer/scripts/usb.sh scan            # what's connected
bash .claude/skills/network-optimizer/scripts/usb.sh android [serial]
bash .claude/skills/network-optimizer/scripts/usb.sh ios [udid]
```

| Device | How it connects | Setup on the device | What works |
|---|---|---|---|
| Mac | Thunderbolt Bridge network over the cable, then SSH | Remote Login on (Settings → General → Sharing), your SSH key | Everything, focus mode included |
| Windows PC | Thunderbolt Networking over a Thunderbolt/USB4 cable, then SSH | OpenSSH Server (Settings → System → Optional features), your key | Everything, focus mode included |
| Linux PC / Raspberry Pi | Thunderbolt networking, USB Ethernet gadget mode or a USB-C network adapter, then SSH | SSH server, your key, gadget mode (`g_ether`) on a Pi | Everything, focus mode included |
| Android | adb | Developer options → USB debugging, accept prompt | Battery, memory, CPU, battery users, Wi-Fi, latency; stop apps, battery saver, background limits |
| iPhone / iPad | libimobiledevice | Unlock, tap Trust | Model, iOS version, battery level and health, storage. Read-only |

Install adb with `brew install android-platform-tools` (macOS), `sudo apt install adb` (Linux) or `winget install Google.PlatformTools` (Windows). Install libimobiledevice with `brew install libimobiledevice` (macOS) or `sudo apt install libimobiledevice-utils` (Linux); on Windows, get it from libimobiledevice.org. Claude installs these only with your OK.

## Tests

```bash
bash tests/smoke.sh               # ~40s, macOS, Linux or Git Bash on Windows; GitHub runs it on all three after each push
bash tests/macos-experiments.sh   # ~1 min, plants known problems and measures focus mode; loads every CPU core
bash tests/web-experiments.sh     # ~2 min, page load times during a big download; downloads 1-3 GB
```

## Limitations

**General**
- **Windows and Linux are only checked by automated tests on GitHub's servers**, which have no Wi-Fi, battery or everyday desktop apps, so those parts are untested there. Please open an issue if something looks off.
- Diagnostics are a snapshot. Leaks or intermittent drops need a few runs over time to spot. Only the previous run is kept, not a full history.
- Lag under load varies a lot between runs. Test twice before changing router settings.
- Runs on other devices over SSH aren't saved for comparison.
- Claude can't change router settings (QoS/SQM, channels, firmware); it gives you steps for the router's app or admin page.
- `sudo` and admin commands are handed to you to run; Claude never enters passwords.
- Remote devices need SSH key login. Password-only SSH is not supported.
- Phones, TVs, consoles and smart-home devices on the network can only be seen and pinged, not checked or changed.

**macOS**
- Listing login apps may ask once for permission to control System Events. Without it, that section is empty.
- A heavy Safari page shows up as `com.apple.WebKit`, without its address.

**Windows**
- Per-app bandwidth in bytes needs admin tracing, so it shows open connections per app instead.
- Apps blocking sleep (`powercfg /requests`) and the battery report need an admin terminal; the script tells you the command.
- Bufferbloat isn't measured (no built-in tool); the speed test is a plain download.
- Text parsed from `ping` and `netsh` assumes an English Windows; other languages may show blank lines there.
- Changing DNS needs an admin PowerShell.

**Linux**
- Commands assume common tools (`ip`, `ping`, `iw`, NetworkManager, systemd). Minimal or non-systemd distros may miss sections.
- Per-app bandwidth in bytes needs `nethogs` and sudo; otherwise it counts connections.
- Bufferbloat isn't measured; the speed test is a plain download.

**Focus mode**
- It lowers the priority of other apps; it doesn't quit them or free their memory. Claude asks once which apps to quit.
- Apps opened after `start` keep normal priority; run `start` again to catch them.
- macOS: background priority also throttles other apps' disk and network use, but this isn't measured or guaranteed.
- Windows: only CPU priority changes (others BelowNormal, the target High). Disk and network aren't throttled. It changes only your own processes, not system services.
- Linux: Linux lets a normal user lower priority but not raise it back. `stop` tries `sudo -n` and, if that needs a password, prints a `sudo renice` command for you to run (or restart those apps). Sleep is only blocked where `systemd-inhibit` exists.
- It can't turn off Low Power Mode or power-saver plans, pause backups or Windows Update, or stop sync apps for you (they need sudo/admin or the app's own pause button).
- A restart clears it. The leftover state file means `stop` may report nothing to undo.

**USB-C**
- A plain USB-C charging cable carries no data. Use a data or Thunderbolt cable.
- Computer to computer needs Thunderbolt/USB4 ports on both ends; USB-C-only ports won't create a network link.
- Linux PCs rarely support USB gadget mode. Raspberry Pi Zero/4/5 do. Otherwise use Thunderbolt networking or a USB-C Ethernet adapter on each side.
- Android: no focus mode, and no CPU priority changes (Android doesn't allow it over adb without root). Some reports vary by manufacturer and Android version. USB debugging must stay on while checking.
- iPhone/iPad: Apple allows no changes over USB. Everything is read-only; no per-app battery, CPU or memory stats; battery health details may be missing on newer iOS. Fixes are given as steps for you to do in Settings.
- The Android, iPhone and computer-to-computer cable paths have not yet been tested on real devices.

## Requirements

macOS, Windows 10/11 (PowerShell 5.1+, Git Bash for the `.sh` entry points) or Linux. Built-in tools only, except adb (Android) and libimobiledevice (iPhone/iPad) for USB-C phones.

## License

MIT, see [LICENSE](LICENSE).
