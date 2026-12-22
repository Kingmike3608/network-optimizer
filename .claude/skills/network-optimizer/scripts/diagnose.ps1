# Read-only system + network snapshot for Windows. Changes nothing. No admin needed.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File diagnose.ps1 [-Speed]
param([switch]$Speed)
$ErrorActionPreference = 'SilentlyContinue'
function Sec($t) { "`n=== $t ===" }

$os = Get-CimInstance Win32_OperatingSystem
Sec "Host"; "$env:COMPUTERNAME (Windows $([Environment]::OSVersion.Version)), up {0:%d} days {0:hh\:mm}" -f ((Get-Date) - $os.LastBootUpTime)

Sec "Memory"
"free: {0:N0} MB of {1:N0} MB ({2:N0}% free)" -f ($os.FreePhysicalMemory/1KB), ($os.TotalVisibleMemorySize/1KB), (100*$os.FreePhysicalMemory/$os.TotalVisibleMemorySize)
$pf = Get-CimInstance Win32_PageFileUsage | Measure-Object CurrentUsage, AllocatedBaseSize -Sum
"page file used: {0} MB of {1} MB" -f $pf[0].Sum, $pf[1].Sum

Sec "CPU load ($([Environment]::ProcessorCount) logical cores)"
"{0:N0}%" -f (Get-Counter '\Processor(_Total)\% Processor Time' -SampleInterval 2).CounterSamples[0].CookedValue

Sec "Top CPU (2s sample, % of one core)"
(Get-Counter '\Process(*)\% Processor Time' -SampleInterval 2).CounterSamples |
  Where-Object { $_.InstanceName -notin '_total','idle' } | Sort-Object CookedValue -Descending |
  Select-Object -First 8 @{n='Process';e={$_.InstanceName}}, @{n='CPU%';e={[math]::Round($_.CookedValue,1)}} | Format-Table -AutoSize | Out-String -Stream | Where-Object { $_ }

Sec "Top memory"
Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 8 Id, ProcessName,
  @{n='MB';e={[int]($_.WorkingSet64/1MB)}} | Format-Table -AutoSize | Out-String -Stream | Where-Object { $_ }

Sec "Power"
Get-CimInstance Win32_Battery | ForEach-Object { "battery: $($_.EstimatedChargeRemaining)% status=$($_.BatteryStatus) (1=discharging, 2=on AC)" }
if (-not (Get-CimInstance Win32_Battery)) { "no battery (desktop)" }
"$(powercfg /getactivescheme)"
$full = (Get-CimInstance -Namespace root\wmi BatteryFullChargedCapacity).FullChargedCapacity
$design = (Get-CimInstance -Namespace root\wmi BatteryStaticData).DesignedCapacity
if ($full -and $design) { "battery health: {0:N0}% of design capacity" -f (100*$full/$design) }
"(apps blocking sleep: run 'powercfg /requests' in an admin terminal)"

Sec "Starts at login"
Get-CimInstance Win32_StartupCommand | ForEach-Object { "$($_.Name)  $($_.Command)" }

Sec "Security"
"Defender real-time protection on: $((Get-MpComputerStatus).RealTimeProtectionEnabled)"
Get-NetFirewallProfile | ForEach-Object { "$($_.Name) firewall on: $($_.Enabled)" }

Sec "Default route"
$r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1
$gw = $r.NextHop; $if = Get-NetAdapter -InterfaceIndex $r.ifIndex
"interface=$($if.Name) ($($if.InterfaceDescription)) link=$($if.LinkSpeed) gateway=$gw"
"mtu: $((Get-NetIPInterface -InterfaceIndex $r.ifIndex -AddressFamily IPv4).NlMtu)"

Sec "Wi-Fi"
netsh wlan show interfaces | Select-String 'Radio type|Channel|Signal|Receive rate|Transmit rate|Authentication|Band' | ForEach-Object { $_.Line.Trim() }

Sec "DNS servers"
(Get-DnsClientServerAddress -InterfaceIndex $r.ifIndex -AddressFamily IPv4).ServerAddresses

Sec "Latency (gateway = local link, 1.1.1.1 = internet)"
foreach ($h in @($gw, '1.1.1.1')) { if ($h) { "$h`: " + ((ping -n 10 $h | Select-String 'Lost|Average') -join ' | ') } }

Sec "DNS lookup time"
foreach ($d in 'google.com','apple.com','cloudflare.com') {
  "{0} {1:N0} ms" -f $d, (Measure-Command { Resolve-DnsName $d -DnsOnly -NoHostsFile | Out-Null }).TotalMilliseconds }

Sec "DNS interception"
# 192.0.2.53 never runs DNS: an answer means the router/ISP answers all DNS, so changing servers does nothing.
if (Resolve-DnsName example.com -Server 192.0.2.53 -DnsOnly -QuickTimeout -Type A) { "INTERCEPTED: DNS queries to any server are answered by the router/ISP" } else { "not intercepted" }

Sec "Top network users (open connections per process)"
# shortcut: per-process bytes need admin ETW tracing; connection count is the no-admin proxy.
Get-NetTCPConnection -State Established | Group-Object OwningProcess | Sort-Object Count -Descending | Select-Object -First 8 |
  ForEach-Object { "{0,4} conns  {1}" -f $_.Count, (Get-Process -Id $_.Name).ProcessName }

Sec "Devices on this LAN"
Get-NetNeighbor -AddressFamily IPv4 -InterfaceIndex $r.ifIndex | Where-Object { $_.State -in 'Reachable','Stale','Delay','Probe' } |
  ForEach-Object { "$($_.IPAddress) $($_.LinkLayerAddress)" }

if ($Speed) {
  Sec "Throughput"
  "Windows has no built-in speed test; downloading 25 MB from Cloudflare..."
  $t = Measure-Command { Invoke-WebRequest 'https://speed.cloudflare.com/__down?bytes=25000000' -UseBasicParsing -OutFile $env:TEMP\nqtest.bin }
  "download: {0:N1} Mbit/s" -f (200 / $t.TotalSeconds); Remove-Item $env:TEMP\nqtest.bin
}
