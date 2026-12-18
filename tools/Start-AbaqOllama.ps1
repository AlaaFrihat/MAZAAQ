$ErrorActionPreference = 'Stop'
function Get-AbaqOllamaModels {
    try { return Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/tags' -TimeoutSec 3 }
    catch { return $null }
}
$models = Get-AbaqOllamaModels
if (!$models) {
    $executable = (Get-Command ollama -ErrorAction Stop).Source
    Start-Process -FilePath $executable -ArgumentList 'serve' -WindowStyle Hidden
    for ($attempt = 0; $attempt -lt 20 -and !$models; $attempt++) {
        Start-Sleep -Seconds 1
        $models = Get-AbaqOllamaModels
    }
}
if (!$models) { throw 'Ollama could not start on localhost:11434.' }
if ('embeddinggemma:300m' -notin $models.models.name) {
    & ollama pull embeddinggemma:300m
    if ($LASTEXITCODE) { throw 'Could not download the local embedding model.' }
}
$body = @{ model='embeddinggemma:300m'; input='ABAQ fragrance readiness'; keep_alive='15m' } | ConvertTo-Json
$response = Invoke-RestMethod -Uri 'http://127.0.0.1:11434/api/embed' -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 90
if (!$response.embeddings.Count) { throw 'Ollama returned no embedding.' }
Write-Host 'ABAQ local AI ready.' -ForegroundColor Green
