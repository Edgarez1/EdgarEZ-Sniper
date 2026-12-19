// Acciones y textos de la ventana de la PC (los mismos del panel anterior).
import 'package:window_manager/window_manager.dart';

import 'estado.dart';

/// Tiempo que lleva una señal: '45m', '3h' o '2d' (una señal vive lo que dure su operacion, puede pasar de una hora).
String haceCuanto(int min) => min < 60 ? '${min}m' : (min < 48 * 60 ? '${min ~/ 60}h' : '${min ~/ 1440}d');

/// Cerrar: solo la ventana (el motor sigue vigilando y hablando) o apagar todo (silencio total).
void preguntarCierre(SniperEstado s) {
  if (!s.conectado) {
    windowManager.close();
    return;
  }
  final vig = (s.e?['vigilando'] ?? 0) as num;
  s.abrir(Hoja('pregunta', {
    'titulo': 'Cerrar el Sniper',
    'texto': 'Solo la ventana: el motor sigue en segundo plano, vigila las operaciones y avisa las señales en voz alta.\n\n'
        'Apagar todo: se cierra tambien el motor y queda en silencio. Al volver a abrir el Sniper arranca en PRUEBA.'
        '${vig > 0 ? '\n\nOjo: hay $vig operacion(es) vigilada(s); si apaga todo, nadie mueve su BE ni el parcial.' : ''}',
    'no': 'Solo la ventana',
    'accionNo': () async => windowManager.close(),
    'si': 'Apagar todo',
    'peligro': true,
    'accion': () async {
      try {
        await s.motor.post('/apagar');
      } catch (_) {}
      await windowManager.close();
    },
  }));
}

void cerrarPosicion(SniperEstado s, Map p) {
  s.abrir(Hoja('pregunta', {
    'titulo': 'Cerrar posicion',
    'texto': 'Cerrar a mercado ${p['sim']} (${p['largo'] == true ? 'LONG' : 'SHORT'} ${p['apal']}x).\n'
        '${s.real ? 'Es una orden REAL en Bitunix.' : 'Modo PRUEBA: no se enviara nada.'}',
    'si': 'Cerrar posicion',
    'peligro': s.real,
    'accion': () async {
      final r = await s.post('/posicion/cerrar', {'id': p['id']});
      s.aviso('Cerrar posicion', (r['mensaje'] ?? r['motivo'] ?? '') as String);
    },
  }));
}

/// Vigilar una posicion abierta a mano: abre la hoja donde el Sniper explica que va a hacer (BE, parciales y TP1).
void vigilarPosicion(SniperEstado s, Map p) => s.abrir(Hoja('vigilar', {'id': p['id'], 'sim': p['sim']}));

void cerrarTodas(SniperEstado s) {
  final pos = (s.e?['posiciones'] as List?) ?? const [];
  if (pos.isEmpty) return;
  final n = pos.length;
  final lineas = <String>[
    for (final p in pos.take(6))
      '${(p as Map)['sim']} ${p['largo'] == true ? 'LONG' : 'SHORT'} ${(p['pnl'] as List?)?.first ?? ''}',
    if (n > 6) 'y ${n - 6} mas',
  ];
  final total = ((s.e?['resumen'] as Map?)?['total'] as List?)?.first;
  final auto = (s.e?['auto'] as Map?)?['activo'] == true;
  s.abrir(Hoja('pregunta', {
    'titulo': 'Cerrar todas',
    'texto': 'Cerrar a mercado ${n == 1 ? 'la posicion abierta' : 'las $n posiciones abiertas'} en su cuenta, tambien las que no abrio el Sniper:\n\n'
        '${lineas.join('\n')}\n\n'
        '${total != null ? 'Total ahora: $total (antes de comisiones; puede cambiar al cerrar).\n' : ''}'
        'Tambien se cancelan las entradas pendientes del Sniper en esas monedas.\n'
        '${auto ? 'El automatico sigue encendido: puede volver a entrar con una señal nueva.\n' : ''}'
        '${s.real ? 'Son ordenes REALES en Bitunix.' : 'Modo PRUEBA: no se enviara nada.'}',
    'si': 'Cerrar todas',
    'peligro': s.real,
    'accion': () async {
      final r = await s.post('/posiciones/cerrar_todas');
      s.aviso('Cerrar todas', (r['mensaje'] ?? r['motivo'] ?? '') as String);
    },
  }));
}

/// Pone en TradingView la moneda (y temporalidad) de una posicion.
void verPosicion(SniperEstado s, Map p) {
  final deInfo = RegExp(r'^(\d+[mhHDdWw]|D|W)\s·').firstMatch('${p['info']}')?.group(1) ?? '';
  s.verEnGrafico('${p['par'] ?? '${p['sim']}USDT'}', '${p['tf'] ?? deInfo}');
}

void verSenal(SniperEstado s, Map x) {
  s.verEnGrafico('${x['sim']}', '${x['tf']}');
  s.apuntarSenal('${x['sim']}', '${x['tf']}');
}

String textoConectando(SniperEstado s) => s.arrancando ? 'Arrancando el motor del Sniper...' : 'Conectando con el motor...';

/// Lo que esta mal y hay que ver arriba (Bitunix, escaner o un mensaje del momento). El segundo dato: si es grave.
List<(String, bool)> problemas(Map e) {
  final out = <(String, bool)>[];
  final b = e['bitunix'] as Map? ?? {};
  if (b['estado'] == 'ip') out.add(('IP no permitida en Bitunix: ${b['detalle']}', true));
  if (b['estado'] == 'error') out.add(('Sin conexion con Bitunix', true));
  final x = e['escaner'] as Map? ?? {};
  if (x['activo'] == true) {
    if (x['estado'] == 'sin_indicador') {
      out.add(('Escaner: falta el EZ SNIPER en su grafico', false));
    } else if (x['estado'] != 'escaneando') {
      out.add(('Escaner: esperando TradingView...', false));
    }
  }
  final flash = (e['tv'] as Map?)?['flash'] as String?;
  if (flash != null) out.add((flash, false));
  return out;
}

String textoTv(Map e) {
  final tv = e['tv'] as Map? ?? {};
  return switch (tv['estado']) {
    'conectado' => 'TradingView: ${tv['alertas']} alertas',
    'abriendo' => 'TradingView: abriendo...',
    'reiniciando' => 'TradingView: reiniciando...',
    _ => 'TradingView: sin conectar',
  };
}

String textoEscaner(Map e) {
  final x = e['escaner'] as Map? ?? {};
  if (x['activo'] != true) return 'Escaner apagado';
  if (x['estado'] != 'escaneando') return 'Escaner en espera';
  if (x['vuelta'] == null) return 'Escaner: primera vuelta (${x['revisadas']}/${x['monedas']} monedas)...';
  return 'Escaner: ${x['monedas']} monedas · cada ${x['vuelta']} s';
}

String textoAuto(Map e, bool real, {bool corto = false}) {
  final au = e['auto'] as Map? ?? {};
  if (au['activo'] != true) return 'Automatico apagado';
  if ((au['parado'] ?? '') != '') return 'Automatico en pausa (tope del dia)';
  final perd = (au['perdida'] as num?)?.toDouble() ?? 0;
  final hoy = 'hoy ${perd > 0 ? '-' : '+'}\$${perd.abs().toStringAsFixed(2)}';
  if (corto) return 'Auto ${au['abiertas']}/${au['max']} · $hoy';
  return 'Auto${real ? '' : ' (PRUEBA)'} ${au['abiertas']}/${au['max']} · ${au['monedas']} mon · $hoy';
}
