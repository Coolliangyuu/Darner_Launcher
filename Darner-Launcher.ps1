param(
    [switch]$Check,
    [string]$LauncherRoot = $PSScriptRoot,
    [string]$DefaultEngine,
    [string]$DefaultGame
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$releasePage = 'https://git.gtahub.st/TrustNo1/Darner/releases'
$fluxerPage = 'https://fluxer.gg/tvbi7U5D'
$backupEngine = @('darner.exe', 'victory.exe' | ForEach-Object { Join-Path $LauncherRoot $_ }) |
    Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (!$backupEngine) { $backupEngine = $DefaultEngine }
$backupGame = if ($DefaultGame) { $DefaultGame } else { $LauncherRoot }
$pathsFile = Join-Path $LauncherRoot 'VICTORY-NVIDIA-Launcher.settings.json'
$utf8 = [Text.UTF8Encoding]::new($false)

function Write-SettingsFile([string]$Path, [string]$Content) {
    $parent = Split-Path -Parent $Path
    [void][IO.Directory]::CreateDirectory($parent)
    $staged = Join-Path $parent ('.darner-launcher-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($staged, $Content, $utf8)
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($staged, $Path, [NullString]::Value) }
        else { [IO.File]::Move($staged, $Path) }
    } finally {
        if ([IO.File]::Exists($staged)) { [IO.File]::Delete($staged) }
    }
}

function Get-EngineProfile {
    if ($script:engineFeatures.Merge) {
        $profileRoot = Join-Path $env:LOCALAPPDATA 'Darner-Launcher\merge'
        $file = Join-Path $profileRoot 'launcher-settings.txt'
        return @{
            Home = Join-Path $profileRoot 'data'
            Cache = Join-Path $profileRoot 'cache'
            LocalAppData = Join-Path $profileRoot 'local'
            Read = $file
            Write = $file
            Prefix = 'DARNER_'
        }
    }
    $legacyHome = Join-Path $env:LOCALAPPDATA 'victory'
    if (!$script:engineFeatures.Darner) {
        if ($env:VICTORY_HOME) { $legacyHome = $env:VICTORY_HOME }
        $file = Join-Path $legacyHome 'victory-settings.txt'
        return @{ Home = $legacyHome; Read = $file; Write = $file; Prefix = 'VICTORY_' }
    }

    $profileHome = Join-Path $env:LOCALAPPDATA 'darner'
    $pendingHome = $null
    $override = if ($env:DARNER_HOME) { $env:DARNER_HOME } else { $env:VICTORY_HOME }
    if ($override) { $profileHome = $override }
    elseif ($script:engineFeatures.Folders) {
        $foldersFile = Join-Path $profileHome 'folders.txt'
        if ([IO.File]::Exists($foldersFile)) {
            $folders = @{}
            foreach ($line in [IO.File]::ReadAllLines($foldersFile)) {
                if ($line -cmatch '^\s*(DARNER_HOME|MOVE_HOME_FROM)\s*=(.*)$') { $folders[$Matches[1]] = $Matches[2].Trim() }
            }
            if ($folders.DARNER_HOME) { $profileHome = $folders.DARNER_HOME }
            $pendingHome = $folders.MOVE_HOME_FROM
        }
    }
    if (!$override -and ![IO.Directory]::Exists($profileHome) -and [IO.Directory]::Exists($legacyHome) -and
        $profileHome -eq (Join-Path $env:LOCALAPPDATA 'darner')) {
        # Darner moves this directory itself. Stage the new settings inside it so it can do that.
        $profileHome = $legacyHome
    }
    $file = Join-Path $profileHome 'darner-settings.txt'
    $read = $file
    if (![IO.File]::Exists($read)) {
        if ($pendingHome -and [IO.File]::Exists((Join-Path $pendingHome 'darner-settings.txt'))) {
            $read = Join-Path $pendingHome 'darner-settings.txt'
        } else { $read = Join-Path $profileHome 'victory-settings.txt' }
    }
    return @{ Home = $profileHome; Read = $read; Write = $file; Prefix = 'DARNER_' }
}

function Get-MenuSettings($Profile) {
    $values = @{}
    if ([IO.File]::Exists($Profile.Read)) {
        foreach ($line in [IO.File]::ReadAllLines($Profile.Read)) {
            if ($line -cmatch '^\s*(?:VICTORY|DARNER)_([A-Z0-9_]+)\s*=(.*)$') { $values['VICTORY_' + $Matches[1]] = $Matches[2].Trim() }
        }
    }
    return $values
}

function Set-MenuSettings($Profile, $Values) {
    $lines = if ([IO.File]::Exists($Profile.Read)) { [IO.File]::ReadAllLines($Profile.Read) }
    $kept = foreach ($line in $lines) {
        if ($line -cmatch '^(\s*)(?:VICTORY|DARNER)_([A-Z0-9_]+)(\s*=.*)$') {
            if (!$Values.Contains('VICTORY_' + $Matches[2])) { $Matches[1] + $Profile.Prefix + $Matches[2] + $Matches[3] }
        } else { $line }
    }
    $updates = foreach ($key in $Values.Keys) { $Profile.Prefix + $key.Substring(8) + '=' + $Values[$key] }
    Write-SettingsFile $Profile.Write ((@($kept | Where-Object { $null -ne $_ }) + @($updates)) -join "`r`n")
}

function Resolve-Engine([string]$Path) {
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { throw '请选择 Darner 或旧版 VIctory-NVIDIA 的内核 EXE。' }
    $file = Get-Item -LiteralPath $Path
    if ($file.Extension -ne '.exe' -or $file.Name -eq 'game_scarlett_master.exe') { throw '请选择 darner.exe、带版本号的 Darner EXE 或旧版 victory.exe。' }
    return $file.FullName
}

function Resolve-Game([string]$Path) {
    if ($Path -and (Test-Path -LiteralPath $Path -PathType Container)) { $Path = Join-Path $Path 'game_scarlett_master.exe' }
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { throw '请选择包含 game_scarlett_master.exe 的游戏文件夹。' }
    $file = Get-Item -LiteralPath $Path
    if ($file.Name -ne 'game_scarlett_master.exe') { throw '请选择 game_scarlett_master.exe 或它所在的文件夹。' }
    return $file.FullName
}

function Join-EngineArguments([string[]]$Arguments) {
    # All arguments are fixed command tokens or files resolved by Windows.
    return ($Arguments | ForEach-Object { '"' + ($_ -replace '(\\+)$', '$1$1') + '"' }) -join ' '
}

function New-EngineStartInfo([string]$Engine, [string[]]$Arguments) {
    $info = [Diagnostics.ProcessStartInfo]::new($Engine, (Join-EngineArguments $Arguments))
    $info.WorkingDirectory = Split-Path -Parent $Engine
    $info.UseShellExecute = $false
    if ($script:engineFeatures.Merge) {
        $profile = Get-EngineProfile
        # The test build clears the legacy switches under LOCALAPPDATA, even with DARNER_DATA_DIR set.
        $info.EnvironmentVariables['LOCALAPPDATA'] = $profile.LocalAppData
        $info.EnvironmentVariables['DARNER_DATA_DIR'] = $profile.Home
        $info.EnvironmentVariables['DARNER_CACHE_DIR'] = $profile.Cache
    }
    return $info
}

function Start-Engine([string]$Engine, [string[]]$Arguments) {
    if ($script:engineFeatures.Merge) {
        $profile = Get-EngineProfile
        [void][IO.Directory]::CreateDirectory($profile.LocalAppData)
        [Diagnostics.Process]::Start((New-EngineStartInfo $Engine $Arguments)).Dispose()
    } else {
        Start-Process -FilePath $Engine -ArgumentList (Join-EngineArguments $Arguments) -WorkingDirectory (Split-Path -Parent $Engine)
    }
}

function Invoke-EngineCommand([string]$Engine, [string[]]$Arguments, [int]$Timeout = 8000) {
    $info = New-EngineStartInfo $Engine $Arguments
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($info)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit($Timeout)) { throw '等待内核命令超时。' }
        return @{ Code = $process.ExitCode; Text = ($stdout.GetAwaiter().GetResult() + $stderr.GetAwaiter().GetResult()).Trim() }
    } finally { $process.Dispose() }
}

$form = [Windows.Forms.Form]::new()
$form.Text = 'Darner 启动器 v1.4.0'
$form.Font = [Drawing.Font]::new('Microsoft YaHei UI', 10)
$form.AutoScaleMode = 'Dpi'
$form.StartPosition = 'CenterScreen'
$form.ClientSize = [Drawing.Size]::new(1010, 820)
$form.MinimumSize = [Drawing.Size]::new(830, 665)
$form.BackColor = [Drawing.Color]::FromArgb(244, 247, 250)

function New-Table($Parent, [int]$Columns) {
    $table = [Windows.Forms.TableLayoutPanel]::new()
    $table.ColumnCount = $Columns
    $table.Dock = 'Fill'
    $table.AutoScroll = $true
    [void]$Parent.Controls.Add($table)
    return $table
}

function Add-Row($Table, [int]$Height) {
    $row = $Table.RowCount
    $Table.RowCount++
    [void]$Table.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute', $Height))
    return $row
}

function Add-Label($Table, [string]$Text, [int]$Column, [int]$Row, [int]$Span = 1) {
    $label = [Windows.Forms.Label]::new()
    $label.Text = $Text
    $label.Dock = 'Fill'
    $label.TextAlign = 'MiddleLeft'
    $label.ForeColor = [Drawing.Color]::FromArgb(23, 38, 52)
    $Table.Controls.Add($label, $Column, $Row)
    $Table.SetColumnSpan($label, $Span)
    return $label
}

function Add-HelpLabel($Table, [string]$Text, [int]$Column, [int]$Row, [int]$Span = 1) {
    $label = Add-Label $Table $Text $Column $Row $Span
    $label.ForeColor = [Drawing.Color]::FromArgb(67, 86, 103)
    return $label
}

function New-Button([string]$Text, [int]$Width = 116) {
    $button = [Windows.Forms.Button]::new()
    $button.Text = $Text
    $button.Size = [Drawing.Size]::new($Width, 36)
    return $button
}

function Add-Field($Table, [string]$Label, [string]$HelpText, $BrowseButton) {
    $row = Add-Row $Table 37
    [void](Add-Label $Table $Label 0 $row)
    $box = [Windows.Forms.TextBox]::new()
    $box.Anchor = 'Left, Right'
    $box.AccessibleName = $Label
    $box.AccessibleDescription = $HelpText
    $Table.Controls.Add($box, 1, $row)
    $Table.SetColumnSpan($box, 2)
    $Table.Controls.Add($BrowseButton, 3, $row)
    $row = Add-Row $Table 22
    [void](Add-HelpLabel $Table $HelpText 1 $row 3)
    return $box
}

function Add-Choice($Table, [string]$Label, [System.Collections.Specialized.OrderedDictionary]$Choices, [string]$DisabledHelp = '') {
    $row = Add-Row $Table 42
    [void](Add-Label $Table $Label 0 $row)
    $box = [Windows.Forms.ComboBox]::new()
    $box.DropDownStyle = 'DropDownList'
    $box.Anchor = 'Left, Right'
    $box.AccessibleName = $Label
    $detail = Add-HelpLabel $Table '' 2 $row 2
    $box.Tag = @{ AllOptions = $Choices; Options = $Choices; Detail = $detail; DisabledHelp = $DisabledHelp }
    foreach ($option in $Choices.get_Values()) { [void]$box.Items.Add($option[0]) }
    $Table.Controls.Add($box, 1, $row)
    $box.Add_SelectedIndexChanged({ param($sender) Update-ChoiceHelp $sender })
    $box.Add_EnabledChanged({ param($sender) Update-ChoiceHelp $sender })
    $box.SelectedIndex = 0
    return $box
}

function Set-Choice($Box, [string]$Value) {
    if ($Box.Tag.Options.Contains($Value)) { $Box.SelectedItem = $Box.Tag.Options[$Value][0] }
    else { $Box.SelectedIndex = 0 }
}

function Get-Choice($Box) {
    if ($Box.SelectedIndex -ge 0) { return @($Box.Tag.Options.get_Keys())[$Box.SelectedIndex] }
    return ''
}

function Set-AvailableChoices($Box, [string[]]$Unavailable) {
    $choices = [ordered]@{}
    foreach ($key in $Box.Tag.AllOptions.get_Keys()) {
        if ($key -notin $Unavailable) { $choices[$key] = $Box.Tag.AllOptions[$key] }
    }
    if (($choices.get_Keys() -join '|') -eq ($Box.Tag.Options.get_Keys() -join '|')) { return }
    $selected = Get-Choice $Box
    $Box.BeginUpdate()
    try {
        $Box.Items.Clear()
        $Box.Tag.Options = $choices
        foreach ($option in $choices.get_Values()) { [void]$Box.Items.Add($option[0]) }
        Set-Choice $Box $selected
    } finally { $Box.EndUpdate() }
}

function Update-ChoiceHelp($Box) {
    if ($Box.SelectedIndex -lt 0) { return }
    $helpText = if (!$Box.Enabled -and $Box.Tag.DisabledHelp) { $Box.Tag.DisabledHelp }
    else { $Box.Tag.Options[(Get-Choice $Box)][1] }
    $Box.Tag.Detail.Text = $helpText
    $Box.AccessibleDescription = $helpText
}

function Add-Tab($Tabs, [string]$Text) {
    $tab = [Windows.Forms.TabPage]::new($Text)
    $tab.Padding = [Windows.Forms.Padding]::new(12)
    $tab.BackColor = [Drawing.Color]::White
    [void]$Tabs.TabPages.Add($tab)
    return $tab
}

$shell = New-Table $form 1
$shell.Padding = [Windows.Forms.Padding]::new(14, 8, 14, 8)
$row = Add-Row $shell 44
$heading = Add-Label $shell 'Darner' 0 $row
$heading.Font = [Drawing.Font]::new('Segoe UI Semibold', 19)
$shell.RowCount++
[void]$shell.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))
$tabs = [Windows.Forms.TabControl]::new()
$tabs.Dock = 'Fill'
$shell.Controls.Add($tabs, 0, 1)
$playTab = Add-Tab $tabs '启动与画面'
$guideTab = Add-Tab $tabs '按键指南'
$toolsTab = Add-Tab $tabs '官方工具'
$darnerTab = Add-Tab $tabs 'Darner 设置'

$row = Add-Row $shell 32
$status = Add-Label $shell '选择内核 EXE 和游戏路径后即可启动。' 0 $row
$status.AutoEllipsis = $true

$playPage = New-Table $playTab 1
$playPage.AutoScroll = $false
$playPage.RowCount = 2
[void]$playPage.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))
[void]$playPage.RowStyles.Add([Windows.Forms.RowStyle]::new('Absolute', 46))
$playScroll = [Windows.Forms.Panel]::new()
$playScroll.AutoScroll = $true
$playScroll.Dock = 'Fill'
$playPage.Controls.Add($playScroll, 0, 0)
$play = New-Table $playScroll 4
$play.Dock = 'Top'
$play.AutoScroll = $false
$play.AutoSize = $true
$play.AutoSizeMode = 'GrowAndShrink'
[void]$play.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 124))
[void]$play.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 42))
[void]$play.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 58))
[void]$play.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 124))
$engineBrowse = New-Button '选择内核…'
$engineBox = Add-Field $play '内核 EXE' '支持 darner.exe、带版本号的测试版 EXE 和旧版 victory.exe。' $engineBrowse
$gameBrowse = New-Button '选择游戏…'
$gameBox = Add-Field $play '游戏路径' '可以填游戏文件夹，或选择里面的 game_scarlett_master.exe。' $gameBrowse

$console = Add-Choice $play '主机模式' ([ordered]@{
    'series-s' = @('Series S（较轻）', '默认输出 1080p，提供较低的内部渲染档位。显卡余量有限时可先从这档起步。')
    'series-x' = @('Series X（较重）', '使用较高的输出分辨率，适合优先追求画质且显卡还有余量时。')
})
$pictureS = Add-Choice $play 'Series S 渲染' ([ordered]@{
    '720' = @('720p 渲染', '画质和负载的起点。可用游戏自带放大，或通过 DLSS Quality 放大。')
    '1080' = @('1080p 原生渲染（DLAA）', '原生 1080p 加抗锯齿，细节更清晰、更吃显卡。需安装 DLSS 文件。')
    '626' = @('626p 渲染', '用 DLSS Balanced 放大，较 720p 省显卡，细节会变软。需要 DLSS 文件。')
    '540' = @('540p 渲染', '用 DLSS Performance 放大，减轻显卡负载，远景细节损失较 626p 明显。')
    '360' = @('360p 渲染', '用 DLSS Ultra Performance 放大。远景细节更少，人物手臂可能闪烁。')
}) '主机模式选 Series S 时生效。'
$pictureX = Add-Choice $play 'Series X 画面' ([ordered]@{
    '1440' = @('2560 × 1440 输出', '输出 1440p。开启 DLSS 后，由所选 DLSS 档位决定内部渲染分辨率。')
    '1080to1440' = @('1080p 渲染 → 1440p 输出', '关闭 DLSS 时，从 1080p 渲染再放大到 1440p。开启 DLSS 后，由 DLSS 决定渲染分辨率。')
    '4k' = @('3840 × 2160 输出', '输出 4K，显卡和显存压力最高。开 DLSS 可以降低内部渲染负载。')
    '1080' = @('1920 × 1080 输出', '合并测试版支持的较低输出分辨率。')
    '720' = @('1280 × 720 输出', '合并测试版支持的最低内置输出分辨率。')
}) '主机模式选 Series X 时生效。这一组提供 1440p 或 4K 输出。'
$dlss = Add-Choice $play 'DLSS' ([ordered]@{
    quality = @('Quality（质量）', '保留较多细节，同时降低渲染负载。Series S 对应 720p 内部渲染。')
    balanced = @('Balanced（平衡）', '在清晰度和渲染负载之间折中。Series S 对应 626p。')
    performance = @('Performance（性能）', '进一步降低渲染负载，画面更软。Series S 对应 540p。')
    ultraperformance = @('Ultra Performance（超高性能）', '在低内部分辨率下重建画面。Series S 对应 360p。')
    dlaa = @('DLAA（原生抗锯齿）', '按输出尺寸渲染，再做抗锯齿。29.01 起用于 Series X。')
    off = @('关闭', '使用游戏自带的画面处理。Series S 回到 720p 渲染，启动器同时关闭帧生成。')
})
$model = Add-Choice $play 'DLSS 模型' ([ordered]@{
    '' = @('官方默认', '由已安装的 NVIDIA DLSS 按画质档位选择模型。没有特定画面问题时可先用这项。')
    auto = @('自动（按画质档）', '内核按档位挑选模型：性能用 M，超高性能用 L，其他档用 K。')
    k = @('K', 'NVIDIA 用于 DLAA、质量和平衡档的标准模型，偏向画面稳定和细节。')
    j = @('J', '画面有拖影时可以和 K 对照。J 有时减轻拖影，但细节闪烁可能增加。')
    m = @('M', 'NVIDIA 为性能档使用的模型，适合在低渲染分辨率下对比细节和速度。')
    l = @('L', '面向更低输入分辨率的重建模型，可改善细节稳定性，额外占用显卡时间。')
}) 'DLSS 开启时才使用模型。实际效果也取决于安装的 DLSS 版本。'
$generation = Add-Choice $play '帧生成' ([ordered]@{
    '0' = @('关闭', '只显示实际渲染的帧。适合排查过场卡顿、画面缺失或输入延迟。')
    '2' = @('2×', '每个渲染帧之间插入 1 帧，改善显示流畅度。操作响应仍取决于实际渲染速度。')
    '3' = @('3×', '每个渲染帧之间插入 2 帧。需要 RTX 50 系列的 DLSS 多帧生成。')
    '4' = @('4×', '每个渲染帧之间插入 3 帧。需要 RTX 50 系列，建议在原始帧率稳定时尝试。')
    '5' = @('5×', '每个渲染帧之间插入 4 帧。需要 RTX 50 系列，快速运动时更容易看到插帧瑕疵。')
    '6' = @('6×', '每个渲染帧之间插入 5 帧。需要 RTX 50 系列，画面流畅度更依赖插帧质量。')
}) '开启 DLSS 后才能在这个启动器里选择帧生成。'
$generationType = Add-Choice $play '帧生成类型' ([ordered]@{
    auto = @('自动', '优先使用显卡支持的 NVIDIA DLSS 帧生成，否则尝试 AMD FSR 3。')
    dlss = @('NVIDIA DLSS', '使用 NVIDIA 帧生成。RTX 40 支持 2×，RTX 50 可选更高倍率。')
    fsr = @('AMD FSR 3（2×）', '使用 AMD 插帧，最高 2×。需要 FSR 3 文件和 DLSS 超分。')
    fsr4 = @('AMD FSR 4（实验）', '使用内核的实验性 PC FSR 路径。插帧最高 2×，适合单独测试。')
}) '开启 DLSS 后才能选择帧生成类型。类型只在帧生成开启时生效。'
$fps = Add-Choice $play '渲染帧率上限' ([ordered]@{
    '1000' = @('不限制', '让内核以当前能达到的速度渲染，适合观察实际性能。')
    '120' = @('120 FPS', '给渲染节奏设定 120 FPS 上限。有余量时适合高刷新率屏幕。')
    '60' = @('60 FPS', '给渲染节奏设定 60 FPS 上限。实际帧率由场景和硬件决定。')
    '30' = @('30 FPS（游戏默认节奏）', '沿用游戏的 30 FPS 渲染节奏。能稳定超过 30 时，可用来压低帧率波动。')
})
$promptStyle = Add-Choice $play '按键图标' ([ordered]@{
    auto = @('自动', '按内核规则显示按键图标。新版 Darner 可在启动时识别已连接的 PlayStation 手柄。')
    gamepad = @('Xbox（A B X Y）', '使用游戏原有的 Xbox 按键图标。')
    playstation = @('PlayStation（× ○ □ △）', '显示 PlayStation 按键图标。Darner 会同时切到手柄输入。')
    keys = @('键盘图标', '显示内核内置键盘映射的操作提示。')
}) '所选内核会按输入设置显示图标。PlayStation 图标需选择支持它的内核。'
$rayTracing = Add-Choice $play '光线追踪' ([ordered]@{
    off = @('关闭', '关闭光追光照和反射。')
    software = @('软件光追', '在着色器里计算光追，开销随场景和显卡变化。')
    hardware = @('硬件光追', '支持时使用显卡的光追单元计算。')
})

$flagDescriptions = [ordered]@{
    '鼠标和键盘' = '鼠标控制视角，关闭后可使用手柄。'
    '无边框全屏' = '填满屏幕，切换窗口更方便。'
    '车辆视角回正' = '驾驶时自动把镜头转回车后。'
    '帧率瓶颈面板' = '进游戏显示瓶颈提示，按 F2 可切换。'
    '顶部 FPS' = '在游戏画面顶部显示帧率。'
    '统计面板' = '进游戏就显示帧时间、GPU、显存等数据。'
}
$checkHeight = 22
$descriptionHeight = 23
$flagRows = [Math]::Ceiling($flagDescriptions.Count / 2)
$row = Add-Row $play (($checkHeight + $descriptionHeight) * $flagRows + 6)
[void](Add-Label $play '显示与渲染' 0 $row)
$flags = New-Table $play 2
$play.SetCellPosition($flags, [Windows.Forms.TableLayoutPanelCellPosition]::new(1, $row))
$play.SetColumnSpan($flags, 3)
$flags.AutoScroll = $false
[void]$flags.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 50))
[void]$flags.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 50))
$flagControls = @{}
$flagIndex = 0
foreach ($label in $flagDescriptions.Keys) {
    $column = $flagIndex % 2
    if ($column -eq 0) {
        $flagRow = Add-Row $flags $checkHeight
        $helpRow = Add-Row $flags $descriptionHeight
    }
    $flag = [Windows.Forms.CheckBox]::new()
    $flag.AutoSize = $true
    $flag.Text = $label
    $flagControls[$label] = $flag
    $flag.AccessibleDescription = $flagDescriptions[$label]
    $flags.Controls.Add($flag, $column, $flagRow)
    [void](Add-HelpLabel $flags $flagDescriptions[$label] $column $helpRow)
    $flagIndex++
}
$mouseKeyboard = $flagControls['鼠标和键盘']
$vehicleCenter = $flagControls['车辆视角回正']
$advisor = $flagControls['帧率瓶颈面板']
$fullscreen = $flagControls['无边框全屏']
$fpsLine = $flagControls['顶部 FPS']
$panel = $flagControls['统计面板']

$actions = [Windows.Forms.FlowLayoutPanel]::new()
$actions.Dock = 'Fill'
$launch = New-Button '启动游戏' 134
$launch.BackColor = [Drawing.Color]::FromArgb(14, 85, 108)
$launch.ForeColor = [Drawing.Color]::White
$launch.FlatStyle = 'Flat'
$reloadButton = New-Button '读取 F1 设置' 130
$releases = New-Button 'Darner 发布页' 148
$actions.Controls.AddRange(@($launch, $reloadButton, $releases))
$playPage.Controls.Add($actions, 0, 1)
$form.AcceptButton = $launch
$actionHelp = [Windows.Forms.ToolTip]::new()
$actionHelp.SetToolTip($launch, '保存当前配置，并使用所选官方内核启动游戏。')
$actionHelp.SetToolTip($reloadButton, '把游戏里通过 F1 保存的设置载入启动器。')
$actionHelp.SetToolTip($releases, '打开 Darner 在 CodeFloe 的发布页。')
$form.Add_Disposed({ $actionHelp.Dispose() })

$inputTabs = [Windows.Forms.TabControl]::new()
$inputTabs.Dock = 'Fill'
$guideTab.Controls.Add($inputTabs)
$mouseTab = Add-Tab $inputTabs '鼠标和键盘'
$padTab = Add-Tab $inputTabs '手柄与旧键盘映射'

function Add-InputGuide($Tab, [string]$Intro, [System.Collections.Specialized.OrderedDictionary]$Controls, [string]$Footer) {
    $guide = New-Table $Tab 2
    [void]$guide.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 34))
    [void]$guide.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 66))
    $row = Add-Row $guide 45
    [void](Add-HelpLabel $guide $Intro 0 $row 2)
    foreach ($key in $Controls.Keys) {
        $row = Add-Row $guide 31
        [void](Add-Label $guide $key 0 $row)
        [void](Add-Label $guide $Controls[$key] 1 $row)
    }
    $row = Add-Row $guide 48
    [void](Add-HelpLabel $guide $Footer 0 $row 2)
    $guide.RowCount++
    [void]$guide.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))
}

$mouseControls = [ordered]@{
    '鼠标 / W A S D'='控制视角 / 移动'
    '鼠标左键 / 右键'='开火 / 瞄准。驾驶时为油门 / 刹车。'
    'F / Space'='上下车（Y） / X'
    'Shift 或 Enter / R 或 Backspace'='确认（A） / 返回（B）'
    'Tab / Q'='LB / RB'
    'Ctrl / 鼠标中键'='左摇杆按下 / 右摇杆按下'
    'Esc / V / 方向键'='菜单 / 查看 / 十字键'
    'F1'='打开设置并释放鼠标，关闭菜单后恢复视角控制。'
    'F2 / F3'='新版帧率瓶颈提示 / 统计面板'
}
Add-InputGuide $mouseTab '先在启动页勾选「鼠标和键盘」，再启动游戏。这是上游的默认键位。' $mouseControls '游戏内按 F1，选择 KEY BINDINGS。按 Enter 后输入新按键，Esc 取消。鼠标灵敏度用左右键调整，改动即时生效。'

$padControls = [ordered]@{
    'W A S D / I J K L'='左摇杆 / 右摇杆'; '方向键'='十字键';
    'Enter / Backspace'='A / B'; 'X / Y'='X / Y'; 'Q / E'='LB / RB'; 'Z / C'='LT / RT';
    'F / H'='左摇杆按下 / 右摇杆按下'; 'Esc / Tab'='Menu / View';
    'F1 / F2 / F3'='官方设置 / 新版帧率瓶颈提示 / 统计面板';
}
Add-InputGuide $padTab '切回手柄时关闭键鼠模式。在启动页的「按键图标」选择 Xbox 或 PlayStation，选项由所选内核决定。' $padControls 'PlayStation 对照为 A ↔ ×、B ↔ ○、X ↔ □、Y ↔ △。按住一类的动画提示可能沿用游戏原有图标。'

$darnerSettings = New-Table $darnerTab 4
$darnerSettings.AutoScroll = $true
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 144))
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 34))
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 66))
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 0))
$row = Add-Row $darnerSettings 44
$engineLabel = Add-Label $darnerSettings '请选择内核 EXE。' 0 $row 4

$darnerChoices = @(
    @{ Key='CONTROLS'; Feature='Controls'; Label='输入设备'; Options=[ordered]@{
        ''=@('自动', '按 Darner 的规则识别键盘和手柄。')
        gamepad=@('手柄', '优先使用手柄。画面提示可在启动页的「按键图标」调整。')
        dualsense=@('DualSense 原生', '使用 DualSense 的原生输入路径。支持 PS 图标的内核也会使用相应图标。')
        keyboard=@('键盘', '使用键盘输入和键盘提示。完整的鼠标控制还需在启动页开启「鼠标和键盘」。')
    }},
    @{ Key='REFLEX'; Feature='Reflex'; Label='NVIDIA Reflex'; Options=[ordered]@{
        ''=@('跟随内核', '沿用当前内核的默认低延迟设置。')
        off=@('关闭', '使用内核普通的帧调度。')
        on=@('开启', '缩短 NVIDIA 渲染队列以降低操作延迟。')
        boost=@('开启 + Boost', '降低操作延迟，同时尽量维持较高 GPU 频率，可能增加功耗。')
    }},
    @{ Key='ASPECT'; Feature='Aspect'; Label='画面宽高比'; Options=[ordered]@{
        auto=@('自动', '按内核默认的宽高比输出。')
        '16:9'=@('16:9', '用于 Series X 1440p 输出。')
        '16:10'=@('16:10', '用于 Series X 1440p 输出。')
        '21:9'=@('21:9', '用于 Series X 1440p 的超宽输出。')
        '32:9'=@('32:9', '用于支持的 Series X 1440p 超宽输出。')
        '4:3'=@('4:3', '用于 Series X 1440p 输出。')
    }},
    @{ Key='DS_TRIGGERS'; Feature='DualSenseTriggers'; Label='DualSense 自适应扳机'; Options=[ordered]@{
        ''=@('关闭', '使用手柄的普通扳机反馈。')
        '1'=@('开启', '在支持的原生 DualSense 输入路径上启用自适应扳机。')
    }},
    @{ Key='MENU_S_OUT'; Feature='SeriesSOutput'; Label='Series S 输出'; Options=[ordered]@{
        ''=@('1920 × 1080', '使用 Series S 默认输出。')
        '1440'=@('2560 × 1440', '需要开启 DLSS，输出更清晰，同时增加显卡和显存开销。')
        '4k'=@('3840 × 2160', '需要开启 DLSS。上游提示低于 10 GB 显存时可能出现卡顿或崩溃。')
    }},
    @{ Key='TEXTURE_QUALITY'; Feature='Textures'; Label='贴图质量'; Options=[ordered]@{
        ''=@('完整（默认）', '保留原始贴图细节，显存开销最高。')
        high=@('高', '为部分大贴图减少最高细节层级，节省显存。')
        medium=@('中', '进一步减少大贴图的显存开销。')
        half=@('半尺寸', '降低贴图尺寸，比中档更省显存。')
        low=@('低（四分之一尺寸）', '优先降低显存开销，贴图会更模糊。')
    }},
    @{ Key='HDR'; Feature='Hdr'; Label='HDR10 输出'; Options=[ordered]@{
        ''=@('关闭', '使用 SDR 输出。')
        '1'=@('开启', '先为游戏显示器开启 Windows HDR，再启动游戏。')
    }},
    @{ Key='SHARPENER'; Feature='Sharpener'; Label='锐化算法'; Options=[ordered]@{
        ''=@('NVIDIA NIS', '使用 NIS 锐化 DLSS 画面。锐化强度为零时关闭。')
        cas=@('AMD CAS', '在支持的画面路径使用 CAS 锐化，其余路径由内核使用 NIS。')
    }},
    @{ Key='SHARPEN'; Feature='Sharpener'; Label='锐化强度'; Options=[ordered]@{
        '0'=@('关闭', '保留 DLSS 输出的清晰度。')
    }},
    @{ Key='BINDINGS_ONLY'; Feature='BindingsOnly'; Label='键位配置方式'; Options=[ordered]@{
        ''=@('补充默认键位', '保留内置映射，bindings.ini 可补充或修改键位。')
        '1'=@('仅使用 bindings.ini', '键鼠模式下由 bindings.ini 决定键位，省略内置的额外映射。')
    }},
    @{ Key='HUD_SIDE'; Feature='HudPosition'; Label='FPS 和统计位置'; Options=[ordered]@{
        left=@('左上角', '将 FPS 和统计面板放在画面左上角。')
        right=@('右上角', '将 FPS 和统计面板放在画面右上角。')
    }},
    @{ Key='PANEL_SEE'; Feature='PanelSee'; Label='统计面板透明度'; Options=[ordered]@{
        ''=@('不透明', '统计面板使用实色背景。')
        '25'=@('25%', '让少量背景透过统计面板。')
        '50'=@('50%', '让一半背景透过统计面板。')
        '75'=@('75%', '让更多背景透过统计面板。')
    }}
)
foreach ($setting in $darnerChoices) {
    if ($setting.Key -eq 'SHARPEN') {
        foreach ($step in ((1..20 | ForEach-Object { $_ * 5 }) + (11..20 | ForEach-Object { $_ * 10 }))) {
            $amount = ($step / 100).ToString('0.##', [Globalization.CultureInfo]::InvariantCulture)
            $setting.Options[$amount] = @($amount, '强度越高，画面边缘越明显。高强度可能放大噪点和闪烁。')
        }
    }
    $setting.Box = Add-Choice $darnerSettings $setting.Label $setting.Options '所选内核不支持这一项。'
    $setting.Box.Tag.FeatureHelp = $setting.Box.Tag.DisabledHelp
}
$darnerSettings.RowCount++
[void]$darnerSettings.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))

$tools = New-Table $toolsTab 2
$tools.AutoScroll = $true
[void]$tools.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 180))
[void]$tools.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 100))
$toolList = @(
    @{Name='预热着色器'; Command='preload'; Note='使用选中的内核预热游戏。耗时较长，可在控制台查看进度。'},
    @{Name='安装 NVIDIA DLSS'; Command='get-dlss'; Note='从 NVIDIA 下载 DLSS 和帧生成所需文件。'},
    @{Name='安装 AMD FSR 3'; Command='get-fsr'; Note='下载 AMD FSR 3 帧生成所需文件。'},
    @{Name='安装 D3D12 运行库'; Command='get-d3d12'; Note='官方内核的 Windows 10 兼容工具。'},
    @{Name='下载 MFG Unlocker'; Command='get-mfg'; Note='RTX 20/30 的可选第三方模组，下载后可在游戏 F1 中启用。'},
    @{Name='检查 DLSS 支持'; Command='upscaler-check'; Note='查看本机 DLSS 和帧生成支持情况。'},
    @{Name='打开键位配置'; Command='bindings'; Note='查看 bindings.ini。进游戏后可用 F1 的 KEY BINDINGS 即时改键。'},
    @{Name='打开模组文件夹'; Command='mods'; Note='新版内核会在启动时加载这个文件夹里的模组 DLL。'},
    @{Name='打开日志文件夹'; Command='logs'; Note='查看所选内核生成的日志。'},
    @{Name='打开配置文件夹'; Command='profile'; Note='查看所选内核的设置和数据文件夹。'},
    @{Name='查询 NVIDIA 着色器堆'; Command='nv-status'; Note='检查 NVIDIA 驱动为所选内核名称应用的着色器堆大小。'},
    @{Name='应用 2048 MiB'; Command='nv-install'; Note='缓解部分光追设备丢失崩溃。关闭游戏后操作，需要管理员确认。'},
    @{Name='撤销 NVIDIA 堆配置'; Command='nv-remove'; Note='移除 Darner 创建的 NVIDIA 应用配置，需要管理员确认。'},
    @{Name='导出测试版存档'; Command='export-save'; Note='将合并测试版的当前存档导出到游戏目录的 Saves 文件夹。'},
    @{Name='打开作者 Fluxer'; Command='fluxer'; Note='作者会在这里分享部分测试版，从原帖下载后可在启动页选择。'}
)
$toolButtons = @{}
foreach ($tool in $toolList) {
    $row = Add-Row $tools 48
    $button = New-Button $tool.Name 162
    $button.Tag = $tool.Command
    $toolButtons[$tool.Command] = $button
    $tools.Controls.Add($button, 0, $row)
    [void](Add-Label $tools $tool.Note 1 $row)
}
$tools.RowCount++
[void]$tools.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))

function Save-Paths {
    $values = @{ engine = $engineBox.Text.Trim(); game = $gameBox.Text.Trim() }
    Write-SettingsFile $pathsFile (ConvertTo-Json $values)
}

function Show-Error($ErrorRecord) {
    $status.Text = $ErrorRecord.Exception.Message
    [void][Windows.Forms.MessageBox]::Show($form, $status.Text, 'Darner 启动器', 'OK', 'Warning')
}

function Show-NvProfileStatus([string]$Engine, [string[]]$Target) {
    $result = Invoke-EngineCommand $Engine (@('nv-profile', '--status') + $Target)
    if ($result.Code -ne 0) { throw "无法查询 NVIDIA 配置。$($result.Text)" }
    $status.Text = '已查询 NVIDIA 着色器堆。'
    [void][Windows.Forms.MessageBox]::Show($form, $result.Text, 'NVIDIA 着色器堆', 'OK', 'Information')
}

$script:nvProfileJob = $null
$nvProfileTimer = [Windows.Forms.Timer]::new()
$nvProfileTimer.Interval = 500
$nvProfileTimer.Add_Tick({
    $job = $script:nvProfileJob
    if (!$job.Process.HasExited) { return }
    $nvProfileTimer.Stop()
    $script:nvProfileJob = $null
    try {
        if ($job.Process.ExitCode -ne 0) { throw "NVIDIA 配置命令失败（退出代码 $($job.Process.ExitCode)）。" }
        Show-NvProfileStatus $job.Engine $job.Target
    } catch { Show-Error $_ }
    finally { $job.Process.Dispose() }
})
$form.Add_Disposed({
    $nvProfileTimer.Dispose()
    if ($script:nvProfileJob) { $script:nvProfileJob.Process.Dispose() }
})

function Invoke-NvProfileTool([string]$Engine, [string]$Command) {
    if ($script:nvProfileJob) { throw '已有 NVIDIA 配置命令在运行。' }
    $probe = Invoke-EngineCommand $Engine @('nv-profile', '--help')
    if ($probe.Code -ne 0 -or $probe.Text -notmatch '(?m)^\s*--status\b') { throw '所选内核未提供 NVIDIA 着色器堆命令。' }
    $engineName = [IO.Path]::GetFileName($Engine)
    $target = @()
    if ($engineName -ne 'darner.exe') {
        if ($probe.Text -notmatch '(?m)^\s*--exe\b') { throw '这个内核的驱动工具无法指定重命名的 EXE。' }
        $target = @('--exe', $engineName)
    }
    if ($Command -eq 'nv-status') {
        Show-NvProfileStatus $Engine $target
        return
    }
    if (Get-Process -Name 'darner*' -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -notlike '*launcher*' }) {
        throw '请先关闭正在运行的 Darner 游戏。'
    }
    $operation = if ($Command -eq 'nv-remove') { '--remove' } else { '--mb', '2048' }
    $description = if ($Command -eq 'nv-remove') { '撤销 Darner 创建的 NVIDIA 着色器堆配置？' } else { '为 Darner 应用 2048 MiB NVIDIA 着色器堆？' }
    $notice = "$description`r`n`r`n内核：$Engine`r`n驱动按应用名称匹配，可能影响同名 Darner 内核。Windows 会要求管理员确认。"
    if ([Windows.Forms.MessageBox]::Show($form, $notice, 'NVIDIA 驱动配置', 'YesNo', 'Question') -ne 'Yes') { return }
    $arguments = Join-EngineArguments (@('nv-profile') + $operation + $target)
    $process = Start-Process -FilePath $Engine -ArgumentList $arguments -WorkingDirectory (Split-Path -Parent $Engine) -Verb RunAs -WindowStyle Hidden -PassThru
    $script:nvProfileJob = @{ Process = $process; Engine = $Engine; Target = $target }
    $status.Text = '正在更新 NVIDIA 配置。'
    $nvProfileTimer.Start()
}

$script:engineFeatures = @{}
$script:engineProbeKey = $null
$script:syncing = $false
$modeBySeriesS = @{ '720' = 'quality'; '626' = 'balanced'; '540' = 'performance'; '1080' = 'dlaa'; '360' = 'ultraperformance' }
$seriesSByMode = @{}
foreach ($size in $modeBySeriesS.Keys) { $seriesSByMode[$modeBySeriesS[$size]] = $size }

function Refresh-EngineFeatures {
    $path = $engineBox.Text.Trim()
    $file = if ($path) { Get-Item -LiteralPath $path -ErrorAction SilentlyContinue }
    $key = if ($file -is [IO.FileInfo]) { "$($file.FullName)|$($file.Length)|$($file.LastWriteTimeUtc.Ticks)" } else { '' }
    if ($null -ne $script:engineProbeKey -and $script:engineProbeKey -ceq $key) { return }
    $image = ''
    if ($key) {
        try { $image = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($file.FullName)) }
        catch { $script:engineProbeKey = $null }
    }
    # The upstream EXE may be renamed. Detect the actual menu capabilities without launching it.
    $isMerge = $image.Contains('settings-cnf') -and $image.Contains('DARNER_PLAY_SET')
    $isDarner = $image.Contains('darner-settings.txt') -and ($isMerge -or $image.Contains('DARNER_MENU_CONSOLE'))
    $prefix = if ($isDarner) { 'DARNER_' } else { 'VICTORY_' }
    $customPrompts = !$isDarner -and $image.Contains('VICTORY_PROMPTS=playstation selected')
    $legacyPrompts = !$isDarner -and $image.Contains('VICTORY_PROMPTS') -and !$customPrompts -and !$image.Contains('CONTROLS is not KEYBOARD and MOUSE AND KEYBOARD is off')
    $nativePrompts = $isDarner -and $image.Contains('DARNER_PROMPTS') -and $image.Contains('the title loads the icon movie with PlayStation symbols')
    $outputMenu = $isDarner -and ($isMerge -or $image.Contains('DARNER_MENU_S_OUT'))
    $script:engineFeatures = @{
        Darner = $isDarner
        Merge = $isMerge
        HasEngine = $image.Length -gt 0
        Folders = $isDarner -and $image.Contains('MOVE_HOME_FROM') -and $image.Contains('folders.txt')
        SeriesSDlaa = $image.Contains('1920X1080 (DLAA)')
        UltraPerformance = $isMerge -or $image.Contains('640X360 (FASTEST)') -or ($isDarner -and $image.Contains('640X360 (ARMS FLICKER)'))
        AutoModel = $image.Contains('AUTO (BY MODE)')
        MouseKeyboard = $image.Contains($prefix + 'MNK')
        VehicleCenter = $image.Contains($prefix + 'VEHICLE_AUTO_CENTER')
        Advisor = $image.Contains('WHAT LIMITS FPS')
        Mods = $image.Contains('victory\mods') -or ($isDarner -and $image.Contains('darner\mods'))
        Fsr4 = $isMerge -or $image.Contains('FSR 4 (EXPERIMENTAL)')
        LegacyPrompts = $legacyPrompts
        CustomPrompts = $customPrompts
        NativePrompts = $nativePrompts
        PlayStationPrompts = $customPrompts -or $nativePrompts
        Controls = $isDarner -and $image.Contains('DARNER_CONTROLS')
        DualSense = $isDarner -and $image.Contains('DUALSENSE (NATIVE)')
        SeriesSOutput = $outputMenu
        SeriesS4k = $outputMenu -and ($isMerge -or $image.Contains('UNDER 10 GB OF VIDEO MEMORY 4K MAY STRUGGLE OR CRASH'))
        Textures = $isDarner -and $image.Contains('DARNER_TEXTURE_QUALITY') -and $image.Contains('TEXTURE QUALITY')
        Hdr = $isDarner -and $image.Contains('HDR (TURN ON WINDOWS HDR)')
        Sharpener = $isDarner -and $image.Contains('DARNER_SHARPENER') -and $image.Contains('SHARPEN AMOUNT')
        BindingsOnly = $isDarner -and $image.Contains('DARNER_BINDINGS_ONLY')
        HudPosition = $isDarner -and $image.Contains('DARNER_HUD_SIDE')
        PanelSee = $isDarner -and $image.Contains('DARNER_PANEL_SEE')
        RayTracingMenu = $isDarner -and ($isMerge -or $image.Contains('DARNER_MENU_RT'))
        Reflex = $isDarner -and $image.Contains('DARNER_REFLEX')
        Aspect = $isDarner -and $image.Contains('DARNER_ASPECT')
        DualSenseTriggers = $isDarner -and $image.Contains('DARNER_DS_TRIGGERS')
        NvProfile = $isDarner -and $image.Contains('nv-profile') -and $image.Contains('shader heap set to')
        ExportSave = $isMerge -and $image.Contains('export-save')
    }
    if (!$key -or $image.Length) { $script:engineProbeKey = $key }
    $mouseKeyboard.Enabled = $script:engineFeatures.MouseKeyboard
    $vehicleCenter.Enabled = $script:engineFeatures.VehicleCenter
    $advisor.Enabled = $script:engineFeatures.Advisor
    $toolButtons['bindings'].Enabled = $script:engineFeatures.MouseKeyboard
    $toolButtons['mods'].Enabled = $script:engineFeatures.Mods
    foreach ($command in 'nv-status', 'nv-install', 'nv-remove') { $toolButtons[$command].Enabled = $script:engineFeatures.NvProfile }
    foreach ($command in 'preload', 'get-mfg', 'upscaler-check') { $toolButtons[$command].Enabled = !$isMerge }
    $toolButtons['export-save'].Enabled = $script:engineFeatures.ExportSave
    $reloadButton.Enabled = !$isMerge
    $fpsLine.Enabled = !$isMerge
    $engineLabel.Text = if ($isMerge) { '已识别合并测试版。启动器设置、存档和缓存使用独立目录。其他选项可在游戏 F1 调整。' }
    elseif ($isDarner) { '已识别 Darner。这里的选项将在下次启动时应用。' }
    elseif ($script:engineFeatures.HasEngine) { '当前选择的是旧版内核。Darner 专属设置在这里不可用。' }
    else { '请选择内核 EXE。' }
    $inputTabs.SelectedTab = if ($script:engineFeatures.MouseKeyboard) { $mouseTab } else { $padTab }
}

function Set-EngineChoices([bool]$IsSeriesS) {
    $isMerge = $script:engineFeatures.Merge
    $newSeriesS = $script:engineFeatures.UltraPerformance
    $legacyDlaa = $script:engineFeatures.SeriesSDlaa -and !$newSeriesS
    $pictureOmissions = @(
        if (!$legacyDlaa) { '1080' }
        if (!$newSeriesS) { '360' }
    )
    $dlssOmissions = @(
        if ($IsSeriesS -and !$legacyDlaa) { 'dlaa' }
        if (!$newSeriesS) { 'ultraperformance' }
    )
    Set-AvailableChoices $pictureS $pictureOmissions
    Set-AvailableChoices $pictureX $(if (!$isMerge) { '1080', '720' })
    Set-AvailableChoices $dlss $dlssOmissions
    Set-AvailableChoices $model $(if (!$script:engineFeatures.AutoModel) { 'auto' })
    Set-AvailableChoices $generationType $(if (!$script:engineFeatures.Fsr4) { 'fsr4' })
    Set-AvailableChoices $generation $(if ($isMerge) { '5', '6' })
    $promptOmissions = @(
        if ($script:engineFeatures.LegacyPrompts) { 'auto' }
        if (!$script:engineFeatures.PlayStationPrompts) { 'playstation' }
        if (!$script:engineFeatures.LegacyPrompts) { 'keys' }
        if (!$script:engineFeatures.LegacyPrompts -and !$script:engineFeatures.CustomPrompts) { 'gamepad' }
    )
    Set-AvailableChoices $promptStyle $promptOmissions
    $promptStyle.Enabled = $script:engineFeatures.LegacyPrompts -or $script:engineFeatures.PlayStationPrompts
    Set-AvailableChoices $rayTracing $(if ($isMerge) { 'software' } elseif (!$script:engineFeatures.RayTracingMenu) { 'hardware' })
    $forcePs = $script:engineFeatures.NativePrompts -and (Get-Choice $promptStyle) -eq 'playstation'
    foreach ($setting in $darnerChoices) {
        $omissions = @(
            if ($setting.Key -eq 'MENU_S_OUT' -and !$script:engineFeatures.SeriesS4k) { '4k' }
            if ($setting.Key -eq 'CONTROLS' -and !$script:engineFeatures.DualSense) { 'dualsense' }
            if ($setting.Key -eq 'CONTROLS' -and $forcePs) { 'keyboard' }
        )
        Set-AvailableChoices $setting.Box $omissions
    }
}

function Read-Graphics {
    $profile = Get-EngineProfile
    $script:loadedProfile = $profile.Write
    $values = Get-MenuSettings $profile
    Set-Choice $console $values.VICTORY_MENU_CONSOLE
    Set-EngineChoices ((Get-Choice $console) -eq 'series-s')
    Set-Choice $pictureS $values.VICTORY_MENU_S_RES
    Set-Choice $pictureX $values.VICTORY_MENU_RES
    Set-Choice $dlss $values.VICTORY_MENU_DLSS
    if ((Get-Choice $console) -eq 'series-s' -and (Get-Choice $dlss) -ne 'off' -and $values.VICTORY_MENU_S_RES -and $pictureS.Tag.Options.Contains($values.VICTORY_MENU_S_RES)) {
        Set-Choice $dlss $modeBySeriesS[$values.VICTORY_MENU_S_RES]
    }
    Set-Choice $model $values.VICTORY_DLSS_PRESET
    Set-Choice $generation $(if ($values.VICTORY_MENU_FRAMEGEN -eq '1') { '2' } else { $values.VICTORY_MENU_FRAMEGEN })
    Set-Choice $generationType $values.VICTORY_MENU_FG_TYPE
    Set-Choice $fps $values.VICTORY_MENU_FPS
    $fullscreen.Checked = $values.VICTORY_FULLSCREEN -eq '1'
    $fpsLine.Checked = $values.VICTORY_FPS_LINE -ne '0'
    $panel.Checked = $values.VICTORY_PANEL -eq '1'
    $rt = if ($script:engineFeatures.RayTracingMenu -and $values.VICTORY_MENU_RT) { $values.VICTORY_MENU_RT }
    elseif ($script:engineFeatures.RayTracingMenu -and $values.VICTORY_HW_RT -eq '1') { 'hardware' }
    elseif ($values.VICTORY_BVH_BUILDER -eq '1') { 'software' }
    else { 'off' }
    Set-Choice $rayTracing $rt
    $mouseKeyboard.Checked = $values.VICTORY_MNK -eq '1'
    $vehicleCenter.Checked = $values.VICTORY_VEHICLE_AUTO_CENTER -eq '1'
    $advisor.Checked = $values.VICTORY_ADVISOR -eq '1'
    $style = if ($values.VICTORY_PROMPTS) { $values.VICTORY_PROMPTS }
    elseif ($script:engineFeatures.LegacyPrompts) { if ($mouseKeyboard.Checked) { 'keys' } else { 'gamepad' } }
    else { 'auto' }
    Set-Choice $promptStyle $style
    Set-EngineChoices ((Get-Choice $console) -eq 'series-s')
    foreach ($setting in $darnerChoices) {
        $value = $values['VICTORY_' + $setting.Key]
        Set-Choice $setting.Box $value
    }
}

function Get-Graphics {
    $mode = Get-Choice $dlss
    $count = Get-Choice $generation
    $type = Get-Choice $generationType
    if ($mode -eq 'off' -and $type -ne 'fsr4') { $count = '0' }
    if ($type -in 'fsr', 'fsr4' -and $count -ne '0') { $count = '2' }
    $values = [ordered]@{
        VICTORY_MENU_CONSOLE = Get-Choice $console
        VICTORY_MENU_S_RES = Get-Choice $pictureS
        VICTORY_MENU_RES = Get-Choice $pictureX
        VICTORY_MENU_DLSS = $mode
        VICTORY_DLSS_PRESET = Get-Choice $model
        VICTORY_MENU_FRAMEGEN = $count
        VICTORY_MENU_FG_TYPE = $type
        VICTORY_MENU_FPS = Get-Choice $fps
        VICTORY_FULLSCREEN = $(if ($fullscreen.Checked) { '1' } else { '' })
        VICTORY_FPS_LINE = $(if ($fpsLine.Checked) { '1' } else { '0' })
        VICTORY_PANEL = $(if ($panel.Checked) { '1' } else { '0' })
    }
    $rt = Get-Choice $rayTracing
    if ($script:engineFeatures.RayTracingMenu) { $values.VICTORY_MENU_RT = $rt }
    else { $values.VICTORY_BVH_BUILDER = if ($rt -eq 'software') { '1' } else { '' } }
    if ($script:engineFeatures.MouseKeyboard) { $values.VICTORY_MNK = $(if ($mouseKeyboard.Checked) { '1' } else { '' }) }
    if ($script:engineFeatures.VehicleCenter) { $values.VICTORY_VEHICLE_AUTO_CENTER = $(if ($vehicleCenter.Checked) { '1' } else { '' }) }
    if ($script:engineFeatures.Advisor) { $values.VICTORY_ADVISOR = $(if ($advisor.Checked) { '1' } else { '0' }) }
    if ($script:engineFeatures.LegacyPrompts -or $script:engineFeatures.PlayStationPrompts) {
        $style = Get-Choice $promptStyle
        $values.VICTORY_PROMPTS = if ($style -eq 'auto' -and !$script:engineFeatures.NativePrompts) { '' } else { $style }
    }
    foreach ($setting in $darnerChoices) {
        if ($script:engineFeatures[$setting.Feature]) { $values['VICTORY_' + $setting.Key] = Get-Choice $setting.Box }
    }
    if ($script:engineFeatures.NativePrompts -and $values.VICTORY_PROMPTS -eq 'playstation') {
        $values.VICTORY_MNK = ''
        if ($values.VICTORY_CONTROLS -eq 'keyboard') { $values.VICTORY_CONTROLS = 'gamepad' }
    }
    return $values
}

function Get-MergeLaunchArguments([string]$Game, $Graphics) {
    $arguments = @('play', $Game)
    $resolution = $Graphics.VICTORY_MENU_RES
    if ($Graphics.VICTORY_MENU_CONSOLE -eq 'series-s') {
        $arguments += '--series-s'
        $resolution = if ($Graphics.VICTORY_MENU_S_OUT) { $Graphics.VICTORY_MENU_S_OUT } else { '1080' }
    }
    $arguments += @('--res', $resolution, '--dlss', $Graphics.VICTORY_MENU_DLSS, '--fg-type', $Graphics.VICTORY_MENU_FG_TYPE, '--fps', $Graphics.VICTORY_MENU_FPS)
    if ($Graphics.VICTORY_REFLEX) { $arguments += @('--reflex', $Graphics.VICTORY_REFLEX) }
    if ($Graphics.VICTORY_MENU_FRAMEGEN -eq '0') { $arguments += @('--set', 'DARNER_FRAME_GENERATION=') }
    else { $arguments += @('--framegen', $Graphics.VICTORY_MENU_FRAMEGEN) }
    $arguments += @('--set', ('DARNER_RT=' + $Graphics.VICTORY_MENU_RT))
    $switches = @('DLSS_PRESET', 'FULLSCREEN', 'PANEL', 'MNK', 'ADVISOR', 'PROMPTS', 'CONTROLS', 'HDR', 'ASPECT', 'DS_TRIGGERS')
    foreach ($name in $switches) {
        $key = 'VICTORY_' + $name
        if ($Graphics.Contains($key)) { $arguments += @('--set', ('DARNER_' + $name + '=' + $Graphics[$key])) }
    }
    return $arguments
}

function Sync-Choices([bool]$FromPicture) {
    if ($script:syncing) { return }
    $script:syncing = $true
    try {
        $isSeriesS = (Get-Choice $console) -eq 'series-s'
        $isMerge = $script:engineFeatures.Merge
        Set-EngineChoices $isSeriesS
        $forcePs = $script:engineFeatures.NativePrompts -and (Get-Choice $promptStyle) -eq 'playstation'
        $mouseKeyboard.Enabled = $script:engineFeatures.MouseKeyboard -and !$forcePs
        if ($forcePs) { $mouseKeyboard.Checked = $false }
        $type = Get-Choice $generationType
        $pcFsr = !$isMerge -and $type -eq 'fsr4'
        $pictureS.Tag.DisabledHelp = if ($isSeriesS -and $pcFsr) { 'FSR 4 使用内核的 PC FSR 路径和质量档。' } else { '主机模式选 Series S 时生效。' }
        $pictureS.Enabled = $isSeriesS -and !$pcFsr
        $pictureX.Enabled = !$isSeriesS
        $dlss.Tag.DisabledHelp = '当前使用 FSR 4 的 PC 超分路径。'
        $dlss.Enabled = !$pcFsr
        if ($isSeriesS -and $pcFsr) {
            Set-Choice $pictureS '720'
        } elseif ($isSeriesS -and $FromPicture) {
            $size = Get-Choice $pictureS
            if ($size -ne '720' -or (Get-Choice $dlss) -ne 'off') { Set-Choice $dlss $modeBySeriesS[$size] }
        } elseif ($isSeriesS) {
            $mode = Get-Choice $dlss
            if ($mode -eq 'off') { Set-Choice $pictureS '720' }
            else { Set-Choice $pictureS $seriesSByMode[$mode] }
        }
        $hasDlss = (Get-Choice $dlss) -ne 'off'
        $fsrDlaa = !$isMerge -and $type -eq 'fsr' -and $script:engineFeatures.UltraPerformance -and (Get-Choice $dlss) -eq 'dlaa'
        $generation.Tag.DisabledHelp = if ($fsrDlaa) { '新版 FSR 3 插帧需要 DLSS 超分档。可改选 Quality、Balanced 或 Performance。' } else { '选择 DLSS 超分或支持的 FSR 4 后可使用帧生成。' }
        $model.Enabled = $hasDlss -and !$pcFsr
        $generation.Enabled = ($hasDlss -or $pcFsr) -and !$fsrDlaa
        $generationType.Enabled = $hasDlss -or $script:engineFeatures.Fsr4
        foreach ($setting in $darnerChoices) {
            $box = $setting.Box
            $box.Tag.DisabledHelp = $box.Tag.FeatureHelp
            $box.Enabled = [bool]$script:engineFeatures[$setting.Feature]
            if ($box.Enabled -and $setting.Key -eq 'MENU_S_OUT' -and (!$isSeriesS -or (!$isMerge -and (!$hasDlss -or $pcFsr)))) {
                $box.Tag.DisabledHelp = if ($isMerge) { '主机模式选 Series S 时生效。' } else { '需要 Series S 模式及 DLSS 超分。' }
                $box.Enabled = $false
            }
            if ($box.Enabled -and $setting.Feature -eq 'Sharpener' -and (!$hasDlss -or $pcFsr)) {
                $box.Tag.DisabledHelp = '开启 DLSS 后生效。'
                $box.Enabled = $false
            }
            Update-ChoiceHelp $box
        }
        if (!$generation.Enabled) { Set-Choice $generation '0' }
        elseif ($type -in 'fsr', 'fsr4' -and (Get-Choice $generation) -ne '0') { Set-Choice $generation '2' }
        Update-ChoiceHelp $pictureS
        Update-ChoiceHelp $generation
    } finally { $script:syncing = $false }
}

function Update-SelectedEngine([bool]$Reload = $false) {
    $previousProbe = $script:engineProbeKey
    Refresh-EngineFeatures
    if ($Reload -or $script:engineProbeKey -ne $previousProbe -or $script:loadedProfile -ne (Get-EngineProfile).Write) {
        $script:syncing = $true
        try { Read-Graphics } finally { $script:syncing = $false }
    }
    Sync-Choices $false
}

function Pick-File($Field, [bool]$IsEngine) {
    $dialog = [Windows.Forms.OpenFileDialog]::new()
    try {
        $dialog.Title = if ($IsEngine) { '选择 Darner 或旧版 VIctory-NVIDIA 内核' } else { '选择游戏目录里的 game_scarlett_master.exe' }
        $dialog.Filter = if ($IsEngine) { 'Darner 或 VIctory-NVIDIA 内核|darner*.exe;victory*.exe|Windows 程序 (*.exe)|*.exe' } else { '游戏程序 (game_scarlett_master.exe)|game_scarlett_master.exe' }
        if (Test-Path -LiteralPath $Field.Text -PathType Container) { $dialog.InitialDirectory = $Field.Text }
        elseif (Test-Path -LiteralPath $Field.Text -PathType Leaf) { $dialog.InitialDirectory = Split-Path -Parent $Field.Text }
        if ($dialog.ShowDialog($form) -ne 'OK') { return }
        if ($IsEngine) {
            $Field.Text = Resolve-Engine $dialog.FileName
            Update-SelectedEngine
        }
        else { $Field.Text = Split-Path -Parent (Resolve-Game $dialog.FileName) }
        Save-Paths
        $status.Text = '路径已保存。'
    } finally { $dialog.Dispose() }
}

$engineBrowse.Add_Click({ try { Pick-File $engineBox $true } catch { Show-Error $_ } })
$gameBrowse.Add_Click({ try { Pick-File $gameBox $false } catch { Show-Error $_ } })
$releases.Add_Click({ try { [void][Diagnostics.Process]::Start($releasePage) } catch { Show-Error $_ } })
$engineBox.Add_Leave({ try { Update-SelectedEngine } catch { Show-Error $_ } })
$reloadButton.Add_Click({ try {
    Update-SelectedEngine $true
    $status.Text = '已读取官方 F1 设置。'
} catch { Show-Error $_ } })
$launch.Add_Click({ try {
    $engine = Resolve-Engine $engineBox.Text.Trim()
    $game = Resolve-Game $gameBox.Text.Trim()
    Update-SelectedEngine
    Save-Paths
    $graphics = Get-Graphics
    Set-MenuSettings (Get-EngineProfile) $graphics
    $arguments = if ($script:engineFeatures.Merge) { Get-MergeLaunchArguments $game $graphics } else { @('play', $game) }
    Start-Engine $engine $arguments
    $status.Text = '已启动官方内核。需要调整时可按 F1。'
} catch { Show-Error $_ } })

foreach ($button in $tools.Controls) {
    if ($button -isnot [Windows.Forms.Button]) { continue }
    $button.Add_Click({ param($sender, $eventArgs)
        try {
            $command = [string]$sender.Tag
            if ($command -eq 'fluxer') {
                [void][Diagnostics.Process]::Start($fluxerPage)
                return
            }
            $engine = Resolve-Engine $engineBox.Text.Trim()
            Update-SelectedEngine
            if ($command -in 'nv-status', 'nv-install', 'nv-remove') {
                Invoke-NvProfileTool $engine $command
                return
            }
            $profileHome = (Get-EngineProfile).Home
            if ($command -eq 'profile') {
                if (![IO.Directory]::Exists($profileHome)) { throw '首次运行内核后会生成配置文件夹。' }
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + [IO.Path]::GetFullPath($profileHome) + '"'))
                return
            }
            if ($command -eq 'logs') {
                $folder = Join-Path $profileHome 'logs'
                if (!(Test-Path -LiteralPath $folder -PathType Container)) { throw '官方内核运行后会生成日志文件夹。' }
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + [IO.Path]::GetFullPath($folder) + '"'))
                return
            }
            if ($command -eq 'mods') {
                if (![IO.Directory]::Exists($profileHome)) { throw '首次运行内核后会生成配置文件夹。' }
                $folder = [IO.Path]::GetFullPath((Join-Path $profileHome 'mods'))
                [void][IO.Directory]::CreateDirectory($folder)
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + $folder + '"'))
                return
            }
            if ($command -eq 'bindings') {
                $file = Join-Path $profileHome 'bindings.ini'
                if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw '勾选鼠标和键盘并启动一次，内核会生成 bindings.ini。' }
                [void][Diagnostics.Process]::Start('notepad.exe', ('"' + [IO.Path]::GetFullPath($file) + '"'))
                return
            }
            $arguments = @($command)
            if ($command -eq 'preload') { $arguments += Split-Path -Parent (Resolve-Game $gameBox.Text.Trim()) }
            if ($command -eq 'export-save') { $arguments += Resolve-Game $gameBox.Text.Trim() }
            if ($command -eq 'upscaler-check') {
                # Keep the result visible after the one-shot diagnostic exits.
                $quotedEngine = "'" + $engine.Replace("'", "''") + "'"
                Start-Process powershell.exe -ArgumentList @('-NoProfile', '-NoExit', '-Command', "& $quotedEngine upscaler-check --device") -WorkingDirectory (Split-Path -Parent $engine)
            } else { Start-Engine $engine $arguments }
            $status.Text = "$($sender.Text)已启动，进度显示在官方内核的控制台。"
        } catch { Show-Error $_ }
    })
}

$savedPaths = if (Test-Path -LiteralPath $pathsFile -PathType Leaf) {
    try { Get-Content -LiteralPath $pathsFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $status.Text = '路径设置读取失败，可重新选择。' }
}
$engineBox.Text = if ($savedPaths.engine) { $savedPaths.engine } elseif (Test-Path -LiteralPath $backupEngine -PathType Leaf) { $backupEngine }
$gameBox.Text = if ($savedPaths.game) { $savedPaths.game } elseif (Test-Path -LiteralPath (Join-Path $backupGame 'game_scarlett_master.exe') -PathType Leaf) { $backupGame }
Update-SelectedEngine $true
$console.Add_SelectedIndexChanged({ Sync-Choices $false })
$dlss.Add_SelectedIndexChanged({ Sync-Choices $false })
$pictureS.Add_SelectedIndexChanged({ Sync-Choices $true })
$generation.Add_SelectedIndexChanged({ Sync-Choices $false })
$generationType.Add_SelectedIndexChanged({ Sync-Choices $false })
$promptStyle.Add_SelectedIndexChanged({ Sync-Choices $false })

try {
    if ($Check) {
        $engine = Resolve-Engine $engineBox.Text.Trim()
        $game = Resolve-Game $gameBox.Text.Trim()
        $arguments = if ($script:engineFeatures.Merge) { Get-MergeLaunchArguments $game (Get-Graphics) } else { @('play', $game) }
        $checkResult = Invoke-EngineCommand $engine ($arguments + '--help')
        if ($checkResult.Code -ne 0) { throw "官方内核的 play 参数检查失败。$($checkResult.Text)" }
        Write-Output "Engine: $engine"
        Write-Output "Game: $game"
    } else { [void]$form.ShowDialog() }
} finally { $form.Dispose() }
