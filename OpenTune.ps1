<#
  OpenTune - open-source Windows gaming tweak utility (MIT).
  Every change it can make is plain data in the catalogue below. Read it before you run it.
  Usage:  OpenTune.exe (built by build.ps1), or double-click OpenTune.cmd
          -Tray       start hidden in the tray (used by "Start with Windows")
          -SelfTest   tests engine in a sandbox + UI dry run, changes nothing
#>
param([switch]$SelfTest, [switch]$Tray)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, System.Windows.Forms, System.Drawing

try {
$app = New-Object Windows.Application
$app.ShutdownMode = 'OnExplicitShutdown'

# ---------------- This PC ----------------
$Build = [Environment]::OSVersion.Version.Build
if ($Build -lt 17763) { [void][Windows.MessageBox]::Show('OpenTune needs Windows 10 (version 1809 or newer) or Windows 11.', 'OpenTune'); exit }
$Pc = Get-CimInstance Win32_ComputerSystem
# A battery alone does not mean laptop: a desktop on a UPS reports one too.
function Test-Laptop($PcType, $Chassis) { $PcType -in 2, 8 -or [bool]($Chassis | Where-Object { $_ -in 8, 9, 10, 11, 14, 30, 31, 32 }) }
$IsLaptop = Test-Laptop $Pc.PCSystemTypeEx (Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue).ChassisTypes
$CpuName = "$((Get-ItemProperty 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction SilentlyContinue).ProcessorNameString)".Trim()
$DualCcdRx = 'Ryzen 9 \d{4}H?X3D'   # desktop 7950X3D and laptop 7945HX3D alike

# ---------------- Tweak catalogue ----------------
# Reg:      @(Path, Name, Value, WindowsDefault)   WindowsDefault $null = absent by default
#           (single entry needs a leading comma: Reg = @(,@(...)) or PowerShell flattens it)
# Services: @(Name, StartOnApply, StartOnRevert)   sc.exe values: disabled | demand | auto | delayed-auto
# Apply/Revert/Test: script blocks for anything that is not a registry value or service
# Save/Restore:      capture the user's current state before Apply, and put it back on Revert
# DesktopOnly / MinBuild: hide the tweak on PCs it does not suit (it stays visible there if it still has something to undo)
# Before any tweak is applied, the exact previous registry values / service start types are saved to
# %ProgramData%\OpenTune\backup.json. Revert restores those; without a backup it uses Windows defaults.
$GuidRx = '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})'
$Tweaks = @(
  @{ Category = 'Performance'; Name = 'Ultimate Performance power plan'; DesktopOnly = $true
     Desc = 'Keeps the hidden Ultimate Performance plan on all the time; Game Boost only uses it while you play. Small gains at best. Not for dual-CCD Ryzen X3D (7900X3D/7950X3D/9900X3D/9950X3D), which need Balanced.'
     Apply   = { Set-UltimatePlan }
     Revert  = { Set-Plan $BalancedId }
     Save    = { Get-ActivePlan }
     Restore = { param($v) Restore-Plan $v }
     Test    = { "$(powercfg /getactivescheme)" -match $UltimateRx } }
  @{ Category = 'Performance'; Name = 'Disable Game DVR background recording'
     Desc = 'Stops Xbox Game Bar from recording gameplay in the background.'
     Reg  = @(@('HKCU:\System\GameConfigStore', 'GameDVR_Enabled', 0, 1),
              @('HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR', 'AppCaptureEnabled', 0, 1)) }
  @{ Category = 'Performance'; Name = 'Hardware-accelerated GPU scheduling'
     Desc = 'Lets the GPU schedule its own work. Required for DLSS Frame Generation; measured gains elsewhere are mixed and it can use ~1 GB extra VRAM. Needs a reboot.'
     Reg  = @(,@('HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers', 'HwSchMode', 2, $null)) }
  @{ Category = 'Performance'; Name = 'Allow global timer resolution (Windows 11)'; MinBuild = 22000
     Desc = 'Lets Game Boost''s 0.5 ms timer apply to your games, not just OpenTune. Needs one reboot. On laptops it can use more battery, so Boost does not turn it on there by itself.'
     Reg  = @(,@('HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel', 'GlobalTimerResolutionRequests', 1, $null)) }
  @{ Category = 'Performance'; Name = 'Turn off Memory Integrity (security trade-off)'
     Desc = 'Biggest measured FPS gain (~1-5% avg, up to ~17% in some games). Lowers protection against malicious drivers. Valorant still runs (Vanguard stays always-on instead of on-demand); FACEIT may require it for some accounts. Needs a reboot.'
     Reg  = @(,@('HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity', 'Enabled', 0, 1)) }

  @{ Category = 'Input'; Name = 'Disable mouse acceleration'
     Desc = 'Turns off "Enhance pointer precision" so aim is 1:1 with hand movement. Sign out to apply.'
     Reg  = @(@('HKCU:\Control Panel\Mouse', 'MouseSpeed', '0', '1'),
              @('HKCU:\Control Panel\Mouse', 'MouseThreshold1', '0', '6'),
              @('HKCU:\Control Panel\Mouse', 'MouseThreshold2', '0', '10')) }
  @{ Category = 'Input'; Name = 'Disable Sticky Keys shortcut'
     Desc = 'No more Sticky Keys popup when you tap Shift five times mid-game.'
     Reg  = @(,@('HKCU:\Control Panel\Accessibility\StickyKeys', 'Flags', '506', '510')) }
  @{ Category = 'Input'; Name = 'Optimizations for windowed games'; MinBuild = 22000
     Desc = 'Runs DX10/DX11 games in windowed/borderless mode on the flip model, which Microsoft documents as lower latency (also enables VRR/Auto HDR). Can tear in a few games - cap FPS or use VRR.'
     Apply   = { Set-DxSetting 'SwapEffectUpgradeEnable' 1 }
     Revert  = { Set-DxSetting 'SwapEffectUpgradeEnable' $null }
     Save    = { Get-DxSetting 'SwapEffectUpgradeEnable' }
     Restore = { param($v) Set-DxSetting 'SwapEffectUpgradeEnable' $(if ("$v" -match '^\d$') { $v } else { $null }) }
     Test    = { (Get-DxSetting 'SwapEffectUpgradeEnable') -eq '1' } }

  @{ Category = 'Background & privacy'; Name = 'Disable telemetry'
     Desc = 'Sets diagnostic data to the minimum your edition allows and disables the telemetry services.'
     Reg      = @(,@('HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection', 'AllowTelemetry', 0, $null))
     Services = @(@('DiagTrack', 'disabled', 'auto'), @('dmwappushservice', 'disabled', 'demand')) }
  @{ Category = 'Background & privacy'; Name = 'Disable advertising ID'
     Desc = 'Stops apps using your advertising ID for personalised ads.'
     Reg  = @(,@('HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo', 'Enabled', 0, 1)) }
  @{ Category = 'Background & privacy'; Name = 'Disable web results in Start search'
     Desc = 'Start menu search only shows local results (no Bing).'
     Reg  = @(,@('HKCU:\Software\Policies\Microsoft\Windows\Explorer', 'DisableSearchBoxSuggestions', 1, $null)) }

  @{ Category = 'Services'; Name = 'Disable SysMain (Superfetch)'
     Desc = 'Stops RAM preloading. Only worth it if SysMain causes high disk use while gaming; Windows already tunes it for SSDs. Apps may launch a bit slower.'
     Services = @(,@('SysMain', 'disabled', 'auto')) }
  @{ Category = 'Services'; Name = 'Disable Windows Search indexing'
     Desc = 'Stops background file indexing. Start/File Explorer/Outlook search gets slower.'
     Services = @(,@('WSearch', 'disabled', 'delayed-auto')) }
)
# Removed after research (see RESEARCH.md): NetworkThrottlingIndex, SystemResponsiveness, VisualFXSetting, GlobalUserDisabled.

# Common preinstalled apps. Only installed ones are shown. Media Player, Photos, Store, Xbox, Calculator,
# Phone Link and Quick Assist are deliberately not listed.
$Bloat = [ordered]@{
  'Clipchamp.Clipchamp' = 'Clipchamp video editor'; 'Microsoft.BingNews' = 'News'; 'Microsoft.BingWeather' = 'Weather'
  'Microsoft.BingSearch' = 'Bing web search'; 'Microsoft.Copilot' = 'Copilot'; 'Microsoft.GetHelp' = 'Get Help'
  'Microsoft.Getstarted' = 'Tips'; 'Microsoft.MicrosoftOfficeHub' = 'Microsoft 365 hub'
  'Microsoft.MicrosoftSolitaireCollection' = 'Solitaire Collection'; 'Microsoft.OutlookForWindows' = 'Outlook (new)'
  'Microsoft.People' = 'People'; 'Microsoft.PowerAutomateDesktop' = 'Power Automate'; 'Microsoft.Todos' = 'Microsoft To Do'
  'Microsoft.Windows.DevHome' = 'Dev Home'; 'Microsoft.WindowsFeedbackHub' = 'Feedback Hub'; 'Microsoft.ZuneVideo' = 'Movies & TV'
  'MicrosoftCorporationII.MicrosoftFamily' = 'Family Safety'; 'MicrosoftTeams' = 'Teams (old personal version)'
  'MSTeams' = 'Microsoft Teams'; 'Microsoft.549981C3F5F10' = 'Cortana' }

# ---------------- Engine ----------------
$BackupFile = Join-Path $env:ProgramData 'OpenTune\backup.json'

function Set-RegValue($Path, $Name, $Value) {
  if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
  $type = if ($Value -is [string]) { 'String' } else { 'DWord' }
  Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type $type -Force
}

# DirectXUserGlobalSettings is one string of "Name=Value;" pairs shared by several Windows graphics settings - touch only ours.
$DxKey = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
function Merge-DxString($Current, $Name, $Value) {   # $Value $null removes the pair
  $parts = @("$Current" -split ';' | Where-Object { $_ -and $_ -notlike "$Name=*" })
  if ($null -ne $Value) { $parts += "$Name=$Value" }
  ($parts | ForEach-Object { "$_;" }) -join ''
}
function Get-DxSetting($Name) {
  foreach ($p in "$((Get-ItemProperty $DxKey -ErrorAction SilentlyContinue).DirectXUserGlobalSettings)" -split ';') {
    if ($p -like "$Name=*") { return $p.Substring($Name.Length + 1) }
  }
  $null
}
function Set-DxSetting($Name, $Value) {
  $cur = (Get-ItemProperty $DxKey -ErrorAction SilentlyContinue).DirectXUserGlobalSettings
  Set-RegValue $DxKey 'DirectXUserGlobalSettings' ([string](Merge-DxString $cur $Name $Value))
}

function Get-ServiceStart($Name) {
  $s = Get-CimInstance Win32_Service -Filter "Name='$Name'" -ErrorAction SilentlyContinue
  if (-not $s) { return $null }
  switch ($s.StartMode) { 'Auto' { if ($s.DelayedAutoStart) { 'delayed-auto' } else { 'auto' } } 'Manual' { 'demand' } 'Disabled' { 'disabled' } default { $null } }
}
function Set-ServiceStart($Name, $Start) {
  if (-not (Get-Service $Name -ErrorAction SilentlyContinue)) { return }
  sc.exe config $Name start= $Start | Out-Null
  if ($LASTEXITCODE) { throw "sc.exe failed for $Name" }
  if ($Start -eq 'disabled') { Stop-Service $Name -Force -ErrorAction SilentlyContinue }
}

function Read-Backup {
  if (Test-Path $BackupFile) {
    try { $o = Get-Content $BackupFile -Raw | ConvertFrom-Json; if ($o) { return $o } }
    catch { Move-Item $BackupFile "$BackupFile.corrupt-$(Get-Date -Format yyyyMMddHHmmss)" -Force }   # never silently overwrite it
  }
  New-Object PSObject
}
function Write-JsonAtomic($Path, $Obj) {   # write to .tmp then swap, so a crash never leaves a half-written file
  $dir = Split-Path $Path
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory $dir -Force | Out-Null }
  ConvertTo-Json $Obj -Depth 6 | Set-Content "$Path.tmp" -Encoding UTF8
  Move-Item "$Path.tmp" $Path -Force
}
function Write-Backup($o) { Write-JsonAtomic $BackupFile $o }

# ---- Settings (Auto Boost, extra games, apps to close) ----
$NameRx = '^[\w .+()\-]{1,64}$'   # process names we accept: no wildcards or shell characters
$SettingsFile = Join-Path $env:ProgramData 'OpenTune\settings.json'
function Read-Settings {
  $s = [pscustomobject]@{ AutoBoost = $true; Games = @(); Close = @() }
  if (Test-Path $SettingsFile) {
    try {
      $o = Get-Content $SettingsFile -Raw | ConvertFrom-Json
      if ($null -ne $o.AutoBoost) { $s.AutoBoost = [bool]$o.AutoBoost }
      $s.Games = @($o.Games | Where-Object { "$_" -match $NameRx })
      $s.Close = @($o.Close | Where-Object { "$_" -match $NameRx })
    } catch {}
  }
  $s
}
function Write-Settings($s) { Write-JsonAtomic $SettingsFile $s }

# Process names (without .exe) that switch Auto Boost on. Add more in the app with "Add a game...".
$DefaultGames = 'VALORANT-Win64-Shipping', 'cs2', 'FortniteClient-Win64-Shipping', 'r5apex', 'r5apex_dx12',
                'Marvel-Win64-Shipping', 'RainbowSix', 'RobloxPlayerBeta', 'League of Legends', 'Overwatch',
                'cod', 'GTA5', 'GTA5_Enhanced', 'RocketLeague', 'dota2', 'TslGame'
function Get-RunningGame($Names) {
  $p = Get-Process -Name @($Names) -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($p) { $p.ProcessName }
}

# ---- Background apps: see what uses the CPU, close only what the user picked when Boost starts ----
$MySession  = [Diagnostics.Process]::GetCurrentProcess().SessionId
$GuardRx    = 'Riot Vanguard|EasyAntiCheat|BattlEye|FACEIT'
$LauncherRx = '^(steam\w*|Riot ?Client\w*|LeagueClient\w*|EpicGamesLauncher|EpicWebHelper|EA(Desktop|Launcher|BackgroundService|LocalHostSvc)|Battle\.net|Agent|Ubisoft\w*|upc|GalaxyClient.*|Launcher|SocialClubHelper|XboxPcApp\w*|Roblox\w*|PlayGTAV)$'
$HelperRx   = '^(node|python\w*|javaw?|pwsh|dotnet|msedgewebview2|chrome-headless-shell)$'
# Why a process (Win32_Process) must be left alone, or nothing when it may be closed. Checked again right before
# closing, so an edited settings.json can't make OpenTune close Windows parts, anti-cheat or a game.
function Get-KeepReason($p) {
  $name = $p.Name -replace '\.exe$'
  if ($p.ExecutablePath -match $GuardRx) { 'Anti-cheat: your games need it.' }
  elseif ($name -match $LauncherRx -or $name -in $script:GameNames) { 'A game or its launcher: closing it could close your game. Check its own settings for "close while playing".' }
  elseif ($p.SessionId -ne $MySession -or -not $p.ExecutablePath -or $p.ExecutablePath -like "$env:windir\*") { 'Part of Windows, a driver or security: leave it on.' }
  elseif ($name -match $HelperRx -or $name -notmatch $NameRx) { 'A helper that other programs run: close the program that started it instead.' }
}
# Share of total CPU per process over a few seconds. Two readings of Windows' own counters, so it also works where performance counters are broken.
$MeasureApps = { param($Seconds)
  $old = @{}; Get-CimInstance Win32_Process | ForEach-Object { $old["$($_.ProcessId) $($_.CreationDate)"] = $_.KernelModeTime + $_.UserModeTime }
  $clock = [Diagnostics.Stopwatch]::StartNew(); Start-Sleep -Seconds $Seconds
  $now = @(Get-CimInstance Win32_Process); $full = $clock.Elapsed.TotalSeconds * 1e7 * [Environment]::ProcessorCount
  foreach ($p in $now) {
    $was = $old["$($p.ProcessId) $($p.CreationDate)"]
    if ($p.ProcessId -and $null -ne $was) {
      [pscustomobject]@{ Name = $p.Name; Cpu = ($p.KernelModeTime + $p.UserModeTime - $was) / $full * 100; SessionId = $p.SessionId; ExecutablePath = $p.ExecutablePath }
    }
  }
}
function Get-PickedProcess {
  if ($script:Settings.Close) { Get-CimInstance Win32_Process | Where-Object { ($_.Name -replace '\.exe$') -in $script:Settings.Close -and -not (Get-KeepReason $_) } }
}
# Step 1: ask every window to close, like clicking its X, so an app can still offer to save.
function Request-CloseApps { foreach ($p in Get-PickedProcess) { [void][Boost]::Windows($p.ProcessId, $true) } }
# Step 2, a few seconds later: an app that still shows a window is asking something, so leave it. What only runs hidden is stopped.
function Complete-CloseApps {
  foreach ($g in Get-PickedProcess | Group-Object Name) {
    $name = $g.Name -replace '\.exe$'
    if ($g.Group | Where-Object { [Boost]::Windows($_.ProcessId, $false) }) { "Left $name open - it still has a window, maybe with unsaved work." }
    else { $g.Group | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; "Closed $name." }
  }
}

function Get-RegSnapshot($Path, $Name) {
  $item = Get-Item -Path $Path -ErrorAction SilentlyContinue
  if ($item -and ($item.GetValueNames() -contains $Name)) {
    [pscustomobject]@{ Path = $Path; Name = $Name; Exists = $true; Kind = "$($item.GetValueKind($Name))"
                       Value = $item.GetValue($Name, $null, 'DoNotExpandEnvironmentNames') }
  } else { [pscustomobject]@{ Path = $Path; Name = $Name; Exists = $false; Kind = $null; Value = $null } }
}
function Restore-RegSnapshot($s) {
  if ($s.Exists) {
    if (-not (Test-Path $s.Path)) { New-Item -Path $s.Path -Force | Out-Null }
    $v = if ($s.Kind -eq 'Binary') { [byte[]]$s.Value } elseif ($s.Kind -eq 'MultiString') { [string[]]$s.Value } else { $s.Value }
    Set-ItemProperty -Path $s.Path -Name $s.Name -Value $v -Type $s.Kind -Force
  } else { Remove-ItemProperty -Path $s.Path -Name $s.Name -ErrorAction SilentlyContinue }
}

# ---- Power: desktops switch power plan; laptops switch power mode (Settings > System > Power), as most only support the Balanced plan ----
# Plans are found by ID because Windows translates their names. $OurPlanId is the fixed ID OpenTune gives its copy, so it never piles up duplicates.
$BalancedId = '381b4222-f694-41f0-9685-ff5bb260df2e'
$UltimateId = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$OurPlanId  = 'ed77c746-784d-4933-aded-09f7ea55844b'
$UltimateRx = "$UltimateId|$OurPlanId|Ultimate Performance"
$BestModeId = 'ded574b5-45a0-4f42-8737-46345c09c238'   # power mode "Best performance"
function Get-ActivePlan { if ("$(powercfg /getactivescheme)" -match $GuidRx) { $Matches[1] } }
function Set-Plan($Id) { powercfg -setactive $Id | Out-Null; if ($LASTEXITCODE) { throw "Windows refused power plan $Id" } }
function Restore-Plan($Id) {   # the old plan may have been deleted since: fall back to Balanced
  if ("$Id" -match "^$GuidRx$") { try { Set-Plan $Id; return } catch {} }
  Set-Plan $BalancedId
}
function Set-UltimatePlan {
  $line = "$(powercfg /list | Select-String $UltimateRx | Select-Object -First 1)"
  if (-not $line) {
    powercfg -duplicatescheme $UltimateId $OurPlanId | Out-Null
    if ($LASTEXITCODE) { throw 'this PC does not offer the Ultimate Performance plan' }
    $line = $OurPlanId
  }
  if ($line -match $GuidRx) { Set-Plan $Matches[1] }
}
function Get-PowerMode { [Boost]::GetPowerMode() }
function Set-PowerMode($Id) { [Boost]::SetPowerMode($Id) }
function Test-PluggedIn { [Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -ne 'Offline' }

# The setting to go back to stays on disk until it has been put back, so a crash or shutdown during Boost can't leave the PC on full power.
$PowerFile = Join-Path $env:ProgramData 'OpenTune\power.json'
function Start-BoostPower {   # returns the line to log
  if ($CpuName -match $DualCcdRx) { return 'Power: left alone - this dual-CCD X3D CPU needs the Balanced plan for core parking.' }
  if (-not (Test-PluggedIn)) { return 'Power: left alone - on battery. Plug in and restart Boost for full speed.' }
  if ($IsLaptop) { $now = Get-PowerMode; if ($now -eq $BestModeId) { return 'Power: already on Best performance.' } }
  else { $now = Get-ActivePlan; if ("$(powercfg /getactivescheme)" -match $UltimateRx) { return 'Power: already on Ultimate Performance.' } }
  Write-JsonAtomic $PowerFile ([pscustomobject]@{ Kind = $(if ($IsLaptop) { 'mode' } else { 'plan' }); Previous = $now })
  if ($IsLaptop) { Set-PowerMode $BestModeId; 'Power: Best performance mode.' } else { Set-UltimatePlan; 'Power: Ultimate Performance plan.' }
}
function Restore-BoostPower {   # $true when something was put back
  if (-not (Test-Path $PowerFile)) { return $false }
  $o = try { Get-Content $PowerFile -Raw | ConvertFrom-Json } catch { $null }
  # Windows keeps one power mode for mains and one for battery; the one to put back is the mains one, so wait for the charger.
  if ($o.Kind -eq 'mode' -and -not (Test-PluggedIn)) { return $false }
  try {
    if ($o.Kind -eq 'mode') { if ("$($o.Previous)" -match "^$GuidRx$") { Set-PowerMode $o.Previous } } else { Restore-Plan $o.Previous }
  } finally { Remove-Item $PowerFile -Force }
  $true
}

# Returns 'applied', 'previous' (restored from backup) or 'default' (reverted to Windows defaults)
function Invoke-Tweak($t, [switch]$Revert) {
  $bk = Read-Backup
  $saved = $bk.($t.Name)
  if ($Revert) {
    if ($saved) {
      # The backup file is data, not trusted: only restore keys/services this tweak itself owns, so an edited
      # backup.json can never be used to write arbitrary admin registry values.
      $ownReg = @(foreach ($r in $t.Reg) { "$($r[0])|$($r[1])" })
      $ownSvc = @(foreach ($s in $t.Services) { $s[0] })
      $kinds  = 'String', 'ExpandString', 'DWord', 'QWord', 'MultiString', 'Binary'
      foreach ($s in $saved.Reg) {
        if ("$($s.Path)|$($s.Name)" -in $ownReg -and (-not $s.Exists -or $s.Kind -in $kinds)) { Restore-RegSnapshot $s }
      }
      foreach ($s in $saved.Services) {
        if ($s.Name -in $ownSvc -and $s.Start -in 'disabled', 'demand', 'auto', 'delayed-auto') { Set-ServiceStart $s.Name $s.Start }
      }
      if ($saved.HasCustom) { & $t.Restore $saved.Custom | Out-Null } elseif ($t.Revert) { & $t.Revert | Out-Null }
      $bk.PSObject.Properties.Remove($t.Name); Write-Backup $bk
      return 'previous'
    }
    foreach ($r in $t.Reg) {
      if ($null -eq $r[3]) { Remove-ItemProperty -Path $r[0] -Name $r[1] -ErrorAction SilentlyContinue } else { Set-RegValue $r[0] $r[1] $r[3] }
    }
    foreach ($s in $t.Services) { Set-ServiceStart $s[0] $s[2] }
    if ($t.Revert) { & $t.Revert | Out-Null }
    return 'default'
  }
  if (-not $saved) {   # first apply: record the true original state BEFORE changing anything
    $saved = [pscustomobject]@{
      Reg       = @(foreach ($r in $t.Reg) { Get-RegSnapshot $r[0] $r[1] })
      Services  = @(foreach ($s in $t.Services) { [pscustomobject]@{ Name = $s[0]; Start = (Get-ServiceStart $s[0]) } })
      HasCustom = [bool]$t.Save
      Custom    = $(if ($t.Save) { & $t.Save } else { $null })
    }
    $bk | Add-Member -NotePropertyName $t.Name -NotePropertyValue $saved
    Write-Backup $bk
  }
  foreach ($r in $t.Reg) { Set-RegValue $r[0] $r[1] $r[2] }
  foreach ($s in $t.Services) { Set-ServiceStart $s[0] $s[1] }
  if ($t.Apply) { & $t.Apply | Out-Null }
  'applied'
}

function Test-Tweak($t) {
  if ($t.Test) { return [bool](& $t.Test) }
  foreach ($r in $t.Reg) {
    $cur = (Get-ItemProperty -Path $r[0] -Name $r[1] -ErrorAction SilentlyContinue).($r[1])
    if ("$cur" -ne "$($r[2])") { return $false }
  }
  foreach ($s in $t.Services) {
    $st = Get-ServiceStart $s[0]
    if ($st -and $st -ne $s[1]) { return $false }
  }
  return $true
}
function Test-TweakFits($t) {   # does this tweak make sense on this PC?
  if ($Build -lt [int]$t.MinBuild -or ($t.DesktopOnly -and $IsLaptop)) { return $false }
  [bool]($t.Reg -or $t.Apply -or ($t.Services | Where-Object { Get-Service $_[0] -ErrorAction SilentlyContinue }))
}

# ---------------- Native calls ----------------
Add-Type @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class Boost {
  [DllImport("ntdll.dll")] static extern int NtQueryTimerResolution(out uint min, out uint max, out uint cur);
  [DllImport("ntdll.dll")] static extern int NtSetTimerResolution(uint desired, bool set, out uint cur);
  [DllImport("ntdll.dll")] static extern int NtSetSystemInformation(int infoClass, ref int info, int len);
  [DllImport("advapi32.dll")] static extern bool OpenProcessToken(IntPtr proc, uint access, out IntPtr token);
  [DllImport("advapi32.dll")] static extern bool LookupPrivilegeValue(string sys, string name, out long luid);
  [DllImport("advapi32.dll")] static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TokenPriv state, int len, IntPtr prev, IntPtr retLen);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  [StructLayout(LayoutKind.Sequential, Pack = 4)] struct TokenPriv { public int Count; public long Luid; public int Attr; }

  // Timer resolution in 100 ns units (5000 = 0.5 ms)
  public static uint QueryTimer() { uint a, b, c; NtQueryTimerResolution(out a, out b, out c); return c; }
  public static uint FinestTimer() { uint a, b, c; NtQueryTimerResolution(out a, out b, out c); return b; }
  [StructLayout(LayoutKind.Sequential)] struct Throttling { public uint Version, ControlMask, StateMask; }
  [DllImport("kernel32.dll")] static extern bool SetProcessInformation(IntPtr h, int infoClass, ref Throttling t, int len);
  public static uint SetTimer(bool on) {
    // Windows 11 drops the timer of a hidden program after ~3 seconds, and OpenTune sits in the tray while you play. This asks it not to.
    var t = new Throttling { Version = 1, ControlMask = on ? 4u : 0u };   // PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION, off. Windows 10 ignores this.
    SetProcessInformation(GetCurrentProcess(), 4, ref t, Marshal.SizeOf(t));
    uint min, max, cur; NtQueryTimerResolution(out min, out max, out cur);
    NtSetTimerResolution(max, on, out cur); return cur;   // "max" is the finest interval the hardware allows
  }

  // Purge the standby list. Returns NTSTATUS, 0 = success. Needs admin.
  public static int PurgeStandby() {
    IntPtr tok; OpenProcessToken(GetCurrentProcess(), 0x28, out tok);   // ADJUST_PRIVILEGES | QUERY
    var tp = new TokenPriv { Count = 1, Attr = 2 };                       // SE_PRIVILEGE_ENABLED
    LookupPrivilegeValue(null, "SeProfileSingleProcessPrivilege", out tp.Luid);
    AdjustTokenPrivileges(tok, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero); CloseHandle(tok);
    int cmd = 4; return NtSetSystemInformation(80, ref cmd, 4);         // SystemMemoryListInformation, MemoryPurgeStandbyList
  }

  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
  [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr h);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int index);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
  // Counts a program's real windows: visible, titled, not a tool window or a pop-up of another one. close = also ask each to close (WM_CLOSE).
  public static int Windows(uint pid, bool close) {
    int n = 0;
    EnumWindows((h, l) => { uint owner; GetWindowThreadProcessId(h, out owner);
      if (owner == pid && IsWindowVisible(h) && GetWindow(h, 4) == IntPtr.Zero && GetWindowTextLength(h) > 0 && (GetWindowLong(h, -20) & 0x80) == 0) {
        n++; if (close) PostMessage(h, 0x10, IntPtr.Zero, IntPtr.Zero); }
      return true; }, IntPtr.Zero);
    return n;
  }

  // Windows power mode (the Settings > System > Power choice). All zeros = Balanced.
  [DllImport("powrprof.dll")] static extern uint PowerGetActualOverlayScheme(out Guid mode);
  [DllImport("powrprof.dll")] static extern uint PowerSetActiveOverlayScheme(Guid mode);
  public static string GetPowerMode() { Guid g; uint e = PowerGetActualOverlayScheme(out g); if (e != 0) throw new Exception("could not read the power mode (error " + e + ")"); return g.ToString(); }
  public static void SetPowerMode(string id) { uint e = PowerSetActiveOverlayScheme(new Guid(id)); if (e != 0) throw new Exception("could not set the power mode (error " + e + ")"); }

  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct DISPLAY_DEVICE { public int cb;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
    public int StateFlags;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey; }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public int dmFields;
    public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
    public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplayDevices(string dev, uint i, ref DISPLAY_DEVICE dd, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);

  // One entry per active display: "adapter|WxH|currentHz|maxHzAtThisResolution"
  public static string[] Displays() {
    var list = new List<string>();
    var d = new DISPLAY_DEVICE(); d.cb = Marshal.SizeOf(d);
    for (uint i = 0; EnumDisplayDevices(null, i, ref d, 0); i++) {
      if ((d.StateFlags & 1) != 0) {   // DISPLAY_DEVICE_ATTACHED_TO_DESKTOP
        var cur = new DEVMODE(); cur.dmSize = (short)Marshal.SizeOf(cur);
        if (EnumDisplaySettings(d.DeviceName, -1, ref cur)) {   // ENUM_CURRENT_SETTINGS
          int max = cur.dmDisplayFrequency; var m = new DEVMODE(); m.dmSize = cur.dmSize;
          for (int n = 0; EnumDisplaySettings(d.DeviceName, n, ref m); n++)
            if (m.dmPelsWidth == cur.dmPelsWidth && m.dmPelsHeight == cur.dmPelsHeight && m.dmDisplayFrequency > max) max = m.dmDisplayFrequency;
          list.Add(d.DeviceString + "|" + cur.dmPelsWidth + "x" + cur.dmPelsHeight + "|" + cur.dmDisplayFrequency + "|" + max);
        }
      }
      d.cb = Marshal.SizeOf(d);
    }
    return list.ToArray();
  }
}
'@

# ---------------- Health scan (read-only) ----------------
$DiscreteRx = 'NVIDIA|Radeon RX|Radeon\(TM\) RX|Radeon Pro|Arc\(TM\) (Pro )?[AB]\d'
$IntegratedRx = 'Radeon(\(TM\))? (Vega \d+ |\d{3}M ?)?(Graphics|$)|Intel\(R\) (UHD|HD|Iris|Graphics)|Arc\(TM\) (Graphics|\d)'
function Get-HealthReport {
  $out = New-Object System.Collections.Generic.List[object]
  function Add-Item($Level, $Title, $Detail) { $out.Add([pscustomobject]@{ Level = $Level; Title = $Title; Detail = $Detail }) }
  $gpus = @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -notmatch '^(ROOT|SWD)\\' })   # skip virtual screens
  $discrete = @($gpus | Where-Object { $_.Name -match $DiscreteRx })

  $checks = [ordered]@{
    'Charger' = {
      if ($IsLaptop -and -not (Test-PluggedIn)) { Add-Item 'WARN' 'Running on battery' 'Laptops slow the CPU and graphics chip down a lot on battery. Plug in the charger that came with it before you play.' }
    }
    'Displays' = {
      foreach ($d in [Boost]::Displays()) {
        $name, $res, $cur, $max = $d -split '\|'
        if ([int]$max - [int]$cur -gt 2) { Add-Item 'WARN' "Monitor running at $cur Hz" "It supports $max Hz at $res. Settings > System > Display > Advanced display > Choose a refresh rate." }
        else { Add-Item 'OK' "Monitor at $cur Hz ($res)" 'Already the highest refresh rate available at this resolution.' }
        if ($discrete -and -not $IsLaptop -and $name -match $IntegratedRx) {
          Add-Item 'WARN' 'Monitor plugged into the motherboard' "A display runs on $name instead of your $($discrete[0].Name). Move the cable to the graphics card's ports - a common cause of very low FPS."
        }
      }
    }
    'RAM' = {
      $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
      $bytes = ($mods | Measure-Object Capacity -Sum).Sum
      $gb = [math]::Round($(if ($bytes) { $bytes } else { $Pc.TotalPhysicalMemory }) / 1GB)   # some PCs do not report their sticks
      if ($mods.Count -eq 1) { Add-Item 'INFO' 'Single RAM stick (single channel)' "Two matching sticks give better 1% lows in CPU-heavy games. The gap is small on newer CPUs.$(if ($IsLaptop) { ' Check that your laptop has a free slot first.' })" }
      if ($gb -lt 16) { Add-Item 'WARN' "$gb GB RAM" 'Modern games want 16 GB+. Expect stutter when RAM fills up (Game Boost helps).' }
      $m = $mods | Select-Object -First 1
      $advice = if ($IsLaptop) {
        'Laptop RAM normally runs at the speed its maker set, so there is usually nothing to turn on.'
      } elseif ($CpuName -match 'Ryzen \d PRO' -and $m.SMBIOSMemoryType -eq 34) {
        'Ryzen PRO CPUs do not support EXPO (AMD rates them for DDR5-5200 max). If Task Manager > Performance > Memory > Speed shows 4800, you can try setting DRAM Frequency to 5200 manually in BIOS - a small gain; clear CMOS if it will not boot.'
      } else {
        'If the kit is rated faster (see the box or the sticker), open Task Manager > Performance > Memory > Speed. If it is lower than the rating, enable EXPO (AMD) or XMP (Intel) in BIOS - one of the biggest free gains for 1% lows.'
      }
      $kit = "$($m.PartNumber)".Trim()
      Add-Item 'INFO' "RAM: $gb GB$(if ($kit) { ", kit $kit" })$(if ($m.ConfiguredClockSpeed) { ", Windows reports $($m.ConfiguredClockSpeed) (base $($m.Speed))" })" $advice
    }
    'GPU driver' = {
      foreach ($g in $(if ($discrete) { $discrete } else { $gpus })) {
        if ($g.Name -match 'Microsoft Basic Display') { Add-Item 'WARN' 'Graphics driver is missing' 'Windows is using its basic driver, so games will barely run. Install the driver from the NVIDIA / AMD / Intel website, or your laptop maker''s support page.'; continue }
        if (-not $g.DriverDate) { continue }
        $age = ((Get-Date) - $g.DriverDate).Days
        if ($age -gt 180) { Add-Item 'WARN' "$($g.Name) driver is $age days old" 'Update it from the NVIDIA / AMD / Intel website or app.' }
        else { Add-Item 'OK' "$($g.Name) driver is $age days old" 'Recent enough.' }
      }
    }
    'Game Mode' = {
      $gm = (Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' -ErrorAction SilentlyContinue).AutoGameModeEnabled
      if ($gm -eq 0) { Add-Item 'WARN' 'Game Mode is off' 'Turn it on: Settings > Gaming > Game Mode. Turning it off does not help on current Windows.' }
      else { Add-Item 'OK' 'Game Mode is on' '' }
    }
    'HAGS' = {
      $h = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -ErrorAction SilentlyContinue).HwSchMode
      if ($h -eq 2) { Add-Item 'OK' 'GPU scheduling (HAGS) is on' '' }
      elseif ($discrete.Name -match 'RTX (40|50)\d\d') { Add-Item 'INFO' 'GPU scheduling (HAGS) is off' 'Needed for DLSS Frame Generation on your RTX card. Available in Tweaks.' }
    }
    'Memory Integrity' = {
      $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction SilentlyContinue
      if ($dg -and ($dg.SecurityServicesRunning -contains 2)) { Add-Item 'INFO' 'Memory Integrity is on' 'Costs ~1-5% FPS on average. Can be turned off in Tweaks (security trade-off; Valorant still works).' }
      else { Add-Item 'INFO' 'Memory Integrity is off' 'Faster in games, less protection against malicious drivers.' }
    }
    'Power plan' = {
      $p = "$(powercfg /getactivescheme)"
      if ($p -match 'a1841308-3541-4fab-bc81-f71556f20b4a') { Add-Item 'WARN' 'Power saver plan is active' 'Switch to Balanced, or use Game Boost while playing.' }
      else { Add-Item 'OK' "Power plan: $(if ($p -match '\((.+)\)') { $Matches[1] })" '' }
    }
    'Disk' = {
      $sys = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'"
      $free = $sys.FreeSpace / 1GB; $pct = $sys.FreeSpace / $sys.Size * 100
      if ($pct -lt 10 -or $free -lt 20) { Add-Item 'WARN' ('Only {0:N0} GB free on {1}' -f $free, $env:SystemDrive) 'Low space hurts updates, shader caches and the page file. Try Tools > Clean temp files.' }
      else { Add-Item 'OK' ('{0:N0} GB free on {1}' -f $free, $env:SystemDrive) '' }
    }
    'Restart' = {
      $pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                 (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
      $up = (Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
      if ($pending) { Add-Item 'INFO' 'Restart pending' 'Windows has updates waiting. Restart before you play.' }
      elseif ($up.TotalDays -gt 7) { Add-Item 'INFO' "Up for $([int]$up.TotalDays) days" 'A restart clears leaked memory and stuck background tasks.' }
    }
    'Mouse' = {
      if ((Get-ItemProperty 'HKCU:\Control Panel\Mouse' -ErrorAction SilentlyContinue).MouseSpeed -ne '0') { Add-Item 'INFO' 'Mouse acceleration is on' 'Turn it off in Tweaks for 1:1 aim.' }
    }
  }
  foreach ($k in $checks.Keys) { try { & $checks[$k] } catch { Add-Item 'WARN' "Check failed: $k" "$_" } }
  $out
}

# ---------------- UI ----------------
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="OpenTune" Width="860" Height="720" MinWidth="560" MinHeight="420" Background="#16181d" Foreground="#e6e6e6"
        FontFamily="Segoe UI" FontSize="13" WindowStartupLocation="CenterScreen">
  <Window.Resources>
    <Style x:Key="FocusRing"><Setter Property="Control.Template"><Setter.Value><ControlTemplate>
      <Rectangle Stroke="#7fb2ff" StrokeThickness="2" RadiusX="7" RadiusY="7" Margin="-3"/>
    </ControlTemplate></Setter.Value></Setter></Style>
    <Style x:Key="Hint" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#9aa3ad"/><Setter Property="TextWrapping" Value="Wrap"/><Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style TargetType="CheckBox"><Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/><Setter Property="Foreground" Value="#e6e6e6"/></Style>
    <Style TargetType="Button">
      <Setter Property="Background" Value="#2a2f39"/><Setter Property="Foreground" Value="#e6e6e6"/>
      <Setter Property="BorderBrush" Value="#3d4552"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="14,8"/><Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="Body" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Body" Property="Opacity" Value="0.88"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="Body" Property="Opacity" Value="0.72"/></Trigger>
          <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Body" Property="Opacity" Value="0.45"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="TabItem">
      <Setter Property="FocusVisualStyle" Value="{StaticResource FocusRing}"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TabItem">
        <Border x:Name="Tab" Background="Transparent" BorderBrush="Transparent" BorderThickness="0,0,0,3" Padding="14,8" Cursor="Hand">
          <ContentPresenter x:Name="Label" ContentSource="Header" TextElement.FontSize="14" TextElement.Foreground="#9aa3ad"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Label" Property="TextElement.Foreground" Value="#e6e6e6"/></Trigger>
          <Trigger Property="IsSelected" Value="True">
            <Setter TargetName="Label" Property="TextElement.Foreground" Value="White"/><Setter TargetName="Label" Property="TextElement.FontWeight" Value="SemiBold"/>
            <Setter TargetName="Tab" Property="BorderBrush" Value="#2f6fed"/>
          </Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="12"/><Setter Property="MinWidth" Value="0"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
        <Track x:Name="PART_Track" IsDirectionReversed="True">
          <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
          <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
          <Track.Thumb><Thumb MinHeight="24"><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#566073" CornerRadius="4" Margin="3,0,1,0"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
        </Track>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Grid Margin="12">
    <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="96"/></Grid.RowDefinitions>
    <TabControl x:Name="Tabs" Background="#1e2128" BorderBrush="#2c313a">
      <TabItem Header="Boost">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="20" HorizontalAlignment="Center" VerticalAlignment="Center">
          <Button x:Name="BtnBoost" Content="START GAME BOOST" FontSize="24" FontWeight="Bold" Padding="48,22"
                  Background="#2f6fed" Foreground="White" BorderThickness="0"/>
          <TextBlock x:Name="BoostStatus" Margin="0,18,0,0" MaxWidth="500" TextAlignment="Center" TextWrapping="Wrap"
                     Foreground="#e6e6e6" FontSize="14"
                     Text="Press before you play. Frees memory when it runs low, sets a 0.5 ms timer and full power. Press again (or exit OpenTune) to undo."/>
          <Border Margin="0,20,0,0" Padding="14,10" Background="#23272f" CornerRadius="6" MaxWidth="540">
            <StackPanel>
              <CheckBox x:Name="ChkAuto" Foreground="#e6e6e6" Content="Auto Boost: turn on when a game opens, off when it closes"/>
              <StackPanel Orientation="Horizontal" Margin="22,4,0,10">
                <TextBlock x:Name="GameCount" Foreground="#9aa3ad" VerticalAlignment="Center"/>
                <Button x:Name="BtnAddGame" Content="Add a game..." Padding="12,5" Margin="10,0,0,0"/>
              </StackPanel>
              <CheckBox x:Name="ChkStartup" Foreground="#e6e6e6" Content="Start with Windows (runs quietly in the tray, no admin prompt)"/>
            </StackPanel>
          </Border>
          <TextBlock x:Name="TipText" Style="{StaticResource Hint}" Margin="0,18,0,0" MaxWidth="500" TextAlignment="Center" FontSize="12"/>
        </StackPanel></ScrollViewer>
      </TabItem>
      <TabItem Header="Check PC">
        <DockPanel Margin="10">
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="BtnScan" Content="Scan again" Padding="14,6"/>
            <TextBlock Margin="12,0,0,0" VerticalAlignment="Center" Foreground="#9aa3ad" Text="Read-only: the scan never changes anything."/>
          </StackPanel>
          <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="HealthList"/></ScrollViewer>
        </DockPanel>
      </TabItem>
      <TabItem Header="Background apps">
        <DockPanel Margin="10">
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,8">
            <Button x:Name="BtnMeasure" Content="Check CPU use"/>
            <TextBlock Style="{StaticResource Hint}" Margin="12,0,0,0" Text="Takes about 5 seconds. Checking never closes anything."/>
          </StackPanel>
          <TextBlock DockPanel.Dock="Top" TextWrapping="Wrap" Foreground="#e6e6e6" Margin="0,0,0,4"
                     Text="Tick an app to close it every time Boost starts, including Auto Boost. Apps with a window can still ask you to save. Apps running hidden are stopped straight away. They don't reopen by themselves."/>
          <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="LoadList"/></ScrollViewer>
        </DockPanel>
      </TabItem>
      <TabItem Header="Tweaks">
        <DockPanel Margin="10">
          <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,10,0,0">
            <Button x:Name="BtnApply" Content="Apply selected" Padding="14,6" Margin="0,0,8,0"/>
            <Button x:Name="BtnRevert" Content="Revert selected" Padding="14,6" Margin="0,0,8,0"/>
            <Button x:Name="BtnUndoAll" Content="Undo all OpenTune changes" Padding="14,6"/>
          </StackPanel>
          <TextBlock DockPanel.Dock="Top" TextWrapping="Wrap" Foreground="#9aa3ad" Margin="0,0,0,4"
                     Text="Tick the ones you want, then Apply. Your current settings are backed up first; Revert puts back exactly what you had."/>
          <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="TweakList"/></ScrollViewer>
        </DockPanel>
      </TabItem>
      <TabItem Header="Debloat">
        <DockPanel Margin="10">
          <TextBlock DockPanel.Dock="Top" TextWrapping="Wrap" Foreground="#e6e6e6" Margin="0,0,0,8"
                     Text="Only installed apps are listed. Removed apps can be reinstalled from the Microsoft Store."/>
          <Button x:Name="BtnRemoveApps" DockPanel.Dock="Bottom" HorizontalAlignment="Left" Content="Remove selected apps" Padding="14,6" Margin="0,10,0,0"/>
          <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="AppList"/></ScrollViewer>
        </DockPanel>
      </TabItem>
      <TabItem Header="Tools">
        <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel Margin="10">
          <DockPanel Margin="0,0,0,8"><Button x:Name="BtnRestore" Content="Create restore point" Width="190"/><TextBlock Style="{StaticResource Hint}" Margin="14,0,0,0" Text="A Windows safety copy of your settings you can go back to."/></DockPanel>
          <DockPanel Margin="0,0,0,8"><Button x:Name="BtnRollback" Content="Open System Restore" Width="190"/><TextBlock Style="{StaticResource Hint}" Margin="14,0,0,0" Text="Go back to an earlier restore point."/></DockPanel>
          <DockPanel Margin="0,0,0,8"><Button x:Name="BtnClean" Content="Clean temp files" Width="190"/><TextBlock Style="{StaticResource Hint}" Margin="14,0,0,0" Text="Deletes leftover temporary files. It asks first and skips files in use."/></DockPanel>
          <DockPanel Margin="0,0,0,8"><Button x:Name="BtnDns" Content="Flush DNS cache" Width="190"/><TextBlock Style="{StaticResource Hint}" Margin="14,0,0,0" Text="Can fix websites or game servers that suddenly will not connect."/></DockPanel>
          <DockPanel Margin="0,0,0,8"><Button x:Name="BtnPing" Content="Ping / jitter test" Width="190"/><TextBlock Style="{StaticResource Hint}" Margin="14,0,0,0" Text="Measures how fast and steady your internet connection is."/></DockPanel>
          <DockPanel Margin="0,0,0,8"><Button x:Name="BtnInstall" Content="Install OpenTune" Width="190"/><TextBlock Style="{StaticResource Hint}" Margin="14,0,0,0" Text="Adds it to Program Files, the Start menu and the desktop."/></DockPanel>
          <DockPanel Margin="0,0,0,8"><Button x:Name="BtnUninstall" Content="Uninstall OpenTune" Width="190"/><TextBlock Style="{StaticResource Hint}" Margin="14,0,0,0" Text="Removes the shortcuts, Start with Windows and the installed copy."/></DockPanel>
        </StackPanel></ScrollViewer>
      </TabItem>
      <TabItem Header="Monitor">
        <TextBlock x:Name="MonText" Margin="16" FontFamily="Consolas" FontSize="15" Foreground="#e6e6e6" TextWrapping="Wrap" Text="Loading..."/>
      </TabItem>
    </TabControl>
    <TextBox x:Name="LogBox" Grid.Row="1" Margin="0,8,0,0" IsReadOnly="True" Background="#0f1115"
             Foreground="#9fe3a6" BorderBrush="#2c313a" Padding="6,4" FontFamily="Consolas" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
  </Grid>
</Window>
'@

# ---------------- Self-test part 1: catalogue + engine in a sandbox ----------------
if ($SelfTest) {
  $errors = New-Object System.Collections.Generic.List[string]
  function Check($ok, $msg) { if (-not $ok) { $errors.Add($msg) } }
  foreach ($t in $Tweaks) {
    Check ($t.Name -and $t.Category -and $t.Desc) "missing Name/Category/Desc: $($t.Name)"
    Check ($t.Reg -or $t.Services -or $t.Apply) "does nothing: $($t.Name)"
    Check (-not $t.Apply -or $t.Revert) "Apply without Revert: $($t.Name)"
    Check ([bool]$t.Save -eq [bool]$t.Restore) "Save and Restore must come together: $($t.Name)"
    foreach ($r in $t.Reg) { Check ($r.Count -eq 4 -and $r[0] -match '^HK(LM|CU):\\') "bad Reg entry in: $($t.Name)" }
    foreach ($s in $t.Services) { Check ($s.Count -eq 3 -and -not ($s[1..2] | Where-Object { $_ -notin 'disabled', 'demand', 'auto', 'delayed-auto' })) "bad Services entry in: $($t.Name)" }
  }
  Check (($Tweaks.Name | Select-Object -Unique).Count -eq $Tweaks.Count) 'duplicate tweak names'
  foreach ($c in @( @('VRROptimizeEnable=0;', 1, 'VRROptimizeEnable=0;SwapEffectUpgradeEnable=1;'),
                    @('SwapEffectUpgradeEnable=0;AutoHDREnable=1;', 1, 'AutoHDREnable=1;SwapEffectUpgradeEnable=1;'),
                    @('AutoHDREnable=1;SwapEffectUpgradeEnable=1;', $null, 'AutoHDREnable=1;'),
                    @($null, 1, 'SwapEffectUpgradeEnable=1;') )) {
    $got = Merge-DxString $c[0] 'SwapEffectUpgradeEnable' $c[1]; Check ($got -eq $c[2]) "Merge-DxString '$($c[0])' -> '$got'"
  }
  Check ((Get-ServiceStart 'EventLog') -in 'disabled', 'demand', 'auto', 'delayed-auto') 'Get-ServiceStart could not read EventLog'

  # Backup round-trip on a throwaway key - real settings are never touched
  $BackupFile = Join-Path $env:TEMP "OpenTune-selftest-$PID.json"
  $k = 'HKCU:\Software\OpenTuneSelfTest'
  Remove-Item $k -Recurse -ErrorAction SilentlyContinue; New-Item $k -Force | Out-Null
  Set-ItemProperty $k 'Str' 'orig' -Type String; Set-ItemProperty $k 'Num' 7 -Type DWord; Set-ItemProperty $k 'Exp' '%TEMP%\x' -Type ExpandString
  $ft = @{ Name = 'SelfTest tweak'; Category = 'x'; Desc = 'x'
           Reg = @(@($k, 'Str', 'new', 'winDefault'), @($k, 'Num', 1, 5), @($k, 'Absent', 1, $null), @($k, 'Exp', 'y', $null)) }
  function Val($n) { (Get-ItemProperty $k -ErrorAction SilentlyContinue).$n }
  Check ((Invoke-Tweak $ft) -eq 'applied') 'apply did not report applied'
  Check ((Val Str) -eq 'new' -and (Val Num) -eq 1 -and (Val Absent) -eq 1 -and (Test-Tweak $ft)) 'apply did not set values'
  Set-ItemProperty $k 'Str' 'changed-later'
  Invoke-Tweak $ft | Out-Null   # re-apply must keep the ORIGINAL backup
  Check ((Invoke-Tweak $ft -Revert) -eq 'previous') 'revert did not use backup'
  Check ((Val Str) -eq 'orig' -and (Get-Item $k).GetValueKind('Str') -eq 'String') 'Str not restored to original String'
  Check ((Val Num) -eq 7 -and (Get-Item $k).GetValueKind('Num') -eq 'DWord') 'Num not restored to original DWord'
  Check ($null -eq (Val Absent)) 'value that did not exist was not removed'
  Check ((Get-Item $k).GetValue('Exp', $null, 'DoNotExpandEnvironmentNames') -eq '%TEMP%\x' -and (Get-Item $k).GetValueKind('Exp') -eq 'ExpandString') 'ExpandString not restored unexpanded'
  Check (-not (Read-Backup).'SelfTest tweak') 'backup entry not cleared after revert'
  Check ((Invoke-Tweak $ft -Revert) -eq 'default' -and (Val Str) -eq 'winDefault' -and (Val Num) -eq 5) 'revert without backup did not use Windows defaults'
  # Tampered backup: entries for keys/services the tweak does not own must be ignored
  $evil = [pscustomobject]@{ 'SelfTest tweak' = [pscustomobject]@{ HasCustom = $false; Custom = $null
            Reg = @([pscustomobject]@{ Path = $k; Name = 'Num'; Exists = $true; Kind = 'DWord'; Value = 42 },
                    [pscustomobject]@{ Path = $k; Name = 'Evil'; Exists = $true; Kind = 'String'; Value = 'pwned' },
                    [pscustomobject]@{ Path = $k; Name = 'Str'; Exists = $true; Kind = 'Link'; Value = 'x' })
            Services = @([pscustomobject]@{ Name = 'Spooler'; Start = 'disabled' }) } }
  $spooler = Get-ServiceStart 'Spooler'
  Write-Backup $evil
  Invoke-Tweak $ft -Revert | Out-Null
  Check ((Val Num) -eq 42) 'owned value from backup was not restored'
  Check ($null -eq (Val Evil)) 'TAMPER: backup wrote a registry value the tweak does not own'
  Check ((Val Str) -eq 'winDefault') 'TAMPER: backup with an invalid value kind was applied'
  Check ((Get-ServiceStart 'Spooler') -eq $spooler) 'TAMPER: backup changed a service the tweak does not own'
  Remove-Item $k -Recurse; Remove-Item $BackupFile -ErrorAction SilentlyContinue

  # Settings round-trip + game detection (temp file; real settings untouched)
  $SettingsFile = Join-Path $env:TEMP "OpenTune-selftest-settings-$PID.json"
  $st = Read-Settings; Check ($st.AutoBoost -and $st.Games.Count -eq 0) 'default settings wrong'
  $st.AutoBoost = $false; $st.Games = @('MyGame', 'bad;name&calc'); $st.Close = @('notepad++', '*'); Write-Settings $st
  $st2 = Read-Settings
  Check (-not $st2.AutoBoost -and $st2.Games.Count -eq 1 -and $st2.Games[0] -eq 'MyGame' -and "$($st2.Close)" -eq 'notepad++') 'settings round-trip / name validation failed'
  Remove-Item $SettingsFile -ErrorAction SilentlyContinue   # UI dry run below keeps using this temp path
  Check ((Get-RunningGame @('powershell')) -eq 'powershell') 'game detection did not see a running process'
  Check ($null -eq (Get-RunningGame @('no-such-game-xyz'))) 'game detection false positive'

  # Closing apps: throwaway programs made here, off-screen. A = hidden, B = normal window, C = refuses to close (like "save changes?")
  function Fake($Name, $Path, $Session = $MySession) { [pscustomobject]@{ Name = "$Name.exe"; ExecutablePath = $Path; SessionId = $Session } }
  $script:GameNames = $DefaultGames; $pf = $env:ProgramFiles
  foreach ($c in @( @('Discord', "$pf\Discord\Discord.exe", $true), @('notepad++', "$pf\Notepad++\notepad++.exe", $true), @('explorer', "$env:windir\explorer.exe", $false), @('vgtray', "$pf\Riot Vanguard\vgtray.exe", $false),
                    @('MsMpEng', $null, $false), @('steamwebhelper', "$pf\Steam\steamwebhelper.exe", $false), @('Riot Client', "$pf\Riot\Riot Client.exe", $false), @('cs2', "$pf\Steam\cs2.exe", $false), @('node', "$pf\nodejs\node.exe", $false) )) {
    Check ((-not (Get-KeepReason (Fake $c[0] $c[1]))) -eq $c[2]) "closing rule wrong for $($c[0])"
  }
  Check ((Get-KeepReason (Fake 'LeagueClient' $null)) -like 'A game*') 'League hides its location behind anti-cheat, but should still be called a game'
  Check (Get-KeepReason (Fake 'SomeService' "$pf\X\SomeService.exe" 0)) 'closing rule: a service could be closed'
  $dir = Join-Path $env:TEMP "OpenTune-selftest-apps-$PID"; New-Item -ItemType Directory $dir -Force | Out-Null; $made = @()
  try {
    Add-Type -ReferencedAssemblies System.Windows.Forms -OutputAssembly "$dir\app.exe" -OutputType WindowsApplication -TypeDefinition @'
using System.Windows.Forms;
class TestApp : Form {
  protected override bool ShowWithoutActivation { get { return true; } }
  static void Main() {
    string me = Application.ExecutablePath;
    if (me.EndsWith("A.exe")) { System.Threading.Thread.Sleep(60000); return; }
    var w = new TestApp { Text = "OpenTune self-test", StartPosition = FormStartPosition.Manual, Left = -32000 };
    w.FormClosing += (s, e) => { e.Cancel = me.EndsWith("C.exe"); };
    Application.Run(w);
  }
}
'@
    $made = @(foreach ($x in 'A', 'B', 'C') { Copy-Item "$dir\app.exe" "$dir\OpenTuneTest$x.exe"; Start-Process "$dir\OpenTuneTest$x.exe" -PassThru })
    $made += Start-Process "$env:windir\System32\PING.EXE" '-n 60 127.0.0.1' -WindowStyle Hidden -PassThru   # stands in for a part of Windows
    Start-Sleep 2
    $script:Settings = [pscustomobject]@{ Close = @() }
    Request-CloseApps; Check (-not (Complete-CloseApps) -and -not ($made | Where-Object HasExited)) 'nothing picked, but an app was closed'
    $script:Settings.Close = @('OpenTuneTestA', 'OpenTuneTestB', 'OpenTuneTestC', 'PING')
    Request-CloseApps; Start-Sleep 2; $said = @(Complete-CloseApps); Start-Sleep -Milliseconds 500
    Check ($made[0].HasExited) 'hidden app was not closed'
    Check ($made[1].HasExited) 'app with a window was not closed'
    Check (-not $made[2].HasExited -and ($said -like 'Left OpenTuneTestC open*')) 'UNSAVED WORK: an app that asked to stay open was closed'
    Check (-not $made[3].HasExited -and -not ($said -like '*PING*')) 'TAMPER: settings made OpenTune close a part of Windows'
  } finally { $made | Where-Object { -not $_.HasExited } | Stop-Process -Force; Start-Sleep -Milliseconds 300; Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue }
  $load = @(& $MeasureApps 1)
  $sum = ($load | Measure-Object Cpu -Sum).Sum
  Check ($load.Count -gt 5 -and $sum -gt 0 -and $sum -le 105 -and -not ($load | Where-Object Cpu -lt 0)) "CPU check gave odd numbers ($($load.Count) apps, $sum%)"

  # Other people's hardware
  foreach ($c in @( @(1, 3, $false), @(2, 1, $true), @(2, 10, $true), @(8, 31, $true), @(0, 9, $true), @(3, 7, $false) )) { Check ((Test-Laptop $c[0] $c[1]) -eq $c[2]) "laptop detection wrong for type $($c[0]) chassis $($c[1])" }
  foreach ($n in 'NVIDIA GeForce RTX 4060 Laptop GPU', 'AMD Radeon RX 7600M XT', 'Intel(R) Arc(TM) B580 Graphics', 'Intel(R) Arc(TM) A370M Graphics') { Check ($n -match $DiscreteRx -and $n -notmatch $IntegratedRx) "not seen as a graphics card: $n" }
  foreach ($n in 'AMD Radeon(TM) Graphics', 'AMD Radeon 780M Graphics', 'AMD Radeon(TM) 890M', 'AMD Radeon(TM) Vega 8 Graphics', 'Intel(R) Iris(R) Xe Graphics', 'Intel(R) UHD Graphics 630', 'Intel(R) Arc(TM) Graphics', 'Intel(R) Arc(TM) 140V GPU (16GB)') { Check ($n -match $IntegratedRx -and $n -notmatch $DiscreteRx) "not seen as built-in graphics: $n" }
  foreach ($c in @( @('AMD Ryzen 9 7950X3D 16-Core Processor', $true), @('AMD Ryzen 9 7945HX3D with Radeon Graphics', $true), @('AMD Ryzen 7 9800X3D 8-Core Processor', $false), @('AMD Ryzen 9 7950X 16-Core Processor', $false) )) { Check (($c[0] -match $DualCcdRx) -eq $c[1]) "X3D detection wrong: $($c[0])" }
  Check ([Boost]::GetPowerMode() -match "^$GuidRx$") 'could not read the Windows power mode'

  # Boost power on a pretend PC: these stand-ins replace the real power calls, so nothing on this PC changes
  $PowerFile = Join-Path $env:TEMP "OpenTune-selftest-power-$PID.json"; Remove-Item $PowerFile -ErrorAction SilentlyContinue
  $real = @{ IsLaptop = $IsLaptop; CpuName = $CpuName; Build = $Build }
  $fake = @{ Plans = @($BalancedId); Active = $BalancedId; Mode = [guid]::Empty.ToString(); Ac = $true }
  $CpuName = 'Test CPU'
  & {
    function powercfg {   # a non-English Windows: plan names are translated, only the IDs are stable
      $global:LASTEXITCODE = 0
      switch ($args[0]) {
        '/getactivescheme' { "GUID del plan: $($fake.Active)  (Rendimiento)" }
        '/list'            { $fake.Plans | ForEach-Object { "GUID del plan: $_  (Rendimiento)" } }
        '-duplicatescheme' { $fake.Plans += $args[2] }
        '-setactive'       { if ($args[1] -in $fake.Plans) { $fake.Active = $args[1] } else { $global:LASTEXITCODE = 1 } }
      }
    }
    function Get-PowerMode { $fake.Mode }
    function Set-PowerMode($Id) { $fake.Mode = $Id }
    function Test-PluggedIn { $fake.Ac }

    $IsLaptop = $false
    foreach ($i in 1..3) {
      [void](Start-BoostPower); Check ($fake.Active -eq $OurPlanId) 'desktop: Boost did not switch the power plan'
      Check (Restore-BoostPower) 'desktop: nothing was put back'; Check ($fake.Active -eq $BalancedId) 'desktop: old plan not put back'
    }
    Check ($fake.Plans.Count -eq 2) "desktop: duplicate power plans piled up ($($fake.Plans.Count))"
    [void](Start-BoostPower); [void](Start-BoostPower)   # crash or shutdown during Boost, then Boost again
    Check ((Restore-BoostPower) -and $fake.Active -eq $BalancedId) 'desktop: a crash during Boost lost the old plan'
    $custom = '11111111-2222-3333-4444-555555555555'; $fake.Plans += $custom
    [void](Start-BoostPower); $fake.Active = $custom; [void](Start-BoostPower)   # crash, then you pick another plan yourself
    Check ((Restore-BoostPower) -and $fake.Active -eq $custom) 'desktop: your own newer choice of plan was lost'
    [void](Start-BoostPower); $fake.Plans = @($fake.Plans | Where-Object { $_ -ne $custom })
    Check ((Restore-BoostPower) -and $fake.Active -eq $BalancedId) 'desktop: deleted old plan did not fall back to Balanced'
    '{"Kind":"plan","Previous":"x & calc"}' | Set-Content $PowerFile
    Check ((Restore-BoostPower) -and $fake.Active -eq $BalancedId -and -not (Test-Path $PowerFile)) 'TAMPER: bad power file was not handled'
    $CpuName = 'AMD Ryzen 9 7950X3D'; [void](Start-BoostPower); Check ($fake.Active -eq $BalancedId) 'dual-CCD X3D: plan was changed'; $CpuName = 'Test CPU'

    $IsLaptop = $true; $before = $fake.Mode
    [void](Start-BoostPower); Check ($fake.Mode -eq $BestModeId -and $fake.Active -eq $BalancedId) 'laptop: should change the power mode, not the plan'
    $fake.Ac = $false; Check (-not (Restore-BoostPower) -and (Test-Path $PowerFile)) 'laptop: unplugged mid-game, should wait for the charger'
    $fake.Ac = $true;  Check ((Restore-BoostPower) -and $fake.Mode -eq $before) 'laptop: old power mode not put back'
    $fake.Ac = $false; [void](Start-BoostPower); Check ($fake.Mode -eq $before -and -not (Test-Path $PowerFile)) 'laptop: power changed while on battery'
  }
  $Build = 19045; $IsLaptop = $true
  $fits = @($Tweaks | Where-Object { Test-TweakFits $_ }).Name
  Check (-not ($fits -like 'Ultimate*') -and -not ($fits -like '*(Windows 11)') -and $fits -contains 'Disable mouse acceleration') 'Windows 10 laptop: wrong tweaks offered'
  $CpuName = 'AMD Ryzen 7 PRO 7840U'
  $asLaptop = @(Get-HealthReport)
  Check (-not ($asLaptop | Where-Object { $_.Title -like 'Check failed*' -or $_.Detail -match 'BIOS' })) 'laptop: health scan failed or gave desktop BIOS advice'
  $IsLaptop = $real.IsLaptop; $CpuName = $real.CpuName; $Build = $real.Build

  $health = @(Get-HealthReport)
  Check ($health.Count -gt 0) 'health scan returned nothing'
  foreach ($h in $health | Where-Object { $_.Title -like 'Check failed*' }) { $errors.Add("$($h.Title): $($h.Detail)") }
  $BackupFile = Join-Path $env:TEMP "OpenTune-selftest-$PID.json"   # UI dry run must not see the real backup either
}

# ---------------- Elevate ----------------
if (-not $SelfTest) {
  $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  if (-not $isAdmin) {
    Start-Process powershell.exe "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
  }
}

# One copy at a time: a second launch just tells the running one to show its window, then quits.
if (-not $SelfTest) {
  $created = $false
  $script:Mutex = New-Object Threading.Mutex($true, 'Global\OpenTune-SingleInstance', [ref]$created)
  $script:ShowEvent = New-Object Threading.EventWaitHandle($false, 'AutoReset', 'Global\OpenTune-Show')
  if (-not $created) { [void]$script:ShowEvent.Set(); exit }
}

$win = [Windows.Markup.XamlReader]::Parse($xaml)
$area = [Windows.SystemParameters]::WorkArea   # small laptop screens: keep every button on screen
$win.Width = [math]::Min($win.Width, $area.Width); $win.Height = [math]::Min($win.Height, $area.Height)
foreach ($n in 'Tabs', 'TweakList', 'AppList', 'HealthList', 'LogBox', 'MonText', 'BtnApply', 'BtnRevert', 'BtnUndoAll',
               'BtnRemoveApps', 'BtnRestore', 'BtnClean', 'BtnDns', 'BtnPing', 'BtnRollback', 'BtnBoost', 'BoostStatus', 'TipText', 'BtnScan', 'BtnMeasure', 'LoadList',
               'ChkAuto', 'GameCount', 'BtnAddGame', 'ChkStartup', 'BtnInstall', 'BtnUninstall') {
  Set-Variable $n $win.FindName($n)
}

function Invoke-UiPump { $win.Dispatcher.Invoke([action] {}, [Windows.Threading.DispatcherPriority]::Background) }
function Log($msg) { $LogBox.AppendText("[$(Get-Date -Format HH:mm:ss)] $msg`r`n"); $LogBox.ScrollToEnd(); Invoke-UiPump }
function Ask($msg) { [Windows.MessageBox]::Show($msg, 'OpenTune', 'YesNo', 'Warning') -eq 'Yes' }

# Slow work runs in a background job so the window never freezes; the window is disabled meanwhile.
function Invoke-Busy([string]$Label, [scriptblock]$Work, $Arg) {
  Log "$Label..."
  $win.IsEnabled = $false; $job = $null
  try {
    $job = Start-Job -ScriptBlock $Work -ArgumentList (, $Arg)
    while ($job.State -in 'NotStarted', 'Running') { Invoke-UiPump; Start-Sleep -Milliseconds 100 }
    Receive-Job $job -ErrorAction Stop
  } finally { if ($job) { Remove-Job $job -Force }; $win.IsEnabled = $true }
}

# Restore point that tells the truth: Windows silently skips one if another was made in the last 24 h.
$script:RestoreDone = $false
function New-RestorePoint {
  try {
    $r = Invoke-Busy 'Creating restore point (can take a minute)' {
      $before = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue).Count
      Enable-ComputerRestore -Drive "$env:SystemDrive\"
      Checkpoint-Computer -Description 'OpenTune' -RestorePointType MODIFY_SETTINGS -WarningAction SilentlyContinue
      $all = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue)
      $last = $all | Sort-Object SequenceNumber | Select-Object -Last 1
      [pscustomobject]@{ Created = $all.Count -gt $before; Last = $(if ($last) { $last.ConvertToDateTime($last.CreationTime) }) }
    }
    if ($r.Created) { Log 'Restore point created.' }
    elseif ($r.Last -and ((Get-Date) - $r.Last).TotalHours -lt 24) { Log "Windows allows one restore point per 24 h - using the one from $($r.Last)." }
    else { Log 'Restore point was not created (is System Protection blocked by policy?).'; return $false }
    $script:RestoreDone = $true; return $true
  } catch { Log "Restore point failed: $_"; return $false }
}

# A tick box with a title, a status and its explanation underneath (not in a tooltip: touch screens cannot hover)
function New-Check($Title, $Detail, $Tag, $Status, $StatusColor) {
  $head = New-Object Windows.Controls.TextBlock -Property @{ TextWrapping = 'Wrap'; Foreground = '#e6e6e6' }
  $head.Inlines.Add((New-Object Windows.Documents.Run -Property @{ Text = $Title; FontWeight = 'SemiBold' }))
  if ($Status) { $head.Inlines.Add((New-Object Windows.Documents.Run -Property @{ Text = "   $Status"; Foreground = $StatusColor })) }
  $panel = New-Object Windows.Controls.StackPanel -Property @{ Margin = '6,0,12,0' }
  [void]$panel.Children.Add($head)
  [void]$panel.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $Detail; TextWrapping = 'Wrap'; FontSize = 12; Foreground = '#9aa3ad'; Margin = '0,2,0,0' }))
  $box = New-Object Windows.Controls.CheckBox -Property @{ Content = $panel; Tag = $Tag; Margin = '6,6' }
  [Windows.Automation.AutomationProperties]::SetName($box, "$Title $Status")
  $box
}

# ---- Tweaks tab ----
function Show-Tweaks {
  $TweakList.Children.Clear()
  $bk = Read-Backup
  foreach ($group in $Tweaks | Where-Object { (Test-TweakFits $_) -or $bk.($_.Name) } | Group-Object { $_.Category }) {
    [void]$TweakList.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $group.Name; FontSize = 16; FontWeight = 'SemiBold'; Margin = '0,14,0,4'; Foreground = '#7fb2ff' }))
    foreach ($t in $group.Group) {
      $on = try { Test-Tweak $t } catch { $false }
      $status, $color = if ($on -and $bk.($t.Name)) { 'On (OpenTune can undo it)', '#5fd38d' }
                        elseif ($on) { 'On', '#5fd38d' }
                        elseif ($bk.($t.Name)) { 'Was applied, but something has changed it since', '#ffb347' }
      [void]$TweakList.Children.Add((New-Check $t.Name $t.Desc $t $status $color))
    }
  }
}
function Run-Tweaks($sel, [switch]$Revert) {
  if (-not $sel) { Log 'Nothing selected.'; return }
  if (-not $Revert -and -not $script:RestoreDone -and -not (New-RestorePoint)) {
    if (-not (Ask 'Could not create a restore point. OpenTune still backs up every value it changes. Continue?')) { return }
  }
  foreach ($t in $sel) {
    try {
      $how = Invoke-Tweak $t -Revert:$Revert
      Log ("{0}: {1}" -f @{ applied = 'Applied'; previous = 'Restored your previous settings'; default = 'Reverted to Windows default' }[$how], $t.Name)
    } catch { Log "FAILED $($t.Name): $_" }
  }
  Log 'Done. Some changes need a sign-out or reboot.'
  Show-Tweaks
}
function Get-CheckedTweaks { @($TweakList.Children | Where-Object { $_ -is [Windows.Controls.CheckBox] -and $_.IsChecked } | ForEach-Object { $_.Tag }) }
$BtnApply.Add_Click({ Run-Tweaks (Get-CheckedTweaks) })
$BtnRevert.Add_Click({ Run-Tweaks (Get-CheckedTweaks) -Revert })
$BtnUndoAll.Add_Click({
  $bk = Read-Backup
  $sel = @($Tweaks | Where-Object { $bk.($_.Name) })
  if (-not $sel) { Log 'Nothing to undo - no saved settings.'; return }
  if (Ask "Put back your original settings for $($sel.Count) tweak(s)?") { Run-Tweaks $sel -Revert }
})
Show-Tweaks

# ---- Debloat tab ----
$installed = try { (Get-AppxPackage).Name } catch { Log "Could not list the installed apps on this PC: $_" }   # some Windows editions have no app store
foreach ($a in $Bloat.Keys | Where-Object { $_ -in $installed }) { [void]$AppList.Children.Add((New-Check $Bloat[$a] $a $a)) }
if (-not $AppList.Children.Count) { [void]$AppList.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = 'None of the listed apps are installed.'; Foreground = '#e6e6e6' })) }
$BtnRemoveApps.Add_Click({
  $sel = @($AppList.Children | Where-Object { $_ -is [Windows.Controls.CheckBox] -and $_.IsChecked })
  if (-not $sel -or -not (Ask "Remove $($sel.Count) app(s) for this user?")) { return }
  try {
    $res = Invoke-Busy 'Removing apps' { param($names)
      foreach ($n in $names) { try { Get-AppxPackage -Name $n | Remove-AppxPackage -ErrorAction Stop; "OK|$n" } catch { "FAIL|$n|$_" } } } @($sel.Tag)
    foreach ($line in $res) {
      $ok, $n, $err = $line -split '\|', 3
      if ($ok -eq 'OK') { Log "Removed $n"; $AppList.Children.Remove(($sel | Where-Object Tag -eq $n)) } else { Log "FAILED $n : $err" }
    }
  } catch { Log "App removal failed: $_" }
})

# ---- Tools tab ----
$BtnRestore.Add_Click({ New-RestorePoint | Out-Null })
$BtnRollback.Add_Click({ Start-Process rstrui.exe })
$BtnDns.Add_Click({ ipconfig /flushdns | Out-Null; Log 'DNS cache flushed.' })
$BtnClean.Add_Click({
  $dirs = $env:TEMP, "$env:windir\Temp"
  if (-not (Ask "Delete everything in:`n$($dirs -join "`n")`n`nFiles in use are skipped.")) { return }
  try {
    $freed = Invoke-Busy 'Cleaning temp files' { param($dirs)
      function Size($p) { [double](Get-ChildItem $p -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum }
      $before = ($dirs | ForEach-Object { Size $_ } | Measure-Object -Sum).Sum
      foreach ($d in $dirs) { Get-ChildItem $d -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
      $before - ($dirs | ForEach-Object { Size $_ } | Measure-Object -Sum).Sum } $dirs
    Log ('Freed {0:N0} MB of temp files.' -f ($freed / 1MB))
  } catch { Log "Cleanup failed: $_" }
})
$BtnPing.Add_Click({
  try {
    $ms = @(Invoke-Busy 'Pinging 1.1.1.1 x10' { Test-Connection 1.1.1.1 -Count 10 | ForEach-Object { [int]$_.ResponseTime } })
    $jitter = if ($ms.Count -gt 1) { (1..($ms.Count - 1) | ForEach-Object { [math]::Abs($ms[$_] - $ms[$_ - 1]) } | Measure-Object -Average).Average } else { 0 }
    $s = $ms | Measure-Object -Average -Minimum -Maximum
    Log ('Ping avg {0:N1} ms  min {1}  max {2}  jitter {3:N1} ms' -f $s.Average, $s.Minimum, $s.Maximum, $jitter)
  } catch { Log "Ping failed: $_" }
})

# ---- Check PC tab ----
function Show-Health {
  $HealthList.Children.Clear(); Log 'Checking your PC...'
  $colors = @{ OK = '#5fd38d'; WARN = '#ffb347'; INFO = '#7fb2ff' }
  foreach ($h in Get-HealthReport | Sort-Object { @{ WARN = 0; INFO = 1; OK = 2 }[$_.Level] }) {
    $panel = New-Object Windows.Controls.StackPanel -Property @{ Margin = '0,4,0,6' }
    $title = New-Object Windows.Controls.TextBlock -Property @{ FontWeight = 'SemiBold'; TextWrapping = 'Wrap'; Foreground = '#e6e6e6' }
    $title.Inlines.Add((New-Object Windows.Documents.Run -Property @{ Text = "$($h.Level)  "; Foreground = $colors[$h.Level] }))
    $title.Inlines.Add((New-Object Windows.Documents.Run -Property @{ Text = $h.Title }))
    [void]$panel.Children.Add($title)
    if ($h.Detail) { [void]$panel.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $h.Detail; TextWrapping = 'Wrap'; Foreground = '#9aa3ad'; Margin = '46,2,0,0' })) }
    [void]$HealthList.Children.Add($panel)
  }
}
$BtnScan.Add_Click({ Show-Health; Log 'PC check finished.' })
$script:Scanned = $false
$Tabs.Add_SelectionChanged({ if ($Tabs.SelectedItem.Header -eq 'Check PC' -and -not $script:Scanned) { $script:Scanned = $true; Show-Health } })

# ---- Game Boost: one button, fully undone on Stop or when the window closes ----
$script:Boosted = $false
$timerTweak = $Tweaks | Where-Object { $_.Name -like 'Allow global timer*' }

$script:LastPurge = [datetime]::MinValue
function Clear-StandbyMemory([switch]$Force) {
  $m = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory
  $standby = $m.StandbyCacheNormalPriorityBytes + $m.StandbyCacheReserveBytes + $m.StandbyCacheCoreBytes
  # Same rule as ISLC: only purge when cached memory is big AND truly free memory is low.
  # 2-minute cooldown: purging over and over throws away cache the game re-reads from disk (= more stutter).
  $cooled = ((Get-Date) - $script:LastPurge).TotalMinutes -ge 2
  if ($Force -or ($cooled -and $standby -gt 1GB -and $m.FreeAndZeroPageListBytes -lt 1GB)) {
    $script:LastPurge = Get-Date
    $r = [Boost]::PurgeStandby()
    if ($r -eq 0) { Log ('Memory: released {0:N1} GB of standby cache.' -f ($standby / 1GB)) } else { Log ('Memory purge failed (0x{0:X8}).' -f $r) }
  }
}
$memTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromSeconds(5) }
$memTimer.Add_Tick({ try { Clear-StandbyMemory } catch { $memTimer.Stop(); Log "Memory clearing is not available on this PC: $_" } })

$closeTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromSeconds(5) }   # time for apps to close or ask to save
$closeTimer.Add_Tick({ $closeTimer.Stop(); try { Complete-CloseApps | ForEach-Object { Log $_ } } catch { Log "Closing apps failed: $_" } })
function Start-Boost {
  try { Log (Start-BoostPower) } catch { Log "Power: left alone - $_." }
  if ($Build -ge 22000 -and -not $IsLaptop -and -not (Test-Tweak $timerTweak)) {
    try { Invoke-Tweak $timerTweak | Out-Null; Log 'Timer: enabled global timer requests - reboot once so games get the 0.5 ms timer. This stays on; undo it in Tweaks.' } catch { Log "Timer setting failed: $_" }
  }
  Log ('Timer: {0:N2} ms resolution.' -f ([Boost]::SetTimer($true) / 10000))
  try { Clear-StandbyMemory -Force } catch { Log "Memory purge error: $_" }
  $memTimer.Start()
  $script:Boosted = $true
  $BtnBoost.Content = 'STOP GAME BOOST'; $BtnBoost.Background = '#c0392b'
  $BoostStatus.Text = 'Boost is ON. You can close this window - OpenTune keeps running in the tray.'
  $miBoost.Text = 'Stop Game Boost'; $notify.Text = 'OpenTune - Boost ON'
  if ($script:Settings.Close) { try { Request-CloseApps; $closeTimer.Start() } catch { Log "Closing apps failed: $_" } }
}
function Stop-Boost {
  $memTimer.Stop(); $closeTimer.Stop()
  [void][Boost]::SetTimer($false)
  try { if (Restore-BoostPower) { Log 'Power: back to your own setting.' } elseif (Test-Path $PowerFile) { Log 'Power: your plugged-in setting comes back when you plug in again.' } }
  catch { Log "Power: could not put your setting back: $_" }
  $script:Boosted = $false; $script:AutoStarted = $false
  $BtnBoost.Content = 'START GAME BOOST'; $BtnBoost.Background = '#2f6fed'
  $BoostStatus.Text = 'Boost is OFF. Power and timer are back to how they were.'
  $miBoost.Text = 'Start Game Boost'; $notify.Text = 'OpenTune'
  Log 'Game Boost stopped.'
}
function Switch-Boost {   # manual button / tray menu
  if ($script:Boosted) {
    Stop-Boost
    if ($script:Settings.AutoBoost -and (Get-RunningGame $script:GameNames)) { $script:HoldOffUntilExit = $true; Log 'Auto Boost paused until this game closes.' }
  } else { Start-Boost }
}
$BtnBoost.Add_Click({ Switch-Boost })

# ---- Tray icon ----
$icon = if ($env:OPENTUNE_EXE -and (Test-Path $env:OPENTUNE_EXE)) { [Drawing.Icon]::ExtractAssociatedIcon($env:OPENTUNE_EXE) } else { [Drawing.SystemIcons]::Application }
$win.Icon = [Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($icon.Handle, [Windows.Int32Rect]::Empty, [Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
$notify = New-Object Windows.Forms.NotifyIcon -Property @{ Icon = $icon; Text = 'OpenTune'; Visible = (-not $SelfTest) }
$menu = New-Object Windows.Forms.ContextMenuStrip
function Show-Main { $win.Show(); $win.WindowState = 'Normal'; [void]$win.Activate() }
function Exit-App {
  $script:Exiting = $true
  if ($script:Boosted) { Stop-Boost }
  $gameTimer.Stop(); $monTimer.Stop()
  $notify.Visible = $false; $notify.Dispose()
  $win.Close(); $app.Shutdown()
}
[void]$menu.Items.Add('Open OpenTune', $null, { Show-Main })
$miBoost = $menu.Items.Add('Start Game Boost', $null, { Switch-Boost })
[void]$menu.Items.Add('Exit', $null, { Exit-App })
$notify.ContextMenuStrip = $menu
$notify.Add_DoubleClick({ Show-Main })
function Notify($title, $text) { if ($notify.Visible -and -not $win.IsVisible) { $notify.ShowBalloonTip(3000, $title, $text, 'Info') } }

# Closing the window hides it to the tray (Auto Boost keeps working); Exit is in the tray menu.
$script:Exiting = $false; $script:TrayHintShown = $false
$win.Add_Closing({ param($s, $e)
  if (-not $script:Exiting) {
    $e.Cancel = $true; $win.Hide()
    if (-not $script:TrayHintShown) { $script:TrayHintShown = $true
      $notify.ShowBalloonTip(4000, 'OpenTune is still running', 'Auto Boost keeps watching for games. Right-click the tray icon > Exit to quit.', 'Info') }
  }
})

# ---- Auto Boost: start when a known game runs, stop when it closes ----
$script:Settings = Read-Settings
$script:AutoStarted = $false; $script:HoldOffUntilExit = $false
function Update-GameList {
  $script:GameNames = @($DefaultGames) + @($script:Settings.Games)
  $GameCount.Text = "Watching $($script:GameNames.Count) games"
  $GameCount.ToolTip = ($script:GameNames | ForEach-Object { "$_.exe" }) -join "`n"
}
Update-GameList
$ChkAuto.IsChecked = $script:Settings.AutoBoost
$ChkAuto.Add_Click({ $script:Settings.AutoBoost = [bool]$ChkAuto.IsChecked; Write-Settings $script:Settings
                     Log "Auto Boost $(if ($script:Settings.AutoBoost) { 'on' } else { 'off' })." })
$BtnAddGame.Add_Click({
  $dlg = New-Object Microsoft.Win32.OpenFileDialog -Property @{ Filter = 'Game (*.exe)|*.exe'; Title = 'Pick the game''s .exe' }
  if ($dlg.ShowDialog()) {
    $name = [IO.Path]::GetFileNameWithoutExtension($dlg.FileName)
    if ($name -notmatch $NameRx) { Log "Can't use that file name: $name"; return }
    if ($name -in $script:GameNames) { Log "$name is already on the list."; return }
    $script:Settings.Games = @($script:Settings.Games) + $name; Write-Settings $script:Settings; Update-GameList
    Log "Auto Boost will now also watch $name.exe"
  }
})

# ---- Background apps tab ----
function Show-Load($Load) {
  $LoadList.Children.Clear()
  $rows = @($Load | Group-Object Name | ForEach-Object {
    $can = @($_.Group | Where-Object { -not (Get-KeepReason $_) }); $one = @($can + $_.Group)[0]
    $title = try { [Diagnostics.FileVersionInfo]::GetVersionInfo($one.ExecutablePath).FileDescription } catch {}
    $name = $_.Name -replace '\.exe$'
    [pscustomobject]@{ Name = $name; Title = $(if ("$title".Trim()) { $title } else { $name }); Cpu = ($_.Group | Measure-Object Cpu -Sum).Sum; Keep = $(if (-not $can) { Get-KeepReason $one }) }
  } | Sort-Object Cpu -Descending)
  $picked = @($script:Settings.Close)
  $apps = @($rows | Where-Object { -not $_.Keep -and ($_.Cpu -ge 0.1 -or $_.Name -in $picked) }) +   # picked apps always show, so they can be unticked
          @($picked | Where-Object { $_ -notin $rows.Name } | ForEach-Object { [pscustomobject]@{ Name = $_; Title = $_; Cpu = $null } })
  function Add-Head($Text) { [void]$LoadList.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $Text; FontSize = 16; FontWeight = 'SemiBold'; Margin = '0,14,0,4'; Foreground = '#7fb2ff' })) }
  if ($apps) { Add-Head 'You can close these' }
  foreach ($a in $apps) {
    $use = if ($null -eq $a.Cpu) { $(if ($Load) { 'not running' }) } else { '{0:N1}% CPU' -f $a.Cpu }
    $box = New-Check $a.Title "$($a.Name).exe" $a.Name $use $(if ($a.Cpu -ge 3) { '#ffb347' } else { '#9aa3ad' })
    $box.IsChecked = $a.Name -in $picked
    $box.Add_Click({ param($s)
      $script:Settings.Close = @($script:Settings.Close | Where-Object { $_ -ne $s.Tag }) + @(if ($s.IsChecked) { $s.Tag }); Write-Settings $script:Settings
      Log "Boost will $(if ($s.IsChecked) { 'now' } else { 'no longer' }) close $($s.Tag)." })
    [void]$LoadList.Children.Add($box)
  }
  $busy = @($rows | Where-Object { $_.Keep -and $_.Cpu -ge 1 } | Select-Object -First 8)
  if ($busy) { Add-Head 'Also busy, but leave these alone' }
  foreach ($b in $busy) {
    $row = New-Check $b.Title "$($b.Name).exe. $($b.Keep)" $null ('{0:N1}% CPU' -f $b.Cpu) '#9aa3ad'
    $panel = $row.Content; $row.Content = $null; $panel.Margin = '6,6'; [void]$LoadList.Children.Add($panel)   # same look, no tick box
  }
}
Show-Load
$BtnMeasure.Add_Click({
  try { Show-Load @(Invoke-Busy 'Checking CPU use (5 seconds)' $MeasureApps 5); Log 'CPU check finished. Check again with a game open to see what competes with it.' } catch { Log "CPU check failed: $_" }
})
$gameTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromSeconds(5) }
$gameTimer.Add_Tick({
  try {
    if (-not $script:Boosted -and (Restore-BoostPower)) { Log 'Power: put back your setting from before the last Boost.' }   # after a crash, a shutdown or time on battery
    $game = Get-RunningGame $script:GameNames
    if (-not $game) { $script:HoldOffUntilExit = $false }
    if (-not $script:Settings.AutoBoost) { return }
    if ($game -and -not $script:Boosted -and -not $script:HoldOffUntilExit) {
      Log "Game detected: $game - starting Boost."; Start-Boost; $script:AutoStarted = $true
      Notify 'Game Boost ON' "Detected $game. Boost turns off when you close it."
    } elseif (-not $game -and $script:Boosted -and $script:AutoStarted) {
      Log 'Game closed - stopping Boost.'; Stop-Boost; Notify 'Game Boost OFF' 'Game closed. Power and timer are back to normal.'
    }
  } catch { Log "Auto Boost error: $_" }
})
$gameTimer.Start()

$app.Add_SessionEnding({ if ($script:Boosted) { Stop-Boost } })   # shutting down mid-game

# ---- Install / start with Windows ----
# Installed copy lives in Program Files (admin-only), so the elevated logon task can't be hijacked by swapping the exe.
$InstallDir = Join-Path $env:ProgramFiles 'OpenTune'
$InstallExe = Join-Path $InstallDir 'OpenTune.exe'
$Shortcuts = (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\OpenTune.lnk'), (Join-Path ([Environment]::GetFolderPath('Desktop')) 'OpenTune.lnk')
function Install-App {
  if (-not $env:OPENTUNE_EXE) { throw 'Installing needs OpenTune.exe (run build.ps1, or use a release download).' }
  New-Item -ItemType Directory $InstallDir -Force | Out-Null
  if ($env:OPENTUNE_EXE -ne $InstallExe) {
    try { Copy-Item $env:OPENTUNE_EXE $InstallExe -Force } catch { throw 'The installed OpenTune is running (check the tray) - exit it first, then try again.' }
  }
  $sh = New-Object -ComObject WScript.Shell
  foreach ($l in $Shortcuts) { $s = $sh.CreateShortcut($l); $s.TargetPath = $InstallExe; $s.WorkingDirectory = $InstallDir; $s.Description = 'OpenTune gaming tune-up'; $s.Save() }
  Log "Installed to $InstallExe (Start menu + desktop shortcut)."
}
function Register-Startup {
  $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
  Register-ScheduledTask -TaskName 'OpenTune' -Force `
    -Action (New-ScheduledTaskAction -Execute $InstallExe -Argument '-Tray') `
    -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) `
    -Principal (New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest) `
    -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)) | Out-Null
}
$ChkStartup.IsChecked = [bool](Get-ScheduledTask -TaskName 'OpenTune' -ErrorAction SilentlyContinue)
$ChkStartup.Add_Click({
  try {
    if ($ChkStartup.IsChecked) { Install-App; Register-Startup; Log 'OpenTune will start with Windows in the tray.' }
    else { Unregister-ScheduledTask -TaskName 'OpenTune' -Confirm:$false -ErrorAction SilentlyContinue; Log 'OpenTune will no longer start with Windows.' }
  } catch { Log "Failed: $_"; $ChkStartup.IsChecked = -not $ChkStartup.IsChecked }
})
$BtnInstall.Add_Click({ try { Install-App } catch { Log "Install failed: $_" } })
$BtnUninstall.Add_Click({
  if (-not (Ask "Remove OpenTune's shortcuts, Start-with-Windows task and Program Files copy?`n`nYour tweaks stay as they are - use 'Undo all OpenTune changes' first if you want them reverted.")) { return }
  Unregister-ScheduledTask -TaskName 'OpenTune' -Confirm:$false -ErrorAction SilentlyContinue; $ChkStartup.IsChecked = $false
  foreach ($l in $Shortcuts) { Remove-Item $l -ErrorAction SilentlyContinue }
  if ($env:OPENTUNE_EXE -ne $InstallExe) { Remove-Item $InstallDir -Recurse -Force -ErrorAction SilentlyContinue; Log 'OpenTune uninstalled.' }
  else { Log "Uninstalled. Delete $InstallDir after you exit OpenTune (a running app can't delete itself)." }
})

# ---- Monitor tab ----
# Read in the background: these take over a second on some PCs and would freeze the window.
$monitor = [powershell]::Create().AddScript({
  param($Smi)
  $cpu = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction SilentlyContinue).PercentProcessorTime
  $pm = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -ErrorAction SilentlyContinue
  $gpu = $null
  if (Test-Path $Smi) {
    $n, $u, $t, $mu, $mt = "$(& $Smi --query-gpu=name,utilization.gpu,temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits | Select-Object -First 1)" -split ',\s*'
    if ($mt) { $gpu = '{0}  {1}%  {2} C  VRAM {3:N1}/{4:N1} GB' -f $n, $u, $t, ([double]$mu / 1024), ([double]$mt / 1024) }
  }
  if (-not $gpu) {
    $load = (Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction SilentlyContinue | Where-Object Name -like '*engtype_3D' | Measure-Object UtilizationPercentage -Sum).Sum
    $gpu = '{0}  {1}% (3D)' -f ((Get-CimInstance Win32_VideoController).Name -join ' + '), [math]::Min(100, [int]$load)
  }
  [pscustomobject]@{ Cpu = $cpu; Os = (Get-CimInstance Win32_OperatingSystem); Gpu = $gpu; Free = $pm.FreeAndZeroPageListBytes / 1GB
                     Standby = ($pm.StandbyCacheNormalPriorityBytes + $pm.StandbyCacheReserveBytes + $pm.StandbyCacheCoreBytes) / 1GB }
}).AddArgument("$env:SystemRoot\System32\nvidia-smi.exe")   # full path: this runs as admin, so never search PATH for it
$script:MonRun = $null
function Update-Monitor {
  if ($script:MonRun) {
    if (-not $script:MonRun.IsCompleted) { return }
    try {
      $d = @($monitor.EndInvoke($script:MonRun))[0]
      $up = (Get-Date) - $d.Os.LastBootUpTime
      $power = [Windows.Forms.SystemInformation]::PowerStatus
      $MonText.Text = ("CPU     {0} %`nRAM     {1:N1} / {2:N1} GB used   (free {3:N1} GB, standby cache {4:N1} GB)`nGPU     {5}`nTimer   {6:N2} ms`nPower   {7}`nBoost   {8}`nUptime  {9}d {10}h {11}m" -f $d.Cpu,
        (($d.Os.TotalVisibleMemorySize - $d.Os.FreePhysicalMemory) / 1MB), ($d.Os.TotalVisibleMemorySize / 1MB), $d.Free, $d.Standby, $d.Gpu, ([Boost]::QueryTimer() / 10000),
        $(if (Test-PluggedIn) { 'plugged in' } else { 'on battery, {0:P0} left' -f $power.BatteryLifePercent }),
        $(if ($script:Boosted) { 'ON' } else { 'off' }), $up.Days, $up.Hours, $up.Minutes)
    } catch { $MonText.Text = "Monitor error: $_" }
  }
  $script:MonRun = $monitor.BeginInvoke()
}
$monTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromSeconds(1) }
$monTimer.Add_Tick({ if ($win.IsVisible -and $Tabs.SelectedItem.Header -eq 'Monitor') { Update-Monitor } })   # nothing runs while you play
$Tabs.Add_SelectionChanged({ if ($Tabs.SelectedItem.Header -eq 'Monitor') { Update-Monitor } })
$monTimer.Start()

$hz = [Boost]::Displays() | ForEach-Object { [int]($_ -split '\|')[2] } | Sort-Object | Select-Object -Last 1
$TipText.Text = "Biggest in-game wins: NVIDIA Reflex / AMD Anti-Lag on, FPS cap about 3 below your screen's refresh rate$(if ($hz -gt 30) { " ($($hz - 3) on your $hz Hz screen)" }), G-Sync/FreeSync on, V-Sync off, no frame generation in competitive games."

Log 'OpenTune ready. Start with "Check PC". Your settings are backed up before any tweak.'
$me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
if ($Pc.UserName -and $Pc.UserName -ne $me) { Log "Note: OpenTune is running as $me, not $($Pc.UserName). Mouse, Start menu, recording and app changes only affect $me." }

# An error inside a button/timer handler is logged instead of killing the app (and Boost cleanup with it).
$app.Add_DispatcherUnhandledException({ param($s, $e)
  $e.Handled = $true
  if ($SelfTest) { $errors.Add("unhandled: $($e.Exception.Message)") } else { Log "Error: $($e.Exception.Message)" }
})

# ---------------- Self-test part 2: UI dry run (off-screen, touches nothing) ----------------
if ($SelfTest) {
  $script:Exiting = $true; $gameTimer.Stop()   # no close-to-tray, no auto boost during the dry run
  $win.ShowInTaskbar = $false; $win.ShowActivated = $false; $win.WindowStartupLocation = 'Manual'; $win.Left = -32000; $win.Top = -32000
  $script:step = 0
  $driver = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(700) }
  $driver.Add_Tick({ if ($script:step -lt $Tabs.Items.Count) { $Tabs.SelectedIndex = $script:step; $script:step++ } else { $driver.Stop(); $win.Close() } })
  $script:Settings.Close = @('NotRunningNow'); Show-Load $load
  Check (@($LoadList.Children | Where-Object { $_.Tag -eq 'NotRunningNow' -and $_.IsChecked }).Count -eq 1) 'a picked app that is not running can not be unticked'
  $Tabs.SelectedIndex = $Tabs.Items.Count - 1; $driver.Start()   # start on Monitor so it ticks, then walk every tab
  [void]$win.ShowDialog()
  [void][Boost]::SetTimer($true); $until = (Get-Date).AddSeconds(5)   # the window is gone now, like OpenTune in the tray
  while ((Get-Date) -lt $until) { Invoke-UiPump; Start-Sleep -Milliseconds 50 }
  Check ([Boost]::QueryTimer() -le [Boost]::FinestTimer()) "timer fell back to $([Boost]::QueryTimer() / 10000) ms while hidden"
  [void][Boost]::SetTimer($false)
  Check ($MonText.Text -notlike 'Monitor error*' -and $MonText.Text -ne 'Loading...') "monitor: $($MonText.Text)"
  Check ($HealthList.Children.Count -gt 0) 'Check PC tab did not render'
  Check (@($TweakList.Children | Where-Object { $_ -is [Windows.Controls.CheckBox] }).Count -eq @($Tweaks | Where-Object { Test-TweakFits $_ }).Count) 'Tweaks tab did not render'
  Check ($GameCount.Text -like 'Watching * games' -and $menu.Items.Count -eq 3 -and $win.Icon) 'Boost tab / tray menu / icon not set up'
  $notify.Dispose()
  if ($errors.Count) { $errors | ForEach-Object { Write-Host "FAIL $_" }; exit 1 }
  Write-Host "OK: $($Tweaks.Count) tweaks, sandbox apply/backup/revert passed, desktop and laptop power passed, closing apps passed, $($health.Count) health checks ran, every tab rendered."
  Write-Host "--- Health scan of this PC ---"
  $health | ForEach-Object { Write-Host ("{0,-5} {1}" -f $_.Level, $_.Title) }
  exit 0
}

$showTimer = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [TimeSpan]::FromMilliseconds(500) }
$showTimer.Add_Tick({ if ($script:ShowEvent.WaitOne(0)) { Show-Main } })
$showTimer.Start()
if ($Tray) { Log 'Started with Windows - waiting in the tray.' } else { Show-Main }
[void]$app.Run()

} catch {
  if ($SelfTest) { Write-Host "FAIL (crash): $_ at line $($_.InvocationInfo.ScriptLineNumber)"; exit 1 }
  if ($notify) { $notify.Dispose() }   # no ghost tray icon
  try { "[$(Get-Date -Format s)] $_ at line $($_.InvocationInfo.ScriptLineNumber)" | Add-Content (Join-Path $env:TEMP 'OpenTune-error.log') } catch {}
  [Windows.MessageBox]::Show("OpenTune hit an error and stopped:`n`n$_", 'OpenTune', 'OK', 'Error') | Out-Null
}
