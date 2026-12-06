# EdgarEZ Sniper · instalador para Windows (por usuario: no pide permisos de administrador).
# Lo lanza Instalar.cmd. Copia el programa a %LOCALAPPDATA%\EdgarEZ Sniper, crea config.json la primera vez
# y pone los accesos directos. Al actualizar NO toca los datos del usuario (config, claves, ajustes, vigilancias).
param(
    [string]$Destino = (Join-Path $env:LOCALAPPDATA 'EdgarEZ Sniper'),
    [switch]$SinAccesos,      # para pruebas: no crea accesos directos
    [switch]$Silencioso       # para pruebas: no muestra ventanas
)
$ErrorActionPreference = 'Stop'
$origen = $PSScriptRoot
Add-Type -AssemblyName PresentationFramework

function Aviso($texto, $icono = 'Information') {
    if (-not $Silencioso) { [void][System.Windows.MessageBox]::Show($texto, 'EdgarEZ Sniper', 'OK', $icono) } else { Write-Output $texto }
}

# 1) aviso de riesgo: hay que aceptarlo para instalar
if (-not $Silencioso) {
    $riesgo = [IO.File]::ReadAllText((Join-Path $origen 'AVISO_DE_RIESGO.txt'), [Text.Encoding]::UTF8)
    $r = [System.Windows.MessageBox]::Show($riesgo + "`n`n¿Acepta estas condiciones e instala el Sniper?", 'EdgarEZ Sniper · aviso de riesgo', 'YesNo', 'Warning')
    if ($r -ne 'Yes') { exit 1 }
}

# 2) si ya esta instalado y abierto, cerrarlo (actualizacion)
Get-Process Sniper -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($Destino) } | Stop-Process -Force
Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" |
    Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($Destino) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-Sleep -Milliseconds 800

# 3) copiar el programa (los datos del usuario no vienen en el paquete, asi que nunca se pisan)
New-Item -ItemType Directory -Force $Destino | Out-Null
$noCopiar = @('instalar.ps1', 'Instalar.cmd')
Get-ChildItem $origen | Where-Object { $noCopiar -notcontains $_.Name } | ForEach-Object {
    Copy-Item $_.FullName -Destination $Destino -Recurse -Force
}

# 4) config.json la primera vez, con una clave interna aleatoria (las claves de Bitunix se ponen luego en la pantalla)
$cfg = Join-Path $Destino 'sniper\config.json'
if (-not (Test-Path $cfg)) {
    $j = [IO.File]::ReadAllText((Join-Path $Destino 'sniper\config.ejemplo.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
    $j.clave = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
    $j.bitunix_api_key = ''
    $j.bitunix_api_secret = ''
    [IO.File]::WriteAllText($cfg, ($j | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))   # UTF-8 sin BOM (Python no acepta el BOM)
}

# 5) accesos directos: Escritorio y menu Inicio
if (-not $SinAccesos) {
    $sh = New-Object -ComObject WScript.Shell
    $menu = Join-Path ([Environment]::GetFolderPath('Programs')) 'EdgarEZ Sniper'
    New-Item -ItemType Directory -Force $menu | Out-Null
    $accesos = @(
        @{ Lugar = [Environment]::GetFolderPath('Desktop'); Nombre = 'EdgarEZ Sniper'; Destino = (Join-Path $Destino 'Sniper.exe') },
        @{ Lugar = $menu; Nombre = 'EdgarEZ Sniper'; Destino = (Join-Path $Destino 'Sniper.exe') },
        @{ Lugar = $menu; Nombre = 'TradingView para el Sniper'; Destino = (Join-Path $Destino 'TradingView_Sniper.cmd') },
        @{ Lugar = $menu; Nombre = 'Desinstalar EdgarEZ Sniper'; Destino = (Join-Path $Destino 'Desinstalar.cmd') }
    )
    foreach ($a in $accesos) {
        $l = $sh.CreateShortcut((Join-Path $a.Lugar ($a.Nombre + '.lnk')))
        $l.TargetPath = $a.Destino
        $l.WorkingDirectory = $Destino
        if ($a.Destino -like '*Sniper.exe') { $l.IconLocation = $a.Destino + ',0' }
        $l.Save()
    }
}

Aviso("EdgarEZ Sniper quedo instalado en:`n$Destino`n`nPasos:`n1) Abra 'TradingView para el Sniper' (menu Inicio) y cargue su grafico con el EZ TACTICO.`n2) Abra 'EdgarEZ Sniper'. En Ajustes ponga sus claves de Bitunix (solo trading, sin retiros).`n3) Siempre arranca en modo PRUEBA: practique antes de encender REAL.`n`nMas detalles en LEEME.txt.")
