# EdgarEZ Sniper

Ejecutor de señales del indicador **EZ SNIPER** (TradingView) en **Bitunix** (futuros): apunta, calcula el tamaño por riesgo,
entra con stop y vigila la operacion (BE, parciales, cierre). Incluye app Android de control remoto.

## Descargar

Vaya a **[Releases](../../releases)** y descargue el paquete de su sistema:

| Sistema | Paquete | Instrucciones |
|---|---|---|
| Windows 10/11 | `EdgarEZ_Sniper_*.zip` (Windows) | `LEEME.txt` dentro del paquete |
| Mac (chip Apple o Intel, macOS 11+) | `EdgarEZ_Sniper_mac_*.zip` | `LEEME_MAC.txt` dentro del paquete |
| Linux (Ubuntu 22.04+ y similares) | `EdgarEZ_Sniper_linux_*.tar.gz` | `LEEME_LINUX.txt` dentro del paquete |
| Telefono Android | `Sniper_Android.apk` | seccion "APP DEL TELEFONO" del LEEME |

Necesita TradingView Desktop con el EZ SNIPER en el grafico y una clave de API de Bitunix **solo de trading (sin retiros)**.
El programa **siempre arranca en modo PRUEBA**; el modo REAL se enciende a mano.

## Novedades de la 2.9

- **Grafico de velas en el telefono**: "Confirmar entrada" muestra las velas de Bitunix con las entradas, el stop, los TP
  y el precio actual, en lugar de la tabla del indicador. La ultima vela se mueve en vivo. Con botones de temporalidad, de 1 minuto a 1 dia.
- **Ver en grande**: el grafico a pantalla completa, con letra grande y zoom (botones + y -, dos dedos o dos toques).
- En la PC la pantalla no cambia.

Para ver el grafico, actualice los dos: el Sniper de la PC y la app del telefono.

## Novedades de la 2.8

- **Vigilar una operacion abierta a mano**: el Sniper la adopta con su stop, BE, parciales y TP1. Antes le explica que va a hacer
  y pide confirmar. En la PC y en el telefono.
- **No entra si el grafico y Bitunix no coinciden** (mas de 1 % de diferencia en el precio).
- **Colchon del BE**: si el parcial no se pudo cobrar, o lo cobrado no alcanza para las comisiones, el stop sube un poco
  mas alla de la entrada (hasta 0.15 %) para ayudar a pagarlas.
- Las señales del escaner duran lo que dure su operacion, no unos minutos.

La app del telefono 2.8 necesita el Sniper 2.8 en la PC: actualice los dos.

## Novedades de la 2.7

- **Cerrar todas las posiciones** con un solo boton, en la PC y en el telefono (pide confirmar antes).
- **Las monedas siguen sus listas de TradingView**: las que agrega entran solas y las que quita salen.
  El automatico solo opera las que usted marca en Ajustes.
- Si Bitunix no permite una moneda en su zona, el Sniper se lo explica y deja de intentarlo.
- La barra de la ventana mediana responde bien a los toques.

## Seguridad

- Las claves de Bitunix se guardan cifradas en su propio equipo (Windows: proteccion de datos de Windows; Mac: Llavero;
  Linux: llavero del sistema). Nunca salen de su equipo ni pasan al telefono.
- La app del telefono se conecta a su PC solo por su red privada de Tailscale; no se abren puertos a internet.

## Aviso de riesgo

Operar futuros con apalancamiento puede hacerle perder todo el dinero de su cuenta. Este programa no es asesoria financiera
y se entrega "tal cual", sin garantia. Usted es el unico responsable de sus operaciones. Lea `instalador/AVISO_DE_RIESGO.txt`.

© 2026 EdgarEZ. Todos los derechos reservados. El codigo es visible para que cualquiera pueda revisar que es seguro;
no se permite copiarlo, modificarlo ni redistribuirlo sin permiso.
