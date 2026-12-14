<#
.SYNOPSIS
Independent check of a Windows release ZIP of Black Day on clean, temporary profiles.

.DESCRIPTION
Takes the ZIP exactly as published (or as a candidate built for publication) and checks,
every launch in its own fresh user folder (APPDATA / LOCALAPPDATA), never the player's:

 1. the ZIP: SHA-256 and size against its windows-x64.json, exactly the three files;
 2. the game starts from the unpacked archive: version, release build, no script errors;
 3. the native DLL loads and the battle uses it (bench report: native_kernels_loaded and the
    measured battle's sim_separation), while a copy without the DLL still plays on GDScript;
 4. a battle: the bench run (src/core/bench/bench_run.gd) plays the scenario's save to the
    end of the battle and through the night into the next morning;
 5. save and load: the profile the game wrote in step 4 is a new file; a second launch, in
    another fresh folder, opens exactly that file and plays its battle;
 6. C++ mode: tools/bench/compare.py --require-cpp must reject the copy without the DLL;
    the build itself must pass it with -ExpectCpp (a candidate with the C++ siege) and is
    expected to fail it without (0.26.x: no full C++ ticks yet).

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
    [ValidateRange(5, 240)][int]$TimeoutMinutes = 40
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

# 4. Battle, day change and save: the bench run, the build and the copy without the DLL.
$benchOut = Join-Path $Out 'bench'
$stand = Join-Path $bench 'windows\run.ps1'
& $stand -BuildA $unpacked -BuildB $noDll -Scenario $Scenario -Runs 1 -Out $benchOut `
    -CommitA $Commit -CommitB "$Commit-nodll" -CooldownSeconds 0 -TimeoutMinutes $TimeoutMinutes `
    -KeepProfiles -Python $Python
$runs = @(Import-Csv -LiteralPath (Join-Path $benchOut 'runs.csv'))
$facts.runs = $runs
$reportA = Read-Json (Join-Path $benchOut 'raw\A-1.json')
$reportB = Read-Json (Join-Path $benchOut 'raw\B-1.json')
$battleA = Get-Battle $reportA
$battleB = Get-Battle $reportB
foreach ($label in @('A', 'B')) {
    $run = $runs | Where-Object { $_.label -eq $label } | Select-Object -First 1
    $what = if ($label -eq 'A') { 'the build' } else { 'the copy without the DLL' }
    $status = if ($run) { $run.status } else { 'missing' }
    $seconds = if ($run) { $run.seconds } else { '' }
    Check "battle, night and next morning played by $what" ($status -eq 'ok') "status $status, $seconds s"
    $errors = @(Get-Errors (Read-Log (Join-Path $benchOut "logs\$label-1.log")))
    Check "no script errors in the battle of $what" ($errors.Count -eq 0) (($errors | Select-Object -First 3) -join ' / ')
}
$metaA = Field $reportA 'meta'
$metaB = Field $reportB 'meta'
$facts.native = [ordered]@{
    build = [ordered]@{ loaded = (Field $metaA 'native_kernels_loaded'); version = (Field $metaA 'native_kernels_version')
        battle_class = (Field $metaA 'native_battle_class'); sim_path = (Field $battleA 'sim_path')
        sim_separation = (Field $battleA 'sim_separation'); sim_cpp_ticks = (Field $battleA 'sim_cpp_ticks')
        start_tick = (Field $battleA 'start_tick'); end_tick = (Field $battleA 'end_tick') }
    nodll = [ordered]@{ loaded = (Field $metaB 'native_kernels_loaded'); sim_path = (Field $battleB 'sim_path')
        sim_separation = (Field $battleB 'sim_separation'); sim_cpp_ticks = (Field $battleB 'sim_cpp_ticks') }
}
Check 'the DLL loads' ((Field $metaA 'native_kernels_loaded') -eq $true) "native_kernels_version $(Field $metaA 'native_kernels_version')"
Check 'the battle runs on the DLL' ((Field $battleA 'sim_separation') -eq 'cpp') "sim_path $(Field $battleA 'sim_path'), sim_separation $(Field $battleA 'sim_separation')"
Check 'without the DLL nothing native loads' ((Field $metaB 'native_kernels_loaded') -eq $false -and
    (Field $battleB 'sim_path') -eq 'gdscript') "sim_path $(Field $battleB 'sim_path')"

# 5. Save and load.
$scenarioData = Get-Content -LiteralPath $Scenario -Raw | ConvertFrom-Json
$originalSave = [string]$scenarioData.save
if (-not [System.IO.Path]::IsPathRooted($originalSave)) {
    $originalSave = Join-Path (Split-Path $Scenario) $originalSave
}
$written = Join-Path $benchOut "profiles\A-1\$userData\black-day-profile-benchrun.json"
$savedOk = Test-Path -LiteralPath $written
$savedSha = if ($savedOk) { Hash $written } else { '' }
$facts.save = [ordered]@{ original_sha256 = (Hash $originalSave); copied_sha256 = (Field $metaA 'save_sha256'); written_sha256 = $savedSha }
Check 'the game wrote its profile after the day change' ($savedOk -and $savedSha -ne (Hash $originalSave)) $savedSha
$reloadOut = Join-Path $Out 'reload'
if ($savedOk) {
    $copy = Join-Path $Out 'written-profile.json'
    Copy-Item -LiteralPath $written -Destination $copy
    $scenarioData.save = $copy
    $scenarioData.name = "$($scenarioData.name)_reload"
    $scenarioData.battle.measure_s = 10
    $reloadScenario = Join-Path $Out 'reload-scenario.json'
    $scenarioData | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $reloadScenario -Encoding UTF8
    $reloadLog = Join-Path $logs 'reload.log'
    $code = Start-Game $exe @('--audio-driver', 'Dummy', '--log-file', (Quote $reloadLog), '--',
        ('--bench=' + (Quote $reloadScenario)), ('--bench-out=' + (Quote (Join-Path $reloadOut 'raw'))),
        '--bench-label=R', '--bench-run=1', "--bench-commit=$Commit") (Join-Path $Out 'profiles\reload')
    $reload = Read-Json (Join-Path $reloadOut 'raw\R-1.json')
    $loaded = Field (Field $reload 'meta') 'save_sha256'
    $facts.reload = [ordered]@{ exit_code = $code; status = (Field $reload 'status'); reason = (Field $reload 'reason'); save_sha256 = $loaded }
    Check 'a new launch loads the written save and plays its battle' (
        $code -eq 0 -and (Field $reload 'status') -eq 'ok' -and $loaded -eq $savedSha) "exit $code, $(Field $reload 'status') $(Field $reload 'reason')"
    $errors = @(Get-Errors (Read-Log $reloadLog))
    Check 'no script errors after loading' ($errors.Count -eq 0) (($errors | Select-Object -First 3) -join ' / ')
}

# 6. C++ mode.
& $Python (Join-Path $bench 'compare.py') $benchOut --require-cpp A *> (Join-Path $logs 'require-cpp-A.txt')
$cppA = $LASTEXITCODE
& $Python (Join-Path $bench 'compare.py') $benchOut --require-cpp B *> (Join-Path $logs 'require-cpp-B.txt')
$cppB = $LASTEXITCODE
$facts.require_cpp = [ordered]@{ build = $cppA; nodll = $cppB
    build_text = (Read-Log (Join-Path $logs 'require-cpp-A.txt')).Trim()
    nodll_text = (Read-Log (Join-Path $logs 'require-cpp-B.txt')).Trim() }
if ($ExpectCpp) {
    Check 'C++ on every tick of the measured battle' ($cppA -eq 0) "compare.py --require-cpp exit $cppA"
}
else {
    Check 'no C++ siege claimed (not expected in this build)' ($cppA -eq 2) "compare.py --require-cpp exit $cppA"
}
Check 'the copy without the DLL fails the C++ check' ($cppB -eq 2) "compare.py --require-cpp exit $cppB"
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
if ($failed -gt 0) { exit 1 }
