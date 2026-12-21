#!/bin/bash
# Find and check devices plugged into this Mac by USB-C. Read-only.
# Usage: usb.sh scan | android [serial] | ios [udid]
# Macs and Linux devices linked by cable show up as network peers: check them with diagnose.sh over SSH.

sec() { printf '\n=== %s ===\n' "$1"; }

case "${1:-scan}" in
scan)
  sec "Cable network links (Mac via Thunderbolt Bridge, Linux/Pi via USB Ethernet gadget)"
  # Hardware ports that only exist over a cable; iPhone USB = Personal Hotspot over cable.
  found=0
  while IFS='|' read -r port dev; do
    st=$(ifconfig "$dev" 2>/dev/null | awk '/status:/{print $2}')
    ip=$(ifconfig "$dev" 2>/dev/null | awk '/inet /{print $2; exit}')
    [ "$st" = active ] || [ -n "$ip" ] || continue
    found=1; echo "$port ($dev) my IP: ${ip:-none}"
    arp -an -i "$dev" 2>/dev/null | grep -v incomplete | awk '{gsub(/[()]/,"",$2); print "  peer: " $2}'
  done < <(networksetup -listallhardwareports | awk -F': ' '/Hardware Port/{p=$2} /Device/{print p "|" $2}' \
           | grep -iE 'thunderbolt bridge|rndis|gadget|cdc|usb|iphone|ipad')
  [ $found = 0 ] && echo "none active"
  echo "Reach a cabled Mac by its <name>.local (shown in its Settings → General → Sharing)."

  sec "Android (adb)"
  if command -v adb >/dev/null; then adb devices -l | tail -n +2 | grep . || echo "none (unlock phone, enable USB debugging, accept the prompt)"
  else echo "adb not installed (brew install android-platform-tools)"; fi

  sec "iPhone / iPad (libimobiledevice)"
  if command -v idevice_id >/dev/null; then idevice_id -l | grep . || echo "none (unlock it and tap Trust)"
  else echo "libimobiledevice not installed (brew install libimobiledevice)"
    system_profiler SPUSBHostDataType 2>/dev/null | grep -iE 'iphone|ipad' | sed 's/^ */  seen on USB: /'; fi
  ;;

android)
  command -v adb >/dev/null || { echo "adb not installed (brew install android-platform-tools)"; exit 1; }
  A="adb ${2:+-s $2} shell"
  sec "Device"; $A getprop ro.product.model; $A getprop ro.build.version.release | sed 's/^/Android /'
  sec "Battery"; $A dumpsys battery | grep -E 'level|status|health|temperature|AC powered|USB powered'
  $A settings get global low_power | sed 's/^/battery saver: /'
  sec "Memory"; $A cat /proc/meminfo | grep -E 'MemTotal|MemAvailable|SwapTotal|SwapFree'
  sec "Top CPU"; $A top -b -n 1 -m 10 -o PID,%CPU,%MEM,NAME 2>/dev/null | tail -n +5
  sec "Top memory (apps)"; $A dumpsys meminfo 2>/dev/null | awk '/Total PSS by process/{f=1;next} f&&NF==0{exit} f' | head -10
  sec "Top battery users"; $A dumpsys batterystats --charged 2>/dev/null | awk '/Estimated power use/{f=1} f&&/Uid /{print} /^$/&&f{n++} n>1{exit}' | head -10
  sec "Wi-Fi"; $A dumpsys wifi 2>/dev/null | grep -m3 -E 'mWifiInfo|RSSI|Link speed' | cut -c1-200
  sec "Latency to 1.1.1.1"; $A ping -c 5 -i 0.3 1.1.1.1 2>/dev/null | tail -2
  ;;

ios)
  command -v ideviceinfo >/dev/null || { echo "libimobiledevice not installed (brew install libimobiledevice)"; exit 1; }
  U="${2:+-u $2}"
  sec "Device"; ideviceinfo $U -k ProductType; ideviceinfo $U -k ProductVersion | sed 's/^/iOS /'
  sec "Battery"; ideviceinfo $U -q com.apple.mobile.battery 2>/dev/null
  # Battery health from the battery controller; needs a paired device, may be blocked on newer iOS.
  idevicediagnostics $U ioregentry AppleSmartBattery 2>/dev/null | grep -A1 -E '<key>(CycleCount|DesignCapacity|AppleRawMaxCapacity|NominalChargeCapacity|Temperature)</key>' | grep -oE '<(key|integer)>[^<]*' | sed 's/<[a-z]*>//' | paste - - | sed 's/^/  /'
  sec "Storage"; ideviceinfo $U -q com.apple.disk_usage 2>/dev/null | grep -E 'TotalDataCapacity|TotalDataAvailable'
  ;;

*) echo "usage: $0 scan | android [serial] | ios [udid]"; exit 1 ;;
esac
