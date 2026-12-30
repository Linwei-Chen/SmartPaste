# SPDX-License-Identifier: MIT
# Runs with Windows PowerShell 5.1 or PowerShell 7, using only Windows components.
param([switch]$Test, [switch]$NativeTest, [switch]$OcrTest)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$fx = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
if (!(Test-Path "$fx\csc.exe")) { $fx = "$env:WINDIR\Microsoft.NET\Framework\v4.0.30319" }
$tmp = Join-Path $root '.build\windows'
$out = Join-Path $root 'dist\SmartPaste-Windows'
New-Item -Path $tmp,$out -ItemType Directory -Force | Out-Null

# The repository icon is a 256x256 PNG, which Windows supports directly in an ICO.
$png = [IO.File]::ReadAllBytes("$root\docs\icon.png")
[byte[]]$header = 0,0,1,0,1,0, 0,0,0,0,1,0,32,0
[IO.File]::WriteAllBytes("$tmp\app.ico", ($header + [BitConverter]::GetBytes($png.Length) + @(22,0,0,0) + $png))
$refs = @('System.Security','System.Runtime.Serialization','System.Runtime','System.Runtime.WindowsRuntime',
    'System.Runtime.InteropServices.WindowsRuntime','System.Drawing','System.Windows.Forms',
    'WPF\WindowsBase','WPF\PresentationCore','WPF\PresentationFramework','System.Xaml') |
    ForEach-Object { "/r:$fx\$_.dll" }
$refs += 'Foundation','Media','Storage','Graphics','Globalization' |
    ForEach-Object { "/r:$env:WINDIR\System32\WinMetadata\Windows.$_.winmd" }
$sources = (Get-ChildItem "$PSScriptRoot\src\*.cs").FullName
$flags = @('/nologo','/utf8output','/codepage:65001','/warnaserror+','/optimize+','/platform:anycpu',
    "/win32icon:$tmp\app.ico","/win32manifest:$PSScriptRoot\app.manifest","/resource:$root\docs\icon.png,icon.png")
& "$fx\csc.exe" @flags @refs /target:winexe "/out:$out\SmartPaste.exe" @sources
if ($LASTEXITCODE) { throw 'Windows build failed' }
if ($Test -or $NativeTest -or $OcrTest) {
    $tests = (Get-ChildItem "$PSScriptRoot\tests\*.cs").FullName
    & "$fx\csc.exe" @flags @refs /target:exe /main:SmartPaste.Tests "/out:$tmp\Tests.exe" @sources @tests
    if ($LASTEXITCODE) { throw 'Windows test build failed' }
    $testArgs = @()
    if ($NativeTest) { $testArgs += '--native' }
    if ($OcrTest) { $testArgs += '--ocr' }
    & "$tmp\Tests.exe" @testArgs
    if ($LASTEXITCODE) { throw 'Windows tests failed' }
}
Copy-Item "$root\LICENSE","$PSScriptRoot\README.md" -Destination $out
Compress-Archive -Path "$out\SmartPaste.exe","$out\LICENSE","$out\README.md" -DestinationPath "$out.zip" -Force
Write-Output "Built $out\SmartPaste.exe and $out.zip"
