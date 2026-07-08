<#
.SYNOPSIS
    Installs Dynatrace OneAgent on this Windows Server, unattended.

.DESCRIPTION
    Runs the two steps from the official Dynatrace docs:
      1. Download the installer from the Dynatrace deployment API.
      2. Run it silently with --quiet.
    It is idempotent: if OneAgent is already installed, it exits cleanly
    without reinstalling (the Windows installer does not support repair/modify).

    All progress is printed in clear, labelled stages so the GitHub Actions
    logs are easy to read.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$DtEnvUrl,
    [Parameter(Mandatory = $true)] [string]$InstallerToken,
    [Parameter(Mandatory = $true)] [string]$HostGroup,
    [string]$MonitoringMode = "fullstack",
    [string]$InstallerArch  = "x86"
)

$ErrorActionPreference = "Stop"
$ServiceName   = "Dynatrace OneAgent"
$InstallerPath = "C:\Windows\Temp\Dynatrace-OneAgent-Windows.exe"

# --- tiny logging helpers so every line is prefixed and easy to scan ---------
function Write-Step { param($m) Write-Host "`n========== $m ==========" -ForegroundColor Cyan }
function Write-Info { param($m) Write-Host "[INFO] $m" }
function Write-Ok   { param($m) Write-Host "[ OK ] $m" -ForegroundColor Green }
function Write-Warn { param($m) Write-Host "[WARN] $m" -ForegroundColor Yellow }
function Write-Err  { param($m) Write-Host "[FAIL] $m" -ForegroundColor Red }

# ---------------------------------------------------------------------------
Write-Step "Dynatrace OneAgent installation"
Write-Info "Target host    : $env:COMPUTERNAME"
Write-Info "Host group     : $HostGroup"
Write-Info "Monitoring mode: $MonitoringMode"
Write-Info "Dynatrace env  : $DtEnvUrl"

# ---------------------------------------------------------------------------
# Stage 1 — Idempotency check
# ---------------------------------------------------------------------------
Write-Step "Stage 1/4  Check if OneAgent is already installed"
$existing = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if ($existing) {
    Write-Ok "OneAgent is already installed (service status: $($existing.Status))."
    Write-Info "Skipping install. To reinstall, uninstall the existing OneAgent first."
    exit 0
}
Write-Info "OneAgent not found. Continuing with a fresh install."

# ---------------------------------------------------------------------------
# Stage 2 — Download installer
# ---------------------------------------------------------------------------
Write-Step "Stage 2/4  Download the installer"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$downloadUrl = "$DtEnvUrl/api/v1/deployment/installer/agent/windows/default/latest?arch=$InstallerArch&flavor=default"
Write-Info "Downloading from: $downloadUrl"
try {
    Invoke-WebRequest -Uri $downloadUrl `
        -Headers @{ Authorization = "Api-Token $InstallerToken" } `
        -OutFile $InstallerPath
}
catch {
    Write-Err "Download failed: $($_.Exception.Message)"
    Write-Info "Check the DT_ENV_URL and that the token has the 'InstallerDownload' scope."
    exit 1
}
$sizeMB = [math]::Round((Get-Item $InstallerPath).Length / 1MB, 1)
Write-Ok "Installer downloaded ($sizeMB MB) -> $InstallerPath"

# ---------------------------------------------------------------------------
# Stage 3 — Silent install
# ---------------------------------------------------------------------------
Write-Step "Stage 3/4  Install OneAgent (silent)"
$arguments = @(
    "--set-host-group=$HostGroup",
    "--set-monitoring-mode=$MonitoringMode",
    "--quiet"
)
Write-Info "Running: Dynatrace-OneAgent-Windows.exe $($arguments -join ' ')"
$proc = Start-Process -FilePath $InstallerPath -ArgumentList $arguments -Wait -PassThru
$code = $proc.ExitCode
Write-Info "Installer exit code: $code"

switch ($code) {
    0     { Write-Ok   "OneAgent installed successfully." }
    3010  { Write-Warn "OneAgent installed successfully, but a reboot is required (exit 3010)." }
    default {
        Write-Err "Installer failed with exit code $code."
        exit 1
    }
}

# ---------------------------------------------------------------------------
# Stage 4 — Verify + cleanup
# ---------------------------------------------------------------------------
Write-Step "Stage 4/4  Verify installation"
Start-Sleep -Seconds 5
$svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if ($svc) {
    Write-Ok "Service '$ServiceName' is present (status: $($svc.Status))."
}
else {
    Write-Warn "Service '$ServiceName' not visible yet; it may still be registering."
}

Remove-Item $InstallerPath -ErrorAction SilentlyContinue
Write-Info "Removed temporary installer file."

Write-Step "Done — OneAgent deployment finished"
exit 0
