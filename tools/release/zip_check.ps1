<#
.SYNOPSIS
Independent check of a Windows release ZIP of Black Day on clean, temporary profiles.

.DESCRIPTION
Takes the ZIP exactly as published (or as a candidate built for publication) and checks,
every launch in its own fresh user folder (APPDATA / LOCALAPPDATA), never the player's:

 1. the ZIP: SHA-256 and size against its windows-x64.json, exactly the three files;
 2. the game starts from the unpacked archive: version, release build, no script errors;
 3. a battle with the DLL: the bench run (src/core/bench/bench_run.gd) plays the scenario's
    save through the battle, the night and the next morning, in the smallest window the
    bench accepts (CI machines without a GPU draw in software); the DLL loads
    (native_kernels_loaded) and the battle uses it (sim_separation);
 4. save and load: the profile the game wrote stands at the next morning, and a new launch
    in another fresh folder opens exactly that file and its battle runs;
 5. a copy without the DLL plays the same run, on GDScript only;
 6. C++ mode: tools/bench/compare.py --require-cpp must reject the copy without the DLL
    because its battle ran on GDScript; the build itself must pass it with -ExpectCpp (a
    candidate with the C++ siege) and is expected to fail it without (0.26.x).

It reads the release channel nowhere and writes nothing outside -Out. Writes
<Out>\report.json and <Out>\report.md; exit code 1 if any check failed.

.EXAMPLE
.\tools\release\zip_check.ps1 -Zip stage\BlackDay-0.26.2-Windows-x64.zip `
    -Manifest stage\windows-x64.json -Out D:\zip-check -Commit fb8814a2
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Zip,
    # windows-x64.json written beside the ZIP by tools/release/windows_channel.py pack.
    [string]$Manifest = '',
    [Parameter(Mandatory = $true)][string]$Out,
    # tools\bench of the commit the ZIP was built from (stand, compare.py, scenarios, saves).
    [string]$Bench = (Join-Path $PSScriptRoot '..\bench'),
    [string]$Scenario = '',
    [string]$Commit = 'unknown',
    # The version the ZIP must report; by default the manifest's.
    [string]$Version = '',
    # The build must run every measured battle tick on C++ (a candidate with the C++ siege).
    [switch]$ExpectCpp,
    [string]$Python = 'python',
    [ValidateRange(5, 300)][int]$TimeoutMinutes = 200
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'
$bench = (Resolve-Path -LiteralPath $Bench).Path
if (-not $Scenario) { $Scenario = Join-Path $bench 'scenarios\raven_keep_day1.json' }
$Scenario = (Resolve-Path -LiteralPath $Scenario).Path
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
$logs = Join-Path $Out 'logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$checks = [System.Collections.Generic.List[object]]::new()
$facts = [ordered]@{ commit = $Commit; expect_cpp = [bool]$ExpectCpp }
$dllName = 'libblackday.windows.template_release.x86_64.dll'
$userData = 'Godot\app_userdata\Black Day'

function Check([string]$name, [bool]$ok, [string]$detail = '') {
    $checks.Add([ordered]@{ name = $name; ok = $ok; detail = $detail })
    $mark = if ($ok) { 'PASS' } else { 'FAIL' }
    Write-Host "$mark  $name  $detail"
}

function Hash([string]$path) {
    return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLower()
}

function Quote([string]$text) {
    if ($text -match '[\s"]') { return '"' + ($text -replace '"', '\"') + '"' }
    return $text
}

# What lies in the player's own user folder: the same before and after the check.
$playerFolder = Join-Path $env:APPDATA $userData
function Get-PlayerFiles {
    if (-not (Test-Path -LiteralPath $playerFolder)) { return '<none>' }
    return (Get-ChildItem -LiteralPath $playerFolder -Recurse -File | ForEach-Object {
            "$($_.FullName)|$($_.Length)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n"
}
$playerBefore = Get-PlayerFiles

# One launch in a fresh user folder; returns the exit code (-1 on timeout).
function Start-Game([string]$exe, [string[]]$arguments, [string]$profileDir) {
    if (Test-Path -LiteralPath $profileDir) { throw "profile folder already exists: $profileDir" }
    New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
    $saved = @{ APPDATA = $env:APPDATA; LOCALAPPDATA = $env:LOCALAPPDATA }
    $env:APPDATA = $profileDir
    $env:LOCALAPPDATA = $profileDir
    try {
        $process = Start-Process -FilePath $exe -ArgumentList ($arguments -join ' ') `
            -WorkingDirectory (Split-Path $exe) -PassThru
        $null = $process.Handle  # keeps ExitCode readable in Windows PowerShell 5.1
        if ($process.WaitForExit($TimeoutMinutes * 60 * 1000)) { return $process.ExitCode }
        $process.Kill()
        return -1
    }
    finally {
        foreach ($name in $saved.Keys) { Set-Item -Path "env:$name" -Value $saved[$name] }
    }
}

function Read-Log([string]$path) {
    if (Test-Path -LiteralPath $path) { return Get-Content -LiteralPath $path -Raw }
    return ''
}

function Get-Errors([string]$text) {
    return @($text -split "`r?`n" | Where-Object { $_ -match 'SCRIPT ERROR|Parse Error|ERROR:' })
}

function Read-Json([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    return Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
}

function Get-Battle($report) {
    if ($null -eq $report) { return $null }
    return @($report.segments | Where-Object { $_.kind -eq 'battle' }) | Select-Object -First 1
}

function Field($object, [string]$name) {
    if ($null -eq $object) { return $null }
    $property = $object.PSObject.Properties[$name]
    if ($null -eq $property) { return $null }
    return $property.Value
}

# 1. The ZIP itself.
$zipItem = Get-Item -LiteralPath $Zip
$zipSha = Hash $zipItem.FullName
$facts.zip = [ordered]@{ name = $zipItem.Name; size = $zipItem.Length; sha256 = $zipSha }
if ($Manifest) {
    $channel = Get-Content -LiteralPath $Manifest -Raw | ConvertFrom-Json
    $facts.manifest = $channel
    Check 'ZIP matches windows-x64.json' (($channel.sha256 -eq $zipSha) -and
        ([int64]$channel.size -eq $zipItem.Length)) "$($channel.version) $($channel.sha256)"
    if (-not $Version) { $Version = [string]$channel.version }
}
$facts.version_expected = $Version
$unpacked = Join-Path $Out 'unpacked'
if (Test-Path -LiteralPath $unpacked) { throw "$unpacked exists: give a fresh -Out" }
Expand-Archive -LiteralPath $zipItem.FullName -DestinationPath $unpacked
$files = @(Get-ChildItem -LiteralPath $unpacked -Recurse -File | Sort-Object Name)
$facts.files = @($files | ForEach-Object {
        [ordered]@{ name = $_.FullName.Substring($unpacked.Length + 1); size = $_.Length; sha256 = (Hash $_.FullName) } })
$names = @($files | ForEach-Object { $_.FullName.Substring($unpacked.Length + 1) }) -join ', '
Check 'archive holds exactly the exe, the DLL and the updater' (
    $names -eq "BlackDay.exe, BlackDayUpdater.exe, $dllName") $names
$exe = Join-Path $unpacked 'BlackDay.exe'

# 2. Start from the unpacked archive.
$bootLog = Join-Path $logs 'boot.log'
$bootProfile = Join-Path $Out 'profiles\boot'
$code = Start-Game $exe @('--headless', '--audio-driver', 'Dummy', '--quit-after', '300',
    '--log-file', (Quote $bootLog)) $bootProfile
$text = Read-Log $bootLog
$line = [regex]::Match($text, 'Black Day (\S+) \| Godot ([^|]+)\| (\w+) \| debug=(\w+)')
$facts.boot = [ordered]@{ exit_code = $code; line = $line.Value }
Check 'starts from the unpacked archive' ($code -eq 0 -and $line.Success) "exit $code; $($line.Value)"
Check "reports version $Version, Windows, release build" ($line.Success -and
    $line.Groups[1].Value -eq $Version -and $line.Groups[3].Value -eq 'Windows' -and
    $line.Groups[4].Value -eq 'false') $line.Value
$errors = @(Get-Errors $text)
Check 'no script errors at start' ($errors.Count -eq 0) (($errors | Select-Object -First 3) -join ' / ')
Check 'start wrote only into its temporary folder' (
    Test-Path -LiteralPath (Join-Path $bootProfile $userData)) (Join-Path $bootProfile $userData)

# 3. A copy without the DLL.
$noDll = Join-Path $Out 'nodll'
Copy-Item -LiteralPath $unpacked -Destination $noDll -Recurse
Remove-Item -LiteralPath (Join-Path $noDll $dllName)

# The scenario as given, in the smallest window the bench accepts (CI machines draw in
# software) and with room for a slow machine; a short variant ends after the measured window.
$scenarioData = Get-Content -LiteralPath $Scenario -Raw | ConvertFrom-Json
$originalSave = [string]$scenarioData.save
if (-not [System.IO.Path]::IsPathRooted($originalSave)) {
    $originalSave = Join-Path (Split-Path $Scenario) $originalSave
}
$originalSave = (Resolve-Path -LiteralPath $originalSave).Path
function Write-Scenario([string]$name, [string]$save, [bool]$short) {
    $data = Get-Content -LiteralPath $Scenario -Raw | ConvertFrom-Json
    $data.name = "$($data.name)_$name"
    $data.save = $save
    $data.window = @(640, 360)
    $data.max_s = 14400
    $data.finish.max_s = if ($short) { 10 } else { 7200 }
    $data.day_change.switch_max_s = 600
    if ($short) { $data.battle.measure_s = 10 }
    $path = Join-Path $Out "scenario-$name.json"
    $data | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $path -Encoding UTF8
    return $path
}

# One bench run (src/core/bench/bench_run.gd) of $exe in a fresh folder, as run.ps1 does.
$benchOut = Join-Path $Out 'bench'
$manifest = Join-Path $benchOut 'runs.csv'
New-Item -ItemType Directory -Force -Path (Join-Path $benchOut 'raw'), (Join-Path $benchOut 'logs') | Out-Null
'label,run,exe,exe_sha256,commit,exit_code,status,seconds' | Set-Content -LiteralPath $manifest -Encoding UTF8
function Invoke-Bench([string]$label, [string]$exe, [string]$scenarioPath, [string]$commit) {
    $log = Join-Path $benchOut "logs\$label-1.log"
    $started = Get-Date
    $code = Start-Game $exe @('--audio-driver', 'Dummy', '--log-file', (Quote $log), '--',
        ('--bench=' + (Quote $scenarioPath)), ('--bench-out=' + (Quote (Join-Path $benchOut 'raw'))),
        "--bench-label=$label", '--bench-run=1', ('--bench-commit=' + (Quote $commit))) (
        Join-Path $benchOut "profiles\$label-1")
    $seconds = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
    $status = if ($code -eq 0) { 'ok' } elseif ($code -eq -1) { 'timeout' } else { 'failed' }
    ('{0},1,"{1}",{2},{3},{4},{5},{6}' -f $label, $exe, (Hash $exe), $commit, $code, $status, $seconds) |
        Add-Content -LiteralPath $manifest -Encoding UTF8
    $report = Read-Json (Join-Path $benchOut "raw\$label-1.json")
    return [ordered]@{ label = $label; exit_code = $code; seconds = $seconds; report = $report
        battle = (Get-Battle $report); meta = (Field $report 'meta'); log = $log
        status = (Field $report 'status'); reason = (Field $report 'reason') }
}

function Summary($run) {
    $b = $run.battle
    return [ordered]@{ exit_code = $run.exit_code; seconds = $run.seconds; status = $run.status; reason = $run.reason
        native_kernels_loaded = (Field $run.meta 'native_kernels_loaded'); native_kernels_version = (Field $run.meta 'native_kernels_version')
        native_battle_class = (Field $run.meta 'native_battle_class'); renderer = (Field $run.meta 'gpu'); window = (Field $run.meta 'window')
        save_sha256 = (Field $run.meta 'save_sha256'); battle_start_tick = (Field $b 'start_tick'); battle_end_tick = (Field $b 'end_tick')
        sim_path = (Field $b 'sim_path'); sim_separation = (Field $b 'sim_separation'); sim_cpp_ticks = (Field $b 'sim_cpp_ticks') }
}

# A battle window was measured: the save opened at its morning and the battle ran.
function Played($run) {
    return $null -ne $run.battle -and [int](Field $run.battle 'end_tick') -gt [int](Field $run.battle 'start_tick')
}

# 4. Battle, night and the next morning with the DLL.
$full = Write-Scenario 'full' $originalSave $false
$a = Invoke-Bench 'A' $exe $full $Commit
$facts.build_run = Summary $a
Check 'battle, night and next morning played' ($a.exit_code -eq 0 -and $a.status -eq 'ok') "exit $($a.exit_code), $($a.status) $($a.reason), $($a.seconds) s"
$errors = @(Get-Errors (Read-Log $a.log))
Check 'no script errors in the battle' ($errors.Count -eq 0) (($errors | Select-Object -First 3) -join ' / ')
Check 'the DLL loads' ((Field $a.meta 'native_kernels_loaded') -eq $true) "native_kernels_version $(Field $a.meta 'native_kernels_version')"
Check 'the battle runs on the DLL' ((Field $a.battle 'sim_separation') -eq 'cpp') "sim_path $(Field $a.battle 'sim_path'), sim_separation $(Field $a.battle 'sim_separation')"

# 5. Save and load: the profile the game wrote stands at the next morning; a new launch opens it.
function Get-Day([string]$path) {
    $story = (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json).profile
    $state = ($story.battle | ConvertFrom-Json).state
    return @([int]$state.day, [int]$state.phase)
}
$written = Join-Path $benchOut "profiles\A-1\$userData\black-day-profile-benchrun.json"
$before = Get-Day $originalSave
$after = if (Test-Path -LiteralPath $written) { Get-Day $written } else { @(-1, -1) }
$savedSha = if (Test-Path -LiteralPath $written) { Hash $written } else { '' }
$facts.save = [ordered]@{ original = [ordered]@{ sha256 = (Hash $originalSave); day = $before[0]; phase = $before[1] }
    written = [ordered]@{ sha256 = $savedSha; day = $after[0]; phase = $after[1] } }
Check 'the game saved the next morning' ($after[0] -eq $before[0] + 1 -and $after[1] -eq 0) (
    "day $($before[0]) -> $($after[0]), phase $($after[1]) (0 = morning)")
if ($savedSha) {
    $copy = Join-Path $Out 'written-profile.json'
    Copy-Item -LiteralPath $written -Destination $copy
    $r = Invoke-Bench 'R' $exe (Write-Scenario 'reload' $copy $true) $Commit
    $facts.reload_run = Summary $r
    Check 'a new launch loads that save and its battle runs' (
        (Played $r) -and (Field $r.meta 'save_sha256') -eq $savedSha) (
        "ticks $(Field $r.battle 'start_tick')..$(Field $r.battle 'end_tick'), $($r.status) $($r.reason)")
    $errors = @(Get-Errors (Read-Log $r.log))
    Check 'no script errors after loading' ($errors.Count -eq 0) (($errors | Select-Object -First 3) -join ' / ')
}

# 6. The copy without the DLL: the same full run, on GDScript only.
$b = Invoke-Bench 'B' (Join-Path $noDll 'BlackDay.exe') $full "$Commit-nodll"
$facts.nodll_run = Summary $b
Check 'the copy without the DLL plays battle, night and morning' ($b.exit_code -eq 0 -and $b.status -eq 'ok') "exit $($b.exit_code), $($b.status) $($b.reason), $($b.seconds) s"
$errors = @(Get-Errors (Read-Log $b.log))
Check 'no script errors without the DLL' ($errors.Count -eq 0) (($errors | Select-Object -First 3) -join ' / ')
Check 'without the DLL nothing native loads' ((Field $b.meta 'native_kernels_loaded') -eq $false -and
    (Field $b.battle 'sim_path') -eq 'gdscript') "sim_path $(Field $b.battle 'sim_path')"

# 7. C++ mode: compare.py --require-cpp on the measured battles.
& $Python (Join-Path $bench 'compare.py') $benchOut --require-cpp A *> (Join-Path $logs 'require-cpp-A.txt')
$cppA = $LASTEXITCODE
& $Python (Join-Path $bench 'compare.py') $benchOut --require-cpp B *> (Join-Path $logs 'require-cpp-B.txt')
$cppB = $LASTEXITCODE
$textA = (Read-Log (Join-Path $logs 'require-cpp-A.txt')).Trim()
$textB = (Read-Log (Join-Path $logs 'require-cpp-B.txt')).Trim()
$facts.require_cpp = [ordered]@{ build = $cppA; build_text = $textA; nodll = $cppB; nodll_text = $textB }
if ($ExpectCpp) {
    Check 'C++ on every tick of the measured battle' ($cppA -eq 0) "exit $cppA $textA"
}
else {
    Check 'no C++ siege claimed (not expected in this build)' ($cppA -eq 2) "exit $cppA $textA"
}
Check 'the copy without the DLL fails the C++ check: its battle is GDScript' (
    $cppB -eq 2 -and $textB -match 'expected cpp, got gdscript') "exit $cppB $textB"
Check "the player's own user folder untouched" ((Get-PlayerFiles) -eq $playerBefore) $playerFolder

# Report.
$failed = @($checks | Where-Object { -not $_.ok }).Count
$facts.checks = $checks
$facts.failed = $failed
$facts | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Out 'report.json') -Encoding UTF8
$md = [System.Collections.Generic.List[string]]::new()
$md.Add("# Windows ZIP check: $($zipItem.Name)")
$md.Add('')
$md.Add("- SHA-256: ``$zipSha``, $($zipItem.Length) bytes; version $Version; commit $Commit")
foreach ($file in $facts.files) { $md.Add("- $($file.name): $($file.size) bytes, ``$($file.sha256)``") }
$md.Add('')
$md.Add('| Check | Result | Detail |')
$md.Add('| --- | --- | --- |')
foreach ($check in $checks) {
    $mark = if ($check.ok) { 'pass' } else { '**FAIL**' }
    $md.Add("| $($check.name) | $mark | $(($check.detail -replace '\|', '/') -replace '\r?\n', ' ') |")
}
$md | Set-Content -LiteralPath (Join-Path $Out 'report.md') -Encoding UTF8
if ($env:GITHUB_STEP_SUMMARY) { $md | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding UTF8 }
Write-Host "$($checks.Count - $failed) of $($checks.Count) checks passed; report: $Out\report.md"
# The last native command (compare.py, expected to refuse) must not become the exit code.
if ($failed -gt 0) { exit 1 }
exit 0
