// Estado de la pantalla: lo que manda el motor (saldo, posiciones, vigilantes, eventos) y la hoja abierta a la derecha.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'tema.dart';

class Hoja {
  Hoja(this.tipo, [this.datos = const {}]);
  final String tipo; // confirmar | resultado | ajustes | manual | aviso | pregunta | tv | senal | vigilar
  final Map<String, dynamic> datos;
}

class SniperEstado extends ChangeNotifier {
  SniperEstado(this.motor);
  final Motor motor;

  Map<String, dynamic>? e;
  bool conectado = false;
  bool arrancando = false;
  int _ultimo = 0;
  bool _primera = true;
  final logs = <Map<String, dynamic>>[];
  Hoja? hoja;
  bool compacto = false;
  /// Tamaño de toda la pantalla: 1.0 grande, 0.85 mediana, 0.72 pequeña (se guarda en sniper/pantalla.json).
  double escala = 1.0;
  /// La mira: false = gira solo mientras el grafico abierto espera su señal; true = gira siempre (se guarda con el tamaño).
  bool radarFijo = false;
  bool verPos = true;
  bool apuntando = false;
  Timer? _timer;
  Timer? _tCierreSenal;
  static const segundosHojaSenal = 60; // cuanto dura abierta la hoja de "Nueva señal" si no se toca
  bool _ocupado = false;
  int _fallos = 0;

  bool get real => e?['real'] == true;

  File get _archivoPantalla => File(Motor.ruta(motor.carpeta, 'pantalla.json'));

  void _cargarPantalla() {
    if (motor.remoto) {
      radarFijo = true; // el telefono: el radar siempre encendido (la app casi siempre esta cerrada, no hay problema de consumo)
      return; // y la pantalla ya ocupa todo
    }
    try {
      final d = jsonDecode(_archivoPantalla.readAsStringSync()) as Map;
      escala = ((d['escala'] ?? 1.0) as num).toDouble().clamp(0.6, 1.0);
      radarFijo = d['radar_fijo'] == true;
    } catch (_) {}
  }

  void ponerEscala(double v) {
    escala = v;
    _guardarPantalla();
    notifyListeners();
  }

  void ponerRadarFijo(bool v) {
    radarFijo = v;
    _guardarPantalla();
    notifyListeners();
  }

  void _guardarPantalla() {
    if (motor.remoto) return;
    try {
      _archivoPantalla.writeAsStringSync(jsonEncode({'escala': escala, 'radar_fijo': radarFijo}));
    } catch (_) {}
  }

  void iniciar() {
    _cargarPantalla();
    _timer = Timer.periodic(const Duration(milliseconds: 1000), (_) => _tick());
    _tick();
  }

  /// Telefono: la app paso a segundo plano (no gastar bateria ni datos preguntando cada segundo).
  void pausar() {
    _timer?.cancel();
    _timer = null;
  }

  /// Telefono: la app volvio al frente.
  void reanudar() {
    if (_timer != null) return;
    _timer = Timer.periodic(const Duration(milliseconds: 1000), (_) => _tick());
    _tick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tCierreSenal?.cancel();
    super.dispose();
  }

  Future<void> _tick() async {
    if (_ocupado) return;
    _ocupado = true;
    try {
      final r = await motor.get('/estado?desde=$_ultimo');
      if (r == null) {
        _fallos++;
        conectado = false;
        if (_fallos >= 2 && !motor.remoto) {
          arrancando = true;
          await motor.arrancar();
        }
      } else {
        _fallos = 0;
        conectado = true;
        arrancando = false;
        e = r;
        if ((r['ultimo'] as int) < _ultimo) _ultimo = 0; // el motor se reinicio
        for (final ev in (r['eventos'] as List)) {
          _evento(Map<String, dynamic>.from(ev as Map));
        }
        _ultimo = r['ultimo'] as int;
        _primera = false;
      }
      notifyListeners();
    } finally {
      _ocupado = false;
    }
  }

  void _evento(Map<String, dynamic> ev) {
    switch (ev['tipo']) {
      case 'log':
        logs.add(ev);
        if (logs.length > 300) logs.removeAt(0);
        break;
      case 'abrir_plan':
        if (_primera) return; // no reabrir señales viejas al conectar
        sonar();
        hoja = Hoja('confirmar', Map<String, dynamic>.from(ev['plan'] as Map));
        break;
      case 'aviso':
        if (_primera) return;
        hoja = Hoja('aviso', {'titulo': ev['titulo'] ?? 'Sniper', 'texto': ev['texto'] ?? ''});
        break;
      case 'preguntar_tv':
        if (_primera && hoja != null) return;
        hoja = Hoja('tv');
        break;
      case 'sonido':
        if (!_primera) sonar();
        break;
      case 'senal': // señal nueva del escaner: suena siempre; se abre si no interrumpe Confirmar, Ajustes o Entrada manual
        if (_primera) return;
        sonar();
        final sen = Map<String, dynamic>.from(ev['senal'] as Map);
        if (sen['auto'] == true) break; // la maneja el automatico: se abrira su resultado
        final t = hoja?.tipo;
        if (t == null || t == 'senal' || t == 'aviso') {
          final h = Hoja('senal', sen);
          hoja = h;
          // La hoja de "Nueva señal" se cierra sola a los 60 s (solo si sigue siendo esa misma hoja: no cierra lo que usted abra despues).
          _tCierreSenal?.cancel();
          _tCierreSenal = Timer(const Duration(seconds: segundosHojaSenal), () {
            if (identical(hoja, h)) {
              hoja = null;
              notifyListeners();
            }
          });
        }
        break;
      case 'auto': // entrada automatica: se muestra el resultado (las ordenes enviadas)
        if (_primera) return;
        sonar();
        final t2 = hoja?.tipo;
        if (t2 == null || t2 == 'senal' || t2 == 'aviso' || t2 == 'resultado') hoja = Hoja('resultado', {'id': ev['resultado']});
        break;
    }
  }

  void abrir(Hoja? h) {
    hoja = h;
    notifyListeners();
  }

  void aviso(String titulo, String texto) => abrir(Hoja('aviso', {'titulo': titulo, 'texto': texto}));

  Future<void> apuntar() async {
    if (apuntando) return;
    apuntando = true;
    notifyListeners();
    final r = await motor.post('/apuntar');
    apuntando = false;
    if (r['ok'] == true) {
      hoja = Hoja('confirmar', Map<String, dynamic>.from(r['plan'] as Map));
    } else {
      hoja = Hoja('aviso', {'titulo': 'Apuntar', 'texto': r['motivo'] ?? 'No pude apuntar.'});
    }
    notifyListeners();
  }

  /// Pone esa moneda (y temporalidad, si viene) en el grafico de TradingView. Si no puede, lo dice en un aviso.
  Future<void> verEnGrafico(String sim, String tf) async {
    final r = await post('/escaner/ver', {'sim': sim, 'tf': tf});
    if (r['ok'] != true) aviso('Ver en grafico', '${r['motivo'] ?? ''}');
  }

  /// Apuntar a una señal del escaner: el motor calcula el EZ SNIPER de esa moneda y temporalidad sin tocar el grafico.
  Future<void> apuntarSenal(String sim, String tf) async {
    if (apuntando) return;
    apuntando = true;
    notifyListeners();
    final r = await motor.post('/escaner/apuntar', {'sim': sim, 'tf': tf});
    apuntando = false;
    if (r['ok'] == true) {
      hoja = Hoja('confirmar', Map<String, dynamic>.from(r['plan'] as Map));
    } else {
      hoja = Hoja('aviso', {'titulo': 'Apuntar', 'texto': r['motivo'] ?? 'No pude apuntar.'});
    }
    notifyListeners();
  }

  Future<Map<String, dynamic>> post(String ruta, [Map<String, dynamic>? d]) async {
    final r = await motor.post(ruta, d);
    unawaited(_tick());
    return r;
  }
}
