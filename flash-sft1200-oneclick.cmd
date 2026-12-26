@echo off
setlocal
title GL-SFT1200 Flash Tool
net session >nul 2>&1
if errorlevel 1 (
    echo Requesting administrator privileges...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
set "FLASH_SELF=%~f0"
for /f "tokens=2 delims=:" %%a in ('chcp') do set "CP=%%a"
set "CP=%CP: =%"
if not "%CP%"=="936" if not "%CP%"=="54936" chcp 65001 >nul 2>&1
powershell -NoProfile -NoLogo -ExecutionPolicy Bypass -Command "$p=$env:FLASH_SELF; $t=[IO.File]::ReadAllText($p,[Text.Encoding]::UTF8); $i=$t.LastIndexOf('#PS_START#'); if($i -lt 0){Write-Host 'marker missing'; exit 1}; iex $t.Substring($i)"
set "RC=%ERRORLEVEL%"
echo.
echo ExitCode=%RC%
pause
exit /b
#PS_START#
# =============================================================================
# GL-SFT1200 (Opal) 一键刷机助手 - 通用交互版
# 支持: U-Boot 刷 factory.img / sysupgrade 刷 sysupgrade.tar
# 依赖: Windows PowerShell 5.1+, curl.exe (Win10+ 自带)
#       sysupgrade 另需 python3 + paramiko (脚本会自动检测并给安装建议)
# =============================================================================
$ErrorActionPreference = 'Stop'

# 控制台输出编码：中文系统(936/54936)保持原样，其它代码页切 UTF-8，避免中文乱码
$__outEnc = $null
try {
    $__outEnc = [Console]::OutputEncoding
    $__cp = [Console]::OutputEncoding.CodePage
    if ($__cp -ne 936 -and $__cp -ne 54936) { [Console]::OutputEncoding = [Text.Encoding]::UTF8 }
} catch {}

$SelfPath = $env:FLASH_SELF
if (-not $SelfPath) { $SelfPath = $PSCommandPath }
$BaseDir  = if ($SelfPath) { Split-Path -Parent $SelfPath } else { (Get-Location).Path }
$SelfTest = ($env:FLASH_SELFTEST -eq '1')
$LogFile  = Join-Path $BaseDir ("flash-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))

function Line([string]$t) { Write-Host $t }
function Title([string]$t) {
    Write-Host ""
    Write-Host ("=" * 62) -ForegroundColor Cyan
    Write-Host ("  " + $t) -ForegroundColor Cyan
    Write-Host ("=" * 62) -ForegroundColor Cyan
}
function Step([string]$t) {
    Write-Host ""
    Write-Host ("--- " + $t) -ForegroundColor Cyan
}
function Ok([string]$t)   { Write-Host ("  [OK] " + $t) -ForegroundColor Green }
function Warn([string]$t) { Write-Host ("  [!!] " + $t) -ForegroundColor Yellow }
function Info([string]$t) { Write-Host ("       " + $t) -ForegroundColor Gray }

function Ask([string]$prompt, [string]$default) {
    $suffix = ''
    if ($default) { $suffix = ' [' + $default + ']' }
    $v = Read-Host ("  " + $prompt + $suffix)
    if ([string]::IsNullOrWhiteSpace($v)) { return $default }
    return $v.Trim()
}

function AskPath([string]$prompt, [string]$default) {
    $v = Ask $prompt $default
    if (-not $v) { return $v }
    return $v.Trim().Trim('"').Trim("'")
}

function Confirm([string]$text) {
    $a = Read-Host ("  " + $text + " [y/N]")
    return ($a -match '^(y|yes|Y|YES|是)$')
}

function Test-Port([string]$Target, [int]$Port, [int]$TimeoutMs = 1200) {
    try {
        $c = New-Object System.Net.Sockets.TcpClient
        $t = $c.ConnectAsync($Target, $Port)
        if ($t.Wait($TimeoutMs) -and $c.Connected) { $c.Close(); return $true }
        $c.Close()
        return $false
    } catch { return $false }
}

function Invoke-Native([string]$Exe, [string[]]$Argv) {
    # 原生程序( python/curl/netsh )往 stderr 写警告时, 不能在 Stop 模式下终止脚本
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $raw = & $Exe @Argv 2>&1
        $code = $LASTEXITCODE
        $lines = foreach ($item in $raw) {
            if ($item -is [System.Management.Automation.ErrorRecord]) { $item.Exception.Message }
            else { [string]$item }
        }
        $out = ($lines -join "`n")
    } catch {
        $out = $_.Exception.Message
        $code = -1
    } finally {
        $ErrorActionPreference = $old
    }
    [pscustomobject]@{ Code = $code; Output = $out }
}

function Get-Http([string]$Url) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    try {
        return (Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 3 -ErrorAction Stop)
    } catch {
        return $null
    } finally {
        $ErrorActionPreference = $old
    }
}

function Get-UbootInfo([string]$Ip) {
    $r = Get-Http ("http://" + $Ip + "/")
    if (-not $r) { return $null }
    $html = [string]$r.Content
    $isU = $html -match '(?i)u-?boot|firmware|upgrade|gl\.?inet|upload|recovery'
    [pscustomobject]@{ Ok = $true; IsUboot = $isU; Html = $html; Code = $r.StatusCode }
}

function Wait-Uboot([string]$Ip, [int]$TimeoutSec = 300) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $tick = 0
    while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
        $info = Get-UbootInfo $Ip
        if ($info -and $info.IsUboot) {
            Ok ("检测到 U-Boot 页面: http://" + $Ip + "/ (HTTP " + $info.Code + ")")
            return $info
        }
        if ($info -and ($tick % 5 -eq 0)) {
            Warn ("http://" + $Ip + " 有响应, 但不像 U-Boot 页面, 继续等待...")
        }
        if ((-not $info) -and ($tick % 5 -eq 0)) {
            Info ("[" + [int]$sw.Elapsed.TotalSeconds + "s] 等待设备进入 U-Boot ...")
        }
        $tick++
        Start-Sleep -Seconds 2
    }
    Warn ("超时: " + $TimeoutSec + " 秒内没有检测到 U-Boot")
    return $null
}

function Get-LocalIpv4([string]$Name) {
    $ip = Get-NetIPAddress -InterfaceAlias $Name -AddressFamily IPv4 -ErrorAction SilentlyContinue |
          Where-Object { $_.PrefixOrigin -in @('Dhcp', 'Manual') } | Select-Object -First 1
    $gw = $null
    try { $gw = (Get-NetIPConfiguration -InterfaceAlias $Name).IPv4DefaultGateway.NextHop } catch {}
    [pscustomobject]@{
        Name    = $Name
        Dhcp    = ($ip -and $ip.PrefixOrigin -eq 'Dhcp')
        IP      = if ($ip) { $ip.IPAddress } else { $null }
        Prefix  = if ($ip) { $ip.PrefixLength } else { $null }
        Gateway = $gw
    }
}

function PrefixToMask([int]$P) {
    $bits = ('1' * $P).PadRight(32, '0')
    $o = @()
    for ($i = 0; $i -lt 32; $i += 8) { $o += [Convert]::ToByte($bits.Substring($i, 8), 2) }
    return ($o -join '.')
}

function Set-Static([string]$Name, [string]$Ip, [string]$Gateway) {
    Info ("设置网卡 " + $Name + " -> " + $Ip + "/24, 网关 " + $Gateway)
    $r = Invoke-Native 'netsh' @('interface', 'ip', 'set', 'address', ("name=" + $Name), 'static', $Ip, '255.255.255.0', $Gateway)
    if ($r.Code -ne 0) { throw ("netsh 设置静态 IP 失败, 退出码 " + $r.Code + " : " + $r.Output.Trim()) }
    Start-Sleep -Seconds 2
}

function Restore-Net([pscustomobject]$State) {
    if (-not $State) { return }
    Info ("恢复网卡 " + $State.Name + " 原有配置")
    if ($State.Dhcp -or (-not $State.IP)) {
        $null = Invoke-Native 'netsh' @('interface', 'ip', 'set', 'address', ("name=" + $State.Name), 'source=dhcp')
    } else {
        $mask = PrefixToMask ([int]$State.Prefix)
        $gw = if ($State.Gateway) { $State.Gateway } else { '0.0.0.0' }
        $null = Invoke-Native 'netsh' @('interface', 'ip', 'set', 'address', ("name=" + $State.Name), 'static', $State.IP, $mask, $gw)
    }
}

$script:SavedNet = $null
$script:NetRestored = $true
function Restore-NetOnce {
    if ($script:SavedNet -and -not $script:NetRestored) {
        Restore-Net $script:SavedNet
        $script:NetRestored = $true
    }
}

function Select-Adapter {
    $list = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
    if ($list.Count -eq 0) {
        $list = @(Get-NetAdapter -ErrorAction SilentlyContinue |
            Where-Object { $_.Status -eq 'Up' -and $_.InterfaceDescription -notmatch 'VMware|Hyper-V|Virtual|Loopback|Tailscale|WireGuard' })
    }
    if ($list.Count -eq 0) {
        Warn "没有已连接的网卡。请先插好网线（路由器 LAN 口 <-> 电脑）"
        return $null
    }
    Step "可用网卡"
    for ($i = 0; $i -lt $list.Count; $i++) {
        $s = Get-LocalIpv4 $list[$i].Name
        $d = "IP=" + $(if ($s.IP) { $s.IP } else { "无" }) + "  GW=" + $(if ($s.Gateway) { $s.Gateway } else { "无" })
        Write-Host ("  [" + ($i + 1) + "] " + $list[$i].Name + "  (" + $list[$i].InterfaceDescription + ")  " + $d)
    }
    $sel = Ask "选择连接路由器的网卡序号" "1"
    $idx = [int]$sel - 1
    if ($idx -lt 0 -or $idx -ge $list.Count) { Warn "序号无效"; return $null }
    return $list[$idx]
}

function Find-FirmwareList {
    $roots = @($BaseDir, (Join-Path $BaseDir 'firmware'),
               [Environment]::GetFolderPath('Desktop'),
               (Join-Path $env:USERPROFILE 'Downloads')) |
             Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique
    $found = @()
    foreach ($r in $roots) {
        $found += @(Get-ChildItem -Path $r -Filter '*.img' -File -ErrorAction SilentlyContinue)
        $found += @(Get-ChildItem -Path $r -Filter '*.tar' -File -ErrorAction SilentlyContinue)
    }
    return @($found | Sort-Object LastWriteTime -Descending | Select-Object -Unique)
}

function Select-Firmware([string]$Kind) {
    $all = Find-FirmwareList
    $pick = @()
    if ($Kind -eq 'uboot') { $pick = @($all | Where-Object { $_.Extension -eq '.img' }) }
    else { $pick = @($all | Where-Object { $_.Extension -eq '.tar' -and $_.Name -match 'sysupgrade' }) }
    if ($pick.Count -eq 0) { $pick = @($all) }

    Step "选择固件"
    if ($pick.Count -eq 0) {
        Info "脚本目录和桌面/下载目录里没有找到 .img / .tar"
        Info ("脚本目录: " + $BaseDir)
        $p = AskPath "直接输入固件完整路径 (可把文件拖进窗口)" ""
        if (-not $p) { return $null }
        if (-not (Test-Path -LiteralPath $p)) { Warn "路径不存在: $p"; return $null }
        return (Get-Item -LiteralPath $p)
    }
    for ($i = 0; $i -lt $pick.Count; $i++) {
        Write-Host ("  [" + ($i + 1) + "] " + $pick[$i].Name + "   " + [math]::Round($pick[$i].Length / 1MB, 2) + " MB   " + $pick[$i].DirectoryName)
    }
    Write-Host "  [0] 手动输入路径"
    $sel = Ask "选择固件序号" "1"
    if ($sel -eq '0') {
        $p = AskPath "输入固件完整路径" ""
        if (-not $p -or -not (Test-Path -LiteralPath $p)) { Warn "路径无效"; return $null }
        return (Get-Item -LiteralPath $p)
    }
    $idx = [int]$sel - 1
    if ($idx -lt 0 -or $idx -ge $pick.Count) { Warn "序号无效"; return $null }
    return $pick[$idx]
}

function Invoke-UbootFlash([System.IO.FileInfo]$Fw, [string]$UbootIp, [string]$PcIp, [string]$AdapterName) {
    Step "步骤 3  切换到刷机网段"
    $state = Get-LocalIpv4 $AdapterName
    $script:SavedNet = $state
    $script:NetRestored = $false
    Info ("当前: IP=" + $(if ($state.IP) { $state.IP } else { "无" }) + "  DHCP=" + $state.Dhcp)
    Set-Static $AdapterName $PcIp $UbootIp
    Ok ("电脑已设为 " + $PcIp + "/24, 网关 " + $UbootIp)

    Step "步骤 4  让路由器进入 U-Boot"
    Write-Host @"
  请按顺序操作（做完再回来看屏幕）:
    1) 拔掉路由器电源
    2) 网线插路由器 LAN 口（不是 WAN），另一头插这台电脑
    3) 按住 Reset 键不松手
    4) 插上电源
    5) 指示灯快速闪约 5 次后转为常亮 -> 松开 Reset

  脚本每 2 秒轮询 http://$UbootIp/ ，检测到后自动继续，无需按键。
"@ -ForegroundColor White

    $info = Wait-Uboot $UbootIp 300
    if (-not $info) {
        Warn "未检测到 U-Boot。检查：是否插 LAN 口 / Reset 是否按住 / 是否选对网卡 / 路由器是否上电"
        return $false
    }

    $action = ''
    $field = ''
    $m1 = [regex]::Match($info.Html, '(?is)<form[^>]*action\s*=\s*["'']?([^"'' >]+)')
    if ($m1.Success) { $action = $m1.Groups[1].Value }
    $m2 = [regex]::Match($info.Html, '(?is)<input[^>]*type\s*=\s*["'']?file["'']?[^>]*name\s*=\s*["'']?([^"'' >]+)')
    if ($m2.Success) { $field = $m2.Groups[1].Value }
    if (-not $action) { $action = '/upload.cgi' }
    if (-not $field)  { $field = 'firmware' }
    Info ("识别到上传接口: " + $action + "   表单字段: " + $field)

    Info ("准备写入: " + $Fw.Name + "  (" + [math]::Round($Fw.Length / 1MB, 2) + " MB)")
    if (-not (Confirm "确认开始刷写? 刷写过程中绝对不能断电")) { Warn "已取消"; return $false }

    Step "步骤 5  上传并写入 flash"
    $base = "http://$UbootIp"
    if ($action -notmatch '^https?://') { $action = ($base + '/' + $action.TrimStart('/')) }

    $tries = @(
        [pscustomobject]@{ Url = $action; Field = $field },
        [pscustomobject]@{ Url = ($base + '/upload.cgi'); Field = 'firmware' },
        [pscustomobject]@{ Url = ($base + '/cgi-bin/upload.cgi'); Field = 'firmware' }
    ) | Select-Object -Unique -Property Url, Field

    $ok = $false
    foreach ($t in $tries) {
        Info ("尝试 " + $t.Url + " (字段 " + $t.Field + ")")
        $cargs = @('-sS', '--max-time', '900', '-F', ($t.Field + '=@' + $Fw.FullName + ';type=application/octet-stream'), $t.Url)
        $res = Invoke-Native 'curl.exe' $cargs
        $code = $res.Code
        $text = $res.Output.Trim()
        if ($text) { Info ("返回: " + $text.Substring(0, [Math]::Min(300, $text.Length))) }
        if ($code -eq 0 -and ($text -match '(?i)success|ok|reboot|upgrade|100')) { $ok = $true; break }
        if ($code -in 52, 55, 56, 18) { Warn ("curl 退出码 " + $code + "（设备断开，通常表示已开始写 flash）"); $ok = $true; break }
        Warn ("该接口失败（curl 退出码 " + $code + "）")
    }

    if (-not $ok) {
        Warn "三个接口都失败。请用浏览器打开 http://$UbootIp/ 手动上传"
        return $false
    }

    Step "步骤 6  等待写入完成并重启"
    Info "正在写 flash，预计 2~4 分钟，请勿断电..."
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $down = $false
    while ($sw.Elapsed.TotalSeconds -lt 600) {
        if (-not (Test-Port $UbootIp 80 1500)) {
            $down = $true
            Ok ("[" + [int]$sw.Elapsed.TotalSeconds + "s] U-Boot 已离线（设备正在重启）")
            break
        }
        if (([int]$sw.Elapsed.TotalSeconds % 20) -lt 2) { Info ("[" + [int]$sw.Elapsed.TotalSeconds + "s] 仍在写入...") }
        Start-Sleep -Seconds 2
    }
    if (-not $down) { Warn "10 分钟内没检测到重启，请观察指示灯" }

    Info "等待新固件启动（最多 180 秒）..."
    $sw.Restart()
    while ($sw.Elapsed.TotalSeconds -lt 180) {
        if (Test-Port '192.168.1.1' 80 1200) { Ok "新固件已启动: http://192.168.1.1/"; break }
        Start-Sleep -Seconds 3
    }
    return $true
}

function Invoke-Sysupgrade([System.IO.FileInfo]$Fw) {
    Step "步骤 3  连接路由器"
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $py) {
        Warn "没有找到 python，无法走 SSH 上传"
        Info "装法: 从 python.org 安装 Python 3 并勾选 Add to PATH，然后 pip install paramiko"
        Info "或者改用 [1] U-Boot 方式刷 factory.img"
        return $false
    }
    $chk = Invoke-Native $py.Source @('-c', 'import paramiko')
    if ($chk.Code -ne 0) {
        Warn "缺少 paramiko，请执行: pip install paramiko"
        return $false
    }
    Ok ("python + paramiko 可用: " + $py.Source)
    $env:PYTHONWARNINGS = 'ignore'

    $guess = ''
    foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
        $g = (Get-LocalIpv4 $a.Name).Gateway
        if ($g) { $guess = $g; break }
    }
    if (-not $guess) { $guess = '192.168.1.1' }

    $target = Ask "路由器 IP" $guess
    if (-not (Test-Port $target 22 2000)) {
        Warn ("连不上 " + $target + ":22。确认路由器在线、SSH 已开启、电脑和路由器在同一网段")
        return $false
    }
    Ok ("SSH 可达: " + $target + ":22")

    $user = Ask "SSH 用户名" "root"
    $sec = Read-Host ("  输入 " + $user + "@" + $target + " 的密码") -AsSecureString
    $pass = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))

    Step "步骤 4  上传并执行 sysupgrade"
    Info ("固件: " + $Fw.Name + "  (" + [math]::Round($Fw.Length / 1MB, 2) + " MB)")
    $keepCfg = Confirm "保留现有配置 (/etc/config)? 选 n 则完全重置"
    Info ("升级方式: " + $(if ($keepCfg) { "sysupgrade -k 保留配置" } else { "sysupgrade -n 完全重置" }))
    if (-not (Confirm "确认开始升级? 设备会立即重启")) { Warn "已取消"; return $false }

    $pyCode = @'
import os
import sys
import paramiko

host, user, pwd, local, remote, keep = sys.argv[1:7]
size = os.path.getsize(local)

c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(host, 22, user, pwd, timeout=20, banner_timeout=20, auth_timeout=20)

tr = c.get_transport()
tr.set_keepalive(15)

# OpenWrt 的 dropbear 默认没有 sftp subsystem, 用 cat 写 stdin 传文件
print("uploading %d bytes via ssh (no sftp needed)" % size, flush=True)
chan = tr.open_session()
chan.settimeout(180)
chan.exec_command("cat > " + remote)
sent = 0
next_report = 2 * 1024 * 1024
with open(local, "rb") as f:
    while True:
        chunk = f.read(65536)
        if not chunk:
            break
        chan.sendall(chunk)
        sent += len(chunk)
        if sent >= next_report:
            print("  %d/%d bytes" % (sent, size), flush=True)
            next_report += 2 * 1024 * 1024
chan.shutdown_write()
rc = chan.recv_exit_status()
if rc != 0:
    err = ""
    try:
        err = chan.recv_stderr(4096).decode("utf-8", "ignore")
    except Exception:
        pass
    print("upload failed rc=%d %s" % (rc, err), flush=True)
    sys.exit(2)
print("upload done", flush=True)

_, so, _ = c.exec_command("wc -c < " + remote, timeout=20)
rsize = int((so.read().decode("utf-8", "ignore").strip() or "0"))
print("remote size = %d" % rsize, flush=True)
if rsize != size:
    print("size mismatch: local=%d remote=%d" % (size, rsize), flush=True)
    sys.exit(3)

cmd = "sysupgrade " + ("-k " if keep == "1" else "-n ") + remote
print("running: " + cmd, flush=True)
chan2 = tr.open_session()
chan2.settimeout(30)
chan2.exec_command(cmd)
try:
    out = chan2.recv(65536).decode("utf-8", "ignore")
    if out.strip():
        print(out.strip(), flush=True)
except Exception as e:
    print("exec ended (device rebooting): %s" % e, flush=True)
c.close()
print("done", flush=True)
'@
    $pyFile = Join-Path $env:TEMP 'owrt_sysupgrade_tool.py'
    [IO.File]::WriteAllText($pyFile, $pyCode, (New-Object Text.UTF8Encoding($false)))

    $keep = if ($keepCfg) { '1' } else { '0' }
    $run = Invoke-Native $py.Source @($pyFile, $target, $user, $pass, $Fw.FullName, '/tmp/fw-sysupgrade.tar', $keep)
    if ($run.Output.Trim()) {
        $run.Output.Trim() -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { Info $_.Trim() }
    }
    if ($run.Code -ne 0) { Warn ("SSH 上传或执行失败（退出码 " + $run.Code + "）"); return $false }

    Info "等待设备重启..."
    Start-Sleep -Seconds 5
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 60 -and (Test-Port $target 22 1500)) { Start-Sleep -Seconds 3 }
    Ok "SSH 已断开，设备正在重启"
    Start-Sleep -Seconds 30
    $sw.Restart()
    $up = $false
    while ($sw.Elapsed.TotalSeconds -lt 300) {
        if (Test-Port $target 22 1500) { $up = $true; break }
        Start-Sleep -Seconds 3
    }
    if ($up) { Ok ("设备已恢复: " + $target + ":22") } else { Warn "5 分钟内没等到 SSH 恢复，请用浏览器确认" }
    return $true
}

# -----------------------------------------------------------------------------
# 主流程
# -----------------------------------------------------------------------------
Title "GL-SFT1200 (Opal) 一键刷机助手"
Write-Host ("  脚本: " + $SelfPath) -ForegroundColor DarkGray
Write-Host ("  日志: " + $LogFile) -ForegroundColor DarkGray
try { Start-Transcript -Path $LogFile -Force | Out-Null } catch {}

try {
    Step "步骤 1  环境检查"
    Ok "已获得管理员权限"
    $hasCurl = [bool](Get-Command curl.exe -ErrorAction SilentlyContinue)
    if ($hasCurl) { Ok "curl.exe 可用" } else { Warn "缺少 curl.exe（Windows 10 以下），U-Boot 上传会失败" }

    $ubootIp = Ask "U-Boot 管理地址" "192.168.1.1"
    $pcIp = Ask "电脑在 U-Boot 网段使用的 IP" ((($ubootIp -split '\.')[0..2] -join '.') + '.2')

    Step "步骤 2  探测路由器状态"
    $cands = @()
    foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
        $g = (Get-LocalIpv4 $a.Name).Gateway
        if ($g) { $cands += $g }
    }
    $cands += @($ubootIp, '192.168.1.1', '192.168.8.1', '192.168.31.1', '192.168.0.1', '10.0.0.1')
    $cands = @($cands | Where-Object { $_ } | Select-Object -Unique)

    $ubootInfo = Get-UbootInfo $ubootIp
    $openwrt = $null
    foreach ($c in $cands) {
        if (Test-Port $c 22 900) { $openwrt = $c; break }
    }

    if ($ubootInfo -and $ubootInfo.IsUboot) { Ok ("U-Boot 已在线: http://" + $ubootIp) }
    elseif ($openwrt) { Ok ("OpenWrt 在线: " + $openwrt + ":22") }
    else { Info "未发现 U-Boot 或 OpenWrt（正常，稍后按提示让设备进 U-Boot）" }

    $mode = 'uboot'
    if ($openwrt) {
        Write-Host ""
        Write-Host "  路由器正在运行 OpenWrt，请选择刷机方式:" -ForegroundColor White
        Write-Host "    [1] U-Boot 刷 factory.img（跨固件/救砖，需断电按 Reset）"
        Write-Host "    [2] sysupgrade 刷 sysupgrade.tar（在线升级，可保留配置）"
        $sel = Ask "选择" "2"
        if ($sel -eq '1') { $mode = 'uboot' } else { $mode = 'sysupgrade' }
    }

    Step "步骤 2b  选择固件"
    $fw = Select-Firmware $mode
    if (-not $fw) { Warn "未选择固件，退出"; return }
    if ($mode -eq 'uboot' -and $fw.Extension -ne '.img') { Warn "U-Boot 模式需要 .img 文件，当前是 $($fw.Extension)" }
    if ($mode -eq 'sysupgrade' -and $fw.Extension -ne '.tar') { Warn "sysupgrade 模式需要 .tar 文件，当前是 $($fw.Extension)" }

    Ok ("固件: " + $fw.FullName)
    $hash = (Get-FileHash -LiteralPath $fw.FullName -Algorithm SHA256).Hash.ToLower()
    Info ("大小: " + [math]::Round($fw.Length / 1MB, 2) + " MB")
    Info ("SHA256: " + $hash)

    if ($SelfTest) {
        Step "自检模式"
        Ok "参数与环境检查完成，未做任何修改"
        return
    }

    Step "步骤 2c  选择网卡"
    $ad = Select-Adapter
    if (-not $ad) { Warn "未选择网卡，退出"; return }
    Ok ("网卡: " + $ad.Name)

    if ($mode -eq 'uboot') {
        $okDone = Invoke-UbootFlash $fw $ubootIp $pcIp $ad.Name
    } else {
        $okDone = Invoke-Sysupgrade $fw
    }

    if ($okDone) {
        Write-Host ""
        Title "完成"
        if ($mode -eq 'uboot') {
            Write-Host "  1) 网线保持 LAN 口，浏览器打开 http://$ubootIp"
            Write-Host "  2) 默认无密码，首次登录会要求设置 root 密码"
            Write-Host "  3) 若固件内置 Argon 主题，首启动会自动启用（luci.main.mediaurlbase=/luci-static/argon）"
        } else {
            Write-Host "  浏览器打开路由器地址（若刚才选了完全重置，LAN 可能回到 192.168.1.1）"
            Write-Host "  确认服务正常后再逐项恢复自定义配置"
        }
    } else {
        Warn "流程未完成，请看上面的错误提示"
    }
} catch {
    Write-Host ""
    Write-Host ("[ERROR] " + $_.Exception.Message) -ForegroundColor Red
    Write-Host ("        位置: " + $_.InvocationInfo.PositionMessage) -ForegroundColor DarkGray
    try { Restore-NetOnce } catch { Warn ("恢复网卡失败，请手动改回: " + $_.Exception.Message) }
    exit 1
} finally {
    try { Restore-NetOnce } catch {}
    try { Stop-Transcript | Out-Null } catch {}
    try { if ($__outEnc) { [Console]::OutputEncoding = $__outEnc } } catch {}
}