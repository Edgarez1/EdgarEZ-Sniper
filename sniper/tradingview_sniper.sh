#!/usr/bin/env bash
# Abre TradingView Desktop (Linux o Mac) con el puerto de depuracion 9222 para que el Sniper pueda leer el EZ SNIPER.
# Si TradingView ya esta abierto sin el puerto, cierralo primero (o pulsa Conectar en el Sniper, que lo reinicia).
# Si no lo encuentra, di donde esta:   TV_RUTA=/ruta/a/tradingview ./tradingview_sniper.sh
#                                 o:   pon "tv_ruta" en config.json
set -euo pipefail
AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$AQUI"
PY="python3"
for c in "$AQUI/../python/bin/python3" "$AQUI/.venv/bin/python3"; do if [ -x "$c" ]; then PY="$c"; break; fi; done

EXE="$("$PY" - "${TV_RUTA:-}" <<'PY'
import json, sys
sys.path.insert(0, '.')
import sistema
extra = sys.argv[1] or None
if not extra:
    try:
        extra = json.load(open('config.json', encoding='utf-8')).get('tv_ruta')
    except Exception:
        pass
print(sistema.ruta_tv(extra) or '')
PY
)"
[ -n "$EXE" ] || { echo "No encontre TradingView Desktop. Instalalo (Mac: en Aplicaciones; Linux: snap / AppImage / .deb) o usa TV_RUTA=/ruta/al/programa"; exit 1; }
echo "Abriendo $EXE con el puerto 9222..."
nohup "$EXE" --remote-debugging-port=9222 >/dev/null 2>&1 &
