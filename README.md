# VIctory-NVIDIA Launcher

给 [VIctory-NVIDIA](https://github.com/trustno1-coder/VIctory-NVIDIA) 用的第三方 Windows x64 图形启动器。可以在窗口里选择上游内核和游戏路径、切换画面设置，并查阅中文按键指南。

## 使用方法

1. 从本仓库的 Releases 下载 `VICTORY-NVIDIA-Launcher.exe`，放到一个可写的文件夹中并双击打开。
2. 点「选择内核」，选择你从 [VIctory-NVIDIA Releases](https://github.com/trustno1-coder/VIctory-NVIDIA/releases) 下载的 `victory.exe`。
3. 点「选择游戏」，选择你准备的游戏目录里的 `game_scarlett_master.exe`，然后点「启动游戏」。更新上游内核时，重新选择新版 `victory.exe`。

启动器的路径记在同目录的 `VICTORY-NVIDIA-Launcher.settings.json`。画面选项与上游 F1 设置共用 `victory-settings.txt`，默认位于 `%LOCALAPPDATA%\victory`。设置了 `VICTORY_HOME` 时使用指定目录。

## 功能

- **启动与画面**支持 Series S / X、内部渲染与输出分辨率、DLSS、帧生成、渲染帧率上限、无边框全屏和实验性光追。每档选项都有中文说明。
- **按键指南**包含 Xbox 手柄的键盘映射、F1 设置和 F3 统计。
- **官方工具**从所选上游内核调用着色器预热、NVIDIA DLSS 和 AMD FSR 3 组件安装、Windows 10 D3D12 运行库安装、DLSS 支持检测，以及可选的 MFG Unlocker 下载入口。日志入口会打开上游内核的日志目录。

单文件 EXE 内嵌启动器脚本，由 Windows PowerShell 5.1 和 .NET Framework 在 Windows x64 上运行。内核、游戏文件及可选组件由使用者另行准备。

## 从源码运行或构建

把 `VICTORY-NVIDIA-Launcher.cmd` 和 `VICTORY-NVIDIA-Launcher.ps1` 放在同一目录，双击 `.cmd` 即可运行源码版。

在仓库目录中使用 Windows PowerShell 运行以下命令，可以从仓库源码构建单文件版。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build.ps1
```

输出文件在 `build\VICTORY-NVIDIA-Launcher.exe`。`launcher-host/Program.cs` 是嵌入并运行脚本的 EXE 入口源码。

已用上游 `v2026.11.28.01` 验证启动到 D3D12 初始化。
