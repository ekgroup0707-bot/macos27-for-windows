<#
  iPad から macOS 27 を見て操作できるようにする

  ipad.ps1 on     アプリを入れて動かし、iPad で読み取る QR コードをこの PC に出す
  ipad.ps1 off    止めて、次から自動で動かないようにする (ファイアウォールの許可も消す)

  入れたあとは、Fast-macOS27.cmd で macOS を起動すると一緒に動く。
  macOS のVMとエンジンは書き換えない。
#>
param([ValidateSet("on", "off")][string]$IpadDo = "on")
$IpadFrom = $PSScriptRoot
$IpadPort = 27027
$IpadRule = "macOS 27 iPad"

function Get-IpadDir { Join-Path $HomeDir "ipad" }
function Get-IpadExe { Join-Path (Get-IpadDir) "macos27-ipad.exe" }
function Test-Ipad { Test-Path -LiteralPath (Join-Path (Get-IpadDir) "on.txt") }

function Get-IpadProcess {
    $exe = Get-IpadExe
    return @(Get-Process -Name "macos27-ipad" -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe })
}

function Stop-Ipad {
    $was = @(Get-IpadProcess)
    if ($was) { $was | Stop-Process -Force; $was | Wait-Process -Timeout 10 -ErrorAction SilentlyContinue }
}

# 同梱のアプリを決まった場所に写す。ファイアウォールの許可は場所ごとなので、いつも同じ場所で動かす
function Copy-Ipad {
    $from = Join-Path $IpadFrom "ipad/macos27-ipad.exe"
    $to = Get-IpadExe
    if (-not (Test-Path -LiteralPath $from)) { Stop-Tool "ipad フォルダに macos27-ipad.exe が無い。zip を全部展開してから実行して" }
    if ((Test-Path -LiteralPath $to) -and (Get-FileHash -LiteralPath $from).Hash -eq (Get-FileHash -LiteralPath $to).Hash) { return }
    Stop-Ipad
    New-Item -ItemType Directory -Force -Path (Get-IpadDir) | Out-Null
    Copy-Item -LiteralPath $from -Destination $to -Force
    Unblock-File -LiteralPath $to
}

function Test-IpadRule {
    return [bool](Get-NetFirewallRule -DisplayName $IpadRule -ErrorAction SilentlyContinue | Where-Object { "$($_.Enabled)" -eq "True" })
}

# 管理者の確認が出る
function Invoke-Admin([string]$script) {
    $code = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("try { $script; exit 0 } catch { exit 1 }"))
    try { $p = Start-Process -FilePath "powershell" -Verb RunAs -Wait -PassThru -WindowStyle Hidden -ArgumentList "-NoProfile", "-EncodedCommand", $code } catch { return $false }
    return ($p.ExitCode -eq 0)
}

# 同じ Wi-Fi などの中 (LocalSubnet) からだけ、このアプリのこのポートだけを許す
function Add-IpadRule {
    if (Test-IpadRule) { return }
    Say "iPad からの接続を Windows のファイアウォールで許可する (管理者の確認が出る。同じネットワークの中からだけ)"
    $exe = (Get-IpadExe).Replace("'", "''")
    $ok = Invoke-Admin ("Get-NetFirewallRule -DisplayName '$IpadRule' -ErrorAction SilentlyContinue | Remove-NetFirewallRule; " +
        "`$null = New-NetFirewallRule -DisplayName '$IpadRule' -Direction Inbound -Action Allow -Protocol TCP -LocalPort $IpadPort -Program '$exe' -RemoteAddress LocalSubnet -Profile Any -ErrorAction Stop")
    if (-not $ok) { Say "注意: 許可できなかった。iPad からつながらないときは、iPad-Remote.cmd をもう一度開いて許可して" }
}

function Get-IpadVmDir {
    $vm = Get-Vm
    if ($vm) { return $vm.dir }
    return (Join-Path (Join-Path (Get-DataRoot) "vms") $VmName)
}

function Start-Ipad([bool]$show) {
    $arguments = @("-port", "$IpadPort", "-vm", "`"$(Get-IpadVmDir)`"")
    if ($show) { $arguments += "-open" }
    # もう動いていれば、新しい方は QR コードのページを開くだけで終わる
    Start-Process -FilePath (Get-IpadExe) -ArgumentList $arguments -WorkingDirectory (Get-IpadDir)
}

function Enable-Ipad {
    Copy-Ipad
    Add-IpadRule
    Set-Content -LiteralPath (Join-Path (Get-IpadDir) "on.txt") -Value "on" -Encoding UTF8
}

function Disable-Ipad {
    Stop-Ipad
    Remove-Item -LiteralPath (Join-Path (Get-IpadDir) "on.txt") -Force -ErrorAction SilentlyContinue
    if ((Test-IpadRule) -and -not (Invoke-Admin "Get-NetFirewallRule -DisplayName '$IpadRule' | Remove-NetFirewallRule")) {
        Say "注意: ファイアウォールの許可を消せなかった。もう一度 off にして"
    }
    Say "iPad からの操作を止めた"
}

# macOS を初めて入れるときに聞く。断っても、あとで iPad-Remote.cmd で入れられる
function Request-Ipad {
    if (Test-Ipad) { return }
    if ((Read-Host "iPad からも macOS を操作できるようにする? [y/N]") -notmatch "^(y|yes)$") { return }
    try { Enable-Ipad } catch { Say "注意: iPad 用のアプリを入れられなかった。macOS はこのまま続ける ($($_.Exception.Message))" }
}

# macOS の起動と一緒に動かす。失敗しても macOS は起動する
function Start-IpadWithMac([bool]$show) {
    if (-not (Test-Ipad)) { return }
    try {
        Copy-Ipad
        Start-Ipad $show
        Say "iPad からも操作できる。QR コードは http://127.0.0.1:$IpadPort/pc"
    } catch { Say "注意: iPad 用のアプリを動かせなかった。macOS はこのまま起動する ($($_.Exception.Message))" }
}

function Invoke-Ipad {
    . (Join-Path $IpadFrom "macos27.ps1")
    $env:REIMS_CTL_DATA_DIR = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Get-DataRoot))
    $env:REIMS_CTL_CONFIG_DIR = Join-Path $HomeDir "config"
    if ($IpadDo -eq "off") { Disable-Ipad; return }
    Enable-Ipad
    Start-Ipad $true
    Say "ブラウザに QR コードを出した。iPad のカメラで読み取って"
}

# テストと fast.ps1 は . で読み込むだけ
if ($MyInvocation.InvocationName -ne ".") {
    $ErrorActionPreference = "Stop"
    try { Invoke-Ipad } catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
}
