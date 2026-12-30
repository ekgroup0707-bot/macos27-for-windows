# 模擬テスト: 偽の reims-ctl。 pwsh run.ps1 <displays.ps1 のパス>
param($tool)
$t = Join-Path ([IO.Path]::GetTempPath()) "ipad-$PID"; $env:LOCALAPPDATA = $t; $env:FAKE = $t; $bad = 0
function Check($w, $ok) { if ($ok) { "ok   $w" } else { $script:bad++; "FAIL $w" } }
$e = $null; [void][Management.Automation.Language.Parser]::ParseFile($tool, [ref]$null, [ref]$e); Check "構文" (-not $e)
. $tool
New-Item -ItemType Directory -Force "$EngineDir/bin" | Out-Null
Set-Content (Get-Ctl) "#!/bin/sh`necho `"`$@`" >> `$FAKE/calls`ncase `$1 in list) cat `$FAKE/json;; esac"
chmod +x (Get-Ctl)
foreach ($c in @("stopped", 2), @("stopped", 1), @("running", 2), @("starting", 1), @("", 2)) {
    $Count = $c[1]; Remove-Item "$t/calls" -ErrorAction SilentlyContinue
    Set-Content "$t/json" $(if ($c[0]) { "[{`"name`":`"macos27`",`"state`":`"$($c[0])`",`"dir`":`"$t`"}]" } else { "[]" })
    $threw = $false; try { Set-Screens *> $null } catch { $threw = $true }
    $calls = @(Get-Content "$t/calls")
    if ($c[0] -eq "stopped") { Check "停止中なら $Count 画面にする" (-not $threw -and $calls[-1] -eq "set macos27 --displays $Count" -and -not ($calls -match "^start")) }
    else { Check "'$($c[0])' なら変えない" ($threw -and -not ($calls -match "^set")) }
}
Remove-Item $t -Recurse -Force; "失敗 $bad"; exit $bad
