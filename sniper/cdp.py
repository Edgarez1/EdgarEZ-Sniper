# Cliente minimo del puerto de depuracion (CDP) de TradingView Desktop, solo con la libreria estandar de Python.
# Sirve para que el Sniper lea las alertas disparadas en TradingView sin webhook ni tunel (todo queda en esta PC).
# TradingView debe abrirse con --remote-debugging-port=9222 (ver TradingView_Sniper.bat).
import base64, json, os, socket, struct, urllib.parse, urllib.request

PUERTO = 9222


class CDPError(Exception):
    pass


def pagina_grafico(puerto=PUERTO):
    try:
        with urllib.request.urlopen('http://127.0.0.1:%d/json/list' % puerto, timeout=3) as r:
            pags = json.loads(r.read().decode('utf-8'))
    except Exception as e:
        raise CDPError('TradingView no responde en el puerto %d (abralo con TradingView_Sniper.bat)' % puerto) from e
    for p in pags:
        if p.get('type') == 'page' and 'tradingview.com/chart' in p.get('url', ''):
            return p['webSocketDebuggerUrl']
    raise CDPError('TradingView esta abierto pero sin un grafico cargado')


class CDP:
    def __init__(self, ws_url):
        u = urllib.parse.urlparse(ws_url)
        self.s = socket.create_connection((u.hostname, u.port), timeout=10)
        clave = base64.b64encode(os.urandom(16)).decode()
        self.s.sendall(('GET %s HTTP/1.1\r\nHost: %s:%d\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
                        'Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n' % (u.path, u.hostname, u.port, clave)).encode())
        resp = b''
        while b'\r\n\r\n' not in resp:
            trozo = self.s.recv(4096)
            if not trozo:
                raise CDPError('conexion cerrada en el saludo')
            resp += trozo
        if b' 101 ' not in resp.split(b'\r\n', 1)[0]:
            raise CDPError('TradingView rechazo la conexion de depuracion')
        self.buf = resp.split(b'\r\n\r\n', 1)[1]
        self.n = 0

    def _leer(self, k):
        while len(self.buf) < k:
            t = self.s.recv(65536)
            if not t:
                raise CDPError('conexion cerrada')
            self.buf += t
        d, self.buf = self.buf[:k], self.buf[k:]
        return d

    def _enviar(self, texto):
        datos = texto.encode('utf-8')
        cab = bytearray([0x81])
        n = len(datos)
        if n < 126:
            cab.append(0x80 | n)
        elif n < 65536:
            cab.append(0x80 | 126); cab += struct.pack('>H', n)
        else:
            cab.append(0x80 | 127); cab += struct.pack('>Q', n)
        masc = os.urandom(4)
        cab += masc
        self.s.sendall(bytes(cab) + bytes(b ^ masc[i % 4] for i, b in enumerate(datos)))

    def _mensaje(self):
        partes = []
        while True:
            b1, b2 = self._leer(2)
            op, n = b1 & 0x0F, b2 & 0x7F
            if n == 126:
                n = struct.unpack('>H', self._leer(2))[0]
            elif n == 127:
                n = struct.unpack('>Q', self._leer(8))[0]
            datos = self._leer(n)
            if op == 0x8:
                raise CDPError('TradingView cerro la conexion')
            if op == 0x9:      # ping -> pong
                self.s.sendall(bytes([0x8A, 0x80]) + os.urandom(4))
                continue
            partes.append(datos)
            if b1 & 0x80:
                return b''.join(partes).decode('utf-8', 'replace')

    def evaluar(self, expr, espera=20):
        self.n += 1
        mid = self.n
        self._enviar(json.dumps({'id': mid, 'method': 'Runtime.evaluate',
                                 'params': {'expression': expr, 'returnByValue': True, 'awaitPromise': True}}))
        self.s.settimeout(espera)
        while True:
            m = json.loads(self._mensaje())
            if m.get('id') == mid:
                r = m.get('result', {})
                if 'exceptionDetails' in r:
                    raise CDPError('error en TradingView: %s' % r['exceptionDetails'].get('text'))
                return r.get('result', {}).get('value')

    def cerrar(self):
        try:
            self.s.close()
        except OSError:
            pass


# Peticiones internas que usa la propia app de TradingView para mostrar sus alertas (solo lectura).
JS_DISPAROS = """(async () => {
  const r = await fetch('https://pricealerts.tradingview.com/list_fires', {method: 'POST', credentials: 'include', body: JSON.stringify({payload: {}})});
  return JSON.stringify(await r.json());
})()"""

JS_ALERTAS = """(async () => {
  const r = await fetch('https://pricealerts.tradingview.com/list_alerts', {credentials: 'include'});
  const j = await r.json();
  return JSON.stringify((j.r || []).map(a => ({id: a.alert_id, activa: a.active, tipo: a.type, res: a.resolution, sim: a.symbol, msg: a.message})));
})()"""


# Lee las tablas que dibuja el indicador EZ SNIPER en el grafico activo (el mismo panel que ve el usuario) y el simbolo/temporalidad.
JS_PLAN = """(() => {
  const w = window.TradingViewApi._activeChartWidgetWV.value();
  const model = w._chartWidget.model().model();
  const s = model.dataSources().find(x => x.metaInfo && x.metaInfo() && /^EZ (SNIPER|T.CTICO)$/.test(x.metaInfo().shortDescription));
  if (!s) return JSON.stringify({error: 'sin_indicador'});
  const celdas = s._graphics._primitivesCollection.dwgtablecells.get('tableCells');
  const filas = [], completas = [];
  celdas.forEach(v => { const c = Array.isArray(v) ? v[0] : v; if (!c) return;
    if (c.text) filas.push([c.tableId, c.row, c.column, c.text]);
    completas.push({t: c.tableId, r: c.row, c: c.column, x: c.text || '', fg: c.textColorIndex, bg: c.backgroundColorIndex, sp: c.colSpan, al: c.horizontalTextAlignment}); });
  const ms = model.mainSeries();
  let sim = null, res = null;
  try { sim = ms.symbolInfo().name; } catch (e) {}
  try { res = ms.interval(); } catch (e) {}
  // Tendencia del grafico abierto segun la propia linea (sirve en las temporalidades que no salen en la tabla de arriba):
  // en las velas pintadas del color actual de la linea, ¿el cierre queda por encima (alcista) o por debajo (bajista)?
  let tend = null;
  try {
    const mi = s.metaInfo();
    const i = mi.plots.findIndex(p => ((mi.styles || {})[p.id] || {}).title === 'Linea tendencial');
    const k = mi.plots.findIndex(p => p.type === 'colorer' && p.target === mi.plots[i].id);
    const linea = s.data(), velas = ms.bars(), ultima = linea.last();
    const color = ultima.value[k + 1];
    let voto = 0, n = 0;
    for (let j = ultima.index; j > ultima.index - 600 && n < 60; j--) {
      const v = linea.valueAt(j), c = velas.valueAt(j);
      if (!v || !c || v[0] !== c[0] || v[k + 1] !== color || v[i + 1] == null) continue;
      voto += Math.sign(c[4] - v[i + 1]); n++;
    }
    if (voto) tend = voto > 0 ? 'LONG' : 'SHORT';
  } catch (e) {}
  let px = null;
  try { px = ms.bars().last().value[4]; } catch (e) {}
  return JSON.stringify({sim: sim, res: res, tend: tend, px: px, filas: filas, celdas: completas});
})()"""


def _num(t):
    import re as _re
    m = _re.search(r'-?[0-9]+(?:\.[0-9]+)?', (t or '').replace(',', ''))
    return float(m.group(0)) if m else None


def nombre_tf(res):
    r = str(res or '')
    if r.isdigit():
        n = int(r)
        return '%dm' % n if n < 60 else ('%dh' % (n // 60) if n % 60 == 0 else r)
    return {'D': '1D', '1D': '1D', 'W': '1W', '1W': '1W'}.get(r, r)


def color_hex(v):
    """Los colores de TradingView vienen como entero ABGR (0xAABBGGRR). Devuelve (#rrggbb, alfa 0-255) o None."""
    if v is None:
        return None
    v = int(v)
    return '#%02x%02x%02x' % (v & 255, (v >> 8) & 255, (v >> 16) & 255), (v >> 24) & 255


def celdas_del_panel(d, tabla_id):
    """Celdas del panel (la tabla con la SEÑAL y la gestion DCA) listas para dibujarlas: fila, columna, texto, colores y alineacion."""
    out = []
    for c in d.get('celdas', []):
        if c['t'] != tabla_id:
            continue
        fg, bg = color_hex(c.get('fg')), color_hex(c.get('bg'))
        out.append(dict(r=c['r'], c=c['c'], x=c['x'], span=c.get('sp') or 1, al=c.get('al') or 'left',
                        fg=fg[0] if fg and fg[1] > 0 else None, bg=bg[0] if bg and bg[1] > 40 else None))
    return out


def estadisticas_win(lineas):
    """Acierto historico que muestra el panel del EZ SNIPER: {'3/3': dict(lado, pct, n, rec_pct, rec_k, rec_m)} (una fila WIN por tipo de señal).
    Fila del panel: '◆ WIN 3/3 S │ <marca> 57% (7) │ 57% 4/7 │ ✓1' -> acierto total (n operaciones) y de las ultimas (k de m)."""
    import re as _re
    out = {}
    for l in lineas or []:
        m = _re.search(r'WIN\s+(\d)/3\s+([LS])', l)
        if not m:
            continue
        tot = _re.search(r'(\d+)%\s*\((\d+)\)', l)
        rec = _re.search(r'(\d+)%\s+(\d+)/(\d+)', l)
        if tot:
            out['%s/3' % m.group(1)] = dict(lado=m.group(2), pct=int(tot.group(1)), n=int(tot.group(2)),
                                            rec_pct=int(rec.group(1)) if rec else None, rec_k=int(rec.group(2)) if rec else None,
                                            rec_m=int(rec.group(3)) if rec else None)
    return out


def parsear_plan(d):
    """Devuelve el plan que muestra el panel del EZ SNIPER o levanta ValueError con la razon en español."""
    import re as _re
    if d.get('error'):
        raise ValueError('No encuentro el indicador EZ SNIPER en el grafico que esta abierto.')
    tablas = {}
    for t, r, col, x in d['filas']:
        tablas.setdefault(t, {})[(r, col)] = x
    tabla_id = next((k for k, t in tablas.items() if any(v.strip().startswith('◆') and 'SEÑAL' in v for v in t.values())), None)
    tab = tablas.get(tabla_id)
    if not tab:
        raise ValueError('No veo el panel de señal del EZ SNIPER en el grafico.')
    fila_senal = next(r for (r, c), v in tab.items() if c == 0 and 'SEÑAL' in v and v.strip().startswith('◆'))
    senal = tab.get((fila_senal, 1), '')
    m = _re.search(r'(LONG|SHORT)\s*(\d)?', senal)
    if not m:
        raise ValueError('El EZ SNIPER esta ESPERANDO: no hay una señal en pantalla para apuntar.')
    lado, pts = m.group(1), int(m.group(2)) if m.group(2) else None
    ma = _re.search(r'(\d+)\s*x', tab.get((fila_senal, 3), '') + ' ' + tab.get((fila_senal, 2), ''))
    ents, marcas = [], {}
    for (r, col), v in sorted(tab.items()):
        if col != 0:
            continue
        me = _re.match(r'^E([123])\b', v.strip())
        if not me:
            continue
        n = int(me.group(1))
        margen, precio = _num(tab.get((r, 1))), _num(tab.get((r, 2)))
        if margen and precio:
            ents.append((n, precio, margen))
            marcas[n] = '✓' in v
    sl = None
    for v in tab.values():
        ms = _re.search(r'\bSL[:\s]+([0-9.]+)', v)
        if ms:
            sl = float(ms.group(1))
    # TP1 / TP2 (precio en la columna 3 de las filas "Gan TP1" y "Gan TP2"), riesgo total del panel y margen total
    def fila_de(prefijo):
        return next((r for (r, col), v in tab.items() if col == 0 and v.strip().startswith(prefijo)), None)
    r1, r2, rr, rm = fila_de('Gan TP1'), fila_de('Gan TP2'), fila_de('Riesgo total'), fila_de('Margen')
    tp1 = _num(tab.get((r1, 2))) if r1 is not None else None
    tp2 = _num(tab.get((r2, 2))) if r2 is not None else None
    riesgo_panel = abs(_num(tab.get((rr, 1)))) if rr is not None and _num(tab.get((rr, 1))) is not None else None
    margen_panel = _num(tab.get((rm, 1))) if rm is not None else None
    rg = fila_de('◆ GESTIÓN DCA')
    capital_panel = _num(tab.get((rg, 1))) if rg is not None else None
    if not ents or sl is None or not ma:
        raise ValueError('El panel no muestra las entradas, el SL o el apalancamiento (revise que "Activar DCA" este encendido).')
    sim_tv = (d.get('sim') or '').split(':')[-1]
    sim = sim_tv.replace('.P', '')
    px_tv = None
    try:
        px_tv = float(d.get('px'))
        if not (px_tv > 0 and px_tv != float('inf')):
            px_tv = None
    except (TypeError, ValueError):
        px_tv = None
    # oro, plata, cobre y acciones se grafican con otro nombre (GOLD, XAUUSD, XCUUSD, AAPL...); en Bitunix son XAUUSDT, COPPERUSDT, AAPLUSDT...
    sim = ALIAS.get(sim, sim)
    if not sim:
        raise ValueError('No pude leer la moneda del grafico.')
    # copia legible del panel (una miniatura del panel del grafico): una linea por fila
    por_fila = {}
    for (r, col), v in tab.items():
        por_fila.setdefault(r, {})[col] = v
    lineas = [' │ '.join(f[k] for k in sorted(f)) for _, f in sorted(por_fila.items())]
    return dict(sim=sim, tf=nombre_tf(d.get('res')), largo=lado == 'LONG', pts=pts, apal=int(ma.group(1)), ents=ents, marcas=marcas,
                sl=sl, tp1=tp1, tp2=tp2, riesgo_panel=riesgo_panel, margen_panel=margen_panel, capital_panel=capital_panel, panel=lineas,
                panel_celdas=celdas_del_panel(d, tabla_id), sim_tv=sim_tv, px_tv=px_tv)


# Ajustes que tiene el EZ SNIPER en el grafico (los que usted cambia en el cuadro de configuracion del indicador): id -> [nombre, grupo, valor]
JS_AJUSTES = """(() => {
  const m = window.TradingViewApi._activeChartWidgetWV.value()._chartWidget.model().model();
  const s = m.dataSources().find(x => x.metaInfo && x.metaInfo() && /^EZ (SNIPER|T.CTICO)$/.test(x.metaInfo().shortDescription));
  if (!s) return JSON.stringify({error: 'sin_indicador'});
  const mi = s.metaInfo(); const st = s.properties().childs().inputs.state();
  const out = {};
  for (const i of mi.inputs) {
    if (!i.id.startsWith('in_')) continue;
    const v = st[i.id];
    out[i.id] = [i.name, i.group || '', (v && typeof v === 'object' && 'value' in v) ? v.value : v];
  }
  return JSON.stringify(out);
})()"""


def diferencias_ajustes(antes, ahora):
    """Lista legible de lo que cambio entre dos lecturas de ajustes del EZ SNIPER."""
    if set(antes) != set(ahora):
        return ['El indicador se actualizo (cambio su codigo o sus ajustes).']
    out = []
    for k, (nombre, grupo, valor) in ahora.items():
        previo = antes[k][2]
        if previo != valor:
            etiqueta = nombre + (' (%s)' % grupo if grupo else '')
            out.append('%s: %s -> %s' % (etiqueta, previo, valor))
    return out


def resumen_ajustes(aj):
    """Capital y riesgo actuales, para mostrarlos en el panel."""
    def valor(nombre):
        for n, g, v in aj.values():
            if n == nombre:
                return v
        return None
    return valor('Capital total (USD)'), valor('Riesgo maximo (%)'), valor('Tope del apalancamiento sugerido')


# ---------------- Escaner ----------------
# Listas de TradingView del usuario (para saber con que bolsa grafica cada moneda: BINANCE:SOLUSDT.P, BYBIT:...).
JS_LISTAS = """(async () => {
  const r = await fetch('/api/v1/symbols_list/all/', {credentials: 'include'});
  const j = await r.json();
  return JSON.stringify(j.map(l => (l.symbols || []).filter(x => !x.startsWith('###'))));
})()"""

# nombre del simbolo en TradingView (sin exchange ni .P) -> par de futuros de Bitunix
ALIAS = {'GOLD': 'XAUUSDT', 'XAUUSD': 'XAUUSDT', 'SILVER': 'XAGUSDT', 'XAGUSD': 'XAGUSDT',
         'XCUUSD': 'COPPERUSDT', 'AAPL': 'AAPLUSDT', 'AMD': 'AMDUSDT', 'NVDA': 'NVDAUSDT',
         'PUMPUSDT': 'PUMPFUNUSDT'}


def bases_de_listas(listas):
    """Set de pares (ej. 'STRKUSDT') de todas las listas de TradingView, con la misma regla de mapa_simbolos; solo los que terminan en USDT."""
    out = set()
    for lista in listas:
        for s in lista:
            b = s.split(':')[-1].replace('.P', '')
            b = ALIAS.get(b, b)
            if b.endswith('USDT'):
                out.add(b)
    return out


def mapa_simbolos(listas, permitidos):
    """{'SOLUSDT': 'BINANCE:SOLUSDT.P', ...} con las monedas permitidas que estan en sus listas. Prefiere el perpetuo (.P)."""
    out = {}
    for lista in listas:
        for s in lista:
            base = ALIAS.get(s.split(':')[-1].replace('.P', ''), s.split(':')[-1].replace('.P', ''))
            if base in permitidos and (base not in out or (s.endswith('.P') and not out[base].endswith('.P'))):
                out[base] = s
    return out


def leer_tabla_mtf(filas):
    """Señales de la tabla de temporalidades del EZ SNIPER: [{'tf': '5m', 'lado': 'LONG', 'pts': 2, 'precio': '83.41', 'tres': False}]."""
    import re as _re
    tablas = {}
    for f in filas:
        tablas.setdefault(f[0], {}).setdefault(f[1], {})[f[2]] = f[3]
    tabla = next((t for t in tablas.values() if t.get(0, {}).get(0, '').strip() == 'TF'), None)
    out = []
    for r, cols in sorted((tabla or {}).items()):
        if r == 0:
            continue
        tf = cols.get(0, '').replace('▸', '').strip()
        senal = cols.get(3, '')
        m = _re.search(r'(LONG|SHORT)', senal)
        if not tf or not m or 'BLOQ' in senal:
            continue
        try:
            pts = int(cols.get(2, '0').strip())
        except ValueError:
            continue
        out.append(dict(tf=tf, lado=m.group(1), pts=pts, precio=cols.get(4, '').strip(), tres='✓' in senal))
    return out


def r_total_estadisticas(d):
    """R total que muestra la tabla ESTADISTICAS del EZ SNIPER (neto de comisiones, en R), o None si la tabla no aparece.
    Fila: 'R total │ +29 R  (+$28999.9)' -> 29.0"""
    tablas = {}
    for t, r, col, x in d.get('filas', []):
        tablas.setdefault(t, {})[(r, col)] = x
    for tab in tablas.values():
        if any(str(v).strip().startswith('◆ ESTADISTICAS') for v in tab.values()):
            for (r, col), v in tab.items():
                if col == 0 and str(v).strip() == 'R total':
                    return _num(tab.get((r, 1)))
    return None


def datos_de_escaner(r):
    """Convierte lo que devuelve el escaner al mismo formato que JS_PLAN, para usar parsear_plan."""
    filas = r.get('filas') or []
    try:
        px = r.get('velas')[-1][3]
    except Exception:
        px = None
    return dict(sim=(r.get('sim') or '').split(':')[-1], res=r.get('res'), px=px,
                filas=[[f[0], f[1], f[2], f[3]] for f in filas],
                celdas=[dict(t=f[0], r=f[1], c=f[2], x=f[3], fg=f[4], bg=f[5] if len(f) > 5 else None,
                             sp=f[6] if len(f) > 6 else 1, al=f[7] if len(f) > 7 else 'left') for f in filas])


# ---------------------------------------------------------------- la mira de la ventana (solo lectura)
def grafico_a_la_vista(puerto=PUERTO):
    """Conexion con la pestaña de grafico que se esta viendo (si hay varias; si no se distingue, la primera)."""
    with urllib.request.urlopen('http://127.0.0.1:%d/json/list' % puerto, timeout=3) as r:
        urls = [p['webSocketDebuggerUrl'] for p in json.loads(r.read().decode('utf-8'))
                if p.get('type') == 'page' and 'tradingview.com/chart' in p.get('url', '')]
    if len(urls) > 1:
        for url in urls:
            con = CDP(url)
            if con.evaluar('document.visibilityState', 5) == 'visible':
                return con
            con.cerrar()
    return CDP(pagina_grafico(puerto))


def _temporalidad(res):
    res = str(res or '')
    if res.isdigit():
        m = int(res)
        return '%dh' % (m // 60) if m >= 60 and m % 60 == 0 else '%dm' % m
    return (res if res[:1].isdigit() else '1' + res).replace('D', 'd').replace('W', 'S')


def leer_radar(d):
    """De lo que devuelve JS_PLAN saca las confirmaciones T D W del grafico abierto, esperando o con la señal ya disparada."""
    import re as _re
    filas = {}
    for t, r, c, x in d.get('filas') or []:
        filas.setdefault((t, r), {})[c] = str(x).strip()
    senal = flecha = None
    for f in filas.values():
        primero = f.get(0, '')
        if primero.startswith('◆') and 'SEÑAL' in primero:
            senal = f
        elif primero.startswith('▸') and f.get(1) in ('▲', '▼'):
            flecha = f[1]                                   # la tendencia de la temporalidad abierta
    if not senal:
        return None
    tdw = dict(_re.findall(r'([TDW])\((\d)\)', senal.get(2, '')))
    if len(tdw) != 3:
        return None
    activa = _re.search(r'\b(LONG|SHORT)\b', senal.get(1, ''))
    segun_tabla = {'▲': 'LONG', '▼': 'SHORT'}.get(flecha)
    lado = activa.group(1) if activa else (segun_tabla or d.get('tend') or 'LONG')
    return dict(sim=str(d.get('sim') or '').split(':')[-1], tf=_temporalidad(d.get('res')), lado=lado, senal=bool(activa),
                t=tdw['T'] != '0', d=tdw['D'] != '0', w=tdw['W'] != '0')
