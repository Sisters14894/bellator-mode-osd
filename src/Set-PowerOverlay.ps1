<#
  Set-BellatorPowerMode.ps1
  作用：切换 Windows「电源模式」(power overlay)，从而让斗战者控制台的性能模式跟着走。
  前提：控制台里「电源模式联动」必须设为「双向」。
        双向 = 安静↔最佳能效、均衡↔平衡、野兽↔最佳性能（斗战会先被归到野兽）。
  用法：
        powershell -NoProfile -ExecutionPolicy Bypass -File .\Set-BellatorPowerMode.ps1 -Mode Quiet
        -Mode Quiet | Balanced | Performance
  说明：只改注册表 CurrentControlSet\Control\Power\User\PowerSchemes 里的 overlay，
        不需要管理员权限，可逆（再跑一次 Performance 就回去了）。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Quiet', 'Balanced', 'Performance')]
    [string]$Mode
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $PSScriptRoot 'mode-switch.log'

function Write-Log([string]$msg) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    try { Add-Content -LiteralPath $log -Value $line -Encoding UTF8 } catch { }
}

$overlay = @{
    Quiet       = [guid]'961cc777-2547-4f9d-8174-7d86181b8a7a'   # 最佳能效 -> 安静
    Balanced    = [guid]'00000000-0000-0000-0000-000000000000'   # 平衡     -> 均衡
    Performance = [guid]'ded574b5-45a0-4f42-8737-46345c09c238'   # 最佳性能 -> 野兽
}

if (-not ('Bellator.Overlay' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Bellator {
    public static class Overlay {
        [DllImport("powrprof.dll")] public static extern uint PowerSetActiveOverlayScheme(Guid g);
        [DllImport("powrprof.dll")] public static extern uint PowerGetEffectiveOverlayScheme(out Guid g);
    }
}
'@
}

$target = $overlay[$Mode]

try {
    $ret = [Bellator.Overlay]::PowerSetActiveOverlayScheme($target)
}
catch {
    Write-Log ("FAIL  {0} ({1})  {2}" -f $Mode, $target, $_.Exception.Message)
    Write-Error $_
    exit 1
}

Start-Sleep -Milliseconds 400
$now = [guid]::Empty
[void][Bellator.Overlay]::PowerGetEffectiveOverlayScheme([ref]$now)

$ok = ($now -eq $target)
Write-Log ('{0}  {1,-12} -> {2}  ret={3}  effective={4}' -f $(if ($ok) { 'OK   ' } else { 'WARN ' }), $Mode, $target, $ret, $now)

if (-not $ok) { exit 2 }
exit 0
