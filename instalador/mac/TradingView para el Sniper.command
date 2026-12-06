#!/bin/bash
# Abre TradingView Desktop con el puerto 9222 que usa el Sniper para leer el EZ TACTICO.
# Si TradingView ya estaba abierto sin el puerto, cierrelo antes (Cmd+Q) o pulse "Conectar" en el Sniper.
AQUI="$(cd "$(dirname "$0")" && pwd)"
exec "$AQUI/sniper/tradingview_sniper.sh"
