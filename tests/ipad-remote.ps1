# 模擬テスト: Windows だけの命令を偽物にして、app/ipad.ps1 を確かめる
$ErrorActionPreference = "Stop"
$tool = (Resolve-Path (Join-Path $PSScriptRoot "../app/ipad.ps1")).Path; $bad = 0
function Check($w, $ok) { if ($ok) { "ok   $w" } else { $script:bad++; "FAIL $w" } }
$tokens = $e = $null; [void][Management.Automation.Language.Parser]::ParseFile($tool, [ref]$tokens, [ref]$e); Check "構文" (-not $e)
Check "PowerShell 7 だけの構文なし" (-not ($tokens | Where-Object { "$($_.Kind)" -in "QuestionQuestion","QuestionQuestionEquals","QuestionDot","QuestionLBracket","AndAnd","OrOr","QuestionMark" }))
$b = [IO.File]::ReadAllBytes($tool); Check "UTF-8 BOM あり" ($b[0] -eq 0xEF)
$t = Join-Path ([IO.Path]::GetTempPath()) "ipadr-$PID"; $env:LOCALAPPDATA = "$t/a b"; New-Item -ItemType Directory -Force "$t/kit/ipad", "$t/a b" | Out-Null
. $tool
$IpadFrom = "$t/kit"; Copy-Item (Join-Path (Split-Path $tool) "macos27.ps1") $IpadFrom
$script:log = @(); $script:rule = $false; $script:allow = $true; $script:running = $false
function Unblock-File { }
function Get-NetFirewallRule { if ($script:rule) { [pscustomobject]@{ Enabled = "True" } } }
function Get-Process { if ($script:running) { [pscustomobject]@{ Path = (Get-IpadExe); Name = "x" } } }
function Stop-Process { process { $script:running = $false; $script:log += "stop" } }
function Wait-Process { }
function Start-Process($FilePath, $ArgumentList, $WorkingDirectory, $Verb, [switch]$Wait, [switch]$PassThru, $WindowStyle) {
    if ($Verb) {
        $s = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1])); $script:log += "admin"; $script:admin = $s
        $pe = $null; [void][Management.Automation.Language.Parser]::ParseInput($s, [ref]$null, [ref]$pe); if ($pe) { throw "$pe" }
        if ($script:allow) { $script:rule = $s -match "New-Net"; return [pscustomobject]@{ ExitCode = 0 } }; return [pscustomobject]@{ ExitCode = 1 }
    }
    $script:log += "run $($ArgumentList -join ' ')"
}
function Go($d) { $script:log = @(); $script:IpadDo = $d; try { Invoke-Ipad *> "$t/out"; $true } catch { $_.Exception.Message > "$t/out"; $false } }
Check "exe が無ければ案内して止まる" (-not (Go "on") -and (Get-Content "$t/out" -Raw) -match "展開")
Set-Content "$t/kit/ipad/macos27-ipad.exe" "v1"; $ok = Go "on"
. "$IpadFrom/macos27.ps1"; $run = "$($script:log[-1])"
Check "許可して動かす" ($ok -and ($script:log[0]) -eq "admin" -and $run -match '^run -port 27027 -vm ".*a b.macos27.data.vms.macos27" -open$')
Check "許可は同じネットワークの、このアプリとポートだけ" ($script:admin -match "LocalSubnet" -and $script:admin -match "-LocalPort 27027" -and $script:admin -match "-Program '.*a b.macos27.ipad.macos27-ipad.exe'")
Check "次から自動で動く印" (Test-Ipad)
$ok = Go "on"; Check "2回目は管理者の確認なし、止めもしない" ($ok -and "$($script:log)" -notmatch "admin|stop")
$script:running = $true; Set-Content "$t/kit/ipad/macos27-ipad.exe" "v2"; [void](Go "on"); Check "新しい版なら止めて入れ替える" ($script:log[0] -eq "stop" -and (Get-Content (Get-IpadExe)) -eq "v2")
$script:running = $true; $ok = Go "off"; Check "off で止めて、印と許可を消す" ($ok -and -not (Test-Ipad) -and -not $script:rule -and $script:log -contains "stop")
$script:allow = $false; $ok = Go "on"; Check "許可を断っても動かし、注意を出す" ($ok -and (Get-Content "$t/out" -Raw) -match "注意: 許可できなかった" -and "$($script:log[-1])" -match "^run")
Remove-Item $t -Recurse -Force; "失敗 $bad"; exit $bad
