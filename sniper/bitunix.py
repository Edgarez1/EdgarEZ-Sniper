# Cliente de Bitunix Futures. Lectura (cuenta, posiciones, precios) y envio de ordenes (solo lo usa la ventana con el modo REAL activado).
# Firma segun la documentacion oficial: digest = SHA256(nonce + timestamp + api-key + queryParams + body),
# sign = SHA256(digest + secretKey), ambos en hexadecimal. queryParams = pares clave+valor ordenados por clave, sin separadores.
import email.utils, hashlib, json, secrets, time, urllib.parse, urllib.request
from pathlib import Path

BASE = 'https://fapi.bitunix.com'

# Diferencia de reloj (ms) entre Bitunix y este equipo. Bitunix rechaza las firmas con mas de 60 s de diferencia
# (code=10011), asi que se mide con la hora ("Date") de cada respuesta del servidor y se corrige sola.
_desfase = [0]


def _medir_hora(r):
    try:
        srv = email.utils.parsedate_to_datetime(r.headers['Date']).timestamp()
        d = (srv - time.time()) * 1000
        _desfase[0] = int(d) if abs(d) >= 2000 else 0     # la hora del servidor viene en segundos: menos de 2 s no se toca
    except Exception:
        pass


def _hora_ms():
    return int(time.time() * 1000) + _desfase[0]


def _sha(texto):
    return hashlib.sha256(texto.encode('utf-8')).hexdigest()


class Bitunix:
    def __init__(self, api_key, api_secret):
        self.api_key, self.api_secret = api_key, api_secret

    @classmethod
    def desde_config(cls, ruta=None):
        # Primero las claves cifradas con Windows (claves.dat); si no hay, las de config.json.
        try:
            import claves
            k = claves.leer()
            if k:
                return cls(*k)
        except Exception:
            pass
        ruta = ruta or Path(__file__).parent / 'config.json'
        c = json.loads(Path(ruta).read_text(encoding='utf-8'))
        return cls(c['bitunix_api_key'], c['bitunix_api_secret'])

    def _firmar(self, params, cuerpo):
        nonce = secrets.token_hex(16)
        ts = str(_hora_ms())
        qp = ''.join(k + str(params[k]) for k in sorted(params))
        digest = _sha(nonce + ts + self.api_key + qp + cuerpo)
        return {'api-key': self.api_key, 'nonce': nonce, 'timestamp': ts, 'sign': _sha(digest + self.api_secret),
                'Content-Type': 'application/json'}

    def get(self, ruta, params=None, _otra=True):
        params = params or {}
        url = BASE + ruta + ('?' + urllib.parse.urlencode(params) if params else '')
        req = urllib.request.Request(url, headers=self._firmar(params, ''), method='GET')
        with urllib.request.urlopen(req, timeout=15) as r:
            _medir_hora(r)
            datos = json.loads(r.read().decode('utf-8'))
        if datos.get('code') == 10011 and _otra:
            return self.get(ruta, params, False)          # reloj desfasado: ya quedo medido, se repite una vez
        if datos.get('code') != 0:
            raise RuntimeError('Bitunix respondio code=%s msg=%s' % (datos.get('code'), datos.get('msg')))
        return datos['data']

    def post(self, ruta, cuerpo, _otra=True):
        txt = json.dumps(cuerpo, separators=(',', ':'))
        req = urllib.request.Request(BASE + ruta, data=txt.encode('utf-8'), headers=self._firmar({}, txt), method='POST')
        with urllib.request.urlopen(req, timeout=15) as r:
            _medir_hora(r)
            datos = json.loads(r.read().decode('utf-8'))
        # 10011 = Bitunix rechazo la firma por la hora: la orden NO se ejecuto, se puede repetir con la hora corregida
        if datos.get('code') == 10011 and _otra:
            return self.post(ruta, cuerpo, False)
        if datos.get('code') != 0:
            raise RuntimeError('Bitunix respondio code=%s msg=%s' % (datos.get('code'), datos.get('msg')))
        return datos.get('data')

    @staticmethod
    def publico(ruta, params=None):
        url = BASE + ruta + ('?' + urllib.parse.urlencode(params) if params else '')
        req = urllib.request.Request(url, headers={'User-Agent': 'EdgarEZ-Sniper'})
        with urllib.request.urlopen(req, timeout=15) as r:
            _medir_hora(r)
            datos = json.loads(r.read().decode('utf-8'))
        if datos.get('code') != 0:
            raise RuntimeError('Bitunix respondio code=%s msg=%s' % (datos.get('code'), datos.get('msg')))
        return datos['data']

    # --- mercado (publico) ---
    def precio(self, simbolo):
        d = self.publico('/api/v1/futures/market/tickers', {'symbols': simbolo})
        return float(d[0]['lastPrice'])

    def precios(self, simbolos):
        """Ultimo precio de varios simbolos en una sola llamada publica: {simbolo: precio}."""
        d = self.publico('/api/v1/futures/market/tickers', {'symbols': ','.join(simbolos)})
        return {x['symbol']: float(x['lastPrice']) for x in d}

    def par(self, simbolo):
        d = self.publico('/api/v1/futures/market/trading_pairs', {'symbols': simbolo})
        return d[0]

    # --- ordenes (SOLO con modo REAL) ---
    def apalancamiento(self, simbolo, x, moneda='USDT'):
        return self.post('/api/v1/futures/account/change_leverage', {'marginCoin': moneda, 'symbol': simbolo, 'leverage': int(x)})

    def orden(self, cuerpo):
        return self.post('/api/v1/futures/trade/place_order', cuerpo)

    def mover_sl(self, simbolo, position_id, precio, tipo='MARK_PRICE'):
        # Cambia el stop de la posicion MODIFICANDO su orden TP/SL por id (el endpoint "position/modify_order"
        # responde vacio y no cambia nada). Si la posicion no tiene stop, devuelve ('modify_fallo', ...) para crearlo.
        try:
            lista = self.get('/api/v1/futures/tpsl/get_pending_orders', {'symbol': simbolo})
            sls = [o for o in (lista or []) if str(o.get('positionId')) == str(position_id) and o.get('slPrice')]
            if not sls:
                return ('modify_fallo', 'la posicion no tiene stop')
            res = []
            for o in sls:
                cuerpo = {'orderId': str(o['id']), 'slPrice': str(precio), 'slStopType': tipo}
                if o.get('slQty') is not None:
                    cuerpo['slQty'] = str(o['slQty'])
                if o.get('tpPrice'):                       # TP y SL pegados en la misma orden (tipico de lo puesto a mano): se conserva el TP
                    for c in ('tpPrice', 'tpStopType', 'tpOrderType', 'tpOrderPrice', 'tpQty'):
                        if o.get(c) not in (None, ''):
                            cuerpo[c] = str(o[c])
                res.append(self.post('/api/v1/futures/tpsl/modify_order', cuerpo))
            return res
        except RuntimeError as e:
            return ('modify_fallo', str(e))

    def poner_sl(self, simbolo, position_id, precio, qty, tipo='MARK_PRICE'):
        return self.post('/api/v1/futures/tpsl/place_order', {
            'symbol': simbolo, 'positionId': str(position_id), 'slPrice': str(precio), 'slStopType': tipo, 'slQty': str(qty)})

    def ordenes_pendientes(self, simbolo):
        return self.get('/api/v1/futures/trade/get_pending_orders', {'symbol': simbolo})

    def mejor_precio(self, simbolo):
        """(mejor compra, mejor venta) del libro de ordenes (publico)."""
        d = Bitunix.publico('/api/v1/futures/market/depth', {'symbol': simbolo, 'limit': '1'})
        return float(d['bids'][0][0]), float(d['asks'][0][0])

    def cancelar(self, simbolo, ids):
        return self.post('/api/v1/futures/trade/cancel_orders', {'symbol': simbolo, 'orderList': [{'orderId': str(i)} for i in ids]})

    # --- lectura ---
    def cuenta(self, moneda='USDT'):
        return self.get('/api/v1/futures/account', {'marginCoin': moneda})

    def posiciones(self, simbolo=None):
        return self.get('/api/v1/futures/position/get_pending_positions', {'symbol': simbolo} if simbolo else {})
