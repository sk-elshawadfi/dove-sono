# Build DoveSono.exe: one self-contained file (no .NET install needed on the PC).
# Needs the .NET 8 SDK: winget install Microsoft.DotNet.SDK.8
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

dotnet publish DoveSono.csproj -c Release -r win-x64 --self-contained true `
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true `
  -p:EnableCompressionInSingleFile=true -p:DebugType=none -o dist

Write-Host "Built $PSScriptRoot\dist\DoveSono.exe"
