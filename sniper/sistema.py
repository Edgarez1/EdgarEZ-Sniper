# EdgarEZ Sniper · partes que dependen del sistema operativo (Windows / Linux / Mac).
# El resto del motor no sabe en que sistema corre: pide estas funciones.
#   un_solo(nombre)        -> candado de "un solo vigilante" (mutex en Windows, flock en Linux)
#   tv_corriendo()         -> True si TradingView Desktop esta abierto
#   ruta_tv(extra)         -> ruta del programa de TradingView Desktop (o None)
#   abrir_tv(exe, puerto)  -> lo abre con el puerto de depuracion (el Sniper lo usa para leer el EZ SNIPER)
#   cerrar_tv()            -> cierre normal (guarda los graficos)
#   abrir_archivo(ruta)    -> lo abre con el programa del sistema
#   hotkey_soportado()     -> el atajo global (F8) solo existe en Windows
import base64, glob, json, os, signal, subprocess, sys, tempfile, threading
from pathlib import Path

WIN = sys.platform.startswith('win')
MAC = sys.platform == 'darwin'
SIN_VENTANA = 0x08000000                       # CREATE_NO_WINDOW (solo Windows)
_candado = []                                  # se queda vivo mientras corre el motor


# ---------------- un solo vigilante ----------------
def un_solo(nombre):
    """Devuelve algo verdadero si este proceso es el unico; None si ya hay otro corriendo."""
    if WIN:
        import ctypes
        h = ctypes.windll.kernel32.CreateMutexW(None, False, nombre)
        return h if ctypes.windll.kernel32.GetLastError() != 183 else None       # 183 = ya existe
    import fcntl
    base = os.environ.get('XDG_RUNTIME_DIR') or tempfile.gettempdir()
    f = open(os.path.join(base, nombre + '.lock'), 'w')
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        f.close()
        return None
    _candado.append(f)                                                               # el candado vive mientras viva el proceso
    return f


# ---------------- TradingView Desktop ----------------
def tv_corriendo():
    try:
        if WIN:
            r = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq TradingView.exe', '/NH'], capture_output=True, text=True,
                               creationflags=SIN_VENTANA, timeout=10)
            return 'TradingView.exe' in r.stdout
        return bool(_pids_tv())
    except Exception:
        return False


def _pids_tv():
    """Linux: procesos PRINCIPALES de TradingView Desktop, por el nombre exacto del programa.
    No cuenta zombis (ya terminaron), los hijos de Electron (--type=...) ni otros programas que solo mencionan la palabra
    (por ejemplo herramientas que llevan 'tradingview' en su nombre)."""
    if MAC:
        return _pids_tv_mac()
    r = subprocess.run(['pgrep', '-i', '-x', 'tradingview'], capture_output=True, text=True, timeout=10)
    out = []
    for x in r.stdout.split():
        if not x.isdigit():
            continue
        try:
            estado = Path('/proc/%s/stat' % x).read_text().rsplit(')', 1)[1].split()[0]
            linea = Path('/proc/%s/cmdline' % x).read_bytes().replace(b'\0', b' ').decode('utf-8', 'ignore')
        except (OSError, IndexError):
            continue
        if estado in ('Z', 'X'):          # zombi: ya murio, solo falta que su padre lo recoja
            continue
        if '--type=' in linea:            # proceso hijo de Electron (render, GPU...)
            continue
        out.append(int(x))
    return out


def _pids_tv_mac():
    """Mac: el proceso principal se llama exactamente "TradingView" (los ayudantes de Electron se llaman "TradingView Helper...")."""
    r = subprocess.run(['pgrep', '-x', 'TradingView'], capture_output=True, text=True, timeout=10)
    return [int(x) for x in r.stdout.split() if x.isdigit()]


def ruta_tv(extra=None):
    """Windows: la app de la Tienda. Linux: `extra` (config.json "tv_ruta"), luego los sitios habituales (deb/snap/AppImage)."""
    if WIN:
        try:
            r = subprocess.run(['powershell', '-NoProfile', '-Command', '(Get-AppxPackage *TradingView*).InstallLocation'],
                               capture_output=True, text=True, creationflags=SIN_VENTANA, timeout=20)
            carpeta = r.stdout.strip().splitlines()[0] if r.stdout.strip() else ''
            exe = os.path.join(carpeta, 'TradingView.exe')
            return exe if os.path.exists(exe) else None
        except Exception:
            return None
    home = str(Path.home())
    if MAC:
        for c in ([extra] if extra else []) + ['/Applications/TradingView.app/Contents/MacOS/TradingView',
                                               home + '/Applications/TradingView.app/Contents/MacOS/TradingView']:
            if c and os.path.isfile(c) and os.access(c, os.X_OK):
                return c
        return None
    candidatos = [extra] if extra else []
    candidatos += ['/opt/TradingView/tradingview', '/opt/tradingview/tradingview', '/snap/bin/tradingview', '/usr/bin/tradingview',
                   home + '/.local/bin/tradingview']
    candidatos += sorted(glob.glob(home + '/Applications/TradingView*.AppImage') + glob.glob(home + '/Descargas/TradingView*.AppImage')
                         + glob.glob(home + '/Downloads/TradingView*.AppImage') + glob.glob(home + '/TradingView*.AppImage'))
    for c in candidatos:
        if c and os.path.isfile(c) and os.access(c, os.X_OK):
            return c
    from shutil import which
    return which('tradingview')


def abrir_tv(exe, puerto, argumentos=()):
    cmd = [exe, '--remote-debugging-port=%d' % puerto] + list(argumentos)
    if WIN:
        subprocess.Popen(cmd, creationflags=0x00000008 | 0x00000200, close_fds=True)
    else:
        subprocess.Popen(cmd, start_new_session=True, close_fds=True, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def cerrar_tv():
    """Cierre normal (TradingView guarda los graficos al cerrarse)."""
    if WIN:
        subprocess.run(['taskkill', '/IM', 'TradingView.exe'], capture_output=True, creationflags=SIN_VENTANA)
        return
    for pid in _pids_tv():
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass


# ---------------- varios ----------------
def abrir_archivo(ruta):
    if WIN:
        os.startfile(str(ruta))
    elif MAC:
        subprocess.Popen(['open', str(ruta)], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        subprocess.Popen(['xdg-open', str(ruta)], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def hotkey_soportado():
    return WIN


# ---------------- voz ----------------
_voz_cola = threading.Lock()                   # las frases se dicen una tras otra, nunca encimadas
_voz_esperando = [0]


def hablar(partes):
    """Dice una frase en voz alta. partes = [('en'|'es', 'texto'), ...]: cada parte con la voz de ese idioma si esta instalada
    (Windows: voces de Microsoft; Linux: spd-say / espeak-ng, todo en una sola voz). No bloquea: corre en un hilo y,
    si ya hay varias frases esperando, descarta las nuevas para no acumular retraso."""
    if _voz_esperando[0] >= 3:
        return
    _voz_esperando[0] += 1
    threading.Thread(target=_decir, args=(list(partes),), daemon=True).start()


def _decir(partes):
    try:
        with _voz_cola:
            if WIN:
                _decir_windows(partes)
            elif MAC:
                _decir_mac(partes)
            else:
                _decir_linux(partes)
    except Exception:
        pass
    finally:
        _voz_esperando[0] -= 1


def _decir_windows(partes):
    if _decir_piper(' '.join(t for _, t in partes)):
        return
    def q(t):
        return "'" + t.replace("'", "''") + "'"
    trozos = '; '.join("$trozos += ,@(%s, %s)" % (q(idioma), q(texto)) for idioma, texto in partes)
    guion = (
        "Add-Type -AssemblyName System.Speech; $s = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
        "$vo = @{}; $vf = @{}; foreach ($v in $s.GetInstalledVoices()) { if ($v.Enabled) { $c = $v.VoiceInfo.Culture.TwoLetterISOLanguageName; "
        "if ((-not $vo.ContainsKey($c)) -or ($v.VoiceInfo.Gender -eq 'Female')) { if (-not $vf[$c]) { $vo[$c] = $v.VoiceInfo.Name; $vf[$c] = ($v.VoiceInfo.Gender -eq 'Female') } } } }; "
        "$trozos = @(); " + trozos + "; $pb = New-Object System.Speech.Synthesis.PromptBuilder; "
        "foreach ($t in $trozos) { $n = $vo[$t[0]]; if ($n) { $pb.StartVoice($n); $pb.AppendText($t[1]); $pb.EndVoice() } else { $pb.AppendText($t[1]) } }; "
        "$s.Speak($pb)")
    cod = base64.b64encode(guion.encode('utf-16-le')).decode()
    subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-EncodedCommand', cod], capture_output=True,
                   creationflags=SIN_VENTANA, timeout=40)


def _piper():
    """(ejecutable, modelo, velocidad) si Piper (voz neuronal, sin internet) y su voz estan en sniper/voces/; si no, None.
    config.json: "voz_modelo" (nombre del archivo .onnx sin extension, por defecto es_MX-claude-high) y "voz_velocidad" (1.0 normal,
    0.9 un poco mas lenta, 1.1 un poco mas rapida)."""
    base = Path(__file__).parent / 'voces'
    exe = base / 'piper' / 'piper' / ('piper.exe' if WIN else 'piper')
    try:
        cfg = json.loads((Path(__file__).parent / 'config.json').read_text(encoding='utf-8'))
    except Exception:
        cfg = {}
    modelo = base / 'modelos' / (str(cfg.get('voz_modelo') or 'es_MX-claude-high') + '.onnx')
    if not (exe.is_file() and modelo.is_file() and (WIN or os.access(exe, os.X_OK))):
        return None
    if WIN and cfg.get('voz_natural') is not True:
        return None                       # en Windows la voz natural se enciende a mano: config.json "voz_natural": true
    try:
        vel = min(2.0, max(0.5, float(cfg.get('voz_velocidad') or 1.0)))
    except (TypeError, ValueError):
        vel = 1.0
    return str(exe), str(modelo), vel


def _decir_piper(texto):
    """Habla con Piper. Devuelve True si pudo; si algo falla devuelve False y se usa la voz de respaldo (spd-say)."""
    from shutil import which
    cfg = _piper()
    reproductor = 'winsound' if WIN else (which('paplay') or which('aplay'))
    if not cfg or not reproductor:
        return False
    exe, modelo, vel = cfg
    fd, wav = tempfile.mkstemp(suffix='.wav', prefix='sniper_voz_')
    os.close(fd)
    try:
        r = subprocess.run([exe, '--model', modelo, '--length_scale', '%.2f' % (1.0 / vel), '--output_file', wav],
                           input=texto.encode('utf-8'), capture_output=True, timeout=40, creationflags=SIN_VENTANA if WIN else 0)
        if r.returncode != 0 or os.path.getsize(wav) < 1000:
            return False
        if WIN:
            import winsound
            winsound.PlaySound(wav, winsound.SND_FILENAME)
        else:
            subprocess.run([reproductor, wav], capture_output=True, timeout=40)
        return True
    except Exception:
        return False
    finally:
        try:
            os.remove(wav)
        except OSError:
            pass


def _decir_linux(partes):
    texto = ' '.join(t for _, t in partes)
    if _decir_piper(texto):
        return
    from shutil import which
    if which('spd-say'):
        subprocess.run(['spd-say', '--wait', '-l', 'es', texto], capture_output=True, timeout=40)
    elif which('espeak-ng'):
        subprocess.run(['espeak-ng', '-v', 'es', texto], capture_output=True, timeout=40)
    elif which('espeak'):
        subprocess.run(['espeak', '-v', 'es', texto], capture_output=True, timeout=40)


def _decir_mac(partes):
    """Mac: la voz del sistema (say). Usa una voz en español si esta instalada; si no, la de por defecto."""
    texto = ' '.join(t for _, t in partes)
    voz = None
    try:
        r = subprocess.run(['say', '-v', '?'], capture_output=True, text=True, timeout=10)
        for preferida in ('Paulina', 'Monica', 'Mónica', 'Juan', 'Jorge'):
            if any(l.split()[0] == preferida for l in r.stdout.splitlines() if l.strip()):
                voz = preferida
                break
        if not voz:
            voz = next((l.split()[0] for l in r.stdout.splitlines() if ' es_' in l), None)
    except Exception:
        pass
    subprocess.run(['say'] + (['-v', voz] if voz else []) + [texto], capture_output=True, timeout=40)
