# Network Optimizer

A [Claude Code](https://claude.com/claude-code) skill that diagnoses and optimizes your Mac and your own devices:

- **Network**: Wi-Fi signal and channel, latency and packet loss, DNS speed, bufferbloat, bandwidth hogs, devices on your LAN.
- **System**: memory pressure and swap, CPU hogs, energy impact, battery health, apps keeping the Mac awake, thermal throttling.
- **Your other devices**: runs the same checks over SSH (key auth only) on Macs and Linux boxes you list.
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

## Requirements

macOS (all features) or Linux (diagnostics only; focus mode is macOS-only). No dependencies beyond built-in tools.

## License

MIT, see [LICENSE](LICENSE).
