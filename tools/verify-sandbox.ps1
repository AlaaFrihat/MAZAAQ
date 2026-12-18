$ErrorActionPreference='Stop'
$file=Get-Content "$PSScriptRoot/../src/Presentation/Nop.Web/Controllers/NafasSandboxController.cs" -Raw
$code="using System;using System.Linq;using System.Text.Json;using System.Globalization; public static class NafasSandboxChecks {"+$file.Substring($file.IndexOf('    public const decimal'),$file.IndexOf('    private async Task<Order>')-$file.IndexOf('    public const decimal'))+$file.Substring($file.IndexOf('    public static bool Verified'))
Add-Type -TypeDefinition $code
$usd=[NafasSandboxChecks]::Dollars(37)
$body='{"id":"T1","status":"COMPLETED","purchase_units":[{"custom_id":"R1","payments":{"captures":[{"id":"C1","status":"COMPLETED","amount":{"currency_code":"USD","value":"52.17"}}]}}]}'
foreach($item in @($body,$body.Replace('USD','JOD'),$body.Replace('52.17','52.12'),$body.Replace('R1','R2'),$body.Replace('COMPLETED','PENDING'),$body.Replace('T1','T2'))){
 $doc=[System.Text.Json.JsonDocument]::Parse([string]$item,[System.Text.Json.JsonDocumentOptions]::new())
 if([NafasSandboxChecks]::Verified($doc.RootElement,'T1','R1',$usd) -ne ($body -eq $item)){throw 'Unexpected capture verification'}
 $doc.Dispose()
}
Write-Host '6 Sandbox validation checks passed'
