$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
& "$PSScriptRoot/tools/Start-AbaqOllama.ps1"
$env:Logging__LogLevel__Default = 'Warning'
Write-Host 'NAFAS | http://localhost:5090 | Admin: http://localhost:5090/admin' -ForegroundColor Magenta
Write-Host 'Local AI connected through Ollama.'
& "$PSScriptRoot/Setup-Abaq.ps1"
dotnet run --no-build --project src/Presentation/Nop.Web/Nop.Web.csproj --no-launch-profile --urls http://localhost:5090
