# Focus mode (Windows): target app to High priority, every other app of this user to BelowNormal,
# keep the PC awake while the target runs. No admin, quits nothing; "stop" restores each original priority.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File focus.ps1 start "<App name>" | stop | status
# shortcut: apps launched after "start" keep normal priority; run start again to catch them.
param([string]$Cmd = 'status', [string]$Target)
$ErrorActionPreference = 'SilentlyContinue'
$State = Join-Path $env:TEMP 'focus-mode.json'
# Never touch the Windows shell, Claude and terminals, so the PC and the session stay responsive.
$Keep = 'explorer|dwm|ShellExperienceHost|StartMenuExperienceHost|SearchHost|TextInputHost|ctfmon|sihost|Claude|WindowsTerminal|OpenConsole|conhost|powershell|pwsh|cmd|bash|ssh|sshd|git'
$me = "$env:USERDOMAIN\$env:USERNAME"

switch ($Cmd) {
 'start' {
  if (-not $Target) { 'usage: focus.ps1 start "App name"'; exit 1 }
  if (Test-Path $State) { "Focus mode already on (target: $((Get-Content $State | ConvertFrom-Json).target)). Run stop first."; exit 1 }
  $tp = @(Get-Process | Where-Object { $_.ProcessName -like "*$Target*" -or $_.MainWindowTitle -like "*$Target*" })
  if (-not $tp) { "No running process matches `"$Target`". Open it first."; exit 1 }
  $tids = $tp.Id
  $saved = @()
  foreach ($p in $tp) { $saved += @{ id = $p.Id; prio = "$($p.PriorityClass)" }; $p.PriorityClass = 'High' }

  # Keep awake until the first target process exits (SetThreadExecutionState lasts while this helper lives).
  $code = @"
Add-Type -Name P -Namespace W -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint f);'
[W.P]::SetThreadExecutionState(0x80000003) | Out-Null; Wait-Process -Id $($tp[0].Id)
"@
  $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))  # avoids nested-quote escaping
  $awake = Start-Process powershell -WindowStyle Hidden -PassThru -ArgumentList '-NoProfile', '-EncodedCommand', $enc

  $n = 0
  # Only this user's processes: IncludeUserName needs admin, so compare owner via CIM.
  $mine = Get-CimInstance Win32_Process | Where-Object { $o = Invoke-CimMethod -InputObject $_ -MethodName GetOwner; "$($o.Domain)\$($o.User)" -eq $me } | ForEach-Object { $_.ProcessId }
  foreach ($p in Get-Process -Id $mine) {
    if ($tids -contains $p.Id -or $p.Id -eq $PID -or $p.Id -eq $awake.Id -or $p.ProcessName -match "^($Keep)$") { continue }
    $orig = "$($p.PriorityClass)"
    if ($orig -notin 'Normal', 'AboveNormal', 'High') { continue }  # already low: leave it, so stop doesn't change it
    $p.PriorityClass = 'BelowNormal'
    if ($?) { $saved += @{ id = $p.Id; prio = $orig }; $n++ }
  }
  @{ target = $Target; awake = $awake.Id; procs = $saved } | ConvertTo-Json -Depth 3 | Set-Content $State

  "Focus on: $Target ($($tp.Count) processes at High priority)"
  "Lowered $n other processes to BelowNormal. PC stays awake until $Target quits."
  'Biggest memory users you could quit to free RAM:'
  Get-Process -Id $mine | Where-Object { $tids -notcontains $_.Id -and $_.ProcessName -notmatch "^($Keep)$" } |
    Sort-Object WorkingSet64 -Descending | Select-Object -First 6 | ForEach-Object { '  {0,5} MB  {1}' -f [int]($_.WorkingSet64/1MB), $_.ProcessName }
 }
 'stop' {
  if (-not (Test-Path $State)) { 'Focus mode is not on.'; exit 0 }
  $s = Get-Content $State | ConvertFrom-Json; $n = 0
  foreach ($e in $s.procs) { $p = Get-Process -Id $e.id; if ($p) { $p.PriorityClass = $e.prio; if ($?) { $n++ } } }
  Stop-Process -Id $s.awake
  "Focus mode off (was: $($s.target)). Restored $n processes; sleep back to normal."
  Remove-Item $State
 }
 'status' {
  if (Test-Path $State) { $s = Get-Content $State | ConvertFrom-Json; "On, target: $($s.target), $($s.procs.Count) processes changed" } else { 'Off' }
 }
 default { 'usage: focus.ps1 start "App name" | stop | status'; exit 1 }
}
