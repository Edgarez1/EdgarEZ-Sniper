# EdgarEZ Sniper · desinstalador (lo lanza Desinstalar.cmd desde la carpeta instalada).
param([switch]$Silencioso, [switch]$BorrarDatos)
$ErrorActionPreference = 'Stop'
$dest = $PSScriptRoot
Add-Type -AssemblyName PresentationFramework

if (-not $Silencioso) {
    $r = [System.Windows.MessageBox]::Show("¿Desinstalar EdgarEZ Sniper de:`n$dest ?`n`nAntes de seguir, revise que no tenga operaciones abiertas vigiladas por el Sniper.", 'EdgarEZ Sniper', 'YesNo', 'Question')
    if ($r -ne 'Yes') { exit 1 }
    $b = [System.Windows.MessageBox]::Show("¿Borrar tambien sus datos (claves de Bitunix guardadas, ajustes, registro)?`n`nSi va a reinstalar, elija No.", 'EdgarEZ Sniper', 'YesNo', 'Question')
    $BorrarDatos = ($b -eq 'Yes')
}

# cerrar el Sniper y su motor
Get-Process Sniper -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($dest) } | Stop-Process -Force
Get-CimInstance Win32_Process -Filter "Name='pythonw.exe' OR Name='python.exe'" |
    Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($dest) } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-Sleep -Milliseconds 800

# accesos directos
Remove-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'EdgarEZ Sniper.lnk') -Force -ErrorAction SilentlyContinue
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'EdgarEZ Sniper') -Recurse -Force -ErrorAction SilentlyContinue

# archivos: el programa siempre; los datos solo si se pidio
$datos = @('config.json', 'claves.dat', 'ajustes.json', 'vigias.json', 'auto.json', 'pantalla.json', 'registro_app.jsonl', 'registro.jsonl', 'motor.token', 'movil.json', 'restringidas.json', 'monedas_extra.json', 'monedas_quitadas.json')
Get-ChildItem $dest | Where-Object { $_.Name -ne 'sniper' -and $_.Name -ne 'desinstalar.ps1' -and $_.Name -ne 'Desinstalar.cmd' } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
$sn = Join-Path $dest 'sniper'
if (Test-Path $sn) {
    Get-ChildItem $sn | Where-Object { $BorrarDatos -or ($datos -notcontains $_.Name) } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}
if ($BorrarDatos) {
    # la carpeta se borra al terminar (este script vive dentro de ella)
    Start-Process cmd.exe -ArgumentList '/c', "timeout /t 2 >nul & rmdir /s /q `"$dest`"" -WindowStyle Hidden
}
if (-not $Silencioso) {
    $txt = if ($BorrarDatos) { 'EdgarEZ Sniper se desinstalo y sus datos se borraron.' } else { "EdgarEZ Sniper se desinstalo. Sus datos quedaron en:`n$sn" }
    [void][System.Windows.MessageBox]::Show($txt, 'EdgarEZ Sniper', 'OK', 'Information')
}
