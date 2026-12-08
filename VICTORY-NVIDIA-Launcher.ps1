param(
    [switch]$Check,
    [string]$LauncherRoot = $PSScriptRoot,
    [string]$DefaultEngine,
    [string]$DefaultGame
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$releasePage = 'https://github.com/trustno1-coder/VIctory-NVIDIA/releases'
$backupEngine = if ($DefaultEngine) { $DefaultEngine } else { Join-Path $LauncherRoot 'victory.exe' }
$backupGame = if ($DefaultGame) { $DefaultGame } else { $LauncherRoot }
$pathsFile = Join-Path $LauncherRoot 'VICTORY-NVIDIA-Launcher.settings.json'
$engineHome = if ($env:VICTORY_HOME) { $env:VICTORY_HOME } else { Join-Path $env:LOCALAPPDATA 'victory' }
$menuFile = Join-Path $engineHome 'victory-settings.txt'
$utf8 = [Text.UTF8Encoding]::new($false)

function Write-SettingsFile([string]$Path, [string]$Content) {
    $parent = Split-Path -Parent $Path
    [void][IO.Directory]::CreateDirectory($parent)
    $staged = Join-Path $parent ('.victory-launcher-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($staged, $Content, $utf8)
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($staged, $Path, [NullString]::Value) }
        else { [IO.File]::Move($staged, $Path) }
    } finally {
        if ([IO.File]::Exists($staged)) { [IO.File]::Delete($staged) }
    }
}

function Get-MenuSettings {
    $values = @{}
    if (Test-Path -LiteralPath $menuFile -PathType Leaf) {
        foreach ($line in [IO.File]::ReadAllLines($menuFile)) {
            if ($line -cmatch '^\s*(VICTORY_[A-Z0-9_]+)\s*=(.*)$') { $values[$Matches[1]] = $Matches[2].Trim() }
        }
    }
    return $values
}

function Set-MenuSettings($Values) {
    $lines = if (Test-Path -LiteralPath $menuFile -PathType Leaf) { [IO.File]::ReadAllLines($menuFile) }
    $kept = foreach ($line in $lines) {
        if ($line -cnotmatch '^\s*(VICTORY_[A-Z0-9_]+)\s*=' -or !$Values.Contains($Matches[1])) { $line }
    }
    $updates = foreach ($key in $Values.Keys) { "$key=$($Values[$key])" }
    Write-SettingsFile $menuFile ((@($kept | Where-Object { $null -ne $_ }) + @($updates)) -join "`r`n")
}

function Resolve-Engine([string]$Path) {
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { throw '请选择从官方 Releases 下载的 victory.exe。' }
    $file = Get-Item -LiteralPath $Path
    if ($file.Extension -ne '.exe' -or $file.Name -eq 'game_scarlett_master.exe') { throw '发布内核应为 victory.exe。' }
    return $file.FullName
}

function Resolve-Game([string]$Path) {
    if ($Path -and (Test-Path -LiteralPath $Path -PathType Container)) { $Path = Join-Path $Path 'game_scarlett_master.exe' }
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { throw '请选择包含 game_scarlett_master.exe 的游戏文件夹。' }
    $file = Get-Item -LiteralPath $Path
    if ($file.Name -ne 'game_scarlett_master.exe') { throw '请选择 game_scarlett_master.exe 或它所在的文件夹。' }
    return $file.FullName
}

function Start-Engine([string]$Engine, [string[]]$Arguments) {
    # All arguments are fixed command tokens or files resolved by Windows.
    $argumentLine = ($Arguments | ForEach-Object { '"' + ($_ -replace '(\\+)$', '$1$1') + '"' }) -join ' '
    Start-Process -FilePath $Engine -ArgumentList $argumentLine -WorkingDirectory (Split-Path -Parent $Engine)
}

$form = [Windows.Forms.Form]::new()
$form.Text = 'VICTORY-NVIDIA 启动器 v1.2.0'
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
$heading = Add-Label $shell 'VICTORY-NVIDIA' 0 $row
$heading.Font = [Drawing.Font]::new('Segoe UI Semibold', 19)
$shell.RowCount++
[void]$shell.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))
$tabs = [Windows.Forms.TabControl]::new()
$tabs.Dock = 'Fill'
$shell.Controls.Add($tabs, 0, 1)
$playTab = Add-Tab $tabs '启动与画面'
$guideTab = Add-Tab $tabs '按键指南'
$toolsTab = Add-Tab $tabs '官方工具'

$row = Add-Row $shell 32
$status = Add-Label $shell '选择官方 victory.exe 和游戏路径后即可启动。' 0 $row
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
$engineBox = Add-Field $play '官方内核' '选择官方 Release 的 victory.exe。更新时下载新版，再在这里切换。' $engineBrowse
$gameBrowse = New-Button '选择游戏…'
$gameBox = Add-Field $play '游戏路径' '可以填游戏文件夹，或选择里面的 game_scarlett_master.exe。' $gameBrowse

$console = Add-Choice $play '主机模式' ([ordered]@{
    'series-s' = @('Series S（较轻）', '输出 1080p，提供较低的内部渲染档位。显卡余量有限时可先从这档起步。')
    'series-x' = @('Series X（较重）', '使用较高的输出分辨率，适合优先追求画质且显卡还有余量时。')
})
$pictureS = Add-Choice $play 'Series S 画面' ([ordered]@{
    '720' = @('720p 渲染 → 1080p 输出', '画质和负载的起点。可用游戏自带放大，或通过 DLSS Quality 输出 1080p。')
    '1080' = @('1080p 原生渲染（DLAA）', '原生 1080p 加抗锯齿，细节更清晰、更吃显卡。需安装 DLSS 文件。')
    '626' = @('626p 渲染 → 1080p 输出', '用 DLSS Balanced 放大，较 720p 省显卡，细节会变软。需要 DLSS 文件。')
    '540' = @('540p 渲染 → 1080p 输出', '用 DLSS Performance 放大，减轻显卡负载，远景细节损失较 626p 明显。')
    '360' = @('360p 渲染 → 1080p 输出', '用 DLSS Ultra Performance 放大。渲染负载最低，远景细节更少。')
}) '主机模式选 Series S 时生效。这一组始终输出 1080p。'
$pictureX = Add-Choice $play 'Series X 画面' ([ordered]@{
    '1440' = @('2560 × 1440 输出', '输出 1440p。开启 DLSS 后，由所选 DLSS 档位决定内部渲染分辨率。')
    '1080to1440' = @('1080p 渲染 → 1440p 输出', '关闭 DLSS 时，从 1080p 渲染再放大到 1440p。开启 DLSS 后，由 DLSS 决定渲染分辨率。')
    '4k' = @('3840 × 2160 输出', '输出 4K，显卡和显存压力最高。开 DLSS 可以降低内部渲染负载。')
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
    auto = @('跟随输入设置', '按内核的默认规则显示按键图标。')
    gamepad = @('Xbox（A B X Y）', '使用游戏原有的 Xbox 按键图标。')
    playstation = @('PlayStation（× ○ □ △）', '显示 PlayStation 按键图标，手柄输入方式由 F1 的 CONTROLS 管理。')
    keys = @('键盘图标', '显示内核内置键盘映射的操作提示。')
}) '所选内核会按输入设置显示图标。PlayStation 图标需选择支持它的内核。'

$flagDescriptions = [ordered]@{
    '鼠标和键盘' = '鼠标控制视角，关闭后可使用手柄。'
    '无边框全屏' = '填满屏幕，切换窗口更方便。'
    '车辆视角回正' = '驾驶时自动把镜头转回车后。'
    '帧率瓶颈面板' = '进游戏显示瓶颈提示，按 F2 可切换。'
    '顶部 FPS' = '在游戏画面顶部显示帧率。'
    '统计面板' = '进游戏就显示帧时间、GPU、显存等数据。'
    '光追' = '启用光追光照和反射。性能随显卡、场景变化。'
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
$rayTracing = $flagControls['光追']

$actions = [Windows.Forms.FlowLayoutPanel]::new()
$actions.Dock = 'Fill'
$launch = New-Button '启动游戏' 134
$launch.BackColor = [Drawing.Color]::FromArgb(14, 85, 108)
$launch.ForeColor = [Drawing.Color]::White
$launch.FlatStyle = 'Flat'
$reload = New-Button '读取 F1 设置' 130
$releases = New-Button '打开官方 Releases' 164
$actions.Controls.AddRange(@($launch, $reload, $releases))
$playPage.Controls.Add($actions, 0, 1)
$form.AcceptButton = $launch
$actionHelp = [Windows.Forms.ToolTip]::new()
$actionHelp.SetToolTip($launch, '保存当前配置，并使用所选官方内核启动游戏。')
$actionHelp.SetToolTip($reload, '把游戏里通过 F1 保存的设置载入启动器。')
$actionHelp.SetToolTip($releases, '打开官方发布页，可以下载新版本的 victory.exe。')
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

$tools = New-Table $toolsTab 2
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
    @{Name='打开日志文件夹'; Command='logs'; Note='查看官方内核生成的日志。'}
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
    [void][Windows.Forms.MessageBox]::Show($form, $status.Text, 'VICTORY-NVIDIA', 'OK', 'Warning')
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
    $playStationPrompts = $image.Contains('VICTORY_PROMPTS=playstation selected')
    $legacyPrompts = $image.Contains('VICTORY_PROMPTS') -and !$playStationPrompts -and !$image.Contains('CONTROLS is not KEYBOARD and MOUSE AND KEYBOARD is off')
    $script:engineFeatures = @{
        SeriesSDlaa = $image.Contains('1920X1080 (DLAA)')
        UltraPerformance = $image.Contains('640X360 (FASTEST)')
        AutoModel = $image.Contains('AUTO (BY MODE)')
        MouseKeyboard = $image.Contains('VICTORY_MNK')
        VehicleCenter = $image.Contains('VICTORY_VEHICLE_AUTO_CENTER')
        Advisor = $image.Contains('WHAT LIMITS FPS')
        Mods = $image.Contains('(victory\mods)')
        Fsr4 = $image.Contains('FSR 4 (EXPERIMENTAL)')
        LegacyPrompts = $legacyPrompts
        PlayStationPrompts = $playStationPrompts
    }
    if (!$key -or $image.Length) { $script:engineProbeKey = $key }
    $mouseKeyboard.Enabled = $script:engineFeatures.MouseKeyboard
    $vehicleCenter.Enabled = $script:engineFeatures.VehicleCenter
    $advisor.Enabled = $script:engineFeatures.Advisor
    $toolButtons['bindings'].Enabled = $script:engineFeatures.MouseKeyboard
    $toolButtons['mods'].Enabled = $script:engineFeatures.Mods
    $inputTabs.SelectedTab = if ($script:engineFeatures.MouseKeyboard) { $mouseTab } else { $padTab }
}

function Set-EngineChoices([bool]$IsSeriesS) {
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
    Set-AvailableChoices $dlss $dlssOmissions
    Set-AvailableChoices $model $(if (!$script:engineFeatures.AutoModel) { 'auto' })
    Set-AvailableChoices $generationType $(if (!$script:engineFeatures.Fsr4) { 'fsr4' })
    $promptOmissions = @(
        if ($script:engineFeatures.LegacyPrompts) { 'auto' }
        if (!$script:engineFeatures.PlayStationPrompts) { 'playstation' }
        if (!$script:engineFeatures.LegacyPrompts) { 'keys' }
        if (!$script:engineFeatures.LegacyPrompts -and !$script:engineFeatures.PlayStationPrompts) { 'gamepad' }
    )
    Set-AvailableChoices $promptStyle $promptOmissions
    $promptStyle.Enabled = $script:engineFeatures.LegacyPrompts -or $script:engineFeatures.PlayStationPrompts
}

function Read-Graphics {
    $values = Get-MenuSettings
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
    $rayTracing.Checked = $values.VICTORY_BVH_BUILDER -eq '1'
    $mouseKeyboard.Checked = $values.VICTORY_MNK -eq '1'
    $vehicleCenter.Checked = $values.VICTORY_VEHICLE_AUTO_CENTER -eq '1'
    $advisor.Checked = $values.VICTORY_ADVISOR -eq '1'
    $style = if ($values.VICTORY_PROMPTS) { $values.VICTORY_PROMPTS }
    elseif ($script:engineFeatures.LegacyPrompts) { if ($mouseKeyboard.Checked) { 'keys' } else { 'gamepad' } }
    else { 'auto' }
    Set-Choice $promptStyle $style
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
        VICTORY_BVH_BUILDER = $(if ($rayTracing.Checked) { '1' } else { '' })
    }
    if ($script:engineFeatures.MouseKeyboard) { $values.VICTORY_MNK = $(if ($mouseKeyboard.Checked) { '1' } else { '' }) }
    if ($script:engineFeatures.VehicleCenter) { $values.VICTORY_VEHICLE_AUTO_CENTER = $(if ($vehicleCenter.Checked) { '1' } else { '' }) }
    if ($script:engineFeatures.Advisor) { $values.VICTORY_ADVISOR = $(if ($advisor.Checked) { '1' } else { '0' }) }
    if ($script:engineFeatures.LegacyPrompts -or $script:engineFeatures.PlayStationPrompts) {
        $style = Get-Choice $promptStyle
        $values.VICTORY_PROMPTS = if ($style -eq 'auto') { '' } else { $style }
    }
    return $values
}

function Sync-Choices([bool]$FromPicture) {
    if ($script:syncing) { return }
    $script:syncing = $true
    try {
        $isSeriesS = (Get-Choice $console) -eq 'series-s'
        Set-EngineChoices $isSeriesS
        $type = Get-Choice $generationType
        $pcFsr = $type -eq 'fsr4'
        $pictureS.Tag.DisabledHelp = if ($isSeriesS -and $pcFsr) { 'FSR 4 使用内核的 PC FSR 路径和质量档。' } else { '主机模式选 Series S 时生效。这一组始终输出 1080p。' }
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
        $fsrDlaa = $type -eq 'fsr' -and $script:engineFeatures.UltraPerformance -and (Get-Choice $dlss) -eq 'dlaa'
        $generation.Tag.DisabledHelp = if ($fsrDlaa) { '新版 FSR 3 插帧需要 DLSS 超分档。可改选 Quality、Balanced 或 Performance。' } else { '选择 DLSS 超分或支持的 FSR 4 后可使用帧生成。' }
        $model.Enabled = $hasDlss -and !$pcFsr
        $generation.Enabled = ($hasDlss -or $pcFsr) -and !$fsrDlaa
        $generationType.Enabled = $hasDlss -or $script:engineFeatures.Fsr4
        if (!$generation.Enabled) { Set-Choice $generation '0' }
        elseif ($type -in 'fsr', 'fsr4' -and (Get-Choice $generation) -ne '0') { Set-Choice $generation '2' }
        Update-ChoiceHelp $pictureS
        Update-ChoiceHelp $generation
    } finally { $script:syncing = $false }
}

function Pick-File($Field, [bool]$IsEngine) {
    $dialog = [Windows.Forms.OpenFileDialog]::new()
    try {
        $dialog.Title = if ($IsEngine) { '选择官方 Release 内核' } else { '选择游戏目录里的 game_scarlett_master.exe' }
        $dialog.Filter = if ($IsEngine) { 'VICTORY-NVIDIA 内核 (victory.exe)|victory.exe|Windows 程序 (*.exe)|*.exe' } else { '游戏程序 (game_scarlett_master.exe)|game_scarlett_master.exe' }
        if (Test-Path -LiteralPath $Field.Text -PathType Container) { $dialog.InitialDirectory = $Field.Text }
        elseif (Test-Path -LiteralPath $Field.Text -PathType Leaf) { $dialog.InitialDirectory = Split-Path -Parent $Field.Text }
        if ($dialog.ShowDialog($form) -ne 'OK') { return }
        if ($IsEngine) {
            $Field.Text = Resolve-Engine $dialog.FileName
            Refresh-EngineFeatures
            Sync-Choices $false
        }
        else { $Field.Text = Split-Path -Parent (Resolve-Game $dialog.FileName) }
        Save-Paths
        $status.Text = '路径已保存。'
    } finally { $dialog.Dispose() }
}

$engineBrowse.Add_Click({ try { Pick-File $engineBox $true } catch { Show-Error $_ } })
$gameBrowse.Add_Click({ try { Pick-File $gameBox $false } catch { Show-Error $_ } })
$releases.Add_Click({ try { [void][Diagnostics.Process]::Start($releasePage) } catch { Show-Error $_ } })
$engineBox.Add_Leave({ Refresh-EngineFeatures; Sync-Choices $false })
$reload.Add_Click({ try {
    Refresh-EngineFeatures
    $script:syncing = $true
    try { Read-Graphics } finally { $script:syncing = $false }
    Sync-Choices $false
    $status.Text = '已读取官方 F1 设置。'
} catch { Show-Error $_ } })
$launch.Add_Click({ try {
    $engine = Resolve-Engine $engineBox.Text.Trim()
    $game = Resolve-Game $gameBox.Text.Trim()
    Refresh-EngineFeatures
    Sync-Choices $false
    Save-Paths
    Set-MenuSettings (Get-Graphics)
    Start-Engine $engine @('play', $game)
    $status.Text = '已启动官方内核。需要调整时可按 F1。'
} catch { Show-Error $_ } })

foreach ($button in $tools.Controls) {
    if ($button -isnot [Windows.Forms.Button]) { continue }
    $button.Add_Click({ param($sender, $eventArgs)
        try {
            $command = [string]$sender.Tag
            if ($command -eq 'logs') {
                $folder = Join-Path $engineHome 'logs'
                if (!(Test-Path -LiteralPath $folder -PathType Container)) { throw '官方内核运行后会生成日志文件夹。' }
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + [IO.Path]::GetFullPath($folder) + '"'))
                return
            }
            if ($command -eq 'mods') {
                $folder = [IO.Path]::GetFullPath((Join-Path $engineHome 'mods'))
                [void][IO.Directory]::CreateDirectory($folder)
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + $folder + '"'))
                return
            }
            if ($command -eq 'bindings') {
                $file = Join-Path $engineHome 'bindings.ini'
                if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw '勾选鼠标和键盘并启动一次，内核会生成 bindings.ini。' }
                [void][Diagnostics.Process]::Start('notepad.exe', ('"' + [IO.Path]::GetFullPath($file) + '"'))
                return
            }
            $engine = Resolve-Engine $engineBox.Text.Trim()
            $arguments = @($command)
            if ($command -eq 'preload') { $arguments += Split-Path -Parent (Resolve-Game $gameBox.Text.Trim()) }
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
Refresh-EngineFeatures
Read-Graphics
Sync-Choices $false
$console.Add_SelectedIndexChanged({ Sync-Choices $false })
$dlss.Add_SelectedIndexChanged({ Sync-Choices $false })
$pictureS.Add_SelectedIndexChanged({ Sync-Choices $true })
$generation.Add_SelectedIndexChanged({ Sync-Choices $false })
$generationType.Add_SelectedIndexChanged({ Sync-Choices $false })

try {
    if ($Check) {
        $engine = Resolve-Engine $engineBox.Text.Trim()
        $game = Resolve-Game $gameBox.Text.Trim()
        & $engine play $game --help | Out-Null
        if ($LASTEXITCODE -ne 0) { throw '官方内核的 play 参数检查失败。' }
        Write-Output "Engine: $engine"
        Write-Output "Game: $game"
    } else { [void]$form.ShowDialog() }
} finally { $form.Dispose() }
