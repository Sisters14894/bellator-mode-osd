# Bellator Mode OSD

给**来酷斗战者**（Lecoo Bellator / Lenovo GamingControlCenter）做的性能模式提示条。

按 `Fn+Q` 切换性能模式时，屏幕下方会弹出 2 秒的小提示条，告诉你现在是**安静 / 均衡 / 野兽 / 斗战**哪一档。

![preview](docs/preview.png)

## 为什么需要它

斗战者控制台自带的 OSD 只做了部分档位的图标（`C:\Program Files (x86)\OSD\BLDFnHotkeyUtility.exe` 里只有
`SystemPerfMode_1` 和 `SystemPerfMode_3` 两个资源），遇到其它值会记一句
`Not support this WMISystemPerMode:` 然后什么都不显示。而这台机器的 `Fn+Q` 是四档全循环的 ——
所以大部分时候按下去像石沉大海。

## 原理

`Fn+Q` 由键盘 EC（嵌入式控制器）捕获，经 ACPI 上报为 WMI 事件：

```
root\WMI  →  HID_EVENT20        (WMIEvent 子类，属性 EventDetail)
InstanceName = ACPI\PNP0C14\MIFS_0
EventDetail = 01 0F <mode> 00 00 00 00 00
                     ↑
                     mode:  2=安静  0=均衡  1=野兽  3=斗战
```

模式编码取自控制台前端 `localhtml/js/main.a595aa6986c.js` 里的
`{2:"安静模式", 0:"均衡模式", 1:"野兽模式", 3:"斗战模式"}`。

本工具订阅这个事件，把 `EventDetail[2]` 翻译成档位名，用分层窗口（per-pixel alpha）
在屏幕下方画一条 Fluent 风格提示条，2.2 秒后淡出。

**不含任何驱动、DLL 注入或写操作** —— 只读事件 + 画一个窗口。

## 安装

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1
```

会做三件事：

1. 把脚本复制到 `%LOCALAPPDATA%\BellatorModeOsd\`
2. 在启动文件夹写入 `BellatorModeOsd.vbs`（无控制台窗口地拉起）
3. 立即启动一次

卸载：

```powershell
powershell -ExecutionPolicy Bypass -File uninstall.ps1
```

## 开机自启动

`install.ps1` 已经自动装好，这一节说明它到底写了什么、怎么手动配置、怎么验证、怎么关掉。

### 它做了什么

在**启动文件夹**写一个 189 字节的 `BellatorModeOsd.vbs`：

```
%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\BellatorModeOsd.vbs
```

内容是一行：

```vbs
CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""%LOCALAPPDATA%\BellatorModeOsd\Show-ModeToast.ps1""", 0, False
```

**为什么用 `.vbs` 而不是快捷方式**：`Run` 的第二个参数 `0` 表示隐藏窗口，脚本冷启动时
不会闪一下黑色控制台。如果把 `.lnk` 直接指向 `powershell.exe`，每次开机都会有一瞬间的
黑框闪过。

### 手动安装（不想跑 install.ps1 时）

```powershell
# 1) 复制脚本到用户目录
$target = Join-Path $env:LOCALAPPDATA 'BellatorModeOsd'
New-Item -ItemType Directory -Force $target | Out-Null
Copy-Item .\src\*.ps1 $target

# 2) 写启动项
$vbs  = Join-Path ([Environment]::GetFolderPath('Startup')) 'BellatorModeOsd.vbs'
$line = 'CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ""' +
        (Join-Path $target 'Show-ModeToast.ps1') + '""", 0, False'
Set-Content -Path $vbs -Value $line -Encoding ASCII

# 3) 立刻启动一次，不用等重启
Start-Process wscript.exe -ArgumentList "`"$vbs`""
```

要开机就生效，也可以直接把 `BellatorModeOsd.vbs` 拖进
`shell:startup`（Win+R 输入即可打开该文件夹）。

### 验证是否生效

```powershell
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
    Where-Object { $_.CommandLine -like '*Show-ModeToast.ps1*' } |
    Select-Object ProcessId, CommandLine
```

更靠谱的做法是**模拟一次开机**：先把进程杀掉，再双击（或用 `wscript.exe` 执行）那个 vbs，
看进程能不能自己回来、`mode-toast.log` 里有没有新的 `watcher started`。
本仓库就是这么验的。

### 关掉

- 临时关闭：任务管理器 → **启动应用** → 找到 `BellatorModeOsd` → 禁用
- 彻底移除：删掉启动文件夹里的 `BellatorModeOsd.vbs`，或直接跑 `uninstall.ps1`

### 为什么不写注册表、不装服务

`HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 同样能做，但启动文件夹更直白——
看得见、找得到、删得干净。本工具也不需要管理员权限和常驻服务：它只是在当前用户会话里
订阅一条 WMI 事件，登录后跑着就够。

## 直接运行

```powershell
# 常驻监听
powershell -ExecutionPolicy Bypass -File src\Show-ModeToast.ps1

# 自检：直接弹一条「均衡模式」停 20 秒
powershell -ExecutionPolicy Bypass -File src\Show-ModeToast.ps1 -Demo

# 离线渲染预览图（不弹窗）
powershell -ExecutionPolicy Bypass -File src\Show-ModeToast.ps1 -Preview -PreviewOut .\preview.png
```

日志默认写到 `%LOCALAPPDATA%\BellatorModeOsd\mode-toast.log`（每次 `event` / `show` 一行），
加 `-Capture` 会额外把每次弹出的屏幕区域自截到 `logs\shots\`（调试用）。

## 附带：电源模式切换

`src\Set-PowerOverlay.ps1` 是一个独立小工具，用来切换 Windows 的**电源模式**（`PowerSetActiveOverlayScheme`）：

```powershell
powershell -File src\Set-PowerOverlay.ps1 -Mode Quiet        # 最佳能效
powershell -File src\Set-PowerOverlay.ps1 -Mode Balanced     # 平衡
powershell -File src\Set-PowerOverlay.ps1 -Mode Performance  # 最佳性能
```

配合控制台里的 **设置 →「电源模式联动」→ 双向**，切电源模式就等于切性能模式，
于是可以用计划任务实现「深夜自动静音」：

| 性能模式 | Windows 电源模式 |
|---|---|
| 安静 | 最佳能效 `961cc777-2547-4f9d-8174-7d86181b8a7a` |
| 均衡 | 平衡 `00000000-0000-0000-0000-000000000000` |
| 野兽 | 最佳性能 `ded574b5-45a0-4f42-8737-46345c09c238` |

> 注意：`斗战` 不在这个映射里（只有三档）；且需自行确认控制台是否**实时**响应电源模式变化。

## 兼容性

- 开发验证环境：Lecoo Bellator N161BG / 斗战者控制台 2.0.2.1161 / Windows 11 / PowerShell 5.1
- 只要机器用的是同一套 BLD `HID_EVENT20` ACPI 事件通道，理论上通用；其它机型请先用
  `-Demo` 确认脚本能跑，再按 `Fn+Q` 看日志里有没有 `event mode=`
- **外接键盘的 `Fn+Q` 无效**：Fn 是笔记本键盘 EC 固件层的修饰键，外接键盘的 Fn 由它自己
  固件处理，到不了笔记本 EC。这是物理限制，软件无法绕过

## 已知限制

- 提示条画在**鼠标所在**的那块屏幕上
- 全屏独占游戏里可能被盖住（取决于游戏的全屏模式）
- 模式名只做了 `2/0/1/3` 四档；`5`（AI 性能模式）、`224`、`255` 有兜底文案但没有专属配色

## 踩过的坑（给后来者）

1. `New-Object System.Management.WqlEventQuery "SELECT ..."` 会把语句转小写，导致「无法分析的查询」；
   直接把字符串传给 `ManagementEventWatcher(scope, query)` 才对
2. `HID_EVENT20` **不支持** `WITHIN` 子句
3. 空的 `ApplicationContext` + WinForms `Timer` 轮询队列**不触发**；必须在事件里
   `BeginInvoke` 直接推 UI
4. `.ps1` 必须存成 **UTF-8 带 BOM**；否则 PowerShell 5.1 按 GBK 解析，中文注释会把
   `param()` 块拆坏，表现为脚本"卡住不返回"
5. C# 里同时 `using System.Threading;` 时，`Timer` 会二义性，需写全名
6. 自定义方法别叫 `Capture`（撞 `Control.Capture`）；`Add-Type` 把警告当错误

## English

A tiny always-on-top OSD that shows the current performance mode (Quiet / Balanced /
Performance / Battle) whenever you press `Fn+Q` on a Lecoo Bellator gaming laptop.
It subscribes to the ACPI WMI event `root\WMI → HID_EVENT20` emitted by the embedded
controller and renders a Fluent-style toast for ~2 seconds. No drivers, no injection,
read-only — it just listens and paints a window.

Install: `powershell -ExecutionPolicy Bypass -File install.ps1`

## License

MIT
