<#
  macOS 27 を、速い翻訳エンジン (Rootstock の Windows 版) で起動する

  fast.ps1 start   準備と短い確認をしてから、いつもの macos27 のVMを速いエンジンで起動する
  fast.ps1 start -Full   最初から全画面で開く
  fast.ps1 test    確認だけして、VMは起動しない

  初めてのPCなら、エンジンを入れて macOS 27 のVMを作るところから始める。
  今のエンジン (engine フォルダ) は書き換えない。速い方は隣の fast-qemu に別に作る。
  いつもの Start-macOS27.cmd なら、今までどおり遅い方で動く。
#>
param(
    [ValidateSet("start", "test")][string]$Do = "start",
    # 最初から全画面で開く。開いたあとは Ctrl+Alt+Enter で切り替えられる
    [switch]$Full,
    # VMのメモリ (GB)。0 なら起動のたびに自動で決める
    [ValidateRange(0, 32)][int]$Memory = 0
)
$ErrorActionPreference = "Stop"
$FastRoot = $PSScriptRoot
. (Join-Path $FastRoot "macos27.ps1")
. (Join-Path $FastRoot "ipad.ps1")      # iPad から操作するアプリ

$FastQemu   = Join-Path $HomeDir "fast-qemu"
$FastMode   = $true
$FastBuild  = "383581f-3"        # 同梱の部品の版。変わったら fast-qemu を作り直す
$QemuCommit = "7747a17a7e39b273985efc0d8038f3c56d4a2ec4"
$LeastGB    = 4                  # macOS 27 に渡す最小
$MostGB     = 32                 # エンジンが受け取れる最大
$FastLog    = Join-Path $FastRoot "fast-log.txt"

function Note($m) { Add-Content -LiteralPath $FastLog -Value $m -Encoding UTF8 }

function Get-EngineLine([string]$start) {
    $line = @(Get-Content -LiteralPath (Join-Path $EngineDir "VERSION") | Where-Object { $_ -like "$start *" }) | Select-Object -First 1
    if ($line) { return ($line -split " ")[1].Trim() }
}

function Get-VmMiB($vm) {
    $line = @(Get-Content -LiteralPath (Join-Path $vm.dir "vm.toml") -Encoding UTF8 | Where-Object { $_ -match "^\s*memory_mib\s*=\s*\d+" }) | Select-Object -First 1
    if ("$line" -match "=\s*(\d+)") { return [int]$Matches[1] }
    return 0
}

function Test-VmBorderless($vm) {
    return [bool](Get-Content -LiteralPath (Join-Path $vm.dir "vm.toml") -Encoding UTF8 | Where-Object { $_ -match "^\s*borderless\s*=\s*true" })
}

# 今 Windows が渡せる量 (MiB)。Room はページファイル込み、Free は物理メモリだけ
function Get-MemoryNow {
    $os = Get-CimInstance Win32_OperatingSystem
    [pscustomobject]@{ Room = [math]::Floor($os.FreeVirtualMemory / 1024); Free = [math]::Floor($os.FreePhysicalMemory / 1024) }
}

# VMに渡す量 (GB) を決める。
# エンジンは「PC全体 - VM」の半分 (1から4GB) まで使う。だから、ほかのアプリとWindowsが今使っている量の
# 2倍を全体から引くと、全部が物理メモリに収まる。上限はPCの6割で、14.9GBなら9GB
function Get-AutoGB([double]$pcGB, $now, [bool]$waited) {
    $used = [math]::Max([double]0, [double]($pcGB - $now.Free / 1024))   # 整数を混ぜると丸められる
    $fit = [math]::Round($pcGB - 2 * $used)
    if ($waited) { $fit-- }
    # ページファイル込みで、エンジンと画面の分に3GB残す
    $room = [math]::Floor($now.Room / 1024) - 3
    $top = [math]::Min($MostGB, [math]::Round($pcGB * 0.6))
    return [int][math]::Max($LeastGB, [math]::Min($top, [math]::Min($fit, $room)))
}

# 前回、エンジンがメモリをどれだけ使ったか、足りなくて待ったかを記録に残す
function Read-LastMemory($vm) {     # 待たされていたら true
    $file = Join-Path (Join-Path $vm.dir "logs") "qemu.log"
    if (-not (Test-Path -LiteralPath $file)) { return $false }
    $lines = @(Get-Content -LiteralPath $file -Encoding UTF8 | Where-Object { $_ -match "rootstock: .*(may use|came to use|no memory left)" } | Select-Object -Last 10)
    Note "---- 前回のメモリ"
    $lines | ForEach-Object { Note $_ }
    return [bool]($lines -match "no memory left|had to wait")
}

# 速いエンジンが使う Windows の機能の状態: ok / off (機能がオフ) / stopped (機能はあるのに動いていない)
function Get-Platform {
    if (-not (Test-Path -LiteralPath (Join-Path $env:SystemRoot "System32\WinHvPlatform.dll"))) { return "off" }
    try {
    if (-not ("Macos27.Whp" -as [type])) {
        Add-Type -Namespace Macos27 -Name Whp -MemberDefinition `
            '[DllImport("WinHvPlatform.dll")] public static extern int WHvGetCapability(int code, byte[] value, uint size, out uint written);'
    }
    $value = New-Object byte[] 8; $written = [uint32]0
    # 0 は WHvCapabilityCodeHypervisorPresent
    $code = [Macos27.Whp]::WHvGetCapability(0, $value, 8, [ref]$written)
    if ($code -eq 0 -and [BitConverter]::ToInt32($value, 0)) { return "ok" }
    return "stopped"
    } catch {
        # 聞けなかっただけなら止めない。このあとの「確認 1/2」が本当に動かして決める
        Note "仮想化の状態を聞けなかった: $($_.Exception.Message)"
        return "ok"
    }
}

# 管理者の確認画面が出る。Windows の機能を1つオンにするだけで、再起動はしない
function Enable-Platform {
    $do = 'try { $null = Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All -NoRestart -ErrorAction Stop; exit 0 } catch { exit 1 }'
    $code = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($do))
    try { $p = Start-Process -FilePath "powershell" -Verb RunAs -Wait -PassThru -ArgumentList "-NoProfile", "-EncodedCommand", $code } catch { return $false }
    return ($p.ExitCode -eq 0)
}

function Assert-Platform {
    $is = Get-Platform
    Note "Windows ハイパーバイザー プラットフォーム: $is"
    if ($is -eq "ok") { return }
    if ($is -eq "off") {
        Say "速いエンジンには Windows の機能「Windows ハイパーバイザー プラットフォーム」が要る。今はオフ"
        Confirm-Step "オンにする? (管理者の確認が出る。あとでPCの再起動が必要)"
        if (-not (Enable-Platform)) { Stop-Tool "オンにできなかった。「Windows の機能の有効化または無効化」で「Windows ハイパーバイザー プラットフォーム」にチェックを入れて、再起動して" }
        Stop-Tool "オンにした。PCを再起動してから、もう一度このファイルを開いて。続きから進む"
    }
    Stop-Tool "Windows の仮想化が動いていない。まずPCを再起動して。それでもだめなら、BIOS (UEFI) で仮想化 (Intel VT-x / AMD SVM) をオンにして"
}

# 公式の QEMU から要るものを写し、同梱の部品を上に置く。途中で切れたら次に作り直す
function Install-Fast {
    $done = Join-Path $FastQemu "ready.txt"
    $want = "$FastBuild $(Get-EngineLine 'reims-vgpu')"
    if ((Test-Path -LiteralPath $done) -and "$(Get-Content -LiteralPath $done -TotalCount 1)" -eq $want) { return }
    Say "速いエンジンを用意する (約400MB。今のエンジンはそのまま)"
    $from = Split-Path (Split-Path (Find-GpuHelper))
    if (Test-Path -LiteralPath $FastQemu) { Remove-Item -LiteralPath $FastQemu -Recurse -Force }
    $bin = Join-Path $FastQemu "bin"
    New-Item -ItemType Directory -Force -Path $bin | Out-Null
    Copy-Item -LiteralPath (Join-Path $from "share") -Destination $FastQemu -Recurse
    Get-ChildItem -LiteralPath (Join-Path $from "bin") | Where-Object { $_.Name -like "*.dll" -or $_.Name -eq "qemu-img.exe" } |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $bin }
    foreach ($d in "bin", "share") {
        Get-ChildItem -LiteralPath (Join-Path $FastRoot "qemu/$d") | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $FastQemu $d) -Force
        }
    }
    Get-ChildItem -LiteralPath $FastQemu -Recurse -File | Unblock-File
    Set-Content -LiteralPath $done -Value $want -Encoding UTF8
}

# 同梱の QEMU を1回動かす。$until が $watch に出るか、時間が来たら止める
function Invoke-Qemu([string]$name, [string[]]$arguments, [int]$seconds, [string]$watch, [string]$until) {
    $dir = Join-Path $FastRoot "test"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $out = Join-Path $dir "$name-out.txt"; $err = Join-Path $dir "$name-err.txt"
    $p = Start-Process -FilePath $env:REIMS_CTL_QEMU -ArgumentList $arguments -WorkingDirectory $dir `
        -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    $null = $p.Handle
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $hit = $false
    while (-not $p.WaitForExit(500)) {
        if ($watch) {
            $text = ""
            try {
                $s = New-Object IO.FileStream((Join-Path $dir $watch), [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
                try { $text = (New-Object IO.StreamReader $s).ReadToEnd() } finally { $s.Dispose() }
            } catch { }
            if ($text.Contains($until)) { $hit = $true; $p.Kill(); break }
        }
        if ($clock.Elapsed.TotalSeconds -ge $seconds) { $p.Kill(); break }
    }
    $p.WaitForExit()
    $said = (@($out, $err) | ForEach-Object { Get-Content -LiteralPath $_ -Raw -Encoding UTF8 -ErrorAction SilentlyContinue }) -join "`n"
    Note "---- $name  終了コード $($p.ExitCode)  $([math]::Round($clock.Elapsed.TotalSeconds, 1))秒  目印 $hit"
    Note $said
    [pscustomobject]@{ Code = $p.ExitCode; Hit = $hit; Seconds = $clock.Elapsed.TotalSeconds; Text = $said }
}

function New-Blank([string]$file, [long]$size) {
    $s = [IO.File]::Create($file)
    try { $s.SetLength($size) } finally { $s.Dispose() }
}

# macOS のVMと同じ形の機械を、空のディスクで起動する。君のVMのファイルは使わない
function Test-Fast {
    Say "確認 1/2: このPCでエンジンが動くか"
    $check = Invoke-Qemu "check" @("-machine", "none", "-nodefaults", "-display", "none", "-accel", "rootstock,check=27.3") 60 "" ""
    Say "$(@($check.Text -split "\r?\n" | Where-Object { $_ -match "Rootstock" }) | Select-Object -Last 1)"
    if ($check.Code -ne 0) { Stop-Tool "速いエンジンがこのPCで動かない。fast-log.txt を送って" }
    Say "確認 2/2: Mac の形の機械と画面の部品 (空のディスク、最大90秒)"
    $dir = Join-Path $FastRoot "test"
    New-Blank (Join-Path $dir "disk.img") 64MB
    New-Blank (Join-Path $dir "aux.img") 34MB
    Copy-Item -LiteralPath (Join-Path $FastRoot "firmware/ambrosia.bin") -Destination $dir -Force
    Remove-Item -LiteralPath (Join-Path $dir "serial.txt") -ErrorAction SilentlyContinue
    $window = $env:REIMS_VGPU_WINDOW
    $env:REIMS_VGPU_WINDOW = "0"
    try {
        $boot = Invoke-Qemu "mac" @("-accel", "rootstock", "-machine", "vmapple,uuid=0x1234", "-m", "2048M", "-smp", "$Vcpus",
            "-bios", "ambrosia.bin", "-nodefaults", "-nic", "none", "-display", "none", "-monitor", "none", "-serial", "file:serial.txt",
            "-drive", "file=aux.img,if=pflash,format=raw", "-drive", "file=disk.img,if=pflash,format=raw",
            "-drive", "file=aux.img,if=none,id=aux,format=raw", "-drive", "file=disk.img,if=none,id=root,format=raw",
            "-device", "vmapple-virtio-blk-pci,variant=aux,drive=aux", "-device", "vmapple-virtio-blk-pci,variant=root,drive=root",
            "-device", "reims-graphics-pci,id=gfx,resolution=1280x720") 90 "serial.txt" "can't read the boot objects"
    } finally { $env:REIMS_VGPU_WINDOW = $window }
    Note "---- serial"
    Note ([string](Get-Content -LiteralPath (Join-Path $dir "serial.txt") -Raw -ErrorAction SilentlyContinue))
    if (-not $boot.Hit) { Stop-Tool "Mac の形の機械が最後まで起動しなかった。macOS のVMには触っていない。fast-log.txt を送って" }
    Say ("OK  ファームウェアまで {0:n1}秒" -f $boot.Seconds)
}

# 比べる道具: 小さいARM版Linuxで、CPUどうしの受け渡し、プロセス作成、計算の時間を測る。答えが違えば $null
$CompareNames = "hand0", "hand20", "hand50", "hand150", "fork", "one", "all"
function Read-Compare([string]$text) {
    $m = [regex]::Match($text, "compare: cpus (\d+) hand0 (\S+) hand20 (\S+) hand50 (\S+) hand150 (\S+) fork (\S+) one (\S+) all (\S+) right")
    if (-not $m.Success) { return $null }
    $c = [Globalization.CultureInfo]::InvariantCulture
    # 作業そのものを引いた時間なので、0以下は測り損ない。小さすぎる値は0.1に揃える
    return @(2..8 | ForEach-Object { [math]::Max([double]0.0001, [double]::Parse($m.Groups[$_].Value, $c)) })
}
function Measure-Engine([string]$monitor, [int]$cpus) {
    $dir = Join-Path $FastRoot "test"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    foreach ($f in "Image", "compare.cpio", $monitor) { Copy-Item -LiteralPath (Join-Path $FastRoot "compare/$f") -Destination $dir -Force }
    $serial = Join-Path $dir "compare.txt"
    Remove-Item -LiteralPath $serial -ErrorAction SilentlyContinue
    $null = Invoke-Qemu "compare-$monitor-$cpus" @("-M", "virt,gic-version=3", "-accel", "rootstock,monitor=$monitor,store=", "-smp", "$cpus", "-m", "512M",
        "-nodefaults", "-nic", "none", "-display", "none", "-monitor", "none", "-serial", "file:compare.txt", "-no-reboot",
        "-kernel", "Image", "-initrd", "compare.cpio", "-append", '"console=ttyAMA0 panic=-1"') 60 "" ""
    $text = [string](Get-Content -LiteralPath $serial -Raw -ErrorAction SilentlyContinue)
    Note (($text -split "\r?\n" | Where-Object { $_ -match "compare:|panic|rootstock" }) -join "`n")
    return Read-Compare $text
}
# 2回ずつの速い方どうしを比べた倍率 (1より大きければ新しい方が速い)。全体は幾何平均
function Get-Gain($old, $new) {
    $each = @(for ($i = 0; $i -lt 7; $i++) { [math]::Min($old[0][$i], $old[1][$i]) / [math]::Min($new[0][$i], $new[1][$i]) })
    $sum = [double]0; $each | ForEach-Object { $sum += [math]::Log($_) }
    [pscustomobject]@{ Each = $each; All = [math]::Exp($sum / 7) }
}
# 新旧のエンジンを一度だけ比べて、速い方を fast-qemu に置く
function Select-Engine {
    $file = Join-Path $FastQemu "engine.txt"
    if (Test-Path -LiteralPath $file) { Say "エンジン: $(Get-Content -LiteralPath $file -TotalCount 1 -Encoding UTF8)"; return }
    Say "新旧のエンジンの速さをこのPCで比べる (最初の1回だけ、長くて4分。他のアプリは触らないで)"
    $old = @(); $new = @()
    foreach ($which in "old", "new", "new", "old") {
        $got = Measure-Engine "$which.bin" $Vcpus
        if ($got) { if ($which -eq "old") { $old += , $got } else { $new += , $got } }
    }
    $pick = "old"
    if ($new.Count -lt 2) { $why = "前の版 (新しい版は最後まで動かなかった)" }
    elseif ($old.Count -lt 2) { $why = "前の版 (比べられなかった)" }
    else {
        $gain = Get-Gain $old $new
        $names = "受け渡し(すぐ)", "受け渡し(20us)", "受け渡し(50us)", "受け渡し(150us)", "プロセス作成", "計算(1個)", "計算(全部)"
        for ($i = 0; $i -lt 7; $i++) { $line = "  $($names[$i]): {0:n2}倍" -f $gain.Each[$i]; Write-Host $line; Note $line }
        # 同じエンジンどうしでも数%はぶれる。差がぶれの範囲なら、開発元の修正が入っている新しい版にする
        if ($gain.All -ge 1.05) { $pick = "new"; $why = "新しい版 (平均 {0:n2}倍の速さ)" -f $gain.All }
        elseif ($gain.All -ge 0.95) { $pick = "new"; $why = "新しい版 (平均 {0:n2}倍で、速さはほぼ同じ)" -f $gain.All }
        else { $why = "前の版 (新しい版は平均 {0:n2}倍で、このPCでは速くない)" -f $gain.All }
    }
    Copy-Item -LiteralPath (Join-Path $FastRoot "compare/$pick.bin") -Destination (Join-Path $FastQemu "share/rootstock.bin") -Force
    # 次に速くするための記録だけ。VMのCPU数は変えない
    if ($pick -eq "new" -and [Environment]::ProcessorCount -ge 8) { $null = Measure-Engine "new.bin" 8 }
    if ($old.Count -or $new.Count) { Set-Content -LiteralPath $file -Value $why -Encoding UTF8 }
    Say "使うエンジン: $why"; Note "使うエンジン: $why"
}

function Invoke-Fast {
    if (-not (Test-Path -LiteralPath (Join-Path $FastRoot "qemu/bin/qemu-system-aarch64.exe"))) {
        Stop-Tool "速いエンジンの本体が無い。ソースだけを落としていると動かない。GitHub の Releases にある zip を落として、展開してから実行して"
    }
    Set-Content -LiteralPath $FastLog -Value "macos27 fast $FastBuild $(Get-Date -Format s)" -Encoding UTF8
    $env:REIMS_CTL_DATA_DIR = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Get-DataRoot))
    $env:REIMS_CTL_CONFIG_DIR = Join-Path $HomeDir "config"
    $vm = Get-Vm
    $pc = Get-PcFacts
    Note "PC: $($pc.Cpu) / $(@($pc.Gpus | ForEach-Object { "$($_.Name) $($_.Driver)" }) -join ', ') / $($pc.MemoryGB)GB / 空き $($pc.FreeGB)GB"
    if (-not $vm) { Assert-Rows @(Get-PcRows $pc $false) }
    elseif ($vm.state -ne "stopped") { Stop-Tool "macOS が今動いてる ($($vm.state))。何も変えなかった。macOS をシステム終了してから、もう一度実行して" }
    Assert-Platform
    Install-Engine
    if (-not $vm) { Assert-Rows @(Read-GpuRow) }
    if ((Get-EngineLine "vendor/qemu") -ne $QemuCommit) {
        Say "いつものエンジンを新しくする (VMは消さない)"
        Invoke-Ctl @("update", "--channel", "nightly")
    }
    Note (Get-Content -LiteralPath (Join-Path $EngineDir "VERSION") | Out-String)
    if ((Get-EngineLine "vendor/qemu") -ne $QemuCommit) {
        Say "注意: いつものエンジンの版が、この速いエンジンの元の版と違う。確認で動けばそのまま使う"
    }
    Install-Fast
    $env:REIMS_CTL_QEMU = Join-Path $FastQemu "bin/qemu-system-aarch64.exe"
    Test-Fast
    Select-Engine
    if ($Do -eq "test") { Say "確認は全部OK"; return }
    $first = $false
    if (-not $vm) {
        # ここまでの確認が全部通ってから、約25GBのダウンロードを始める
        $script:MemoryGB = if ($Memory) { [math]::Max($LeastGB, $Memory) } else { Get-AutoGB $pc.MemoryGB (Get-MemoryNow) $false }
        Request-Ipad
        Invoke-Setup
        $first = $true
        $vm = Get-Vm
        if (-not $vm) { Stop-Tool "VMができなかった。fast-log.txt を送って" }
    }
    $waited = Read-LastMemory $vm
    $now = Get-MemoryNow
    $pcGB = $pc.MemoryGB
    $has = Get-VmMiB $vm
    if ($Memory) { $want = 1024 * [math]::Max($LeastGB, $Memory); $how = "指定" }
    else { $want = 1024 * (Get-AutoGB $pcGB $now $waited); $how = "自動" }
    Note "メモリ: PC ${pcGB}GB  空き $($now.Free)MiB  渡せる量 $($now.Room)MiB  前回不足 $waited  VM $has -> $want MiB ($how)  全画面 $Full"
    $change = @()
    if ($has -ne $want) { $change += "--memory", "$($want / 1024)G" }
    if ([bool]$Full -ne (Test-VmBorderless $vm)) { $change += "--borderless", "$([bool]$Full)".ToLower() }
    if ($change) { Invoke-Ctl (@("set", $VmName) + $change) }
    Say "VMのメモリ: $($want / 1024)GB ($how。PC ${pcGB}GB、今の空き $([math]::Round($now.Free / 1024, 1))GB)"
    if ($waited) { Say "前回はメモリが足りなくて macOS が待たされてたので、その分も考えて決めた" }
    # エンジンと画面の分を足しても Windows が渡せる量に収まるか
    if ($now.Room -lt $want + 3072) { Say "注意: Windows が渡せるメモリが足りないかも。他のアプリを全部閉じて。仮想メモリ (ページファイル) は「自動的に管理」のままにして" }
    if ($pcGB -lt 11) { Say "このPCのメモリは ${pcGB}GB なので、足りない分はディスクを使う。macOS が時々止まったように見えることがある" }
    elseif (-not $Memory -and $want -lt 6144) { Say "空きが少ないので控えめにした。他のアプリを閉じてから起動すると、もっと渡せる" }
    Say "全画面の切り替えは Ctrl+Alt+Enter、Windowsのキー操作に戻すのは Ctrl+Alt+Win"
    # 初めてのときは QR コードも出す。最初の設定から iPad でできる
    Start-IpadWithMac $first
    $script:Command = "start"
    Invoke-Main
}

# テストは . で読み込むだけ
if ($MyInvocation.InvocationName -ne ".") {
    try { Invoke-Fast } catch {
        Write-Host $_.Exception.Message -ForegroundColor Red
        Note "止まった: $($_.Exception.Message)"
        exit 1
    }
}
