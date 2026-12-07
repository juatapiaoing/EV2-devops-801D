# Devuelve a Windows el espacio que Docker ya libero por dentro.
# El archivo docker_data.vhdx crece solo, pero no se encoge solo.
#
# Requisitos: PowerShell como administrador. Cierra Docker Desktop antes.
# Uso: .\scripts\compactar-disco-docker.ps1
#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'

$disco = Join-Path $env:LOCALAPPDATA 'Docker\wsl\disk\docker_data.vhdx'
if (-not (Test-Path $disco)) { throw "No se encontro $disco" }
if (Get-Process 'Docker Desktop' -ErrorAction SilentlyContinue) {
    throw 'Cierra Docker Desktop (icono de la bandeja > Quit) y vuelve a ejecutar.'
}

$antes = (Get-Item $disco).Length
wsl --shutdown

$guion = New-TemporaryFile
@"
select vdisk file="$disco"
attach vdisk readonly
compact vdisk
detach vdisk
"@ | Set-Content -Path $guion -Encoding ascii
try { diskpart /s $guion } finally { Remove-Item $guion }

'{0:N2} GB -> {1:N2} GB' -f ($antes / 1GB), ((Get-Item $disco).Length / 1GB)
