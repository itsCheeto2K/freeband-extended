$ErrorActionPreference = "Stop"
$Url = "http://127.0.0.1:8002/status"
Write-Host "Checking Valhalla status at $Url ..."
$Resp = Invoke-RestMethod -Uri $Url -Method Get -TimeoutSec 10
$Resp | ConvertTo-Json -Depth 4
