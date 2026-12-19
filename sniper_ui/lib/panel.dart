// Panel principal: encabezado con los tres puntos, boton Apuntar, estado y posiciones.
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'acciones.dart' show haceCuanto, vigilarPosicion;
import 'estado.dart';
import 'plataforma.dart';
import 'tema.dart';

class PanelPrincipal extends StatelessWidget {
  const PanelPrincipal(this.s, this.scroll, {super.key});
  final SniperEstado s;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final e = s.e;
    return Container(
      color: C.panel,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _cabecera(context),
        const SizedBox(height: 10),
        Boton(s.apuntando ? 'Leyendo el grafico...' : 'Apuntar',
            onTap: s.conectado ? s.apuntar : null,
            cargando: s.apuntando,
            color: C.verde,
            colorTexto: Colors.white,
            alto: 52,
            size: 19,
            peso: FontWeight.w800,
            brillo: true),
        // La cabecera y Apuntar quedan fijos; solo se desplaza lo de abajo (con su propia barra).
        if (!s.compacto)
          Flexible(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: Scrollbar(
                controller: scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: scroll,
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SizedBox(height: 10),
                    _estado(e),
                    if (e != null && s.conectado) ..._escaner(e),
                    if (e != null) ..._posiciones(context, e),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _cabecera(BuildContext context) => ArrastrarVentana(
        child: SizedBox(
          height: 28,
          child: Row(children: [
            if (!esMovil) ...[ // en el telefono no hay ventana que cerrar, minimizar ni achicar
              _punto(const Color(0xFFFF5F57), 'Cerrar', _preguntarCierre),
              const SizedBox(width: 7),
              _punto(const Color(0xFFFEBC2E), 'Minimizar', () => windowManager.minimize()),
              const SizedBox(width: 7),
              _punto(const Color(0xFF28C840), s.compacto ? 'Mostrar todo' : 'Solo el boton Apuntar', () {
                s.compacto = !s.compacto;
                s.abrir(s.hoja);
              }),
              const SizedBox(width: 12),
            ],
            Text('SNIPER', style: st(14, peso: FontWeight.w800, espaciado: 1.2)),
            const SizedBox(width: 8),
            Insignia(s.real),
            const Spacer(),
            _Engranaje(() => s.abrir(s.hoja?.tipo == 'ajustes' ? null : Hoja('ajustes'))),
          ]),
        ),
      );

  Widget _punto(Color c, String ayuda, VoidCallback f) => Tooltip(
        message: ayuda,
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(onTap: f, child: Container(width: 12, height: 12, decoration: BoxDecoration(color: c, shape: BoxShape.circle))),
        ),
      );

  Widget _estado(Map<String, dynamic>? e) {
    if (!s.conectado || e == null) {
      return Row(children: [
        const SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.6, color: C.ambar)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
              s.motor.remoto
                  ? 'Buscando la PC... Revise que la PC este prendida con el Sniper abierto y que Tailscale este conectado en los dos.'
                  : s.arrancando
                      ? 'Arrancando el motor del Sniper...'
                      : 'Conectando con el motor...',
              style: st(11.5, color: C.ambar)),
        ),
      ]);
    }
    final n = e['vigilando'] as int? ?? 0;
    final saldo = e['saldo'];
    final b = e['bitunix'] as Map? ?? {};
    final tv = e['tv'] as Map? ?? {};
    final lineas = <Widget>[
      Row(children: [
        Icon(Icons.radio_button_checked, size: 11, color: n > 0 ? C.verdeTxt : C.tenue),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Vigilando $n${saldo != null ? ' · saldo \$${(saldo as num).toStringAsFixed(2)}' : ''}',
              style: st(11.5, color: n > 0 ? C.verdeTxt : C.suave)),
        ),
        Text('EdgarEZ', style: st(11, color: C.tenue)),
      ]),
    ];
    if (b['estado'] == 'ip') {
      lineas.add(Text('IP no permitida en Bitunix: ${b['detalle']}', style: st(11, color: C.rojo, peso: FontWeight.w600)));
    } else if (b['estado'] == 'error') {
      lineas.add(Text('Sin conexion con Bitunix', style: st(11, color: C.rojo)));
    }
    final est = tv['estado'];
    lineas.add(Row(children: [
      Text('TradingView: ', style: st(10.5, color: C.tenue)),
      Text(
          est == 'conectado'
              ? '${tv['alertas']} alertas'
              : est == 'abriendo'
                  ? 'abriendo...'
                  : est == 'reiniciando'
                      ? 'reiniciando...'
                      : 'sin conectar',
          style: st(10.5, color: est == 'conectado' ? C.suave : C.ambar)),
      if (est == 'sin_conectar') ...[const SizedBox(width: 8), Enlace('Conectar', size: 10.5, onTap: () => s.post('/tv', {'accion': 'conectar'}))],
    ]));
    final flash = tv['flash'] as String?;
    final tac = tv['indicador'] as String? ?? '';
    if (flash != null || tac.isNotEmpty) {
      lineas.add(Text(flash ?? tac, style: st(10.5, color: flash != null ? C.ambar : C.tenue)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final l in lineas) Padding(padding: const EdgeInsets.only(bottom: 2.5), child: l),
    ]);
  }

  /// Escaner: una linea de estado y las señales confirmadas (se pulsan para apuntar).
  List<Widget> _escaner(Map<String, dynamic> e) {
    final x = e['escaner'] as Map? ?? {};
    final sen = (x['senales'] as List?) ?? [];
    String txt;
    Color col = C.tenue;
    if (x['activo'] != true) {
      txt = 'Escaner apagado';
    } else if (x['estado'] == 'sin_indicador') {
      txt = 'Escaner: falta el EZ SNIPER en su grafico';
      col = C.ambar;
    } else if (x['estado'] != 'escaneando') {
      txt = 'Escaner: esperando TradingView...';
      col = C.ambar;
    } else if (x['vuelta'] == null) {
      txt = 'Escaner: primera vuelta (${x['revisadas']}/${x['monedas']} monedas)...';
    } else {
      txt = 'Escaner: ${x['monedas']} monedas · cada ${x['vuelta']} s';
    }
    if (sen.isNotEmpty) txt += ' · ${sen.length} ${sen.length == 1 ? 'señal' : 'señales'}';
    final au = e['auto'] as Map? ?? {};
    final auOn = au['activo'] == true;
    final parado = (au['parado'] ?? '') != '';
    final perd = (au['perdida'] as num?)?.toDouble() ?? 0;
    return [
      const SizedBox(height: 6),
      Row(children: [
        Icon(Icons.bolt, size: 13, color: !auOn ? C.tenue : (parado ? C.rojo : (s.real ? C.verdeTxt : C.ambar))),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
              !auOn
                  ? 'Automatico apagado'
                  : parado
                      ? 'Automatico en pausa (tope del dia)'
                      : 'Auto${s.real ? '' : ' (PRUEBA)'}: ${au['monedas']} mon. · ${au['abiertas']}/${au['max']} · '
                          'hoy ${perd > 0 ? '-' : '+'}\$${perd.abs().toStringAsFixed(2)} de \$${(au['tope'] as num?)?.toStringAsFixed(0) ?? '?'}',
              overflow: TextOverflow.ellipsis,
              style: st(10.5, color: !auOn ? C.tenue : (parado ? C.rojo : (s.real ? C.verdeTxt : C.ambar)))),
        ),
        Enlace(auOn ? 'apagar' : 'ajustes', size: 10.5, color: auOn ? C.rojo : C.azul, onTap: () {
          auOn ? s.post('/ajustes', {'auto': false}) : s.abrir(Hoja('ajustes'));
        }),
      ]),
      const SizedBox(height: 4),
      Row(children: [
        Icon(Icons.radar, size: 13, color: x['activo'] == true && x['estado'] == 'escaneando' ? C.azul : C.tenue),
        const SizedBox(width: 6),
        Expanded(child: Text(txt, style: st(10.5, color: col))),
        if (x['activo'] != true) Enlace('encender', size: 10.5, onTap: () => s.post('/ajustes', {'escaner': true})),
      ]),
      if (sen.isNotEmpty) ...[
        const SizedBox(height: 6),
        _ListaSenales(s, sen),
      ],
    ];
  }

  List<Widget> _posiciones(BuildContext context, Map<String, dynamic> e) {
    final pos = (e['posiciones'] as List?) ?? [];
    final out = <Widget>[
      const SizedBox(height: 4),
      Center(
        child: Enlace('${s.verPos ? '▴' : '▾'}  Posiciones (${pos.length})', color: C.suave, size: 11.5, onTap: () {
          s.verPos = !s.verPos;
          s.abrir(s.hoja);
        }),
      ),
    ];
    if (!s.verPos || pos.isEmpty) return out;
    final r = e['resumen'] as Map?;
    if (r != null) {
      out.add(const SizedBox(height: 8));
      out.add(Tarjeta(
        padding: EdgeInsets.zero,
        child: Column(children: [
          _filaRes('Total no realizado', r['total'] as List, r['riesgo'] == null && false),
          if (r['riesgo'] != null) _filaRes('Riesgo abierto', r['riesgo'] as List, false),
          _filaRes('Margen en uso', r['margen'] as List, true),
        ]),
      ));
    }
    for (final p0 in pos) {
      final p = p0 as Map;
      final largo = p['largo'] == true;
      out.add(const SizedBox(height: 6));
      out.add(Tarjeta(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            // Clic en el nombre: pone esa moneda (y la temporalidad de la entrada, si la tiene) en el grafico de TradingView.
            Enlace('${p['sim']}', color: C.texto, size: 14, peso: FontWeight.w800,
                onTap: () => s.verEnGrafico('${p['par'] ?? '${p['sim']}USDT'}', '${p['tf'] ?? _tfDeInfo('${p['info']}')}')),
            if (p['vigilada'] == true) ...[
              const SizedBox(width: 6),
              const Tooltip(message: 'Vigilada (BE y parcial)', child: Icon(Icons.visibility, size: 14, color: C.azul)),
            ],
            const SizedBox(width: 8),
            Chip2('${largo ? 'L' : 'S'} ${p['apal']}x', largo ? C.verdeTxt : C.rojo),
            const Spacer(),
            Text((p['pnl'] as List)[0] as String, style: st(14, color: tono((p['pnl'] as List)[1] as String), peso: FontWeight.w800)),
          ]),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(child: Text('${p['info']}', overflow: TextOverflow.ellipsis, style: st(11, color: C.suave))),
            Text((p['pct'] as List)[0] as String, style: st(11, color: tono((p['pct'] as List)[1] as String))),
            const SizedBox(width: 10),
            if (p['puede_vigilar'] == true) ...[Enlace('vigilar', size: 11.5, onTap: () => vigilarPosicion(s, p)), const SizedBox(width: 10)],
            Enlace('cerrar', color: C.rojo, size: 11.5, onTap: () => _cerrar(p)),
          ]),
          if (p['riesgo'] != null) ...[
            const SizedBox(height: 3),
            Text((p['riesgo'] as List)[0] as String, style: st(11, color: tono((p['riesgo'] as List)[1] as String))),
          ],
        ]),
      ));
    }
    return out;
  }

  /// Temporalidad de la entrada tal como sale en la tarjeta ("1m · 0.44 a 71.65" -> "1m"), para motores que no la mandan aparte.
  static String _tfDeInfo(String info) => RegExp(r'^(\d+[mhHDdWw]|D|W)\s·').firstMatch(info)?.group(1) ?? '';

  Widget _filaRes(String a, List v, bool ultima) =>
      FilaDato(a, v[0] as String, colorValor: tono(v[1] as String), ultima: ultima);

  /// Punto rojo: cerrar solo la ventana (el motor sigue vigilando y hablando) o apagar todo (silencio total).
  void _preguntarCierre() {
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

  void _cerrar(Map p) {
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
}

/// Lista de señales del escaner: se ven 2 a la vez y el resto se baja con su propia barra.
class _ListaSenales extends StatefulWidget {
  const _ListaSenales(this.s, this.sen);
  final SniperEstado s;
  final List sen;

  @override
  State<_ListaSenales> createState() => _ListaSenalesState();
}

class _ListaSenalesState extends State<_ListaSenales> {
  static const visibles = 2;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sen = widget.sen;
    final barra = sen.length > visibles;
    return Tarjeta(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: SizedBox(
        height: altoFilaSenal * (barra ? visibles : sen.length),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: barra,
            child: ListView.builder(
              controller: _scroll,
              padding: EdgeInsets.zero,
              itemExtent: altoFilaSenal,
              itemCount: sen.length,
              itemBuilder: (_, i) => _FilaSenal(widget.s, sen[i] as Map, ultima: i == sen.length - 1, barra: barra),
            ),
          ),
        ),
      ),
    );
  }
}

const altoFilaSenal = 32.0;

/// Una señal del escaner: moneda, temporalidad, lado y puntos. Al pulsarla pone esa moneda y temporalidad en el grafico
/// de TradingView y abre Confirmar entrada de esa señal (para ver el grafico y decidir sin buscar la moneda a mano).
class _FilaSenal extends StatefulWidget {
  const _FilaSenal(this.s, this.x, {required this.ultima, this.barra = false});
  final bool barra;
  final SniperEstado s;
  final Map x;
  final bool ultima;

  @override
  State<_FilaSenal> createState() => _FilaSenalState();
}

class _FilaSenalState extends State<_FilaSenal> {
  bool _sobre = false;

  @override
  Widget build(BuildContext context) {
    final x = widget.x;
    final largo = x['lado'] == 'LONG';
    final c = largo ? C.verdeTxt : C.rojo;
    final min = (x['min'] as num?)?.toInt() ?? 0;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _sobre = true),
      onExit: (_) => setState(() => _sobre = false),
      child: GestureDetector(
        onTap: () {
          widget.s.verEnGrafico('${x['sim']}', '${x['tf']}');
          widget.s.apuntarSenal('${x['sim']}', '${x['tf']}');
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: altoFilaSenal,
          alignment: Alignment.centerLeft,
          padding: EdgeInsets.only(left: 10, right: widget.barra ? 16 : 10),
          decoration: BoxDecoration(
            color: _sobre ? C.tarjeta2 : Colors.transparent,
            border: widget.ultima ? null : const Border(bottom: BorderSide(color: C.borde)),
          ),
          child: Row(children: [
            if (x['nueva'] == true) ...[
              Container(width: 7, height: 7, decoration: const BoxDecoration(color: C.ambar, shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text('${x['sim']}'.replaceAll('USDT', ''), overflow: TextOverflow.ellipsis, maxLines: 1, style: st(13, peso: FontWeight.w800)),
            ),
            const SizedBox(width: 4),
            Chip2('${x['tf']}', C.azul, size: 9.5),
            const SizedBox(width: 3),
            Chip2('${largo ? 'L' : 'S'} ${x['pts']}/3', c, size: 10),
            const SizedBox(width: 5),
            Text(min == 0 ? 'ahora' : haceCuanto(min), style: st(10, color: x['nueva'] == true ? C.ambar : C.tenue)),
          ]),
        ),
      ),
    );
  }
}

class _Engranaje extends StatefulWidget {
  const _Engranaje(this.onTap);
  final VoidCallback onTap;

  @override
  State<_Engranaje> createState() => _EngranajeState();
}

class _EngranajeState extends State<_Engranaje> {
  bool _s = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _s = true),
        onExit: (_) => setState(() => _s = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedRotation(
            turns: _s ? 0.12 : 0,
            duration: const Duration(milliseconds: 250),
            child: Icon(Icons.settings, size: 19, color: _s ? C.texto : C.suave),
          ),
        ),
      );
}
