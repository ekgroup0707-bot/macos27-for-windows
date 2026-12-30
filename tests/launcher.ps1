# 模擬テスト: 偽の reims-ctl を使い、Windows も macOS も動かさない
$ErrorActionPreference = "Stop"
$tool = if ($env:TOOL) { $env:TOOL } else { Join-Path $PSScriptRoot "../app/macos27.ps1" }
$script:n = 0; $script:bad = 0
function Check($what, $ok) { $script:n++; if ($ok) { "ok   $what" } else { $script:bad++; "FAIL $what" } }

# 5.1 で読めない構文が無いこと
$tokens = $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path $tool), [ref]$tokens, [ref]$errors)
Check "構文エラーなし" (-not $errors)
$new = $tokens | Where-Object { "$($_.Kind)" -in "QuestionQuestion","QuestionQuestionEquals","QuestionDot","QuestionLBracket","AndAnd","OrOr","QuestionMark" }
Check "PowerShell 7 だけの構文なし" (-not $new)
$b = [IO.File]::ReadAllBytes((Resolve-Path $tool)); Check "UTF-8 BOM あり" ($b[0] -eq 0xEF -and $b[1] -eq 0xBB)

$tmp = Join-Path ([IO.Path]::GetTempPath()) "macos27-test-$PID"
$env:LOCALAPPDATA = $tmp
. $tool
$bin = Join-Path $EngineDir "bin"
$env:FAKE = $tmp
function Reset-Fake([string]$gpu) {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force $bin, "$EngineDir/qemu/bin" | Out-Null
    Set-Content "$EngineDir/VERSION" "reims-vgpu 2026-12-29.18e7a27`ncommitted 2026-12-29T06:13:48Z`nplatform windows-x86_64"
    Set-Content "$bin/reims-ctl.exe" @'
#!/bin/sh
echo "$@" >> "$FAKE/calls"
case "$1" in
 list) if [ -f "$FAKE/vm" ]; then echo "[{\"name\":\"macos27\",\"state\":\"$(cat "$FAKE/state" 2>/dev/null || echo stopped)\",\"dir\":\"$FAKE/vmdir\"}]"; else echo '[]'; fi;;
 create) [ -f "$FAKE/failcreate" ] && exit 1; touch "$FAKE/vm";;
 start) if [ -f "$FAKE/resetonce" ]; then rm "$FAKE/resetonce"; echo "VM reset asked for: guest-reset" >> "$FAKE/vmdir/logs/qemu.log"; exit 1; fi
  [ -f "$FAKE/failstart" ] && exit 1;;
 update) [ -f "$FAKE/newversion" ] && cp "$FAKE/newversion" "$FAKE/macos27/engine/VERSION";;
 show) echo "kind       arm64 macOS guest (vmapple and Ambrosia, $(cat "$FAKE/engine" 2>/dev/null || echo 'emulated by TCG'))";;
esac
exit 0
'@
    Set-Content "$EngineDir/qemu/bin/reims-vgpu-compile.exe" "#!/bin/sh`nprintf '$gpu'"
    chmod +x "$bin/reims-ctl.exe" "$EngineDir/qemu/bin/reims-vgpu-compile.exe"
}
function Calls { if (Test-Path "$tmp/calls") { @(Get-Content "$tmp/calls") } else { @() } }
$script:facts = $null
function New-Pc { [pscustomobject]@{ Arch="AMD64"; Cpu="AMD Ryzen 5 3501U with Radeon Vega Mobile Gfx"; Cores=4; Avx2=$true; MemoryGB=13.9; Gpus=@([pscustomobject]@{Name="AMD Radeon(TM) Vega 8 Graphics";Driver="32.0.1.1"}); Drive="C:\"; Format="NTFS"; FreeGB=200 } }
function Get-PcFacts { $script:facts }
function Run($c) { $script:Command = $c; try { Invoke-Main *> "$tmp/out"; $true } catch { $_.Exception.Message | Add-Content "$tmp/out"; $false } }
function States($pc) { @(Get-PcRows $pc $false | Where-Object State -eq "NG").What -join "," }
$Yes = [switch]$true
$okGpu = 'gpu\tAMD Radeon(TM) Vega 8 Graphics\nlisted\n'

$pc = New-Pc; Check "3501U 16GB は NG なし" ((States $pc) -eq "")
$pc = New-Pc; $pc.MemoryGB = 6.9; Check "8GB機は注意で通る" ((States $pc) -eq "" -and @(Get-PcRows $pc $false | Where-Object State -eq "注意").What -contains "メモリ")
$pc = New-Pc; $pc.MemoryGB = 3.9; Check "4GB機は NG" ((States $pc) -eq "メモリ")
$pc = New-Pc; $pc.FreeGB = 40; Check "空き40GBは NG" ((States $pc) -eq "ディスク")
$pc = New-Pc; $pc.Format = "FAT32"; Check "FAT32は NG" ((States $pc) -eq "ディスク")
$pc = New-Pc; $pc.Gpus = @(); Check "GPUなしは NG" ((States $pc) -eq "GPUドライバ")
$pc = New-Pc; $pc.Arch = "ARM64"; Check "ARM版Windowsは NG" ((States $pc) -eq "Windows")
$pc = New-Pc; $pc.Cpu = "11th Gen Intel(R) Core(TM) i5-1135G7 @ 2.40GHz"; $pc.MemoryGB = 7.7; $pc.Gpus = @([pscustomobject]@{Name="Intel(R) Iris(R) Xe Graphics";Driver="32.0.101.7095"})
Check "Tiger Lake と Iris Xe は OK" ((States $pc) -eq "" -and @(Get-PcRows $pc $false | Where-Object State -eq "OK").What -contains "CPU")
foreach ($c in "11th Gen Intel(R) Core(TM) i5-11300H @ 3.10GHz", "11th Gen Intel(R) Core(TM) i5-1145G7 @ 2.60GHz") { $pc.Cpu = $c; Check "$c は OK" (@(Get-PcRows $pc $false | Where-Object State -eq "OK").What -contains "CPU") }
$pc.Cpu = "Intel(R) Core(TM) i7-8700B"; Check "他のCPUは注意" (@(Get-PcRows $pc $false | Where-Object State -eq "注意").What -contains "CPU")
Check "ドライバのページは GPU で変わる" ((Get-DriverPage $pc.Gpus) -eq $IntelPage -and (Get-DriverPage (New-Pc).Gpus) -eq $DriverPage)
$src = if ($env:GETPS1) { Get-Content $env:GETPS1 -Raw } else { "" }
if ($src) { $p = Get-PinnedSource $src; $e = $null; [void][Management.Automation.Language.Parser]::ParseInput($p, [ref]$null, [ref]$e)
  Check "本物の get.ps1 の版を固定できる" ($p.Contains("`$tag = 'nightly-2026-12-30.383581f'") -and -not $e -and $p.Length -ne $src.Length) }
Check "配布元の行が変わったら固定しない" ((Get-PinnedSource "x") -eq "")
Check "VMメモリ 6.9/13.9/32" ((Get-VmMemoryGB 6.9 0) -eq 4 -and (Get-VmMemoryGB 13.9 0) -eq 6 -and (Get-VmMemoryGB 32 0) -eq 8)
Check "GPU: 全部ある" ((Get-GpuRow @("gpu`tVega 8", "listed")).State -eq "OK")
$r = Get-GpuRow @("gpu`tVega 8`tnullDescriptor", "cpu`tllvmpipe", "listed"); Check "GPU: 不足は名前を出して NG" ($r.State -eq "NG" -and $r.Detail -match "nullDescriptor")
Check "GPU: CPU描画だけは NG" ((Get-GpuRow @("cpu`tllvmpipe", "listed")).State -eq "NG")
Check "GPU: 途中で切れたら NG" ((Get-GpuRow @("gpu`tVega 8")).State -eq "NG")

$script:facts = New-Pc
Reset-Fake $okGpu; $ran = Run "start"
Check "初回 start は成功" $ran
Check "create の引数" ((Calls) -contains "create macos27 --ipsw 27 --cpus 4 --memory 6G --resolution 1280x720")
Check "create の後に start" ((Calls)[-1] -eq "start macos27")
Check "TCG と表示" ((Get-Content "$tmp/out" -Raw) -match "TCG \(遅い方\)")
Set-Content "$tmp/calls" ""; [void](Run "start"); Check "2回目は create しない" (-not ((Calls) -match "^create"))
Set-Content "$tmp/engine" "Rootstock"; [void](Run "status"); Check "Rootstock に変わったら表示も変わる" ((Get-Content "$tmp/out" -Raw) -match "翻訳エンジン: .*Rootstock")
Set-Content "$tmp/calls" ""; [void](Run "update"); Check "update は nightly" ((Calls) -contains "update --channel nightly")

Reset-Fake 'gpu\tVega 8\tnullDescriptor\nlisted\n'; $ran = Run "start"
Check "GPU不足ならダウンロード前に止まる" (-not $ran -and -not ((Calls) -match "^(create|start)"))
Reset-Fake $okGpu; New-Item "$tmp/failcreate" | Out-Null; $ran = Run "start"
Check "create が失敗したら start しない" (-not $ran -and -not ((Calls) -match "^start"))
Reset-Fake $okGpu; $Yes = [switch]$false; function Read-Host { "" }; $ran = Run "setup"
Check "質問に答えなければ作らない" (-not $ran -and -not ((Calls) -match "^create"))
Reset-Fake $okGpu; [void](Run "check"); Check "check は何も作らない" (-not ((Calls) -match "^(create|start|update)"))
Reset-Fake $okGpu; $DataDir = "$tmp/other"; [void](Run "check"); $DataDir = ""
Check "DataDir を覚える" ((Get-DataRoot) -eq "$tmp/other")

Reset-Fake $okGpu; Check "補助プログラムを qemu/bin で見つける" ((Find-GpuHelper) -match "engine.qemu.bin.reims-vgpu-compile.exe$")
New-Item -ItemType Directory "$EngineDir/qemu-2026-12-29.18e7a27/bin" | Out-Null; Copy-Item "$EngineDir/qemu/bin/reims-vgpu-compile.exe" "$EngineDir/qemu-2026-12-29.18e7a27/bin/"
Check "update 後は今の版のほうを使う" ((Find-GpuHelper) -match "qemu-2026-12-29.18e7a27")
Remove-Item "$EngineDir/qemu*" -Recurse -Force; Check "無ければ NG" ((Read-GpuRow).State -eq "NG")

$ReportFile = "$tmp/report.txt"; $Yes = [switch]$true; $env:USERPROFILE = $tmp
function Get-CrashEvents { "no events" }
function Unfinished { Reset-Fake $okGpu; New-Item "$tmp/vm" | Out-Null; New-Item -ItemType Directory "$tmp/vmdir/logs" | Out-Null
    Set-Content "$tmp/vmdir/isc.pre-eacs" ""; Set-Content "$tmp/vmdir/logs/qemu.log" "$tmp/x`n----`nreims-vgpu: exception 0xc0000005" }
$new = "reims-vgpu 2026-12-30.aaaaaaa`ncommitted 2026-12-30T05:05:21Z"
Unfinished; Set-Content "$tmp/newversion" $new; $ran = Run "start"
Check "初回起動が残っていたら update してから start" ($ran -and ((Calls | Where-Object { $_ -match "^(update|start)" }) -join ",") -eq "update --channel nightly,start macos27")
Unfinished; $ran = Run "start"; Check "修正版が無ければ start しない" (-not $ran -and -not ((Calls) -match "^start"))
Unfinished; Set-Content "$tmp/state" "running"; [void](Run "start"); Check "動いているVMでは update せず待つだけ" (-not ((Calls) -match "^update") -and ((Calls) -contains "start macos27"))
Unfinished; Set-Content "$tmp/newversion" $new; New-Item "$tmp/failstart" | Out-Null; $ran = Run "start"
Check "start が失敗したら記録を作って失敗で終わる" (-not $ran -and (Get-Content $ReportFile -Raw) -match "exception 0xc0000005")
Unfinished; $ran = Run "report"; $t = Get-Content $ReportFile -Raw
Check "report はVMに触らない" ($ran -and -not ((Calls) -match "^(create|start|stop|update|delete)"))
Check "report はユーザーのパスを隠す" ($t -match "~/x" -and -not $t.Contains($tmp))
Check "読めない項目があっても続く" ($t -match "読めなかった" -and $t -match "no events")
Check "delete を呼ぶコードが無い" (-not ((Get-Content $tool -Raw) -match '"delete"'))

$head = "reims-ctl x started macos27 at 2026-12-30 17:17:05 +0900`n----`n"
function Boot($body) { Unfinished; Set-Content "$tmp/vmdir/logs/qemu.log" ($head + $body); Get-LastBoot ([pscustomobject]@{ dir = "$tmp/vmdir" }) }
$die = "Z reims-vgpu: exception 0xc0000005 at amdvlk64.dll+0x2c181 (x), thread 3564; the process ends unless a handler takes it"
Check "前回: 3秒で落ちた実機のログは early" ((Boot "2026-12-30T08:17:08.676843$die") -eq "early")
$ran = Run "start"; Check "early なら今の版でも start する" ($ran -and (Calls)[-1] -match "^(show|list|start)" -and (Calls) -contains "start macos27")
Check "前回: 10分後に落ちたら unsure" ((Boot "2026-12-30T08:27:08.676843$die") -eq "unsure")
Check "前回: 理由なしで途切れたら unsure" ((Boot "x") -eq "unsure")
Check "前回: 窓を閉じたら unsure" ((Boot "qemu_system_shutdown_request reason=5") -eq "unsure")
Check "前回: macOSの再起動は reset" ((Boot "info: VM reset asked for: guest-reset`nqemu_system_shutdown_request reason=7") -eq "reset")
Check "前回: パニックは unsure" ((Boot "qemu_system_shutdown_request reason=8`nVM reset asked for: guest-reset") -eq "unsure")
[void](Boot "2026-12-30T08:17:08.676843$die"); New-Item "$tmp/resetonce" | Out-Null; $ran = Run "start"
Check "再起動で終わったエラーは続きを自動で仕上げる" ($ran -and @((Calls) -match "^start").Count -eq 2)
[void](Boot "2026-12-30T08:17:08.676843$die"); New-Item "$tmp/failstart" | Out-Null; $ran = Run "start"
Check "それ以外の失敗は繰り返さない" (-not $ran -and @((Calls) -match "^start").Count -eq 1)
[void](Boot "2026-12-30T08:17:08.676843$die"); $script:facts = New-Pc; $script:facts.Gpus[0].Driver = "31.0.12027.9001"; $ran = Run "start"
Check "落ちるドライバのままなら start しない" (-not $ran -and -not ((Calls) -match "^start"))

Remove-Item $tmp -Recurse -Force
"$($script:n) 件中 $($script:bad) 件失敗"
if ($script:bad) { exit 1 }
