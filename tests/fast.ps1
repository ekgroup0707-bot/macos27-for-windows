# 模擬テスト: 偽の reims-ctl と、Wine で動く本物の QEMU (rootstock を tcg に読み替え) を使う
$ErrorActionPreference = "Stop"
$tool = Join-Path $PSScriptRoot "../app/fast.ps1"
$script:n = 0; $script:bad = 0
function Check($what, $ok) { $script:n++; if ($ok) { "ok   $what" } else { $script:bad++; "FAIL $what" } }
$tokens = $errors = $null
[void][Management.Automation.Language.Parser]::ParseFile((Resolve-Path $tool), [ref]$tokens, [ref]$errors)
Check "構文エラーなし" (-not $errors)
Check "PowerShell 7 だけの構文なし" (-not ($tokens | Where-Object { "$($_.Kind)" -in "QuestionQuestion","QuestionQuestionEquals","QuestionDot","QuestionLBracket","AndAnd","OrOr","QuestionMark" }))
$b = [IO.File]::ReadAllBytes((Resolve-Path $tool)); Check "UTF-8 BOM あり" ($b[0] -eq 0xEF -and $b[1] -eq 0xBB)
$tmp = Join-Path ([IO.Path]::GetTempPath()) "fast-test-$PID"; $env:LOCALAPPDATA = $tmp; $env:FAKE = $tmp
. $tool
function Unblock-File { }
$script:ipad = $false; function Test-Ipad { $script:ipad }
function Enable-Ipad { Add-Content "$tmp/calls" "ipad-on"; $script:ipad = $true }
function Copy-Ipad { }
function Start-Ipad([bool]$show) { Add-Content "$tmp/calls" "ipad-go $show"; if ($script:ipadBad) { throw "だめ" } }
$FastRoot = Join-Path $tmp "kit"; $FastLog = Join-Path $FastRoot "fast-log.txt"
$new = "reims-vgpu 2026-12-30.383581f`ncommitted 2026-12-30T05:05:21Z`nvendor/qemu 7747a17a7e39b273985efc0d8038f3c56d4a2ec4 https://x"
$old = "reims-vgpu 2026-12-29.18e7a27`ncommitted 2026-12-29T06:13:48Z`nvendor/qemu 907c2231 https://x"
function Reset-Fake($version, [int]$checkCode, [string]$serial) {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force "$EngineDir/bin", "$EngineDir/qemu/bin", "$EngineDir/qemu/share/keymaps", "$tmp/vmdir/logs", "$FastRoot/qemu/bin", "$FastRoot/qemu/share", "$FastRoot/firmware", "$FastRoot/compare" | Out-Null
    foreach ($f in "Image", "compare.cpio", "old.bin", "new.bin") { Set-Content "$FastRoot/compare/$f" $f }
    Set-Content "$EngineDir/VERSION" $version; Set-Content "$tmp/newversion" $new; New-Item "$tmp/vm" | Out-Null
    Set-Content "$tmp/vmdir/vm.toml" "name = `"macos27`"`nmemory_mib = 7168"
    foreach ($f in "libva.dll", "libunwind.dll", "qemu-img.exe", "qemu-system-aarch64.exe") { Set-Content "$EngineDir/qemu/bin/$f" "official" }
    Set-Content "$EngineDir/qemu/share/keymaps/ja" "k"; Set-Content "$EngineDir/qemu/bin/reims-vgpu-compile.exe" "#!/bin/sh`nprintf 'gpu\tVega 8\nlisted\n'"
    Set-Content "$FastRoot/qemu/bin/libunwind.dll" "ours"; Set-Content "$FastRoot/qemu/share/rootstock.bin" "ours"; Set-Content "$FastRoot/firmware/ambrosia.bin" "a"
    if ($env:REALQEMU) { Copy-Item (Join-Path $PSScriptRoot "../compare/*") "$FastRoot/compare/"; Copy-Item (Join-Path $PSScriptRoot "../firmware/ambrosia.bin") "$FastRoot/firmware/ambrosia.bin" }
    Set-Content "$FastRoot/qemu/bin/qemu-system-aarch64.exe" @"
#!/bin/bash
echo "`$@" >> "$tmp/qemucalls"
case "`$*" in *check=*) echo "Rootstock says $checkCode"; exit $checkCode;; esac
case "`$*" in *compare.cpio*) if [ -z "`$REALQEMU" ]; then case "`$*" in *new.bin*) cat "$tmp/new";; *) cat "$tmp/old";; esac > compare.txt; exit 0; fi;; esac
if [ -n "`$REALQEMU" ]; then a=(); case "`$*" in *compare.cpio*) a=(-cpu max);; esac; for x; do case "`$x" in rootstock*) x="tcg,thread=multi";; esac; a+=("`$x"); done; WE="DISPLAY=:7 REIMS_VGPU_WINDOW=`$REIMS_VGPU_WINDOW" exec /work/work/w.sh "`$REALQEMU" "`${a[@]}"; fi
echo "$serial" > serial.txt; exec sleep 5
"@
    Set-Content "$EngineDir/bin/reims-ctl.exe" @'
#!/bin/sh
echo "$@ [$REIMS_CTL_QEMU]" >> "$FAKE/calls"
case "$1" in
 list) if [ -f "$FAKE/vm" ]; then echo "[{\"name\":\"macos27\",\"state\":\"$(cat "$FAKE/state" 2>/dev/null || echo stopped)\",\"dir\":\"$FAKE/vmdir\"}]"; else echo '[]'; fi;;
 create) touch "$FAKE/vm";;
 update) cp "$FAKE/newversion" "$FAKE/macos27/engine/VERSION";;
 show) echo "kind       arm64 macOS guest (vmapple and Ambrosia, run by Rootstock)";;
esac
exit 0
'@
    Set-Content "$tmp/old" "compare: cpus 4 hand0 80.0 hand20 90.0 hand50 90.0 hand150 100.0 fork 300.0 one 0.0600 all 0.0700 right"
    Set-Content "$tmp/new" "compare: cpus 4 hand0 20.0 hand20 45.0 hand50 60.0 hand150 100.0 fork 300.0 one 0.0600 all 0.0700 right"
    chmod +x "$EngineDir/bin/reims-ctl.exe" "$EngineDir/qemu/bin/reims-vgpu-compile.exe" "$FastRoot/qemu/bin/qemu-system-aarch64.exe"
    Remove-Item Env:REIMS_CTL_QEMU -ErrorAction SilentlyContinue
}
function Get-PcFacts { [pscustomobject]@{ Arch="AMD64"; Cpu="AMD Ryzen 5 3501U"; Cores=4; Avx2=$true; MemoryGB=14.9; Gpus=@([pscustomobject]@{Name="AMD Radeon(TM) Vega 8 Graphics";Driver="32.0.1.1"}); Drive="C:\"; Format="NTFS"; FreeGB=100 } }
$script:mem = [pscustomobject]@{ Room = 16000; Free = 12200 }
function Get-MemoryNow { $script:mem }
function Run($w) { $script:Do = $w; $script:Command = "start"; try { Invoke-Fast *> "$tmp/out"; $true } catch { $_.Exception.Message | Add-Content "$tmp/out"; $false } }
$env:SystemRoot = $tmp; Check "WinHvPlatform.dll が無ければ off" ((Get-Platform) -eq "off")
New-Item -ItemType Directory -Force "$tmp/System32", $FastRoot | Out-Null; Set-Content "$tmp/System32/WinHvPlatform.dll" ""
Check "状態を聞けないだけなら止めない" ((Get-Platform) -eq "ok" -and (Get-Content $FastLog -Raw) -match "聞けなかった")
$script:platform = "ok"; function Get-Platform { $script:platform }
function Install-Engine { if (-not (Test-Engine)) { Add-Content "$tmp/calls" "install"; Copy-Item "$tmp/kept/engine" $HomeDir -Recurse } }
function Read-Host($q) { Add-Content "$tmp/calls" "ask"; $script:answer }
$script:answer = "y"
function Calls { if (Test-Path "$tmp/calls") { @(Get-Content "$tmp/calls") } else { @() } }
$fine = "ambrosia: can't read the boot objects: GPT"

if ($env:REALQEMU) {
    Reset-Fake $new 0 ""
    Check "本物のQEMUで Mac の形の機械が起動する" (Run "test")
    Get-Content "$tmp/out"; Get-Content $FastLog | Where-Object { $_ -match "compare|mac " }; "exit $script:bad"; Remove-Item $tmp -Recurse -Force; exit $script:bad
}
Reset-Fake $new 0 $fine; $ok = Run "start"
Check "start は成功" $ok
Check "速い QEMU で VM を起動" ((Calls)[-1] -match "^start macos27 \[.*fast-qemu.bin.qemu-system-aarch64.exe\]")
Check "14.9GBのPCなら9GB、窓のまま" ((Calls) -match "^set macos27 --memory 9G \[")
Check "版が同じなら更新しない" (-not ((Calls) -match "^update"))
Check "公式のDLLと share を写す" ((Get-Content "$FastQemu/bin/libva.dll") -eq "official" -and (Test-Path "$FastQemu/share/keymaps/ja"))
Check "同梱の部品が勝つ" ((Get-Content "$FastQemu/bin/libunwind.dll") -eq "ours" -and (Test-Path "$FastQemu/share/rootstock.bin"))
Check "公式の QEMU は元のまま" ((Get-Content "$EngineDir/qemu/bin/qemu-system-aarch64.exe") -eq "official" -and (Get-Content "$EngineDir/qemu/bin/libunwind.dll") -eq "official")
Set-Content "$FastQemu/mark" "x"; Set-Content "$tmp/vmdir/vm.toml" "memory_mib = 9216"; Remove-Item "$tmp/calls"; [void](Run "start")
Check "2回目は作り直さない" (Test-Path "$FastQemu/mark")
Check "同じ設定なら set しない" (-not ((Calls) -match "^set"))
Reset-Fake $new 0 $fine; [void](Run "test"); Check "test は VM に触らない" (-not ((Calls) -match "^(start|set|update)"))
Reset-Fake $new 0 $fine; [void](Run "start")
Check "差がぶれの範囲なら、速いとは言わない" ((Get-Gain (,@(1,1,1,1,1,1,1) * 2) (,@(1.02,1,1,1,1,1,1) * 2)).All -gt 0.95)
Check "速ければ新しい版" ((Get-Content "$FastQemu/share/rootstock.bin") -eq "new.bin" -and (Get-Content "$tmp/out" -Raw) -match "使うエンジン: 新しい版 \(平均 1\.")
$c = @(Get-Content "$tmp/qemucalls").Count; [void](Run "start"); Check "比べるのは1回だけ" (@(Get-Content "$tmp/qemucalls").Count -eq $c + 2 -and (Get-Content "$FastQemu/share/rootstock.bin") -eq "new.bin")
Reset-Fake $new 0 $fine; Copy-Item "$tmp/new" "$tmp/x"; Copy-Item "$tmp/old" "$tmp/new" -Force; Copy-Item "$tmp/x" "$tmp/old" -Force; $ok = Run "start"; Check "遅ければ前の版で起動" ($ok -and (Get-Content "$FastQemu/share/rootstock.bin") -eq "old.bin")
Reset-Fake $new 0 $fine; Set-Content "$tmp/new" "compare: cpus 4 hand0 1 hand20 1 hand50 1 hand150 1 fork 1 one 1 all 1 WRONG"; $ok = Run "start"; Check "新しい版の答えが違えば前の版" ($ok -and (Get-Content "$FastQemu/share/rootstock.bin") -eq "old.bin")
Reset-Fake $new 0 $fine; Set-Content "$tmp/new" ""; Set-Content "$tmp/old" ""; $ok = Run "start"; Check "どちらも測れなければ前の版で起動し、次にまた比べる" ($ok -and (Get-Content "$FastQemu/share/rootstock.bin") -eq "old.bin" -and -not (Test-Path "$FastQemu/engine.txt"))
foreach ($st in "running", "starting") {
    Reset-Fake $old 0 $fine; Set-Content "$tmp/state" $st; $ok = Run "start"
    Check "$st なら何もしない" (-not $ok -and -not ((Calls) -match "^(start|set|update)") -and -not (Test-Path $FastQemu))
}
Reset-Fake $old 0 $fine; $ok = Run "start"; Check "古い版なら先に更新" ($ok -and (Calls) -match "^update --channel nightly")
Reset-Fake $new 1 $fine; $ok = Run "start"; Check "確認1が NG なら VM を起動しない" (-not $ok -and -not ((Calls) -match "^(start|set)"))
Reset-Fake $new 0 "ambrosia: stuck"; function Invoke-Qemu2 { }; $orig = ${function:Invoke-Qemu}
function Invoke-Qemu($a, $b, $c, $d, $e) { & $orig $a $b ([math]::Min($c, 3)) $d $e }
$ok = Run "start"; Check "確認2が NG なら VM を起動しない" (-not $ok -and -not ((Calls) -match "^(start|set)"))
Check "記録に serial が入る" ((Get-Content $FastLog -Raw) -match "ambrosia: stuck")
Reset-Fake $new 0 $fine; $Full = [switch]$true; [void](Run "start"); Check "全画面で開く" ((Calls) -match "^set macos27 --memory 9G --borderless true ")
Set-Content "$tmp/vmdir/vm.toml" "memory_mib = 9216`n[display]`nborderless = true"; Remove-Item "$tmp/calls"; $Full = [switch]$false; [void](Run "start"); Check "次に普通に開けば窓に戻る" ((Calls) -match "^set macos27 --borderless false ")
function M($r, $f) { [pscustomobject]@{ Room = $r; Free = $f } }
Check "14.9GB: 空き12GBなら9" ((Get-AutoGB 14.9 (M 16000 12200) $false) -eq 9)
Check "14.9GB: ほぼ空でも9まで" ((Get-AutoGB 14.9 (M 20000 14000) $false) -eq 9)
Check "14.9GB: 空き11GBなら7" ((Get-AutoGB 14.9 (M 16000 11264) $false) -eq 7)
Check "14.9GB: 使用4.5GBなら6 (途中で丸めない)" ((Get-AutoGB 14.9 (M 16000 10650) $false) -eq 6)
Check "14.9GB: 前回不足なら1減らす" ((Get-AutoGB 14.9 (M 16000 12200) $true) -eq 8)
Check "14.9GB: 空き5GBなら最小の4" ((Get-AutoGB 14.9 (M 16000 5120) $false) -eq 4)
Check "ページファイル込みで足りなければ減らす" ((Get-AutoGB 14.9 (M 10240 13000) $false) -eq 7)
Check "7.9GBのPCは4か5" ((Get-AutoGB 7.9 (M 9000 6000) $false) -in 4, 5)
Check "64GBのPCでも32まで" ((Get-AutoGB 64 (M 80000 60000) $false) -eq 32)
$bad2 = 0; foreach ($t in 8, 12, 14.9, 16, 24, 32) { foreach ($f in 0..20) { $u = 2 + $f * 0.25; if ($u -ge $t) { continue }; $g = Get-AutoGB $t (M 99999 (($t - $u) * 1024)) $false; $e = [math]::Min([double]4, [math]::Max([double]1, [double](($t - $g) / 2))); if ($g -gt 4 -and $g + $e + $u -gt $t + 0.5) { $bad2++ } } }
Check "自動の量は物理メモリに収まる (丸めの0.5GBまで)" ($bad2 -eq 0)
Reset-Fake $new 0 $fine; Set-Content "$tmp/vmdir/logs/qemu.log" "qemu: rootstock: the monitor came to use 2100 MiB of its memory, and had to wait for Windows to have some"
[void](Run "start"); Check "前回の不足で8GBになり、理由も出る" ((Calls) -match "^set macos27 --memory 8G" -and (Get-Content "$tmp/out" -Raw) -match "待たされてた")
Reset-Fake $new 0 $fine; $Memory = 10; [void](Run "start"); $Memory = 0; Check "手で指定できる" ((Calls) -match "^set macos27 --memory 10G")
# 初めての、Tiger Lake と Iris Xe とメモリ8GBのPC
$amd = Get-PcFacts; $script:pc = $amd
function Get-PcFacts { $script:pc }
function New-Tiger { [pscustomobject]@{ Arch="AMD64"; Cpu="11th Gen Intel(R) Core(TM) i5-1135G7 @ 2.40GHz"; Cores=4; Avx2=$true; MemoryGB=7.7; Gpus=@([pscustomobject]@{Name="Intel(R) Iris(R) Xe Graphics";Driver="32.0.101.7095"}); Drive="C:\"; Format="NTFS"; FreeGB=100 } }
function Reset-New($code, $serial) {
    Reset-Fake $new $code $serial; Remove-Item "$tmp/vm"; Set-Content "$tmp/vmdir/vm.toml" "memory_mib = 4096"
    New-Item -ItemType Directory "$tmp/kept" | Out-Null; Move-Item $EngineDir "$tmp/kept/engine"; $script:pc = New-Tiger; $script:mem = M 7000 4700; $script:platform = "ok"; $script:answer = "y"
}
Reset-New 0 $fine; $ok = Run "start"; $t = Get-Content "$tmp/out" -Raw
Check "新しいPC: 導入、iPad、VM作成、起動まで1回で進む" ($ok -and (((Calls) -replace " .*") -match "^(install|ask|ipad-on|ipad-go|create|start)$" -join ",") -eq "install,ask,ipad-on,ask,create,ipad-go,start")
Check "初めてのときは QR コードを出す" ((Calls) -contains "ipad-go True")
Check "新しいPC: 速い QEMU で作り、メモリは4GB" ((Calls) -match "^create macos27 --ipsw 27 --cpus 4 --memory 4G .*\[.*fast-qemu")
Check "新しいPC: CPUとGPUは OK、メモリは注意" ($t -match "\[OK\] CPU: 11th" -and $t -match "\[OK\] GPUドライバ: Intel" -and $t -match "\[注意\] メモリ")
Check "新しいPC: 8GBの注意を出し、遅いとは言わない" ($t -match "7.7GB なので" -and $t -notmatch "TCG での動作")
Remove-Item "$tmp/calls"; $script:mem = M 7000 4700; $ok = Run "start"; Check "次からは聞かず、QR コードも出さずに動かす" ($ok -and -not ((Calls) -match "^ask") -and (Calls) -contains "ipad-go False")
Remove-Item "$tmp/calls"; $script:ipadBad = $true; $ok = Run "start"; $script:ipadBad = $false; Check "iPad 用のアプリが動かなくても macOS は起動する" ($ok -and (Calls)[-1] -match "^start macos27")
$script:ipad = $false
Reset-New 1 $fine; $ok = Run "start"; Check "新しいPC: 確認1が NG ならダウンロードしない" (-not $ok -and -not ((Calls) -match "^create"))
Reset-New 0 $fine; $script:answer = "n"; $ok = Run "start"; Check "新しいPC: 断ればダウンロードしない" (-not $ok -and -not ((Calls) -match "^create"))
Reset-New 0 $fine; $script:pc.FreeGB = 30; $ok = Run "start"; Check "新しいPC: 空きが足りなければ何も入れない" (-not $ok -and -not (Calls))
Reset-New 0 $fine; $ok = Run "test"; Check "新しいPC: test は VM を作らない" ($ok -and -not ((Calls) -match "^(create|start)"))
Reset-New 0 $fine; Set-Content "$tmp/kept/engine/qemu/bin/reims-vgpu-compile.exe" "#!/bin/sh`nprintf 'gpu\tIris Xe\tnullDescriptor\nlisted\n'"; $ok = Run "start"
Check "新しいPC: GPUの機能が足りなければ、Intel のページを案内して止まる" (-not $ok -and -not ((Calls) -match "^create") -and (Get-Content "$tmp/out" -Raw) -match "nullDescriptor.*intel\.com")
$script:enabled = 0; $script:can = $true; function Enable-Platform { $script:enabled++; $script:can }
Reset-New 0 $fine; $script:platform = "off"; $ok = Run "start"
Check "機能がオフなら、聞いてからオンにして再起動を頼む" (-not $ok -and $script:enabled -eq 1 -and ((Calls) -join ",") -eq "ask" -and (Get-Content "$tmp/out" -Raw) -match "再起動してから")
Reset-New 0 $fine; $script:platform = "off"; $script:answer = ""; $ok = Run "start"; Check "断ればオンにしない" (-not $ok -and $script:enabled -eq 1)
Reset-New 0 $fine; $script:platform = "off"; $script:can = $false; $ok = Run "start"; Check "オンにできなければ手順を出す" (-not $ok -and (Get-Content "$tmp/out" -Raw) -match "有効化または無効化")
Reset-New 0 $fine; $script:platform = "stopped"; $ok = Run "start"; Check "仮想化が止まっていれば BIOS を案内" (-not $ok -and $script:enabled -eq 2 -and (Get-Content "$tmp/out" -Raw) -match "VT-x")
$script:pc = $amd
Remove-Item $tmp -Recurse -Force
"$($script:n) 件中 $($script:bad) 件失敗"; exit $script:bad
