# PowerShell 7. These values live only in this process and its store child.
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
& "$PSScriptRoot/tools/Start-AbaqOllama.ps1"
$client = Read-Host 'PayPal Sandbox Client ID' -AsSecureString
$secret = Read-Host 'PayPal Sandbox Secret' -AsSecureString
try {
    $env:NAFAS_SANDBOX_CLIENT_ID = [Net.NetworkCredential]::new('', $client).Password.Trim()
    $env:NAFAS_SANDBOX_SECRET = [Net.NetworkCredential]::new('', $secret).Password.Trim()
    if ([string]::IsNullOrWhiteSpace($env:NAFAS_SANDBOX_CLIENT_ID) -or [string]::IsNullOrWhiteSpace($env:NAFAS_SANDBOX_SECRET)) {
        throw 'Enter both Sandbox credentials. The running store has not been stopped.'
    }
    $auth = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($env:NAFAS_SANDBOX_CLIENT_ID + ':' + $env:NAFAS_SANDBOX_SECRET))
    try {
        $null = Invoke-RestMethod -Method Post -Uri 'https://api-m.sandbox.paypal.com/v1/oauth2/token' -Headers @{Authorization="Basic $auth"} -Body @{grant_type='client_credentials'} -MaximumRedirection 0
    } catch {
        throw 'PayPal Sandbox authentication failed. Check your Sandbox Client ID and Secret and internet connection. The running store has not been stopped.'
    }
    $storeBinary = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'src/Presentation/Nop.Web/bin/Debug/net10.0/Nop.Web.exe'))
    $storeListeners = @(Get-NetTCPConnection -LocalPort 5090 -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty OwningProcess -Unique)
    foreach ($storeListenerId in $storeListeners) {
        $storeListener = Get-Process -Id $storeListenerId -ErrorAction Stop
        if (![string]::Equals($storeListener.Path, $storeBinary, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Port 5090 is used by another application. No process was stopped.'
        }
    }
    foreach ($storeListenerId in $storeListeners) { Stop-Process -Id $storeListenerId -ErrorAction Stop }
    & "$PSScriptRoot/Setup-Abaq.ps1"
    Write-Host 'PayPal Sandbox verified. Starting ABAQ at http://localhost:5090 (test payments only).' -ForegroundColor Green
    $env:Logging__LogLevel__Default = 'Warning'
    dotnet run --project src/Presentation/Nop.Web/Nop.Web.csproj --no-build --no-launch-profile --urls http://localhost:5090
} finally {
    $client.Dispose()
    $secret.Dispose()
    $auth = $null
    $env:NAFAS_SANDBOX_CLIENT_ID = $null
    $env:NAFAS_SANDBOX_SECRET = $null
}
