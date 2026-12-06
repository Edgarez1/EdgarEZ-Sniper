#!/bin/bash
# EdgarEZ Sniper · instalador para Mac (doble clic; la primera vez: clic derecho > Abrir).
# Copia el programa a ~/Applications/EdgarEZ Sniper, prepara el Python que trae el paquete y crea config.json.
# Sus claves, ajustes y vigilancias se conservan al actualizar.
set -euo pipefail
AQUI="$(cd "$(dirname "$0")" && pwd)"
DESTINO="$HOME/Applications/EdgarEZ Sniper"

echo "== EdgarEZ Sniper · instalacion en Mac =="
echo
cat "$AQUI/AVISO_DE_RIESGO.txt" 2>/dev/null || true
echo
read -r -p "Escriba SI para aceptar el aviso de riesgo e instalar: " r
[ "$r" = "SI" ] || [ "$r" = "si" ] || { echo "Instalacion cancelada."; exit 1; }

# el motor no puede estar corriendo mientras se reemplazan sus archivos
pkill -f "EdgarEZ Sniper/sniper/motor.py" 2>/dev/null || true
pkill -x Sniper 2>/dev/null || true
sleep 1

mkdir -p "$DESTINO/sniper"
# programa (la pantalla y el motor); nunca se tocan config.json, claves ni vigilancias
rm -rf "$DESTINO/Sniper.app"
cp -R "$AQUI/Sniper.app" "$DESTINO/"
for f in "$AQUI"/sniper/*; do
  cp -R "$f" "$DESTINO/sniper/"
done

# Python propio (segun el procesador de este Mac)
ARQ="$(uname -m)"
case "$ARQ" in
  arm64) PYTGZ="$AQUI/python/python-arm64.tar.gz" ;;
  *)     PYTGZ="$AQUI/python/python-x86_64.tar.gz" ;;
esac
rm -rf "$DESTINO/python"
mkdir -p "$DESTINO/python"
tar -xzf "$PYTGZ" -C "$DESTINO/python" --strip-components 1
"$DESTINO/python/bin/python3" -c "import sys; print('Python', sys.version.split()[0], 'listo')"

# config.json desde el ejemplo (las claves de Bitunix se ponen en la pantalla, en Ajustes)
if [ ! -f "$DESTINO/sniper/config.json" ]; then
  cp "$DESTINO/sniper/config.ejemplo.json" "$DESTINO/sniper/config.json"
fi
chmod 600 "$DESTINO/sniper/config.json"
chmod +x "$DESTINO/sniper/tradingview_sniper.sh"

# acceso para abrir TradingView con el puerto que usa el Sniper
cp "$AQUI/TradingView para el Sniper.command" "$DESTINO/"
chmod +x "$DESTINO/TradingView para el Sniper.command"
cp "$AQUI/LEEME_MAC.txt" "$AQUI/AVISO_DE_RIESGO.txt" "$DESTINO/" 2>/dev/null || true

# quitar la marca de "descargado de internet" (si no, macOS bloquea el programa sin firma de Apple)
xattr -dr com.apple.quarantine "$DESTINO" 2>/dev/null || true

echo
echo "Listo. Instalado en: $DESTINO"
echo "1) Abra 'TradingView para el Sniper' (en esa carpeta) y cargue su grafico con el EZ TACTICO."
echo "2) Abra Sniper.app (en esa carpeta, o busquelo con Spotlight: Cmd+Espacio, 'Sniper')."
open "$DESTINO"
