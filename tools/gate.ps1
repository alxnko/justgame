# justgame gate suite runner.
#
# One command instead of eight hand-run Godot invocations. Suites run in
# parallel and the result is a compact table plus a real exit code.
#
#   powershell -File tools/gate.ps1              # import + all suites
#   powershell -File tools/gate.ps1 -Quick       # core logic only
#   powershell -File tools/gate.ps1 -NoImport    # skip reimport (warm cache)
#   powershell -File tools/gate.ps1 -WithBench   # add the performance benchmark
#
# Override the engine with $env:GODOT_BIN.
#
# Every suite uses an isolated user:// root suffixed with its process id, so
# concurrent runs (including several git worktrees) do not collide.
#
# A suite passes only when its exit code is 0, it printed no [FAIL], and it
# printed no SCRIPT ERROR. The boot suite additionally requires no ERROR: lines.
# Suites that print no summary at all are reported as failures rather than
# silently passing.

param(
    [switch]$Quick,
    [switch]$NoImport,
    [switch]$WithBench,
    [switch]$ForceImport
)

$ErrorActionPreference = "Stop"

$Godot = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { "C:\Godot\Godot_v4.7.2-stable_win64_console.exe" }
if (-not (Test-Path $Godot)) {
    Write-Host "Godot not found: $Godot" -ForegroundColor Red
    Write-Host 'Set $env:GODOT_BIN to the console executable.' -ForegroundColor Red
    exit 2
}

$root = (Get-Location).Path
if (-not (Test-Path (Join-Path $root "project.godot"))) {
    Write-Host "Run this from the repository root (project.godot not found)." -ForegroundColor Red
    exit 2
}

function New-Suite {
    param([string]$Name, [string[]]$Arguments, [string]$SummaryPattern)
    return [pscustomobject]@{ Name = $Name; Arguments = $Arguments; SummaryPattern = $SummaryPattern }
}

function Script-Args {
    param([string]$Name)
    return @("--headless", "--path", $root, "--script", "res://tools/$Name.gd")
}

## Order matters: batches are filled in list order, so the longest suites go
## first and the cheap ones pack into the tail. Booting the project only needs a
## few frames once every script and scene is compiled.
$suites = @()
if (-not $Quick) {
    $suites += New-Suite "ui_smoke" @("--headless", "--path", $root, "res://tools/ui_smoke.tscn") "UI Smoke Summary"
    $suites += New-Suite "app" @("--headless", "--path", $root, "res://tools/verify_app.tscn") "App Summary"
    $suites += New-Suite "media" (Script-Args "verify_media") "=== Summary"
    $suites += New-Suite "media_e2e" (Script-Args "verify_media_e2e") "=== Summary"
}
$suites += New-Suite "persistence" (Script-Args "verify_persistence") "=== Summary"
if (-not $Quick) {
    $suites += New-Suite "theme" (Script-Args "verify_theme") "=== Summary"
    $suites += New-Suite "components" (Script-Args "verify_components") "=== Summary"
}
$suites += New-Suite "dynamic" (Script-Args "verify_dynamic") "=== Summary"
$suites += New-Suite "flows" (Script-Args "verify_flows") "=== Summary"
$suites += New-Suite "rich_text" (Script-Args "verify_rich_text") "=== Summary"
$suites += New-Suite "boot" @("--headless", "--path", $root, "--quit-after", "10") ""
if ($WithBench) {
    $suites += New-Suite "bench" (Script-Args "bench_perf") "Benchmark Summary"
}

Write-Host ("justgame gates: {0} suites, {1} cores" -f $suites.Count, [Environment]::ProcessorCount) -ForegroundColor Cyan
$totalWatch = [System.Diagnostics.Stopwatch]::StartNew()

if (-not $NoImport) {
    ## Import only matters when assets or project settings changed. Scripts and
    ## scenes are loaded directly, so a warm cache can skip the whole 7-8s pass.
    $importedDir = Join-Path $root ".godot\imported"
    $assetNewest = [datetime]::MinValue
    foreach ($candidate in @((Join-Path $root "project.godot"), (Join-Path $root "export_presets.cfg"))) {
        if (Test-Path $candidate) {
            $stamp = (Get-Item $candidate).LastWriteTime
            if ($stamp -gt $assetNewest) { $assetNewest = $stamp }
        }
    }
    if (Test-Path (Join-Path $root "assets")) {
        $assetStamp = Get-ChildItem (Join-Path $root "assets") -Recurse -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($assetStamp -and $assetStamp.LastWriteTime -gt $assetNewest) { $assetNewest = $assetStamp.LastWriteTime }
    }
    ## Godot does not rewrite unchanged imports, so artefact timestamps are useless
## as a freshness signal. Hash the inputs we care about into a stamp file.
    $assetCount = 0
    if (Test-Path (Join-Path $root "assets")) {
        $assetCount = (Get-ChildItem (Join-Path $root "assets") -Recurse -File -ErrorAction SilentlyContinue |
            Measure-Object).Count
    }
    $signature = "{0}|{1}" -f $assetNewest.Ticks, $assetCount
    $stampFile = Join-Path $root ".godot\gate-import.stamp"
    $cachedSignature = if (Test-Path $stampFile) { (Get-Content $stampFile -Raw).Trim() } else { "" }
    if (-not $ForceImport -and $cachedSignature -eq $signature) {
        Write-Host "import skipped (no asset changes)" -ForegroundColor DarkGray
    } else {
        $importWatch = [System.Diagnostics.Stopwatch]::StartNew()
        $importOut = & $Godot --headless --path $root --import 2>&1
        $importCode = $LASTEXITCODE
        $importWatch.Stop()
        $importErrors = @($importOut | Select-String -Pattern "SCRIPT ERROR|Parse Error|ERROR:")
        if ($importCode -ne 0 -or $importErrors.Count -gt 0) {
            Write-Host ("import FAILED ({0:N1}s, exit {1})" -f $importWatch.Elapsed.TotalSeconds, $importCode) -ForegroundColor Red
            $importErrors | Select-Object -First 10 | ForEach-Object { Write-Host "  $($_.Line)" -ForegroundColor Red }
            exit 1
        }
        Write-Host ("import ok ({0:N1}s)" -f $importWatch.Elapsed.TotalSeconds) -ForegroundColor DarkGray
        Set-Content -Path $stampFile -Value $signature -NoNewline -Encoding ASCII
    }
} else {
    Write-Host "import skipped (-NoImport)" -ForegroundColor DarkGray
}

## Run in batches sized to the core count: launching nine Godot processes on
## four cores makes every suite slower and can starve the UI smoke run.
$limit = [Math]::Max(2, [Environment]::ProcessorCount)
$results = @()
for ($offset = 0; $offset -lt $suites.Count; $offset += $limit) {
    $last = [Math]::Min($offset + $limit - 1, $suites.Count - 1)
    $batch = @($suites[$offset..$last])
    $jobs = @()
    foreach ($suite in $batch) {
        $jobs += Start-Job -ArgumentList $Godot, $suite.Arguments, $root -ScriptBlock {
            param($exe, $arguments, $workingDirectory)
            Set-Location $workingDirectory
            $watch = [System.Diagnostics.Stopwatch]::StartNew()
            $output = & $exe @arguments 2>&1
            $watch.Stop()
            return [pscustomobject]@{
                Code    = $LASTEXITCODE
                Output  = ($output | Out-String)
                Seconds = $watch.Elapsed.TotalSeconds
            }
        }
    }
    Wait-Job $jobs | Out-Null
    foreach ($job in $jobs) { $results += ,(Receive-Job $job) }
    Remove-Job $jobs -Force
}

$failed = 0
$rows = @()
for ($index = 0; $index -lt $suites.Count; $index++) {
    $suite = $suites[$index]
    $result = $results[$index]
    $lines = @($result.Output -split "`r?`n")

    $summary = $null
    if (-not [string]::IsNullOrEmpty($suite.SummaryPattern)) {
        $summary = ($lines | Select-String -Pattern $suite.SummaryPattern | Select-Object -Last 1)
    }
    $scriptErrors = @($lines | Select-String -Pattern "SCRIPT ERROR|Parse Error")
    $failLines = @($lines | Select-String -Pattern "\[FAIL\]")

    $ok = ($result.Code -eq 0) -and ($scriptErrors.Count -eq 0) -and ($failLines.Count -eq 0)
    if ([string]::IsNullOrEmpty($suite.SummaryPattern) -eq $false -and $summary -eq $null) { $ok = $false }
    if ($summary -ne $null) {
        ## A suite that prints "0 passed" has not verified anything.
        if ($summary.Line -match '(\d+)\s+passed') {
            $passedCount = [int]$matches[1]
            $rowsDetail = $summary.Line
            if ($passedCount -le 0) { $ok = $false }
        }
    }
    if ($suite.Name -eq "boot") {
        $bootErrors = @($lines | Select-String -Pattern "ERROR:")
        $ok = ($result.Code -eq 0) -and ($scriptErrors.Count -eq 0) -and ($bootErrors.Count -eq 0)
    }
    if (-not $ok) { $failed++ }

    $rows += [pscustomobject]@{
        Suite   = $suite.Name
        Result  = if ($ok) { "PASS" } else { "FAIL" }
        Seconds = [math]::Round($result.Seconds, 1)
        Detail  = if ($summary) { $summary.Line.Trim() } else { "" }
    }
}

$totalWatch.Stop()
Write-Host ""
$rows | Sort-Object @{Expression = { if ($_.Result -eq "FAIL") { 0 } else { 1 } }}, @{Expression = "Seconds"; Descending = $true} |
    Format-Table -AutoSize | Out-String | Write-Host

if ($failed -gt 0) {
    for ($index = 0; $index -lt $suites.Count; $index++) {
        if ($rows[$index].Result -ne "FAIL") { continue }
        $lines = @($results[$index].Output -split "`r?`n")
        $interesting = @($lines | Select-String -Pattern "\[FAIL\]|SCRIPT ERROR|Parse Error|ERROR:")
        Write-Host "$($suites[$index].Name):" -ForegroundColor Red
        if ($interesting.Count -eq 0) {
            Write-Host "  no summary and no explicit error - exit code $($results[$index].Code)" -ForegroundColor Red
            $lines | Select-Object -Last 8 | ForEach-Object { Write-Host "  $_" -ForegroundColor DarkGray }
        } else {
            $interesting | Select-Object -First 8 | ForEach-Object { Write-Host "  $($_.Line.Trim())" -ForegroundColor Red }
        }
    }
    Write-Host ("`nGATES FAILED: {0} of {1} suites in {2:N1}s" -f $failed, $rows.Count, $totalWatch.Elapsed.TotalSeconds) -ForegroundColor Red
    exit 1
}

Write-Host ("GATES PASSED: {0} suites in {1:N1}s" -f $rows.Count, $totalWatch.Elapsed.TotalSeconds) -ForegroundColor Green
exit 0
