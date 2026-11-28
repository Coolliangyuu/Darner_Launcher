$ErrorActionPreference = 'Stop'

$compiler = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$automation = [Reflection.Assembly]::Load('System.Management.Automation, Version=3.0.0.0, Culture=neutral, PublicKeyToken=31bf3856ad364e35').Location
$hostSource = Join-Path $PSScriptRoot 'launcher-host\Program.cs'
$scriptSource = Join-Path $PSScriptRoot 'VICTORY-NVIDIA-Launcher.ps1'
$buildFolder = Join-Path $PSScriptRoot 'build'
[void][IO.Directory]::CreateDirectory($buildFolder)
$output = Join-Path $buildFolder 'VICTORY-NVIDIA-Launcher.exe'

& $compiler /nologo /target:winexe /platform:x64 /optimize+ `
    "/reference:$automation" /reference:System.Windows.Forms.dll `
    "/resource:$scriptSource,Launcher.ps1" "/out:$output" $hostSource
if ($LASTEXITCODE -ne 0) { throw "Launcher compilation failed with exit code $LASTEXITCODE" }

Get-Item -LiteralPath $output
