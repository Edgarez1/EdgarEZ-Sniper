# EdgarEZ Sniper en Linux

> **Para usarlo no hace falta compilar:** descargue el paquete ya listo `EdgarEZ_Sniper_linux_*.tar.gz` de la seccion
> *Releases* y siga su `LEEME_LINUX.txt`. Esta guia es para compilar el programa desde el codigo.

Estado: **preparado, sin probar en Linux todavia** (se desarrollo y se usa en Windows). El motor es Python con solo la libreria estandar;
la pantalla es Flutter. Lo que depende del sistema esta separado en `sistema.py` (TradingView, candado de "un solo vigilante", abrir
archivos) y `claves.py` (donde se guardan las claves).

## Lo que cambia respecto a Windows

| Cosa | Windows | Linux |
|---|---|---|
| Un solo vigilante | mutex de Windows | candado `flock` en `$XDG_RUNTIME_DIR` |
| Claves de Bitunix | cifradas con DPAPI | llavero del sistema (`secret-tool`); si no hay, archivo `claves.dat` con permisos 600 (**sin cifrar**) |
| TradingView Desktop | app de la Tienda de Microsoft | `.deb` / snap / AppImage (ver abajo) |
| Atajo global F8 | si | **no**: se usa el boton Apuntar de la pantalla |
| Voz al salir una señal | voces de Windows (Sabina en español, Zira en inglés) | `spd-say` o `espeak-ng` (una sola voz, en español) |
| Ventana | siempre encima, sin marco | igual en **X11**; en **Wayland** algunas funciones (siempre encima, posicion) no las respeta el escritorio: usa una sesion X11 |

## Requisitos

- Ubuntu 22.04+ / Debian 12+ / Fedora 38+ (escritorio con X11 o GNOME).
- `python3` 3.10 o mas y `python3-venv`.
- Flutter (para compilar la pantalla): https://docs.flutter.dev/get-started/install/linux
- Paquetes de compilacion de Flutter para Linux:
  `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-12-dev`
- Opcional, para guardar las claves en el llavero: `sudo apt install libsecret-tools`
- Opcional, para que el Sniper **hable** cuando sale una señal ("Long en A P R, cinco minutos, tres de tres"):
  `sudo apt install speech-dispatcher` (o `espeak-ng`). Se apaga en Ajustes > Escaner de señales.
- TradingView Desktop (el Sniper lee el EZ SNIPER desde el, por el puerto de depuracion 9222).

## Instalar

```bash
git clone <direccion de este repositorio> EdgarEZ-Sniper     # o copia la carpeta del proyecto
cd EdgarEZ-Sniper/sniper
./instalar_linux.sh
```

El instalador crea `sniper/.venv`, copia `config.ejemplo.json` a `config.json`, compila la pantalla y crea el acceso **Sniper** en el
menu (y el comando `sniper`). No usa `sudo`: si falta algo, te dice el comando.

## Primer uso

1. Abre TradingView con el puerto del Sniper: `./tradingview_sniper.sh`
   (si lo instalaste en un sitio raro: `TV_RUTA=/ruta/al/programa ./tradingview_sniper.sh`, o pon `"tv_ruta"` en `config.json`).
   Si es un AppImage y no abre por permisos de sandbox, pon `"tv_argumentos": ["--no-sandbox"]` en `config.json`.
2. Abre tu grafico con el **EZ SNIPER** (el escaner lo lee de ahi) e inicia sesion en TradingView.
3. Abre **Sniper** desde el menu. En **Ajustes** pon las claves de Bitunix (permiso de **solo trading, sin retiros**) y marca la casilla.
4. En Bitunix agrega la **IP publica** de este equipo a la clave de API. Si la rechaza, la pantalla te muestra la IP.
5. Siempre arranca en **modo PRUEBA**. Antes de encender REAL, prueba el flujo completo: Apuntar -> Confirmar -> resultado simulado.

## Que revisar la primera vez (no esta probado en Linux)

- Que la pantalla abra sin marco y se pueda arrastrar desde la barra de los tres puntos.
- Que el motor arranque solo al abrir la pantalla (`ps aux | grep motor.py`). Si no, arrancalo a mano:
  `cd sniper && .venv/bin/python3 motor.py`.
- Que **Conectar TradingView** detecte el puerto 9222 y el escaner empiece a mostrar monedas.
- Que Ajustes > Claves guarde y lea las claves (`Probar conexion`).
- Que la **voz** funcione: `spd-say -l es "prueba"` debe sonar. Si no suena, instala `speech-dispatcher` o `espeak-ng`.
  En Linux dice todo en una sola voz (no separa "Long"/"Short" en ingles como en Windows).
- Que `Probar conexion` no diga "IP no permitida" (cambia la IP en Bitunix si es la primera vez en este equipo).

## Voz natural con Piper (opcional, sin internet)

`spd-say`/`espeak-ng` suenan robóticos. Con **Piper** (voz neuronal) el Sniper habla como una persona. Si Piper no está, el Sniper usa `spd-say` solo.

1. Descarga el programa: `piper_linux_x86_64.tar.gz` de https://github.com/rhasspy/piper/releases (versión 2023.11.14-2, 25 MB) y ábrelo dentro de `sniper/voces/piper/` (debe quedar `sniper/voces/piper/piper/piper`).
2. Descarga una voz de https://huggingface.co/rhasspy/piper-voices/tree/main/es (los dos archivos `.onnx` y `.onnx.json`, ~60 MB) a `sniper/voces/modelos/`.
   La recomendada es `es_MX-claude-high` (México, calidad alta). Otra opción: `es_MX-ald-medium`.
3. Opcional, en `config.json`: `"voz_modelo": "es_MX-claude-high"` y `"voz_velocidad": 1.0` (0.9 más lenta, 1.1 más rápida).
4. Reinicia el motor. Prueba rápida: `sniper/.venv/bin/python3 -c "import sistema; sistema.hablar([('es','Hola')])"` desde la carpeta `sniper`.

La carpeta `voces/` está fuera de Git (pesa ~150 MB).

## Motor como servicio (opcional)

Para que el motor arranque con tu sesion aunque no abras la pantalla: copia `sniper-motor.service` a `~/.config/systemd/user/`,
ajusta la ruta de `WorkingDirectory` y ejecuta:

```bash
systemctl --user daemon-reload
systemctl --user enable --now sniper-motor.service
```

Importante: **solo puede haber un motor** (el candado lo impide). Si usas el servicio, la pantalla se conecta al que ya corre.

## Mismo equipo, dos sistemas

Las **vigilancias** (`vigias.json`) y los **ajustes** (`ajustes.json`) estan en la carpeta `sniper/` y no se comparten entre equipos.
Si pasas de Windows a Linux con operaciones abiertas, **cierralas o revisalas a mano antes**: el motor nuevo no sabe de ellas.

## Seguridad

- `config.json`, `claves.dat`, `motor.token`, `vigias.json` y `ajustes.json` quedan **fuera de Git** (`.gitignore`).
- Sin llavero, `claves.dat` es un archivo legible por tu usuario: protege el disco con cifrado de disco y no lo copies.
- La clave de Bitunix **no debe tener permiso de retiro**. El motor solo escucha en `127.0.0.1`.
