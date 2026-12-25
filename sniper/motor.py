# EdgarEZ Sniper · MOTOR
# Toda la logica del Sniper sin ventanas: Bitunix (saldo, ordenes, SL), TradingView (panel del EZ SNIPER, alertas, ajustes),
# el vigilante (BE, parcial, limites), las claves cifradas y el atajo F8. La pantalla (Flutter, carpeta sniper_ui) le habla
# por HTTP en 127.0.0.1 con una clave de sesion (motor.token). El motor sigue vigilando aunque se cierre la pantalla.
import atexit, calendar, concurrent.futures, json, math, os, re, secrets, signal, subprocess, sys, threading, time, traceback, urllib.request, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

AQUI = Path(__file__).parent
sys.path.insert(0, str(AQUI))
import cdp, claves, servidor, sistema   # noqa: E402
from bitunix import Bitunix, _hora_ms  # noqa: E402

VERSION = '2.0'
PUERTO = 8790
REGISTRO = AQUI / 'registro_app.jsonl'
VIDA = AQUI / 'vida_motor.log'       # cuando arranca y como termina el motor (para saber por que se cerro)
LATIDO = AQUI / 'latido.txt'          # el motor lo reescribe cada 30 s: su hora es la ultima vez que estuvo vivo
VIGIAS = AQUI / 'vigias.json'
AJUSTES = AQUI / 'ajustes.json'
MONEDAS_EXTRA = AQUI / 'monedas_extra.json'   # monedas que el Sniper agrego solo desde las listas de TradingView; las de config.json no se tocan
MONEDAS_QUITADAS = AQUI / 'monedas_quitadas.json'   # monedas que el usuario saco de sus listas de TradingView; si la vuelve a poner en una lista, regresa
LISTAS_CADA_S = 300                            # cada cuanto lee sus listas de TradingView
RESTRINGIDAS = AQUI / 'restringidas.json'     # monedas que Bitunix rechazo por zona (code=300108): simbolo -> hora del ultimo rechazo
RESTRINGIDA_DIAS = 7                           # cuantos dias se recuerda el rechazo antes de volver a intentar
TOKEN = AQUI / 'motor.token'
# Telefono (app Android): entra solo por la red privada Tailscale, con una clave propia que no cambia al reiniciar el motor.
MOVIL = AQUI / 'movil.json'           # {"activo": bool, "token": "..."}  (ignorado por git)
PUERTO_MOVIL = 8791
MOVIL_PROHIBIDO = ('/claves', '/registro', '/apagar')   # desde el telefono no se tocan las claves ni se apaga el motor
AJ_DEF = dict(be_r=1.0, parcial_pct=25.0,
              be_colchon_pct=0.15,   # si el parcial del BE no se cobro: el stop sube este % mas alla de la entrada para pagar comisiones (0 = apagado)
              com_taker_pct=0.06,   # comision de Bitunix a mercado (%), para estimar si el parcial del BE paga las comisiones
              com_maker_pct=0.02,   # comision de Bitunix con orden limite (%)
              cancelar_limites=True, tp1_extra=False, modo_pos='auto', manejo='B',
              aviso_capital_veces=3.0, aviso_riesgo_pct=25.0, aviso_precio_pct=3.0, atajo='F8', ack_solo_trading=False,
              max_dif_grafico_pct=1.0,   # si el precio del grafico y el de Bitunix difieren mas que esto (%), no se puede disparar
              tv_sin_preguntar=False, voz=True, escaner=True, escaner_pts=[2, 3],
              escaner_tfs=['3m', '5m', '15m', '1h', '4h', '8h', '1d'],
              # automatico: entra solo en las monedas marcadas cuando el escaner confirma una señal
              be_stop='LAST_PRICE', tp_limite=True, parcial_maker=True, parcial_maker_espera_s=120, tp1_regla=True, tp1_parcial_pct=25.0, tp1_sl_frac=0.5, auto_win_min=50, auto_win_n=5, auto=False, auto_monedas=[], auto_tfs=['3m', '5m', '15m'], auto_pts=[3], auto_max_abiertas=3,
              auto_perdida_dia=6.0, auto_dist_pct=1.0,
              # escaner: solo avisa de monedas cuyo EZ SNIPER gana al menos esto en ESTADISTICAS (R total neto) en esa temporalidad;
              # 0 = sin filtro. Para leerlo, la señal se confirma con un calculo de escaner_min_r_velas velas (como el grafico).
              escaner_min_r=0.0, escaner_min_r_velas=12000)
AUTO = AQUI / 'auto.json'
TFS_SNIPER = ['1m', '3m', '5m', '15m', '1h', '4h', '8h', '1d']
TF_RES = {'1m': '1', '3m': '3', '5m': '5', '15m': '15', '30m': '30', '1h': '60', '2h': '120', '4h': '240', '8h': '480',
          '1d': 'D', '1D': 'D'}
TF_MIN = {'1m': 1, '3m': 3, '5m': 5, '15m': 15, '30m': 30, '1h': 60, '2h': 120, '4h': 240, '8h': 480, '1d': 1440}
# grafico del telefono: con que velas mas finas (de mayor a menor) se arma la vela que todavia no cierra
VELAS_PIEZAS = {'1m': (), '3m': ('1m',), '5m': ('1m',), '15m': ('1m',), '30m': ('15m', '1m'), '1h': ('15m', '1m'), '2h': ('15m', '1m'),
                '4h': ('15m', '1m'), '8h': ('15m', '1m'), '1d': ('1h', '15m', '1m')}
ESC_HEAP_MAX_MB = 2500     # red de seguridad: si aun asi la pestaña del grafico pasa de esta memoria JS (limite de TradingView: 4096), se recarga
VIGIA_CADA_S = 1.0         # el vigilante mira posiciones y precio cada segundo (un toque del BE que vuelve atras no se escapa)
MANUAL_CADA_S = 10         # cada cuanto revisa si usted toco la operacion a mano en Bitunix
MANUAL_CONFIRMA = 2        # lecturas seguidas que deben coincidir antes de soltarla (evita falsas alarmas)
MANUAL_GRACIA_S = 30       # tras ver la posicion por primera vez no revisa nada (Bitunix tarda en colocar el stop)
MAX_VELAS_NUEVA = 3        # una señal solo es "nueva" si su etiqueta nacio hace 3 velas o menos de su temporalidad
VIDA_MAX_MIN = 30           # vigencia de una señal solo para el automatico y para no repetir avisos: max 30 min (ni mas de 3 velas de su temporalidad)
SENAL_SIN_VER_MIN = 15      # si el escaner lleva mas que esto sin poder revisar una señal, no se muestra (no se sabe si sigue viva)
ESCANER_JS = AQUI / 'escaner.js'
SIN_VENTANA = sistema.SIN_VENTANA


# ---------------- utilidades ----------------
def fmt(x, dec=8):
    s = '%.*f' % (dec, x)
    if '.' in s:                      # solo se quitan ceros de los decimales (100 no debe volverse 1)
        s = s.rstrip('0').rstrip('.')
    return s if s else '0'


def miles(x, dec):
    s = '{:,.{d}f}'.format(x, d=dec)
    return s.replace(',', '_').replace('.', ',').replace('_', '.')


def abajo(x, dec):
    f = 10 ** dec
    return math.floor(x * f + 1e-9) / f


def pct_colchon_cobrado(avg, largo, qty0, cant, px_parcial, resto, taker_pct, maker_pct, tope_pct):
    """% que debe subir el stop mas alla de la entrada para que, si el resto sale en el stop, la operacion no pierda por comisiones,
    sabiendo que el parcial del BE si se cobro. Estima entradas y salida del resto a mercado y el parcial como maker.
    Devuelve 0 si la ganancia del parcial ya cubre las comisiones; nunca mas que tope_pct."""
    try:
        avg, qty0, cant, px_parcial, resto = float(avg), float(qty0), float(cant), float(px_parcial), float(resto)
        taker_pct, maker_pct, tope_pct = float(taker_pct), float(maker_pct), float(tope_pct)
        s = 1 if largo else -1
        ganancia = cant * (px_parcial - avg) * s
        comisiones = taker_pct / 100.0 * avg * qty0 + maker_pct / 100.0 * px_parcial * cant + taker_pct / 100.0 * avg * resto
        falta = comisiones - ganancia
        if falta <= 0 or resto <= 0 or avg <= 0:
            return 0.0
        pct = falta / resto / avg * 100.0 * 1.1            # 10 % de margen
        return min(pct, tope_pct) if tope_pct > 0 else 0.0
    except (TypeError, ValueError, ZeroDivisionError):
        return 0.0


def anotar(tipo, datos):
    try:
        with REGISTRO.open('a', encoding='utf-8') as f:
            f.write(json.dumps(dict(hora=time.strftime('%Y-%m-%d %H:%M:%S'), tipo=tipo, **datos), ensure_ascii=False) + '\n')
    except OSError:
        pass


def vida(texto):
    try:
        with VIDA.open('a', encoding='utf-8') as f:
            f.write('%s  %s\n' % (time.strftime('%Y-%m-%d %H:%M:%S'), texto))
        if VIDA.stat().st_size > 200000:                       # no crece sin fin: se queda con las ultimas 300 lineas
            lineas = VIDA.read_text(encoding='utf-8', errors='replace').splitlines()[-300:]
            VIDA.write_text('\n'.join(lineas) + '\n', encoding='utf-8')
    except OSError:
        pass


def _quien_me_lanzo():
    """Nombre del proceso que lanzo este motor (la ventana del Sniper, un acceso directo...), para el registro de vida."""
    try:
        pp = os.getppid()
        if sys.platform.startswith('win'):
            out = subprocess.run(['tasklist', '/FI', 'PID eq %d' % pp, '/FO', 'CSV', '/NH'], capture_output=True, text=True,
                                 timeout=5, creationflags=0x08000000).stdout.strip()
            nombre = out.split('","')[0].strip('"') if out.startswith('"') else 'ya no existe'
        elif sys.platform == 'darwin':
            nombre = os.path.basename(subprocess.run(['ps', '-p', str(pp), '-o', 'comm='], capture_output=True, text=True,
                                                     timeout=5).stdout.strip()) or 'ya no existe'
        else:
            nombre = Path('/proc/%d/comm' % pp).read_text().strip()
        return '%s (pid %d)' % (nombre, pp)
    except Exception:
        return 'desconocido'


def un_solo_vigilante():
    """Solo puede haber UN programa vigilando (el motor o el Sniper viejo en Tkinter): si no, el BE se haria dos veces."""
    return sistema.un_solo('EdgarEZ_Sniper_Vigilante')


class Motor:
    def __init__(self):
        self.cfg = servidor.cargar_config()
        self.cfg['simbolos_permitidos'] = self._unir_permitidas(self.cfg['simbolos_permitidos'])
        self.b = Bitunix.desde_config()
        self.aj = dict(AJ_DEF)
        try:
            guardado = json.loads(AJUSTES.read_text(encoding='utf-8'))
            self.aj.update(guardado)
            for lista, minimo in (('escaner_pts', 'escaner_min_pts'), ('auto_pts', 'auto_min_pts')):
                if lista not in guardado and minimo in guardado:          # antes era "puntos minimos"; ahora se eligen 2/3 y/o 3/3
                    self.aj[lista] = [p for p in (2, 3) if p >= int(guardado[minimo])]
        except Exception:
            pass
        try:
            self.vigias = json.loads(VIGIAS.read_text(encoding='utf-8'))
        except Exception:
            self.vigias = {}
        self.lock = threading.RLock()
        try:
            self.restringidas = {str(k): float(v) for k, v in json.loads(RESTRINGIDAS.read_text(encoding='utf-8')).items()}
        except Exception:
            self.restringidas = {}
        self.real = False
        self.modo_pos = None
        self.disponible = None
        self.posiciones = []
        self.conexion = ('conectando', '')          # estado de Bitunix: ok / ip / error
        self.tv = dict(estado='conectando', alertas=0, indicador='', flash=None, flash_hasta=0, radar=None)
        self.eventos, self.seq = [], 0
        # avisos para el telefono (notificaciones con la app cerrada): /avisos espera hasta que haya algo nuevo
        self.avisos, self.aviso_seq, self.aviso_cv = [], 0, threading.Condition()
        self.arranque = secrets.token_hex(4)
        self._pos_previas, self._vig_previas = None, {}
        self.planes, self.resultados = {}, {}
        # grafico de 'Confirmar entrada': velas cerradas, precio en vivo y extremos vistos (horas de Bitunix, en ms)
        self._velas_cache = {}              # (moneda, tf) -> (hora del ultimo pedido, velas cerradas)
        self._vivo_cache = {}               # moneda -> (hora, precio)
        self._extremos = {}                 # moneda -> {minuto: (maximo, minimo)} de los ultimos 3 minutos
        self.vistos = None
        self._ajustes_tac = None
        self._ip, self._ip_t = None, 0
        self._exe_tv = None
        self._hk_tid = None
        self.apagar = threading.Event()
        # escaner: revisa el EZ SNIPER de todas las monedas permitidas en sesiones invisibles de TradingView
        self.esc = dict(estado='apagado', monedas=0, revisadas=0, actual='', vuelta=None, hora=None, error='')
        self.senales = {}                      # 'SOLUSDT' -> [{'tf','lado','pts','precio','tres','desde','sim'}]
        self._esc_mapa, self._esc_mapa_t, self._esc_primera = {}, 0, True
        self._anunciadas = {}                  # (moneda, tf, lado) -> (hora de la etiqueta que se anuncio, cuando se anuncio)
        # automatico: dia en curso (capital al empezar el dia, entradas, si se paro por el tope de perdida)
        self.equity = None
        try:
            self.auto_dia = json.loads(AUTO.read_text(encoding='utf-8'))
        except Exception:
            self.auto_dia = {}
        self._auto_en_curso = set()
        self._faltan_n = {}                 # moneda -> lecturas seguidas sin aparecer en sus listas de TradingView
        self._aviso_listas = False          # ya se aviso que la lectura de listas parece mala
        self._cerrando = threading.Lock()   # un solo cierre total a la vez
        self._vigilando_ya = threading.Lock()   # una sola activacion manual del vigilante a la vez
        self._pausa_vig = {}                # clave de vigia -> hora hasta la que no toca esa posicion (solo en memoria)

    # ================= eventos para la pantalla =================
    def evento(self, tipo, **datos):
        with self.lock:
            self.seq += 1
            self.eventos.append(dict(id=self.seq, tipo=tipo, hora=time.strftime('%H:%M:%S'), **datos))
            self.eventos = self.eventos[-400:]
        try:
            self._push_de_evento(tipo, datos)
        except Exception as e:   # noqa: BLE001
            anotar('error', dict(paso='push', error=str(e)))

    # ================= avisos para el telefono =================
    def push(self, clase, titulo, texto=''):
        with self.aviso_cv:
            self.aviso_seq += 1
            self.avisos.append(dict(id=self.aviso_seq, clase=clase, titulo=titulo, texto=texto, hora=time.strftime('%H:%M:%S')))
            self.avisos = self.avisos[-200:]
            self.aviso_cv.notify_all()

    def _push_de_evento(self, tipo, d):
        if tipo == 'senal':
            x = d.get('senal') or {}
            self.push('senal', 'Señal %s %s %s' % (str(x.get('sim', '')).replace('USDT', ''), x.get('tf', ''), x.get('lado', '')),
                      '%s/3 puntos · precio %s%s' % (x.get('pts', '?'), x.get('precio', '?'), ' · la toma el automatico' if x.get('auto') else ''))
        elif tipo == 'auto':
            self.push('operacion', 'Entrada automatica', str(d.get('texto') or '')[:300])
        elif tipo == 'aviso':
            self.push('aviso', str(d.get('titulo') or 'Sniper'), str(d.get('texto') or '')[:300])

    def _push_de_cuenta(self):
        """Compara posiciones y vigilantes con la vuelta anterior y avisa al telefono de lo que cambio."""
        with self.lock:
            ahora = {str(p.get('positionId')): p for p in self.posiciones}
            vig = {k: (bool(v.get('sl_ok')), bool(v.get('tp1_sl_ok')), v.get('sim', k)) for k, v in self.vigias.items() if not v.get('hecho')}
            saldo = self.disponible
        antes, self._pos_previas = self._pos_previas, ahora
        vprev, self._vig_previas = self._vig_previas, vig
        if antes is None:
            return
        nom = lambda p: str(p.get('symbol', '')).replace('USDT', '')   # noqa: E731
        lado = lambda p: 'LONG' if str(p.get('side', '')).upper() in ('BUY', 'LONG') else 'SHORT'   # noqa: E731
        for k, p in ahora.items():
            if k not in antes:
                self.push('operacion', 'Posicion abierta: %s %s' % (nom(p), lado(p)), '%s a %s · %sx' % (p.get('qty'), p.get('avgOpenPrice'), p.get('leverage')))
            else:
                q0, q1 = float(antes[k].get('qty') or 0), float(p.get('qty') or 0)
                if q1 < q0 * 0.999:
                    self.push('operacion', 'Cierre parcial: %s' % nom(p), 'Quedan %s · no realizado %+.2f USDT' % (p.get('qty'), float(p.get('unrealizedPNL') or 0)))
                elif q1 > q0 * 1.001:
                    self.push('operacion', 'Se lleno otra entrada: %s' % nom(p), 'Ahora %s a %s' % (p.get('qty'), p.get('avgOpenPrice')))
        for k, p in antes.items():
            if k not in ahora:
                self.push('cierre', 'Posicion cerrada: %s %s' % (nom(p), lado(p)),
                          'Ultimo no realizado %+.2f USDT · saldo %.2f USDT' % (float(p.get('unrealizedPNL') or 0), saldo or 0))
        for k, (be, tp1, sim) in vig.items():
            b0, t0, _ = vprev.get(k, (be, tp1, sim))
            if be and not b0:
                self.push('operacion', 'BE asegurado: %s' % str(sim).replace('USDT', ''), 'El stop ya esta en el precio de entrada: sin riesgo.')
            if tp1 and not t0:
                self.push('operacion', 'TP1 alcanzado: %s' % str(sim).replace('USDT', ''), 'Stop asegurado con ganancia; el resto corre al TP2.')

    def avisos_desde(self, desde, espera):
        fin = time.time() + max(0.0, min(espera, 55.0))
        with self.aviso_cv:
            while desde == self.aviso_seq and time.time() < fin:
                self.aviso_cv.wait(fin - time.time())
            nuevos = [a for a in self.avisos if a['id'] > desde] if desde <= self.aviso_seq else []
            ultimo = self.aviso_seq
        with self.lock:
            pnl = sum(float(p.get('unrealizedPNL') or 0) for p in self.posiciones)
            resumen = dict(saldo=self.disponible, posiciones=len(self.posiciones), pnl=pnl, real=self.real,
                           vigilando=sum(1 for v in self.vigias.values() if not v.get('hecho')))
        return dict(ok=True, arranque=self.arranque, ultimo=ultimo, avisos=nuevos, resumen=resumen)

    def log(self, texto, nivel=''):
        self.evento('log', texto=texto, nivel=nivel)

    def iniciar(self):
        for f in (self._bucle_cuenta, self._bucle_vigia, self._bucle_tv, self._bucle_radar, self._bucle_escaner, self._bucle_latido):
            threading.Thread(target=f, daemon=True, name=f.__name__).start()
        self._iniciar_hotkey()
        threading.Thread(target=self.conectar_tv, daemon=True).start()
        self.log('Motor del Sniper %s en marcha (modo PRUEBA: no se envia nada hasta activar REAL).' % VERSION, 'aviso')

    def _bucle_latido(self):
        while not self.apagar.is_set():
            try:
                LATIDO.write_text('%s pid=%d' % (time.strftime('%Y-%m-%d %H:%M:%S'), os.getpid()), encoding='utf-8')
            except OSError:
                pass
            self.apagar.wait(30)

    # ================= Bitunix: saldo y posiciones =================
    def _bucle_cuenta(self):
        while not self.apagar.is_set():
            self.refrescar()
            try:
                self._push_de_cuenta()
            except Exception as e:   # noqa: BLE001
                anotar('error', dict(paso='push cuenta', error=str(e)))
            with self.lock:
                self._auto_hoy()                # el capital con que empieza el dia queda anotado desde temprano
            self.apagar.wait(5)

    def refrescar(self):
        try:
            c = self.b.cuenta('USDT')
            c = c[0] if isinstance(c, list) else c
            pos = self.b.posiciones()
            with self.lock:
                self.disponible = float(c.get('available') or 0)
                self.equity = sum(float(c.get(k) or 0) for k in ('available', 'frozen', 'margin', 'crossUnrealizedPNL', 'isolationUnrealizedPNL'))
                self.modo_pos = c.get('positionMode')
                self.posiciones = pos
                self.conexion = ('ok', '')
        except Exception as e:
            txt = str(e)
            if '10004' in txt or 'Invalid IP' in txt:
                ip = self.ip_actual() or 'desconocida'
                if self.conexion != ('ip', ip):
                    self.evento('aviso', titulo='IP no permitida',
                                texto='Su IP ahora es %s. Bitunix solo acepta la IP guardada en la clave de API: cambiela en Bitunix > API.' % ip)
                self.conexion = ('ip', ip)
            else:
                self.conexion = ('error', txt[:160])

    def ip_actual(self):
        if time.time() - self._ip_t < 60 and self._ip:
            return self._ip
        try:
            with urllib.request.urlopen('https://api.ipify.org', timeout=6) as r:
                self._ip, self._ip_t = r.read().decode().strip(), time.time()
        except Exception:
            self._ip = None
        return self._ip

    def es_hedge(self):
        m = self.aj.get('modo_pos', 'auto')
        return (m == 'HEDGE') if m in ('HEDGE', 'ONE_WAY') else (self.modo_pos or 'HEDGE') == 'HEDGE'

    # ================= estado para la pantalla =================
    def _clave_pos(self, p):
        return '%s|%s' % (p.get('symbol'), 'L' if str(p.get('side', '')).upper() in ('BUY', 'LONG') else 'S')

    def _vigia_de(self, p):
        """El vigilante que de verdad es de ESTA posicion (no uno viejo de otra operacion de la misma moneda y lado), o None."""
        v = self.vigias.get(self._clave_pos(p))
        if not v:
            return None
        if not v.get('hecho'):
            return v
        if v.get('fin') in ('cerrada', 'sin posicion'):
            return None
        try:
            if v.get('pid') is not None:
                return v if str(v['pid']) == str(p.get('positionId')) else None
            avg = float(v.get('avg') or 0)
            return v if abs(avg - float(p.get('avgOpenPrice') or 0)) <= 1e-9 * max(1, avg) else None
        except (TypeError, ValueError):
            return None

    def estado(self, desde=0):
        with self.lock:
            pos = list(self.posiciones)
            tot = sum(float(p.get('unrealizedPNL') or 0) for p in pos)
            marg = sum(float(p.get('margin') or 0) for p in pos)
            base = (self.disponible or 0) + marg

            def riesgo_de(p):
                vg = self._vigia_de(p)
                if not vg or vg.get('hecho') and vg.get('fin') != 'BE':
                    return None
                if vg.get('sl_ok'):
                    return 0.0
                return float(p.get('qty') or 0) * abs(float(p.get('avgOpenPrice') or 0) - vg['sl'])
            filas = []
            riesgos = []
            for p in pos:
                r_ = riesgo_de(p)
                riesgos.append(r_)
                pnl, mg = float(p.get('unrealizedPNL') or 0), float(p.get('margin') or 0)
                vg = self._vigia_de(p)
                etiqueta = '%s · ' % vg['tf'] if vg and vg.get('tf') else ('manual · ' if (vg is None or vg.get('manual')) else '')
                filas.append(dict(
                    id=str(p.get('positionId')), sim=str(p.get('symbol', '')).replace('USDT', ''), largo=str(p.get('side', '')).upper() in ('BUY', 'LONG'),
                    apal=str(p.get('leverage')), vigilada=bool(vg and not vg.get('hecho')),
                    puede_vigilar=not (vg and not vg.get('hecho')) and not (vg and vg.get('fin') in ('BE', 'TP1')),
                    par=str(p.get('symbol', '')), tf=(vg.get('tf') or '') if vg else '',
                    pnl=('%s$%.2f' % ('+' if pnl >= 0 else '-', abs(pnl)), 'up' if pnl >= 0 else 'down'),
                    pct=('%+.1f %%' % (100 * pnl / mg if mg else 0), 'up' if pnl >= 0 else 'down'),
                    info='%s%s a %s' % (etiqueta, p.get('qty'), p.get('avgOpenPrice')),
                    # numeros para la barra de riesgo de la app del telefono (SL -> entrada -> BE -> TP1 -> TP2, con el precio actual)
                    mapa=None if not vg or vg.get('hecho') else dict(
                        sl=self._stop_esperado(vg), avg=float(p.get('avgOpenPrice') or vg.get('avg') or 0), be=None if vg.get('be_fijo') else vg.get('be'),
                        tp1=vg.get('tp1'), tp2=vg.get('tp2'), ult=vg.get('ult'), qp=vg.get('qp', 2), sl_ok=bool(vg.get('sl_ok'))),
                    riesgo=None if r_ is None else (('BE · sin riesgo', 'info') if r_ == 0 else
                                                   ('riesgo %.2f %% · BE %s' % (100 * r_ / base if base else 0,
                                                                                miles(vg['be'], vg.get('qp', 2)) if vg.get('be') else 'pendiente'), 'warn'))))
            vig = []
            for k, v in self.vigias.items():
                if v.get('hecho'):
                    continue
                qp = v.get('qp', 2)
                if v.get('avg'):
                    info = 'Posicion %s a %s · precio %s · SL %s · %s %s (%s) · limites pendientes %s' % (
                        fmt(v['qty'], v.get('bp', 4)), miles(v['avg'], qp), miles(v['ult'], qp), miles(v['sl'], qp),
                        'TP1' if v.get('nivel') else 'BE', miles(v['be'], qp), 'hecho' if v.get('sl_ok') else 'pendiente', v.get('lim', '—'))
                else:
                    info = 'Esperando la posicion... · SL %s' % miles(v['sl'], qp)
                vig.append(dict(clave=k, sim=v['sim'], largo=v['largo'], info=info))
            tv = dict(self.tv)
            if tv.get('flash') and time.time() > tv.get('flash_hasta', 0):
                tv['flash'] = None
            return dict(
                version=VERSION, real=self.real, saldo=self.disponible, modo_pos=self.modo_pos,
                bitunix=dict(estado=self.conexion[0], detalle=self.conexion[1]),
                tv=dict(estado=tv['estado'], alertas=tv['alertas'], indicador=tv['indicador'], flash=tv['flash'], radar=tv.get('radar')),
                vigilando=sum(1 for v in self.vigias.values() if not v.get('hecho')),
                resumen=None if not pos else dict(
                    total=('%s$%.2f' % ('+' if tot >= 0 else '-', abs(tot)), 'up' if tot >= 0 else 'down'),
                    riesgo=('%.2f %%' % (100 * sum(r or 0 for r in riesgos) / base), 'warn') if (any(r is not None for r in riesgos) and base) else None,
                    margen=('$%.2f (%.0f %%)' % (marg, 100 * marg / base if base else 0), 'warn')),
                posiciones=filas, vigias=vig, ajustes=self.aj, escaner=self._vista_escaner(), auto=self._vista_auto(),
                permitidas=sorted(self.cfg['simbolos_permitidos']),
                claves=('archivo' if claves.sin_cifrar() else 'cifradas') if claves.existe() else ('config' if len(str(self.cfg.get('bitunix_api_key', ''))) > 10 else 'ninguna'),
                registro=str(REGISTRO),
                eventos=[e for e in self.eventos if e['id'] > desde], ultimo=self.seq)

    # ================= TradingView: conexion, alertas y ajustes del EZ SNIPER =================
    def _tv_puerto_ok(self):
        try:
            with urllib.request.urlopen('http://127.0.0.1:%d/json/version' % cdp.PUERTO, timeout=1.5):
                return True
        except Exception:
            return False

    def _tv_corriendo(self):
        return sistema.tv_corriendo()

    def _ruta_tv(self):
        if not self._exe_tv or not os.path.exists(self._exe_tv):   # TradingView se actualiza solo y cambia de carpeta
            self._exe_tv = sistema.ruta_tv(self.cfg.get('tv_ruta'))
        return self._exe_tv

    def _abrir_tv(self):
        exe = self._ruta_tv()
        if not exe:
            self.log('No encontre TradingView Desktop instalado; abralo con TradingView_Sniper (.bat en Windows, .sh en Linux).'
                     + ('' if sistema.WIN else ' Si esta en otro sitio, ponga su ruta en config.json ("tv_ruta").'), 'mal')
            return
        sistema.abrir_tv(exe, cdp.PUERTO, self.cfg.get('tv_argumentos') or ())
        self.tv['estado'] = 'abriendo'
        self.log('Abriendo TradingView conectado al Sniper.', 'ok')

    def reiniciar_tv(self):
        self.tv['estado'] = 'reiniciando'
        sistema.cerrar_tv()                          # cierre normal: guarda los graficos
        for _ in range(180):                         # hasta 90 s: TradingView puede tardar en guardar y cerrarse
            if not self._tv_corriendo():
                break
            time.sleep(0.5)
        else:
            self.log('TradingView no se cerro (quizas pregunta algo en pantalla). Cierrelo usted y pulse Conectar de nuevo.', 'mal')
            return
        time.sleep(1)
        self._abrir_tv()

    def conectar_tv(self, desde_apuntar=False):
        if self._tv_puerto_ok():
            return
        if self._tv_corriendo():
            if self.aj.get('tv_sin_preguntar'):
                threading.Thread(target=self.reiniciar_tv, daemon=True).start()
            else:
                self.evento('preguntar_tv', desde_apuntar=desde_apuntar)
        else:
            self._abrir_tv()

    def _bucle_tv(self):
        con, ult_alertas, ult_aj = None, 0, 0
        while not self.apagar.is_set():
            try:
                if con is None:
                    con = cdp.CDP(cdp.pagina_grafico())
                if time.time() - ult_alertas > 60:
                    al = json.loads(con.evaluar(cdp.JS_ALERTAS))
                    self.tv['alertas'] = sum(1 for a in al if a.get('activa'))
                    ult_alertas = time.time()
                if time.time() - ult_aj > 10:
                    ult_aj = time.time()
                    aj = json.loads(con.evaluar(cdp.JS_AJUSTES))
                    if 'error' not in aj:
                        previo, self._ajustes_tac = self._ajustes_tac, aj
                        cap, rie, tope = cdp.resumen_ajustes(aj)
                        self.tv['indicador'] = 'EZ SNIPER: capital $%s · riesgo %s %%%s' % (
                            fmt(cap, 2) if cap is not None else '?', fmt(rie, 2) if rie is not None else '?', ' · tope %sx' % fmt(tope, 0) if tope else '')
                        if previo is not None:
                            cambios = cdp.diferencias_ajustes(previo, aj)
                            if cambios:
                                for ln in cambios[:12]:
                                    self.log('EZ SNIPER cambio: ' + ln, 'aviso')
                                self.tv['flash'] = 'EZ SNIPER cambio: ' + '; '.join(cambios[:2]) + (' (+%d)' % (len(cambios) - 2) if len(cambios) > 2 else '') + '. Vuelva a pulsar Apuntar.'
                                self.tv['flash_hasta'] = time.time() + 90
                                self.evento('sonido')
                r = json.loads(con.evaluar(cdp.JS_DISPAROS))
                if r.get('s') != 'ok':
                    raise cdp.CDPError('TradingView respondio %s' % r.get('errmsg'))
                fuegos = r.get('r') or []
                ids = {self._id_disparo(f) for f in fuegos}
                if self.vistos is None:
                    self.vistos = ids
                else:
                    for f in fuegos:
                        i = self._id_disparo(f)
                        if i not in self.vistos:
                            self.vistos.add(i)
                            self._disparo(f)
                self.tv['estado'] = 'conectado'
                self.apagar.wait(4)
            except Exception:
                if con:
                    con.cerrar()
                con = None
                if self.tv['estado'] not in ('abriendo', 'reiniciando') or self._tv_puerto_ok():
                    self.tv['estado'] = 'sin_conectar'
                self.apagar.wait(6)

    def _bucle_radar(self):
        """Para la mira de la ventana: mira (solo lectura) las confirmaciones T D W del grafico que esta a la vista."""
        con, hasta = None, 0
        while not self.apagar.is_set():
            try:
                if con is None or time.time() > hasta:                  # cada 10 s revisa cual pestaña se esta viendo
                    if con:
                        con.cerrar()
                    con = None
                    con = cdp.grafico_a_la_vista()
                    hasta = time.time() + 10
                d = json.loads(con.evaluar(cdp.JS_PLAN, 5))
                self.tv['radar'] = None if d.get('error') else cdp.leer_radar(d)
                self.apagar.wait(0.4)
            except Exception:
                if con:
                    con.cerrar()
                con = None
                self.tv['radar'] = None
                self.apagar.wait(5)

    @staticmethod
    def _id_disparo(f):
        for k in ('fire_id', 'id'):
            if f.get(k) is not None:
                return str(f[k])
        return json.dumps(f, sort_keys=True)

    @staticmethod
    def _textos(x):
        if isinstance(x, str):
            yield x
        elif isinstance(x, dict):
            for v in x.values():
                yield from Motor._textos(v)
        elif isinstance(x, list):
            for v in x:
                yield from Motor._textos(v)

    def _disparo(self, f):
        anotar('disparo_tv', dict(crudo=f))
        texto = next((t for t in self._textos(f) if re.match(r'^\s*(LONG|SHORT|TP1|SL|CIERRE)\s+\S+\s+\S+', t)), None)
        if not texto:
            self.log('TradingView disparo una alerta que no es del EZ SNIPER: %s' % str(f.get('message') or f.get('name') or '')[:80])
            return
        edad = None
        for k in ('fire_time', 'time', 'bar_time'):
            v = f.get(k)
            if isinstance(v, str):
                try:
                    edad = time.time() - calendar.timegm(time.strptime(v[:19], '%Y-%m-%dT%H:%M:%S'))
                except ValueError:
                    pass
                break
        self.evento('sonido')
        if servidor.leer_evento(texto):
            self.log('Aviso del EZ SNIPER: ' + texto, 'aviso')
            self.evento('aviso', titulo='Aviso del EZ SNIPER', texto=texto + '\n\nPor ahora la gestion (TP1, mover SL, cerrar) se hace a mano.')
            return
        if edad is not None and edad > 120:
            self.log('Señal vencida (%d s), no la abro: %s' % (edad, texto), 'aviso')
            return
        self.log('Señal del EZ SNIPER: ' + texto, 'ok')
        try:
            a = servidor.leer_alerta(texto)
        except ValueError as e:
            self.log('No pude leer la señal: %s' % e, 'mal')
            return
        r = self.nuevo_plan(dict(sim=a['simbolo'], largo=a['lado'] == 'LONG', apal=a['apal'], tf=a['tf'], pts=a['puntos'],
                                 ents=[e for e in a['entradas'] if 1 <= e[0] <= 3], sl=a['sl'], tp1=a.get('tp1'), tp2=a.get('tp2')))
        if r.get('ok'):
            self.evento('abrir_plan', plan=r['plan'])

    # ================= Escaner =================
    @staticmethod
    def _edad_velas(r, lado, tf):
        """Hace cuantas velas nacio la ultima señal de ese lado (etiqueta Long/Short n/3 del grafico). None si no hay datos."""
        try:
            horas = [h for t, h in (r.get('senales') or []) if t.startswith('Long' if lado == 'LONG' else 'Short')]
            seg = TF_MIN.get(str(tf).lower(), 0) * 60
            if not horas or not r.get('ultima') or not seg:
                return None
            return (r['ultima'] - max(horas)) / float(seg)
        except Exception:
            return None

    def _ya_anunciada(self, sim, tf, lado, r, ahora):
        """True si esa misma señal ya se anuncio. La identidad es la hora de la vela donde nacio su etiqueta; si el grafico no la trae,
        no se repite una señal de la misma moneda, temporalidad y lado dentro de su tiempo de vigencia."""
        clave = (sim, tf, lado)
        previa = self._anunciadas.get(clave)
        nombre = 'Long' if lado == 'LONG' else 'Short'
        horas = [h for t, h in (r.get('senales') or []) if t.startswith(nombre)]
        hora = max(horas) if horas else None
        if previa:
            if hora is not None and previa[0] == hora:
                return True
            if hora is None and ahora - previa[1] < self._vida(tf) * 60:
                return True
        self._anunciadas[clave] = (hora, ahora)
        return False

    @staticmethod
    def _vida(tf):
        """Minutos de vigencia para el automatico y para no repetir avisos: 3 velas de su temporalidad, entre 5 y 30 min."""
        return min(VIDA_MAX_MIN, max(5, TF_MIN.get(str(tf).lower(), 5) * 3))

    @staticmethod
    def _salio_en_be(x, velas, ahora, be_r):
        """True si la operacion de la señal llego a be_r x R y despues volvio a la entrada promedio (salida en BE).
        velas: barras de 5m [[hora_s, high, low, close], ...]. Guarda su estado en x (llenas, be_t, vela_t)."""
        niv = x.get('niveles')
        if not niv or not niv.get('ents'):
            return False
        ents, sl, largo = niv['ents'], float(niv['sl']), x['lado'] == 'LONG'
        llenas, be_t, ultima = int(x.get('llenas', 1)), x.get('be_t'), None
        salio = False
        velas = [v for v in velas if len(v) == 4 and all(isinstance(n, (int, float)) for n in v)]   # una vela incompleta se ignora
        for t, alto, bajo, cierre in sorted(velas, key=lambda v: v[0]):
            if t + 300 <= x['desde'] or t < x.get('vela_t', 0):
                continue          # cerro antes de nacer la señal o ya estaba procesada
            if t < x['desde']:
                alto = bajo = cierre   # barra donde nacio: solo vale el cierre
            ultima = t
            adverso, favorable = (bajo, alto) if largo else (alto, bajo)
            prom = sum(e[1] for e in ents[:llenas]) / sum(e[1] / e[0] for e in ents[:llenas])
            if be_t is None:
                while llenas < len(ents) and ((adverso <= ents[llenas][0]) if largo else (adverso >= ents[llenas][0])):
                    llenas += 1
                    prom = sum(e[1] for e in ents[:llenas]) / sum(e[1] / e[0] for e in ents[:llenas])
                meta = prom + (1 if largo else -1) * abs(prom - sl) * be_r
                if (favorable >= meta) if largo else (favorable <= meta):
                    be_t = t
            elif t > be_t:
                if (adverso <= prom) if largo else (adverso >= prom):
                    salio = True
                    break
            elif (cierre <= prom) if largo else (cierre >= prom):
                salio = True
                break
        x['llenas'], x['be_t'] = llenas, be_t
        if ultima is not None:
            x['vela_t'] = ultima
        return salio

    def _vista_escaner(self):
        ahora = time.time()
        # la señal vive lo que dure su operacion: sale de la lista cuando la tabla la apaga (SL, TP2, giro) o cuando salio en BE
        sen = [x for xs in self.senales.values() for x in xs
               if not x.get('salio') and (ahora - x.get('visto', x['desde'])) / 60 <= SENAL_SIN_VER_MIN]
        sen.sort(key=lambda x: (-x['desde'], -x['pts']))
        return dict(self.esc, activo=bool(self.aj.get('escaner', True)), pts=self.aj.get('escaner_pts', [2, 3]),
                    tfs=self.aj.get('escaner_tfs', TFS_SNIPER),
                    senales=[dict(sim=x['sim'], tf=x['tf'], lado=x['lado'], pts=x['pts'], precio=x['precio'], tres=x['tres'],
                                  min=int((ahora - x['desde']) // 60), nueva=ahora - x['desde'] < 300 and not x.get('inicial'))
                             for x in sen[:40]])

    def _pasa_aviso(self, x):
        return (bool(self.aj.get('escaner', True)) and x['tf'].lower() in set(self.aj.get('escaner_tfs', TFS_SNIPER))
                and int(x['pts']) in self.aj.get('escaner_pts', [2, 3]))

    def _pasa_auto(self, sim, x):
        return (bool(self.aj.get('auto')) and sim in self.aj.get('auto_monedas', []) and x['tf'].lower() in self.aj.get('auto_tfs', [])
                and int(x['pts']) in self.aj.get('auto_pts', [3]))

    def _pts_ok(self, sim, tf, pts):
        """True si el panel confirma una señal con esos puntos y le sirve al aviso o al automatico de esa moneda."""
        if self.aj.get('escaner', True) and tf in self.aj.get('escaner_tfs', TFS_SNIPER) and pts in self.aj.get('escaner_pts', [2, 3]):
            return True
        return (bool(self.aj.get('auto')) and sim in self.aj.get('auto_monedas', []) and tf in self.aj.get('auto_tfs', [])
                and pts in self.aj.get('auto_pts', [3]))

    def _filtro_escaner(self, ses, sim=''):
        return [x for x in ses if self._pasa_aviso(x) or self._pasa_auto(sim, x)]

    def _escanear(self, con, simbolo_tv, res, espera=25):
        con.evaluar(ESCANER_JS.read_text(encoding='utf-8'))          # se carga una sola vez (si ya esta, no hace nada)
        r = json.loads(con.evaluar("__ezEsc.escanear(%s, %s, %d).then(r => JSON.stringify(r))" % (
            json.dumps(simbolo_tv), json.dumps(res), espera * 1000), espera=espera + 10))
        if r.get('error') == 'sin_indicador':
            raise cdp.CDPError('sin_indicador')
        return r

    def _escanear_lote(self, con, pares, res, espera=40, velas=300):
        """Revisa varias monedas a la vez (sesiones invisibles en paralelo). pares: [(sim, 'BINANCE:SOLUSDT.P')]."""
        con.evaluar(ESCANER_JS.read_text(encoding='utf-8'))
        lista = json.dumps([tv for _, tv in pares])
        rr = json.loads(con.evaluar("Promise.all(%s.map(s => __ezEsc.escanear(s, %s, %d, %d))).then(r => JSON.stringify(r))" % (
            lista, json.dumps(res), espera * 1000, int(velas)), espera=espera + 15))
        if any(r.get('error') == 'sin_indicador' for r in rr):
            raise cdp.CDPError('sin_indicador')
        return {sim: r for (sim, _), r in zip(pares, rr)}

    def _cuidar_memoria_tv(self, con):
        """TradingView guarda sin limite el historial de mensajes de sus conexiones y cada sesion invisible del escaner deja ~65 KB ahi:
        sin esto la pestaña del grafico se cerraba sola ('process ran out of memory') cada ~5 h. Se recorta ese historial en cada vuelta y,
        como red de seguridad, se recarga la pestaña si la memoria sigue subiendo. True si la recargo."""
        try:
            con.evaluar(ESCANER_JS.read_text(encoding='utf-8'))
            quitadas, mb = json.loads(con.evaluar("__ezEsc.mantener().then(r => JSON.stringify(r))", espera=20))
        except Exception:
            return False                                         # sin TV o sin EZ SNIPER: lo trata el bucle como siempre
        if quitadas > 2000:
            anotar('escaner', dict(memoria_tv=dict(lineas_quitadas=quitadas, heap_mb=mb)))
        if mb < ESC_HEAP_MAX_MB:
            return False
        self.log('Escaner: la pestaña del grafico de TradingView usa %d MB; la recargo para liberar memoria (evita que se cierre sola).' % mb, 'aviso')
        anotar('escaner', dict(recarga_grafico=dict(heap_mb=mb)))
        try:
            con.evaluar("setTimeout(() => location.reload(), 300); 1", espera=10)
        except Exception:
            pass
        try:
            con.cerrar()
        except Exception:
            pass
        return True

    @staticmethod
    def _senal_del_panel(r):
        """(lado, pts) de la señal que muestra el panel del EZ SNIPER en esa temporalidad, o None si esta ESPERANDO."""
        try:
            p = cdp.parsear_plan(cdp.datos_de_escaner(r))
            return ('LONG' if p['largo'] else 'SHORT'), (p['pts'] or 0)
        except ValueError:
            return None

    def _leer_monedas(self, ruta):
        try:
            return [str(x) for x in json.loads(ruta.read_text(encoding='utf-8'))]
        except Exception:
            return []

    def _leer_extra(self):
        return self._leer_monedas(MONEDAS_EXTRA)

    def _unir_permitidas(self, base):
        """Las permitidas de config.json mas las que el Sniper agrego solo (al final, sin repetir), menos las que el usuario quito."""
        out = list(base)
        vistas = set(out)
        for s in self._leer_extra():
            if s not in vistas:
                vistas.add(s)
                out.append(s)
        quitadas = set(self._leer_monedas(MONEDAS_QUITADAS))
        return [s for s in out if s not in quitadas]

    def _agregar_nuevas(self, listas):
        """Agrega solas las monedas de sus listas de TradingView que Bitunix deja operar por API. Nunca debe tumbar el escaner."""
        try:
            cand = cdp.bases_de_listas(listas) - set(self.cfg['simbolos_permitidos'])
            if not cand:
                return
            pares = Bitunix.publico('/api/v1/futures/market/trading_pairs')
            nuevas = sorted(p['symbol'] for p in pares
                            if p.get('symbol') in cand and p.get('symbolStatus') == 'OPEN' and p.get('isApiSupported', True))
            if not nuevas:
                return
            MONEDAS_EXTRA.write_text(json.dumps(sorted(set(self._leer_extra()) | set(nuevas)), ensure_ascii=False, indent=1), encoding='utf-8')
            quitadas = self._leer_monedas(MONEDAS_QUITADAS)
            if any(s in quitadas for s in nuevas):
                MONEDAS_QUITADAS.write_text(json.dumps(sorted(set(quitadas) - set(nuevas)), ensure_ascii=False, indent=1), encoding='utf-8')
            self.cfg['simbolos_permitidos'] = list(self.cfg['simbolos_permitidos']) + [s for s in nuevas if s not in self.cfg['simbolos_permitidos']]
            nombres = ', '.join(s[:-4] if s.endswith('USDT') else s for s in nuevas)
            self.log('Monedas nuevas de sus listas de TradingView: %s. El escaner ya las revisa; para el automatico, marquelas en Ajustes.' % nombres, 'aviso')
            anotar('monedas', dict(nuevas=nuevas))
        except Exception as e:
            anotar('error', dict(paso='monedas nuevas', error=str(e)))

    def _quitar_ausentes(self, listas):
        """Quita del catalogo las monedas que el usuario saco de todas sus listas de TradingView. Nunca debe tumbar el escaner."""
        try:
            bases = cdp.bases_de_listas(listas)
            permitidas = list(self.cfg['simbolos_permitidos'])
            ausentes = [s for s in permitidas if s not in bases]
            if not bases or len(ausentes) * 2 > len(permitidas):
                self._faltan_n = {}
                if not self._aviso_listas:
                    self._aviso_listas = True
                    self.log('En sus listas de TradingView faltan %d de %d monedas. Por si es un fallo de lectura, no quite ninguna.'
                             % (len(ausentes), len(permitidas)), 'aviso')
                return
            self._aviso_listas = False
            self._faltan_n = {s: self._faltan_n.get(s, 0) + 1 for s in ausentes}
            candidatas = [s for s in ausentes if self._faltan_n[s] >= 2]
            if not candidatas:
                return
            with self.lock:
                en_uso = set(p.get('symbol') for p in self.posiciones) | set(self._auto_en_curso)
                en_uso |= set(v.get('sim') for v in self.vigias.values() if not v.get('hecho'))
            quitar = [s for s in candidatas if s not in en_uso]
            if not quitar:
                return
            previas = self._leer_monedas(MONEDAS_QUITADAS)
            MONEDAS_QUITADAS.write_text(json.dumps(sorted(set(previas) | set(quitar)), ensure_ascii=False, indent=1), encoding='utf-8')
            extra = self._leer_extra()
            if any(s in extra for s in quitar):
                MONEDAS_EXTRA.write_text(json.dumps(sorted(set(extra) - set(quitar)), ensure_ascii=False, indent=1), encoding='utf-8')
            del_auto = [s for s in quitar if s in (self.aj.get('auto_monedas') or [])]
            with self.lock:
                self.cfg['simbolos_permitidos'] = [s for s in self.cfg['simbolos_permitidos'] if s not in quitar]
                for s in quitar:
                    self.senales.pop(s, None)
                    self._faltan_n.pop(s, None)
                if del_auto:
                    self.aj = dict(self.aj, auto_monedas=[s for s in self.aj['auto_monedas'] if s not in quitar])
                    AJUSTES.write_text(json.dumps(self.aj, indent=2, ensure_ascii=False), encoding='utf-8')
            corto = lambda l: ', '.join(s[:-4] if s.endswith('USDT') else s for s in l)
            self.log('Monedas que usted quito de TradingView: %s. Ya no estan en el Sniper.' % corto(quitar)
                     + (' Tambien salieron del automatico: %s.' % corto(del_auto) if del_auto else ''), 'aviso')
            anotar('monedas', dict(quitadas=quitar, del_automatico=del_auto))
        except Exception as e:
            anotar('error', dict(paso='monedas quitadas', error=str(e)))

    def _bucle_escaner(self):
        con, vistos = None, {}          # vistos: sim -> {(tf, lado): pts} de la vuelta anterior (tabla de temporalidades)
        while not self.apagar.is_set():
            if not (self.aj.get('escaner', True) or self.aj.get('auto')):
                self.esc.update(estado='apagado', actual='')
                vistos = {}
                with self.lock:
                    self.senales = {}      # con todo apagado la lista se vacia (antes caducaban solas por tiempo)
                self.apagar.wait(3)
                continue
            try:
                if con is None:
                    con = cdp.CDP(cdp.pagina_grafico())
                if not self._esc_mapa or time.time() - self._esc_mapa_t > LISTAS_CADA_S:
                    listas = json.loads(con.evaluar(cdp.JS_LISTAS))
                    self._agregar_nuevas(listas)
                    self._quitar_ausentes(listas)
                    self._esc_mapa = cdp.mapa_simbolos(listas, set(self.cfg['simbolos_permitidos']))
                    self._esc_mapa_t = time.time()
                lista = [s for s in sorted(self.cfg['simbolos_permitidos']) if s in self._esc_mapa]
                self.esc.update(estado='escaneando', monedas=len(lista), error='')
                if self._cuidar_memoria_tv(con):
                    con = None                                  # el grafico se esta recargando: se vuelve a conectar al volver
                    self.apagar.wait(25)
                    continue
                t0, primera, completa = time.time(), self._esc_primera, True
                if primera:
                    vistos = {}
                for i in range(0, len(lista), 6):
                    if self.apagar.is_set() or not (self.aj.get('escaner', True) or self.aj.get('auto')) or self._esc_primera != primera:
                        completa = False
                        break
                    lote = lista[i:i + 6]
                    self.esc.update(actual=', '.join(s.replace('USDT', '') for s in lote), revisadas=i)
                    res5 = self._escanear_lote(con, [(s, self._esc_mapa[s]) for s in lote], '5')
                    for sim in lote:
                        r = res5.get(sim) or {}
                        if r.get('error') or not r.get('filas'):
                            continue
                        cand = {(x['tf'], x['lado']): x for x in self._filtro_escaner(cdp.leer_tabla_mtf(r['filas']), sim)}
                        antes = vistos.get(sim, {})
                        vistos[sim] = {k: x['pts'] for k, x in cand.items()}
                        ahora = time.time()
                        fines = []
                        with self.lock:   # las confirmadas viven lo que dure su operacion: la tabla las apaga (SL, TP2, giro) o salen en BE
                            seguir = []
                            for s in self.senales.get(sim, []):
                                k, en_tabla = (s['tf'], s['lado']), (s['tf'], s['lado']) in cand
                                minutos = (ahora - s['desde']) / 60
                                fin = dict(sim=sim, tf=s['tf'], lado=s['lado'], pts=s['pts'], minutos=round(minutos))
                                # apta = el automatico todavia podria usarla (la regla vieja de permanencia)
                                s['apta'] = s.get('apta', True) and en_tabla and minutos <= self._vida(s['tf'])
                                if en_tabla:
                                    s['faltas'], s['visto'] = 0, ahora
                                    s['pts'], s['precio'] = cand[k]['pts'], cand[k]['precio']
                                    if not s.get('salio') and self._salio_en_be(s, r.get('velas') or [], ahora, float(self.aj.get('be_r', 1.0))):
                                        s['salio'] = True
                                        fines.append(dict(fin, por='be'))
                                else:
                                    s['faltas'] = s.get('faltas', 0) + 1
                                    contrario = (s['tf'], 'SHORT' if s['lado'] == 'LONG' else 'LONG') in cand
                                    if s['faltas'] >= 2 or contrario:    # una lectura suelta puede fallar: se espera a la segunda
                                        if not s.get('salio'):
                                            fines.append(dict(fin, por='tabla'))
                                        continue
                                seguir.append(s)
                            self.senales[sim] = seguir
                        for f in fines:
                            anotar('escaner', dict(fin=f))
                        if primera:
                            continue
                        for k, x in cand.items():
                            if k in antes:
                                s = next((s for s in self.senales.get(sim, []) if (s['tf'], s['lado']) == k), None)
                                if x['pts'] >= 3 > antes[k] and s and (s.get('apta', True) or not s.get('salio')):
                                    # avisa si sigue en la lista; el automatico solo entra si la señal aun es apta (nacio hace <= _vida min)
                                    self._senal_nueva(dict(x, sim=sim, sube=True, tarde=not s.get('apta', True)))
                                continue
                            # señal nueva en la tabla: se confirma con el panel en SU temporalidad (lo mismo que daria Apuntar)
                            minr = float(self.aj.get('escaner_min_r', 0) or 0)
                            if minr > 0:     # con filtro de R: se calcula con el historial largo, para que ESTADISTICAS sea la del grafico
                                rr = self._escanear_lote(con, [(sim, self._esc_mapa[sim])], TF_RES.get(x['tf'], '5'), espera=90,
                                                         velas=int(self.aj.get('escaner_min_r_velas', 12000))).get(sim, {})
                            else:
                                rr = r if x['tf'] == '5m' else self._escanear_lote(con, [(sim, self._esc_mapa[sim])], TF_RES.get(x['tf'], '5')).get(sim, {})
                            panel = self._senal_del_panel(rr) if rr.get('filas') else None
                            if not panel or panel[0] != x['lado'] or not self._pts_ok(sim, x['tf'], panel[1]):
                                anotar('escaner', dict(descartada=dict(sim=sim, tf=x['tf'], lado=x['lado'], pts=x['pts']), panel=panel))
                                continue
                            # el panel puede mostrar una operacion que sigue abierta desde hace horas: solo cuenta si la señal es reciente
                            edad = self._edad_velas(rr, x['lado'], x['tf'])
                            if edad is not None and edad > MAX_VELAS_NUEVA:
                                anotar('escaner', dict(descartada_vieja=dict(sim=sim, tf=x['tf'], lado=x['lado'], pts=x['pts'], velas=round(edad, 1),
                                                                             minutos=round(edad * TF_MIN.get(x['tf'].lower(), 0)))))
                                continue
                            # solo monedas donde el EZ SNIPER ya gana: R total de ESTADISTICAS (neto) >= escaner_min_r en esa temporalidad
                            if minr > 0:
                                rt = cdp.r_total_estadisticas(cdp.datos_de_escaner(rr))
                                if rt is None or rt < minr:
                                    anotar('escaner', dict(descartada_r=dict(sim=sim, tf=x['tf'], lado=x['lado'], pts=x['pts'], r_total=rt, pide=minr)))
                                    self.log('Escaner: %s %s %s descartada: R total %s (pide %s R o más).' % (
                                        sim.replace('USDT', ''), x['tf'], x['lado'], '—' if rt is None else '%+.2f' % rt, fmt(minr, 1)), 'aviso')
                                    continue
                            if self._ya_anunciada(sim, x['tf'], x['lado'], rr, ahora):
                                anotar('escaner', dict(repetida=dict(sim=sim, tf=x['tf'], lado=x['lado'], pts=x['pts'])))
                                continue
                            try:    # niveles del panel (entradas y SL) para saber despues si la operacion salio en BE
                                pl = cdp.parsear_plan(cdp.datos_de_escaner(rr))
                                niveles = dict(ents=[[p, m] for _, p, m in sorted(pl['ents'])], sl=pl['sl'])
                            except (ValueError, KeyError, TypeError):
                                niveles = None
                            x = dict(x, sim=sim, pts=panel[1], tres=panel[1] >= 3, desde=ahora, apta=True, faltas=0, visto=ahora, niveles=niveles)
                            with self.lock:   # lista nueva sin otra igual (tf, lado), para que no salga duplicada
                                self.senales[sim] = [y for y in self.senales.get(sim, []) if (y['tf'], y['lado']) != (x['tf'], x['lado'])] + [x]
                            self._senal_nueva(x)
                    self.apagar.wait(0.3)
                if completa:
                    self._esc_primera = False
                    self.esc.update(vuelta=round(time.time() - t0), hora=time.strftime('%H:%M'), revisadas=len(lista), actual='')
            except Exception as e:
                if con:
                    con.cerrar()
                con = None
                txt = str(e)
                self.esc.update(estado='sin_indicador' if 'sin_indicador' in txt else 'sin_tv', actual='', error=txt[:160])
                self.apagar.wait(8)

    def _senal_nueva(self, x):
        txt = '%s %s %s %d/3%s' % (x['sim'].replace('USDT', ''), x['tf'], x['lado'], x['pts'], ' (subio a 3/3)' if x.get('sube') else '')
        auto = self._pasa_auto(x['sim'], x) and not x.get('tarde')
        self.log('Escaner: señal nueva ' + txt + (' · AUTOMATICO' if auto else ''), 'ok')
        anotar('escaner', dict(senal=x, auto=auto))
        if self._pasa_aviso(x) or auto:
            self.evento('senal', senal=dict(sim=x['sim'], tf=x['tf'], lado=x['lado'], pts=x['pts'], precio=x['precio'],
                                            sube=bool(x.get('sube')), auto=auto))
        if self._pasa_aviso(x) or auto:
            self._hablar_senal(x, auto)
        if auto:
            threading.Thread(target=self._auto, args=(dict(x),), daemon=True).start()

    # ---- voz ----
    @staticmethod
    def _decir_tf(tf):
        return {'1m': 'un minuto', '3m': 'tres minutos', '5m': 'cinco minutos', '15m': 'quince minutos', '30m': 'treinta minutos',
                '1h': 'una hora', '2h': 'dos horas', '4h': 'cuatro horas', '8h': 'ocho horas', '1d': 'un dia'}.get(str(tf).lower(), str(tf))

    def _decir_moneda(self, sim):
        nombre = sim.replace('USDT', '')
        otros = self.cfg.get('voz_nombres') or {}                 # config.json: {"BTC": "bitcoin"} para corregir una pronunciacion
        if nombre in otros:
            return str(otros[nombre])
        # si se puede leer como palabra en español (ADA, SOL, SUI, TON) la dice entera; si no (BTC, XRP, APR, ETH) la deletrea
        return nombre.lower() if self._pronunciable(nombre) else ' '.join(nombre)

    @staticmethod
    def _pronunciable(nombre):
        n = nombre.lower()
        if not n.isalpha() or len(n) > 12:
            return not n.isalpha() or len(n) > 12          # con numeros (1000PEPE) o muy largas: que la voz la lea tal cual
        voc = set('aeiouy')
        if not any(c in voc for c in n):
            return False                                     # sin vocales (BTC, WLD): se deletrea
        if len(n) >= 4:
            return True                                      # las largas con vocales se leen como antes (LINK, HYPE, DOGE)
        grupos = ('bl', 'br', 'cl', 'cr', 'dr', 'fl', 'fr', 'gl', 'gr', 'pl', 'pr', 'tr', 'ch', 'll')
        if len(n) >= 2 and n[0] not in voc and n[1] not in voc and n[:2] not in grupos:
            return False                                     # empieza con dos consonantes raras (SKL, XRP)
        if len(n) >= 2 and n[-1] not in voc and n[-2] not in voc:
            return False                                     # termina en dos consonantes (APR, ETH, ARB)
        seguidas = 0
        for c in n:
            seguidas = 0 if c in voc else seguidas + 1
            if seguidas >= 3:
                return False
        return True

    def _hablar_senal(self, x, auto=False):
        """Dice la señal en voz alta: "Long en A P R, cinco minutos, tres de tres". Apagable en Ajustes (voz)."""
        if not self.aj.get('voz', True):
            return
        puntos = {2: 'dos de tres', 3: 'tres de tres'}.get(int(x['pts']), '%d de tres' % x['pts'])
        resto = ' en %s, %s, %s%s' % (self._decir_moneda(x['sim']), self._decir_tf(x['tf']), ('sube a ' if x.get('sube') else '') + puntos,
                                      '. Entrada automatica' if auto else '')
        sistema.hablar([('en', 'Long' if x['lado'] == 'LONG' else 'Short'), ('es', resto)])

    def _plan_de_senal(self, sim, tf):
        """El plan del indicador de esa moneda en esa temporalidad, calculado en una sesion invisible. Lanza ValueError con el motivo."""
        tv, res = self._esc_mapa.get(sim), TF_RES.get(tf)
        if not tv or not res:
            raise ValueError('No encuentro %s en sus listas de TradingView.' % sim)
        try:
            con = cdp.CDP(cdp.pagina_grafico())
            try:
                r = self._escanear(con, tv, res, 30)
            finally:
                con.cerrar()
        except cdp.CDPError as e:
            raise ValueError('No encuentro el EZ SNIPER en su grafico (el escaner usa sus ajustes).' if 'sin_indicador' in str(e)
                             else 'TradingView no esta conectado.')
        if r.get('error') or not r.get('filas'):
            raise ValueError('TradingView no devolvio el EZ SNIPER de %s (%s). Pruebe de nuevo.' % (sim, r.get('error') or r.get('motivo')))
        try:
            return cdp.parsear_plan(cdp.datos_de_escaner(r))
        except ValueError as e:
            raise ValueError('%s %s: %s' % (sim.replace('USDT', ''), tf, e))

    # ================= Automatico =================
    def _guardar_auto(self):
        AUTO.write_text(json.dumps(self.auto_dia, ensure_ascii=False, indent=1), encoding='utf-8')

    def _auto_hoy(self):
        """El dia en curso: capital al empezar (para el tope de perdida) y entradas hechas. Se renueva a medianoche."""
        hoy = time.strftime('%Y-%m-%d')
        if self.auto_dia.get('fecha') != hoy and self.equity is not None:
            self.auto_dia = dict(fecha=hoy, inicio=round(self.equity, 4), entradas=[], parado='')
            self._guardar_auto()
        return self.auto_dia

    def _auto_abiertas(self):
        n = sum(1 for p in self.posiciones if (self._vigia_de(p) or {}).get('auto'))
        return n + len(self._auto_en_curso)

    def _marcar_restringida(self, sim):
        """Bitunix rechazo abrir esa moneda por zona: se anota la hora y se guarda (self.lock es RLock, se puede llamar con el tomado)."""
        with self.lock:
            self.restringidas[sim] = time.time()
            try:
                RESTRINGIDAS.write_text(json.dumps(self.restringidas, ensure_ascii=False, indent=1), encoding='utf-8')
            except Exception:
                pass

    def _restringida(self, sim):
        t = self.restringidas.get(sim)
        return bool(t) and time.time() - t < RESTRINGIDA_DIAS * 86400

    def _quitar_restringida(self, sim):
        """Una orden SI entro: la moneda ya no esta restringida."""
        with self.lock:
            if sim in self.restringidas:
                self.restringidas.pop(sim, None)
                try:
                    RESTRINGIDAS.write_text(json.dumps(self.restringidas, ensure_ascii=False, indent=1), encoding='utf-8')
                except Exception:
                    pass

    def _auto_bloqueo(self, sim):
        """Por que el automatico NO puede entrar ahora en esa moneda ('' si puede). Se llama con self.lock tomado."""
        d = self._auto_hoy()
        if self.equity is None or not d.get('fecha'):
            return 'sin datos de la cuenta de Bitunix'
        if self._restringida(sim):
            return 'Bitunix no permite abrir %s desde su zona' % sim.replace('USDT', '')
        perdida = d['inicio'] - self.equity
        tope = float(self.aj.get('auto_perdida_dia', 6))          # 0 = sin pausa por perdida
        if tope > 0 and perdida >= tope:
            if not d.get('parado'):
                d['parado'] = time.strftime('%H:%M')
                self._guardar_auto()
                self.log('AUTOMATICO EN PAUSA hasta mañana: la cuenta perdio $%.2f hoy (tope $%s).' % (perdida, fmt(float(self.aj['auto_perdida_dia']), 2)), 'mal')
                self.evento('aviso', titulo='Automatico en pausa',
                            texto='La cuenta perdio $%.2f hoy (tope $%s). El automatico no abre nada nuevo hasta mañana. '
                                  'Lo que ya esta abierto sigue vigilado.' % (perdida, fmt(float(self.aj['auto_perdida_dia']), 2)))
            return 'tope de perdida del dia'
        if tope > 0 and d.get('parado'):
            return 'tope de perdida del dia'
        if any(p.get('symbol') == sim for p in self.posiciones):
            return 'ya hay una posicion abierta en %s' % sim
        if sim in self._auto_en_curso or any(v.get('sim') == sim and not v.get('hecho') for v in self.vigias.values()):
            return 'ya hay una operacion en curso en %s' % sim
        mx = int(self.aj.get('auto_max_abiertas', 3))
        if self._auto_abiertas() >= mx:
            return 'ya hay %d operaciones automaticas abiertas (tope %d)' % (self._auto_abiertas(), mx)
        if any(e['sim'] == sim and time.time() - e['t'] < 1800 for e in d.get('entradas', [])):
            return 'ya entro en %s hace menos de 30 min' % sim
        return ''

    def _auto(self, x):
        """Entrada automatica: recalcula el plan del indicador en su temporalidad, revisa los topes y pulsa FUEGO."""
        sim, tf, lado = x['sim'], x['tf'], x['lado']
        nom = '%s %s %s' % (sim.replace('USDT', ''), tf, lado)
        with self.lock:
            motivo = self._auto_bloqueo(sim)
            if not motivo:
                self._auto_en_curso.add(sim)
        if motivo:
            self.log('Automatico: no entro en %s (%s).' % (nom, motivo), 'aviso')
            anotar('auto', dict(senal=x, no_entro=motivo))
            return
        pid = None
        try:
            try:
                plan = self._plan_de_senal(sim, tf)
            except ValueError as e:
                raise RuntimeError(str(e))
            permitidos = self.aj.get('auto_pts', [3])
            if ('LONG' if plan['largo'] else 'SHORT') != lado or (plan['pts'] or 0) not in permitidos:
                raise RuntimeError('el panel ya no muestra una señal %s' % ' o '.join('%d/3' % p for p in permitidos))
            # acierto historico de esa moneda (lo que muestra el panel en las filas WIN): no entra donde el EZ SNIPER no ha funcionado
            mw = float(self.aj.get('auto_win_min', 0))
            if mw > 0 and plan.get('pts'):
                est = cdp.estadisticas_win(plan.get('panel')).get('%d/3' % plan['pts'])
                nmin = int(self.aj.get('auto_win_n', 5))
                if not est:
                    raise RuntimeError('el panel no muestra el acierto de las %d/3 en esa moneda' % plan['pts'])
                if est['n'] < nmin:
                    raise RuntimeError('solo %d operaciones %d/3 de historial en esa moneda (pido al menos %d)' % (est['n'], plan['pts'], nmin))
                if est['pct'] < mw:
                    raise RuntimeError('acierto de las %d/3 en esa moneda: %d %% (pido %d %%)' % (plan['pts'], est['pct'], mw))
            r = self.nuevo_plan(plan)
            if not r.get('ok'):
                raise RuntimeError(r.get('motivo', 'plan rechazado'))
            pid = r['plan']['id']
            d = self.planes[pid]
            e1 = d['ents'][0][1]
            if d.get('dif_tv') is not None and abs(d['dif_tv']) > float(self.aj.get('max_dif_grafico_pct', 1.0)):
                raise RuntimeError('el grafico y Bitunix no coinciden (%.1f %% de diferencia)' % abs(d['dif_tv']))
            dist = abs(d['ultimo'] - e1) / e1 * 100 if e1 else 0
            if dist > float(self.aj.get('auto_dist_pct', 1.0)):
                raise RuntimeError('el precio ya se alejo %.2f %% de E1' % dist)
            pl = self.armar(d)
            if pl['err']:
                raise RuntimeError(pl['err'][0])
            d['auto'] = True
            f = self.fuego(pid)
            pid = None                      # fuego ya saco el plan de la lista
            if not f.get('ok'):
                raise RuntimeError(f.get('motivo', 'FUEGO fallo'))
            rid = f['resultado']
            with self.lock:
                ent_nueva = dict(sim=sim, tf=tf, lado=lado, t=time.time(), hora=time.strftime('%H:%M'), real=self.real)
                self._auto_hoy().setdefault('entradas', []).append(ent_nueva)
                self._guardar_auto()
            res = self.resultados.get(rid, {})
            for _ in range(60):             # esperar a que Bitunix responda (las ordenes van en otro hilo)
                if not str(res.get('titulo', '')).startswith('Enviando'):
                    break
                time.sleep(0.5)
            if self.real and res.get('enviadas') == 0:      # no entro nada: se quita la entrada anotada y cae en "no entro"
                with self.lock:
                    ent = self._auto_hoy().get('entradas', [])
                    if ent_nueva in ent:
                        ent.remove(ent_nueva)
                    self._guardar_auto()
                raise RuntimeError(res.get('titulo', 'no se envio ninguna orden'))
            self.refrescar()
            txt = '%s%s · margen $%.2f · SL %s · %dx' % ('' if self.real else 'PRUEBA: ', nom, pl['margen'], fmt(d['sl'], pl['qp']), d['apal'])
            self.log('AUTOMATICO: entro en ' + txt + ' · ' + res.get('titulo', ''), 'ok' if self.real else 'aviso')
            anotar('auto', dict(senal=x, entro=txt, resultado=res.get('titulo')))
            self.evento('auto', resultado=rid, texto=txt)
        except RuntimeError as e:
            self.log('Automatico: no entro en %s (%s).' % (nom, e), 'aviso')
            anotar('auto', dict(senal=x, no_entro=str(e)))
        finally:
            with self.lock:
                self._auto_en_curso.discard(sim)
                if pid:
                    self.planes.pop(pid, None)

    def _vista_auto(self):
        d = self.auto_dia if self.auto_dia.get('fecha') == time.strftime('%Y-%m-%d') else {}
        perd = (d['inicio'] - self.equity) if (d and self.equity is not None) else 0.0
        return dict(activo=bool(self.aj.get('auto')), monedas=len(self.aj.get('auto_monedas', [])),
                    abiertas=self._auto_abiertas(), max=int(self.aj.get('auto_max_abiertas', 3)),
                    perdida=round(perd, 2), tope=float(self.aj.get('auto_perdida_dia', 6)), parado=d.get('parado', '') if d else '',
                    hoy=len(d.get('entradas', [])) if d else 0)

    def apuntar_senal(self, sim, tf):
        """Calcula el EZ SNIPER de esa moneda en esa temporalidad (sin tocar el grafico) y abre Confirmar entrada."""
        try:
            plan = self._plan_de_senal(sim, tf)
        except ValueError as e:
            return dict(ok=False, motivo=str(e))
        self.log('Plan del escaner: %s %s %s, %d entrada(s), SL %s, %dx.' % (
            plan['sim'], 'LONG' if plan['largo'] else 'SHORT', plan['tf'], len(plan['ents']), fmt(plan['sl']), plan['apal']), 'ok')
        return self.nuevo_plan(plan)

    def ver_senal(self, sim, tf):
        """Pone esa moneda (y esa temporalidad, si viene) en el grafico del usuario (solo cuando el lo pide: boton Ver en grafico,
        clic en una señal del escaner o en el nombre de una posicion). Sin temporalidad deja la que tenga el grafico."""
        tv, res = self._esc_mapa.get(sim), TF_RES.get(tf)
        if not tv:
            return dict(ok=False, motivo='No encuentro %s en sus listas de TradingView.' % sim.replace('USDT', ''))
        if tf and not res:
            return dict(ok=False, motivo='No conozco la temporalidad %s.' % tf)
        cambio_tf = "setTimeout(() => c.setResolution(%s), 400); " % json.dumps(res) if res else ''
        try:
            con = cdp.CDP(cdp.pagina_grafico())
            try:
                con.evaluar("(() => { const c = TradingViewApi.activeChart(); c.setSymbol(%s); %sreturn 1; })()" % (json.dumps(tv), cambio_tf))
            finally:
                con.cerrar()
        except Exception as e:
            return dict(ok=False, motivo='No pude cambiar el grafico: %s' % e)
        return dict(ok=True)

    # ================= Apuntar y planes =================
    def apuntar(self):
        try:
            con = cdp.CDP(cdp.pagina_grafico())
            try:
                datos = json.loads(con.evaluar(cdp.JS_PLAN))
            finally:
                con.cerrar()
            plan = cdp.parsear_plan(datos)
        except cdp.CDPError as e:
            threading.Thread(target=self.conectar_tv, kwargs=dict(desde_apuntar=True), daemon=True).start()
            return dict(ok=False, sin_tv=True, motivo='TradingView no esta conectado. Lo estoy conectando: pulse Apuntar de nuevo cuando cargue el grafico.')
        except ValueError as e:
            return dict(ok=False, motivo=str(e))
        except Exception as e:
            return dict(ok=False, motivo='No pude leer el grafico: %s' % e)
        self.log('Plan leido del grafico: %s %s %s, %d entrada(s), SL %s, %dx.' % (
            plan['sim'], 'LONG' if plan['largo'] else 'SHORT', plan['tf'], len(plan['ents']), fmt(plan['sl']), plan['apal']), 'ok')
        return self.nuevo_plan(plan)

    def manual(self, datos):
        try:
            ents = []
            for i, (p, m) in enumerate(datos.get('ents') or [], 1):
                if p:
                    ents.append((i, float(p), float(m)))
            d = dict(sim=str(datos['sim']).strip().upper().replace('.P', ''), largo=bool(datos['largo']), apal=int(float(datos['apal'])),
                     tf='', pts=None, ents=ents, sl=float(datos['sl']), tp1=None, tp2=float(datos['tp']) if datos.get('tp') else None)
            if not ents:
                raise ValueError('falta E1')
        except (KeyError, ValueError, TypeError) as e:
            return dict(ok=False, motivo='Revise los datos: %s.' % e)
        return self.nuevo_plan(d)

    def nuevo_plan(self, d):
        if d['sim'] not in self.cfg['simbolos_permitidos']:
            try:  # releer la lista por si se agrego una moneda sin reiniciar
                self.cfg['simbolos_permitidos'] = self._unir_permitidas(servidor.cargar_config()['simbolos_permitidos'])
            except Exception:
                pass
        if d['sim'] not in self.cfg['simbolos_permitidos']:
            return dict(ok=False, motivo='%s no esta en sus listas de TradingView.\n\nAgreguela a cualquiera de sus listas y el Sniper la toma solo '
                                         'en unos 5 minutos, si Bitunix la deja operar por API.' % d['sim'])
        try:
            d['ultimo'] = self.b.precio(d['sim'])
            d['par'] = self.b.par(d['sim'])
        except Exception as e:
            txt = str(e)
            if '20015' in txt or 'not allowed to trade' in txt:
                txt = 'Bitunix no permite operar %s ahora (moneda suspendida o sin futuros por API).' % d['sim']
            elif '10004' in txt or 'Invalid IP' in txt:
                txt = 'Bitunix rechazo la IP. Su IP ahora es %s: cambiela en la clave de API.' % (self.ip_actual() or 'desconocida')
            else:
                txt = 'No pude consultar el precio y las reglas de %s en Bitunix: %s' % (d['sim'], txt)
            return dict(ok=False, motivo=txt)
        if d.get('px_tv'):
            d['dif_tv'] = (d['ultimo'] / d['px_tv'] - 1) * 100
        # Apalancamiento que Bitunix acepta para esta moneda: si el EZ SNIPER pide mas (o menos), se ajusta solo.
        # Con menos apalancamiento se sube el margen en la misma proporcion: asi la posicion (y el riesgo) queda igual que en el plan.
        mx, mn = int(d['par'].get('maxLeverage') or 0), int(d['par'].get('minLeverage') or 1)
        nuevo = min(d['apal'], mx) if mx else d['apal']
        nuevo = max(nuevo, mn)
        if nuevo != d['apal']:
            k = d['apal'] / nuevo
            d['apal_original'], d['apal'] = d['apal'], nuevo
            d['ents'] = [(n, p, m * k) for n, p, m in d['ents']]
            self.log('Apalancamiento ajustado en %s: %dx -> %dx (lo que acepta Bitunix).' % (d['sim'], d['apal_original'], nuevo), 'aviso')
        total = sum(m for _, _, m in d['ents'])
        d['total_alerta'] = total
        d['margen'] = total
        if self.disponible and total > self.disponible * 0.95:
            d['margen'] = math.floor(self.disponible * 0.9 * 100) / 100
        pid = uuid.uuid4().hex[:10]
        with self.lock:
            self.planes[pid] = d
            if len(self.planes) > 30:
                self.planes.pop(next(iter(self.planes)))
        return dict(ok=True, plan=self.vista_plan(pid))

    def armar(self, d):
        par, ult, largo, sl = d['par'], d['ultimo'], d['largo'], d['sl']
        err, av = [], []
        if d['sim'] not in self.cfg['simbolos_permitidos']:
            err.append('%s no esta en la lista de monedas permitidas.' % d['sim'])
        if d.get('dif_tv') is not None and abs(d['dif_tv']) > float(self.aj.get('max_dif_grafico_pct', 1.0)):
            sugerencia = ('Pruebe de nuevo en unos segundos.' if str(d.get('sim_tv') or '').endswith('USDT.P')
                          else 'Use %s.P en su lista de TradingView.' % d['sim'])
            err.insert(0, 'El grafico (%s a %s) y Bitunix (%s) no coinciden: %.1f %% de diferencia. El stop y las entradas no sirven aqui. %s'
                       % (d.get('sim_tv') or d['sim'], fmt(d['px_tv'], 8), fmt(ult, 8), abs(d['dif_tv']), sugerencia))
        if par.get('symbolStatus') != 'OPEN' or not par.get('isApiSupported', True):
            err.append('Bitunix no deja operar %s por API ahora.' % d['sim'])
        if not int(par.get('minLeverage') or 1) <= d['apal'] <= int(par.get('maxLeverage') or 1000):
            err.append('Apalancamiento fuera de rango (maximo %sx).' % par.get('maxLeverage'))
        e1 = d['ents'][0][1]
        if (largo and not sl < e1) or (not largo and not sl > e1):
            err.append('El stop loss esta del lado equivocado.')
        if (largo and ult <= sl) or (not largo and ult >= sl):
            err.append('El precio de mercado (%s) ya paso el stop loss (%s): la operacion se cerraria al entrar.' % (fmt(ult, 8), fmt(sl, 8)))
        k = d['margen'] / d['total_alerta'] if d['total_alerta'] else 1
        bp, qp = int(par.get('basePrecision') or 0), int(par.get('quotePrecision') or 0)
        minq = float(par.get('minTradeVolume') or 0)
        filas = []
        for n, p, m in d['ents']:
            cruzada = ((p >= ult) if largo else (p <= ult)) or bool(d.get('marcas', {}).get(n))
            tipo = 'MERCADO' if (n == 1 or cruzada) else 'LIMITE'
            px = ult if tipo == 'MERCADO' else p
            qty = abajo(m * k * d['apal'] / px, bp)
            if qty < minq:
                err.append('E%d queda en %s, bajo el minimo de Bitunix (%s). Suba el margen.' % (n, fmt(qty), fmt(minq)))
            filas.append(dict(n=n, tipo=tipo, px=px, margen=m * k, qty=qty))
        margen = sum(f['margen'] for f in filas)
        if self.disponible is not None and margen > self.disponible * 0.98:
            err.append('El margen $%.2f no cabe en su saldo ($%.2f).' % (margen, self.disponible))
        if margen > self.cfg['max_margen_total_usd']:
            err.append('El margen pasa el tope de config.json ($%.0f).' % self.cfg['max_margen_total_usd'])
        if self._restringida(d['sim']):
            av.append('Bitunix rechazo %s hace poco: no permite abrirla desde su zona. Puede que esta tampoco entre.' % d['sim'].replace('USDT', ''))
        if any(p.get('symbol') == d['sim'] for p in self.posiciones):
            av.append('Ya tiene una posicion abierta en %s.' % d['sim'])
        if d.get('apal_original'):
            av.append('Bitunix acepta %sx en %s: uso %dx en vez de %dx del EZ SNIPER. Subi el margen en la misma proporcion para que la posicion '
                      'y el riesgo queden igual que en el plan.' % ('hasta %s' % par.get('maxLeverage') if d['apal_original'] > d['apal'] else 'desde %s' % par.get('minLeverage'),
                                                                 d['sim'], d['apal'], d['apal_original']))
        if abs(d['margen'] - d['total_alerta']) > 0.005:
            av.append('Margen reducido de $%.2f (alerta) a $%.2f para su saldo.' % (d['total_alerta'], d['margen']))
        qt = sum(f['qty'] for f in filas)
        avg = sum(f['qty'] * f['px'] for f in filas) / qt if qt else 0
        riesgo = sum(f['qty'] * abs(f['px'] - sl) for f in filas)
        rp = d.get('riesgo_panel')
        if rp:
            rp_esc = rp * (d['margen'] / d['total_alerta'] if d['total_alerta'] else 1)
            if rp_esc > 0 and abs(riesgo - rp_esc) / rp_esc > self.aj['aviso_riesgo_pct'] / 100.0:
                av.append('Mi calculo de riesgo ($%.2f) difiere del panel del EZ SNIPER ($%.2f). Revise el SL y las cantidades.' % (riesgo, rp_esc))
        cp = d.get('capital_panel')
        if cp and self.disponible and cp > self.aj['aviso_capital_veces'] * self.disponible:
            av.append('El capital del cuadro ($%s) es mas de %s veces su saldo disponible ($%.2f).' % (fmt(cp, 2), fmt(self.aj['aviso_capital_veces'], 1), self.disponible))
        if e1 and abs(ult - e1) / e1 * 100 > self.aj['aviso_precio_pct']:
            av.append('El precio de mercado (%s) esta a %.1f %% de E1 (%s).' % (fmt(ult, qp), abs(ult - e1) / e1 * 100, fmt(e1, qp)))
        if self.aj['manejo'] == 'A' and not (d.get('tp1') and d.get('tp2')):
            av.append('Manejo EZ SNIPER, pero el panel no trae TP1/TP2 en esta señal: se opera sin esos niveles.')
        return dict(filas=filas, margen=margen, avg=avg, riesgo=riesgo, qp=qp, bp=bp, err=err, av=av, rp=rp)

    def vista_plan(self, pid):
        """El plan listo para dibujar en 'Confirmar entrada' (textos ya formateados)."""
        d = self.planes[pid]
        pl = self.armar(d)
        qp, bp = pl['qp'], pl['bp']
        qt = sum(f['qty'] for f in pl['filas'])
        filas = [dict(n=f['n'], tipo=f['tipo'], margen='$%.2f' % f['margen'], precio=miles(f['px'], qp), cantidad=miles(f['qty'], bp)) for f in pl['filas']]
        resumen = [('Cuadro', '%d entradas' % len(pl['filas']), '', ''),
                   ('AVG cuadro', miles(pl['avg'], qp), '', ''),
                   ('Stop loss', miles(d['sl'], qp), 'down', '')]
        if self.aj['manejo'] == 'A':
            resumen.append(('TP', miles(d['tp2'], qp) if d.get('tp2') else 'sin TP', 'up', ''))
            if d.get('tp1'):
                resumen.append(('TP1', miles(d['tp1'], qp), 'up', 'cierra 50 % · SL al precio medio · cancela limites'))
        else:
            rr = abs(pl['avg'] - d['sl']) * float(self.aj['be_r'])
            be = pl['avg'] + (rr if d['largo'] else -rr)
            tp_txt = ('TP2 %s' % miles(d['tp2'], qp)) if (self._regla_tp1(d) and d.get('tp2')) else 'sin TP'
            resumen += [('TP', tp_txt, 'up', ''),
                        ('BE calculado 1:1', miles(be, qp), 'info', 'desde el precio medio real; baja si entran E2/E3'),
                        ('Al llegar al BE', 'SL al precio medio · cierra %d %% (≈%s) · cancela limites' % (self.aj['parcial_pct'], fmt(qt * float(self.aj['parcial_pct']) / 100, bp)), '', '')]
            if self._regla_tp1(d):
                sl_as = pl['avg'] + (d['tp1'] - pl['avg']) * float(self.aj.get('tp1_sl_frac', 0.5))
                resumen.append(('Al llegar al TP1 %s' % miles(d['tp1'], qp), 'cierra otro %d %% · SL a %s (ganancia asegurada) · el resto corre al TP2' % (
                    float(self.aj.get('tp1_parcial_pct', 25)), miles(sl_as, qp)), 'up', ''))
        pct = 100 * pl['riesgo'] / self.disponible if self.disponible else 0
        nota = ('%.1f %% del saldo' % pct if self.disponible else '') + (' · panel $%.2f' % (pl['rp'] * (d['margen'] / d['total_alerta'] if d['total_alerta'] else 1)) if pl.get('rp') else '')
        resumen.append(('Riesgo si salta el SL', '-$%.2f' % pl['riesgo'], 'down', nota))
        # niveles solo para dibujar el grafico (no cambian ningun calculo)
        lineas = [dict(n='E%d' % f['n'], px=float(f['px']), tono='info') for f in pl['filas']]
        lineas.append(dict(n='SL', px=float(d['sl']), tono='down'))
        if d.get('tp1'):
            lineas.append(dict(n='TP1', px=float(d['tp1']), tono='up'))
        if d.get('tp2'):
            lineas.append(dict(n='TP2' if d.get('tp1') else 'TP', px=float(d['tp2']), tono='up'))
        return dict(id=pid, sim=d['sim'], largo=d['largo'], apal=d['apal'], tf=d.get('tf', ''), pts=d.get('pts'),
                    niveles=dict(dec=qp, lineas=lineas),
                    ultimo=miles(d['ultimo'], qp), margen=round(d['margen'], 2), panel=d.get('panel_celdas') or [],
                    filas=filas, resumen=[dict(etiqueta=a, valor=b, tono=c, nota=n) for a, b, c, n in resumen],
                    avisos=pl['av'], errores=pl['err'], ok=not pl['err'], real=self.real)

    def _velas_cerradas(self, sim, tf, limite=70):
        """Velas CERRADAS de Bitunix [t_ms, o, h, l, c], de vieja a nueva (su kline no manda la que esta en curso).
        Solo se vuelven a pedir cuando ya deberia haber una nueva. Guarda 70 y devuelve las [limite] ultimas."""
        clave, paso, ahora = (sim, tf), TF_MIN[tf] * 60000, _hora_ms()
        with self.lock:
            pedido, velas = self._velas_cache.get(clave, (0, None))
            if velas and (ahora < velas[-1][0] + 2 * paso or ahora - pedido < 2000):
                return velas[-limite:]
            if velas:
                self._velas_cache[clave] = (ahora, velas)          # quien llegue mientras tanto usa la guardada
        try:  # la peticion va sin el lock: no debe frenar al vigilante
            datos = Bitunix.publico('/api/v1/futures/market/kline', {'symbol': sim, 'interval': tf, 'limit': 70})
            nuevas = sorted(([int(float(v['time'])), float(v['open']), float(v['high']), float(v['low']), float(v['close'])] for v in datos),
                            key=lambda v: v[0])
            if not nuevas:
                raise RuntimeError('no llego ninguna vela')
        except Exception:
            if velas and _hora_ms() - (velas[-1][0] + 2 * paso) <= 120000:
                return velas[-limite:]
            raise
        with self.lock:
            actual = self._velas_cache.get(clave, (0, None))[1]
            if actual and actual[-1][0] > nuevas[-1][0]:          # otra peticion ya trajo algo mas nuevo
                nuevas = actual
            if clave not in self._velas_cache and len(self._velas_cache) >= 40:
                self._velas_cache.clear()
            self._velas_cache[clave] = (ahora, nuevas)
        return nuevas[-limite:]

    def _precio_vivo(self, sim):
        """Ultimo precio (guardado 0,8 s). De paso anota el maximo y minimo vistos en cada minuto."""
        with self.lock:
            t, px = self._vivo_cache.get(sim, (0, 0.0))
        pedido = _hora_ms()
        if pedido - t < 800:                      # se cuenta desde que se pidio: el telefono pregunta cada segundo
            return px
        px = float(Bitunix.publico('/api/v1/futures/market/tickers', {'symbols': sim})[0]['lastPrice'])
        if not px > 0:
            raise RuntimeError('precio no valido')
        ahora = _hora_ms()
        minuto = ahora - ahora % 60000
        with self.lock:
            if sim not in self._vivo_cache and len(self._vivo_cache) >= 40:
                self._vivo_cache.clear()
                self._extremos.clear()
            self._vivo_cache[sim] = (pedido, px)
            vistos = {k: v for k, v in self._extremos.get(sim, {}).items() if k >= minuto - 120000}
            hi, lo = vistos.get(minuto, (px, px))
            vistos[minuto] = (max(hi, px), min(lo, px))
            self._extremos[sim] = vistos
        return px

    @staticmethod
    def _armar_velas(cerradas, paso, piezas, precio, ahora, extremos):
        """Cerradas + la(s) que Bitunix aun no publica (maximo 3; la ultima siempre es la del momento).
        paso = ms de la temporalidad; piezas = [(ms, velas mas finas cerradas)] de mayor a menor; extremos = {minuto: (hi, lo)}."""
        velas = [list(v) for v in cerradas]
        ult = velas[-1]
        if ult[0] + paso > ahora + 5000:          # si la ultima ya fuera la que esta en curso, solo se le pone el precio
            ult[2], ult[3], ult[4] = max(ult[2], precio), min(ult[3], precio), precio
            return velas
        base = ult[0] + paso                      # si hay una cerrada, ya estamos al menos en la siguiente (reloj algo atrasado)
        ahora = max(ahora, base)
        inicio = max(base, base + ((ahora - base) // paso - 2) * paso)
        while inicio <= ahora:
            fin, sigue, usadas = inicio + paso, inicio, []
            for ms, lista in piezas:              # cada escala sigue donde acabo la anterior: nada se cuenta dos veces
                for v in lista:
                    if v[0] >= sigue and v[0] + ms <= fin:
                        usadas.append(v)
                        sigue = v[0] + ms
            actual = ahora < fin
            if usadas or actual:
                o = usadas[0][1] if usadas else velas[-1][4]
                altos, bajos = [v[2] for v in usadas] + [o], [v[3] for v in usadas] + [o]
                for minuto, (hi, lo) in extremos.items():
                    if sigue <= minuto < fin:
                        altos.append(hi)
                        bajos.append(lo)
                c = precio if actual else usadas[-1][4]
                velas.append([inicio, o, max(altos + [c]), min(bajos + [c]), c])
            inicio = fin
        return velas

    def velas(self, sim, tf):
        """Velas para el grafico de 'Confirmar entrada' del telefono: [t_ms, o, h, l, c] de vieja a nueva, la ultima en vivo."""
        sim, tf = str(sim).strip().upper(), str(tf).lower()
        if not re.fullmatch(r'[A-Z0-9]{2,30}', sim):
            return dict(ok=False, motivo='Moneda no valida.')
        if tf not in TF_MIN:
            return dict(ok=False, motivo='Temporalidad no valida.')
        try:
            cerradas = self._velas_cerradas(sim, tf)
            piezas = []
            for escala in VELAS_PIEZAS[tf]:
                try:
                    piezas.append((TF_MIN[escala] * 60000, self._velas_cerradas(sim, escala)))
                except Exception:
                    pass                          # falta una escala auxiliar: se sigue con las demas
            precio = self._precio_vivo(sim)       # sin precio en vivo no se enseña un precio viejo como actual
        except Exception as e:
            return dict(ok=False, motivo='No pude leer las velas de Bitunix: %s' % e)
        with self.lock:
            extremos = dict(self._extremos.get(sim, {}))
        velas = self._armar_velas(cerradas, TF_MIN[tf] * 60000, piezas, precio, _hora_ms(), extremos)
        return dict(ok=True, sim=sim, tf=tf, velas=velas[-70:], vivo=precio)

    def cambiar_margen(self, pid, margen):
        with self.lock:
            d = self.planes.get(pid)
            if not d:
                return dict(ok=False, motivo='El plan ya no existe: pulse Apuntar de nuevo.')
            if margen > 0:
                d['margen'] = float(margen)
        return dict(ok=True, plan=self.vista_plan(pid))

    # ================= FUEGO: envio y pantalla de resultado =================
    def _cuerpos(self, d, pl, hedge):
        lado = 'BUY' if d['largo'] else 'SELL'

        def base(qty, etiqueta, mercado, px=None):
            c = dict(symbol=d['sim'], qty=fmt(qty, pl['bp']), side=lado, orderType='MARKET' if mercado else 'LIMIT',
                     slPrice=fmt(d['sl'], pl['qp']), slStopType='MARK_PRICE',
                     clientId='sn%s%s' % (uuid.uuid4().hex[:12], ''.join(ch for ch in etiqueta if ch.isdigit())))
            if hedge:
                c['tradeSide'] = 'OPEN'
            if not mercado:
                c['price'] = fmt(px, pl['qp'])
                c['effect'] = 'GTC'
            if self.aj['manejo'] == 'A':
                tp_orden = d.get('tp2')
            elif self._regla_tp1(d):
                tp_orden = d.get('tp2')           # el TP1 lo maneja el vigilante (parcial + SL asegurado); lo que queda corre al TP2
            else:
                tp_orden = d.get('tp1') if self.aj.get('tp1_extra') else None
            if tp_orden:
                c['tpPrice'] = fmt(tp_orden, pl['qp'])
                c['tpStopType'] = 'MARK_PRICE'
                if self.aj.get('tp_limite', True):
                    c['tpOrderType'] = 'LIMIT'          # al llegar al TP se deja una orden limite (no a mercado)
                    c['tpOrderPrice'] = c['tpPrice']
            return c
        out = []
        mer = [f for f in pl['filas'] if f['tipo'] == 'MERCADO']
        if mer:
            out.append(('+'.join('E%d' % f['n'] for f in mer), base(sum(f['qty'] for f in mer), 'E' + ''.join(str(f['n']) for f in mer), True)))
        for f in pl['filas']:
            if f['tipo'] == 'LIMITE':
                out.append(('E%d' % f['n'], base(f['qty'], 'E%d' % f['n'], False, f['px'])))
        return out

    def _regla_tp1(self, d):
        """Regla del TP1 (manejo Original): al llegar al TP1 cierra otro parcial, sube el SL a ganancia y el resto corre al TP2."""
        return bool(self.aj.get('tp1_regla', True)) and self.aj.get('manejo') == 'B' and bool(d.get('tp1'))

    def fuego(self, pid):
        with self.lock:
            d = self.planes.get(pid)
        if not d:
            return dict(ok=False, motivo='El plan ya no existe: pulse Apuntar de nuevo.')
        pl = self.armar(d)
        if pl['err']:
            return dict(ok=False, motivo='No se puede enviar: ' + pl['err'][0])
        real = self.real
        cuerpos = self._cuerpos(d, pl, self.es_hedge())
        anotar('fuego', dict(modo='real' if real else 'prueba', simbolo=d['sim'], apal=d['apal'], ordenes=[c for _, c in cuerpos]))
        textos = ['Apalancamiento %dx en %s' % (d['apal'], d['sim'])]
        for et, c in cuerpos:
            textos.append(('Mercado %s %s (%s) con SL %s' % (c['side'], c['qty'], et, c['slPrice'])) if c['orderType'] == 'MARKET'
                          else ('Limite %s %s a %s con SL' % (et, c['qty'], c['price'])))
        hay_mercado = any(c['orderType'] == 'MARKET' for _, c in cuerpos)
        if hay_mercado:
            textos.append('SL %s en la posicion entera' % fmt(d['sl'], pl['qp']))
        rid = uuid.uuid4().hex[:10]
        clave = '%s|%s' % (d['sim'], 'L' if d['largo'] else 'S')
        res = dict(id=rid, real=real, titulo='Enviando a Bitunix...' if real else 'Simulacion: no se envio nada a Bitunix',
                   tono='warn' if real else 'info', pasos=[dict(texto=t, estado='pend', ms='') for t in textos],
                   clave=clave, sim=d['sim'], qp=pl['qp'], bp=pl['bp'], sl=d['sl'], tp2=d.get('tp2'))
        with self.lock:
            self.resultados[rid] = res
            self.planes.pop(pid, None)
        if not real:
            for p in res['pasos']:
                p.update(estado='ok', ms='simulado')
            self.log('PRUEBA: enviaria %d orden(es) de %s a %dx.' % (len(cuerpos), d['sim'], d['apal']), 'aviso')
            return dict(ok=True, resultado=rid)
        threading.Thread(target=self._enviar, args=(res, d, pl, cuerpos, hay_mercado), daemon=True).start()
        return dict(ok=True, resultado=rid)

    def _enviar(self, res, d, pl, cuerpos, hay_mercado):
        def paso(i, fn):
            t0 = time.time()
            try:
                r = fn()
                res['pasos'][i].update(estado='ok', ms='%d ms' % int((time.time() - t0) * 1000))
                return r
            except Exception as e:
                res['pasos'][i].update(estado='mal', ms=str(e)[:70])
                anotar('error', dict(paso=res['pasos'][i]['texto'], error=str(e)))
                raise
        try:
            paso(0, lambda: self.b.apalancamiento(d['sim'], d['apal']))
        except Exception:
            res['enviadas'] = 0
            res.update(titulo='No se envio nada: fallo el apalancamiento', tono='down')
            return
        enviadas, mercado_ok, restr = 0, False, False
        for k, (et, c) in enumerate(cuerpos, 1):
            if restr:                                   # Bitunix ya dijo que esta moneda no se abre desde esta zona
                res['pasos'][k].update(estado='mal', ms='no enviada')
                continue
            try:
                try:
                    r = paso(k, lambda c=c: self.b.orden(c))
                except Exception as e1:
                    if 'code=300108' in str(e1) or 'tpOrderType' not in c:
                        raise
                    c = {kk: vv for kk, vv in c.items() if kk not in ('tpOrderType', 'tpOrderPrice')}      # reintento sin TP limite
                    self.log('Bitunix no acepto el TP como orden limite; reintento %s con el TP normal.' % et, 'aviso')
                    r = paso(k, lambda c=c: self.b.orden(c))
                enviadas += 1
                self._quitar_restringida(d['sim'])
                mercado_ok = mercado_ok or c['orderType'] == 'MARKET'
                anotar('orden', dict(entrada=et, cuerpo=c, respuesta=r))
            except Exception as e2:
                if 'code=300108' in str(e2):
                    restr = True
                    res['pasos'][k].update(estado='mal', ms='no permitida en su zona')
                    self._marcar_restringida(d['sim'])
        if hay_mercado:
            i_sl = len(res['pasos']) - 1
            if mercado_ok:
                def sl_posicion():
                    pid, qty = None, None
                    for _ in range(12):
                        for p in self.b.posiciones():
                            if p.get('symbol') == d['sim'] and (str(p.get('side')).upper() in ('BUY', 'LONG')) == d['largo']:
                                pid, qty = str(p['positionId']), p['qty']
                        if pid:
                            break
                        time.sleep(0.5)
                    if not pid:
                        raise RuntimeError('no aparece la posicion')
                    r1 = self.b.mover_sl(d['sim'], pid, fmt(d['sl'], pl['qp']))
                    if isinstance(r1, tuple):
                        self.b.poner_sl(d['sim'], pid, fmt(d['sl'], pl['qp']), str(qty))
                try:
                    paso(i_sl, sl_posicion)
                except Exception:
                    pass
            else:
                res['pasos'][i_sl].update(estado='mal', ms='sin orden a mercado')
        if enviadas and (self.aj['manejo'] == 'B' or d.get('tp1')):
            with self.lock:
                self.vigias[res['clave']] = dict(sim=d['sim'], largo=d['largo'], sl=d['sl'], t=time.time(), bp=pl['bp'], qp=pl['qp'],
                                                 tf=d.get('tf', ''), minq=float(d['par'].get('minTradeVolume') or 0),
                                                 auto=bool(d.get('auto')))
                if self._regla_tp1(d):
                    self.vigias[res['clave']].update(tp1=d['tp1'], tp2=d.get('tp2'))
                if self.aj['manejo'] == 'A':
                    self.vigias[res['clave']].update(nivel=d['tp1'], pct=50.0)
                self._guardar_vigias()
            self.log('Vigilante activado para %s: al %s SL al precio medio, cierra %d %% y cancela limites.' % (
                d['sim'], ('TP1 (%s)' % fmt(d['tp1'], pl['qp'])) if self.aj['manejo'] == 'A' else 'BE (%.1fR)' % float(self.aj['be_r']),
                50 if self.aj['manejo'] == 'A' else self.aj['parcial_pct']), 'ok')
        ok_todo = enviadas == len(cuerpos)
        res['enviadas'] = enviadas                  # antes del titulo: el automatico espera a que el titulo deje de decir 'Enviando'
        if restr and enviadas == 0:
            nom = d['sim'].replace('USDT', '')
            self.log('Bitunix no permite abrir %s desde su zona (code=300108): no se envio nada. Se recuerda %d dias.' % (nom, RESTRINGIDA_DIAS), 'mal')
            res.update(titulo='Bitunix no permite abrir %s desde su zona: no se envio nada' % nom, tono='down')
            self.refrescar()
            return
        res.update(titulo='Operacion enviada a Bitunix' if ok_todo else 'Enviadas %d de %d ordenes: revise las que fallaron' % (enviadas, len(cuerpos)),
                   tono='up' if ok_todo else 'warn')
        self.refrescar()

    def vista_resultado(self, rid):
        res = self.resultados.get(rid)
        if not res:
            return dict(ok=False, motivo='resultado desconocido')
        out = {k: res[k] for k in ('id', 'real', 'titulo', 'tono', 'pasos', 'clave', 'sim')}
        v = self.vigias.get(res['clave'])
        qp, bp = res['qp'], res['bp']
        if v and not v.get('hecho') and res['real']:
            if v.get('avg'):
                l1 = 'Vigilante activo · %s · precio %s · posicion %s a %s' % (res['sim'], miles(v['ult'], qp), fmt(v['qty'], bp), miles(v['avg'], qp))
                l2 = ('TP1 %s: %s · SL %s · TP2 %s' % (miles(v['be'], qp), 'hecho' if v.get('sl_ok') else 'pendiente', miles(res['sl'], qp),
                                                      miles(res['tp2'], qp) if res.get('tp2') else '—')) if v.get('nivel') else \
                     ('BE %s: %s · SL %s · TP1 —' % (miles(v['be'], qp), 'hecho' if v.get('sl_ok') else 'pendiente', miles(res['sl'], qp)))
            else:
                l1, l2 = 'Vigilante activo · %s · esperando la posicion...' % res['sim'], 'BE: pendiente · SL %s · TP1 —' % miles(res['sl'], qp)
            out['vigilante'] = dict(activo=True, lineas=[l1, l2])
        elif v and v.get('hecho'):
            out['vigilante'] = dict(activo=False, lineas=['Vigilante terminado (%s) · %s' % (v.get('fin', ''), res['sim'])])
        else:
            out['vigilante'] = None
        return dict(ok=True, resultado=out)

    # ================= vigilante =================
    def _guardar_vigias(self):
        VIGIAS.write_text(json.dumps(self.vigias, ensure_ascii=False, indent=1), encoding='utf-8')

    def parar_vigia(self, k):
        with self.lock:
            v = self.vigias.get(k)
            if v and not v.get('hecho'):
                v['hecho'], v['fin'] = True, 'parado a mano'
                self._guardar_vigias()
                self.log('Vigilante de %s parado a mano.' % v['sim'], 'aviso')
        return dict(ok=True)

    def _bucle_vigia(self):
        while not self.apagar.is_set():
            self.apagar.wait(VIGIA_CADA_S)
            try:
                with self.lock:
                    activos = [(k, v) for k, v in self.vigias.items() if not v.get('hecho')]
                if not activos:
                    continue
                pos = self.b.posiciones()
                try:
                    precios = self.b.precios(sorted({v['sim'] for k, v in activos}))
                except Exception:
                    precios = {}                                 # si falla la llamada conjunta, cada vigia pide el suyo
                for k, v in activos:
                    self._vigiar(k, v, pos, precios)
            except Exception as e:
                self.log('Vigia: %s' % e, 'mal')
                self.apagar.wait(10)

    def _vigiar(self, k, v, pos, precios=None):
        q = self.log
        if v.get('hecho'):
            return
        if time.time() < self._pausa_vig.get(k, 0):
            return                          # se esta cerrando todo
        ps = [p for p in pos if p.get('symbol') == v['sim'] and (str(p.get('side')).upper() in ('BUY', 'LONG')) == v['largo']]
        if not ps:
            if v.get('vista'):
                for clave in ('mk_be', 'mk_tp1'):
                    oid = (v.get(clave) or {}).get('oid')
                    if oid:
                        try:
                            self.b.cancelar(v['sim'], [oid])
                        except Exception:
                            pass
                        v[clave]['oid'] = None
                try:
                    self._cancelar_limites(v)
                except Exception as e:
                    q('Vigia %s: no pude cancelar los limites: %s' % (v['sim'], e), 'mal')
                    return
                v['hecho'], v['fin'] = True, 'cerrada'
                with self.lock:
                    self._guardar_vigias()
                q('Vigia %s: la posicion cerro; limites cancelados.' % v['sim'], 'aviso')
            elif time.time() - v['t'] > 6 * 3600:
                v['hecho'], v['fin'] = True, 'sin posicion'
                with self.lock:
                    self._guardar_vigias()
            return
        p = ps[0]
        v['vista'] = True
        avg, qty, pid = float(p['avgOpenPrice']), float(p['qty']), str(p['positionId'])
        v['pid'] = pid
        r = abs(avg - v['sl'])
        if r <= 0 and not v.get('be_fijo'):
            return
        be = float(v['be_fijo']) if v.get('be_fijo') else (v['nivel'] if v.get('nivel') else avg + (r if v['largo'] else -r) * float(self.aj['be_r']))
        pct = v.get('pct', float(self.aj['parcial_pct']))
        ult = (precios or {}).get(v['sim']) or self.b.precio(v['sim'])
        v['avg'], v['qty'], v['be'], v['ult'] = avg, qty, be, ult
        if self._cambio_manual(v, pid, qty, ult):
            return
        if time.time() - v.get('t_lim', 0) > 20:
            v['t_lim'] = time.time()
            try:
                dd = self.b.ordenes_pendientes(v['sim'])
                ll = dd.get('orderList') if isinstance(dd, dict) else dd
                v['lim'] = sum(1 for o in (ll or []) if str(o.get('clientId', '')).startswith('sn') and not o.get('reduceOnly')
                               and (str(o.get('side')).upper() == 'BUY') == v['largo'])
            except Exception:
                pass
        if v.get('be_hecho') and not v.get('tp1_ok'):
            if v.get('colchon') == 'pendiente':
                self._colchon_be(v, ult, avg, qty, pid)
            if v.get('solo_colchon'):
                if v.get('colchon') != 'pendiente':
                    v['hecho'], v['fin'] = True, 'BE'
                    with self.lock:
                        self._guardar_vigias()
                    q('Vigia %s: break even completado. La posicion sigue abierta sin riesgo.' % v['sim'], 'ok')
            else:
                self._etapa_tp1(v, ult, avg, qty, pid)
            return
        if not ((v['largo'] and ult >= be) or (not v['largo'] and ult <= be)):
            est = v.get('mk_be')
            if v.get('sl_ok') and not v.get('parcial_ok') and est and v.get('colchon') in (None, 'pendiente') \
                    and float(self.aj.get('be_colchon_pct', 0)) > 0 and time.time() - est['t0'] > float(self.aj.get('parcial_maker_espera_s', 120)):
                # el precio se devolvio y el parcial sigue sin cobrarse: su orden limite se deja en el libro, pero el stop sube el colchon
                falta = abajo(est['cant'] - (est['qty_ini'] - qty), v['bp'])
                if falta > 0 and falta >= v.get('minq', 0):
                    v['colchon'] = 'pendiente'
                    self._colchon_be(v, ult, avg, qty, pid)
                elif v.get('colchon') != 'puesto':
                    if not v.get('colchon_rev'):
                        self._colchon_si_no_alcanza(v, avg, qty)   # el parcial se cobro mientras tanto: se revisa si alcanza para las comisiones
                    if v.get('colchon') == 'pendiente':
                        self._colchon_be(v, ult, avg, qty, pid)    # y si no alcanza, el stop sube ya (sin esperar a que vuelva al BE)
            return
        hedge = self.es_hedge()
        if v.get('colchon') != 'puesto':
            v['be_nivel'] = avg                                # el stop que el propio vigilante va a poner (para no confundirlo con un cambio suyo)
        if not v.get('sl_ok') and v.get('sl_usuario') and self._mas_protector(v, float(v['sl_usuario']), avg):
            v['sl_ok'] = True                                  # su stop a mano ya protege mas que el BE: no se toca
            q('Vigia %s: llego al nivel (%s). Su stop en %s ya protege mas que el BE; lo dejo.' % (
                v['sim'], fmt(be, v['qp']), fmt(v['sl_usuario'], v['qp'])), 'ok')
        elif not v.get('sl_ok'):
            q('Vigia %s: llego al nivel (%s). Subo el SL al precio medio %s...' % (v['sim'], fmt(be, v['qp']), fmt(avg, v['qp'])), 'aviso')
        if not v.get('sl_ok'):
            try:
                tipo = 'MARK_PRICE' if self.aj.get('be_stop') == 'MARK_PRICE' else 'LAST_PRICE'   # en BE dispara por el ultimo precio (el de marca llega tarde en caidas rapidas)
                def poner(tp):
                    r = self.b.mover_sl(v['sim'], pid, fmt(avg, v['qp']), tp)
                    if isinstance(r, tuple):
                        r = self.b.poner_sl(v['sim'], pid, fmt(avg, v['qp']), fmt(qty, v['bp']), tp)
                    return r
                try:
                    r1 = poner(tipo)
                    if tipo == 'LAST_PRICE':
                        time.sleep(1)
                        if not self._sl_en(v['sim'], pid, avg, v['qp']):
                            raise RuntimeError('no quedo el stop')
                except RuntimeError as e:
                    if tipo != 'LAST_PRICE':
                        raise
                    q('Vigia %s: Bitunix no acepto el stop por ultimo precio (%s); uso el precio de marca.' % (v['sim'], e), 'aviso')
                    r1 = poner('MARK_PRICE')
                anotar('vigia', dict(paso='sl_a_entrada', sim=v['sim'], precio=avg, respuesta=r1))
                time.sleep(1)
                if not self._sl_en(v['sim'], pid, avg, v['qp']):
                    raise RuntimeError('Bitunix no dejo el stop en %s (lo reintento)' % fmt(avg, v['qp']))
                v['sl_ok'] = True
                v.pop('sl_usuario', None)
                q('Vigia %s: SL movido al precio medio.' % v['sim'], 'ok')
            except Exception as e:
                q('Vigia %s: no pude mover el SL: %s (reintento)' % (v['sim'], e), 'mal')
                anotar('error', dict(paso='vigia sl', error=str(e)))
        if v.get('sl_ok') and not v.get('parcial_ok'):
            v.setdefault('qty0', qty)                  # cantidad antes de cualquier parcial (el % del TP1 se calcula sobre ella)
            cant = abajo(qty * pct / 100.0, v['bp'])
            if cant < v.get('minq', 0):
                v['parcial_ok'] = True
                q('Vigia %s: el %d %% queda bajo el minimo de Bitunix; no cierro parcial.' % (v['sim'], pct), 'aviso')
                if pct > 0 and float(self.aj.get('be_colchon_pct', 0)) > 0 and not v.get('colchon'):
                    v['colchon'] = 'pendiente'             # el parcial no se cobra: luego se sube el stop un poco para pagar comisiones
            elif self._parcial(v, pid, qty, cant, 'mk_be', 'del BE (%d %%)' % pct):
                v['parcial_ok'] = True
                if not (v.get('mk_be') or {}).get('sin_llenar'):
                    if pct > 0 and not v.get('colchon_rev'):
                        self._colchon_si_no_alcanza(v, avg, qty)   # el parcial si se cobro: el stop sube solo si no alcanza para las comisiones
                    elif v.get('colchon') == 'pendiente' and not v.get('colchon_pct'):
                        v['colchon'] = 'no'                    # al final si se cobro: el stop se queda en la entrada
                elif pct > 0 and float(self.aj.get('be_colchon_pct', 0)) > 0 and not v.get('colchon'):
                    v['colchon'] = 'pendiente'             # el parcial se rindio sin llenar
        if v.get('sl_ok') and not v.get('limites_ok') and not self.aj.get('cancelar_limites', True):
            v['limites_ok'] = True
        if v.get('sl_ok') and not v.get('limites_ok'):
            try:
                self._cancelar_limites(v)
                v['limites_ok'] = True
                q('Vigia %s: limites pendientes cancelados.' % v['sim'], 'ok')
            except Exception as e:
                q('Vigia %s: no pude cancelar los limites: %s (reintento)' % (v['sim'], e), 'mal')
                anotar('error', dict(paso='vigia limites', error=str(e)))
        if v.get('sl_ok') and v.get('parcial_ok') and v.get('limites_ok'):
            if v.get('tp1') and self.aj.get('tp1_regla', True) and not v.get('tp1_ok'):
                v['be_hecho'] = True
                q('Vigia %s: break even completado. Sigo vigilando el TP1 (%s).' % (v['sim'], fmt(v['tp1'], v['qp'])), 'ok')
            elif v.get('colchon') == 'pendiente':
                v['be_hecho'] = v['solo_colchon'] = True      # sigue vigilando solo para subir el stop del colchon
                q('Vigia %s: break even completado. Sigo vigilando para cubrir comisiones.' % v['sim'], 'ok')
            else:
                v['hecho'], v['fin'] = True, 'BE'
                q('Vigia %s: break even completado. La posicion sigue abierta sin riesgo.' % v['sim'], 'ok')
        with self.lock:
            self._guardar_vigias()

    def _cambio_manual(self, v, pid, qty, ult):
        """Si usted toca la operacion a mano en Bitunix (quita o mueve su stop, o cierra una parte), el vigilante la suelta y avisa:
        no mueve ni cancela nada mas en ella. Exige MANUAL_CONFIRMA lecturas seguidas para no confundirse. True si la solto."""
        if not self.aj.get('suelta_manual', True):
            return False
        ahora = time.time()
        v.setdefault('t_vista', ahora)
        v['qty_max'] = max(v.get('qty_max', 0.0), qty)
        if ahora - v['t_vista'] < MANUAL_GRACIA_S or ahora - v.get('t_man', 0) < MANUAL_CADA_S:
            return False
        v['t_man'] = ahora
        try:
            motivo = self._anomalia_manual(v, pid, qty, ult)
        except Exception:
            return False                                     # si no se pudo leer Bitunix no se concluye nada
        if not motivo:
            v['man_n'] = 0
            return False
        v['man_n'] = v.get('man_n', 0) + 1
        if v['man_n'] < MANUAL_CONFIRMA:
            return False
        tipo, motivo, dato = motivo
        if self.aj.get('vigia_adapta', True):
            v['man_n'] = 0
            self._adaptar(v, pid, qty, ult, tipo, motivo, dato)
            with self.lock:
                self._guardar_vigias()
            return False
        v['hecho'], v['fin'] = True, 'cambio a mano'
        for clave in ('mk_be', 'mk_tp1'):                    # solo se retiran las ordenes de cierre del propio vigilante
            oid = (v.get(clave) or {}).get('oid')
            if oid:
                try:
                    self.b.cancelar(v['sim'], [oid])
                except Exception:
                    pass
        with self.lock:
            self._guardar_vigias()
        anotar('vigia', dict(paso='suelta_manual', sim=v['sim'], motivo=motivo))
        self.log('Vigia %s: %s en Bitunix. La suelto: ya no muevo ni cancelo nada en esa operacion.' % (v['sim'], motivo), 'aviso')
        self.evento('aviso', titulo='Vigilante suelto: %s' % v['sim'],
                    texto='Usted %s en Bitunix. El Sniper deja de gestionar esa operacion (no movera el SL, no cerrara parciales ni cancelara limites).' % motivo)
        return True

    def _stop_esperado(self, v):
        """El stop que la operacion deberia tener ahora segun la etapa del vigilante (o el que usted puso a mano)."""
        if v.get('sl_usuario'):
            return float(v['sl_usuario'])
        if v.get('tp1_sl_ok') and v.get('tp1_nivel'):
            return float(v['tp1_nivel'])
        if v.get('sl_ok') and v.get('be_nivel'):
            return float(v['be_nivel'])
        return float(v['sl'])

    def _mas_protector(self, v, a, b):
        """True si el stop a protege igual o mas que el stop b (mas cerca de la ganancia)."""
        return (a >= b) if v['largo'] else (a <= b)

    def _adaptar(self, v, pid, qty, ult, tipo, motivo, dato):
        """En vez de soltar la operacion cuando usted la toca en Bitunix, el vigilante se adapta y sigue gestionandola:
        si le falta el stop se lo vuelve a poner, si usted movio el stop lo respeta, si cerro una parte sigue con el resto."""
        q, qp, bp = self.log, v['qp'], v['bp']
        if tipo == 'stop':
            v['sl_usuario'] = dato
            anotar('vigia', dict(paso='adapta_stop', sim=v['sim'], stop=dato))
            q('Vigia %s: usted puso el stop en %s. Lo respeto y sigo gestionando la operacion.' % (v['sim'], fmt(dato, qp)), 'aviso')
            self.evento('aviso', titulo='Stop cambiado: %s' % v['sim'],
                        texto='Usted movio el stop a %s. El Sniper lo respeta y sigue gestionando (BE, parciales y TP1).' % fmt(dato, qp))
            return
        if tipo == 'parcial':
            v['qty_max'] = qty
            anotar('vigia', dict(paso='adapta_parcial', sim=v['sim'], qty=qty))
            q('Vigia %s: usted cerro una parte (quedan %s). Sigo gestionando el resto.' % (v['sim'], fmt(qty, bp)), 'aviso')
            self.evento('aviso', titulo='Cierre parcial: %s' % v['sim'],
                        texto='Usted cerro una parte. Quedan %s y el Sniper sigue gestionandola.' % fmt(qty, bp))
            return
        # sin stop: se le vuelve a poner el que corresponde
        nivel = self._stop_esperado(v)
        if (v['largo'] and ult <= nivel) or (not v['largo'] and ult >= nivel):
            if time.time() - v.get('t_sin_stop', 0) > 120:
                v['t_sin_stop'] = time.time()
                q('Vigia %s: la posicion NO tiene stop y el precio (%s) ya paso el nivel %s. Cierrela o ponga el stop usted.' % (
                    v['sim'], fmt(ult, qp), fmt(nivel, qp)), 'mal')
                self.evento('aviso', titulo='SIN STOP: %s' % v['sim'],
                            texto='La posicion no tiene stop y el precio ya paso %s. Revisela en Bitunix ahora.' % fmt(nivel, qp))
            return
        try:
            r = self.b.poner_sl(v['sim'], pid, fmt(nivel, qp), fmt(qty, bp), 'MARK_PRICE')
            anotar('vigia', dict(paso='repone_stop', sim=v['sim'], precio=nivel, respuesta=r))
            time.sleep(1)
            if not self._sl_en(v['sim'], pid, nivel, qp):
                raise RuntimeError('Bitunix no dejo el stop')
            q('Vigia %s: la posicion se quedo sin stop; se lo volvi a poner en %s.' % (v['sim'], fmt(nivel, qp)), 'aviso')
            self.evento('aviso', titulo='Stop repuesto: %s' % v['sim'],
                        texto='La posicion se quedo sin stop en Bitunix. El Sniper se lo volvio a poner en %s y sigue gestionandola.' % fmt(nivel, qp))
        except Exception as e:
            q('Vigia %s: la posicion NO tiene stop y no pude ponerlo (%s). Pongalo usted.' % (v['sim'], e), 'mal')
            anotar('error', dict(paso='repone_stop', error=str(e)))
            if time.time() - v.get('t_sin_stop', 0) > 120:
                v['t_sin_stop'] = time.time()
                self.evento('aviso', titulo='SIN STOP: %s' % v['sim'],
                            texto='La posicion no tiene stop y Bitunix no acepto ponerlo (%s). Pongalo usted ahora.' % e)

    def _anomalia_manual(self, v, pid, qty, ult):
        """(tipo, texto, dato) de lo que se ve distinto a lo que el vigilante dejo, o None. Lanza si Bitunix no responde."""
        if v.get('tp1_sl_ok'):
            ok = [v.get('tp1_nivel'), v.get('colchon_nivel')]
        elif v.get('sl_ok'):
            ok = [v.get('be_nivel'), v.get('tp1_nivel'), v.get('colchon_nivel')]
        else:
            ok = [v.get('sl'), v.get('be_nivel')]
        ok.append(v.get('sl_usuario'))
        ok = [float(x) for x in ok if x]
        if ok:
            d = self.b.get('/api/v1/futures/tpsl/get_pending_orders', {'symbol': v['sim']})
            lista = d.get('orderList') if isinstance(d, dict) else d
            sls = [float(o['slPrice']) for o in (lista or []) if str(o.get('positionId')) == str(pid) and o.get('slPrice')]
            if not sls:
                return ('sin_stop', 'le quito el stop a la posicion', None)
            qp = v.get('qp', 2)
            tol = max(10 ** (-qp) * 2, ult * 0.0002)
            malos = [s for s in sls if not any(abs(s - x) <= tol for x in ok)]
            if malos:
                return ('stop', 'cambio el stop a %s' % fmt(malos[0], qp), malos[0])
        # cantidad: antes del primer parcial del vigilante solo puede subir (entran E2/E3). Si baja lejos de un TP/SL, cerro una parte.
        if v.get('qty_max') and not v.get('mk_be') and not v.get('mk_tp1') and not self.aj.get('tp1_extra') and qty < v['qty_max'] * 0.98:
            def cerca(nivel):
                return bool(nivel) and ((v['largo'] and ult >= float(nivel) * 0.998) or (not v['largo'] and ult <= float(nivel) * 1.002))
            sl_cerca = bool(v.get('sl')) and ((v['largo'] and ult <= float(v['sl']) * 1.002) or (not v['largo'] and ult >= float(v['sl']) * 0.998))
            if not (cerca(v.get('tp1')) or cerca(v.get('tp2')) or sl_cerca):
                return ('parcial', 'cerro una parte de la posicion', None)
        return None

    def _parcial(self, v, pid, qty, cant, clave, texto):
        """Cierra un parcial con una orden LIMITE POST_ONLY al mejor precio de su lado (comision de maker, no de mercado).
        Se llama en cada vuelta del vigilante: coloca la orden, la refresca cada 15 s si el precio se aleja y se rinde pasado el tiempo
        de espera (sin cerrar a mercado). Devuelve True cuando termino (cerrado, sin cantidad o sin tiempo)."""
        q = self.log
        sim, bp, qp = v['sim'], v['bp'], v['qp']
        est = v.get(clave)
        if not est:
            est = v[clave] = dict(qty_ini=qty, cant=cant, t0=time.time(), oid=None, t=0.0, n=0)
        falta = abajo(est['cant'] - (est['qty_ini'] - qty), bp)          # lo que aun no se ha cerrado de este parcial
        pendiente = None
        if est['oid']:
            try:
                dd = self.b.ordenes_pendientes(sim)
                ll = dd.get('orderList') if isinstance(dd, dict) else dd
                pendiente = next((o for o in (ll or []) if str(o.get('orderId')) == str(est['oid'])), None)
            except Exception:
                return False
        if falta < v.get('minq', 0) or falta <= 0:
            if pendiente:
                try:
                    self.b.cancelar(sim, [est['oid']])
                except Exception:
                    pass
            q('Vigia %s: parcial %s cerrado (%s).' % (sim, texto, fmt(est['cant'] - falta, bp)), 'ok')
            anotar('vigia', dict(paso='parcial_hecho', clave=clave, cerrado=est['cant'] - falta, intentos=est['n']))
            return True
        espera = float(self.aj.get('parcial_maker_espera_s', 120))
        if not self.aj.get('parcial_maker', True):                         # modo antiguo: a mercado
            c = dict(symbol=sim, qty=fmt(falta, bp), orderType='MARKET', clientId='sn%sp' % uuid.uuid4().hex[:12])
            c.update(self._lado_cierre(v, pid))
            try:
                rr = self.b.orden(c)
                anotar('vigia', dict(paso='parcial_mercado', cuerpo=c, respuesta=rr))
                q('Vigia %s: parcial %s cerrado a mercado (%s).' % (sim, texto, c['qty']), 'ok')
                return True
            except Exception as e:
                q('Vigia %s: no pude cerrar el parcial %s: %s (reintento)' % (sim, texto, e), 'mal')
                return False
        if pendiente:
            if time.time() - est['t0'] > espera:
                try:
                    self.b.cancelar(sim, [est['oid']])
                except Exception:
                    pass
                q('Vigia %s: el parcial %s no se lleno como maker en %d s; no lo cierro a mercado.' % (sim, texto, espera), 'aviso')
                anotar('vigia', dict(paso='parcial_sin_llenar', clave=clave, falta=falta, intentos=est['n']))
                est['sin_llenar'] = falta
                return True
            if time.time() - est['t'] < 15:
                return False                                               # sigue esperando en el libro
            try:                                                           # el precio se alejo: se retira para volver a ponerla
                self.b.cancelar(sim, [est['oid']])
            except Exception:
                pass
            est['oid'] = None
            return False
        est['oid'] = None
        if time.time() - est['t0'] > espera:
            q('Vigia %s: el parcial %s no se lleno como maker en %d s; no lo cierro a mercado.' % (sim, texto, espera), 'aviso')
            anotar('vigia', dict(paso='parcial_sin_llenar', clave=clave, falta=falta, intentos=est['n']))
            est['sin_llenar'] = falta
            return True
        try:
            compra, venta = self.b.mejor_precio(sim)
            px = venta if v['largo'] else compra           # cerrar un largo = vender en el lado de las ventas; cerrar un corto = comprar
            c = dict(symbol=sim, qty=fmt(falta, bp), orderType='LIMIT', price=fmt(px, qp), effect='POST_ONLY',
                     clientId='sn%sp' % uuid.uuid4().hex[:12])
            c.update(self._lado_cierre(v, pid))
            rr = self.b.orden(c)
            est['oid'], est['t'], est['n'] = str((rr or {}).get('orderId')), time.time(), est['n'] + 1
            est['px'] = px
            anotar('vigia', dict(paso='parcial_limite', clave=clave, cuerpo=c, respuesta=rr))
            if est['n'] == 1:
                q('Vigia %s: parcial %s puesto como orden limite a %s (comision de maker).' % (sim, texto, fmt(px, qp)), 'aviso')
        except Exception as e:
            est['t'] = time.time() - 10                                    # reintento en la proxima vuelta (el precio se movio o Bitunix rechazo)
            anotar('error', dict(paso='parcial limite ' + clave, error=str(e)))
        return False

    def _lado_cierre(self, v, pid):
        if self.es_hedge():
            return dict(side='BUY' if v['largo'] else 'SELL', tradeSide='CLOSE', positionId=pid)
        return dict(side='SELL' if v['largo'] else 'BUY', reduceOnly=True)

    def _etapa_tp1(self, v, ult, avg, qty, pid):
        """Al llegar al TP1: sube el SL a ganancia asegurada (fraccion del camino entrada->TP1) y cierra otro parcial. El resto corre al TP2."""
        q = self.log
        tp1 = float(v['tp1'])
        if not ((v['largo'] and ult >= tp1) or (not v['largo'] and ult <= tp1)):
            return
        frac = min(0.95, max(0.05, float(self.aj.get('tp1_sl_frac', 0.5))))
        nuevo = avg + (tp1 - avg) * frac
        if (v['largo'] and nuevo >= ult) or (not v['largo'] and nuevo <= ult):
            return                                         # el precio ya cayo bajo el nivel que se iba a asegurar: no se puede poner ese stop
        qp, bp = v['qp'], v['bp']
        v['tp1_nivel'] = nuevo
        if not v.get('tp1_sl_ok') and v.get('sl_usuario') and self._mas_protector(v, float(v['sl_usuario']), nuevo):
            v['tp1_sl_ok'] = True                              # su stop a mano ya asegura mas que el del TP1: no se toca
            q('Vigia %s: llego al TP1. Su stop en %s ya asegura mas; lo dejo.' % (v['sim'], fmt(v['sl_usuario'], qp)), 'ok')
        if not v.get('tp1_sl_ok'):
            q('Vigia %s: llego al TP1 (%s). Subo el SL a %s (ganancia asegurada)...' % (v['sim'], fmt(tp1, qp), fmt(nuevo, qp)), 'aviso')
            try:
                tipo = 'MARK_PRICE' if self.aj.get('be_stop') == 'MARK_PRICE' else 'LAST_PRICE'

                def poner(tp):
                    r = self.b.mover_sl(v['sim'], pid, fmt(nuevo, qp), tp)
                    if isinstance(r, tuple):
                        r = self.b.poner_sl(v['sim'], pid, fmt(nuevo, qp), fmt(qty, bp), tp)
                    return r
                try:
                    r1 = poner(tipo)
                    time.sleep(1)
                    if tipo == 'LAST_PRICE' and not self._sl_en(v['sim'], pid, nuevo, qp):
                        raise RuntimeError('no quedo el stop')
                except RuntimeError as e:
                    if tipo != 'LAST_PRICE':
                        raise
                    q('Vigia %s: Bitunix no acepto el stop por ultimo precio (%s); uso el precio de marca.' % (v['sim'], e), 'aviso')
                    r1 = poner('MARK_PRICE')
                anotar('vigia', dict(paso='sl_asegurado_tp1', sim=v['sim'], precio=nuevo, respuesta=r1))
                time.sleep(1)
                if not self._sl_en(v['sim'], pid, nuevo, qp):
                    raise RuntimeError('Bitunix no dejo el stop en %s (lo reintento)' % fmt(nuevo, qp))
                v['tp1_sl_ok'] = True
                v.pop('sl_usuario', None)
                q('Vigia %s: SL subido a %s.' % (v['sim'], fmt(nuevo, qp)), 'ok')
            except Exception as e:
                q('Vigia %s: no pude subir el SL en el TP1: %s (reintento)' % (v['sim'], e), 'mal')
                anotar('error', dict(paso='vigia sl tp1', error=str(e)))
        if v.get('tp1_sl_ok') and not v.get('tp1_parcial_ok'):
            pct = float(self.aj.get('tp1_parcial_pct', 25))
            base = v.get('qty0') or (qty / max(0.05, 1 - float(v.get('pct', self.aj['parcial_pct'])) / 100.0))
            cant = abajo(min(base * pct / 100.0, qty - v.get('minq', 0)), bp)
            if pct <= 0 or cant < v.get('minq', 0) or cant <= 0:
                v['tp1_parcial_ok'] = True
                q('Vigia %s: el parcial del TP1 queda bajo el minimo de Bitunix; no cierro.' % v['sim'], 'aviso')
            elif self._parcial(v, pid, qty, cant, 'mk_tp1', 'del TP1 (%d %%)' % pct):
                v['tp1_parcial_ok'] = True
        if v.get('tp1_sl_ok') and v.get('tp1_parcial_ok'):
            v['tp1_ok'] = True
            v['hecho'], v['fin'] = True, 'TP1'
            q('Vigia %s: TP1 asegurado. El resto corre hasta el TP2%s.' % (v['sim'], (' (%s)' % fmt(v['tp2'], qp)) if v.get('tp2') else ''), 'ok')
        with self.lock:
            self._guardar_vigias()

    def _colchon_si_no_alcanza(self, v, avg, qty_resto):
        """El parcial del BE si se cobro: si su ganancia no paga las comisiones estimadas, el stop sube lo justo (con tope be_colchon_pct)."""
        v['colchon_rev'] = True                            # ya se reviso: no se repite el calculo ni el aviso
        tope = float(self.aj.get('be_colchon_pct', 0))
        if tope <= 0 or v.get('colchon') == 'puesto':
            if v.get('colchon') != 'puesto':
                v['colchon'] = 'no'
            return
        est = v.get('mk_be') or {}
        cant = (est['cant'] - est.get('sin_llenar', 0)) if est.get('cant') else 0
        px_parcial = est.get('px') or v.get('be')
        qty0 = v.get('qty0') or est.get('qty_ini')
        pct = pct_colchon_cobrado(avg, v['largo'], qty0, cant, px_parcial, qty_resto,
                                  self.aj.get('com_taker_pct', 0.06), self.aj.get('com_maker_pct', 0.02), tope)
        if pct > 0:
            v['colchon'] = 'pendiente'
            v['colchon_pct'] = pct
            anotar('vigia', dict(paso='colchon_cobrado', sim=v['sim'], pct=round(pct, 4)))
            self.log('Vigia %s: el parcial no alcanza para las comisiones; subire el stop %.2f %% mas alla de la entrada.' % (v['sim'], pct), 'aviso')
        else:
            v['colchon'] = 'no'

    def _colchon_be(self, v, ult, avg, qty, pid):
        """El parcial del BE no se cobro: sube el stop un poco mas alla de la entrada (be_colchon_pct) para pagar comisiones.
        Se intenta en cada vuelta mientras el precio vaya a favor; el stop anterior nunca se quita."""
        q = self.log
        pct = float(v.get('colchon_pct') or self.aj.get('be_colchon_pct', 0))
        if pct <= 0 or v.get('tp1_sl_ok') or v.get('sl_usuario'):
            v['colchon'] = 'no'                            # apagado, o el usuario movio el stop: se respeta
            with self.lock:
                self._guardar_vigias()
            return
        qp, bp = v['qp'], v['bp']
        s = 1 if v['largo'] else -1
        nivel = round(avg * (1 + s * pct / 100.0), qp)
        if (nivel - avg) * s <= 0:
            v['colchon'] = 'no'                            # el paso de precio de la moneda es mas grande que el colchon
            with self.lock:
                self._guardar_vigias()
            return
        if (ult - nivel) * s < avg * 0.001:
            return                                         # el precio ya se devolvio: sigue pendiente
        if time.time() < v.get('colchon_t', 0):
            return
        v['colchon_nivel'] = nivel                         # antes de mandar, para que no se confunda con un cambio a mano
        try:
            tipo = 'MARK_PRICE' if self.aj.get('be_stop') == 'MARK_PRICE' else 'LAST_PRICE'

            def poner(tp):
                r = self.b.mover_sl(v['sim'], pid, fmt(nivel, qp), tp)
                if isinstance(r, tuple):
                    r = self.b.poner_sl(v['sim'], pid, fmt(nivel, qp), fmt(qty, bp), tp)
                return r
            try:
                r1 = poner(tipo)
                time.sleep(1)
                if tipo == 'LAST_PRICE' and not self._sl_en(v['sim'], pid, nivel, qp + 1):  # qp + 1: exige el precio exacto (la entrada puede estar a un solo paso)
                    raise RuntimeError('no quedo el stop')
            except RuntimeError as e:
                if tipo != 'LAST_PRICE':
                    raise
                q('Vigia %s: Bitunix no acepto el stop por ultimo precio (%s); uso el precio de marca.' % (v['sim'], e), 'aviso')
                r1 = poner('MARK_PRICE')
            time.sleep(1)
            if not self._sl_en(v['sim'], pid, nivel, qp + 1):
                raise RuntimeError('Bitunix no dejo el stop en %s' % fmt(nivel, qp))
            v['be_nivel'] = nivel
            v['colchon'] = 'puesto'
            anotar('vigia', dict(paso='sl_colchon', sim=v['sim'], precio=nivel, respuesta=r1))
            if v.get('colchon_pct'):
                q('Vigia %s: el parcial no alcanzaba para las comisiones; stop en %s.' % (v['sim'], fmt(nivel, qp)), 'ok')
            else:
                q('Vigia %s: el parcial no se cobro; stop en %s para cubrir comisiones.' % (v['sim'], fmt(nivel, qp)), 'ok')
        except Exception as e:
            anotar('error', dict(paso='vigia colchon', error=str(e)))
            v['colchon_n'] = v.get('colchon_n', 0) + 1
            v['colchon_t'] = time.time() + 20
            if v['colchon_n'] >= 5:
                v['colchon'] = 'no'
                q('Vigia %s: no pude subir el stop para cubrir comisiones (%s); queda en la entrada.' % (v['sim'], e), 'aviso')
        with self.lock:
            self._guardar_vigias()

    def _sl_en(self, sim, pid, precio, qp):
        """True si la posicion tiene un stop colocado en ese precio (lo lee de Bitunix, no confia en la respuesta)."""
        d = self.b.get('/api/v1/futures/tpsl/get_pending_orders', {'symbol': sim})
        lista = d.get('orderList') if isinstance(d, dict) else d
        tol = 10 ** (-qp) * 1.5 if qp else 1.5
        sls = [float(o['slPrice']) for o in (lista or []) if str(o.get('positionId')) == str(pid) and o.get('slPrice')]
        return bool(sls) and all(abs(s - precio) <= tol for s in sls)

    def _cancelar_limites(self, v):
        d = self.b.ordenes_pendientes(v['sim'])
        lista = d.get('orderList') if isinstance(d, dict) else d
        ids = [o['orderId'] for o in (lista or []) if str(o.get('clientId', '')).startswith('sn') and not o.get('reduceOnly')
               and (str(o.get('side')).upper() == 'BUY') == v['largo'] and str(o.get('status', 'NEW')).upper().strip('_') in ('NEW', 'PART_FILLED', 'INIT')]
        if ids:
            r = self.b.cancelar(v['sim'], ids)
            anotar('vigia', dict(paso='cancelar_limites', ids=ids, respuesta=r))
            d2 = self.b.ordenes_pendientes(v['sim'])             # comprobar que de verdad se fueron
            l2 = d2.get('orderList') if isinstance(d2, dict) else d2
            quedan = [o['orderId'] for o in (l2 or []) if str(o.get('orderId')) in [str(i) for i in ids]]
            if quedan:
                raise RuntimeError('Bitunix sigue mostrando %d limite(s) pendiente(s)' % len(quedan))

    # ================= boton VIGILAR: el Sniper adopta una posicion abierta a mano =================
    @staticmethod
    def _num_escrito(t):
        """Numero escrito por la persona: acepta coma decimal ('2,356'); con coma y punto, las comas son de miles. None si no sirve."""
        t = str(t if t is not None else '').strip().replace(' ', '')
        if ',' in t:
            t = t.replace(',', '') if '.' in t else t.replace(',', '.')
        try:
            x = float(t)
        except ValueError:
            return None
        return x if (math.isfinite(x) and x > 0) else None

    def vigilar_posicion(self, d):
        """Revisa (y con confirmar=True activa) la vigilancia del Sniper sobre una posicion abierta a mano: BE, parciales y TP1."""
        pid = str(d.get('id', ''))
        try:
            pos = self.b.posiciones()
        except Exception as e:
            return dict(ok=False, motivo='No pude leer Bitunix: %s' % e)
        p = next((x for x in (pos or []) if str(x.get('positionId')) == pid), None)
        if not p:
            return dict(ok=False, motivo='Esa posicion ya no esta abierta.')
        sim_c = str(p.get('symbol'))
        sim = sim_c.replace('USDT', '')
        clave = self._clave_pos(p)
        with self.lock:
            v0 = self.vigias.get(clave)
            if v0 and not v0.get('hecho'):
                return dict(ok=False, motivo='El Sniper ya esta vigilando %s.' % sim)
        try:
            par = self.b.par(sim_c)
            bp, qp = int(par.get('basePrecision') or 0), int(par.get('quotePrecision') or 0)
            minq = float(par.get('minTradeVolume') or 0)
            px = self.b.precio(sim_c)
            lt = self.b.get('/api/v1/futures/tpsl/get_pending_orders', {'symbol': sim_c})
            lt = lt.get('orderList') if isinstance(lt, dict) else lt
            ords = [o for o in (lt or []) if str(o.get('positionId')) == pid]
        except Exception as e:
            return dict(ok=False, motivo='No pude leer Bitunix: %s' % e)
        largo = str(p.get('side', '')).upper() in ('BUY', 'LONG')
        s = 1 if largo else -1
        qty, avg = float(p.get('qty') or 0), float(p.get('avgOpenPrice') or 0)
        stops = []
        for o in ords:
            if o.get('slPrice'):
                try:
                    stops.append((float(o['slPrice']), float(o['slQty']) if o.get('slQty') not in (None, '') else None))
                except (TypeError, ValueError):
                    pass
        tps = []
        for o in ords:
            if o.get('tpPrice'):
                try:
                    tps.append(float(o['tpPrice']))
                except (TypeError, ValueError):
                    pass
        tp2 = (max(tps) if largo else min(tps)) if tps else None
        tol_sl = 10 ** (-qp) * 1.5

        def datos(sl_, tp1_):
            return dict(id=pid, sim=sim, largo=largo, apal=str(p.get('leverage')), qty=fmt(qty, bp), avg=fmt(avg, qp), precio=fmt(px, qp),
                        sl=fmt(sl_, qp) if sl_ else '', tp1=fmt(tp1_, qp) if tp1_ else '', tp2=fmt(tp2, qp) if tp2 else '')

        def resp(caso, sl_, tp1_, lineas, avisos, error, hecho=False, mensaje=''):
            return dict(ok=True, hecho=hecho, caso=caso, datos=datos(sl_, tp1_), lineas=lineas, avisos=avisos, error=error, mensaje=mensaje)

        avisos_base = [] if self.real else ['Modo PRUEBA: no se activara nada.']
        # ---- stop ----
        if 'sl' not in d:
            if not stops:
                return resp('', None, None, [], ['Esta posicion NO tiene stop. Escriba uno.'] + avisos_base,
                            'Escriba un stop: sin stop no la vigilo.' if d.get('confirmar') else '')
            sl = max(stops, key=lambda t: float('inf') if t[1] is None else t[1])[0]
        else:
            if not str(d.get('sl') or '').strip():
                return resp('', None, None, [], avisos_base, 'Escriba un stop: sin stop no la vigilo.')
            sl = self._num_escrito(d.get('sl'))
            if sl is None:
                return resp('', None, None, [], avisos_base, 'Revise el stop.')
        sl = round(sl, qp)
        if (sl - px) * s >= 0:
            return resp('', sl, None, [], avisos_base, 'Ese stop ya quedo del otro lado del precio (%s).' % miles(px, qp))
        # ---- caso ----
        eps = 10 ** (-qp) * 0.01
        asegurado = (sl - round(avg, qp)) * s >= -eps
        R = abs(avg - sl)
        be = avg if asegurado else avg + s * R * float(self.aj['be_r'])
        be_pasado = (not asegurado) and (px - be) * s >= 0
        caso = 'asegurado' if asegurado else ('be_pasado' if be_pasado else 'normal')
        avisos = []
        # ---- TP1 ----
        regla = bool(self.aj.get('tp1_regla', True))
        tp1, error = None, ''
        if 'tp1' in d:
            if str(d.get('tp1') or '').strip():
                tp1 = self._num_escrito(d.get('tp1'))
                if tp1 is None:
                    return resp(caso, sl, None, [], avisos_base, 'Revise el TP1.')
                tp1 = round(tp1, qp)
        else:
            base = px if asegurado else (max(px, be) if largo else min(px, be))
            cand = None if asegurado else avg + s * 2 * R
            if cand is not None and (cand - base) * s > 0 and (tp2 is None or (tp2 - cand) * s > 0):
                tp1 = round(cand, qp)
            elif tp2 is not None and (tp2 - base) * s > 0:
                tp1 = round((base + tp2) / 2.0, qp)
        if not regla:
            if asegurado:
                error = 'La regla del TP1 esta apagada en Ajustes: no hay nada que vigilar.'
            else:
                if tp1:
                    avisos.append('La regla del TP1 esta apagada en Ajustes: solo se hara el BE.')
                tp1 = None
        elif tp1 is None and asegurado:
            error = 'Su stop ya protege la ganancia. Escriba un TP1 para que el Sniper tenga algo que vigilar.'
        if tp1 and not error:
            if (tp1 - px) * s <= 0:
                error = 'El precio ya paso ese TP1. Ponga uno mas lejos.'
            elif not asegurado and not be_pasado and (tp1 - be) * s <= 0:
                error = 'El TP1 debe ir mas lejos que el BE (%s).' % miles(be, qp)
            elif (tp1 - avg) * s <= 0:
                error = 'El TP1 debe quedar en ganancia respecto a su entrada (%s).' % miles(avg, qp)
            elif tp2 is not None and (tp2 - tp1) * s <= 0:
                error = 'Su TP en Bitunix esta en %s, antes que ese TP1.' % miles(tp2, qp)
        # ---- textos ----
        lineas = []
        if not stops:
            lineas.append('Stop: lo pone en %s.' % miles(sl, qp))
        elif all(abs(a - sl) <= tol_sl for a, _ in stops):
            lineas.append('Stop en %s (ya lo tiene puesto).' % miles(sl, qp))
        else:
            ant = max(stops, key=lambda t: float('inf') if t[1] is None else t[1])[0]
            lineas.append('Stop: lo mueve de %s a %s.' % (miles(ant, qp), miles(sl, qp)))
        dinero = qty * abs(avg - sl)
        lineas.append('Si salta el stop: %s$%.2f (antes de comisiones).' % ('asegura +' if asegurado else '-', dinero))
        pct = float(self.aj['parcial_pct'])
        cant = abajo(qty * pct / 100.0, bp)
        sin_parcial = cant < minq or cant <= 0
        if asegurado:
            lineas.append('Ahora no cierra nada ni mueve su stop.')
        elif not be_pasado:
            lineas.append('Al llegar al BE (%s): stop a su entrada (%s)%s.' % (
                miles(be, qp), miles(avg, qp),
                ', sin parcial (cantidad muy pequeña)' if sin_parcial else ' y cierra %s %% (%s)' % (fmt(pct, 2), fmt(cant, bp))))
        if tp1 and not error:
            pct1 = float(self.aj.get('tp1_parcial_pct', 25))
            frac = min(0.95, max(0.05, float(self.aj.get('tp1_sl_frac', 0.5))))
            z = avg + (tp1 - avg) * frac
            resto = qty if (asegurado or sin_parcial) else qty - cant
            cant1 = abajo(min(qty * pct1 / 100.0, resto - minq), bp)
            stop_txt = 'deja su stop donde esta' if (sl - z) * s >= 0 else 'stop a %s' % miles(z, qp)
            if pct1 <= 0 or cant1 < minq or cant1 <= 0:
                cierre = ', sin parcial (cantidad muy pequeña)'
            else:
                cierre = ' y cierra %s%s %% (%s)' % ('' if asegurado else 'otro ', fmt(pct1, 2), fmt(cant1, bp))
            lineas.append('Al llegar al TP1 (%s): %s%s.' % (miles(tp1, qp), stop_txt, cierre))
        lineas.append('El resto sigue hasta su TP (%s) o su stop.' % miles(tp2, qp) if tp2 else 'El resto sigue abierto hasta que salte el stop o usted la cierre.')
        if be_pasado:
            avisos.insert(0, 'OJO: el precio ya paso el BE (%s). Al confirmar, enseguida mueve el stop a su entrada (%s) %s.' % (
                miles(be, qp), miles(avg, qp), 'y no cierra parcial (cantidad muy pequeña)' if sin_parcial else 'y cierra %s %% (%s)' % (fmt(pct, 2), fmt(cant, bp))))
        if len({round(a, qp) for a, _ in stops}) > 1:
            avisos.append('Tiene %d stops; todos quedaran en %s.' % (len(stops), miles(sl, qp)))
        avisos += avisos_base
        if not d.get('confirmar'):
            return resp(caso, sl, tp1, lineas, avisos, error)
        # ---- confirmar ----
        if error:
            return resp(caso, sl, tp1, lineas, avisos, error)
        if d.get('visto') != caso:
            return resp(caso, sl, tp1, lineas, ['El precio se movio mientras revisaba. Mire de nuevo y confirme.'] + avisos, error)
        if not self.real:
            self.log('PRUEBA: vigilar %s (%s), stop %s' % (sim, caso, fmt(sl, qp)), 'aviso')
            return resp(caso, sl, tp1, lineas, avisos, '', True, 'Modo PRUEBA: no se activo nada.')
        if not self._vigilando_ya.acquire(blocking=False):
            return dict(ok=False, motivo='Espere unos segundos.')
        try:
            if self._cerrando.locked():
                return dict(ok=False, motivo='Se estan cerrando las posiciones.')
            try:
                tocado = False
                if not stops:
                    r = self.b.poner_sl(sim_c, pid, fmt(sl, qp), fmt(qty, bp), 'MARK_PRICE')
                    tocado = True
                elif not all(abs(a - sl) <= tol_sl for a, _ in stops):
                    r = self.b.mover_sl(sim_c, pid, fmt(sl, qp), 'MARK_PRICE')
                    if isinstance(r, tuple):
                        raise RuntimeError(r[1])
                    tocado = True
                else:
                    r = None
                if tocado:
                    anotar('vigia', dict(paso='vigila_manual_stop', sim=sim_c, precio=sl, respuesta=r))
                    for i in range(4):
                        time.sleep(1)
                        if self._sl_en(sim_c, pid, sl, qp):
                            break
                    else:
                        raise RuntimeError('Bitunix no dejo el stop en %s' % fmt(sl, qp))
                if stops and all(q_ is not None for _, q_ in stops):
                    falta = abajo(qty - sum(q_ for _, q_ in stops), bp)
                    if sum(q_ for _, q_ in stops) < qty * 0.98 and falta >= minq:
                        r2 = self.b.poner_sl(sim_c, pid, fmt(sl, qp), fmt(falta, bp), 'MARK_PRICE')
                        anotar('vigia', dict(paso='vigila_manual_cobertura', sim=sim_c, precio=sl, qty=falta, respuesta=r2))
                        for i in range(4):
                            time.sleep(1)
                            if self._sl_en(sim_c, pid, sl, qp):
                                break
                        else:
                            raise RuntimeError('Bitunix no dejo el stop de la parte que faltaba en %s' % fmt(sl, qp))
            except Exception as e:
                anotar('error', dict(paso='vigilar_manual', sim=sim_c, error=str(e)))
                self.log('No pude dejar el stop de %s en %s: %s' % (sim, fmt(sl, qp), e), 'mal')
                return dict(ok=False, motivo='No pude dejar el stop en %s: %s. No active la vigilancia. Revise su stop en Bitunix.' % (miles(sl, qp), e))
            nv = dict(sim=sim_c, largo=largo, sl=sl, t=time.time(), bp=bp, qp=qp, tf='', minq=minq, auto=False, manual=True, pid=pid,
                      vista=True, avg=avg, qty=qty, be=sl if asegurado else be, ult=px)      # ya se vio abierta: si se cierra enseguida, termina
            if tp1:
                nv.update(tp1=tp1, tp2=tp2)
            if asegurado:
                nv.update(be_fijo=sl, be_nivel=sl, sl_ok=True, parcial_ok=True, limites_ok=True, be_hecho=True, qty0=qty, sl_usuario=sl)
            with self.lock:
                self.vigias[clave] = nv
                self._guardar_vigias()
            anotar('vigia', dict(paso='vigila_manual', sim=sim_c, caso=caso, sl=sl, tp1=tp1, tp2=tp2))
            self.log('Vigilante activado para %s (abierta a mano): stop %s, TP1 %s, caso %s.' % (sim, fmt(sl, qp), fmt(tp1, qp) if tp1 else 'sin TP1', caso), 'ok')
            self.refrescar()
            return resp(caso, sl, tp1, lineas, avisos, '', True, 'El Sniper ya vigila %s.' % sim)
        finally:
            self._vigilando_ya.release()

    # ================= cerrar posicion =================
    def _cuerpo_cierre(self, p):
        largo = str(p.get('side')).upper() in ('BUY', 'LONG')
        c = dict(symbol=p['symbol'], qty=str(p['qty']), orderType='MARKET', clientId='sn%sc' % uuid.uuid4().hex[:12])
        if self.es_hedge():
            c.update(side='BUY' if largo else 'SELL', tradeSide='CLOSE', positionId=str(p['positionId']))
        else:
            c.update(side='SELL' if largo else 'BUY', reduceOnly=True)
        return c

    def cerrar_posicion(self, pos_id):
        p = next((x for x in self.posiciones if str(x.get('positionId')) == str(pos_id)), None)
        if not p:
            return dict(ok=False, motivo='Esa posicion ya no esta abierta.')
        txt = 'Cerrar a mercado %s %s, cantidad %s.' % (p.get('symbol'), p.get('side'), p.get('qty'))
        if not self.real:
            self.log('PRUEBA: ' + txt, 'aviso')
            return dict(ok=True, mensaje='Modo PRUEBA: no se cerro nada.\n' + txt)
        c = self._cuerpo_cierre(p)
        try:
            r = self.b.orden(c)
            anotar('cierre', dict(cuerpo=c, respuesta=r))
            self.log('Cierre enviado: orderId %s' % (r or {}).get('orderId'), 'ok')
            self.refrescar()
            return dict(ok=True, mensaje='Cierre enviado a Bitunix.')
        except Exception as e:
            anotar('error', dict(paso='cierre', cuerpo=c, error=str(e)))
            return dict(ok=False, motivo='No pude cerrar: %s' % e)

    def cerrar_todas(self):
        if not self.real:
            lista = [str(p.get('symbol')) for p in self.posiciones]
            if not lista:
                return dict(ok=True, mensaje='No hay posiciones abiertas.')
            self.log('PRUEBA: cerrar todas (%d)' % len(lista), 'aviso')
            return dict(ok=True, mensaje='Modo PRUEBA: no se cerro nada.\nSe cerrarian %d: %s' % (len(lista), ', '.join(lista)))
        if not self._cerrando.acquire(blocking=False):
            return dict(ok=False, motivo='Ya estoy cerrando las posiciones. Espere unos segundos.')
        claves_ = set()
        try:
            try:
                pos = self.b.posiciones()
            except Exception as e:
                return dict(ok=False, motivo='No pude leer las posiciones en Bitunix, no se cerro nada: %s' % e)
            if not pos:
                self.refrescar()
                return dict(ok=True, mensaje='No hay posiciones abiertas.')
            n = len(pos)
            claves_ = {self._clave_pos(p) for p in pos}
            for k in claves_:
                self._pausa_vig[k] = time.time() + 60
            errores = {}
            lim_mal = []

            def cerrar(p):
                k = self._clave_pos(p)
                try:
                    v = self.vigias.get(k)
                    if v:
                        for clave in ('mk_be', 'mk_tp1'):
                            oid = (v.get(clave) or {}).get('oid')
                            if oid:
                                try:
                                    self.b.cancelar(v['sim'], [oid])
                                except Exception:
                                    pass
                                v[clave]['oid'] = None
                    c = self._cuerpo_cierre(p)
                    try:
                        r = self.b.orden(c)
                        anotar('cierre', dict(cuerpo=c, respuesta=r, todas=True))
                        errores.pop(k, None)
                    except Exception as e:
                        anotar('error', dict(paso='cierre todas', cuerpo=c, error=str(e)))
                        errores[k] = str(e)
                except Exception as e:
                    errores[k] = str(e)

            def limpiar(k):
                try:
                    v = self.vigias.get(k)
                    if v and not v.get('hecho'):
                        self._cancelar_limites(v)
                except Exception as e:
                    self.log('No pude cancelar las entradas pendientes de %s: %s' % (k.split('|')[0], e), 'mal')
                    lim_mal.append(k.split('|')[0])

            quedan = list(pos)
            for ronda in range(2):
                with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
                    list(ex.map(cerrar, quedan))
                if ronda == 0:
                    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
                        list(ex.map(limpiar, sorted(claves_)))
                time.sleep(1.5)
                try:
                    quedan = [p for p in (self.b.posiciones() or []) if self._clave_pos(p) in claves_]
                except Exception as e:
                    self.log('Cerrar todas: no pude comprobar: %s' % e, 'mal')
                    return dict(ok=False, motivo='Envie los cierres, pero no pude comprobar en Bitunix si quedaron cerradas: %s. Reviselo.' % e)
                if not quedan:
                    break
            self.refrescar()
            extra = ''
            if lim_mal:
                extra += '\nRevise en Bitunix las entradas pendientes de: %s' % ', '.join(lim_mal)
            if self.aj.get('auto'):
                extra += '\nEl automatico sigue encendido: con una señal nueva puede volver a entrar.'
            if quedan:
                det = ', '.join('%s (%s)' % (p.get('symbol'), errores.get(self._clave_pos(p), 'sigue abierta')) for p in quedan)
                self.log('Cerrar todas: siguen abiertas %s' % det, 'mal')
                return dict(ok=False, motivo='Se cerraron %d de %d. Siguen abiertas: %s%s' % (n - len(quedan), n, det, extra))
            txt = 'Cerrada la posicion.' if n == 1 else 'Cerradas las %d posiciones.' % n
            self.log(txt, 'ok')
            return dict(ok=True, mensaje=txt + extra)
        finally:
            for k in claves_:
                self._pausa_vig.pop(k, None)
            self._cerrando.release()

    # ================= modo, ajustes y claves =================
    def poner_modo(self, real):
        if real and not self.aj.get('ack_solo_trading'):
            return dict(ok=False, motivo='Primero marque que su clave de API tiene SOLO permiso de trading (sin retiros).')
        self.real = bool(real)
        self.log('MODO REAL ACTIVADO: FUEGO envia ordenes de verdad.' if self.real else 'Modo PRUEBA: no se envia nada.', 'mal' if self.real else 'aviso')
        return dict(ok=True)

    def guardar_ajustes(self, nuevo):
        aj = dict(self.aj)
        try:
            for k in ('be_r', 'parcial_pct', 'aviso_capital_veces', 'aviso_riesgo_pct', 'aviso_precio_pct'):
                if k in nuevo:
                    aj[k] = float(str(nuevo[k]).replace(',', '.'))
            for k in ('cancelar_limites', 'tp1_extra', 'ack_solo_trading', 'tv_sin_preguntar'):
                if k in nuevo:
                    aj[k] = bool(nuevo[k])
            if nuevo.get('modo_pos') in ('auto', 'HEDGE', 'ONE_WAY'):
                aj['modo_pos'] = nuevo['modo_pos']
            if nuevo.get('manejo') in ('A', 'B'):
                aj['manejo'] = nuevo['manejo']
            if 'atajo' in nuevo:
                aj['atajo'] = str(nuevo['atajo']).strip().upper()
            if 'voz' in nuevo:
                aj['voz'] = bool(nuevo['voz'])
            if 'tp_limite' in nuevo:
                aj['tp_limite'] = bool(nuevo['tp_limite'])
            if 'parcial_maker' in nuevo:
                aj['parcial_maker'] = bool(nuevo['parcial_maker'])
            if 'tp1_regla' in nuevo:
                aj['tp1_regla'] = bool(nuevo['tp1_regla'])
            if 'tp1_parcial_pct' in nuevo:
                aj['tp1_parcial_pct'] = float(str(nuevo['tp1_parcial_pct']).replace(',', '.'))
            if 'tp1_sl_frac' in nuevo:
                aj['tp1_sl_frac'] = float(str(nuevo['tp1_sl_frac']).replace(',', '.'))
            if 'escaner' in nuevo:
                aj['escaner'] = bool(nuevo['escaner'])
            if 'escaner_pts' in nuevo:
                lst = [p for p in (2, 3) if p in [int(float(x)) for x in (nuevo['escaner_pts'] or [])]]
                if not lst:
                    return dict(ok=False, motivo='Elija al menos una: 2/3 o 3/3.')
                aj['escaner_pts'] = lst
            if 'escaner_tfs' in nuevo:
                aj['escaner_tfs'] = [x for x in TFS_SNIPER if x in (nuevo['escaner_tfs'] or [])]
            if 'auto' in nuevo:
                aj['auto'] = bool(nuevo['auto'])
            if 'auto_monedas' in nuevo:
                aj['auto_monedas'] = sorted(set(x for x in (nuevo['auto_monedas'] or []) if x in self.cfg['simbolos_permitidos']))
            if 'auto_tfs' in nuevo:
                aj['auto_tfs'] = [x for x in TFS_SNIPER if x in (nuevo['auto_tfs'] or [])]
            if 'auto_pts' in nuevo:
                lst = [p for p in (2, 3) if p in [int(float(x)) for x in (nuevo['auto_pts'] or [])]]
                if not lst:
                    return dict(ok=False, motivo='Elija al menos una: 2/3 o 3/3.')
                aj['auto_pts'] = lst
            if 'auto_max_abiertas' in nuevo:
                aj['auto_max_abiertas'] = min(10, max(1, int(float(nuevo['auto_max_abiertas']))))
            if 'auto_perdida_dia' in nuevo:
                v = max(0.0, float(str(nuevo['auto_perdida_dia']).replace(',', '.')))
                aj['auto_perdida_dia'] = v if v == 0 else max(0.5, v)   # 0 = sin pausa
                if aj['auto_perdida_dia'] != float(self.aj.get('auto_perdida_dia', 6)) and self.auto_dia.get('parado'):
                    self.auto_dia['parado'] = ''                      # tope nuevo: se vuelve a medir con el
                    self._guardar_auto()
            if 'auto_win_min' in nuevo:
                aj['auto_win_min'] = min(100, max(0, int(float(nuevo['auto_win_min']))))
            if 'auto_win_n' in nuevo:
                aj['auto_win_n'] = min(50, max(1, int(float(nuevo['auto_win_n']))))
            if 'escaner_min_r' in nuevo:
                aj['escaner_min_r'] = max(0.0, float(str(nuevo['escaner_min_r']).replace(',', '.')))
            if 'escaner_min_r_velas' in nuevo:
                aj['escaner_min_r_velas'] = min(50000, max(500, int(float(nuevo['escaner_min_r_velas']))))
            if 'auto_dist_pct' in nuevo:
                aj['auto_dist_pct'] = max(0.1, float(str(nuevo['auto_dist_pct']).replace(',', '.')))
        except ValueError:
            return dict(ok=False, motivo='Revise los numeros: alguno no es valido.')
        if not (0 <= aj['tp1_parcial_pct'] <= 90) or not (0.05 <= aj['tp1_sl_frac'] <= 0.95):
            return dict(ok=False, motivo='El parcial del TP1 debe estar entre 0 y 90 %, y el SL asegurado entre 5 y 95 % del camino al TP1.')
        if not (0 < aj['be_r'] <= 10) or not (0 <= aj['parcial_pct'] <= 90):
            return dict(ok=False, motivo='El break-even debe estar entre 0 y 10 R, y el parcial entre 0 y 90 %.')
        a = aj['atajo']
        if a and not (a.startswith('F') and a[1:].isdigit() and 1 <= int(a[1:]) <= 12):
            return dict(ok=False, motivo='El atajo debe ser una tecla de F1 a F12 (o vacio para no usar atajo).')
        if not aj['ack_solo_trading'] and self.real:
            self.poner_modo(False)
        if any(aj.get(k) != self.aj.get(k) for k in ('escaner', 'escaner_pts', 'escaner_tfs')):
            with self.lock:                     # con otro filtro, la proxima vuelta solo se anota (no avisa de todo de golpe)
                self.senales, self._esc_primera, self._anunciadas = {}, True, {}
        elif any(aj.get(k) != self.aj.get(k) for k in ('auto', 'auto_monedas', 'auto_tfs', 'auto_pts')):
            self._esc_primera = True            # el automatico solo entra en señales que nazcan DESPUES de encenderlo
        if aj.get('auto') and not self.aj.get('auto'):
            self.log('AUTOMATICO ENCENDIDO: %d moneda(s), %s, señales %s · tope %d a la vez · %s.%s' % (
                len(aj['auto_monedas']), ', '.join(aj['auto_tfs']), ' o '.join('%d/3' % p for p in aj['auto_pts']), aj['auto_max_abiertas'],
                'pausa si pierde $%s en el dia' % fmt(aj['auto_perdida_dia'], 2) if float(aj.get('auto_perdida_dia', 6)) > 0 else 'sin pausa por perdida',
                '' if self.real else ' (modo PRUEBA: solo simula)'), 'mal' if self.real else 'aviso')
        elif self.aj.get('auto') and not aj.get('auto'):
            self.log('Automatico apagado.', 'aviso')
        self.aj = aj
        AJUSTES.write_text(json.dumps(aj, indent=2, ensure_ascii=False), encoding='utf-8')
        self._iniciar_hotkey()
        self.log('Ajustes guardados.', 'ok')
        return dict(ok=True)

    def claves_accion(self, accion, k='', sec=''):
        k, sec = (k or '').strip(), (sec or '').strip()
        if accion == 'guardar':
            if len(k) < 10 or len(sec) < 10:
                return dict(ok=False, motivo='Escriba la API Key y la Secret Key.')
            claves.guardar(k, sec)
            self.b = Bitunix(k, sec)
            txt = 'guardadas en un archivo privado, SIN cifrar (instale libsecret-tools para usar el llavero)' if claves.sin_cifrar() else 'guardadas cifradas'
            self.log('Claves de API %s.' % txt, 'ok')
            threading.Thread(target=self.refrescar, daemon=True).start()
            return dict(ok=True, mensaje='Claves %s.' % txt)
        if accion == 'probar':
            try:
                cli = Bitunix(k, sec) if (k and sec) else self.b
                c = cli.cuenta('USDT')
                c = c[0] if isinstance(c, list) else c
                return dict(ok=True, mensaje='Conexion correcta. Saldo disponible $%s · modo %s' % (fmt(float(c.get('available') or 0), 2), c.get('positionMode')))
            except Exception as e:
                txt = str(e)
                if '10004' in txt or 'Invalid IP' in txt:
                    txt = 'Bitunix rechazo la IP. Su IP ahora es %s: cambiela en la clave de API.' % (self.ip_actual() or 'desconocida')
                return dict(ok=False, motivo='No conecto: ' + txt[:160])
        if accion == 'borrar':
            claves.borrar()
            return dict(ok=True, mensaje='Claves cifradas borradas.')
        if accion == 'cifrar_config':
            k, sec = str(self.cfg.get('bitunix_api_key', '')), str(self.cfg.get('bitunix_api_secret', ''))
            if len(k) < 10 or len(sec) < 10:
                return dict(ok=False, motivo='config.json no tiene claves para cifrar.')
            claves.guardar(k, sec)
            if claves.leer() != (k, sec):
                return dict(ok=False, motivo='La comprobacion de lectura fallo; config.json sigue como estaba.')
            ruta = AQUI / 'config.json'
            datos = json.loads(ruta.read_text(encoding='utf-8'))
            datos['bitunix_api_key'], datos['bitunix_api_secret'] = '', ''
            ruta.write_text(json.dumps(datos, indent=2, ensure_ascii=False), encoding='utf-8')
            self.cfg['bitunix_api_key'], self.cfg['bitunix_api_secret'] = '', ''
            return dict(ok=True, mensaje='Claves cifradas y borradas de config.json.')
        return dict(ok=False, motivo='accion desconocida')

    # ================= atajo global (F8) =================
    def _iniciar_hotkey(self):
        if not sistema.hotkey_soportado():
            return                                        # en Linux no hay atajo global: se usa el boton Apuntar
        import ctypes
        from ctypes import wintypes as wt
        if self._hk_tid:
            ctypes.windll.user32.PostThreadMessageW(self._hk_tid, 0x0012, 0, 0)
            self._hk_tid = None
        nombre = (self.aj.get('atajo') or '').upper().strip()
        if not (nombre.startswith('F') and nombre[1:].isdigit() and 1 <= int(nombre[1:]) <= 12):
            return
        vk = 0x70 + int(nombre[1:]) - 1

        def hilo():
            u = ctypes.windll.user32
            self._hk_tid = ctypes.windll.kernel32.GetCurrentThreadId()
            if not u.RegisterHotKey(None, 1, 0, vk):
                self.log('No pude registrar el atajo %s (otro programa lo usa).' % nombre, 'mal')
                return
            msg = wt.MSG()
            while u.GetMessageW(ctypes.byref(msg), None, 0, 0) > 0:
                if msg.message == 0x0312:
                    r = self.apuntar()
                    self.evento('abrir_plan', plan=r['plan']) if r.get('ok') else self.evento('aviso', titulo='Apuntar', texto=r.get('motivo', ''))
            u.UnregisterHotKey(None, 1)
        threading.Thread(target=hilo, daemon=True).start()


# ======================= telefono (Tailscale) =======================
def _es_tailscale(ip):
    try:
        a, b = (int(x) for x in ip.split('.')[:2])
    except ValueError:
        return False
    return a == 100 and 64 <= b <= 127   # 100.64.0.0/10: las direcciones que reparte Tailscale


def ip_tailscale():
    """La direccion de esta PC dentro de la red privada Tailscale, o None si Tailscale no esta conectado."""
    import socket
    try:
        for ip in socket.gethostbyname_ex(socket.gethostname())[2]:
            if _es_tailscale(ip):
                return ip
    except OSError:
        pass
    for exe in (r'C:\Program Files\Tailscale\tailscale.exe', 'tailscale',
                '/Applications/Tailscale.app/Contents/MacOS/Tailscale', '/usr/local/bin/tailscale', '/opt/homebrew/bin/tailscale'):
        try:
            out = subprocess.run([exe, 'ip', '-4'], capture_output=True, text=True, timeout=5,
                                 creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0)).stdout
            for ip in out.split():
                if _es_tailscale(ip):
                    return ip
        except (OSError, subprocess.SubprocessError):
            pass
    return None


def movil_leer():
    try:
        d = json.loads(MOVIL.read_text(encoding='utf-8'))
    except (OSError, ValueError):
        d = {}
    if not d.get('token'):
        d = dict(activo=bool(d.get('activo')), token=secrets.token_urlsafe(32))
        movil_guardar(d)
    return d


def movil_guardar(d):
    MOVIL.write_text(json.dumps(d), encoding='utf-8')


class Movil:
    """Segundo servidor, solo en la direccion de Tailscale, para la app del telefono. Se prende y apaga desde Ajustes."""

    def __init__(self, motor):
        self.motor, self.srv, self.ip, self.error = motor, None, None, ''
        threading.Thread(target=self._bucle, name='movil', daemon=True).start()

    def info(self):
        d = movil_leer()
        ip = self.ip or ip_tailscale()
        return dict(ok=True, activo=bool(d.get('activo')), escuchando=self.srv is not None, ip=ip or '', puerto=PUERTO_MOVIL,
                    error=self.error, codigo=('ezsniper://%s:%d/%s' % (ip, PUERTO_MOVIL, d['token'])) if ip else '')

    def accion(self, d):
        m = movil_leer()
        if d.get('accion') == 'nueva_clave':     # desvincula cualquier telefono emparejado
            m['token'] = secrets.token_urlsafe(32)
            anotar('movil', dict(evento='clave del telefono cambiada'))
        if 'activo' in d:
            m['activo'] = bool(d['activo'])
            anotar('movil', dict(evento='acceso del telefono ' + ('activado' if m['activo'] else 'desactivado')))
        movil_guardar(m)
        self._revisar()
        return self.info()

    def _bucle(self):
        while True:
            try:
                self._revisar()
            except Exception as e:   # noqa: BLE001
                self.error = str(e)
            time.sleep(20)

    def _revisar(self):
        activo = bool(movil_leer().get('activo'))
        ip = ip_tailscale() if activo else None
        if self.srv and (not activo or ip != self.ip):
            srv, self.srv = self.srv, None
            threading.Thread(target=srv.shutdown, daemon=True).start()
            vida('telefono: servidor apagado')
        if activo and ip and not self.srv:
            try:
                srv = ThreadingHTTPServer((ip, PUERTO_MOVIL), _manejador(self.motor, self._ok, movil=True))
            except OSError as e:
                self.error = 'No pude abrir el puerto %d en %s: %s' % (PUERTO_MOVIL, ip, e)
                return
            srv.daemon_threads = True
            self.srv, self.ip, self.error = srv, ip, ''
            threading.Thread(target=srv.serve_forever, name='movil-http', daemon=True).start()
            vida('telefono: escuchando en %s:%d (Tailscale)' % (ip, PUERTO_MOVIL))
        elif activo and not ip:
            self.error = 'Tailscale no esta conectado en esta PC.'
        elif not activo:
            self.error = ''

    @staticmethod
    def _ok(h):
        tok = movil_leer().get('token') or ''
        return (bool(tok) and secrets.compare_digest(h.headers.get('X-Token') or '', tok)
                and h.headers.get('Origin') is None and _es_tailscale(h.client_address[0]))


# ======================= servidor HTTP local =======================
def servir(motor, token):
    def ok_local(h):
        # Solo la pantalla del Sniper: clave de sesion, host local y nada que venga de un navegador (paginas web maliciosas).
        return (h.headers.get('X-Token') == token and h.headers.get('Origin') is None
                and (h.headers.get('Host') or '').split(':')[0] in ('127.0.0.1', 'localhost'))
    movil = Movil(motor)
    srv = ThreadingHTTPServer(('127.0.0.1', PUERTO), _manejador(motor, ok_local, movil_ctl=movil))
    srv.daemon_threads = True
    srv.serve_forever()


def _manejador(motor, autorizado, movil=False, movil_ctl=None):
    class H(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def _ok_origen(self):
            return autorizado(self)

        def _responder(self, codigo, obj):
            cuerpo = json.dumps(obj, ensure_ascii=False).encode('utf-8')
            self.send_response(codigo)
            self.send_header('Content-Type', 'application/json; charset=utf-8')
            self.send_header('Content-Length', str(len(cuerpo)))
            self.end_headers()
            self.wfile.write(cuerpo)

        def do_GET(self):
            if not self._ok_origen():
                return self._responder(403, dict(ok=False))
            u = urlparse(self.path)
            q = {k: v[0] for k, v in parse_qs(u.query).items()}
            if u.path == '/estado':
                return self._responder(200, motor.estado(int(q.get('desde', 0) or 0)))
            if u.path == '/resultado':
                return self._responder(200, motor.vista_resultado(q.get('id', '')))
            if u.path == '/velas':
                return self._responder(200, motor.velas(q.get('sim', ''), q.get('tf', '')))
            if u.path == '/avisos':
                try:
                    desde, espera = int(q.get('desde', 0) or 0), float(q.get('espera', 0) or 0)
                except ValueError:
                    desde, espera = 0, 0
                return self._responder(200, motor.avisos_desde(desde, espera))
            if u.path == '/movil' and movil_ctl:
                return self._responder(200, movil_ctl.info())
            self._responder(404, dict(ok=False))

        def do_POST(self):
            if not self._ok_origen():
                return self._responder(403, dict(ok=False))
            largo = int(self.headers.get('Content-Length') or 0)
            if largo > 20000:
                return self._responder(413, dict(ok=False))
            try:
                d = json.loads(self.rfile.read(largo).decode('utf-8') or '{}')
            except ValueError:
                return self._responder(400, dict(ok=False))
            r = self.path
            if movil and r in MOVIL_PROHIBIDO:
                return self._responder(200, dict(ok=False, motivo='Eso solo se puede hacer desde la PC.'))
            try:
                if r == '/movil' and movil_ctl:
                    out = movil_ctl.accion(d)
                elif r == '/apuntar':
                    out = motor.apuntar()
                elif r == '/escaner/apuntar':
                    out = motor.apuntar_senal(str(d.get('sim', '')), str(d.get('tf', '')))
                elif r == '/escaner/ver':
                    out = motor.ver_senal(str(d.get('sim', '')), str(d.get('tf', '')))
                elif r == '/manual':
                    out = motor.manual(d)
                elif r == '/plan/margen':
                    out = motor.cambiar_margen(d.get('id', ''), float(d.get('margen') or 0))
                elif r == '/plan/fuego':
                    out = motor.fuego(d.get('id', ''))
                elif r == '/vigia/parar':
                    out = motor.parar_vigia(d.get('clave', ''))
                elif r == '/posicion/vigilar':
                    out = motor.vigilar_posicion(d)
                elif r == '/posicion/cerrar':
                    out = motor.cerrar_posicion(d.get('id', ''))
                elif r == '/posiciones/cerrar_todas':
                    out = motor.cerrar_todas()
                elif r == '/modo':
                    out = motor.poner_modo(bool(d.get('real')))
                elif r == '/ajustes':
                    out = motor.guardar_ajustes(d)
                elif r == '/claves':
                    out = motor.claves_accion(d.get('accion', ''), d.get('key', ''), d.get('secret', ''))
                elif r == '/tv':
                    if d.get('accion') == 'reiniciar':
                        threading.Thread(target=motor.reiniciar_tv, daemon=True).start()
                    else:
                        threading.Thread(target=motor.conectar_tv, daemon=True).start()
                    out = dict(ok=True)
                elif r == '/refrescar':
                    threading.Thread(target=motor.refrescar, daemon=True).start()
                    out = dict(ok=True)
                elif r == '/registro':
                    if not REGISTRO.exists():
                        REGISTRO.write_text('', encoding='utf-8')
                    sistema.abrir_archivo(REGISTRO)
                    out = dict(ok=True)
                elif r == '/apagar':
                    vida('APAGADO por el usuario (Apagar el motor, desde la ventana del Sniper)')
                    out = dict(ok=True)
                    threading.Timer(0.3, lambda: os._exit(0)).start()
                else:
                    return self._responder(404, dict(ok=False))
            except Exception as e:
                anotar('error', dict(paso='api ' + r, error=str(e)))
                out = dict(ok=False, motivo='Error interno: %s' % e)
            self._responder(200, out)

    return H


def main():
    vida('INICIO pid %d, lanzado por %s' % (os.getpid(), _quien_me_lanzo()))
    atexit.register(lambda: vida('SALIDA normal del programa'))
    sys.excepthook = lambda t, v, tb: vida('ERROR no atrapado: ' + ''.join(traceback.format_exception(t, v, tb))[-900:])
    threading.excepthook = lambda a: vida('SE MURIO el hilo %s: %r' % (getattr(a.thread, 'name', '?'), a.exc_value))
    for nombre in ('SIGTERM', 'SIGBREAK', 'SIGINT'):
        sg = getattr(signal, nombre, None)
        if sg is not None:
            try:
                signal.signal(sg, lambda n, f, nombre=nombre: (vida('Windows/otro programa pidio cerrar el motor (%s)' % nombre), os._exit(0)))
            except (ValueError, OSError):
                pass
    if not un_solo_vigilante():
        anotar('motor', dict(evento='ya hay otro Sniper vigilando; este motor no arranca'))
        vida('no arranco: ya hay otro Sniper vigilando')
        sys.exit(0)
    token = secrets.token_urlsafe(24)
    TOKEN.write_text(token, encoding='utf-8')
    m = Motor()
    m.iniciar()
    servir(m, token)


if __name__ == '__main__':
    main()
