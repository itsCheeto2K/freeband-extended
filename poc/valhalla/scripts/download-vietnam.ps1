$ErrorActionPreference = "Stop"
$TargetDir = Join-Path $PSScriptRoot "..\custom_files"
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null
$OutFile = Join-Path $TargetDir "vietnam-latest.osm.pbf"
$Url = "https://download.geofabrik.de/asia/vietnam-latest.osm.pbf"

Write-Host "Downloading $Url -> $OutFile ..."
Invoke-WebRequest -Uri $Url -OutFile $OutFile
$Item = Get-Item $OutFile
$Hash = (Get-FileHash -Path $OutFile -Algorithm SHA256).Hash
Write-Host ("Size: {0:N2} MB | LastWriteTime: {1} | SHA256: {2}" -f ($Item.Length / 1MB), $Item.LastWriteTimeUtc, $Hash)
