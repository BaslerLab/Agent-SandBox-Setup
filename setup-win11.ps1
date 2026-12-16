<#
.SYNOPSIS
Educational guided installer for the Windows 11 + Ubuntu WSL2 Rootless Podman sandbox (Golden Path).
Explains why each security boundary exists, asks [Y/n] confirmation, and supports -DryRun.
.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File .\setup-win11.ps1
#>
param(
    [string]$Distro = "",
    [switch]$DryRun,
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Confirm-Step {
    param([string]$PromptText)
    if ($DryRun) {
        Write-Host "[DryRun] Would ask: $PromptText" -ForegroundColor DarkCyan
        return $true
    }
    $ans = Read-Host "$PromptText [Y/n]"
    return (-not $ans -or $ans.Trim().ToLower() -in @("y", "yes"))
}

function Show-StepHeader {
    param([int]$StepNum, [string]$Title, [string]$WhyText)
    Write-Host ""
    Write-Host "=== Step $StepNum/5: $Title ===" -ForegroundColor Cyan
    Write-Host "  WHY THIS MATTERS: $WhyText" -ForegroundColor DarkGray
}

# Detect WSL2 Ubuntu distribution cleanly
if (-not $Distro) {
    $rawList = & wsl.exe -l -q 2>$null
    if ($LASTEXITCODE -eq 0 -and $rawList) {
        $cleaned = $rawList | ForEach-Object { ($_ -replace "`0", "").Trim() } | Where-Object { $_ }
        $Distro = ($cleaned | Where-Object { $_ -match '^Ubuntu' } | Select-Object -First 1)
    }
}
if (-not $Distro) {
    Write-Host "Ubuntu WSL2 was not detected on this PC." -ForegroundColor Yellow
    Write-Host "Run this ONCE in Windows PowerShell (Run as Administrator), reboot if prompted, create your Linux user, then re-run this script:"
    Write-Host "  wsl --install -d Ubuntu" -ForegroundColor Green
    exit 1
}
Write-Host "Target WSL2 distro: $Distro"

# ---------------------------------------------------------------------------
# Step 1/5: Verify WSL2 isolation (automount=false, interop=false, rootless Podman)
# ---------------------------------------------------------------------------
Show-StepHeader 1 "Isolate WSL2 (Hide C:\) & Verify Rootless Podman" "Disabling [automount] and [interop] in /etc/wsl.conf guarantees prompt-injected code inside Linux can never read C:\Users or launch Windows .exe programs."

$s1Out = ((& wsl.exe -d $Distro -- sh -c 'mountpoint -q /mnt/c && echo MNT_C=yes || echo MNT_C=no; p1=$(ps -p 1 -o comm=); case $p1 in systemd) echo SYSTEMD=yes;; *) echo SYSTEMD=no;; esac; command -v podman >/dev/null && echo PODMAN=$(podman info --format {{.Host.Security.Rootless}}) || echo PODMAN=missing; command -v setfacl >/dev/null && echo ACL=yes || echo ACL=no') -join "`n")
Write-Host "  Current checks:`n$s1Out"

if ($s1Out -match 'MNT_C=yes' -or $s1Out -match 'SYSTEMD=no' -or $s1Out -match 'PODMAN=missing' -or $s1Out -notmatch 'PODMAN=true') {
    Write-Host ""
    Write-Host "Action needed inside your Ubuntu WSL2 terminal (requires your Linux sudo password):" -ForegroundColor Yellow
    Write-Host "  1. Check '[ -f /etc/wsl.conf ] && cat /etc/wsl.conf' first so [boot] is not duplicated."
    Write-Host "  2. Ensure /etc/wsl.conf sets: [boot] systemd=true, [automount] enabled=false, [interop] enabled=false & appendWindowsPath=false."
    Write-Host "  3. Run: sudo apt-get update && sudo apt-get install -y podman openssh-client acl"
    Write-Host "  4. Back in PowerShell, run: wsl --shutdown   (restarts WSL2 cleanly), then re-run .\setup-win11.ps1"
    if (-not $DryRun) { exit 2 }
} else {
    Write-Host "  [OK] C:\ is hidden, systemd is active, and rootless Podman is ready." -ForegroundColor Green
}

# ---------------------------------------------------------------------------
# Step 2/5: Check optional NVIDIA GPU & CDI
# ---------------------------------------------------------------------------
Show-StepHeader 2 "Check Optional NVIDIA GPU (CDI)" "Containers get full RTX CUDA via WSL2 /dev/dxg + CDI (/etc/cdi/nvidia.yaml). If you have no NVIDIA GPU, USE_GPU=auto automatically switches to CPU-only."

$hasWinGpu = $false
try {
    & nvidia-smi 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $hasWinGpu = $true }
} catch { }

if ($hasWinGpu) {
    $hasCdi = ((& wsl.exe -d $Distro -- sh -c '[ -f /etc/cdi/nvidia.yaml ] || [ -f ~/.config/cdi/nvidia.yaml ] && echo yes || echo no') -join "").Trim()
    if ($hasCdi -eq "yes") {
        Write-Host "  [OK] Windows NVIDIA GPU and WSL2 CDI spec detected." -ForegroundColor Green
    } else {
        Write-Host "  NVIDIA GPU detected on Windows, but /etc/cdi/nvidia.yaml is not generated in $Distro yet." -ForegroundColor Yellow
        Write-Host "  Install nvidia-container-toolkit in Ubuntu WSL2 (Step 2 in START_HERE.md), or continue CPU-only via USE_GPU=auto."
        if (-not (Confirm-Step "Continue setup now (will run CPU-only until CDI is generated)?")) { exit 0 }
    }
} else {
    Write-Host "  [INFO] No NVIDIA GPU detected on Windows — USE_GPU=auto will configure CPU-only cleanly."
}

# ---------------------------------------------------------------------------
# Step 3/5: Stage recipe files cleanly (no C:\ mounts) & build image
# ---------------------------------------------------------------------------
Show-StepHeader 3 "Stage Recipe Files & Build Image" "We stream the small recipe files into Ubuntu WSL2 via tar over standard I/O (zero /mnt/c needed) and build the disposable OS image."

if (Confirm-Step "Copy recipe files to ~/agent-sandbox in $Distro and run check + build?") {
    if ($DryRun) {
        Write-Host "[DryRun] wsl -d $Distro -- mkdir -p ~/agent-sandbox"
        Write-Host "[DryRun] Push-Location '$ScriptDir'; cmd /c 'tar --exclude=keys --exclude=docs --exclude=.git -cf - . | wsl -d $Distro -- tar -xf - -C ~/agent-sandbox'"
        Write-Host "[DryRun] 'cd ~/agent-sandbox && sed -i ""s/\r`$//"" *.sh proxy/*.sh proxy-config/allowed-domains.txt proxy-config/profiles/*.txt && chmod +x entrypoint.sh sandbox.sh proxy/*.sh && ./sandbox.sh check #' | wsl.exe -d $Distro -- bash -s"
        if (-not $SkipBuild) { Write-Host "[DryRun] wsl -d $Distro -- bash -lc 'cd ~/agent-sandbox && ./sandbox.sh build'" }
    } else {
        & wsl.exe -d $Distro -- mkdir -p ~/agent-sandbox
        if ($LASTEXITCODE -ne 0) { throw "Failed to create ~/agent-sandbox in $Distro." }
        Push-Location -LiteralPath $ScriptDir
        try {
            & cmd /c "tar --exclude=keys --exclude=docs --exclude=.git -cf - . | wsl -d $Distro -- tar -xf - -C ~/agent-sandbox"
        } finally {
            Pop-Location
        }
        if ($LASTEXITCODE -ne 0) { throw "tar staging into $Distro failed (exit $LASTEXITCODE)." }
        'cd ~/agent-sandbox && sed -i "s/\r$//" *.sh proxy/*.sh proxy-config/allowed-domains.txt proxy-config/profiles/*.txt && chmod +x entrypoint.sh sandbox.sh proxy/*.sh && ./sandbox.sh check #' | & wsl.exe -d $Distro -- bash -s
        if ($LASTEXITCODE -ne 0) { throw "./sandbox.sh check reported failures." }
        if (-not $SkipBuild) {
            Write-Host "  Building Ubuntu 26.04 container image (first run downloads ~1-2 GB and takes 3-8 minutes)..." -ForegroundColor Cyan
            & wsl.exe -d $Distro -- bash -lc 'cd ~/agent-sandbox && ./sandbox.sh build'
            if ($LASTEXITCODE -ne 0) { throw "./sandbox.sh build failed (exit $LASTEXITCODE)." }
        }
    }
}

# ---------------------------------------------------------------------------
# Step 4/5: Generate Windows-only Ed25519 key & Podman secret
# ---------------------------------------------------------------------------
Show-StepHeader 4 "Create Dedicated Windows SSH Key & Secret" "Your private key stays strictly on Windows C:\; only the public key (.pub) enters Podman via podman secret, and ForwardAgent no blocks key theft."

$sshDir = Join-Path $HOME ".ssh"
$keyPath = Join-Path $sshDir "wsl2_podman_box_ed25519"
$pubPath = "$keyPath.pub"
$cfgPath = Join-Path $sshDir "config"

if (Confirm-Step "Configure Windows SSH key ($keyPath), Podman secret, and ~/.ssh/config?") {
    if ($DryRun) {
        Write-Host "[DryRun] Would create $keyPath if missing, pipe clean-LF .pub into wsl2_podman_box_pubkey secret, and ensure Host WSL2-Podman-Box in $cfgPath"
    } else {
        New-Item -ItemType Directory -Force -Path $sshDir | Out-Null
        $keyWasPreserved = $false
        if (-not (Test-Path -LiteralPath $keyPath)) {
            Write-Host "  Press Enter twice for empty passphrase, or type a passphrase:"
            & ssh-keygen -t ed25519 -f $keyPath -C "WSL2-Podman-Box"
            if ($LASTEXITCODE -ne 0) { throw "ssh-keygen failed." }
        } else {
            $keyWasPreserved = $true
            Write-Host "  [OK] Existing SSH keypair preserved: $keyPath"
            if (-not (Test-Path -LiteralPath $pubPath)) {
                Write-Host "  Deriving missing .pub file from existing private key: $pubPath"
                $derivedPub = (& ssh-keygen -y -f $keyPath)
                if ($LASTEXITCODE -ne 0 -or -not $derivedPub) { throw "Failed to derive $pubPath from $keyPath." }
                Set-Content -LiteralPath $pubPath -Value $derivedPub -Encoding ascii
            }
        }

        & wsl.exe -d $Distro -- sh -c 'podman secret inspect wsl2_podman_box_pubkey >/dev/null 2>&1'
        $needCreateSecret = ($LASTEXITCODE -ne 0)
        if (-not $needCreateSecret) {
            & wsl.exe -d $Distro -- sh -c 'podman secret rm wsl2_podman_box_pubkey >/dev/null 2>&1'
            if ($LASTEXITCODE -eq 0) {
                $needCreateSecret = $true
            } elseif ($keyWasPreserved) {
                Write-Host "  [OK] Existing Podman secret wsl2_podman_box_pubkey is already attached to a container — keeping it." -ForegroundColor Yellow
            } else {
                throw "Podman secret wsl2_podman_box_pubkey is in use by an existing container. Remove the container first (podman rm -f WSL2-Podman-Box) and re-run."
            }
        }
        if ($needCreateSecret) {
            $pubContent = Get-Content -LiteralPath $pubPath -Raw
            $cleanPub = ($pubContent -replace "`r", "")
            $pubB64 = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($cleanPub))
            $pubB64 | & wsl.exe -d $Distro -- sh -c 'base64 -di | podman secret create wsl2_podman_box_pubkey -'
            if ($LASTEXITCODE -ne 0) { throw "Failed to register Podman secret wsl2_podman_box_pubkey." }
        }

        if (-not (Test-Path -LiteralPath $cfgPath)) { New-Item -ItemType File -Path $cfgPath | Out-Null }
        $existingCfg = Get-Content -LiteralPath $cfgPath -Raw -ErrorAction SilentlyContinue
        if ($existingCfg -notmatch '(?m)^Host\s+WSL2-Podman-Box\b') {
            $hostBlock = @"

Host WSL2-Podman-Box
    HostName 127.0.0.1
    Port 2222
    User agent
    IdentityFile ~/.ssh/wsl2_podman_box_ed25519
    IdentitiesOnly yes
    ForwardAgent no
    UserKnownHostsFile ~/.ssh/known_hosts_wsl2_podman_box
    StrictHostKeyChecking accept-new
"@
            Add-Content -Path $cfgPath -Value $hostBlock -Encoding ascii
            Write-Host "  [OK] Added Host WSL2-Podman-Box to $cfgPath" -ForegroundColor Green
        } else {
            Write-Host "  [OK] Host WSL2-Podman-Box already present in $cfgPath"
        }
    }
}

# ---------------------------------------------------------------------------
# Step 5/5: Launch, verify isolation live & print Desktop IDE handoff
# ---------------------------------------------------------------------------
Show-StepHeader 5 "Launch Sandbox, Verify Audit & Connect Desktop App" "We start WSL2-Podman-Box with a persistent /home/agent Named Volume and verify isolation live via ./sandbox.sh audit."

if (Confirm-Step "Start WSL2-Podman-Box and run live security audit + SSH smoke test?") {
    if ($DryRun) {
        Write-Host "[DryRun] wsl -d $Distro -- bash -lc 'cd ~/agent-sandbox && ./sandbox.sh start && ./sandbox.sh audit'"
        Write-Host "[DryRun] ssh WSL2-Podman-Box `"id && hostname`""
    } else {
        Remove-Item (Join-Path $sshDir "known_hosts_wsl2_podman_box") -ErrorAction SilentlyContinue
        & wsl.exe -d $Distro -- bash -lc 'cd ~/agent-sandbox && ./sandbox.sh start && ./sandbox.sh audit'
        if ($LASTEXITCODE -ne 0) { throw "./sandbox.sh start/audit failed (exit $LASTEXITCODE)." }
        & ssh WSL2-Podman-Box "id && hostname && (nvidia-smi >/dev/null 2>&1 && echo GPU_OK || echo CPU_ONLY)"
        if ($LASTEXITCODE -ne 0) { throw "SSH smoke test to WSL2-Podman-Box failed." }
    }
}

Write-Host ""
Write-Host "=== Next Step: Connect Your Desktop AI App Inside the Sandbox ===" -ForegroundColor Green
Write-Host "  1. Antigravity Desktop: Ctrl+Shift+P -> Connect to SSH Host... -> WSL2-Podman-Box -> open /home/agent/workspace"
Write-Host "  2. Claude Desktop:      Code tab -> SSH -> WSL2-Podman-Box"
Write-Host "  3. WSL2 Idle Tip:       Keep one Ubuntu WSL2 window open (or run 'sudo loginctl enable-linger `$USER' inside $Distro)."
