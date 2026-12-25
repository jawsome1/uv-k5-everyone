# Builds UV-K5-Easy-Install.zip from the package folder
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent; $zip = Join-Path $repo 'UV-K5-Easy-Install.zip'
$items = 'READ ME.html', 'SETTINGS.txt', 'INSTALL.cmd', 'files' | ForEach-Object { Join-Path $repo "package\$_" }
Compress-Archive -Path $items -DestinationPath $zip -Force
Get-FileHash $zip | ForEach-Object { "$($_.Path)  $((Get-Item $zip).Length) bytes  $($_.Hash)" }
