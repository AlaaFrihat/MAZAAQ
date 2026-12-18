#requires -Version 7.0
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$runtimeDirectories = @(
    'src/Presentation/Nop.Web/App_Data/TempUploads',
    'src/Presentation/Nop.Web/App_Data/DataProtectionKeys',
    'src/Presentation/Nop.Web/Logs',
    'src/Presentation/Nop.Web/wwwroot/db_backups',
    'src/Presentation/Nop.Web/wwwroot/bundles',
    'src/Presentation/Nop.Web/wwwroot/files/exportimport',
    'src/Presentation/Nop.Web/wwwroot/images/thumbs',
    'src/Presentation/Nop.Web/wwwroot/images/uploaded'
)
foreach ($directory in $runtimeDirectories) { $null = New-Item -ItemType Directory -Path (Join-Path $PSScriptRoot $directory) -Force }
$null = Get-Command dotnet -ErrorAction Stop
$sdkVersion = & dotnet --version
if ($LASTEXITCODE -ne 0) { throw 'Install the .NET SDK specified in global.json, then run Setup-Abaq.ps1 again.' }
$solutionRoot = (Join-Path $PSScriptRoot 'src').Replace('\', '/') + '/'
Write-Host "Building ABAQ with .NET SDK $sdkVersion" -ForegroundColor Magenta
$projects = @(
    'src/Plugins/Nop.Plugin.Payments.CheckMoneyOrder/Nop.Plugin.Payments.CheckMoneyOrder.csproj',
    'src/Plugins/Nop.Plugin.Shipping.FixedByWeightByTotal/Nop.Plugin.Shipping.FixedByWeightByTotal.csproj',
    'src/Plugins/Nop.Plugin.Payments.NafasSandbox/Nop.Plugin.Payments.NafasSandbox.csproj'
)
foreach ($project in $projects) {
    & dotnet build $project "-p:SolutionDir=$solutionRoot" --verbosity minimal
    if ($LASTEXITCODE -ne 0) { throw "Build failed for $project" }
}
Write-Host 'ABAQ and its three checkout plugins are built.' -ForegroundColor Green
Write-Host 'New computer: follow docs/SETUP.md to install your own database and import the public store data.'
Write-Host 'Existing installation: run ./Start-Nafas.ps1 or ./Start-Nafas-Sandbox.ps1.'
