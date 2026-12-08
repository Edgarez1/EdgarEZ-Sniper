#!/usr/bin/env bash
# EdgarEZ Sniper · instalador para Linux (Ubuntu/Debian/Fedora con escritorio X11 o GNOME).
# Hace: entorno de Python, config.json, compila la pantalla (Flutter) y crea el acceso "Sniper" en el menu.
# Uso:   cd EdgarEZ-Sniper/sniper && ./instalar_linux.sh
# No usa sudo: si faltan paquetes del sistema te dice el comando exacto.
set -euo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UI="$AQUI/../sniper_ui"
ok()   { printf '\033[32m✔\033[0m %s\n' "$*"; }
aviso(){ printf '\033[33m!\033[0m %s\n' "$*"; }
falta(){ printf '\033[31m✘\033[0m %s\n' "$*"; exit 1; }

echo "== EdgarEZ Sniper · instalacion en Linux =="

# 1) Python 3.10 o mas (el motor usa solo la libreria estandar: no hay paquetes que instalar con pip)
command -v python3 >/dev/null || falta "Falta python3. Instalalo:  sudo apt install python3 python3-venv   (Fedora: sudo dnf install python3)"
python3 - <<'PY' || falta "Se necesita Python 3.10 o mas."
import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)
PY
ok "Python $(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')"

# 2) entorno virtual (la pantalla lo busca en sniper/.venv)
if [ ! -x "$AQUI/.venv/bin/python3" ]; then
  python3 -m venv "$AQUI/.venv" || falta "No pude crear el entorno. Instala:  sudo apt install python3-venv"
fi
ok "Entorno de Python en sniper/.venv"

# 3) config.json (las claves NO van aqui: se guardan desde la pantalla, en Ajustes)
if [ ! -f "$AQUI/config.json" ]; then
  cp "$AQUI/config.ejemplo.json" "$AQUI/config.json"
  chmod 600 "$AQUI/config.json"
  aviso "Cree config.json desde el ejemplo: revisalo (monedas permitidas, topes). Las claves de Bitunix se ponen en la pantalla."
else
  chmod 600 "$AQUI/config.json" || true
  ok "config.json ya existe"
fi

# 4) llavero para las claves (opcional: sin el, se guardan en un archivo privado con permisos 600)
if command -v secret-tool >/dev/null; then ok "Llavero del sistema disponible (secret-tool)"; else
  aviso "Sin llavero: las claves quedaran en sniper/claves.dat con permisos 600. Para usar el llavero:  sudo apt install libsecret-tools"; fi

# 4b) voz (opcional): el Sniper dice las señales en voz alta si hay un sintetizador
if command -v spd-say >/dev/null || command -v espeak-ng >/dev/null || command -v espeak >/dev/null; then ok "Voz disponible"; else
  aviso "Sin voz: el Sniper no hablara las señales. Para activarla:  sudo apt install speech-dispatcher   (o espeak-ng)"; fi

# 5) pantalla Flutter
if command -v flutter >/dev/null; then
  ( cd "$UI"
    flutter config --enable-linux-desktop >/dev/null
    flutter pub get >/dev/null
    flutter build linux --release ) || falta "No compile la pantalla. Revisa que esten los paquetes de compilacion (ver LINUX.md)."
  ok "Pantalla compilada"
else
  aviso "No encontre Flutter: sin el no se puede compilar la pantalla. Instalalo (https://docs.flutter.dev/get-started/install/linux) y vuelve a correr este script."
fi
BIN="$UI/build/linux/x64/release/bundle/sniper"

# 6) lanzadores
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"
cat > "$HOME/.local/bin/sniper" <<EOF
#!/usr/bin/env bash
# Abre la pantalla del Sniper (ella arranca el motor si no esta corriendo)
export SNIPER_CARPETA="$AQUI"
exec "$BIN" "\$@"
EOF
chmod +x "$HOME/.local/bin/sniper"
cat > "$HOME/.local/share/applications/edgarez-sniper.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Sniper
Comment=EdgarEZ Sniper - ejecutor del EZ SNIPER en Bitunix
Exec=$HOME/.local/bin/sniper
Terminal=false
Categories=Office;Finance;
EOF
chmod +x "$AQUI/tradingview_sniper.sh" 2>/dev/null || true
ok "Acceso 'Sniper' creado en el menu de aplicaciones (y el comando: sniper)"

echo
echo "Listo. Siguientes pasos:"
echo "  1) Abre TradingView con el puerto del Sniper:   $AQUI/tradingview_sniper.sh"
echo "  2) Abre 'Sniper' desde el menu. En Ajustes pon tus claves de Bitunix y marca que son SOLO de trading (sin retiros)."
echo "  3) En Bitunix, agrega la IP de este equipo a la clave de API (la pantalla te la muestra si la rechaza)."
echo "Siempre arranca en modo PRUEBA: el modo REAL se enciende a mano."
