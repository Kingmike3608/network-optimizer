# Network Optimizer

A [Claude Code](https://claude.com/claude-code) skill that diagnoses and optimizes your Mac and your own devices:

- **Network**: Wi-Fi signal and channel, latency and packet loss, DNS speed, bufferbloat, bandwidth hogs, devices on your LAN.
- **System**: memory pressure and swap, CPU hogs, energy impact, battery health, apps keeping the Mac awake, thermal throttling.
- **Your other devices**: runs the same checks over SSH (key auth only) on Macs and Linux boxes you list.
- **USB-C**: plug in another Mac, a Linux PC / Raspberry Pi, an Android phone or an iPhone/iPad and check it over the cable.
- **Focus mode**: dedicates the computer to one app (game, render, export, call). Every other app drops to background priority and the Mac stays awake; one command undoes it.

Diagnostics are read-only. Claude proposes fixes ranked by impact and applies each one only after you say yes. It never types your password: `sudo` commands are handed to you to run.

## Install

```bash
git clone https://github.com/Kingmike3608/network-optimizer.git
mkdir -p ~/.claude/skills
cp -R network-optimizer/.claude/skills/network-optimizer ~/.claude/skills/
```

Or just open Claude Code inside the cloned folder; the skill is picked up from `.claude/skills/`.

## Use

In Claude Code, ask things like:

- "Why is my internet slow?" / "Optimize my network"
- "My Mac is slow / hot / draining battery"
- "Focus my computer on Final Cut" / "Stop focus mode"

Or type `/network-optimizer`.

To include other devices, create `devices.conf` in the folder you run Claude from, one device per line:

```
nas      admin@192.168.1.20   Synology
pi       pi@raspberrypi.local Raspberry Pi
```

You can also run the scripts directly:

```bash
bash .claude/skills/network-optimizer/scripts/diagnose.sh [--speed]
bash .claude/skills/network-optimizer/scripts/focus.sh start "App Name" | stop | status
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
| Linux PC / Raspberry Pi | USB Ethernet gadget mode or a USB-C network adapter, then SSH | SSH server, your key, gadget mode (`g_ether`) | All diagnostics; no focus mode |
| Android | adb (`brew install android-platform-tools`) | Developer options → USB debugging, accept prompt | Battery, memory, CPU, battery users, Wi-Fi, latency; stop apps, battery saver, background limits |
| iPhone / iPad | libimobiledevice (`brew install libimobiledevice`) | Unlock, tap Trust | Model, iOS version, battery level and health, storage. Read-only |

## Limitations

**General**
- Diagnostics are a snapshot. Leaks or intermittent drops need a few runs over time to spot.
- Claude can't change router settings (QoS/SQM, channels, firmware); it gives you steps for the router's app or admin page.
- `sudo` commands are handed to you to run; Claude never enters passwords.
- Remote devices need SSH key login. Password-only SSH is not supported.
- Phones, TVs, consoles and smart-home devices on the network can only be seen and pinged, not checked or changed.

**Focus mode**
- macOS only, including Macs reached by cable or SSH. Linux and phones aren't supported.
- It lowers the priority of other apps; it doesn't quit them or free their memory. Quitting is offered app by app.
- Apps opened after `start` keep normal priority; run `start` again to catch them.
- Background priority also throttles other apps' disk and network use, but this isn't measured or guaranteed.
- It can't turn off Low Power Mode, pause Time Machine or stop sync apps for you (they need sudo or the app's own pause button).
- A restart clears it. The leftover state file means `stop` may report nothing to undo.

**USB-C**
- A plain USB-C charging cable carries no data. Use a data or Thunderbolt cable.
- Mac to Mac needs Thunderbolt/USB4 ports on both ends; USB-C-only ports (e.g. some iPads, older non-Thunderbolt hardware) won't create a network link.
- Linux needs USB gadget mode, which most PCs lack. Raspberry Pi Zero/4/5 support it. Otherwise use a USB-C Ethernet adapter on each side.
- Android: no focus mode, and no CPU priority changes (Android doesn't allow it over adb without root). Some reports vary by manufacturer and Android version. USB debugging must stay on while checking.
- iPhone/iPad: Apple allows no changes over USB. Everything is read-only; no per-app battery, CPU or memory stats; battery health details may be missing on newer iOS. Fixes are given as steps for you to do in Settings.
- The USB tools (adb, libimobiledevice) are installed via Homebrew only with your OK.
- The Android, iPhone and Linux-over-USB paths have not yet been tested on real devices.

## Requirements

macOS (all features) or Linux (diagnostics only). Built-in tools only, except adb (Android) and libimobiledevice (iPhone/iPad) for USB-C phones.

## License

MIT, see [LICENSE](LICENSE).
