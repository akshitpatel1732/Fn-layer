# Build-FnLayer.ps1
# Compiles src\FnLayer.cs into bin\FnLayer.exe using the C# compiler that ships with
# Windows (.NET Framework 4.x). Nothing to install.
#
#   powershell -ExecutionPolicy Bypass -File build\Build-FnLayer.ps1
#
# Note: that compiler speaks C# 5, so the source deliberately avoids newer syntax.

$csc = Join-Path $env:windir 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) {
    Write-Host "Could not find the built-in C# compiler at: $csc"
    exit 1
}

$root = Split-Path -Parent $PSScriptRoot
$source = Join-Path $root 'src\FnLayer.cs'
$outDir = Join-Path $root 'bin'
$exe = Join-Path $outDir 'FnLayer.exe'

if (-not (Test-Path $source)) {
    Write-Host "Source not found: $source"
    exit 1
}

New-Item -ItemType Directory -Force -Path $outDir | Out-Null

& $csc /nologo /target:winexe /optimize+ "/out:$exe" `
    /r:System.dll /r:System.Core.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll /r:System.Management.dll `
    $source

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "Build failed. See the compiler errors above."
    exit 1
}

Write-Host ""
Write-Host "Built: $exe"
Write-Host "Run it by double-clicking, or with debug logging:  bin\FnLayer.exe --log   (log: %TEMP%\FnLayer.log)"
