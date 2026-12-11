> **本项目仅提供启动器。** 游戏本体和 Darner／VIctory-NVIDIA 内核需要玩家自行准备。
>
> **This project contains the launcher only.** Supply your own game files and Darner or VIctory-NVIDIA engine.

# Darner_Launcher

[English](#english) · [简体中文](#简体中文) · [下载与历史版本 / Downloads and releases](https://github.com/Coolliangyuu/Darner_Launcher/releases)

## 软件截图 / Screenshots

![Darner Launcher 简体中文界面](docs/darner-launcher-zh-CN.png)

<details>
<summary>English interface</summary>

![Darner Launcher English interface](docs/darner-launcher-en-US.png)

</details>


## 简体中文

Darner_Launcher 是 Coolliangyuu 维护的第三方 Windows x64 启动器，兼容 Darner 和旧版 VIctory-NVIDIA。Darner 内核由 TrustNo1/Darner 上游项目维护。支持切换内核、保存游戏路径、调整画面与帧生成，以及查看键鼠和手柄操作指南。内核自带工具会随其版本开放。支持的 Darner 版本可查询、应用和撤销 NVIDIA 着色器堆设置。

1. 将 `Darner-Launcher-v1.6.0.exe` 放到可写的目录里打开。
2. 在「选择内核」选中自行准备的 `darner.exe` 或旧版 `victory.exe`。
3. 选择游戏文件夹或其中的 `game_scarlett_master.exe`，然后启动。

界面默认使用 Windows 界面语言。点击启动页的语言按钮并重新打开，即可切换中文和英文。合并测试版的设置、存档和缓存位于独立目录。切换前可通过当前内核的 F1 菜单导出存档。

v1.6.0 适配 Darner v2026.12.10.05。可以在启动器设置分辨率、超分、帧生成、光追、手柄图标和低延迟等选项。点「保存设置」或直接启动即可应用。启动器和游戏 F1 共用配置，点「读取 F1 设置」可加载游戏内保存的值。「官方工具」提供着色器预热、NVIDIA DLSS 与 AMD FSR 安装、日志打包和 NVIDIA 着色器堆工具。

在 Windows PowerShell 5.1 运行 `powershell.exe -File .\build.ps1`，输出到 `build`。预编译的单文件 EXE 和对应的源码标签均在 Releases。历史版本保留原本的 VIctory-NVIDIA 或 Darner 产品名。

## English

Darner_Launcher is an independent Windows x64 launcher maintained by Coolliangyuu. It supports the Darner engine maintained by TrustNo1/Darner and classic VIctory-NVIDIA engines. Switch engines, save game paths, configure graphics and frame generation, and look up keyboard and controller controls. Engine tools become available as supported by the selected executable. Supported Darner builds can query, apply or remove the NVIDIA shader heap profile.

1. Open `Darner-Launcher-v1.6.0.exe` from a writable folder.
2. Select your own `darner.exe` or classic `victory.exe`.
3. Select your game folder or `game_scarlett_master.exe`, then launch.

The interface follows your Windows display language by default. Use the language button on the launch tab and reopen to switch between English and Simplified Chinese. Merge test builds use their own data, settings and cache. Export saves from the current engine's F1 menu before switching if you want to move a save.

v1.6.0 supports Darner v2026.12.10.05. Set resolution, upscaling, frame generation, ray tracing, button icons and low-latency options in the launcher. Select Save settings or launch the game to apply your changes. The launcher shares settings with the in-game F1 menu. Select Read F1 settings to load changes saved in the game. Engine tools offers shader preloading, NVIDIA DLSS and AMD FSR installers, log bundles, and NVIDIA shader heap tools.

Build on Windows with Windows PowerShell 5.1 using `powershell.exe -File .\build.ps1`. Output goes to `build`. Releases includes the standalone executable and matching source tags. Earlier releases retain their original VIctory-NVIDIA or Darner branding.

上游内核 / Upstream engine: [TrustNo1/Darner](https://git.gtahub.st/TrustNo1/Darner/releases).
