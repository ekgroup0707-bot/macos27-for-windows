<#
  macOS 27 を Windows で起動するツール
  対象: AMD Ryzen 5 3501U / Radeon Vega 8 と、第11世代 Core i5 (Tiger Lake) / Iris Xe。64bit Windows 10・11

  macos27.ps1 check    このPCで動くか確認する (何もインストールしない)
  macos27.ps1 setup    エンジンを入れて、GPUを確認してから macOS 27 のVMを作る
  macos27.ps1 start    macOS 27 を起動する (まだ無ければ setup から)
  macos27.ps1 update   エンジンを新しくする (Rootstock が来たら自動で切り替わる)
  macos27.ps1 status   今どの翻訳エンジンで動くかを見る
  macos27.ps1 report   うまく動かないときの記録を1つのファイルにまとめる (VMには触らない)

  エンジンは reims-vgpu (https://github.com/steelbrain/reims-vgpu)。
  arm64 の命令は QEMU の中で x86 の命令に翻訳される。
#>
param(
    [ValidateSet("check", "setup", "start", "update", "status", "report")]
    [string]$Command = "start",
    # VMとダウンロードの置き場所。一度指定すると次からも使う
    [string]$DataDir = "",
    # VMのメモリ (GB)。0 なら PC に合わせて決める
    [ValidateRange(0, 32)][int]$MemoryGB = 0,
    # 確認の質問を出さない
    [switch]$Yes
)
$ErrorActionPreference = "Stop"

$VmName     = "macos27"
$MacVersion = "27"          # Apple が今配っている macOS 27 のうち一番新しいもの
$Vcpus      = 4             # 3501U も Tiger Lake の Core i5 も4コア。1コアに1つ
$NeedDiskGB = 60            # IPSW 約25GB + 復元先 約31GB + 余裕
$HomeDir    = Join-Path $env:LOCALAPPDATA "macos27"
$EngineDir  = Join-Path $HomeDir "engine"
$Settings   = Join-Path $HomeDir "settings.json"
$GetScript  = "https://raw.githubusercontent.com/steelbrain/reims-vgpu/master/scripts/get.ps1"
$ReportFile = Join-Path $PSScriptRoot "macos27-report-$(Get-Date -Format MMdd-HHmmss).txt"
# 途中で切れた初回起動を「完成」と間違える不具合が直った版 (reims-vgpu b8dd60e) の時刻
$SafeSince  = [datetime]"2026-12-29T18:35:46Z"
# Tiger Lake と Iris Xe 用が載っている Intel のページ
$IntelPage  = "https://www.intel.com/content/www/us/en/download/864990/intel-11th-14th-gen-processor-graphics-windows.html"
# 新しく入れるときのエンジン。速い翻訳エンジンの元と同じ版に揃える
$PinnedTag  = "nightly-2026-12-30.383581f"
$FastMode   = $false        # fast.ps1 から使うときは true
# Vega 8 用が載っているページ (同じ世代の 3500U)
$DriverPage = "https://www.amd.com/en/support/downloads/drivers.html/processors/ryzen/ryzen-3000-series/amd-ryzen-5-3500u.html"
$BadDriver  = "31.0.12027.9001"     # macOS の窓を描くところで落ちたドライバ

function Say($m)  { Write-Host "==> $m" -ForegroundColor Cyan }
function Stop-Tool($m) { throw "macos27: $m" }

# ---- PCの情報 ---------------------------------------------------------------

function Test-Avx2 {
    if (-not ("Macos27.Cpu" -as [type])) {
        Add-Type -Namespace Macos27 -Name Cpu -MemberDefinition `
            '[DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(uint feature);'
    }
    # PF_AVX2_INSTRUCTIONS_AVAILABLE。古い Windows 10 はこの番号を知らず false を返す
    return [Macos27.Cpu]::IsProcessorFeaturePresent(40)
}

function Get-DataRoot {
    if ($DataDir) { return $DataDir }
    if (Test-Path -LiteralPath $Settings) {
        $kept = (Get-Content -LiteralPath $Settings -Raw -Encoding UTF8 | ConvertFrom-Json).DataDir
        if ($kept) { return $kept }
    }
    return (Join-Path $HomeDir "data")
}

function Get-PcFacts {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $sys = Get-CimInstance Win32_ComputerSystem
    $gpus = @(Get-CimInstance Win32_VideoController | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; Driver = $_.DriverVersion }
    })
    $root = [IO.Path]::GetPathRoot((Get-DataRoot))
    $drive = New-Object IO.DriveInfo $root
    [pscustomobject]@{
        Arch     = $env:PROCESSOR_ARCHITECTURE
        Cpu      = "$($cpu.Name)".Trim()
        Cores    = [int]$cpu.NumberOfCores
        Avx2     = Test-Avx2
        MemoryGB = [math]::Round($sys.TotalPhysicalMemory / 1GB, 1)
        Gpus     = $gpus
        Drive    = $root
        Format   = $drive.DriveFormat
        FreeGB   = [math]::Floor($drive.AvailableFreeSpace / 1GB)
    }
}

# VMに渡すメモリ (GB)。PCの半分、4から8の間。CPU内蔵のGPUもWindowsも同じメモリを使う
function Get-VmMemoryGB([double]$total, [int]$asked) {
    if ($asked -gt 0) { return $asked }
    return [int][math]::Min(8, [math]::Max(4, [math]::Floor($total / 2)))
}

# macOS の画面を描くGPU。AMD と Intel の内蔵GPUを見る
function Get-MainGpu($gpus) {
    return @($gpus | Where-Object { $_.Name -match "Radeon|Vega|Intel.*(Iris|UHD|Arc|Graphics)" }) | Select-Object -First 1
}
function Get-DriverPage($gpus) {
    if (@($gpus | Where-Object { $_.Name -match "Radeon|Vega" })) { return $DriverPage }
    if ("$((Get-MainGpu $gpus).Name)" -match "Intel") { return $IntelPage }
    return "AMD なら $DriverPage 、Intel なら $IntelPage"
}

# ---- 判定 -------------------------------------------------------------------

function New-Row($state, $what, $detail) {
    [pscustomobject]@{ State = $state; What = $what; Detail = $detail }
}

function Get-PcRows($pc, [bool]$haveVm) {
    if ($pc.Arch -eq "AMD64") { New-Row "OK" "Windows" "64bit (x86-64)" }
    else { New-Row "NG" "Windows" "x86-64 の64bit PowerShell が必要。今は $($pc.Arch)" }

    if ($pc.Cpu -match "3501U|11th Gen Intel.* i5-11\d+(G\d|H)") { New-Row "OK" "CPU" $pc.Cpu }
    else { New-Row "注意" "CPU" "$($pc.Cpu)。Ryzen 5 3501U と Tiger Lake の Core i5 向けの設定なので、うまくいくかはわからない" }

    if ($pc.Avx2) { New-Row "OK" "AVX2" "あり (速い翻訳エンジンに必要)" }
    else { New-Row "注意" "AVX2" "確認できない。速い翻訳エンジンは動かないかも" }

    $vm = Get-VmMemoryGB $pc.MemoryGB $MemoryGB
    if ($vm -lt 4) { New-Row "NG" "メモリ" "VMに $vm GB は少なすぎ。4GB以上にして" }
    elseif ($pc.MemoryGB -lt 5.5) { New-Row "NG" "メモリ" "$($pc.MemoryGB) GB。VMに4GB渡すとWindowsの分が足りない" }
    elseif ($vm -gt $pc.MemoryGB - 2) { New-Row "NG" "メモリ" "$($pc.MemoryGB) GB に対して VM $vm GB は多すぎ" }
    elseif ($pc.MemoryGB -lt 11) { New-Row "注意" "メモリ" "$($pc.MemoryGB) GB (VMに $vm GB)。かなりきつい。他のアプリは閉じて" }
    else { New-Row "OK" "メモリ" "$($pc.MemoryGB) GB (VMに $vm GB)" }

    if ($pc.Format -like "FAT*") { New-Row "NG" "ディスク" "$($pc.Drive) は $($pc.Format) で、4GB以上のファイルを置けない" }
    elseif ($haveVm) { New-Row "OK" "ディスク" "VMは作成済み。空き $($pc.FreeGB) GB" }
    elseif ($pc.FreeGB -lt $NeedDiskGB) { New-Row "NG" "ディスク" "$($pc.Drive) の空きは $($pc.FreeGB) GB。$NeedDiskGB GB 必要 (-DataDir で別ドライブにできる)" }
    else { New-Row "OK" "ディスク" "$($pc.Drive) の空き $($pc.FreeGB) GB" }

    $gpu = Get-MainGpu $pc.Gpus
    if ($gpu) { New-Row "OK" "GPUドライバ" "$($gpu.Name) ($($gpu.Driver))" }
    else { New-Row "NG" "GPUドライバ" "AMD か Intel のGPUのドライバが見つからない。入れて。$(Get-DriverPage $pc.Gpus)" }
}

# reims-vgpu-compile.exe devices の出力: gpu か cpu、名前、足りない機能... のタブ区切り。最後の行は listed
function Get-GpuRow([string[]]$lines, [string]$page = $DriverPage) {
    $lines = @($lines | ForEach-Object { "$_".TrimEnd("`r") } | Where-Object { $_ })
    if (-not $lines -or $lines[-1] -ne "listed") { return New-Row "NG" "GPUの機能" "エンジンのGPU確認が最後まで動かなかった" }
    $gpus = @($lines | Select-Object -SkipLast 1 | ForEach-Object {
        $p = $_ -split "`t"
        [pscustomobject]@{ Kind = $p[0]; Name = $p[1]; Lacks = @($p | Select-Object -Skip 2) }
    } | Where-Object { $_.Kind -eq "gpu" })
    $good = @($gpus | Where-Object { $_.Lacks.Count -eq 0 })
    if ($good) { return New-Row "OK" "GPUの機能" "$($good[0].Name) は必要なVulkanの機能が全部ある" }
    if ($gpus) { return New-Row "NG" "GPUの機能" "$($gpus[0].Name) に足りない機能: $($gpus[0].Lacks -join ', ')。ドライバを新しくすると足りることがある: $page" }
    return New-Row "NG" "GPUの機能" "Vulkanで使えるGPUが無い。ドライバを入れて: $page"
}

function Show-Rows($rows) {
    foreach ($r in $rows) {
        $color = switch ($r.State) { "OK" { "Green" } "NG" { "Red" } default { "Yellow" } }
        Write-Host ("[{0}] {1}: {2}" -f $r.State, $r.What, $r.Detail) -ForegroundColor $color
    }
    return
}

function Assert-Rows($rows) {
    Show-Rows $rows
    $bad = @($rows | Where-Object { $_.State -eq "NG" })
    if ($bad) { Stop-Tool "NG が $($bad.Count) 個あるので、ここで止めた。macOS のダウンロードはまだ始めていない" }
}

# ---- エンジン ---------------------------------------------------------------

function Get-Ctl { Join-Path $EngineDir "bin\reims-ctl.exe" }

function Test-Engine { Test-Path -LiteralPath (Get-Ctl) }

# reims-ctl を動かして画面にそのまま出す
function Invoke-Ctl([string[]]$arguments) {
    & (Get-Ctl) @arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { Stop-Tool "reims-ctl $($arguments[0]) が失敗した (終了コード $LASTEXITCODE)。理由は上の行" }
}

# reims-ctl や補助プログラムの出力を UTF-8 で受け取る
function Read-Program([string]$exe, [string[]]$arguments) {
    $was = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
        $out = & $exe @arguments
        if ($LASTEXITCODE -ne 0) { Stop-Tool "$(Split-Path $exe -Leaf) $($arguments[0]) が失敗した (終了コード $LASTEXITCODE)" }
        return $out
    } finally { [Console]::OutputEncoding = $was }
}

function Get-Vm {
    if (-not (Test-Engine)) { return }
    $json = (Read-Program (Get-Ctl) @("list", "--json")) -join "`n"
    # 5.1 の ConvertFrom-Json は配列を1つの物として渡すので、先に変数に入れる
    $vms = ConvertFrom-Json $json
    return $vms | Where-Object { $_.name -eq $VmName } | Select-Object -First 1
}

function Test-Vm { return [bool](Get-Vm) }

# 復元のあと、macOS の初回起動がまだ終わっていない印
function Test-FirstBootLeft($vm) { Test-Path -LiteralPath (Join-Path $vm.dir "isc.pre-eacs") }

# 直った版でないエンジンで、もう一度起動しても安全か。前回の qemu.log で決める
#   reset : macOS が自分で再起動して終わった。次の start が仕上げる
#   early : 起動から60秒以内にエンジンが落ちた。macOS はまだディスクの準備を始めていない
#   none  : まだ一度も起動していない
#   unsure: 途中で切れたかもしれない。直った版を待つ
function Get-LastBoot($vm) {
    $file = Join-Path (Join-Path $vm.dir "logs") "qemu.log"
    if (-not (Test-Path -LiteralPath $file)) { return "none" }
    $lines = @(Get-Content -LiteralPath $file -Encoding UTF8)
    if ($lines -match "reason=(1|8|9)\b|guest-panic") { return "unsure" }
    if ($lines -match "VM reset asked for: guest-reset") { return "reset" }
    $utc = [Globalization.DateTimeStyles]"AssumeUniversal, AdjustToUniversal"
    $c = [Globalization.CultureInfo]::InvariantCulture
    $began = $null; $died = $null
    foreach ($l in $lines) {
        if (-not $began -and $l -match " started $VmName at (\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) ([+-]\d\d):?(\d\d)") {
            $began = [datetime]::Parse("$($Matches[1]) $($Matches[2]):$($Matches[3])", $c, $utc)
        }
        if ($l -match "^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)\S* reims-vgpu: exception .*the process ends") {
            $died = [datetime]::Parse("$($Matches[1])Z", $c, $utc)
        }
    }
    if ($began -and $died -and ($died - $began).TotalSeconds -ge 0 -and ($died - $began).TotalSeconds -le 60) { return "early" }
    return "unsure"
}

function Get-EngineDate {
    $file = Join-Path $EngineDir "VERSION"
    if (-not (Test-Path -LiteralPath $file)) { return [datetime]::MinValue }
    $line = @(Get-Content -LiteralPath $file | Where-Object { $_ -match "^committed \S" }) | Select-Object -First 1
    if (-not $line) { return [datetime]::MinValue }
    return ([datetime]($line -split " ")[1]).ToUniversalTime()
}

# QEMU と同じフォルダにある。最初は qemu\bin、update のあとは qemu-<版>\bin
function Find-GpuHelper {
    $dirs = @()
    $file = Join-Path $EngineDir "VERSION"
    if (Test-Path -LiteralPath $file) {
        # VERSION の「reims-vgpu <版>」の行
        $line = @(Get-Content -LiteralPath $file | Where-Object { $_ -match "^reims-vgpu \S" }) | Select-Object -First 1
        if ($line) { $dirs += "qemu-" + ($line -split " ")[1].Trim() }
    }
    $dirs += "qemu"
    foreach ($d in $dirs) {
        $exe = Join-Path (Join-Path $EngineDir $d) "bin\reims-vgpu-compile.exe"
        if (Test-Path -LiteralPath $exe) { return $exe }
    }
}

function Read-GpuRow {
    $helper = Find-GpuHelper
    if (-not $helper) { return New-Row "NG" "GPUの機能" "エンジンに reims-vgpu-compile.exe が無い" }
    return Get-GpuRow (Read-Program $helper @("devices")) (Get-DriverPage (Get-PcFacts).Gpus)
}

# インストーラーが「一番新しい nightly」を選ぶ1行だけを、決めた版に替える。その行が無くなっていたら空を返す
function Get-PinnedSource([string]$source) {
    $line = '$tag = [regex]::Match($feed, "/releases/tag/(nightly-[0-9a-f.-]+)").Groups[1].Value'
    if (-not $source.Contains($line)) { return "" }
    return $source.Replace($line, "`$tag = '$PinnedTag'")
}

function Install-Engine {
    if (Test-Engine) { return }
    Say "エンジン (reims-vgpu の nightly) を $EngineDir に入れる"
    New-Item -ItemType Directory -Force -Path $HomeDir | Out-Null
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    Write-Host "最後に reims-ctl のウィンドウが開いたら閉じていい。"
    # 配布元のインストーラー。中で SHA256SUMS と照合する
    $source = [string](Invoke-RestMethod -Uri $GetScript -UseBasicParsing)
    $pinned = Get-PinnedSource $source
    if ($pinned) {
        try { & ([scriptblock]::Create($pinned)) -Channel nightly -Dir $EngineDir }
        catch { Say "$PinnedTag を入れられなかった ($($_.Exception.Message))。一番新しい版にする" }
    }
    if (-not (Test-Engine)) { & ([scriptblock]::Create($source)) -Channel nightly -Dir $EngineDir }
    if (-not (Test-Engine)) { Stop-Tool "エンジンが入らなかった" }
}

function Show-Engine {
    $kind = @(Read-Program (Get-Ctl) @("show", $VmName) | Where-Object { $_ -match "arm64 macOS guest" }) | Select-Object -First 1
    if (-not $kind) { Say "翻訳エンジンを読み取れなかった"; return }
    if ($kind -match "TCG") { Say "翻訳エンジン: TCG (遅い方)。Windows用 Rootstock が公開されたら update で切り替わる" }
    else { Say "翻訳エンジン: $("$kind".Trim())" }
}

# ---- コマンド ---------------------------------------------------------------

function Confirm-Step($question) {
    if ($Yes) { return }
    if ((Read-Host "$question [y/N]") -notmatch "^(y|yes)$") { Stop-Tool "やめた" }
}

function Invoke-Check {
    $rows = @(Get-PcRows (Get-PcFacts) (Test-Vm))
    if (Test-Engine) { $rows += Read-GpuRow }
    else { $rows += New-Row "注意" "GPUの機能" "エンジンを入れたあと、macOSのダウンロード前に確認する" }
    Show-Rows $rows
}

function Invoke-Setup {
    if (Test-Vm) { Say "VM '$VmName' はもうある"; return }
    $pc = Get-PcFacts
    Assert-Rows @(Get-PcRows $pc $false)
    Install-Engine
    # ここが本番の判定。25GBのダウンロードより先にやる
    Assert-Rows @(Read-GpuRow)

    $memory = Get-VmMemoryGB $pc.MemoryGB $MemoryGB
    Write-Host ""
    Write-Host "macOS $MacVersion を Apple から約25GBダウンロードして、VMを作る。"
    Write-Host "  CPU $Vcpus 個 / メモリ $memory GB / 置き場所 $(Get-DataRoot)"
    if (-not $FastMode) { Write-Host "  TCG での動作はかなり遅い。普段使いの速さにはならない。" }
    Write-Host "  Apple の使用許諾は、macOS を Apple 製のMacで使う前提になっている。"
    Confirm-Step "続ける?"
    Invoke-Ctl @("create", $VmName, "--ipsw", $MacVersion, "--cpus", "$Vcpus", "--memory", "${memory}G", "--resolution", "1280x720")
    Say "VMができた"
}

function Invoke-Start {
    if (@((Get-PcFacts).Gpus | Where-Object { $_.Driver -eq $BadDriver })) {
        Stop-Tool "Vega 8 のドライバがまだ $BadDriver で、macOS の窓を出すところで落ちる。26.12.1 を入れてWindowsを再起動してから、もう一度実行して: $DriverPage"
    }
    if (-not (Test-Vm)) { Invoke-Setup }
    $vm = Get-Vm
    # 止まっているVMの初回起動が残っているなら、先にエンジンを安全な版にする。動いているVMには触らない
    if ($vm.state -eq "stopped" -and (Test-FirstBootLeft $vm) -and (Get-EngineDate) -lt $SafeSince.ToUniversalTime()) {
        Say "初回起動が残っている。続ける前にエンジンを新しくする (VMは消さない)"
        Invoke-Ctl @("update", "--channel", "nightly")
        if ((Get-EngineDate) -lt $SafeSince.ToUniversalTime()) {
            $last = Get-LastBoot $vm
            if ($last -eq "unsure") {
                Stop-Tool "前回の初回起動が途中で切れたかもしれない。修正入りのエンジンはまだ配布されていないので、起動しなかった。VMはそのまま。配布されてからもう一度実行して"
            }
            Say "修正版はまだ無いけど、前回の記録から、このまま続けても安全とわかった ($last)"
        }
    }
    Show-Engine
    Say "macOS 27 を起動する。初回は準備で長くかかる。終わるまで、この窓もmacOSの窓も閉じないで"
    for ($try = 1; ; $try++) {
        try { Invoke-Ctl @("start", $VmName); return } catch {
            $why = $_.Exception.Message
            # 今のエンジンは、初回起動がうまく終わってもエラーで止まることがある。もう一度 start すれば仕上がる
            $vm = Get-Vm
            if ($try -lt 3 -and $vm.state -eq "stopped" -and (Test-FirstBootLeft $vm) -and (Get-LastBoot $vm) -eq "reset") {
                Say "初回起動は macOS 自身の再起動で終わっている。続きを仕上げる"
                continue
            }
            Invoke-Report
            throw $why
        }
    }
}

function Invoke-Update {
    if (-not (Test-Engine)) { Install-Engine } else { Invoke-Ctl @("update", "--channel", "nightly") }
    if (Test-Vm) { Show-Engine }
}

function Invoke-Status {
    if (-not (Test-Vm)) { Say "VMはまだ無い。start で作れる"; return }
    Invoke-Ctl @("show", $VmName)
    Show-Engine
}

# 1項目分の記録。読めないものがあっても残りは続ける
function Get-Section($title, [scriptblock]$body) {
    "", "======== $title"
    try { & $body | Out-String -Width 400 } catch { "(読めなかった: $($_.Exception.Message))" }
}

function Get-CrashEvents {
    $since = (Get-Date).AddDays(-1)
    Get-WinEvent -FilterHashtable @{ LogName = "Application"; Level = 1, 2, 3, 4; StartTime = $since } -ErrorAction SilentlyContinue |
        Where-Object { $_.Message -match "qemu-system" } | Select-Object -First 5 | Format-List TimeCreated, ProviderName, Id, Message
    Get-WinEvent -FilterHashtable @{ LogName = "System"; ProviderName = "Display"; StartTime = $since } -ErrorAction SilentlyContinue |
        Select-Object -First 5 | Format-List TimeCreated, Id, Message
}

function Invoke-Report {
    $vm = Get-Vm
    $text = @(
        "macos27 report $(Get-Date -Format s)"
        Get-Section "エンジン" { Get-Content -LiteralPath (Join-Path $EngineDir "VERSION") }
        Get-Section "PC" { Get-PcFacts | Format-List Cpu, MemoryGB, Drive, FreeGB; (Get-PcFacts).Gpus | Format-List
            "空きメモリ: $([math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1)) GB" }
        Get-Section "GPUの機能" { Read-Program (Find-GpuHelper) @("devices") }
        if ($vm) {
            Get-Section "VMの状態" { Read-Program (Get-Ctl) @("show", $VmName) }
            $log = Join-Path $vm.dir "logs"
            Get-Section "VMのファイル" { Get-ChildItem -LiteralPath $vm.dir | Format-Table Name, Length, LastWriteTime }
            Get-Section "qemu.log の最初" { Get-Content -LiteralPath (Join-Path $log "qemu.log") -TotalCount 120 -Encoding UTF8 }
            Get-Section "qemu.log の最後" { Get-Content -LiteralPath (Join-Path $log "qemu.log") -Tail 200 -Encoding UTF8 }
            Get-Section "serial.log の最後" { Get-Content -LiteralPath (Join-Path $log "serial.log") -Tail 100 -Encoding UTF8 }
        }
        Get-Section "Windowsの記録" { Get-CrashEvents }
    ) -join "`r`n"
    # ユーザー名の入ったパスを隠す
    if ($env:USERPROFILE) { $text = $text -replace [regex]::Escape($env:USERPROFILE), "~" }
    Set-Content -LiteralPath $ReportFile -Value $text -Encoding UTF8
    if ($vm) { Say "VMの状態: $($vm.state)" }
    Say "記録をまとめた: $ReportFile"
}

function Invoke-Main {
    $root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Get-DataRoot))
    if ($DataDir) {
        $script:DataDir = $root
        New-Item -ItemType Directory -Force -Path $HomeDir | Out-Null
        @{ DataDir = $root } | ConvertTo-Json | Set-Content -LiteralPath $Settings -Encoding UTF8
    }
    # このツールのVMだけの置き場所。他の reims-ctl の設定やVMには触らない
    $env:REIMS_CTL_DATA_DIR = $root
    $env:REIMS_CTL_CONFIG_DIR = Join-Path $HomeDir "config"
    switch ($Command) {
        "check"  { Invoke-Check }
        "setup"  { Invoke-Setup }
        "start"  { Invoke-Start }
        "update" { Invoke-Update }
        "status" { Invoke-Status }
        "report" { Invoke-Report }
    }
}

# テストは . で読み込むだけ
if ($MyInvocation.InvocationName -ne ".") {
    try { Invoke-Main } catch {
        Write-Host $_.Exception.Message -ForegroundColor Red
        exit 1
    }
}
