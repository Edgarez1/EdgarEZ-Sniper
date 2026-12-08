# EdgarEZ Sniper: ejecutor de señales del EZ-EZ SNIPER para Bitunix. Etapa 1: MODO PRUEBA (no abre ninguna orden).
# Recibe la alerta de TradingView (el mismo texto que ya manda el EZ SNIPER), la valida y escribe en
# registro.jsonl lo que haria. El tamaño sale de la alerta: el EZ SNIPER ya calcula capital, riesgo y apalancamiento.
import json, re, sys, time, hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

AQUI = Path(__file__).parent
REGISTRO = AQUI / 'registro.jsonl'
ENTRADA = re.compile(r'\bE(\d)\s+([0-9.]+)\s*\(\$([0-9.]+)\)')
NIVEL = re.compile(r'\b(SL|TP1|TP2)\s+([0-9.]+)')


def cargar_config():
    ruta = AQUI / 'config.json'
    if not ruta.exists():
        sys.exit('Falta config.json: copie config.ejemplo.json, cambie la clave y vuelva a empezar.')
    cfg = json.loads(ruta.read_text(encoding='utf-8'))
    if cfg['clave'].startswith('CAMBIAR') or len(cfg['clave']) < 16:
        sys.exit('La clave de config.json es muy corta o sigue siendo la de ejemplo.')
    return cfg


def leer_alerta(texto):
    # Ejemplo: LONG TAOUSDT.P 1 · 3/3 | E1 218.2 ($402) | E2 217.5 ($603) | SL 216.4 | TP1 219.8 | TP2 221 | 50x
    t = texto.strip()
    m = re.match(r'^(LONG|SHORT)\s+(\S+)\s+(\S+)\s*·\s*(\d)/3', t)
    if not m:
        raise ValueError('formato no reconocido')
    lado, ticker, tf, pts = m.group(1), m.group(2), m.group(3), int(m.group(4))
    sim = ticker.split('.')[0].replace('/', '').upper()
    ents = [(int(n), float(p), float(usd)) for n, p, usd in ENTRADA.findall(t)]
    niv = {k: float(v) for k, v in NIVEL.findall(t)}
    apal = re.search(r'\|\s*(\d+)x\s*$', t)
    if not ents or 'SL' not in niv or not apal:
        raise ValueError('faltan entrada, SL o apalancamiento')
    return dict(lado=lado, simbolo=sim, tf=tf, puntos=pts, entradas=ents, sl=niv['SL'],
                tp1=niv.get('TP1'), tp2=niv.get('TP2'), apal=int(apal.group(1)))


def leer_evento(texto):
    # Avisos de gestion del EZ SNIPER: "TP1 TAOUSDT.P 1 | LONG | SL 218.2" (cierra la mitad y SL a break-even),
    # "SL TAOUSDT.P 1 | LONG | SL 219.0" (el stop sube con la linea) y "CIERRE TAOUSDT.P 1 | LONG | GIRO". Otro texto: None.
    m = re.match(r'^(TP1|SL|CIERRE)\s+(\S+)\s+(\S+)\s*\|\s*(LONG|SHORT)\s*\|\s*(.+?)\s*$', texto.strip())
    if not m:
        return None
    tipo, ticker, tf, lado, resto = m.groups()
    ev = dict(evento=tipo, simbolo=ticker.split('.')[0].replace('/', '').upper(), tf=tf, lado=lado)
    if tipo in ('TP1', 'SL'):
        s = re.match(r'^SL\s+([0-9.]+)$', resto)
        if not s:
            raise ValueError(tipo + ' sin SL nuevo')
        ev['sl_nuevo'] = float(s.group(1))
    else:
        ev['motivo'] = resto
    return ev


def plan_evento(ev):
    # Lo que haria el ejecutor con el aviso (etapa 5 lo implementa de verdad).
    if ev['evento'] == 'TP1':
        return dict(accion='cerrar el 50%% de la posicion a mercado (TP1) y mover el SL a %s (break-even)' % ev['sl_nuevo'])
    if ev['evento'] == 'SL':
        return dict(accion='mover el SL de la posicion a %s (sigue a la linea)' % ev['sl_nuevo'])
    if ev['motivo'] == 'GIRO':
        return dict(accion='cerrar la posicion a mercado y cancelar E2/E3 pendientes')
    return dict(accion='verificar que la posicion cerro en Bitunix y cancelar E2/E3 pendientes (motivo %s)' % ev['motivo'])


def validar(a, cfg, vistos, abiertas):
    if a['simbolo'] not in cfg['simbolos_permitidos']:
        return 'simbolo no permitido: ' + a['simbolo']
    e1 = a['entradas'][0][1]
    if (a['lado'] == 'LONG' and not a['sl'] < e1) or (a['lado'] == 'SHORT' and not a['sl'] > e1):
        return 'SL del lado equivocado'
    margen = sum(u for _, _, u in a['entradas'])
    if margen > cfg['max_margen_total_usd']:
        return 'margen total %.2f supera el tope %.2f' % (margen, cfg['max_margen_total_usd'])
    if a['simbolo'] in abiertas:
        return 'ya hay una operacion abierta en ' + a['simbolo']
    if len(abiertas) >= cfg['max_operaciones_abiertas']:
        return 'ya hay %d operaciones abiertas' % len(abiertas)
    clave = (a['simbolo'], a['lado'], a['tf'])
    if time.time() - vistos.get(clave, 0) < cfg['segundos_duplicado']:
        return 'alerta duplicada'
    return None


def plan(a):
    # Lo que se mandaria a Bitunix: E1 a mercado y E2/E3 como ordenes limite, con el SL en cada una.
    lado = 'BUY' if a['lado'] == 'LONG' else 'SELL'
    ords = []
    for n, precio, usd in a['entradas']:
        qty = usd * a['apal'] / precio
        ords.append(dict(entrada='E%d' % n, orderType='MARKET' if n == 1 else 'LIMIT', side=lado, precio=precio,
                         margen_usd=usd, qty=round(qty, 6), slPrice=a['sl'], tpPrice=a['tp2']))
    return dict(cambiar_apalancamiento_a=a['apal'], ordenes=ords, tp1_cierra_mitad_y_sl_a_entrada=a['tp1'])


class Manejador(BaseHTTPRequestHandler):
    cfg, vistos, abiertas = None, {}, {}

    def responder(self, codigo, texto):
        cuerpo = texto.encode('utf-8')
        self.send_response(codigo)
        self.send_header('Content-Type', 'text/plain; charset=utf-8')
        self.send_header('Content-Length', str(len(cuerpo)))
        self.end_headers()
        self.wfile.write(cuerpo)

    def do_POST(self):
        partes = self.path.strip('/').split('/')
        if len(partes) != 2 or partes[0] != 'alerta' or not hmac.compare_digest(partes[1], self.cfg['clave']):
            return self.responder(404, 'no')
        largo = int(self.headers.get('Content-Length') or 0)
        if largo > 4000:
            return self.responder(413, 'grande')
        texto = self.rfile.read(largo).decode('utf-8', 'replace')
        reg = dict(hora=time.strftime('%Y-%m-%d %H:%M:%S'), modo=self.cfg['modo'], texto=texto)
        try:
            ev = leer_evento(texto)
            if ev:
                reg['evento'] = ev
                reg['resultado'] = 'HARIA'
                reg['plan'] = plan_evento(ev)
                if self.cfg['modo'] != 'prueba':
                    reg['resultado'] = 'NO IMPLEMENTADO'
                    reg['motivo'] = 'solo existe el modo prueba'
                with REGISTRO.open('a', encoding='utf-8') as f:
                    f.write(json.dumps(reg, ensure_ascii=False) + '\n')
                print(reg['hora'], reg['resultado'], ev['evento'], ev['simbolo'])
                return self.responder(200, reg['resultado'])
            a = leer_alerta(texto)
            motivo = validar(a, self.cfg, self.vistos, self.abiertas)
            reg['alerta'] = a
            if motivo:
                reg['resultado'] = 'RECHAZADA'
                reg['motivo'] = motivo
            else:
                self.vistos[(a['simbolo'], a['lado'], a['tf'])] = time.time()
                reg['resultado'] = 'HARIA'
                reg['plan'] = plan(a)
                if self.cfg['modo'] != 'prueba':
                    reg['resultado'] = 'NO IMPLEMENTADO'
                    reg['motivo'] = 'solo existe el modo prueba'
        except ValueError as e:
            reg['resultado'] = 'ILEGIBLE'
            reg['motivo'] = str(e)
        with REGISTRO.open('a', encoding='utf-8') as f:
            f.write(json.dumps(reg, ensure_ascii=False) + '\n')
        print(reg['hora'], reg['resultado'], reg.get('motivo', ''), (reg.get('alerta') or {}).get('simbolo', ''))
        self.responder(200, reg['resultado'])

    def log_message(self, *a):
        pass


if __name__ == '__main__':
    cfg = cargar_config()
    Manejador.cfg = cfg
    print('Ejecutor en modo %s, puerto %d. Ctrl+C para parar.' % (cfg['modo'], cfg['puerto']))
    ThreadingHTTPServer(('127.0.0.1', cfg['puerto']), Manejador).serve_forever()
