# EdgarEZ Sniper · arma el paquete instalable (dist\EdgarEZ_Sniper_<version>.zip). Se corre en el equipo de desarrollo.
#   powershell -ExecutionPolicy Bypass -File instalador\construir_instalador.ps1 -Version 2.1
# - Compila la pantalla desde una COPIA del proyecto (no toca el Sniper.exe que esta en uso).
# - Copia solo los archivos del programa (lista blanca): nunca config.json, claves, ajustes, vigilancias ni registros.
# - Incluye un Python propio (copiado del Python instalado) y las DLL de Visual C++ que necesita la pantalla.
param(
    [string]$Version = '2.1',
    [string]$Python = (Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312'),
    [string]$Flutter = 'C:\flutter\bin\flutter.bat'
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$dist = Join-Path $repo 'dist'
$pkg = Join-Path $dist "EdgarEZ_Sniper_$Version"
$copiaUi = Join-Path $dist '_pantalla'
function Paso($t) { Write-Host "== $t" -ForegroundColor Cyan }

if (Test-Path $pkg) { Remove-Item $pkg -Recurse -Force }
New-Item -ItemType Directory -Force $pkg, (Join-Path $pkg 'sniper') | Out-Null

# 1) pantalla: compilar una copia del proyecto Flutter
Paso 'Compilando la pantalla (copia aparte)'
if (Test-Path $copiaUi) { Remove-Item $copiaUi -Recurse -Force }
robocopy (Join-Path $repo 'sniper_ui') $copiaUi /E /XD build .dart_tool ephemeral /NFL /NDL /NJH /NJS /NP | Out-Null
Push-Location $copiaUi
& $Flutter build windows --release | Select-Object -Last 2
if ($LASTEXITCODE -ne 0) { Pop-Location; throw 'Fallo la compilacion de la pantalla' }
Pop-Location
Copy-Item (Join-Path $copiaUi 'build\windows\x64\runner\Release\*') $pkg -Recurse -Force

# 2) DLL de Visual C++ junto a Sniper.exe (asi no hace falta instalar el redistribuible)
foreach ($d in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
    $f = Join-Path $env:WINDIR "System32\$d"
    if (Test-Path $f) { Copy-Item $f $pkg -Force }
}

# 3) motor: solo los archivos del programa
Paso 'Copiando el motor'
$motor = 'motor.py', 'cdp.py', 'bitunix.py', 'claves.py', 'servidor.py', 'sistema.py', 'escaner.js', 'config.ejemplo.json'
foreach ($f in $motor) { Copy-Item (Join-Path $repo "sniper\$f") (Join-Path $pkg 'sniper') -Force }

# 4) Python propio (sin pip, pruebas, tkinter ni paquetes instalados)
Paso "Copiando Python desde $Python"
$py = Join-Path $pkg 'python'
New-Item -ItemType Directory -Force $py | Out-Null
Get-ChildItem $Python -File | Where-Object { $_.Name -match '^(python.*\.(exe|dll)|vcruntime.*\.dll|LICENSE\.txt)$' } | Copy-Item -Destination $py -Force
robocopy (Join-Path $Python 'DLLs') (Join-Path $py 'DLLs') /E /XF _tkinter.pyd tcl86t.dll tk86t.dll /NFL /NDL /NJH /NJS /NP | Out-Null
robocopy (Join-Path $Python 'Lib') (Join-Path $py 'Lib') /E /XD site-packages test tests idlelib tkinter turtledemo ensurepip lib2to3 __pycache__ /NFL /NDL /NJH /NJS /NP | Out-Null

# 5) instalador, desinstalador y textos
Paso 'Copiando instalador y textos'
foreach ($f in 'Instalar.cmd', 'instalar.ps1', 'Desinstalar.cmd', 'desinstalar.ps1', 'TradingView_Sniper.cmd', 'AVISO_DE_RIESGO.txt', 'LEEME.txt') {
    Copy-Item (Join-Path $PSScriptRoot $f) $pkg -Force
}
# app del telefono (opcional): el APK compilado con "flutter build apk --release" y copiado a dist\
$apk = Join-Path $dist 'Sniper_Android.apk'
if (Test-Path $apk) {
    New-Item -ItemType Directory -Force (Join-Path $pkg 'Telefono') | Out-Null
    Copy-Item $apk (Join-Path $pkg 'Telefono\Sniper_Android.apk') -Force
} else { Write-Warning 'No esta dist\Sniper_Android.apk: el paquete sale sin la app del telefono' }
Set-Content (Join-Path $pkg 'VERSION.txt') "EdgarEZ Sniper $Version · $(Get-Date -Format 'yyyy-MM-dd')" -Encoding ASCII

# 6) control: ningun dato personal dentro del paquete
$prohibidos = 'config.json', 'claves.dat', 'ajustes.json', 'vigias.json', 'auto.json', 'pantalla.json', 'motor.token', 'registro_app.jsonl', 'registro.jsonl', 'movil.json', 'restringidas.json', 'monedas_extra.json', 'monedas_quitadas.json'
$hallados = Get-ChildItem $pkg -Recurse -File | Where-Object { $prohibidos -contains $_.Name }
if ($hallados) { throw "El paquete contiene datos personales: $($hallados.FullName -join ', ')" }

# 7) comprimir
Paso 'Comprimiendo'
$zip = Join-Path $dist "EdgarEZ_Sniper_$Version.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path $pkg -DestinationPath $zip -CompressionLevel Optimal
Remove-Item $copiaUi -Recurse -Force
$mb = (Get-Item $zip).Length / 1MB
Write-Host ("Listo: {0} ({1:N1} MB)" -f $zip, $mb) -ForegroundColor Green
