# Guarda las claves de API de Bitunix fuera de config.json.
#   Windows: CIFRADAS con la proteccion de datos de Windows (DPAPI). Solo las puede descifrar este mismo usuario de Windows en este
#            mismo equipo: copiar el archivo a otra PC o a otro usuario no sirve.
#   Linux:   en el llavero del sistema (GNOME Keyring / KWallet, con `secret-tool`) si esta disponible; si no, en un archivo
#            privado con permisos 600 (solo el usuario lo puede leer; NO va cifrado: proteja el disco con cifrado de disco).
#   Mac:     en el Llavero de macOS (comando `security`); si no se puede, en el mismo archivo privado que Linux.
import base64, json, subprocess, sys
from pathlib import Path

ARCHIVO = Path(__file__).parent / 'claves.dat'
WIN = sys.platform.startswith('win')
MAC = sys.platform == 'darwin'
SERVICIO = 'edgarez-sniper'


# ======================= Windows: DPAPI =======================
if WIN:
    import ctypes
    from ctypes import wintypes as wt

    class _BLOB(ctypes.Structure):
        _fields_ = [('cbData', wt.DWORD), ('pbData', ctypes.POINTER(ctypes.c_char))]

    _crypt = ctypes.windll.crypt32
    _crypt.CryptProtectData.argtypes = [ctypes.POINTER(_BLOB), wt.LPCWSTR, ctypes.POINTER(_BLOB), ctypes.c_void_p, ctypes.c_void_p, wt.DWORD, ctypes.POINTER(_BLOB)]
    _crypt.CryptProtectData.restype = wt.BOOL
    _crypt.CryptUnprotectData.argtypes = [ctypes.POINTER(_BLOB), ctypes.c_void_p, ctypes.POINTER(_BLOB), ctypes.c_void_p, ctypes.c_void_p, wt.DWORD, ctypes.POINTER(_BLOB)]
    _crypt.CryptUnprotectData.restype = wt.BOOL
    _ctypes_free = ctypes.windll.kernel32.LocalFree
    _ctypes_free.argtypes = [ctypes.c_void_p]

    def _blob(datos):
        buf = ctypes.create_string_buffer(datos, len(datos))
        return _BLOB(len(datos), ctypes.cast(buf, ctypes.POINTER(ctypes.c_char))), buf

    def _cifrar(datos):
        entrada, _buf = _blob(datos)
        salida = _BLOB()
        if not _crypt.CryptProtectData(ctypes.byref(entrada), 'EdgarEZ Sniper', None, None, None, 0, ctypes.byref(salida)):
            raise OSError('Windows no pudo cifrar las claves')
        try:
            return ctypes.string_at(salida.pbData, salida.cbData)
        finally:
            _ctypes_free(salida.pbData)

    def _descifrar(datos):
        entrada, _buf = _blob(datos)
        salida = _BLOB()
        if not _crypt.CryptUnprotectData(ctypes.byref(entrada), None, None, None, None, 0, ctypes.byref(salida)):
            raise OSError('Windows no pudo descifrar las claves (otro usuario o equipo)')
        try:
            return ctypes.string_at(salida.pbData, salida.cbData)
        finally:
            _ctypes_free(salida.pbData)

    def _guardar(datos):
        ARCHIVO.write_bytes(_cifrar(datos))

    def _leer():
        return _descifrar(ARCHIVO.read_bytes())

    def _borrar():
        pass


# ======================= Mac: Llavero de macOS =======================
elif MAC:
    import os

    _MARCA_LLAVERO = b'llavero-mac'
    _MARCA_ARCHIVO = b'F1:'
    _CUENTA = 'claves'

    def _guardar(datos):
        # por la entrada estandar (security -i), asi el secreto no aparece en la lista de procesos
        cod = base64.b64encode(datos).decode()
        orden = 'add-generic-password -U -s %s -a %s -l "EdgarEZ Sniper (Bitunix)" -w %s\n' % (SERVICIO, _CUENTA, cod)
        try:
            r = subprocess.run(['security', '-i'], input=orden.encode(), capture_output=True, timeout=20)
            ok = r.returncode == 0 and b'rror' not in r.stderr + r.stdout
        except Exception:
            ok = False
        if ok:
            ARCHIVO.write_bytes(_MARCA_LLAVERO)
        else:
            ARCHIVO.write_bytes(_MARCA_ARCHIVO + base64.b64encode(datos))
        os.chmod(ARCHIVO, 0o600)

    def _leer():
        crudo = ARCHIVO.read_bytes()
        if crudo == _MARCA_LLAVERO:
            r = subprocess.run(['security', 'find-generic-password', '-s', SERVICIO, '-a', _CUENTA, '-w'], capture_output=True, timeout=30)
            if r.returncode != 0 or not r.stdout.strip():
                raise OSError('El Llavero de macOS no devolvio las claves')
            return base64.b64decode(r.stdout.strip())
        if crudo.startswith(_MARCA_ARCHIVO):
            return base64.b64decode(crudo[len(_MARCA_ARCHIVO):])
        raise OSError('Formato de claves desconocido')

    def _borrar():
        try:
            if ARCHIVO.read_bytes() == _MARCA_LLAVERO:
                subprocess.run(['security', 'delete-generic-password', '-s', SERVICIO, '-a', _CUENTA], capture_output=True, timeout=20)
        except Exception:
            pass


# ======================= Linux: llavero o archivo privado =======================
else:
    import os
    from shutil import which

    _MARCA_LLAVERO = b'secret-tool'
    _MARCA_ARCHIVO = b'F1:'

    def _llavero_ok():
        if not which('secret-tool'):
            return False
        try:                                                    # sin servicio de llavero (servidor sin sesion grafica) esto falla
            subprocess.run(['secret-tool', 'lookup', 'service', SERVICIO, 'prueba', 'x'], capture_output=True, timeout=8)
            return True
        except Exception:
            return False

    def _guardar(datos):
        if _llavero_ok():
            r = subprocess.run(['secret-tool', 'store', '--label=EdgarEZ Sniper (Bitunix)', 'service', SERVICIO, 'tipo', 'claves'],
                               input=datos, capture_output=True, timeout=20)
            if r.returncode == 0:
                ARCHIVO.write_bytes(_MARCA_LLAVERO)
                os.chmod(ARCHIVO, 0o600)
                return
        ARCHIVO.write_bytes(_MARCA_ARCHIVO + base64.b64encode(datos))
        os.chmod(ARCHIVO, 0o600)

    def _leer():
        crudo = ARCHIVO.read_bytes()
        if crudo == _MARCA_LLAVERO:
            r = subprocess.run(['secret-tool', 'lookup', 'service', SERVICIO, 'tipo', 'claves'], capture_output=True, timeout=20)
            if r.returncode != 0 or not r.stdout:
                raise OSError('El llavero no devolvio las claves')
            return r.stdout
        if crudo.startswith(_MARCA_ARCHIVO):
            return base64.b64decode(crudo[len(_MARCA_ARCHIVO):])
        raise OSError('Formato de claves desconocido')

    def _borrar():
        try:
            if ARCHIVO.read_bytes() == _MARCA_LLAVERO:
                subprocess.run(['secret-tool', 'clear', 'service', SERVICIO, 'tipo', 'claves'], capture_output=True, timeout=20)
        except Exception:
            pass


# ======================= comun =======================
def existe():
    return ARCHIVO.exists()


def sin_cifrar():
    """True si las claves estan en el archivo privado de Linux/Mac (solo codificadas, NO cifradas: sin llavero del sistema)."""
    if WIN or not ARCHIVO.exists():
        return False
    try:
        return ARCHIVO.read_bytes().startswith(_MARCA_ARCHIVO)
    except OSError:
        return False


def guardar(api_key, api_secret):
    _guardar(json.dumps({'k': api_key.strip(), 's': api_secret.strip()}).encode('utf-8'))


def leer():
    """(api_key, api_secret) o None si no hay claves guardadas o no se pueden leer."""
    if not ARCHIVO.exists():
        return None
    try:
        d = json.loads(_leer().decode('utf-8'))
        return d['k'], d['s']
    except Exception:
        return None


def borrar():
    if ARCHIVO.exists():
        _borrar()
        ARCHIVO.unlink()
