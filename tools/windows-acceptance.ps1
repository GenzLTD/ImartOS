#!/usr/bin/env powershell
<#
.SYNOPSIS
  Local acceptance runner for the device-link chain on Windows.

.DESCRIPTION
  Runs the repeatable, non-UI part of the acceptance:
    1. YeDall service health (auth / device / ai)
    2. Cross-repo device-link contract check (97 checks)
    3. GET /v1/device-link/result contract validation
    4. Optional device heartbeat read from a serial port

  Ble pairing / result rendering stays manual; this script only proves the
  machine-checkable half. Exit code is 0 when every executed check passes.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools/windows-acceptance.ps1

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools/windows-acceptance.ps1 -ComPort COM4 -ResetChip s3
#>
param(
    [string]$AuthBase = "http://127.0.0.1:3001",
    [string]$DeviceBase = "http://127.0.0.1:3002",
    [string]$AiBase = "http://127.0.0.1:3003",
    [string]$Python = "",
    [string]$AiPassportRepo = "",
    [string]$M5Repo = "",
    [string]$PlanetXRepo = "",
    [string]$ComPort = "",
    [ValidateSet("", "s3", "c3")]
    [string]$ResetChip = "",
    [string]$ReportPath = ""
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$repoRoot = Split-Path -Parent $PSScriptRoot
$results = New-Object System.Collections.ArrayList

function Resolve-RepoPath {
    param([string]$Path, [string]$DefaultRelative)
    if ($Path -ne "") {
        if ([System.IO.Path]::IsPathRooted($Path)) { return $Path }
        return [System.IO.Path]::GetFullPath((Join-Path $repoRoot $Path))
    }
    if ([System.IO.Path]::IsPathRooted($DefaultRelative)) { return $DefaultRelative }
    return [System.IO.Path]::GetFullPath((Join-Path $repoRoot $DefaultRelative))
}

function Add-Result {
    param([string]$Name, [bool]$Ok, [string]$Detail)
    $null = $results.Add([pscustomobject]@{ Name = $Name; Ok = $Ok; Detail = $Detail })
    $tag = if ($Ok) { "PASS" } else { "FAIL" }
    Write-Host ("[{0}] {1}: {2}" -f $tag, $Name, $Detail)
}

function Resolve-Python {
    if ($Python -ne "") { return $Python }
    $venv = "D:\esp\venv\Scripts\python.exe"
    if (Test-Path -LiteralPath $venv) { return $venv }
    return "python"
}

function Test-Health {
    param([string]$Name, [string]$Url)
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $Url -TimeoutSec 5
        Add-Result $Name ($response.StatusCode -eq 200) ("status=" + $response.StatusCode)
    } catch {
        Add-Result $Name $false $_.Exception.Message
    }
}

function Test-ResultEndpoint {
    $url = "$DeviceBase/v1/device-link/result?kind=jobfair.checkin&short_id=winauto"
    try {
        $response = Invoke-WebRequest -UseBasicParsing -Uri $url -TimeoutSec 5
        $stream = $response.RawContentStream
        if ($stream.CanSeek) { $stream.Position = 0 }
        $json = [System.Text.Encoding]::UTF8.GetString($stream.ToArray())
        $payload = $json | ConvertFrom-Json
        $problems = New-Object System.Collections.ArrayList
        if ($payload.kind -ne "jobfair.checkin") { $null = $problems.Add("kind") }
        if ($payload.status -notin @("ok", "fail")) { $null = $problems.Add("status") }
        if ($null -eq $payload.headline -or $payload.headline.Length -lt 1 -or $payload.headline.Length -gt 24) {
            $null = $problems.Add("headline")
        }
        if ($null -eq $payload.lines -or $payload.lines.Count -gt 3) {
            $null = $problems.Add("lines")
        } else {
            foreach ($line in $payload.lines) {
                if ($line.Length -gt 20) { $null = $problems.Add("line-length") }
            }
        }
        if ($payload.ttl_s -lt 30 -or $payload.ttl_s -gt 600) { $null = $problems.Add("ttl_s") }
        if ($problems.Count -eq 0) {
            Add-Result "result-api" $true ("headline=" + $payload.headline + " ttl=" + $payload.ttl_s)
        } else {
            Add-Result "result-api" $false ("contract violations: " + ($problems -join ","))
        }
    } catch {
        Add-Result "result-api" $false $_.Exception.Message
    }
}

function Test-Contract {
    param([string]$PythonExe, [string]$AiPath, [string]$M5Path, [string]$PlanetXPath)
    $checker = Join-Path $repoRoot "tools\check_device_link_contract.py"
    if (-not (Test-Path -LiteralPath $checker)) {
        Add-Result "contract" $false ("missing " + $checker)
        return
    }
    try {
        $output = & $PythonExe $checker --require-all `
            --repo ("ai-passport=" + $AiPath) `
            --repo ("m5=" + $M5Path) `
            --repo ("planetx=" + $PlanetXPath) 2>&1
        $exit = $LASTEXITCODE
        $tail = ($output | Select-Object -Last 1)
        Add-Result "contract" ($exit -eq 0) $tail
    } catch {
        Add-Result "contract" $false $_.Exception.Message
    }
}

function Read-Heartbeat {
    param([string]$Port, [string]$Chip)
    if ($Chip -ne "") {
        $reset = Join-Path $repoRoot "tools\esp_port_reset.py"
        & $script:PythonExe $reset $Port --chip $Chip | Out-Null
        Start-Sleep -Seconds 3
    }
    $reader = Join-Path $repoRoot "tools\read_serial_heartbeat.py"
    if (-not (Test-Path -LiteralPath $reader)) {
        Add-Result "device-heartbeat" $false ("missing " + $reader)
        return
    }
    $arguments = @($reader, $Port, "--seconds", "3")
    if ($Chip -eq "c3") {
        $arguments += "--dtr-low"
    }
    try {
        $buffer = & $script:PythonExe @arguments 2>&1 | Out-String
        if ($buffer -match "state=") {
            $line = ($buffer -split "`n" | Where-Object { $_ -match "state=" } | Select-Object -Last 1)
            Add-Result "device-heartbeat" $true ($Port + ": " + $line.Trim())
        } elseif ($buffer -match "passport_link|identity_app") {
            Add-Result "device-heartbeat" $true ($Port + ": AI Passport log")
        } else {
            Add-Result "device-heartbeat" $false ($Port + ": no heartbeat")
        }
    } catch {
        Add-Result "device-heartbeat" $false ($Port + ": " + $_.Exception.Message)
    }
}

$script:PythonExe = Resolve-Python
$aiPath = Resolve-RepoPath $AiPassportRepo "..\esp\projects\ai-passport-pilot"
$m5Path = Resolve-RepoPath $M5Repo "..\esp\projects\m5stack-cores3-lite"
$planetxPath = Resolve-RepoPath $PlanetXRepo "C:\ServBay\www\PlanetX-harmony"

Write-Host "device-link Windows acceptance"
Write-Host ("repo: " + $repoRoot)

Test-Health "health-auth" ($AuthBase + "/health")
Test-Health "health-device" ($DeviceBase + "/health")
Test-Health "health-ai" ($AiBase + "/health")
Test-ResultEndpoint
Test-Contract $script:PythonExe $aiPath $m5Path $planetxPath
if ($ComPort -ne "") {
    Read-Heartbeat $ComPort $ResetChip
}

$failed = @($results | Where-Object { -not $_.Ok }).Count
Write-Host ""
$results | Format-Table -AutoSize

if ($ReportPath -ne "") {
    $lines = New-Object System.Collections.ArrayList
    $null = $lines.Add("# device-link Windows acceptance")
    $null = $lines.Add("")
    $null = $lines.Add(("Generated: " + (Get-Date -Format "yyyy-MM-dd HH:mm:ss")))
    $null = $lines.Add("")
    $null = $lines.Add("| check | result | detail |")
    $null = $lines.Add("|---|---|---|")
    foreach ($item in $results) {
        $state = if ($item.Ok) { "PASS" } else { "FAIL" }
        $null = $lines.Add("| " + $item.Name + " | " + $state + " | " + $item.Detail + " |")
    }
    $null = $lines.Add("")
    $null = $lines.Add(("Summary: " + ($results.Count - $failed) + "/" + $results.Count + " passed"))
    $full = if ([System.IO.Path]::IsPathRooted($ReportPath)) { $ReportPath } else { Join-Path $repoRoot $ReportPath }
    $parent = Split-Path -Parent $full
    if ($parent -ne "" -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $lines | Out-File -FilePath $full -Encoding utf8
    Write-Host ("report: " + $full)
}

if ($failed -gt 0) {
    Write-Host ("FAILED: " + $failed + " check(s)")
    exit 1
}
Write-Host "ALL CHECKS PASSED"
exit 0
