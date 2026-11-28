#Requires -Version 5.1
<#
  uninstall.ps1 —— 卸载 Bellator Mode OSD
    1. 删除启动项
    2. 结束正在运行的实例
    3. 删除 %LOCALAPPDATA%\BellatorModeOsd\
#>
$ErrorActionPreference = 'Stop'

$target = Join-Path $env:LOCALAPPDATA 'BellatorModeOsd'
$vbs    = Join-Path ([Environment]::GetFolderPath('Startup')) 'BellatorModeOsd.vbs'

if (Test-Path $vbs) {
    Remove-Item $vbs -Force
    Write-Host "已移除启动项 $vbs"
} else {
    Write-Host "启动项不存在，跳过"
}

Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*Show-ModeToast.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Write-Host "已结束运行中的实例"

if (Test-Path $target) {
    Remove-Item $target -Recurse -Force
    Write-Host "已删除 $target"
} else {
    Write-Host "$target 不存在，跳过"
}

Write-Host "卸载完成" -ForegroundColor Green
