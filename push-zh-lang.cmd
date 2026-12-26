@echo off
setlocal
title Push Chinese Language Packs (offline)
set "PUSH_SELF=%~f0"
for /f "tokens=2 delims=:" %%a in ('chcp') do set "CP=%%a"
set "CP=%CP: =%"
if not "%CP%"=="936" if not "%CP%"=="54936" chcp 65001 >nul 2>&1
powershell -NoProfile -NoLogo -ExecutionPolicy Bypass -Command "$p=$env:PUSH_SELF; $t=[IO.File]::ReadAllText($p,[Text.Encoding]::UTF8); $i=$t.LastIndexOf('#PS_START#'); if($i -lt 0){Write-Host 'marker missing'; exit 1}; iex $t.Substring($i)"
set "RC=%ERRORLEVEL%"
echo.
echo ExitCode=%RC%
pause
exit /b
#PS_START#
# =============================================================================
# 本地推送中文语言包到 OpenWrt (不联网)
# 包目录: 脚本同目录下的 zhpkgs\*.apk
# =============================================================================
$ErrorActionPreference = 'Stop'

$__outEnc = $null
try {
    $__outEnc = [Console]::OutputEncoding
    $__cp = [Console]::OutputEncoding.CodePage
    if ($__cp -ne 936 -and $__cp -ne 54936) { [Console]::OutputEncoding = [Text.Encoding]::UTF8 }
} catch {}

function Title([string]$t) {
    Write-Host ""
    Write-Host ("=" * 60) -ForegroundColor Cyan
    Write-Host ("  " + $t) -ForegroundColor Cyan
    Write-Host ("=" * 60) -ForegroundColor Cyan
}
function Step([string]$t) { Write-Host ""; Write-Host ("--- " + $t) -ForegroundColor Cyan }
function Ok([string]$t)   { Write-Host ("  [OK] " + $t) -ForegroundColor Green }
function Warn([string]$t) { Write-Host ("  [!!] " + $t) -ForegroundColor Yellow }
function Info([string]$t) { Write-Host ("       " + $t) -ForegroundColor Gray }

function Ask([string]$prompt, [string]$default) {
    if ($default) { $v = Read-Host ("  " + $prompt + " [" + $default + "]") }
    else { $v = Read-Host ("  " + $prompt) }
    if ([string]::IsNullOrWhiteSpace($v)) { return $default }
    return $v.Trim()
}

function Invoke-Native([string]$Exe, [string[]]$Argv) {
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

$SelfPath = $env:PUSH_SELF
if (-not $SelfPath) { $SelfPath = $PSCommandPath }
$BaseDir = Split-Path -Parent $SelfPath

Title "OpenWrt 中文语言包 本地推送"

try {
    Step "步骤 1  检查本地语言包"
    $pkgDir = Join-Path $BaseDir 'zhpkgs'
    if (-not (Test-Path $pkgDir)) {
        Warn ("缺少目录: " + $pkgDir)
        Info "把 .apk 语言包放到该目录后重试"
        return
    }
    $pkgs = @(Get-ChildItem -Path $pkgDir -Filter '*.apk' -File | Sort-Object Name)
    if ($pkgs.Count -eq 0) { Warn "zhpkgs 里没有 .apk 文件"; return }
    Ok ("找到 " + $pkgs.Count + " 个语言包")
    foreach ($p in $pkgs) { Info ($p.Name + "  " + [math]::Round($p.Length / 1KB, 1) + " KB") }

    Step "步骤 2  检查 SSH 环境"
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $py) { Warn "找不到 python"; Info "安装 Python 3 后执行 pip install paramiko"; return }
    $chk = Invoke-Native $py.Source @('-c', 'import paramiko')
    if ($chk.Code -ne 0) { Warn "缺少 paramiko，请执行: pip install paramiko"; return }
    Ok ("python + paramiko: " + $py.Source)
    $env:PYTHONWARNINGS = 'ignore'

    Step "步骤 3  连接路由器"
    $guess = ''
    foreach ($a in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
        try { $g = (Get-NetIPConfiguration -InterfaceAlias $a.Name).IPv4DefaultGateway.NextHop } catch { $g = $null }
        if ($g) { $guess = $g; break }
    }
    if (-not $guess) { $guess = '192.168.1.1' }

    $target = Ask "路由器 IP" $guess
    $user = Ask "SSH 用户名" "root"
    $sec = Read-Host ("  输入 " + $user + "@" + $target + " 的密码") -AsSecureString
    $pass = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))

    $pyCode = @'
import os
import sys
import paramiko

host, user, pwd, pkgdir = sys.argv[1:5]
files = sorted([os.path.join(pkgdir, f) for f in os.listdir(pkgdir) if f.lower().endswith(".apk")])
if not files:
    print("no apk found in " + pkgdir, flush=True)
    sys.exit(2)

c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(host, 22, user, pwd, timeout=20, banner_timeout=20, auth_timeout=20)
tr = c.get_transport()
tr.set_keepalive(15)

print("connected, up to %d packages" % len(files), flush=True)

def run(cmd, timeout=180):
    chan = tr.open_session()
    chan.settimeout(timeout)
    chan.exec_command(cmd)
    out = chan.makefile("rb").read().decode("utf-8", "ignore")
    err = chan.makefile_stderr("rb").read().decode("utf-8", "ignore")
    rc = chan.recv_exit_status()
    return rc, out, err

def push(local):
    name = os.path.basename(local)
    remote = "/tmp/" + name
    size = os.path.getsize(local)
    chan = tr.open_session()
    chan.settimeout(180)
    chan.exec_command("cat > " + remote)
    with open(local, "rb") as f:
        while True:
            b = f.read(65536)
            if not b:
                break
            chan.sendall(b)
    chan.shutdown_write()
    rc = chan.recv_exit_status()
    if rc != 0:
        print("  push failed: " + name, flush=True)
        return None
    rc2, out2, _ = run("wc -c < " + remote, 30)
    rsize = int((out2.strip() or "0"))
    ok = (rsize == size)
    print("  %s -> %d/%d %s" % (name, rsize, size, "OK" if ok else "SIZE MISMATCH"), flush=True)
    return remote if ok else None

remotes = []
for f in files:
    r = push(f)
    if r:
        remotes.append(r)

if not remotes:
    print("nothing uploaded", flush=True)
    sys.exit(3)

rc, out, err = run("apk add --help 2>&1", 30)
use_nonnet = ("--no-network" in out) or ("--no-network" in err)
remote_list = " ".join(remotes)
cmd = "apk add --allow-untrusted " + ("--no-network " if use_nonnet else "") + remote_list
print("running: " + cmd, flush=True)
rc, out, err = run(cmd, 240)
if out.strip():
    print(out.strip(), flush=True)
if err.strip():
    print("STDERR: " + err.strip(), flush=True)
print("install exit=%d" % rc, flush=True)

print("--- 已安装的 zh-cn 包 ---", flush=True)
rc, out, err = run("apk info 2>/dev/null | grep -i zh-cn | sort", 60)
print(out.strip(), flush=True)

if rc == 0:
    print("--- 设置界面语言 ---", flush=True)
    rc2, out2, err2 = run("uci set luci.main.lang='zh_cn'; uci commit luci; /etc/init.d/uhttpd restart >/dev/null 2>&1; echo LANG_SET", 60)
    print(out2.strip(), flush=True)
c.close()
print("done", flush=True)
'@
    $pyFile = Join-Path $env:TEMP 'owrt_push_lang.py'
    [IO.File]::WriteAllText($pyFile, $pyCode, (New-Object Text.UTF8Encoding($false)))

    $run = Invoke-Native $py.Source @($pyFile, $target, $user, $pass, $pkgDir)
    if ($run.Output.Trim()) {
        $run.Output.Trim() -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { Info $_.Trim() }
    }
    if ($run.Code -ne 0) { Warn ("推送失败（退出码 " + $run.Code + "）"); return }

    Write-Host ""
    Title "完成"
    Write-Host "  1) 浏览器 Ctrl+F5 强刷 LuCI 页面"
    Write-Host "  2) 系统 -> 系统 -> 语言和界面，确认 Language 为 简体中文(Chinese Simplified)"
    Write-Host "  3) 若仍为英文，手动执行: uci set luci.main.lang='zh_cn'; uci commit luci; /etc/init.d/uhttpd restart"
} catch {
    Write-Host ""
    Write-Host ("[ERROR] " + $_.Exception.Message) -ForegroundColor Red
    Write-Host ("        位置: " + $_.InvocationInfo.PositionMessage) -ForegroundColor DarkGray
    exit 1
} finally {
    try { if ($__outEnc) { [Console]::OutputEncoding = $__outEnc } } catch {}
}