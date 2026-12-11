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
$languagePath = Join-Path $LauncherRoot 'Darner-Launcher.language.txt'
$savedLanguage = if ([IO.File]::Exists($languagePath)) { [IO.File]::ReadAllText($languagePath).Trim() }
$script:useEnglish = if ($savedLanguage -in 'en-US', 'zh-CN') { $savedLanguage -eq 'en-US' } else { $PSUICulture -notlike 'zh*' }

function Get-LauncherText([string]$Chinese, [string]$English) {
    if ($script:useEnglish) { return $English }
    return $Chinese
}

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
    $override = if ($env:DARNER_HOME -and (!$script:engineFeatures.NativeRun -or $env:DARNER_HOME_PICKED -ne '1')) { $env:DARNER_HOME }
        elseif (!$script:engineFeatures.NativeRun) { $env:VICTORY_HOME }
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
    if ($script:engineFeatures.NativeRun) { return @{ Home = $profileHome; PendingHome = $pendingHome } }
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
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { throw $(Get-LauncherText '请选择 Darner 或旧版 VIctory-NVIDIA 的内核 EXE。' 'Select a Darner or classic VIctory-NVIDIA engine executable.') }
    $file = Get-Item -LiteralPath $Path
    if ($file.Extension -ne '.exe' -or $file.Name -eq 'game_scarlett_master.exe') { throw $(Get-LauncherText '请选择 darner.exe、带版本号的 Darner EXE 或旧版 victory.exe。' 'Select darner.exe, a versioned Darner executable, or the classic victory.exe.') }
    return $file.FullName
}

function Resolve-Game([string]$Path) {
    if ($Path -and (Test-Path -LiteralPath $Path -PathType Container)) { $Path = Join-Path $Path 'game_scarlett_master.exe' }
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Leaf)) { throw $(Get-LauncherText '请选择包含 game_scarlett_master.exe 的游戏文件夹。' 'Select the game folder containing game_scarlett_master.exe.') }
    $file = Get-Item -LiteralPath $Path
    if ($file.Name -ne 'game_scarlett_master.exe') { throw $(Get-LauncherText '请选择 game_scarlett_master.exe 或它所在的文件夹。' 'Select game_scarlett_master.exe or its folder.') }
    return $file.FullName
}

function Resolve-EnginePath([string]$Path) {
    if (!$Path) { return }
    if (![IO.Path]::IsPathRooted($Path)) { $Path = Join-Path (Split-Path -Parent (Resolve-Engine $engineBox.Text.Trim())) $Path }
    return [IO.Path]::GetFullPath($Path)
}

function Get-NativeSettingsProfile([string]$Game) {
    $titleId = [uint32]0
    $manifest = Join-Path (Split-Path -Parent $Game) 'MicrosoftGame.config'
    if ([IO.File]::Exists($manifest)) {
        $xml = [Xml.XmlDocument]::new()
        $readerSettings = [Xml.XmlReaderSettings]::new()
        $readerSettings.DtdProcessing = 'Ignore'
        $reader = [Xml.XmlReader]::Create($manifest, $readerSettings)
        try { $xml.Load($reader) } finally { $reader.Dispose() }
        $title = $xml.SelectSingleNode('/*[local-name()="Game"]/*[local-name()="TitleId"]')
        if ($title) { [void][uint32]::TryParse($title.InnerText.Trim(), [Globalization.NumberStyles]::AllowHexSpecifier, [Globalization.CultureInfo]::InvariantCulture, [ref]$titleId) }
    }
    $folder = $titleId.ToString('X8')
    $profile = Get-EngineProfile
    $nativeHome = Resolve-EnginePath $profile.Home
    $override = if ($env:DARNER_DATA_DIR_PICKED -ne '1' -and $env:DARNER_DATA_DIR) { $env:DARNER_DATA_DIR.Trim().Trim('"').Trim() }
    $data = if ($override) { Resolve-EnginePath $override } else { Join-Path $nativeHome 'data' }
    $titleFolder = Join-Path $data $folder
    $pendingHome = Resolve-EnginePath $profile.PendingHome
    $files = @{}
    foreach ($name in 'settings.ini', 'menu_style.ini') {
        $write = Join-Path $titleFolder $name
        $read = $write
        if ($pendingHome -and !$override -and ![IO.File]::Exists($write)) {
            $read = Join-Path $pendingHome "data\$folder\$name"
        }
        $files[$name] = @{ Read = $read; Write = $write }
    }

    $engineDir = Split-Path -Parent (Resolve-Engine $engineBox.Text.Trim())
    $controls = Join-Path $nativeHome 'controls.ini'
    $preferredControls = Resolve-EnginePath $env:DARNER_CONTROLS_INI
    $candidates = @($preferredControls, $controls)
    if ($pendingHome -and ![IO.File]::Exists($controls)) {
        $oldControls = Join-Path $pendingHome 'controls.ini'
        if ([IO.File]::Exists($oldControls)) { $candidates += $oldControls }
    }
    $candidates += (Join-Path $engineDir 'controls.ini'), (Join-Path $titleFolder 'controls.ini')
    $read = $candidates | Where-Object { $_ -and [IO.File]::Exists($_) } | Select-Object -First 1
    $write = if ($oldControls -and $read -eq $oldControls) { $controls }
        elseif ($read) { $read } elseif ($preferredControls) { $preferredControls } else { $controls }
    $files['controls.ini'] = @{ Read = $read; Write = $write }
    return $files
}

# F1's settings.ini strips inline comments. Its menu_style.ini uses the entire value.
function Get-NativeIniEntries([string[]]$Lines, [string]$FileName) {
    for ($line = 0; $line -lt $Lines.Count; $line++) {
        if ($Lines[$line] -cnotmatch '^\s*([a-z][a-z0-9_]*)\s*=\s*(.*)$') { continue }
        $key = $Matches[1]
        $value = $Matches[2]
        $comment = ''
        if ($FileName -ne 'menu_style.ini' -and $value -match '^(.*?)([;#].*)$') {
            $value = $Matches[1]
            $comment = $Matches[2]
        }
        @{ Key = $key; Value = $value.Trim(); Line = $line; Comment = $comment }
    }
}

function Read-NativeIni([string]$Path) {
    if ($Path -and [IO.File]::Exists($Path)) { [IO.File]::ReadAllLines($Path) }
}

function Update-NativeIni($Paths, [string]$Name, $Changes) {
    $read = if ([IO.File]::Exists($Paths.Write)) { $Paths.Write } else { $Paths.Read }
    $lines = @(Read-NativeIni $read)
    $entries = @(Get-NativeIniEntries $lines $Name)
    $latest = @{}
    foreach ($entry in $entries) { $latest[$entry.Key] = $entry }
    $newLines = [Collections.Generic.List[string]]::new()
    $removed = [Collections.Generic.HashSet[int]]::new()
    foreach ($key in $Changes.Keys) {
        $value = $Changes[$key]
        if ($latest.ContainsKey($key)) {
            if ($value) {
                $entry = $latest[$key]
                $lines[$entry.Line] = "$key = $value" + $(if ($entry.Comment) { " $($entry.Comment)" })
            } else {
                foreach ($entry in $entries) {
                    if ($entry.Key -ne $key) { continue }
                    if ($entry.Comment) { $lines[$entry.Line] = $entry.Comment }
                    else { [void]$removed.Add($entry.Line) }
                }
            }
        } elseif ($value) { $newLines.Add("$key = $value") }
    }
    $lines = @(for ($line = 0; $line -lt $lines.Count; $line++) { if (!$removed.Contains($line)) { $lines[$line] } })
    if ($newLines.Count -and $Name -eq 'settings.ini') {
        $section = [Array]::IndexOf($lines, '[picture]')
        if ($section -ge 0) {
            $insertAt = $section + 1
            $lines = @($lines | Select-Object -First $insertAt) + $newLines.ToArray() + @($lines | Select-Object -Skip $insertAt)
        } else { $lines += @('', '[picture]') + $newLines.ToArray() }
    } else { $lines += $newLines.ToArray() }
    Write-SettingsFile $Paths.Write (($lines -join "`r`n") + "`r`n")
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
        if (!$process.WaitForExit($Timeout)) { throw $(Get-LauncherText '等待内核命令超时。' 'The engine command timed out.') }
        return @{ Code = $process.ExitCode; Text = ($stdout.GetAwaiter().GetResult() + $stderr.GetAwaiter().GetResult()).Trim() }
    } finally { $process.Dispose() }
}

$form = [Windows.Forms.Form]::new()
$form.Text = $(Get-LauncherText 'Darner 启动器 v1.6.0' 'Darner Launcher v1.6.0')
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
$heading = Add-Label $shell 'Darner Launcher' 0 $row
$heading.Font = [Drawing.Font]::new('Segoe UI Semibold', 19)
$shell.RowCount++
[void]$shell.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))
$tabs = [Windows.Forms.TabControl]::new()
$tabs.Dock = 'Fill'
$shell.Controls.Add($tabs, 0, 1)
$playTab = Add-Tab $tabs $(Get-LauncherText '启动与画面' 'Launch and graphics')
$guideTab = Add-Tab $tabs $(Get-LauncherText '按键指南' 'Controls guide')
$toolsTab = Add-Tab $tabs $(Get-LauncherText '官方工具' 'Engine tools')
$darnerTab = Add-Tab $tabs $(Get-LauncherText 'Darner 设置' 'Darner settings')

$row = Add-Row $shell 32
$status = Add-Label $shell $(Get-LauncherText '选择内核 EXE 和游戏路径后即可启动。' 'Select the engine executable and game path to get started.') 0 $row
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
$engineBrowse = New-Button $(Get-LauncherText '选择内核…' 'Browse…')
$engineBox = Add-Field $play $(Get-LauncherText '内核 EXE' 'Engine EXE') $(Get-LauncherText '支持 darner.exe、带版本号的测试版 EXE 和旧版 victory.exe。' 'Supports darner.exe, versioned Darner test builds and classic victory.exe.') $engineBrowse
$gameBrowse = New-Button $(Get-LauncherText '选择游戏…' 'Browse game…')
$gameBox = Add-Field $play $(Get-LauncherText '游戏路径' 'Game path') $(Get-LauncherText '可以填游戏文件夹，或选择里面的 game_scarlett_master.exe。' 'Select the game folder or game_scarlett_master.exe inside it.') $gameBrowse

$nativeInfoRow = Add-Row $play 0
$nativeInfo = Add-HelpLabel $play $(Get-LauncherText '设置与游戏 F1 共用。「跟随内核」使用默认值，修改后可保存或直接启动。' 'Shares settings with F1. Use Engine default to let Darner choose, or save and launch with your selections.') 0 $nativeInfoRow 4
$nativeInfo.Visible = $false
$nativeGraphicsRow = Add-Row $play 0
$nativeGraphics = [Windows.Forms.TableLayoutPanel]::new()
$nativeGraphics.ColumnCount = 4
$nativeGraphics.Dock = 'Top'
$nativeGraphics.AutoSize = $true
$nativeGraphics.AutoSizeMode = 'GrowAndShrink'
$nativeGraphics.Margin = [Windows.Forms.Padding]::new(0)
$play.Controls.Add($nativeGraphics, 0, $nativeGraphicsRow)
$play.SetColumnSpan($nativeGraphics, 4)
$nativeGraphics.Visible = $false
$graphicsStartRow = $play.RowCount
$console = Add-Choice $play $(Get-LauncherText '主机模式' 'Console mode') ([ordered]@{
    'series-s' = @($(Get-LauncherText 'Series S（较轻）' 'Series S (lighter)'), $(Get-LauncherText '默认输出 1080p，提供较低的内部渲染档位。显卡余量有限时可先从这档起步。' 'Defaults to 1080p output and offers lower internal resolutions for GPUs with less headroom.'))
    'series-x' = @($(Get-LauncherText 'Series X（较重）' 'Series X (heavier)'), $(Get-LauncherText '使用较高的输出分辨率，适合优先追求画质且显卡还有余量时。' 'Higher output resolutions for GPUs with available headroom.'))
})
$pictureS = Add-Choice $play $(Get-LauncherText 'Series S 渲染' 'Series S rendering') ([ordered]@{
    '720' = @($(Get-LauncherText '720p 渲染' '720p rendering'), $(Get-LauncherText '画质和负载的起点。可用游戏自带放大，或通过 DLSS Quality 放大。' 'A starting point for quality and performance. Use native scaling or DLSS Quality.'))
    '1080' = @($(Get-LauncherText '1080p 原生渲染（DLAA）' 'Native 1080p (DLAA)'), $(Get-LauncherText '原生 1080p 加抗锯齿，细节更清晰、更吃显卡。需安装 DLSS 文件。' 'Native 1080p with anti-aliasing. Requires DLSS files and more GPU time.'))
    '626' = @($(Get-LauncherText '626p 渲染' '626p rendering'), $(Get-LauncherText '用 DLSS Balanced 放大，较 720p 省显卡，细节会变软。需要 DLSS 文件。' 'DLSS Balanced uses less GPU time than 720p with slightly softer detail. Requires DLSS files.'))
    '540' = @($(Get-LauncherText '540p 渲染' '540p rendering'), $(Get-LauncherText '用 DLSS Performance 放大，减轻显卡负载，远景细节损失较 626p 明显。' 'DLSS Performance reduces GPU load and softens distant detail.'))
    '360' = @($(Get-LauncherText '360p 渲染' '360p rendering'), $(Get-LauncherText '用 DLSS Ultra Performance 放大。远景细节更少，人物手臂可能闪烁。' 'DLSS Ultra Performance has softer distant detail and may cause character arms to flicker.'))
}) $(Get-LauncherText '主机模式选 Series S 时生效。' 'Applies in Series S mode.')
$pictureX = Add-Choice $play $(Get-LauncherText 'Series X 画面' 'Series X graphics') ([ordered]@{
    '1440' = @($(Get-LauncherText '2560 × 1440 输出' '2560 × 1440 output'), $(Get-LauncherText '输出 1440p。开启 DLSS 后，由所选 DLSS 档位决定内部渲染分辨率。' 'Outputs at 1440p. With DLSS enabled, its mode sets the internal resolution.'))
    '1080to1440' = @($(Get-LauncherText '1080p 渲染 → 1440p 输出' '1080p rendering → 1440p output'), $(Get-LauncherText '关闭 DLSS 时，从 1080p 渲染再放大到 1440p。开启 DLSS 后，由 DLSS 决定渲染分辨率。' 'Without DLSS, renders at 1080p and scales to 1440p. DLSS sets its own render size.'))
    '4k' = @($(Get-LauncherText '3840 × 2160 输出' '3840 × 2160 output'), $(Get-LauncherText '输出 4K，显卡和显存压力最高。开 DLSS 可以降低内部渲染负载。' '4K output uses the most GPU time and memory. DLSS can reduce internal rendering load.'))
    '1080' = @($(Get-LauncherText '1920 × 1080 输出' '1920 × 1080 output'), $(Get-LauncherText '合并测试版支持的较低输出分辨率。' 'A lower output resolution available in the merge test build.'))
    '720' = @($(Get-LauncherText '1280 × 720 输出' '1280 × 720 output'), $(Get-LauncherText '合并测试版支持的最低内置输出分辨率。' 'The lowest built-in output resolution in the merge test build.'))
}) $(Get-LauncherText '主机模式选 Series X 时生效。这一组提供 1440p 或 4K 输出。' 'Applies in Series X mode. Available output sizes depend on the engine.')
$dlss = Add-Choice $play 'DLSS' ([ordered]@{
    quality = @($(Get-LauncherText 'Quality（质量）' 'Quality'), $(Get-LauncherText '保留较多细节，同时降低渲染负载。Series S 对应 720p 内部渲染。' 'Reduces rendering load with more detail. At 1080p output, Series S renders at 720p.'))
    balanced = @($(Get-LauncherText 'Balanced（平衡）' 'Balanced'), $(Get-LauncherText '在清晰度和渲染负载之间折中。Series S 对应 626p。' 'Balances detail and GPU load. At 1080p output, Series S renders at about 626p.'))
    performance = @($(Get-LauncherText 'Performance（性能）' 'Performance'), $(Get-LauncherText '进一步降低渲染负载，画面更软。Series S 对应 540p。' 'Reduces GPU load with softer detail. At 1080p output, Series S renders at 540p.'))
    ultraperformance = @($(Get-LauncherText 'Ultra Performance（超高性能）' 'Ultra Performance'), $(Get-LauncherText '在低内部分辨率下重建画面。Series S 对应 360p。' 'Reconstructs from a much lower resolution. At 1080p output, Series S renders at 360p.'))
    dlaa = @($(Get-LauncherText 'DLAA（原生抗锯齿）' 'DLAA (native anti-aliasing)'), $(Get-LauncherText '按输出尺寸渲染，再做抗锯齿。29.01 起用于 Series X。' 'Renders at output resolution and applies anti-aliasing. Available in Series X from 29.01.'))
    off = @($(Get-LauncherText '关闭' 'Off'), $(Get-LauncherText '使用游戏自带的画面处理。Series S 回到 720p 渲染，启动器同时关闭帧生成。' 'Uses the game''s own processing. Series S returns to 720p rendering and the launcher disables frame generation.'))
})
$model = Add-Choice $play $(Get-LauncherText 'DLSS 模型' 'DLSS model') ([ordered]@{
    '' = @($(Get-LauncherText '官方默认' 'Engine default'), $(Get-LauncherText '由已安装的 NVIDIA DLSS 按画质档位选择模型。没有特定画面问题时可先用这项。' 'Uses the installed DLSS model for the chosen mode. Start here unless diagnosing an image issue.'))
    auto = @($(Get-LauncherText '自动（按画质档）' 'Auto by quality mode'), $(Get-LauncherText '内核按档位挑选模型：性能用 M，超高性能用 L，其他档用 K。' 'The engine selects M for Performance, L for Ultra Performance and K for the other modes.'))
    k = @('K', $(Get-LauncherText 'NVIDIA 用于 DLAA、质量和平衡档的标准模型，偏向画面稳定和细节。' 'NVIDIA''s standard DLAA, Quality and Balanced model prioritizes stable detail.'))
    j = @('J', $(Get-LauncherText '画面有拖影时可以和 K 对照。J 有时减轻拖影，但细节闪烁可能增加。' 'Compare with K when troubleshooting ghosting. J may reduce trailing at the cost of more flicker.'))
    m = @('M', $(Get-LauncherText 'NVIDIA 为性能档使用的模型，适合在低渲染分辨率下对比细节和速度。' 'NVIDIA''s Performance model. Compare detail and speed at low internal resolution.'))
    l = @('L', $(Get-LauncherText '面向更低输入分辨率的重建模型，可改善细节稳定性，额外占用显卡时间。' 'Reconstructs from lower input resolutions at additional GPU cost.'))
}) $(Get-LauncherText 'DLSS 开启时才使用模型。实际效果也取决于安装的 DLSS 版本。' 'Applies when DLSS is on. Results depend on the installed DLSS version.')
$generation = Add-Choice $play $(Get-LauncherText '帧生成' 'Frame generation') ([ordered]@{
    '0' = @($(Get-LauncherText '关闭' 'Off'), $(Get-LauncherText '只显示实际渲染的帧。适合排查过场卡顿、画面缺失或输入延迟。' 'Shows rendered frames only. Use it to diagnose stutter, missing visuals or input latency.'))
    '2' = @('2×', $(Get-LauncherText '每个渲染帧之间插入 1 帧，改善显示流畅度。操作响应仍取决于实际渲染速度。' 'Adds one frame between rendered frames. Input response still depends on the render rate.'))
    '3' = @('3×', $(Get-LauncherText '每个渲染帧之间插入 2 帧。需要 RTX 50 系列的 DLSS 多帧生成。' 'Adds two frames per rendered frame. Requires RTX 50 series DLSS Multi Frame Generation.'))
    '4' = @('4×', $(Get-LauncherText '每个渲染帧之间插入 3 帧。需要 RTX 50 系列，建议在原始帧率稳定时尝试。' 'Adds three frames per rendered frame. Requires RTX 50 series and works best with steady base FPS.'))
    '5' = @('5×', $(Get-LauncherText '每个渲染帧之间插入 4 帧。需要 RTX 50 系列，快速运动时更容易看到插帧瑕疵。' 'Adds four frames per rendered frame. Requires RTX 50 series. Fast motion can expose artefacts.'))
    '6' = @('6×', $(Get-LauncherText '每个渲染帧之间插入 5 帧。需要 RTX 50 系列，画面流畅度更依赖插帧质量。' 'Adds five frames per rendered frame. Requires RTX 50 series and depends heavily on interpolated frames.'))
}) $(Get-LauncherText '开启 DLSS 后才能在这个启动器里选择帧生成。' 'Enable DLSS to select frame generation in this launcher.')
$generationType = Add-Choice $play $(Get-LauncherText '帧生成类型' 'Frame generation type') ([ordered]@{
    auto = @($(Get-LauncherText '自动' 'Auto'), $(Get-LauncherText '优先使用显卡支持的 NVIDIA DLSS 帧生成，否则尝试 AMD FSR 3。' 'Uses NVIDIA DLSS Frame Generation when supported and tries AMD FSR 3 otherwise.'))
    dlss = @('NVIDIA DLSS', $(Get-LauncherText '使用 NVIDIA 帧生成。RTX 40 支持 2×，RTX 50 可选更高倍率。' 'Uses NVIDIA Frame Generation. RTX 40 supports 2× and RTX 50 supports higher factors.'))
    fsr = @('AMD FSR 3（2×）', $(Get-LauncherText '使用 AMD 插帧，最高 2×。需要 FSR 3 文件和 DLSS 超分。' 'Uses AMD 2× frame generation. Requires FSR 3 files and DLSS upscaling on classic builds.'))
    fsr4 = @($(Get-LauncherText 'AMD FSR 4（实验）' 'AMD FSR 4 (experimental)'), $(Get-LauncherText '使用内核的实验性 PC FSR 路径。插帧最高 2×，适合单独测试。' 'Uses the experimental PC FSR path. Frame generation is capped at 2×.'))
}) $(Get-LauncherText '开启 DLSS 后才能选择帧生成类型。类型只在帧生成开启时生效。' 'Enable DLSS to choose a frame generator. Applies while frame generation is enabled.')
$fps = Add-Choice $play $(Get-LauncherText '渲染帧率上限' 'Rendered FPS limit') ([ordered]@{
    '1000' = @($(Get-LauncherText '不限制' 'Unlimited'), $(Get-LauncherText '让内核以当前能达到的速度渲染，适合观察实际性能。' 'Lets the engine render at the available speed. Useful for checking raw performance.'))
    '120' = @('120 FPS', $(Get-LauncherText '给渲染节奏设定 120 FPS 上限。有余量时适合高刷新率屏幕。' 'Caps rendering at 120 FPS when the GPU has enough headroom.'))
    '60' = @('60 FPS', $(Get-LauncherText '给渲染节奏设定 60 FPS 上限。实际帧率由场景和硬件决定。' 'Caps rendering at 60 FPS. Actual FPS depends on the scene and hardware.'))
    '30' = @($(Get-LauncherText '30 FPS（游戏默认节奏）' '30 FPS (game default)'), $(Get-LauncherText '沿用游戏的 30 FPS 渲染节奏。能稳定超过 30 时，可用来压低帧率波动。' 'Uses the game''s 30 FPS pacing. A steady cap can reduce fluctuations with headroom.'))
})
$promptStyle = Add-Choice $play $(Get-LauncherText '按键图标' 'Button icons') ([ordered]@{
    auto = @($(Get-LauncherText '自动' 'Auto'), $(Get-LauncherText '按内核规则显示按键图标。新版 Darner 可在启动时识别已连接的 PlayStation 手柄。' 'The engine chooses the icons. New Darner builds detect a connected PlayStation controller at launch.'))
    gamepad = @('Xbox（A B X Y）', $(Get-LauncherText '使用游戏原有的 Xbox 按键图标。' 'Uses the game''s original Xbox icons.'))
    playstation = @('PlayStation（× ○ □ △）', $(Get-LauncherText '显示 PlayStation 按键图标。Darner 会同时切到手柄输入。' 'Shows PlayStation button icons and selects controller input in Darner.'))
    keys = @($(Get-LauncherText '键盘图标' 'Keyboard icons'), $(Get-LauncherText '显示内核内置键盘映射的操作提示。' 'Shows the engine''s keyboard prompts.'))
}) $(Get-LauncherText '所选内核会按输入设置显示图标。PlayStation 图标需选择支持它的内核。' 'Icon options depend on the selected engine and input mode.')
$rayTracing = Add-Choice $play $(Get-LauncherText '光线追踪' 'Ray tracing') ([ordered]@{
    off = @($(Get-LauncherText '关闭' 'Off'), $(Get-LauncherText '关闭光追光照和反射。' 'Disables ray-traced light and reflections.'))
    software = @($(Get-LauncherText '软件光追' 'Software ray tracing'), $(Get-LauncherText '在着色器里计算光追，开销随场景和显卡变化。' 'Runs ray tracing in shaders. Its cost depends on the scene and GPU.'))
    hardware = @($(Get-LauncherText '硬件光追' 'Hardware ray tracing'), $(Get-LauncherText '支持时使用显卡的光追单元计算。' 'Uses the GPU''s ray tracing units when supported.'))
})

$flagDescriptions = [ordered]@{
    $(Get-LauncherText '鼠标和键盘' 'Mouse and keyboard') = $(Get-LauncherText '鼠标控制视角，关闭后可使用手柄。' 'Use the mouse to look around. Turn this off to use a controller.')
    $(Get-LauncherText '无边框全屏' 'Borderless fullscreen') = $(Get-LauncherText '填满屏幕，切换窗口更方便。' 'Fills the screen and makes window switching easier.')
    $(Get-LauncherText '车辆视角回正' 'Vehicle camera centering') = $(Get-LauncherText '驾驶时自动把镜头转回车后。' 'Automatically returns the camera behind your vehicle.')
    $(Get-LauncherText '帧率瓶颈面板' 'FPS bottleneck overlay') = $(Get-LauncherText '进游戏显示瓶颈提示，按 F2 可切换。' 'Shows bottlenecks in the game. Press F2 to toggle.')
    $(Get-LauncherText '顶部 FPS' 'Top FPS display') = $(Get-LauncherText '在游戏画面顶部显示帧率。' 'Shows FPS at the top of the game window.')
    $(Get-LauncherText '统计面板' 'Statistics overlay') = $(Get-LauncherText '进游戏就显示帧时间、GPU、显存等数据。' 'Shows frame time, GPU and video-memory statistics.')
}
$checkHeight = 22
$descriptionHeight = 23
$flagRows = [Math]::Ceiling($flagDescriptions.Count / 2)
$row = Add-Row $play (($checkHeight + $descriptionHeight) * $flagRows + 6)
[void](Add-Label $play $(Get-LauncherText '显示与渲染' 'Display and rendering') 0 $row)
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
$mouseKeyboard = $flagControls[$(Get-LauncherText '鼠标和键盘' 'Mouse and keyboard')]
$vehicleCenter = $flagControls[$(Get-LauncherText '车辆视角回正' 'Vehicle camera centering')]
$advisor = $flagControls[$(Get-LauncherText '帧率瓶颈面板' 'FPS bottleneck overlay')]
$fullscreen = $flagControls[$(Get-LauncherText '无边框全屏' 'Borderless fullscreen')]
$fpsLine = $flagControls[$(Get-LauncherText '顶部 FPS' 'Top FPS display')]
$panel = $flagControls[$(Get-LauncherText '统计面板' 'Statistics overlay')]
$graphicsRows = @($graphicsStartRow..($play.RowCount - 1) | ForEach-Object { $play.RowStyles[$_].Height })

$actions = [Windows.Forms.FlowLayoutPanel]::new()
$actions.Dock = 'Fill'
$launch = New-Button $(Get-LauncherText '启动游戏' 'Launch game') 134
$launch.BackColor = [Drawing.Color]::FromArgb(14, 85, 108)
$launch.ForeColor = [Drawing.Color]::White
$launch.FlatStyle = 'Flat'
$reloadButton = New-Button $(Get-LauncherText '读取 F1 设置' 'Read F1 settings') 130
$saveSettingsButton = New-Button $(Get-LauncherText '保存设置' 'Save settings') 130
$saveSettingsButton.Visible = $false
$releases = New-Button $(Get-LauncherText 'Darner 发布页' 'Darner releases') 148
$actions.Controls.AddRange(@($launch, $saveSettingsButton, $reloadButton, $releases))
$playPage.Controls.Add($actions, 0, 1)
$languageButton = New-Button $(Get-LauncherText 'English' '简体中文') 95
$actions.Controls.Add($languageButton)
$languageButton.Add_Click({
    try {
        $target = if ($script:useEnglish) { 'zh-CN' } else { 'en-US' }
        Write-SettingsFile $languagePath $target
        [void][Windows.Forms.MessageBox]::Show($form, $(Get-LauncherText '重新打开启动器后将使用英文。' 'Reopen the launcher to switch to Simplified Chinese.'), 'Darner Launcher', 'OK', 'Information')
    } catch { Show-Error $_ }
})
$form.AcceptButton = $launch
$actionHelp = [Windows.Forms.ToolTip]::new()
$actionHelp.SetToolTip($launch, $(Get-LauncherText '保存当前配置，并使用所选官方内核启动游戏。' 'Saves the current setup and launches the game with the selected engine.'))
$actionHelp.SetToolTip($reloadButton, $(Get-LauncherText '把游戏里通过 F1 保存的设置载入启动器。' 'Loads settings saved from the game''s F1 menu into the launcher.'))
$actionHelp.SetToolTip($releases, $(Get-LauncherText '打开 Darner 的上游发布页。' 'Open the upstream Darner release page.'))
$form.Add_Disposed({ $actionHelp.Dispose() })

$inputTabs = [Windows.Forms.TabControl]::new()
$inputTabs.Dock = 'Fill'
$guideTab.Controls.Add($inputTabs)
$mouseTab = Add-Tab $inputTabs $(Get-LauncherText '鼠标和键盘' 'Mouse and keyboard')
$padTab = Add-Tab $inputTabs $(Get-LauncherText '手柄与旧键盘映射' 'Controller and legacy keys')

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
    $(Get-LauncherText '鼠标 / W A S D' 'Mouse / W A S D')=$(Get-LauncherText '控制视角 / 移动' 'Look / Move')
    $(Get-LauncherText '鼠标左键 / 右键' 'Left click / Right click')=$(Get-LauncherText '开火 / 瞄准。驾驶时为油门 / 刹车。' 'Fire / Aim. Accelerate / Brake when driving.')
    'F / Space'=$(Get-LauncherText '上下车（Y） / X' 'Enter or exit vehicle (Y) / X')
    $(Get-LauncherText 'Shift 或 Enter / R 或 Backspace' 'Shift or Enter / R or Backspace')=$(Get-LauncherText '确认（A） / 返回（B）' 'Confirm (A) / Back (B)')
    'Tab / Q'='LB / RB'
    $(Get-LauncherText 'Ctrl / 鼠标中键' 'Ctrl / Middle mouse button')=$(Get-LauncherText '左摇杆按下 / 右摇杆按下' 'Left stick click / Right stick click')
    $(Get-LauncherText 'Esc / V / 方向键' 'Esc / V / Arrow keys')=$(Get-LauncherText '菜单 / 查看 / 十字键' 'Menu / View / D-pad')
    'F1'=$(Get-LauncherText '打开设置并释放鼠标，关闭菜单后恢复视角控制。' 'Opens settings and releases the mouse. Close the menu to capture it again.')
    'F2 / F3'=$(Get-LauncherText '新版帧率瓶颈提示 / 统计面板' 'FPS bottleneck overlay / Statistics overlay (supported builds)')
}
Add-InputGuide $mouseTab $(Get-LauncherText '先在启动页勾选「鼠标和键盘」，再启动游戏。这是上游的默认键位。' 'Enable Mouse and keyboard on the launch tab before starting. These are the upstream defaults.') $mouseControls $(Get-LauncherText '游戏内按 F1，选择 KEY BINDINGS。按 Enter 后输入新按键，Esc 取消。鼠标灵敏度用左右键调整，改动即时生效。' 'In F1, open KEY BINDINGS. Press Enter and then a new key, or Esc to cancel. Use Left and Right to change sensitivity.')

$padControls = [ordered]@{
    'W A S D / I J K L'=$(Get-LauncherText '左摇杆 / 右摇杆' 'Left stick / Right stick'); $(Get-LauncherText '方向键' 'Arrow keys')=$(Get-LauncherText '十字键' 'D-pad');
    'Enter / Backspace'='A / B'; 'X / Y'='X / Y'; 'Q / E'='LB / RB'; 'Z / C'='LT / RT';
    'F / H'=$(Get-LauncherText '左摇杆按下 / 右摇杆按下' 'Left stick click / Right stick click'); 'Esc / Tab'='Menu / View';
    'F1 / F2 / F3'=$(Get-LauncherText '官方设置 / 新版帧率瓶颈提示 / 统计面板' 'Engine settings / FPS bottleneck overlay / Statistics overlay');
}
Add-InputGuide $padTab $(Get-LauncherText '切回手柄时关闭键鼠模式。在启动页的「按键图标」选择 Xbox 或 PlayStation，选项由所选内核决定。' 'Turn off Mouse and keyboard to use a controller. Select an icon style on the launch tab if your engine supports it.') $padControls $(Get-LauncherText 'PlayStation 对照为 A ↔ ×、B ↔ ○、X ↔ □、Y ↔ △。按住一类的动画提示可能沿用游戏原有图标。' 'PlayStation equivalents are A ↔ ×, B ↔ ○, X ↔ □ and Y ↔ △. Hold prompts may still use the original icons.')

$darnerSettings = New-Table $darnerTab 4
$darnerSettings.AutoScroll = $true
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 144))
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 34))
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 66))
[void]$darnerSettings.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 0))
$row = Add-Row $darnerSettings 44
$engineLabel = Add-Label $darnerSettings $(Get-LauncherText '请选择内核 EXE。' 'Select an engine executable.') 0 $row 4

$darnerChoices = @(
    @{ Key='CONTROLS'; Feature='Controls'; Label=$(Get-LauncherText '输入设备' 'Input device'); Options=[ordered]@{
        ''=@($(Get-LauncherText '自动' 'Auto'), $(Get-LauncherText '按 Darner 的规则识别键盘和手柄。' 'Let Darner detect the keyboard and controller.'))
        gamepad=@($(Get-LauncherText '手柄' 'Controller'), $(Get-LauncherText '优先使用手柄。画面提示可在启动页的「按键图标」调整。' 'Prioritizes controller input. Button icons can be changed on the launch tab.'))
        dualsense=@($(Get-LauncherText 'DualSense 原生' 'Native DualSense'), $(Get-LauncherText '使用 DualSense 的原生输入路径。支持 PS 图标的内核也会使用相应图标。' 'Uses native DualSense input. Supported engines also show PlayStation icons.'))
        keyboard=@($(Get-LauncherText '键盘' 'Keyboard'), $(Get-LauncherText '使用键盘输入和键盘提示。完整的鼠标控制还需在启动页开启「鼠标和键盘」。' 'Uses keyboard input and prompts. Enable mouse and keyboard on the launch tab for mouse look.'))
    }},
    @{ Key='REFLEX'; Feature='Reflex'; Label='NVIDIA Reflex'; Options=[ordered]@{
        ''=@($(Get-LauncherText '跟随内核' 'Engine default'), $(Get-LauncherText '沿用当前内核的默认低延迟设置。' 'Uses the engine''s default low-latency setting.'))
        off=@($(Get-LauncherText '关闭' 'Off'), $(Get-LauncherText '使用内核普通的帧调度。' 'Uses the engine''s normal frame scheduling.'))
        on=@($(Get-LauncherText '开启' 'On'), $(Get-LauncherText '缩短 NVIDIA 渲染队列以降低操作延迟。' 'Reduces input latency by shortening the NVIDIA render queue.'))
        boost=@($(Get-LauncherText '开启 + Boost' 'On + Boost'), $(Get-LauncherText '降低操作延迟，同时尽量维持较高 GPU 频率，可能增加功耗。' 'Reduces latency and tries to sustain GPU clocks. May increase power use.'))
    }},
    @{ Key='ASPECT'; Feature='Aspect'; Label=$(Get-LauncherText '画面宽高比' 'Aspect ratio'); Options=[ordered]@{
        auto=@($(Get-LauncherText '自动' 'Auto'), $(Get-LauncherText '按内核默认的宽高比输出。' 'Uses the engine''s default aspect ratio.'))
        '16:9'=@('16:9', $(Get-LauncherText '用于 Series X 1440p 输出。' 'Applies to Series X at 1440p output.'))
        '16:10'=@('16:10', $(Get-LauncherText '用于 Series X 1440p 输出。' 'Applies to Series X at 1440p output.'))
        '21:9'=@('21:9', $(Get-LauncherText '用于 Series X 1440p 的超宽输出。' 'Ultrawide output for Series X at 1440p.'))
        '32:9'=@('32:9', $(Get-LauncherText '用于支持的 Series X 1440p 超宽输出。' 'Super-ultrawide output for supported Series X 1440p configurations.'))
        '4:3'=@('4:3', $(Get-LauncherText '用于 Series X 1440p 输出。' 'Applies to Series X at 1440p output.'))
    }},
    @{ Key='DS_TRIGGERS'; Feature='DualSenseTriggers'; Label=$(Get-LauncherText 'DualSense 自适应扳机' 'DualSense adaptive triggers'); Options=[ordered]@{
        ''=@($(Get-LauncherText '关闭' 'Off'), $(Get-LauncherText '使用手柄的普通扳机反馈。' 'Uses ordinary trigger feedback.'))
        '1'=@($(Get-LauncherText '开启' 'On'), $(Get-LauncherText '在支持的原生 DualSense 输入路径上启用自适应扳机。' 'Enables adaptive triggers with supported native DualSense input.'))
    }},
    @{ Key='MENU_S_OUT'; Feature='SeriesSOutput'; Label=$(Get-LauncherText 'Series S 输出' 'Series S output'); Options=[ordered]@{
        ''=@('1920 × 1080', $(Get-LauncherText '使用 Series S 默认输出。' 'Uses the Series S default output.'))
        '1440'=@('2560 × 1440', $(Get-LauncherText '需要开启 DLSS，输出更清晰，同时增加显卡和显存开销。' 'Requires DLSS. Improves clarity at greater GPU and video-memory cost.'))
        '4k'=@('3840 × 2160', $(Get-LauncherText '需要开启 DLSS。上游提示低于 10 GB 显存时可能出现卡顿或崩溃。' 'Requires DLSS. Upstream warns about stutter or crashes below 10 GB VRAM.'))
    }},
    @{ Key='TEXTURE_QUALITY'; Feature='Textures'; Label=$(Get-LauncherText '贴图质量' 'Texture quality'); Options=[ordered]@{
        ''=@($(Get-LauncherText '完整（默认）' 'Full (default)'), $(Get-LauncherText '保留原始贴图细节，显存开销最高。' 'Keeps all texture detail and uses the most video memory.'))
        high=@($(Get-LauncherText '高' 'High'), $(Get-LauncherText '为部分大贴图减少最高细节层级，节省显存。' 'Drops some top texture mip levels to save video memory.'))
        medium=@($(Get-LauncherText '中' 'Medium'), $(Get-LauncherText '进一步减少大贴图的显存开销。' 'Reduces video-memory use further.'))
        half=@($(Get-LauncherText '半尺寸' 'Half resolution'), $(Get-LauncherText '降低贴图尺寸，比中档更省显存。' 'Uses smaller textures and less video memory than Medium.'))
        low=@($(Get-LauncherText '低（四分之一尺寸）' 'Low (quarter resolution)'), $(Get-LauncherText '优先降低显存开销，贴图会更模糊。' 'Prioritizes lower video-memory use with softer textures.'))
    }},
    @{ Key='HDR'; Feature='Hdr'; Label=$(Get-LauncherText 'HDR10 输出' 'HDR10 output'); Options=[ordered]@{
        ''=@($(Get-LauncherText '关闭' 'Off'), $(Get-LauncherText '使用 SDR 输出。' 'Uses SDR output.'))
        '1'=@($(Get-LauncherText '开启' 'On'), $(Get-LauncherText '先为游戏显示器开启 Windows HDR，再启动游戏。' 'Enable Windows HDR for the game display before launching.'))
    }},
    @{ Key='SHARPENER'; Feature='Sharpener'; Label=$(Get-LauncherText '锐化算法' 'Sharpening algorithm'); Options=[ordered]@{
        ''=@('NVIDIA NIS', $(Get-LauncherText '使用 NIS 锐化 DLSS 画面。锐化强度为零时关闭。' 'Sharpens the DLSS output with NIS. An amount of zero disables sharpening.'))
        cas=@('AMD CAS', $(Get-LauncherText '在支持的画面路径使用 CAS 锐化，其余路径由内核使用 NIS。' 'Uses CAS where supported and NIS on the remaining paths.'))
    }},
    @{ Key='SHARPEN'; Feature='Sharpener'; Label=$(Get-LauncherText '锐化强度' 'Sharpening strength'); Options=[ordered]@{
        '0'=@($(Get-LauncherText '关闭' 'Off'), $(Get-LauncherText '保留 DLSS 输出的清晰度。' 'Keeps the original DLSS output sharpness.'))
    }},
    @{ Key='BINDINGS_ONLY'; Feature='BindingsOnly'; Label=$(Get-LauncherText '键位配置方式' 'Keyboard binding mode'); Options=[ordered]@{
        ''=@($(Get-LauncherText '补充默认键位' 'Extend default bindings'), $(Get-LauncherText '保留内置映射，bindings.ini 可补充或修改键位。' 'Keep the built-in mappings and add or override keys with bindings.ini.'))
        '1'=@($(Get-LauncherText '仅使用 bindings.ini' 'Use bindings.ini only'), $(Get-LauncherText '键鼠模式下由 bindings.ini 决定键位，省略内置的额外映射。' 'Uses bindings.ini for mouse and keyboard without additional built-in bindings.'))
    }},
    @{ Key='HUD_SIDE'; Feature='HudPosition'; Label=$(Get-LauncherText 'FPS 和统计位置' 'FPS and stats position'); Options=[ordered]@{
        left=@($(Get-LauncherText '左上角' 'Top left'), $(Get-LauncherText '将 FPS 和统计面板放在画面左上角。' 'Places FPS and statistics in the top left.'))
        right=@($(Get-LauncherText '右上角' 'Top right'), $(Get-LauncherText '将 FPS 和统计面板放在画面右上角。' 'Places FPS and statistics in the top right.'))
    }},
    @{ Key='PANEL_SEE'; Feature='PanelSee'; Label=$(Get-LauncherText '统计面板透明度' 'Statistics opacity'); Options=[ordered]@{
        ''=@($(Get-LauncherText '不透明' 'Opaque'), $(Get-LauncherText '统计面板使用实色背景。' 'Uses a solid background for the stats overlay.'))
        '25'=@('25%', $(Get-LauncherText '让少量背景透过统计面板。' 'Lets a little of the scene show through the overlay.'))
        '50'=@('50%', $(Get-LauncherText '让一半背景透过统计面板。' 'Lets about half of the scene show through.'))
        '75'=@('75%', $(Get-LauncherText '让更多背景透过统计面板。' 'Lets more of the scene show through the overlay.'))
    }}
)
foreach ($setting in $darnerChoices) {
    if ($setting.Key -eq 'SHARPEN') {
        foreach ($step in ((1..20 | ForEach-Object { $_ * 5 }) + (11..20 | ForEach-Object { $_ * 10 }))) {
            $amount = ($step / 100).ToString('0.##', [Globalization.CultureInfo]::InvariantCulture)
            $setting.Options[$amount] = @($amount, $(Get-LauncherText '强度越高，画面边缘越明显。高强度可能放大噪点和闪烁。' 'Higher amounts emphasize edges and may increase noise or flicker.'))
        }
    }
    $setting.Box = Add-Choice $darnerSettings $setting.Label $setting.Options $(Get-LauncherText '所选内核不支持这一项。' 'The selected engine does not support this setting.')
    $setting.Box.Tag.FeatureHelp = $setting.Box.Tag.DisabledHelp
}
$darnerSettings.RowCount++
[void]$darnerSettings.RowStyles.Add([Windows.Forms.RowStyle]::new('Percent', 100))

$nativeAdvanced = New-Table $darnerTab 4
$nativeAdvanced.Visible = $false
foreach ($table in $nativeGraphics, $nativeAdvanced) {
    [void]$table.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 154))
    [void]$table.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 36))
    [void]$table.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 64))
    [void]$table.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 0))
}
$nativeFields = [Collections.Generic.List[hashtable]]::new()
$nativeOnOff = [ordered]@{ '1' = (Get-LauncherText '开启' 'On'); '0' = (Get-LauncherText '关闭' 'Off') }

function Add-NativeChoice($Table, [string]$File, [string]$Key, [string]$Label, [string]$Help, $Items) {
    $options = [ordered]@{ '' = @((Get-LauncherText '跟随内核' 'Engine default'), $Help) }
    foreach ($value in $Items.get_Keys()) { $options[$value] = @($Items[$value], $Help) }
    $box = Add-Choice $Table $Label $options $(Get-LauncherText '先选择游戏路径。' 'Select the game path first.')
    $nativeFields.Add(@{ File = $File; Key = $Key; Box = $box })
}

$pictureFile = 'settings.ini'
$menuFile = 'menu_style.ini'
Add-NativeChoice $nativeGraphics $menuFile 'console' $(Get-LauncherText '主机模式' 'Console mode') $(Get-LauncherText 'Series S 通常更省显存。两个模式都可以选 1080p 输出。' 'Series S generally uses less video memory. Both modes can output at 1080p.') ([ordered]@{ 'series-s' = 'Series S'; 'series-x' = 'Series X' })
Add-NativeChoice $nativeGraphics $pictureFile 'resolution' $(Get-LauncherText '输出分辨率' 'Output resolution') $(Get-LauncherText '控制画面和窗口分辨率。超分质量单独决定内部渲染比例。' 'Sets the image and window size. Upscaling quality controls the internal render scale.') ([ordered]@{ '1920x1080' = '1920 × 1080'; '2560x1440' = '2560 × 1440'; '3840x2160' = '3840 × 2160'; '1280x720' = '1280 × 720'; '1664x936' = '1664 × 936'; '3440x1440' = '3440 × 1440'; '5120x1440' = '5120 × 1440' })
Add-NativeChoice $nativeGraphics $pictureFile 'upscaler' $(Get-LauncherText '超分类型' 'Upscaler') $(Get-LauncherText 'DLSS 和 FSR 运行库可在「官方工具」安装。DittoSR 使用自行安装的运行库。' 'Install DLSS or FSR from Engine tools. DittoSR uses a separately installed runtime.') ([ordered]@{ dlss = 'NVIDIA DLSS'; fsr = 'AMD FSR'; dittosr = 'DittoSR'; off = $(Get-LauncherText '游戏自带' 'Game upscaler') })
Add-NativeChoice $nativeGraphics $pictureFile 'upscaler_mode' $(Get-LauncherText '超分质量' 'Upscaling quality') $(Get-LauncherText '质量档保留更多细节。平衡与性能档降低内部渲染分辨率。' 'Quality keeps more detail. Balanced and Performance use a lower internal render scale.') ([ordered]@{ native = $(Get-LauncherText '原生（DLSS 为 DLAA）' 'Native (DLAA with DLSS)'); 'ultra quality' = $(Get-LauncherText '超级质量' 'Ultra Quality'); quality = $(Get-LauncherText '质量' 'Quality'); balanced = $(Get-LauncherText '平衡' 'Balanced'); performance = $(Get-LauncherText '性能' 'Performance'); 'ultra performance' = $(Get-LauncherText '超级性能' 'Ultra Performance') })
Add-NativeChoice $nativeGraphics $pictureFile 'frame_generator' $(Get-LauncherText '帧生成类型' 'Frame generator') $(Get-LauncherText '可独立选择超分与插帧类型。FSR 和 DittoSR 最高 2×。' 'The upscaler and frame generator are independent. FSR and DittoSR support up to 2×.') ([ordered]@{ dlss = 'NVIDIA DLSS'; fsr = 'AMD FSR'; mvfg = 'MVFG'; ditto = 'DittoSR' })
Add-NativeChoice $nativeGraphics $pictureFile 'frame_generation' $(Get-LauncherText '帧生成倍率' 'Frame generation factor') $(Get-LauncherText '需要启用超分。DLSS 与 MVFG 的实际倍率取决于显卡和画面状态。' 'Requires an upscaler. The effective DLSS or MVFG factor depends on hardware and display state.') ([ordered]@{ off = $(Get-LauncherText '关闭' 'Off'); '2x' = '2×'; '3x' = '3×'; '4x' = '4×'; '5x' = '5×'; '6x' = '6×' })
Add-NativeChoice $nativeGraphics $pictureFile 'frame_rate' $(Get-LauncherText '渲染帧率上限' 'Rendered FPS limit') $(Get-LauncherText '限制游戏渲染节奏。帧生成后的显示帧率可高于这个值。' 'Caps the game render rate. Display FPS with frame generation can exceed this value.') ([ordered]@{ '30' = '30 FPS'; '40' = '40 FPS'; '60' = '60 FPS'; '120' = '120 FPS'; '144' = '144 FPS'; '240' = '240 FPS'; unlimited = $(Get-LauncherText '不限制' 'Unlimited') })
Add-NativeChoice $nativeGraphics $menuFile 'ray_tracing' $(Get-LauncherText '光线追踪' 'Ray tracing') $(Get-LauncherText '软件光追由着色器计算，硬件光追使用显卡的光追单元。' 'Software ray tracing uses shaders. Hardware ray tracing uses GPU ray-tracing units.') ([ordered]@{ off = $(Get-LauncherText '关闭' 'Off'); software = $(Get-LauncherText '软件光追' 'Software'); hardware = $(Get-LauncherText '硬件光追' 'Hardware') })
Add-NativeChoice $nativeGraphics $menuFile 'controls' $(Get-LauncherText '输入设备' 'Input device') $(Get-LauncherText '选手柄或 DualSense 可让游戏优先使用手柄输入。' 'Select Controller or DualSense to use controller input.') ([ordered]@{ auto = $(Get-LauncherText '自动识别' 'Auto detect'); pad = $(Get-LauncherText '手柄' 'Controller'); dualsense = 'DualSense'; mnk = $(Get-LauncherText '鼠标和键盘' 'Mouse and keyboard') })
Add-NativeChoice $nativeGraphics $menuFile 'prompts' $(Get-LauncherText '按键图标' 'Button icons') $(Get-LauncherText '用手柄时可指定 Xbox 或 PlayStation 图标。' 'Choose Xbox or PlayStation icons when using a controller.') ([ordered]@{ auto = $(Get-LauncherText '自动识别' 'Auto detect'); xbox = 'Xbox（A B X Y）'; playstation = 'PlayStation（× ○ □ △）'; keys = $(Get-LauncherText '键盘图标' 'Keyboard icons') })

Add-NativeChoice $nativeAdvanced $pictureFile 'reflex' 'NVIDIA Reflex' $(Get-LauncherText '降低渲染队列延迟。Boost 可维持较高 GPU 频率。' 'Reduces render queue latency. Boost can sustain higher GPU clocks.') ([ordered]@{ off = $(Get-LauncherText '关闭' 'Off'); on = $(Get-LauncherText '开启' 'On'); boost = 'On + Boost' })
Add-NativeChoice $nativeAdvanced $menuFile 'dlss_preset' $(Get-LauncherText 'DLSS 模型' 'DLSS model') $(Get-LauncherText '可指定 NVIDIA DLSS 模型，实际可用性取决于运行库。' 'Select an NVIDIA DLSS model. Availability depends on the runtime.') ([ordered]@{ k = 'K'; j = 'J'; m = 'M'; l = 'L' })
Add-NativeChoice $nativeAdvanced $menuFile 'fg_backend' $(Get-LauncherText 'DLSS 插帧后端' 'DLSS FG backend') $(Get-LauncherText '用于对比 Darner 直接 NGX 路径与 NVIDIA Streamline。' 'Choose between Darner’s direct NGX path and NVIDIA Streamline.') ([ordered]@{ ngx = 'Darner / NGX'; streamline = 'Streamline' })
Add-NativeChoice $nativeAdvanced $menuFile 'movie_gate' $(Get-LauncherText '过场插帧保护' 'Cutscene FG guard') $(Get-LauncherText '按 Darner 的过场检测暂停插帧，便于排查过场画面问题。' 'Lets Darner pause frame generation when it detects a cutscene.') $nativeOnOff
Add-NativeChoice $nativeAdvanced $pictureFile 'texture_detail' $(Get-LauncherText '贴图细节' 'Texture detail') $(Get-LauncherText '降低一级或两级可缓解显存压力。' 'Drop one or two texture levels to reduce video-memory use.') ([ordered]@{ full = $(Get-LauncherText '完整' 'Full'); '1 level down' = $(Get-LauncherText '降低一级' 'One level down'); '2 levels down' = $(Get-LauncherText '降低两级' 'Two levels down') })
Add-NativeChoice $nativeAdvanced $menuFile 'aspect_ratio' $(Get-LauncherText '画面宽高比' 'Aspect ratio') $(Get-LauncherText '适用于 Series X 的 1440p 画面。' 'Applies to Series X at 1440p.') ([ordered]@{ '16:9' = '16:9'; '16:10' = '16:10'; '21:9' = '21:9'; '32:9' = '32:9'; '4:3' = '4:3' })
Add-NativeChoice $nativeAdvanced $menuFile 'sharpener' $(Get-LauncherText '锐化算法' 'Sharpening algorithm') $(Get-LauncherText '选择 NIS 或 CAS。下一项决定锐化强度。' 'Choose NIS or CAS. The next setting controls its strength.') ([ordered]@{ nis = 'NVIDIA NIS'; cas = 'AMD CAS' })
$sharpness = [ordered]@{ off = $(Get-LauncherText '关闭' 'Off') }
foreach ($step in 1..10) { $sharpness[($step / 10).ToString('0.#', [Globalization.CultureInfo]::InvariantCulture)] = "$($step * 10)%" }
Add-NativeChoice $nativeAdvanced $pictureFile 'upscaler_sharpening' $(Get-LauncherText '锐化强度' 'Sharpening strength') $(Get-LauncherText '调节超分后的边缘锐度。' 'Adjusts the sharpness of the upscaled image.') $sharpness
Add-NativeChoice $nativeAdvanced $menuFile 'display_mode' $(Get-LauncherText '窗口模式' 'Window mode') $(Get-LauncherText '无边框模式可填满屏幕并方便切换窗口。' 'Borderless mode fills the screen and makes switching windows easier.') ([ordered]@{ windowed = $(Get-LauncherText '窗口' 'Windowed'); borderless = $(Get-LauncherText '无边框全屏' 'Borderless') })
Add-NativeChoice $nativeAdvanced $menuFile 'hdr' 'HDR' $(Get-LauncherText '使用前先为游戏显示器开启 Windows HDR。' 'Turn on Windows HDR on the game display first.') $nativeOnOff
Add-NativeChoice $nativeAdvanced $menuFile 'fps_line' $(Get-LauncherText '顶部 FPS' 'Top FPS display') $(Get-LauncherText '在画面上方显示帧率。' 'Shows the frame-rate counter at the top of the game window.') $nativeOnOff
Add-NativeChoice $nativeAdvanced $menuFile 'perf_overlay' $(Get-LauncherText '统计面板' 'Statistics overlay') $(Get-LauncherText '显示帧时间、视频内存和 GPU 等运行信息。' 'Displays frame timing, video memory and GPU information.') ([ordered]@{ '0' = $(Get-LauncherText '关闭' 'Off'); mini = $(Get-LauncherText '精简' 'Compact'); '1' = $(Get-LauncherText '详细' 'Detailed') })
Add-NativeChoice $nativeAdvanced $menuFile 'stats_see' $(Get-LauncherText '统计面板透明度' 'Stats transparency') $(Get-LauncherText '百分比越高，越能看清面板后的画面。' 'Higher values make the game behind the panel easier to see.') ([ordered]@{ '25' = '25%'; '50' = '50%'; '75' = '75%'; '100' = '100%' })
Add-NativeChoice $nativeAdvanced $menuFile 'what_limits_fps' $(Get-LauncherText '帧率瓶颈面板' 'FPS bottleneck overlay') $(Get-LauncherText '显示 Darner 对当前渲染瓶颈的判断。' 'Shows Darner’s estimate of what is limiting frame rate.') $nativeOnOff
Add-NativeChoice $nativeAdvanced $menuFile 'ds_triggers' $(Get-LauncherText 'DualSense 自适应扳机' 'DualSense adaptive triggers') $(Get-LauncherText '控制 DualSense 的自适应扳机反馈。' 'Controls adaptive trigger feedback on DualSense.') $nativeOnOff
Add-NativeChoice $nativeAdvanced 'controls.ini' 'vehicle_auto_center' $(Get-LauncherText '车辆视角回正' 'Vehicle camera centering') $(Get-LauncherText '驾驶时自动把镜头转回车后。' 'Returns the camera behind the vehicle when driving.') $nativeOnOff

$tools = New-Table $toolsTab 2
$tools.AutoScroll = $true
[void]$tools.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Absolute', 180))
[void]$tools.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new('Percent', 100))
$toolList = @(
    @{Name=$(Get-LauncherText '预热着色器' 'Preload shaders'); Command='preload'; Note=$(Get-LauncherText '使用选中的内核预热游戏。耗时较长，可在控制台查看进度。' 'Preloads shaders with the selected engine. Follow progress in its console.')},
    @{Name=$(Get-LauncherText '安装 NVIDIA DLSS' 'Install NVIDIA DLSS'); Command='get-dlss'; Note=$(Get-LauncherText '从 NVIDIA 下载 DLSS 和帧生成所需文件。' 'Downloads DLSS upscaling and frame generation files from NVIDIA.')},
    @{Name=$(Get-LauncherText '安装 AMD FSR' 'Install AMD FSR'); Command='get-fsr'; Note=$(Get-LauncherText '下载所选内核支持的 AMD 超分和帧生成文件。' 'Downloads the AMD upscaling and frame generation files supported by the selected engine.')},
    @{Name=$(Get-LauncherText '安装 D3D12 运行库' 'Install D3D12 runtime'); Command='get-d3d12'; Note=$(Get-LauncherText '官方内核的 Windows 10 兼容工具。' 'Runs the upstream Windows 10 compatibility tool.')},
    @{Name=$(Get-LauncherText '下载 MFG Unlocker' 'Download MFG Unlocker'); Command='get-mfg'; Note=$(Get-LauncherText 'RTX 20/30 的可选第三方模组，下载后可在游戏 F1 中启用。' 'Optional third-party mod for RTX 20 and 30 series. Enable it in F1 after downloading.')},
    @{Name=$(Get-LauncherText '检查 DLSS 支持' 'Check DLSS support'); Command='upscaler-check'; Note=$(Get-LauncherText '查看本机 DLSS 和帧生成支持情况。' 'Shows upscaling and frame generation support on this PC.')},
    @{Name=$(Get-LauncherText '打开键位配置' 'Open key bindings'); Command='bindings'; Note=$(Get-LauncherText '打开所选内核使用的 controls.ini 或 bindings.ini。' 'Opens the controls.ini or bindings.ini used by the selected engine.')},
    @{Name=$(Get-LauncherText '打开模组文件夹' 'Open mods folder'); Command='mods'; Note=$(Get-LauncherText '新版内核会在启动时加载这个文件夹里的模组 DLL。' 'Supported engines load DLL mods from this folder at startup.')},
    @{Name=$(Get-LauncherText '打开日志文件夹' 'Open logs folder'); Command='logs'; Note=$(Get-LauncherText '查看所选内核生成的日志。' 'Opens the logs created by the selected engine.')},
    @{Name=$(Get-LauncherText '打包 Darner 日志' 'Bundle Darner logs'); Command='zip-logs'; Note=$(Get-LauncherText '调用新版内核打包日志和设置。分享前可检查 ZIP 内容。' 'Bundles logs and settings using the new engine. Review the ZIP before sharing it.')},
    @{Name=$(Get-LauncherText '打开配置文件夹' 'Open settings folder'); Command='profile'; Note=$(Get-LauncherText '查看所选内核的设置和数据文件夹。' 'Opens the selected engine''s settings and data folder.')},
    @{Name=$(Get-LauncherText '查询 NVIDIA 着色器堆' 'Check NVIDIA shader heap'); Command='nv-status'; Note=$(Get-LauncherText '检查 NVIDIA 驱动为所选内核名称应用的着色器堆大小。' 'Shows the shader heap size that the NVIDIA driver applies to the selected executable name.')},
    @{Name=$(Get-LauncherText '应用 2048 MiB' 'Apply 2048 MiB'); Command='nv-install'; Note=$(Get-LauncherText '缓解部分光追设备丢失崩溃。关闭游戏后操作，需要管理员确认。' 'Can reduce some ray-tracing device-loss crashes. Close the game before applying and approve the administrator prompt.')},
    @{Name=$(Get-LauncherText '撤销 NVIDIA 堆配置' 'Remove NVIDIA heap profile'); Command='nv-remove'; Note=$(Get-LauncherText '移除 Darner 创建的 NVIDIA 应用配置，需要管理员确认。' 'Removes the application profile created by Darner. Requires administrator approval.')},
    @{Name=$(Get-LauncherText '导出测试版存档' 'Export test build save'); Command='export-save'; Note=$(Get-LauncherText '将合并测试版的当前存档导出到游戏目录的 Saves 文件夹。' 'Exports the merge test build''s current save to the game''s Saves folder.')},
    @{Name=$(Get-LauncherText '打开作者 Fluxer' 'Open upstream Fluxer'); Command='fluxer'; Note=$(Get-LauncherText '作者会在这里分享部分测试版，从原帖下载后可在启动页选择。' 'The developer shares some test builds here. Download one and select it in the launcher.')}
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
    [void][Windows.Forms.MessageBox]::Show($form, $status.Text, $(Get-LauncherText 'Darner 启动器' 'Darner Launcher'), 'OK', 'Warning')
}

function Show-NvProfileStatus([string]$Engine, [string[]]$Arguments) {
    $result = Invoke-EngineCommand $Engine $Arguments
    if ($result.Code -ne 0) { throw $(Get-LauncherText "无法查询 NVIDIA 配置。$($result.Text)" "NVIDIA profile query failed. $($result.Text)") }
    $status.Text = $(Get-LauncherText '已查询 NVIDIA 着色器堆。' 'Checked the NVIDIA shader heap.')
    [void][Windows.Forms.MessageBox]::Show($form, $result.Text, $(Get-LauncherText 'NVIDIA 着色器堆' 'NVIDIA shader heap'), 'OK', 'Information')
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
        if ($job.Process.ExitCode -ne 0) { throw $(Get-LauncherText "NVIDIA 配置命令失败（退出代码 $($job.Process.ExitCode)）。" "The NVIDIA profile command failed (exit code $($job.Process.ExitCode)).") }
        Show-NvProfileStatus $job.Engine $job.StatusArguments
    } catch { Show-Error $_ }
    finally { $job.Process.Dispose() }
})
$form.Add_Disposed({
    $nvProfileTimer.Dispose()
    if ($script:nvProfileJob) { $script:nvProfileJob.Process.Dispose() }
})

function Invoke-NvProfileTool([string]$Engine, [string]$Command) {
    if ($script:nvProfileJob) { throw $(Get-LauncherText '已有 NVIDIA 配置命令在运行。' 'An NVIDIA profile command is already running.') }
    $probe = Invoke-EngineCommand $Engine @('nv-profile', '--help')
    $hasStatusFlag = $probe.Text -match '(?m)^\s*--status\b'
    if ($probe.Code -ne 0 -or (!$hasStatusFlag -and !$script:engineFeatures.NativeRun)) { throw $(Get-LauncherText '所选内核未提供 NVIDIA 着色器堆命令。' 'The selected engine does not include the NVIDIA shader heap command.') }
    $engineName = [IO.Path]::GetFileName($Engine)
    $target = @()
    if ($engineName -ne 'darner.exe') {
        if ($probe.Text -notmatch '(?m)^\s*--exe\b') { throw $(Get-LauncherText '这个内核的驱动工具无法指定重命名的 EXE。' 'This engine''s driver tool cannot target a renamed executable.') }
        $target = @('--exe', $engineName)
    }
    $statusArguments = @('nv-profile')
    if ($hasStatusFlag) { $statusArguments += '--status' }
    $statusArguments += $target
    if ($Command -eq 'nv-status') {
        Show-NvProfileStatus $Engine $statusArguments
        return
    }
    if (Get-Process -Name 'darner*' -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -notlike '*launcher*' }) {
        throw $(Get-LauncherText '请先关闭正在运行的 Darner 游戏。' 'Close the running Darner game first.')
    }
    $operation = if ($Command -eq 'nv-remove') { '--remove' } else { '--mb', '2048' }
    $description = if ($Command -eq 'nv-remove') { $(Get-LauncherText '撤销 Darner 创建的 NVIDIA 着色器堆配置？' 'Remove the NVIDIA shader heap profile created by Darner?') } else { $(Get-LauncherText '为 Darner 应用 2048 MiB NVIDIA 着色器堆？' 'Apply a 2048 MiB NVIDIA shader heap for Darner?') }
    $notice = $(Get-LauncherText "$description`r`n`r`n内核：$Engine`r`n驱动按应用名称匹配，可能影响同名 Darner 内核。Windows 会要求管理员确认。" "$description`r`n`r`nEngine: $Engine`r`nThe driver matches application names. This can affect Darner builds with the same file name. Windows will request administrator approval.")
    if ([Windows.Forms.MessageBox]::Show($form, $notice, $(Get-LauncherText 'NVIDIA 驱动配置' 'NVIDIA driver profile'), 'YesNo', 'Question') -ne 'Yes') { return }
    $arguments = @('nv-profile') + $operation
    if (!$script:engineFeatures.NativeRun -or $Command -ne 'nv-remove') { $arguments += $target }
    $arguments = Join-EngineArguments $arguments
    $process = Start-Process -FilePath $Engine -ArgumentList $arguments -WorkingDirectory (Split-Path -Parent $Engine) -Verb RunAs -WindowStyle Hidden -PassThru
    $script:nvProfileJob = @{ Process = $process; Engine = $Engine; StatusArguments = $statusArguments }
    $status.Text = $(Get-LauncherText '正在更新 NVIDIA 配置。' 'Updating the NVIDIA profile.')
    $nvProfileTimer.Start()
}

$script:engineFeatures = @{}
$script:engineProbeKey = $null
$script:nativeSettingsKey = $null
$script:nativeBaseline = @{}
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
    $hasLegacySettings = $image.Contains('darner-settings.txt')
    $isNativeRun = !$isMerge -and !$hasLegacySettings -and $image.Contains('menu_style.ini') -and
        $image.Contains('Prepare, map and bind a title executable') -and $image.Contains('DARNER_GAME_DIR')
    $isDarner = $isNativeRun -or ($hasLegacySettings -and ($isMerge -or $image.Contains('DARNER_MENU_CONSOLE')))
    $prefix = if ($isDarner) { 'DARNER_' } else { 'VICTORY_' }
    $customPrompts = !$isDarner -and $image.Contains('VICTORY_PROMPTS=playstation selected')
    $legacyPrompts = !$isDarner -and $image.Contains('VICTORY_PROMPTS') -and !$customPrompts -and !$image.Contains('CONTROLS is not KEYBOARD and MOUSE AND KEYBOARD is off')
    $nativePrompts = $isDarner -and $image.Contains('DARNER_PROMPTS') -and $image.Contains('the title loads the icon movie with PlayStation symbols')
    $outputMenu = $isDarner -and ($isMerge -or $image.Contains('DARNER_MENU_S_OUT'))
    $script:engineFeatures = @{
        Darner = $isDarner
        Merge = $isMerge
        NativeRun = $isNativeRun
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
    $toolButtons['bindings'].Enabled = $script:engineFeatures.MouseKeyboard -or $isNativeRun
    $toolButtons['mods'].Enabled = $script:engineFeatures.Mods
    foreach ($command in 'nv-status', 'nv-install', 'nv-remove') { $toolButtons[$command].Enabled = $script:engineFeatures.NvProfile }
    $toolButtons['preload'].Enabled = !$isMerge
    foreach ($command in 'get-mfg', 'upscaler-check', 'get-d3d12') { $toolButtons[$command].Enabled = !$isNativeRun -and ($command -eq 'get-d3d12' -or !$isMerge) }
    $toolButtons['zip-logs'].Enabled = $isNativeRun -and $image.Contains('zip-logs')
    $toolButtons['export-save'].Enabled = $script:engineFeatures.ExportSave
    $reloadButton.Enabled = !$isMerge
    $saveSettingsButton.Visible = $isNativeRun
    $fpsLine.Enabled = !$isMerge
    $engineLabel.Text = if ($isMerge) { $(Get-LauncherText '已识别合并测试版。启动器设置、存档和缓存使用独立目录。其他选项可在游戏 F1 调整。' 'Merge test build detected. The launcher uses separate settings, saves and cache folders. Adjust other options inside the game''s F1 menu.') }
    elseif ($isDarner) { $(Get-LauncherText '已识别 Darner。这里的选项将在下次启动时应用。' 'Darner detected. Settings apply at next launch.') }
    elseif ($script:engineFeatures.HasEngine) { $(Get-LauncherText '当前选择的是旧版内核。Darner 专属设置在这里不可用。' 'Classic engine selected. Darner-specific settings are unavailable.') }
    else { $(Get-LauncherText '请选择内核 EXE。' 'Select an engine executable.') }
    $inputTabs.SelectedTab = if ($script:engineFeatures.MouseKeyboard) { $mouseTab } else { $padTab }

    $play.SuspendLayout()
    try {
        $play.RowStyles[$nativeInfoRow].Height = if ($isNativeRun) { 40 } else { 0 }
        $nativeInfo.Visible = $isNativeRun
        $play.RowStyles[$nativeGraphicsRow].SizeType = if ($isNativeRun) { 'AutoSize' } else { 'Absolute' }
        $nativeGraphics.Visible = $isNativeRun
        for ($index = 0; $index -lt $graphicsRows.Count; $index++) {
            $play.RowStyles[$graphicsStartRow + $index].Height = if ($isNativeRun) { 0 } else { $graphicsRows[$index] }
        }
        foreach ($control in $play.Controls) {
            if ($play.GetRow($control) -ge $graphicsStartRow) { $control.Visible = !$isNativeRun }
        }
    } finally { $play.ResumeLayout() }
    $darnerSettings.Visible = !$isNativeRun
    $nativeAdvanced.Visible = $isNativeRun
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

function Get-LaunchArguments([string]$Game, $Graphics) {
    if ($script:engineFeatures.NativeRun) { return @('run', $Game, '--execute') }
    if ($script:engineFeatures.Merge) { return Get-MergeLaunchArguments $Game $Graphics }
    return @('play', $Game)
}

function Read-NativeGraphics($Profile) {
    $values = @{}
    foreach ($name in $Profile.Keys) {
        $values[$name] = @{}
        foreach ($entry in (Get-NativeIniEntries @(Read-NativeIni $Profile[$name].Read) $name)) {
            $values[$name][$entry.Key] = $entry.Value
        }
    }
    $script:nativeBaseline = @{}
    foreach ($field in $nativeFields) {
        $value = if ($values.ContainsKey($field.File)) { $values[$field.File][$field.Key] }
        if ($field.Key -eq 'upscaler_sharpening' -and $value -eq '1.0') { $value = '1' }
        if ($field.Key -eq 'perf_overlay' -and $value -eq 'medium') { $value = '1' }
        Set-Choice $field.Box $value
        $field.Box.Enabled = [bool]$Profile.Count
        $script:nativeBaseline[$field.Key] = Get-Choice $field.Box
    }
}

function Save-NativeGraphics([string]$Game) {
    $profile = Get-NativeSettingsProfile $Game
    $changes = @{}
    foreach ($field in $nativeFields) {
        $value = Get-Choice $field.Box
        if ($value -ceq $script:nativeBaseline[$field.Key]) { continue }
        if (!$changes.ContainsKey($field.File)) { $changes[$field.File] = [ordered]@{} }
        $changes[$field.File][$field.Key] = $value
    }
    foreach ($name in $changes.Keys) { Update-NativeIni $profile[$name] $name $changes[$name] }
    Read-NativeGraphics (Get-NativeSettingsProfile $Game)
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
        $pictureS.Tag.DisabledHelp = if ($isSeriesS -and $pcFsr) { $(Get-LauncherText 'FSR 4 使用内核的 PC FSR 路径和质量档。' 'FSR 4 uses the engine''s PC FSR path and quality mode.') } else { $(Get-LauncherText '主机模式选 Series S 时生效。' 'Applies in Series S mode.') }
        $pictureS.Enabled = $isSeriesS -and !$pcFsr
        $pictureX.Enabled = !$isSeriesS
        $dlss.Tag.DisabledHelp = $(Get-LauncherText '当前使用 FSR 4 的 PC 超分路径。' 'Using the FSR 4 PC upscaling path.')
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
        $generation.Tag.DisabledHelp = if ($fsrDlaa) { $(Get-LauncherText '新版 FSR 3 插帧需要 DLSS 超分档。可改选 Quality、Balanced 或 Performance。' 'This build needs DLSS upscaling for FSR 3. Choose Quality, Balanced or Performance.') } else { $(Get-LauncherText '选择 DLSS 超分或支持的 FSR 4 后可使用帧生成。' 'Choose DLSS upscaling or a supported FSR 4 path to use frame generation.') }
        $model.Enabled = $hasDlss -and !$pcFsr
        $generation.Enabled = ($hasDlss -or $pcFsr) -and !$fsrDlaa
        $generationType.Enabled = $hasDlss -or $script:engineFeatures.Fsr4
        foreach ($setting in $darnerChoices) {
            $box = $setting.Box
            $box.Tag.DisabledHelp = $box.Tag.FeatureHelp
            $box.Enabled = [bool]$script:engineFeatures[$setting.Feature]
            if ($box.Enabled -and $setting.Key -eq 'MENU_S_OUT' -and (!$isSeriesS -or (!$isMerge -and (!$hasDlss -or $pcFsr)))) {
                $box.Tag.DisabledHelp = if ($isMerge) { $(Get-LauncherText '主机模式选 Series S 时生效。' 'Applies in Series S mode.') } else { $(Get-LauncherText '需要 Series S 模式及 DLSS 超分。' 'Requires Series S mode and DLSS upscaling.') }
                $box.Enabled = $false
            }
            if ($box.Enabled -and $setting.Feature -eq 'Sharpener' -and (!$hasDlss -or $pcFsr)) {
                $box.Tag.DisabledHelp = $(Get-LauncherText '开启 DLSS 后生效。' 'Applies when DLSS is on.')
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
    if ($script:engineFeatures.NativeRun) {
        $game = $null
        try { $game = Resolve-Game $gameBox.Text.Trim() } catch { }
        $profile = if ($game) { Get-NativeSettingsProfile $game } else { @{} }
        $key = if ($game) { "$game|$($profile['settings.ini'].Write)|$($profile['settings.ini'].Read)" }
        if ($Reload -or $script:engineProbeKey -ne $previousProbe -or $script:nativeSettingsKey -ne $key -or !$script:nativeBaseline.Count) {
            Read-NativeGraphics $profile
            $script:nativeSettingsKey = $key
        }
        $saveSettingsButton.Enabled = [bool]$game
        $reloadButton.Enabled = [bool]$game
        return
    }
    if ($Reload -or $script:engineProbeKey -ne $previousProbe -or $script:loadedProfile -ne (Get-EngineProfile).Write) {
        $script:syncing = $true
        try { Read-Graphics } finally { $script:syncing = $false }
    }
    Sync-Choices $false
}

function Pick-File($Field, [bool]$IsEngine) {
    $dialog = [Windows.Forms.OpenFileDialog]::new()
    try {
        $dialog.Title = if ($IsEngine) { $(Get-LauncherText '选择 Darner 或旧版 VIctory-NVIDIA 内核' 'Select a Darner or classic VIctory-NVIDIA engine') } else { $(Get-LauncherText '选择游戏目录里的 game_scarlett_master.exe' 'Select game_scarlett_master.exe in the game folder') }
        $dialog.Filter = if ($IsEngine) { $(Get-LauncherText 'Darner 或 VIctory-NVIDIA 内核|darner*.exe;victory*.exe|Windows 程序 (*.exe)|*.exe' 'Darner or VIctory-NVIDIA engine|darner*.exe;victory*.exe|Windows executable (*.exe)|*.exe') } else { $(Get-LauncherText '游戏程序 (game_scarlett_master.exe)|game_scarlett_master.exe' 'Game executable (game_scarlett_master.exe)|game_scarlett_master.exe') }
        if (Test-Path -LiteralPath $Field.Text -PathType Container) { $dialog.InitialDirectory = $Field.Text }
        elseif (Test-Path -LiteralPath $Field.Text -PathType Leaf) { $dialog.InitialDirectory = Split-Path -Parent $Field.Text }
        if ($dialog.ShowDialog($form) -ne 'OK') { return }
        if ($IsEngine) {
            $Field.Text = Resolve-Engine $dialog.FileName
            Update-SelectedEngine
        }
        else {
            $Field.Text = Split-Path -Parent (Resolve-Game $dialog.FileName)
            if ($script:engineFeatures.NativeRun) { Update-SelectedEngine }
        }
        Save-Paths
        $status.Text = $(Get-LauncherText '路径已保存。' 'Paths saved.')
    } finally { $dialog.Dispose() }
}

$engineBrowse.Add_Click({ try { Pick-File $engineBox $true } catch { Show-Error $_ } })
$gameBrowse.Add_Click({ try { Pick-File $gameBox $false } catch { Show-Error $_ } })
$releases.Add_Click({ try { [void][Diagnostics.Process]::Start($releasePage) } catch { Show-Error $_ } })
$engineBox.Add_Leave({ try { Update-SelectedEngine } catch { Show-Error $_ } })
$gameBox.Add_Leave({ try { if ($script:engineFeatures.NativeRun) { Update-SelectedEngine } } catch { Show-Error $_ } })
$reloadButton.Add_Click({ try {
    Update-SelectedEngine $true
    $status.Text = $(Get-LauncherText '已读取官方 F1 设置。' 'Loaded the upstream F1 settings.')
} catch { Show-Error $_ } })
$saveSettingsButton.Add_Click({ try {
    $game = Resolve-Game $gameBox.Text.Trim()
    Update-SelectedEngine
    Save-NativeGraphics $game
    Save-Paths
    $status.Text = $(Get-LauncherText '已保存 Darner 设置，下次启动时生效。' 'Darner settings saved for the next launch.')
} catch { Show-Error $_ } })
$launch.Add_Click({ try {
    $engine = Resolve-Engine $engineBox.Text.Trim()
    $game = Resolve-Game $gameBox.Text.Trim()
    Update-SelectedEngine
    Save-Paths
    $graphics = $null
    if ($script:engineFeatures.NativeRun) { Save-NativeGraphics $game }
    else {
        $graphics = Get-Graphics
        Set-MenuSettings (Get-EngineProfile) $graphics
    }
    $arguments = Get-LaunchArguments $game $graphics
    Start-Engine $engine $arguments
    $status.Text = $(Get-LauncherText '已启动官方内核。需要调整时可按 F1。' 'Engine started. Press F1 in the game for more settings.')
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
                if (![IO.Directory]::Exists($profileHome)) { throw $(Get-LauncherText '首次运行内核后会生成配置文件夹。' 'The engine creates its settings folder on first run.') }
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + [IO.Path]::GetFullPath($profileHome) + '"'))
                return
            }
            if ($command -eq 'logs') {
                $folder = Join-Path $profileHome 'logs'
                if (!(Test-Path -LiteralPath $folder -PathType Container)) { throw $(Get-LauncherText '官方内核运行后会生成日志文件夹。' 'The engine creates the logs folder after a run.') }
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + [IO.Path]::GetFullPath($folder) + '"'))
                return
            }
            if ($command -eq 'mods') {
                if (![IO.Directory]::Exists($profileHome)) { throw $(Get-LauncherText '首次运行内核后会生成配置文件夹。' 'The engine creates its settings folder on first run.') }
                $folder = [IO.Path]::GetFullPath((Join-Path $profileHome 'mods'))
                [void][IO.Directory]::CreateDirectory($folder)
                [void][Diagnostics.Process]::Start('explorer.exe', ('"' + $folder + '"'))
                return
            }
            if ($command -eq 'bindings') {
                $file = if ($script:engineFeatures.NativeRun) { (Get-NativeSettingsProfile (Resolve-Game $gameBox.Text.Trim()))['controls.ini'].Read }
                else { Join-Path $profileHome 'bindings.ini' }
                if (!$file -or ![IO.File]::Exists($file)) { throw $(Get-LauncherText '先在游戏里修改并保存一次键位，再打开键位配置。' 'Save a binding from the in-game controls menu first.') }
                [void][Diagnostics.Process]::Start('notepad.exe', ('"' + [IO.Path]::GetFullPath($file) + '"'))
                return
            }
            $arguments = @($command)
            if ($command -eq 'preload') {
                $game = Resolve-Game $gameBox.Text.Trim()
                $arguments += if ($script:engineFeatures.NativeRun) { $game } else { Split-Path -Parent $game }
            }
            if ($command -eq 'export-save') { $arguments += Resolve-Game $gameBox.Text.Trim() }
            if ($command -eq 'upscaler-check') {
                # Keep the result visible after the one-shot diagnostic exits.
                $quotedEngine = "'" + $engine.Replace("'", "''") + "'"
                Start-Process powershell.exe -ArgumentList @('-NoProfile', '-NoExit', '-Command', "& $quotedEngine upscaler-check --device") -WorkingDirectory (Split-Path -Parent $engine)
            } else { Start-Engine $engine $arguments }
            $status.Text = $(Get-LauncherText "$($sender.Text)已启动，进度显示在官方内核的控制台。" "Started $($sender.Text). Follow progress in the engine console.")
        } catch { Show-Error $_ }
    })
}

$savedPaths = if (Test-Path -LiteralPath $pathsFile -PathType Leaf) {
    try { Get-Content -LiteralPath $pathsFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $status.Text = $(Get-LauncherText '路径设置读取失败，可重新选择。' 'Could not read the saved paths. Select them again.') }
}
$engineBox.Text = if ($savedPaths.engine) { $savedPaths.engine } elseif ($backupEngine -and (Test-Path -LiteralPath $backupEngine -PathType Leaf)) { $backupEngine }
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
        $arguments = Get-LaunchArguments $game $(if ($script:engineFeatures.Merge) { Get-Graphics })
        $checkResult = Invoke-EngineCommand $engine ($arguments + '--help')
        if ($checkResult.Code -ne 0) { throw $(Get-LauncherText "内核启动参数检查失败。$($checkResult.Text)" "The upstream engine rejected the launch command. $($checkResult.Text)") }
        Write-Output "Engine: $engine"
        Write-Output "Game: $game"
    } else { [void]$form.ShowDialog() }
} finally { $form.Dispose() }
