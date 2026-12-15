<#
.SYNOPSIS
Black Day benchmark stand: two Release builds (A/B), or one build twice (A/A), on one save.

.DESCRIPTION
Runs each build -Runs times in the order A B B A A B ... (so warming up and throttling fall on
both builds alike). Every run is a new process with a fresh, empty user folder (APPDATA), so
the player's options, profiles and saves are never read or written. The game plays the
scenario's save copy, measures the battle and the day changes (src/core/bench/bench_run.gd)
and writes CSV files; then tools/bench/compare.py summarises them (when Python is found).
Details: docs/performance/WINDOWS_BENCH.md.

.EXAMPLE
# A/A: how much the stand itself scatters
.\tools\bench\windows\run.ps1 -BuildA D:\bench\main -BuildB D:\bench\main

.EXAMPLE
# A/B: the current main against a branch, both built with build.ps1
.\tools\bench\windows\run.ps1 -BuildA D:\bench\main -BuildB D:\bench\branch -Runs 5

.EXAMPLE
# Native defense on a clean campaign morning; never enables the native owner in A.
.\tools\bench\windows\run.ps1 -BuildA D:\bench\main -BuildB D:\bench\branch -NativeDefenseB

.EXAMPLE
# Fresh Ridge Pass, with the full C++ owner required in every B window
.\tools\bench\windows\run.ps1 -BuildA D:\bench\main -BuildB D:\bench\branch -NativeAssaultB
#>
[CmdletBinding()]
param(
    # Folder with BlackDay.exe (and bench-build.json from build.ps1), or the exe itself.
    [Parameter(Mandatory = $true)][string]$BuildA,
    # The second build; leave out (or give the same folder) for an A/A run.
    [string]$BuildB = '',
    [string]$Scenario = '',
    # Only B receives --experimental-native-assault. Use Ridge Pass by default and fail
    # the comparison if B cannot prove every measured C++ tick or runs are not matched.
    [switch]$NativeAssaultB,
    # Only B receives --experimental-native-defense. Default: Raven Keep day one.
    [switch]$NativeDefenseB,
    [ValidateRange(1, 50)][int]$Runs = 3,
    # Results folder; by default bench-results\<date-time> in the repository (git-ignored).
    [string]$Out = '',
    # Commits of the builds when there is no bench-build.json beside the exe.
    [string]$CommitA = '',
    [string]$CommitB = '',
    [ValidateRange(0, 600)][int]$CooldownSeconds = 15,
    [ValidateRange(1, 240)][int]$TimeoutMinutes = 45,
    # Keep the game's sound (by default a silent audio driver, the same in every run).
    [switch]$WithAudio,
    # Keep each run's user folder (logs, shader cache) under <Out>\profiles.
    [switch]$KeepProfiles,
    # Python for compare.py; found automatically when left out.
    [string]$Python = '',
    # Extra game arguments (after --) for B only: one experiment switch (FRAME_TRACE.md).
    [string[]]$ExtraB = @()
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path

function Resolve-Game([string]$path) {
    $item = Get-Item -LiteralPath $path
    if ($item.PSIsContainer) {
        foreach ($name in @('BlackDay.exe', 'BlackDay.x86_64')) {
            $candidate = Join-Path $item.FullName $name
            if (Test-Path -LiteralPath $candidate) { return $candidate }
        }
        throw "No BlackDay.exe in $path"
    }
    return $item.FullName
}

function Get-Commit([string]$exe, [string]$given) {
    if ($given) { return $given }
    $info = Join-Path (Split-Path $exe) 'bench-build.json'
    if (Test-Path -LiteralPath $info) {
        $data = Get-Content -LiteralPath $info -Raw | ConvertFrom-Json
        $commit = [string]$data.commit
        if ($data.dirty) { $commit += '-dirty' }
        return $commit
    }
    Write-Warning "No commit for $exe : pass -CommitA/-CommitB or build with build.ps1"
    return 'unknown'
}

function Quote([string]$text) {
    if ($text -match '[\s"]') { return '"' + ($text -replace '"', '\"') + '"' }
    return $text
}

function Find-Python {
    if ($Python) { return , @($Python) }
    foreach ($candidate in @(@('py', '-3'), @('python'), @('python3'))) {
        if (Get-Command $candidate[0] -ErrorAction SilentlyContinue) { return , $candidate }
    }
    return $null
}

function Save-Machine([string]$path) {
    $machine = [ordered]@{ created = (Get-Date).ToString('o') }
    if ($env:OS -eq 'Windows_NT') {
        $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
        $machine.cpu = $cpu.Name
        $machine.cores = $cpu.NumberOfCores
        $machine.threads = $cpu.NumberOfLogicalProcessors
        $machine.gpus = @(Get-CimInstance Win32_VideoController | ForEach-Object {
                "$($_.Name) (driver $($_.DriverVersion))" })
        $os = Get-CimInstance Win32_OperatingSystem
        $machine.os = "$($os.Caption) $($os.Version)"
        $machine.ram_gb = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
        $machine.power_plan = (powercfg /getactivescheme) -join ' '
        $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
        if ($battery) {
            $machine.on_battery = ($battery.BatteryStatus -eq 1)
            if ($machine.on_battery) { Write-Warning 'On battery: plug the laptop in for measurements' }
        }
    }
    else {
        $machine.os = [System.Runtime.InteropServices.RuntimeInformation]::OSDescription
    }
    $machine | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $path -Encoding UTF8
}

if ($NativeAssaultB -and $NativeDefenseB) {
    throw 'Choose exactly one native simulation mode for B.'
}
$strictNative = $NativeAssaultB -or $NativeDefenseB

$exeA = Resolve-Game $BuildA
$exeB = if ($BuildB) { Resolve-Game $BuildB } else { $exeA }

if (-not $Scenario) {
    $defaultScenario = if ($NativeAssaultB) { 'ridge_pass_day1.json' } else { 'raven_keep_day1.json' }
    $Scenario = Join-Path (Join-Path $PSScriptRoot '..\scenarios') $defaultScenario
}
$scenarioPath = (Resolve-Path -LiteralPath $Scenario).Path
$py = Find-Python
if ($strictNative -and -not $py) {
    throw 'Native A/B requires Python for the mandatory matched/C++ checks.'
}
$scenarioData = Get-Content -LiteralPath $scenarioPath -Raw | ConvertFrom-Json
$journal = $scenarioData.PSObject.Properties['journal']
$journalChecks = @()
if ($null -ne $journal) {
    if (-not $py) { throw 'Contact scenarios require Python to check their applied command journal.' }
    $orders = @($journal.Value.orders).Count
    $seed = [long]$journal.Value.seed
    if ($orders -lt 1 -or $seed -lt 1) { throw 'Expected a nonempty command journal with a positive seed.' }
    $journalChecks = @('--expect-journal-orders', "$orders", '--expect-battle-seed', "$seed")
}
$saveFile = [string]$scenarioData.save
if (-not [IO.Path]::IsPathRooted($saveFile)) {
    $saveFile = Join-Path (Split-Path $scenarioPath) $saveFile
}
$savePath = (Resolve-Path -LiteralPath $saveFile).Path
if ($strictNative) {
    $profile = Get-Content -LiteralPath $savePath -Raw | ConvertFrom-Json
    $campaign = ($profile.profile.battle | ConvertFrom-Json).state
    if ($NativeAssaultB -and ($campaign.story -ne 'ridge_pass' -or $campaign.expedition -ne $true -or $campaign.day -ne 1 -or $campaign.phase -ne 0)) {
        throw '-NativeAssaultB requires a fresh Ridge Pass day-one morning save.'
    }
    if ($NativeDefenseB -and (!$campaign.story -or $campaign.expedition -ne $false -or $campaign.day -lt 1 -or $campaign.phase -ne 0)) {
        throw '-NativeDefenseB requires a story defense morning save.'
    }
}
$scenarioHash = (Get-FileHash -LiteralPath $scenarioPath -Algorithm SHA256).Hash.ToLower()
$saveHash = (Get-FileHash -LiteralPath $savePath -Algorithm SHA256).Hash.ToLower()
if (-not $Out) { $Out = Join-Path $repo ('bench-results\' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
if ((Test-Path -LiteralPath $Out) -and (Get-ChildItem -LiteralPath $Out -Force | Select-Object -First 1)) {
    throw 'Use a new or empty results directory; do not overwrite existing results or profiles.'
}
New-Item -ItemType Directory -Force -Path $Out, (Join-Path $Out 'raw'), (Join-Path $Out 'logs') | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
Save-Machine (Join-Path $Out 'machine.json')
Copy-Item -LiteralPath $scenarioPath -Destination (Join-Path $Out 'scenario.json')
"B extra arguments: $($ExtraB -join ' ')" | Set-Content -LiteralPath (Join-Path $Out 'extra-b.txt') -Encoding UTF8

$builds = @{
    A = @{ exe = $exeA; commit = (Get-Commit $exeA $CommitA); sha = (Get-FileHash -LiteralPath $exeA -Algorithm SHA256).Hash.ToLower() }
    B = @{ exe = $exeB; commit = (Get-Commit $exeB $CommitB); sha = (Get-FileHash -LiteralPath $exeB -Algorithm SHA256).Hash.ToLower() }
}
if ($exeA -eq $exeB -and -not $strictNative) {
    Write-Host 'A/A run: both labels are the same build (the spread of the stand).'
}

# A B, B A, A B ...: each build gets the same share of first and second places.
$order = @()
for ($i = 1; $i -le $Runs; $i++) {
    if ($i % 2 -eq 1) { $order += , @('A', $i); $order += , @('B', $i) }
    else { $order += , @('B', $i); $order += , @('A', $i) }
}

$manifest = Join-Path $Out 'runs.csv'
'label,run,exe,exe_sha256,commit,exit_code,status,seconds,native_assault_opt_in,native_defense_opt_in,scenario_sha256,save_sha256,native_library_sha256' | Set-Content -LiteralPath $manifest -Encoding UTF8
$saved = @{ APPDATA = $env:APPDATA; LOCALAPPDATA = $env:LOCALAPPDATA; XDG_DATA_HOME = $env:XDG_DATA_HOME; XDG_CONFIG_HOME = $env:XDG_CONFIG_HOME }
$failed = 0
$step = 0
foreach ($item in $order) {
    $label, $run = $item
    $build = $builds[$label]
    $step++
    Write-Host ("[{0}/{1}] {2}-{3}: {4}" -f $step, $order.Count, $label, $run, $build.exe)
    $profileDir = Join-Path $Out "profiles\$label-$run"
    if (Test-Path -LiteralPath $profileDir) { throw "Run's clean profile already exists: $profileDir" }
    New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
    $log = Join-Path $Out "logs\$label-$run.log"
    $arguments = @()
    if (-not $WithAudio) { $arguments += @('--audio-driver', 'Dummy') }
    $arguments += @('--log-file', (Quote $log), '--',
        ('--bench=' + (Quote $scenarioPath)),
        ('--bench-out=' + (Quote (Join-Path $Out 'raw'))),
        "--bench-label=$label", "--bench-run=$run", ('--bench-commit=' + (Quote $build.commit)))
    $assaultOptIn = if ($NativeAssaultB -and $label -eq 'B') { 1 } else { 0 }
    $defenseOptIn = if ($NativeDefenseB -and $label -eq 'B') { 1 } else { 0 }
    if ($assaultOptIn) { $arguments += '--experimental-native-assault' }
    if ($defenseOptIn) { $arguments += '--experimental-native-defense' }
    if ($label -eq 'B') { $arguments += $ExtraB }
    $exeHash = (Get-FileHash -LiteralPath $build.exe -Algorithm SHA256).Hash.ToLower()
    if ($exeHash -ne $build.sha) { throw "Executable changed after the run was prepared: $($build.exe)" }
    $dll = Join-Path (Split-Path $build.exe) 'libblackday.windows.template_release.x86_64.dll'
    $dllHash = if (Test-Path -LiteralPath $dll -PathType Leaf) {
        (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash.ToLower()
    } else { '' }
    # The game finds its user folder through these: a fresh one, never the player's.
    $env:APPDATA = $profileDir
    $env:LOCALAPPDATA = $profileDir
    $env:XDG_DATA_HOME = $profileDir
    $env:XDG_CONFIG_HOME = $profileDir
    $started = Get-Date
    try {
        $process = Start-Process -FilePath $build.exe -ArgumentList ($arguments -join ' ') `
            -WorkingDirectory (Split-Path $build.exe) -PassThru
        $null = $process.Handle  # keeps ExitCode readable in Windows PowerShell 5.1
        if ($process.WaitForExit($TimeoutMinutes * 60 * 1000)) {
            $code = $process.ExitCode
            $status = if ($code -eq 0) { 'ok' } else { 'failed' }
        }
        else {
            $process.Kill()
            $code = -1
            $status = 'timeout'
        }
    }
    finally {
        foreach ($name in $saved.Keys) { Set-Item -Path "env:$name" -Value $saved[$name] }
    }
    $seconds = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
    $result = Join-Path $Out "raw\$label-$run.json"
    if ($status -eq 'ok' -and -not (Test-Path -LiteralPath $result)) { $status = 'no-result' }
    if ($status -ne 'ok') {
        $failed++
        Write-Warning "$label-$run ended with $status (exit $code); see $log"
    }
    ('{0},{1},"{2}",{3},{4},{5},{6},{7},{8},{9},{10},{11},{12}' -f $label, $run, $build.exe,
        $exeHash, $build.commit, $code, $status, $seconds, $assaultOptIn, $defenseOptIn, $scenarioHash, $saveHash, $dllHash) |
        Add-Content -LiteralPath $manifest -Encoding UTF8
    if (-not $KeepProfiles) { Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction SilentlyContinue }
    if ($step -lt $order.Count -and $CooldownSeconds -gt 0) { Start-Sleep -Seconds $CooldownSeconds }
}

if ($py) {
    $command = $py[0]
    $prefix = @($py | Select-Object -Skip 1)
    $strict = @()
    if ($strictNative) { $strict = @('--require-cpp', 'B', '--require-matched') }
    if ($NativeDefenseB) { $strict += @('--native-mode', 'defense') }
    $strict += $journalChecks
    & $command @prefix (Join-Path $repo 'tools\bench\compare.py') $Out @strict
    if ($LASTEXITCODE -ne 0) {
        if ($strictNative -or $journalChecks.Count -gt 0) {
            Write-Warning "Invalid strict benchmark pair; raw evidence: $Out"
            exit 2
        }
        Write-Warning 'compare.py failed'
    }
}
else {
    Write-Warning "Python not found: run  python tools\bench\compare.py `"$Out`"  elsewhere"
}
Write-Host "Results: $Out"
if ($failed -gt 0) { exit 1 }
