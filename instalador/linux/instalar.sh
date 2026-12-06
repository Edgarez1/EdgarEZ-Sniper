#!/usr/bin/env bash
# EdgarEZ Sniper · instalador para Linux (paquete ya compilado: no hace falta Flutter).
# Uso:  descomprima el paquete y ejecute   ./instalar.sh
# Copia el programa a ~/.local/share/edgarez-sniper y crea el acceso "Sniper" en el menu. No usa sudo.
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DESTINO="$HOME/.local/share/edgarez-sniper"
ok()   { printf '\033[32m✔\033[0m %s\n' "$*"; }
aviso(){ printf '\033[33m!\033[0m %s\n' "$*"; }
falta(){ printf '\033[31m✘\033[0m %s\n' "$*"; exit 1; }

echo "== EdgarEZ Sniper · instalacion en Linux =="
echo
cat "$AQUI/AVISO_DE_RIESGO.txt" 2>/dev/null || true
echo
read -r -p "Escriba SI para aceptar el aviso de riesgo e instalar: " r
[ "$r" = "SI" ] || [ "$r" = "si" ] || { echo "Instalacion cancelada."; exit 1; }

# 1) Python 3.10 o mas (el motor usa solo la biblioteca estandar)
command -v python3 >/dev/null || falta "Falta python3. Instalelo:  sudo apt install python3   (Fedora: sudo dnf install python3)"
python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' || falta "Se necesita Python 3.10 o mas."
ok "Python $(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')"

# 2) copiar el programa (nunca se tocan config.json, claves ni vigilancias)
pkill -f "edgarez-sniper/sniper/motor.py" 2>/dev/null || true
pkill -x sniper 2>/dev/null || true
sleep 1
mkdir -p "$DESTINO/sniper" "$DESTINO/pantalla"
rm -rf "$DESTINO/pantalla"
cp -R "$AQUI/pantalla" "$DESTINO/pantalla"
cp -R "$AQUI"/sniper/* "$DESTINO/sniper/"
cp "$AQUI"/LEEME_LINUX.txt "$AQUI"/AVISO_DE_RIESGO.txt "$DESTINO/" 2>/dev/null || true
chmod +x "$DESTINO/pantalla/sniper" "$DESTINO/sniper/tradingview_sniper.sh"
ok "Programa copiado a $DESTINO"

# 3) config.json (las claves NO van aqui: se guardan desde la pantalla, en Ajustes)
if [ ! -f "$DESTINO/sniper/config.json" ]; then
  cp "$DESTINO/sniper/config.ejemplo.json" "$DESTINO/sniper/config.json"
fi
chmod 600 "$DESTINO/sniper/config.json"

# 4) accesos en el menu
APPS="$HOME/.local/share/applications"
mkdir -p "$APPS"
cat > "$APPS/edgarez-sniper.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=EdgarEZ Sniper
Exec="$DESTINO/pantalla/sniper"
Icon=$DESTINO/sniper/icono/sniper_256.png
Terminal=false
Categories=Finance;Office;
StartupWMClass=sniper
EOF
cat > "$APPS/edgarez-sniper-tradingview.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=TradingView para el Sniper
Exec="$DESTINO/sniper/tradingview_sniper.sh"
Icon=$DESTINO/sniper/icono/sniper_256.png
Terminal=false
Categories=Finance;Office;
EOF
ok "Accesos 'EdgarEZ Sniper' y 'TradingView para el Sniper' creados en el menu"

# 5) llavero para las claves (opcional)
if command -v secret-tool >/dev/null; then
  ok "Llavero del sistema disponible: las claves se guardan cifradas"
else
  aviso "Sin llavero: las claves se guardarian en un archivo privado SIN cifrar. Para cifrarlas instale:"
  aviso "  sudo apt install libsecret-tools      (Fedora: sudo dnf install libsecret)"
fi
# voz (opcional)
command -v spd-say >/dev/null || command -v espeak-ng >/dev/null || aviso "Sin voz: para que lea las señales en voz alta instale  sudo apt install speech-dispatcher"

echo
ok "Listo. Abra 'TradingView para el Sniper', cargue su grafico con el EZ TACTICO y luego abra 'EdgarEZ Sniper'."
