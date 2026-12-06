@echo off
rem Abre TradingView Desktop con el puerto 9222 para que el Sniper pueda leer el EZ TACTICO.
rem Si TradingView ya esta abierto sin el puerto, cierrelo primero (o pulse Conectar en el Sniper, que lo reinicia).
powershell -NoProfile -Command "$p = (Get-AppxPackage *TradingView*).InstallLocation; if (-not $p) { Write-Host 'No encontre TradingView Desktop. Instalelo desde la Microsoft Store.'; pause; exit 1 }; Start-Process -FilePath (Join-Path $p 'TradingView.exe') -ArgumentList '--remote-debugging-port=9222'"
