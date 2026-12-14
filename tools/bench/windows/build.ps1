<#
.SYNOPSIS
Exports a Windows Release build of a Black Day checkout for the benchmark stand.

.DESCRIPTION
Imports the project, exports the "Windows" preset with --export-release and writes
bench-build.json beside BlackDay.exe: the commit (and whether the checkout had uncommitted
changes), the game version, the Godot version and whether the native library came along.
run.ps1 reads the commit from that file. Needs Godot 4.7.2 and its export templates.
Details: docs/performance/WINDOWS_BENCH.md.

.EXAMPLE
git worktree add D:\bench\src-main origin/main
.\tools\bench\windows\build.ps1 -Checkout D:\bench\src-main -Out D:\bench\main
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Checkout,
    [Parameter(Mandatory = $true)][string]$Out,
    [string]$Godot = 'godot'
)

Set-StrictMode -Version 3
$ErrorActionPreference = 'Stop'
$source = (Resolve-Path -LiteralPath $Checkout).Path
$commit = (git -C $source rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw "$source is not a git checkout" }
$dirty = [bool](git -C $source status --porcelain --untracked-files=no)
if ($dirty) { Write-Warning "$source has uncommitted changes: the build is marked dirty" }
$project = Get-Content -LiteralPath (Join-Path $source 'project.godot') -Raw
$version = if ($project -match '(?m)^config/version="([^"]+)"') { $Matches[1] } else { 'unknown' }
$engine = (& $Godot --version | Select-Object -First 1).Trim()

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
$exe = Join-Path $Out 'BlackDay.exe'
& $Godot --headless --path $source --import --quiet
if ($LASTEXITCODE -ne 0) { throw 'Godot import failed' }
& $Godot --headless --path $source --export-release Windows $exe
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)) { throw 'Windows export failed' }

$dll = Join-Path $Out 'libblackday.windows.template_release.x86_64.dll'
$native = Test-Path -LiteralPath $dll
if (-not $native) { Write-Warning 'No native library beside the exe: this build runs the GDScript reference only' }
$info = [ordered]@{
    commit = $commit
    dirty = $dirty
    version = $version
    godot = $engine
    built = (Get-Date).ToString('o')
    native_library = $native
    native_library_sha256 = if ($native) { (Get-FileHash -LiteralPath $dll -Algorithm SHA256).Hash.ToLower() } else { '' }
    exe_sha256 = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLower()
}
$info | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Out 'bench-build.json') -Encoding UTF8
Write-Host "Built $version ($commit) into $Out"
