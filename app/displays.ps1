<#
  macos27 のVMの画面の数を変える
  displays.ps1 2   画面を2つにする (2つ目の窓を iPad に置く)
  displays.ps1 1   1つに戻す
  変えるのは画面の数だけ。VMは起動しない
#>
param([ValidateSet(1, 2)][int]$Count = 2)
$ErrorActionPreference = "Stop"
$Here = $PSScriptRoot
. (Join-Path $Here "macos27.ps1")

function Set-Screens {
    $env:REIMS_CTL_DATA_DIR = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Get-DataRoot))
    $env:REIMS_CTL_CONFIG_DIR = Join-Path $HomeDir "config"
    if (-not (Test-Engine)) { Stop-Tool "エンジンがまだ無い。先に macOS を起動できるようにして" }
    $vm = Get-Vm
    if (-not $vm) { Stop-Tool "macos27 のVMがまだ無い" }
    if ($vm.state -ne "stopped") { Stop-Tool "macOS が今動いてる ($($vm.state))。何も変えなかった。macOS をシステム終了してから、もう一度実行して" }
    Invoke-Ctl @("set", $VmName, "--displays", "$Count")
    Say "macOS の画面を ${Count}つにした。次に Fast-macOS27.cmd で起動すると、窓が ${Count}つ開く"
}

# テストは . で読み込むだけ
if ($MyInvocation.InvocationName -ne ".") {
    try { Set-Screens } catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }
}
