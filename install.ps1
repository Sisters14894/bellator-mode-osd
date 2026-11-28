#Requires -Version 5.1
<#
  install.ps1 —— 安装 Bellator Mode OSD
    1. 复制脚本到 %LOCALAPPDATA%\BellatorModeOsd\
    2. 在启动文件夹写 BellatorModeOsd.vbs（无控制台窗口）
    3. 立即启动一次
#>
$ErrorActionPreference = 'Stop'

$srcDir  = Join-Path $PSScriptRoot 'src'
$target  = Join-Path $env:LOCALAPPDATA 'BellatorModeOsd'
$startup = [Environment]::GetFolderPath('Startup')
$vbs     = Join-Path $startup 'BellatorModeOsd.vbs'
$ps      = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

if (-not (Test-Path (Join-Path $srcDir 'Show-ModeToast.ps1'))) {
    throw "找不到 src\Show-ModeToast.ps1，请在仓库根目录运行"
}

New-Item -ItemType Directory -Force -Path $target | Out-Null
Copy-Item (Join-Path $srcDir 'Show-ModeToast.ps1')   $target -Force
Copy-Item (Join-Path $srcDir 'Set-PowerOverlay.ps1') $target -Force
Write-Host "已复制到 $target"

$script = Join-Path $target 'Show-ModeToast.ps1'
$line = 'CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""' +
        $script + '""", 0, False'
Set-Content -Path $vbs -Value $line -Encoding ASCII
Write-Host "已写入启动项 $vbs"

# 清掉旧实例，避免双份提示条
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like '*Show-ModeToast.ps1*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 400

Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script`"") -WindowStyle Hidden
Start-Sleep -Seconds 2

$running = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like '*Show-ModeToast.ps1*' })
Write-Host ""
if ($running.Count -ge 1) {
    Write-Host "安装完成，已在运行 (pid $($running[0].ProcessId))。按 Fn+Q 试试。" -ForegroundColor Green
} else {
    Write-Host "脚本已安装，但进程没起来。手动跑一次看报错：" -ForegroundColor Yellow
    Write-Host "  powershell -ExecutionPolicy Bypass -File `"$script`""
}
