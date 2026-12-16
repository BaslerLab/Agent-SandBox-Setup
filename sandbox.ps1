<#
.SYNOPSIS
Helper to build, start, stop, reset, update, check, audit, or safely export Win11-Podman-Box from Windows PowerShell.
.EXAMPLE
.\sandbox.ps1 start
.\sandbox.ps1 reset -Hardened -UseProxy
.\sandbox.ps1 check
.\sandbox.ps1 audit
.\sandbox.ps1 export -ExportDest "$HOME\safe-results" -IoDir /home/user/sandbox-io
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet("build", "start", "stop", "reset", "update", "status", "logs", "check", "audit", "export", "reload-proxy", "mode", "help")]
    [string]$Action = "help",
    [Parameter(Position = 1)]
    [string]$ExportDest = "",
    [string]$BoxName = "Win11-Podman-Box",
    [string]$ProxyName = "",
    [string]$NetName = "",
    [string]$HomeVol = "win11-podman-home",
    [string]$SecretName = "win11_podman_box_pubkey",
    [string]$MachineName = "",
    [string]$AgentUser = "agent",
    [int]$AgentUid = 1000,
    [string]$ImageName = "localhost/agent-sandbox:latest",
    [string]$ProxyImage = "localhost/agent-proxy:latest",
    [string]$ProxyProfiles = "",
    [int]$SshPort = 2223,
    [string]$ShmSize = "2g",
    [int]$PidsLimit = 1024,
    [string]$MemLimit = "",
    [string]$CpuLimit = "",
    [string]$IoDir = "",
    [ValidateSet("auto", "on", "off")]
    [string]$Gpu = "auto",
    [switch]$CpuOnly,
    [switch]$Hardened,
    [switch]$UseProxy,
    [switch]$Offline
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

if (-not $ProxyName) {
    $ProxyName = if ($BoxName -eq "Win11-Podman-Box") { "Win11-Podman-Proxy" } else { "${BoxName}-Proxy" }
}
if (-not $NetName) {
    $NetName = if ($BoxName -eq "Win11-Podman-Box") { "win11-podman-net" } else { "$($BoxName.ToLower())-net" }
}
$KnownHostsFile = Join-Path "$HOME\.ssh" ("known_hosts_" + ($BoxName.ToLower() -replace '[^a-z0-9]+', '_'))

function Invoke-PodmanQuiet {
    param([string[]]$PodmanArgs)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & podman @PodmanArgs 2>$null | Out-Null
        return $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Get-ActivePodmanMachine {
    if ($MachineName) { return $MachineName }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $conns = & podman system connection list --format "{{.Name}}`t{{.Default}}" 2>$null
        foreach ($line in $conns) {
            if ($line -match '^([^\t]+)\ttrue$') {
                $cand = ($matches[1] -replace '\*$', '' -replace '-root$', '').Trim()
                if ($cand) { return $cand }
            }
        }
        $machines = & podman machine list --format "{{.Name}}`t{{.Running}}" 2>$null
        foreach ($line in $machines) {
            if ($line -match '^([^\t]+)\ttrue$') {
                return ($matches[1] -replace '\*$', '').Trim()
            }
        }
        foreach ($line in $machines) {
            if ($line -match '^([^\t]+)\t') {
                return ($matches[1] -replace '\*$', '').Trim()
            }
        }
    } catch { }
    finally {
        $ErrorActionPreference = $prev
    }
    return ""
}

function Invoke-MachineSsh {
    param(
        [string]$RemoteCommand,
        [string]$TargetMachine = ""
    )
    $m = if ($TargetMachine) { $TargetMachine } else { Get-ActivePodmanMachine }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        if ($m) {
            return (& podman machine ssh $m $RemoteCommand 2>$null)
        }
        return (& podman machine ssh $RemoteCommand 2>$null)
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Remove-UnusedProxy {
    if ((Invoke-PodmanQuiet @("container", "exists", $ProxyName)) -eq 0) {
        Invoke-PodmanQuiet @("rm", "-f", $ProxyName) | Out-Null
    }
}

function Resolve-AllowlistPath {
    if (-not $ProxyProfiles) {
        return @{ Path = (Join-Path $ScriptDir "proxy-config\allowed-domains.txt"); IsTemp = $false }
    }
    $rawList = if ($ProxyProfiles.Trim().ToLower() -eq "all") {
        @("core", "bio", "ml", "agents", "rust")
    } else {
        $ProxyProfiles -split ',' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ }
    }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    $outLines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($p in $rawList) {
        $pFile = Join-Path $ScriptDir ("proxy-config\profiles\" + $p + ".txt")
        if (-not (Test-Path -LiteralPath $pFile)) {
            throw "Unknown proxy profile '$p' (expected under proxy-config\profiles\; available: core, bio, ml, agents, rust, all)."
        }
        foreach ($line in (Get-Content -LiteralPath $pFile)) {
            $clean = ($line -replace "`r", "").Trim()
            if (-not $clean -or $clean.StartsWith("#")) { continue }
            if ($seen.Add($clean)) { $outLines.Add($clean) }
        }
    }
    $tmpFile = [System.IO.Path]::GetTempFileName()
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmpFile, (($outLines -join "`n") + "`n"), $utf8NoBom)
    return @{ Path = $tmpFile; IsTemp = $true }
}

function Invoke-ReloadProxy {
    if ((Invoke-PodmanQuiet @("container", "exists", $ProxyName)) -ne 0) {
        throw "Proxy container '$ProxyName' does not exist. Start Proxy mode first with .\sandbox.ps1 start -UseProxy"
    }
    $allowInfo = Resolve-AllowlistPath
    try {
        podman cp $allowInfo.Path "${ProxyName}:/etc/squid/custom/allowed-domains.txt"
        if ($LASTEXITCODE -ne 0) { throw "podman cp failed (exit $LASTEXITCODE)." }
    } finally {
        if ($allowInfo.IsTemp) { Remove-Item -LiteralPath $allowInfo.Path -Force -ErrorAction SilentlyContinue }
    }
    podman exec $ProxyName reload-allowlist.sh
    if ($LASTEXITCODE -ne 0) { throw "reload-allowlist.sh failed (exit $LASTEXITCODE)." }
    $label = if ($ProxyProfiles) { " (profiles: $ProxyProfiles)" } else { "" }
    Write-Host "Reloaded Squid allowlist in $ProxyName$label."
}

function Start-ProxyContainer {
    param([int]$TargetBoxPort = 22)
    if ((Invoke-PodmanQuiet @("network", "exists", $NetName)) -ne 0) {
        podman network create --internal $NetName | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "podman network create failed for $NetName (exit $LASTEXITCODE)." }
    }
    if ((Invoke-PodmanQuiet @("container", "exists", $ProxyName)) -eq 0) {
        $envLines = (& podman inspect --format '{{range .Config.Env}}{{println .}}{{end}}' $ProxyName 2>$null)
        $targetPortLine = ($envLines | Where-Object { $_ -like "SSH_TARGET_PORT=*" } | Select-Object -First 1)
        $currentTargetPort = if ($targetPortLine) { ("$targetPortLine" -replace '^SSH_TARGET_PORT=', '').Trim() } else { "22" }
        $pbJson = ((& podman inspect --format '{{json .HostConfig.PortBindings}}' $ProxyName 2>$null) -join "")
        $currentHostPort = ""
        if ($pbJson) {
            try {
                $pbObj = $pbJson | ConvertFrom-Json
                if ($pbObj.'2222/tcp' -and $pbObj.'2222/tcp'.Count -gt 0) {
                    $currentHostPort = "$($pbObj.'2222/tcp'[0].HostPort)".Trim()
                }
            } catch { }
        }
        if ($currentTargetPort -ne "$TargetBoxPort" -or ($currentHostPort -and $currentHostPort -ne "$SshPort")) {
            Write-Host "Recreating $ProxyName so SSH forwards 127.0.0.1:$SshPort -> target port $TargetBoxPort..."
            Invoke-PodmanQuiet @("rm", "-f", $ProxyName) | Out-Null
        }
    }
    $createdProxy = $false
    if ((Invoke-PodmanQuiet @("container", "exists", $ProxyName)) -ne 0) {
        podman create `
            --name $ProxyName `
            --hostname $ProxyName `
            --init `
            --label "sandbox.profiles=$ProxyProfiles" `
            --network "podman" `
            --network "$NetName" `
            -p "127.0.0.1:${SshPort}:2222" `
            -e "SSH_TARGET_HOST=$BoxName" `
            -e "SSH_TARGET_PORT=$TargetBoxPort" `
            $ProxyImage | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "podman create failed for $ProxyName (exit $LASTEXITCODE)." }
        $createdProxy = $true
    }
    if ($createdProxy -or $ProxyProfiles) {
        $allowInfo = Resolve-AllowlistPath
        try {
            podman cp $allowInfo.Path "${ProxyName}:/etc/squid/custom/allowed-domains.txt"
            if ($LASTEXITCODE -ne 0) { throw "podman cp allowlist failed (exit $LASTEXITCODE)." }
        } finally {
            if ($allowInfo.IsTemp) { Remove-Item -LiteralPath $allowInfo.Path -Force -ErrorAction SilentlyContinue }
        }
    }
    $wasRunning = ((& podman inspect -f "{{.State.Running}}" $ProxyName 2>$null) -eq "true")
    podman start $ProxyName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "podman start failed for $ProxyName (exit $LASTEXITCODE)." }
    if ($wasRunning) {
        & podman exec $ProxyName reload-allowlist.sh
        if ($LASTEXITCODE -ne 0) { Write-Warning "Squid reload-allowlist.sh failed (exit $LASTEXITCODE); check allowed-domains.txt syntax." }
    }
}

function Start-NewBox {
    if ((Invoke-PodmanQuiet @("secret", "inspect", $SecretName)) -ne 0) {
        throw "Podman secret '$SecretName' not found. Run: Get-Content '<path-to-your-key>.pub' -Raw | podman secret create $SecretName -"
    }
    if ((Invoke-PodmanQuiet @("volume", "exists", $HomeVol)) -ne 0) {
        podman volume create $HomeVol | Out-Null
    }

    $boxSshPort = if ($Hardened) { 2222 } else { 22 }
    $effectivePids = if ($Hardened -and $PidsLimit -eq 1024) { 1000 } else { $PidsLimit }
    $effectiveMem = if ($MemLimit) { $MemLimit } elseif ($Hardened) { "16g" } else { "" }
    $effectiveCpu = if ($CpuLimit) { $CpuLimit } elseif ($Hardened) { "4" } else { "" }
    $activeMachine = Get-ActivePodmanMachine

    $args = @(
        "run", "-d",
        "--name", $BoxName,
        "--hostname", $BoxName,
        "--init",
        "--tz=local",
        "--dns-search=.",
        "--security-opt=mask=/proc/kallsyms",
        "--security-opt=mask=/proc/modules",
        "--pids-limit=$effectivePids",
        "--shm-size=$ShmSize",
        "--secret", "${SecretName},target=authorized_keys,mode=0444",
        "-v", "${HomeVol}:/home/${AgentUser}"
    )

    if ($Hardened) {
        $args += @(
            "--user", "${AgentUid}:${AgentUid}",
            "--cap-drop=ALL",
            "--security-opt=no-new-privileges=true",
            "--read-only",
            "--tmpfs", "/tmp:rw,nosuid,nodev,size=4g",
            "--tmpfs", "/run:rw,nosuid,nodev,uid=${AgentUid},gid=${AgentUid},mode=0755,size=64m",
            "--tmpfs", "/var/tmp:rw,nosuid,nodev,size=1g",
            "--security-opt=mask=/usr/bin/sudo:/usr/bin/su:/usr/bin/mount:/usr/bin/umount:/usr/bin/unshare:/usr/bin/nsenter:/usr/bin/passwd:/usr/bin/gpasswd"
        )
    }

    $attachGpu = $false
    if ($CpuOnly -or $Gpu -eq "off") {
        $attachGpu = $false
    } elseif ($Gpu -eq "on") {
        $cdiReq = ((Invoke-MachineSsh -TargetMachine $activeMachine -RemoteCommand '[ -f /etc/cdi/nvidia.yaml ] || [ -f ~/.config/cdi/nvidia.yaml ] && echo yes || echo no') -join "").Trim()
        if ($cdiReq -ne "yes") {
            throw "-Gpu on requested, but no NVIDIA CDI spec found in Podman VM (/etc/cdi/nvidia.yaml). Run Step 2 CDI setup or omit -Gpu on (default -Gpu auto falls back to CPU-only)."
        }
        $attachGpu = $true
    } else {
        $cdiRaw = ((Invoke-MachineSsh -TargetMachine $activeMachine -RemoteCommand '[ -f /etc/cdi/nvidia.yaml ] || [ -f ~/.config/cdi/nvidia.yaml ] && echo yes || echo no') -join "").Trim()
        if ($cdiRaw -eq "yes") {
            Write-Host "[INFO] NVIDIA CDI spec detected in Podman VM — GPU passthrough enabled."
            $attachGpu = $true
        } else {
            Write-Host "[INFO] No NVIDIA CDI spec found in Podman VM — launching CPU-only (pass -Gpu on after CDI setup)."
        }
    }
    if ($attachGpu) { $args += @("--device", "nvidia.com/gpu=all", "--security-opt=label=disable") }
    if ($effectiveMem) { $args += "--memory=$effectiveMem" }
    if ($effectiveCpu) { $args += "--cpus=$effectiveCpu" }
    if ($IoDir) {
        if ($IoDir -match '["''`\r\n]') { throw "Invalid characters in -IoDir." }
        if ($IoDir.StartsWith("/")) {
            $aclCmd = "mkdir -p '$IoDir/input' '$IoDir/output' && chmod 700 '$IoDir' && podman unshare chown ${AgentUid}:${AgentUid} '$IoDir/output' && podman unshare chmod 777 '$IoDir/output' && { if command -v setfacl >/dev/null 2>&1; then podman unshare setfacl -m u:0:rwx,u:${AgentUid}:rwx,m::rwx '$IoDir/output' && podman unshare setfacl -d -m u:0:rwx,u:${AgentUid}:rwx,m::rwx,o::rwx '$IoDir/output'; fi; }"
            if ($activeMachine) { & podman machine ssh $activeMachine $aclCmd } else { & podman machine ssh $aclCmd }
            if ($LASTEXITCODE -ne 0) { Write-Warning "IO_DIR permission/ACL setup in Podman VM returned exit $LASTEXITCODE for $IoDir/output." }
            $args += @("-v", "${IoDir}/input:/home/${AgentUser}/input:ro,z,nosuid,nodev", "-v", "${IoDir}/output:/home/${AgentUser}/output:rw,z,nosuid,nodev")
        } else {
            Write-Warning "Mounting a Windows host path ($IoDir) requires [automount] enabled in your Podman VM (omitting ':z' on Windows/9p mounts). For zero-C:\ isolation, pass a VM-local path like -IoDir /home/user/sandbox-io."
            $inDir = Join-Path $IoDir "input"
            $outDir = Join-Path $IoDir "output"
            New-Item -ItemType Directory -Force -Path $inDir, $outDir | Out-Null
            $args += @("-v", "${inDir}:/home/${AgentUser}/input:ro,nosuid,nodev", "-v", "${outDir}:/home/${AgentUser}/output:rw,nosuid,nodev")
        }
    }

    if ($Offline) {
        Remove-UnusedProxy
        $args += @("--network", "none")
    } elseif ($UseProxy) {
        Start-ProxyContainer -TargetBoxPort $boxSshPort
        $proxyUrl = "http://${ProxyName}:3128"
        $noProxyVal = "localhost,127.0.0.1,::1"
        $args += @(
            "--network", $NetName,
            "-e", "SANDBOX_PROXY=$proxyUrl",
            "-e", "http_proxy=$proxyUrl",
            "-e", "https_proxy=$proxyUrl",
            "-e", "HTTP_PROXY=$proxyUrl",
            "-e", "HTTPS_PROXY=$proxyUrl",
            "-e", "no_proxy=$noProxyVal",
            "-e", "NO_PROXY=$noProxyVal",
            "-e", "NODE_USE_ENV_PROXY=1"
        )
    } else {
        Remove-UnusedProxy
        if ($Hardened) {
            $pastaRaw = ((Invoke-MachineSsh -TargetMachine $activeMachine -RemoteCommand "command -v pasta >/dev/null 2>&1 && echo yes || echo no") -join "")
            if (("$pastaRaw").Trim() -eq "yes") {
                $args += @("--network=pasta:--no-map-gw")
            }
        }
        $args += @("-p", "127.0.0.1:${SshPort}:${boxSshPort}")
    }
    $args += $ImageName
    & podman @args
    if ($LASTEXITCODE -ne 0) { throw "podman run failed for $BoxName (exit $LASTEXITCODE)." }
}

function Invoke-HostCheck {
    $pass = 0; $warn = 0; $fail = 0
    $activeMachine = Get-ActivePodmanMachine
    $machineLabel = if ($activeMachine) { $activeMachine } else { "(default)" }
    Write-Host "=== Windows 11 + Podman Machine '$machineLabel' Preflight Check ($BoxName) ==="

    try {
        $rootlessRaw = (& podman info --format '{{.Host.Security.Rootless}}' 2>$null) -join ""
        $rootless = ("$rootlessRaw").Trim()
        if ($rootless -eq "true") {
            Write-Host "  [PASS] Podman VM running in rootless mode (rootless=true)"; $pass++
        } else {
            Write-Host "  [FAIL] Podman VM rootless check failed (got '$rootless')"; $fail++
        }
    } catch {
        Write-Host "  [FAIL] Cannot query Podman VM (run: podman machine start $activeMachine)"; $fail++
    }

    try {
        $vmOut = Invoke-MachineSsh -TargetMachine $activeMachine -RemoteCommand 'echo MNT_C=$(mountpoint -q /mnt/c 2>/dev/null && echo mounted || echo unmounted); echo CDI=$([ -f /etc/cdi/nvidia.yaml ] || [ -f ~/.config/cdi/nvidia.yaml ] && echo yes || echo no); echo PASTA=$(command -v pasta >/dev/null 2>&1 && echo yes || echo no)'
        $vmChecks = ($vmOut -join "`n")
        if ($vmChecks -match "MNT_C=unmounted") {
            Write-Host "  [PASS] Podman VM does not mount C:\ (/mnt/c)"; $pass++
        } else {
            Write-Host "  [WARN] /mnt/c appears mounted inside Podman VM (set [automount] enabled=false)"; $warn++
        }
        if ($vmChecks -match "CDI=yes") {
            Write-Host "  [PASS] NVIDIA CDI spec found in Podman VM"; $pass++
        } else {
            Write-Host "  [WARN] No /etc/cdi/nvidia.yaml in Podman VM (-Gpu auto will fall back to CPU-only, or run nvidia-ctk cdi generate)"; $warn++
        }
        if ($vmChecks -match "PASTA=yes") {
            Write-Host "  [PASS] pasta rootless networking available"; $pass++
        } else {
            Write-Host "  [WARN] pasta not detected inside Podman VM"; $warn++
        }
    } catch {
        Write-Host "  [WARN] Could not inspect Podman VM '$machineLabel' internals via podman machine ssh"; $warn++
    }

    if ((Invoke-PodmanQuiet @("image", "exists", $ImageName)) -eq 0) {
        Write-Host "  [PASS] Sandbox image exists: $ImageName"; $pass++
    } else {
        Write-Host "  [WARN] Sandbox image not built yet (run .\sandbox.ps1 build)"; $warn++
    }
    if ((Invoke-PodmanQuiet @("secret", "inspect", $SecretName)) -eq 0) {
        Write-Host "  [PASS] Podman SSH pubkey secret exists: $SecretName"; $pass++
    } else {
        Write-Host "  [WARN] Podman secret '$SecretName' not found"; $warn++
    }
    if ((Invoke-PodmanQuiet @("volume", "exists", $HomeVol)) -eq 0) {
        Write-Host "  [PASS] Named Volume exists: $HomeVol"; $pass++
    } else {
        Write-Host "  [WARN] Named Volume '$HomeVol' not created yet (created on first start)"; $warn++
    }

    $portBusy = Get-NetTCPConnection -LocalAddress "127.0.0.1" -LocalPort $SshPort -State Listen -ErrorAction SilentlyContinue
    if ($portBusy) {
        Write-Host "  [PASS/INFO] 127.0.0.1:$SshPort has a listener (sandbox running or port in use)"
    } else {
        Write-Host "  [PASS] 127.0.0.1:$SshPort is free"; $pass++
    }

    Write-Host "Summary: $pass passed, $warn warnings, $fail failed."
    if ($fail -gt 0) { exit 1 }
}

function Invoke-BoxAudit {
    if ((Invoke-PodmanQuiet @("container", "exists", $BoxName)) -ne 0) {
        throw "Container '$BoxName' does not exist. Start it first with .\sandbox.ps1 start."
    }
    $running = ((& podman inspect -f '{{.State.Running}}' $BoxName 2>$null) -join "").Trim()
    if ($running -ne "true") {
        throw "Container '$BoxName' is not running."
    }
    Write-Host "=== Live In-Container Security Audit ($BoxName) ==="
    & podman inspect --format 'NetworkMode: {{.HostConfig.NetworkMode}} | ReadOnlyRootfs: {{.HostConfig.ReadonlyRootfs}} | CapDrop: {{.HostConfig.CapDrop}} | SecurityOpt: {{.HostConfig.SecurityOpt}}' $BoxName
    $auditScript = @'
set -euo pipefail
echo "--- Identity & Privileges (/proc/self/status) ---"
grep -E "^(Uid|Gid|NoNewPrivs|CapEff|CapBnd|Seccomp):" /proc/self/status || true
echo "--- Rootfs & I/O Mounts ---"
awk -v u="${SANDBOX_AGENT_USER:-agent}" '$2 == "/" || $2 == "/home/"u"/input" || $2 == "/home/"u"/output" || $2 ~ /\/proc\/(kallsyms|modules)/ {print $2 " -> " $3 " (" $4 ")"}' /proc/mounts || true
echo "--- Masked Binaries ---"
for b in /usr/bin/sudo /usr/bin/su /usr/bin/mount /usr/bin/unshare /usr/bin/nsenter; do
    if [ -e "$b" ]; then
        sz=$(stat -Lc "%s" "$b" 2>/dev/null || echo "?")
        echo "$b: target_size=${sz}B"
    fi
done
echo "--- DNS & Host Leakage ---"
grep -E "^(nameserver|search)" /etc/resolv.conf 2>/dev/null || true
if [ -d /mnt/c ]; then echo "WARNING: /mnt/c exists"; else echo "OK: /mnt/c absent"; fi
echo "--- Cgroup Resource Quotas & /dev/shm ---"
for f in /sys/fs/cgroup/pids.max /sys/fs/cgroup/memory.max /sys/fs/cgroup/cpu.max; do
    if [ -r "$f" ]; then printf "%s: %s\n" "$f" "$(cat "$f")"; fi
done
df -h /dev/shm | tail -n 1
echo "--- Sudo Check ---"
if sudo -n true 2>/dev/null; then echo "sudo: ALLOWED (Level 1 Standard mode)"; else echo "sudo: BLOCKED / disabled (Level 2 Hardened mode)"; fi
'@
    $auditB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes(($auditScript -replace "`r`n", "`n")))
    & podman exec -e "SANDBOX_AGENT_USER=$AgentUser" --user "${AgentUid}:${AgentUid}" $BoxName bash -lc "echo $auditB64 | base64 -di | bash"
}

function Invoke-SafeExport {
    if (-not $IoDir) {
        throw "Provide -IoDir (e.g., .\sandbox.ps1 export -ExportDest `"$HOME\safe-results`" -IoDir /home/user/sandbox-io)."
    }
    if (-not $ExportDest) {
        throw "Provide destination directory via -ExportDest <path> or positional arg."
    }
    New-Item -ItemType Directory -Force -Path $ExportDest | Out-Null

    if ($IoDir.StartsWith("/")) {
        if ($IoDir -match '["''`\r\n]') { throw "Invalid characters in -IoDir." }
        $activeMachine = Get-ActivePodmanMachine
        $pyLines = @(
            "import os, stat, sys, tarfile",
            "root = os.path.realpath(sys.argv[1])",
            "flags = os.O_RDONLY | getattr(os, 'O_NOFOLLOW', 0) | getattr(os, 'O_NONBLOCK', 0)",
            "copied = 0",
            "skipped = 0",
            "tf = tarfile.open(fileobj=sys.stdout.buffer, mode='w|')",
            "for r, ds, fs in os.walk(root, followlinks=False):",
            "    clean_ds = []",
            "    for d in ds:",
            "        dp = os.path.join(r, d)",
            "        if os.path.islink(dp):",
            "            print(f'[SKIP symlink dir] {dp}', file=sys.stderr)",
            "            skipped += 1",
            "        else:",
            "            clean_ds.append(d)",
            "    ds[:] = clean_ds",
            "    rel = os.path.relpath(r, root)",
            "    for f in fs:",
            "        p = os.path.join(r, f)",
            "        if os.path.islink(p) or os.path.commonpath([os.path.realpath(p), root]) != root:",
            "            print(f'[SKIP symlink/escape] {p}', file=sys.stderr)",
            "            skipped += 1",
            "            continue",
            "        fd = -1",
            "        try:",
            "            fd = os.open(p, flags)",
            "            st = os.fstat(fd)",
            "            if not stat.S_ISREG(st.st_mode):",
            "                print(f'[SKIP non-regular] {p}', file=sys.stderr)",
            "                skipped += 1",
            "                continue",
            "            ti = tarfile.TarInfo(name=f if rel == '.' else rel + '/' + f)",
            "            ti.size = st.st_size",
            "            ti.mode = 0o644",
            "            with os.fdopen(fd, 'rb') as fh:",
            "                fd = -1",
            "                tf.addfile(ti, fh)",
            "            copied += 1",
            "        except OSError as exc:",
            "            print(f'[SKIP error] {p}: {exc}', file=sys.stderr)",
            "            skipped += 1",
            "        finally:",
            "            if fd >= 0:",
            "                os.close(fd)",
            "tf.close()",
            "sys.stdout.buffer.flush()",
            "print(f'Exported {copied} regular file(s) ({skipped} skipped).', file=sys.stderr)"
        )
        $py = ($pyLines -join "`n") + "`n"
        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($py))
        $ioOutEsc = ($IoDir.TrimEnd('/') + "/output").Replace("'", "'\''")
        $remoteCmd = "if command -v python3 >/dev/null 2>&1; then python3 -c 'import base64,sys;s=sys.argv.pop(1);exec(base64.b64decode(s).decode())' $b64 '$ioOutEsc'; else cd '$ioOutEsc' && find . -type f -print0 | tar --null -T - -cf -; fi"

        $podmanExe = (Get-Command podman -ErrorAction Stop).Source
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $podmanExe
        $psi.Arguments = if ($activeMachine) { "machine ssh $activeMachine `"$remoteCmd`"" } else { "machine ssh `"$remoteCmd`"" }
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true

        $tmpTar = [System.IO.Path]::GetTempFileName()
        try {
            $proc = [System.Diagnostics.Process]::Start($psi)
            $stderrTask = $proc.StandardError.ReadToEndAsync()
            $fs = [System.IO.File]::Open($tmpTar, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            try {
                $proc.StandardOutput.BaseStream.CopyTo($fs)
            } finally {
                $fs.Dispose()
            }
            $proc.WaitForExit()
            $stderrText = $stderrTask.GetAwaiter().GetResult()
            if ($stderrText) {
                $stderrText.TrimEnd() -split "`r?`n" | ForEach-Object { Write-Host "  $_" }
            }
            if ($proc.ExitCode -ne 0) {
                throw "podman machine ssh streaming export exited with code $($proc.ExitCode)."
            }
            if ((Get-Item -LiteralPath $tmpTar).Length -gt 0) {
                & tar -xf $tmpTar -C $ExportDest
                if ($LASTEXITCODE -ne 0) { throw "Local tar extraction failed (exit $LASTEXITCODE)." }
            }
        } finally {
            Remove-Item -LiteralPath $tmpTar -Force -ErrorAction SilentlyContinue
        }
        Write-Host "Streamed regular (non-symlink) files from VM '$IoDir/output' to '$ExportDest'."
    } else {
        $srcRoot = [System.IO.Path]::GetFullPath((Join-Path $IoDir "output")).TrimEnd('\', '/')
        if (-not (Test-Path -LiteralPath $srcRoot)) { throw "Source output folder not found: $srcRoot" }
        $srcItem = Get-Item -LiteralPath $srcRoot -Force
        if (($srcItem.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "Refusing to export: root directory is a symlink/reparse point ($srcRoot)"
        }
        $srcPrefix = $srcRoot + [System.IO.Path]::DirectorySeparatorChar
        $destFullRoot = [System.IO.Path]::GetFullPath($ExportDest)
        $copied = 0; $skipped = 0
        $queue = New-Object 'System.Collections.Generic.Queue[string]'
        $queue.Enqueue("")
        while ($queue.Count -gt 0) {
            $rel = $queue.Dequeue()
            $curDir = if ($rel) { Join-Path $srcRoot $rel } else { $srcRoot }
            foreach ($entry in (Get-ChildItem -LiteralPath $curDir -Force)) {
                $full = [System.IO.Path]::GetFullPath($entry.FullName)
                if (($entry.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                    Write-Warning "[SKIP symlink/reparse point] $full"; $skipped++; continue
                }
                if (-not $full.StartsWith($srcPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
                    Write-Warning "[SKIP outside root] $full"; $skipped++; continue
                }
                $childRel = if ($rel) { Join-Path $rel $entry.Name } else { $entry.Name }
                if ($entry.PSIsContainer) {
                    $queue.Enqueue($childRel)
                } else {
                    $targetDir = if ($rel) { Join-Path $destFullRoot $rel } else { $destFullRoot }
                    New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
                    Copy-Item -LiteralPath $full -Destination (Join-Path $targetDir $entry.Name) -Force
                    $copied++
                }
            }
        }
        Write-Host "Exported $copied regular file(s) recursively to '$ExportDest' ($skipped skipped)."
    }
}

switch ($Action) {
    "build" {
        podman build -t $ImageName $ScriptDir
        if ($LASTEXITCODE -ne 0) { throw "podman build failed for $ImageName (exit $LASTEXITCODE)." }
        if (Test-Path (Join-Path $ScriptDir "proxy")) {
            podman build -t $ProxyImage (Join-Path $ScriptDir "proxy")
            if ($LASTEXITCODE -ne 0) { throw "podman build failed for $ProxyImage (exit $LASTEXITCODE)." }
        }
    }
    "start" {
        if ((Invoke-PodmanQuiet @("container", "exists", $BoxName)) -eq 0) {
            $existingRo = ((& podman inspect -f '{{.HostConfig.ReadonlyRootfs}}' $BoxName 2>$null) -join "").Trim()
            if ($Hardened -and $existingRo -ne "true") {
                Write-Warning "Existing '$BoxName' is Level 1; -Hardened requires recreating the container shell: .\sandbox.ps1 reset -Hardened"
            } elseif (-not $Hardened -and $existingRo -eq "true") {
                Write-Warning "Existing '$BoxName' is Level 2 Hardened; switching back to Level 1 requires: .\sandbox.ps1 reset"
            }
            $existingNetMode = ((& podman inspect -f '{{.HostConfig.NetworkMode}}' $BoxName 2>$null) -join "").Trim()
            if ($Offline -and $existingNetMode -ne "none") {
                Write-Warning "Existing '$BoxName' has networking enabled; -Offline requires recreating: .\sandbox.ps1 reset -Hardened -Offline (or .\sandbox.ps1 mode offline)"
            } elseif (-not $Offline -and $existingNetMode -eq "none") {
                Write-Warning "Existing '$BoxName' is Level 3 Air-Gapped (--network none); re-enabling network requires: .\sandbox.ps1 reset (or .\sandbox.ps1 mode ...)"
            }
            $existingNets = ((& podman inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' $BoxName 2>$null) -join "")
            if ("$existingNets" -match "(^|\s)$([regex]::Escape($NetName))(\s|$)") {
                $targetPort = if ($existingRo -eq "true") { 2222 } else { 22 }
                Start-ProxyContainer -TargetBoxPort $targetPort
            } elseif ($UseProxy) {
                Write-Warning "Existing '$BoxName' was created in Core/Offline mode; switching to -UseProxy requires: .\sandbox.ps1 reset -UseProxy"
            }
            podman start $BoxName
            if ($LASTEXITCODE -ne 0) { throw "podman start failed for $BoxName (exit $LASTEXITCODE)." }
        } else {
            Start-NewBox
        }
    }
    "stop" {
        Invoke-PodmanQuiet @("stop", $BoxName) | Out-Null
        if ((Invoke-PodmanQuiet @("container", "exists", $ProxyName)) -eq 0) {
            Invoke-PodmanQuiet @("stop", $ProxyName) | Out-Null
        }
    }
    "reset" {
        Invoke-PodmanQuiet @("rm", "-f", $BoxName) | Out-Null
        Start-NewBox
        Remove-Item $KnownHostsFile -ErrorAction SilentlyContinue
    }
    "mode" {
        $targetMode = $ExportDest.Trim().ToLower()
        switch ($targetMode) {
            "standard"       { $Hardened = $false; $UseProxy = $false; $Offline = $false }
            "hardened"       { $Hardened = $true;  $UseProxy = $false; $Offline = $false }
            "proxy"          { $Hardened = $false; $UseProxy = $true;  $Offline = $false; if (-not $ProxyProfiles) { $ProxyProfiles = "core,bio,ml,agents" } }
            "hardened-proxy" { $Hardened = $true;  $UseProxy = $true;  $Offline = $false; if (-not $ProxyProfiles) { $ProxyProfiles = "core,bio,ml,agents" } }
            "offline"        { $Hardened = $true;  $UseProxy = $false; $Offline = $true }
            default { throw "Usage: .\sandbox.ps1 mode <standard|hardened|proxy|hardened-proxy|offline>" }
        }
        Invoke-PodmanQuiet @("rm", "-f", $BoxName) | Out-Null
        Start-NewBox
        Remove-Item $KnownHostsFile -ErrorAction SilentlyContinue
        Write-Host "Switched $BoxName to '$targetMode' (kept $HomeVol)."
    }
    "update" {
        podman build --pull=always --no-cache -t $ImageName $ScriptDir
        if ($LASTEXITCODE -ne 0) { throw "podman build failed for $ImageName (exit $LASTEXITCODE)." }
        if ($UseProxy -or (Test-Path (Join-Path $ScriptDir "proxy"))) {
            podman build --pull=always --no-cache -t $ProxyImage (Join-Path $ScriptDir "proxy")
            if ($LASTEXITCODE -ne 0) { throw "podman build failed for $ProxyImage (exit $LASTEXITCODE)." }
        }
        Invoke-PodmanQuiet @("rm", "-f", $BoxName) | Out-Null
        if ($UseProxy) { Invoke-PodmanQuiet @("rm", "-f", $ProxyName) | Out-Null }
        Start-NewBox
        Remove-Item $KnownHostsFile -ErrorAction SilentlyContinue
        podman image prune -f
    }
    "status" {
        podman ps -a --filter "name=$BoxName" --filter "name=$ProxyName"
        podman volume ls --filter "name=$HomeVol"
    }
    "logs" { podman logs -f $BoxName }
    "check" { Invoke-HostCheck }
    "audit" { Invoke-BoxAudit }
    "export" { Invoke-SafeExport }
    "reload-proxy" { Invoke-ReloadProxy }
    default {
        Write-Host "Daily:    .\sandbox.ps1 <build|start|stop|status|check|audit|mode <standard|hardened|proxy|hardened-proxy|offline>>"
        Write-Host "Advanced: .\sandbox.ps1 <reset|update|logs|export|reload-proxy> [-Gpu auto|on|off] [-CpuOnly] [-Hardened] [-UseProxy] [-ProxyProfiles core,bio,ml,agents] [-Offline] [-MachineName agent-vm] [-IoDir /home/user/sandbox-io] [-MemLimit 16g] [-CpuLimit 4]"
    }
}
