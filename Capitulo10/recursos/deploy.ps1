param([Parameter(Mandatory=$true)][ValidateSet('DEV','QA','PROD')][string]$Ambiente)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$Ambiente = $Ambiente.ToUpperInvariant()
$destino = 'lab_c10_' + $Ambiente.ToLowerInvariant()
if ($env:PGDATABASE -ne 'lab_storage') { throw 'Configurar PGDATABASE=lab_storage' }
if ($Ambiente -eq 'PROD') {
  if ((Read-Host 'Confirmar respaldo y QA. Escribir APROBAR') -cne 'APROBAR') { throw 'Promocion cancelada' }
}
psql -X -v ON_ERROR_STOP=1 -1 -v "destino=$destino" -v "ambiente=$Ambiente" -f sql/04_release.sql -f sql/05_test.sql
if ($LASTEXITCODE -ne 0) { throw "Fallo de despliegue en $Ambiente" }
Write-Host "Version 1.0.0 confirmada en $Ambiente"
