// Hojas que se abren a la derecha del panel: Confirmar entrada, Resultado, Ajustes, Entrada manual y avisos.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:window_manager/window_manager.dart';

import 'estado.dart';
import 'grafico.dart';
import 'plataforma.dart';
import 'tema.dart';

/// Marco comun: encabezado arrastrable con una sola X, contenido desplazable y pie fijo.
class MarcoHoja extends StatelessWidget {
  const MarcoHoja({super.key, required this.s, required this.titulo, required this.child, this.pie, this.insignia = false});
  final SniperEstado s;
  final String titulo;
  final Widget child;
  final Widget? pie;
  final bool insignia;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: FondoNeon(s.real),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ArrastrarVentana(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
              child: Row(children: [
                if (insignia) ...[Insignia(s.real), const SizedBox(width: 10)],
                Expanded(child: Text(titulo.toUpperCase(), style: tit(12.5, espaciado: 2))),
                const SizedBox(width: 8),
                _Cerrar(() => s.abrir(null)),
              ]),
            ),
          ),
          Flexible(
            child: ScrollConfiguration(
              behavior: const _SinBrillo(),
              child: Scrollbar(
                thumbVisibility: false,
                radius: const Radius.circular(8),
                thickness: 6,
                child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: child),
              ),
            ),
          ),
          if (pie != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), child: pie),
        ]),
      );
}

class _SinBrillo extends ScrollBehavior {
  const _SinBrillo();
  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
}

class _Cerrar extends StatefulWidget {
  const _Cerrar(this.onTap);
  final VoidCallback onTap;
  @override
  State<_Cerrar> createState() => _CerrarState();
}

class _CerrarState extends State<_Cerrar> {
  bool _s = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _s = true),
        onExit: (_) => setState(() => _s = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: _s ? C.tarjeta2 : Colors.transparent, borderRadius: BorderRadius.circular(8)),
            child: Icon(Icons.close, size: 17, color: _s ? C.texto : C.suave),
          ),
        ),
      );
}

// ======================= Confirmar entrada =======================
class ConfirmarHoja extends StatefulWidget {
  const ConfirmarHoja(this.s, this.plan, {super.key});
  final SniperEstado s;
  final Map<String, dynamic> plan;
  @override
  State<ConfirmarHoja> createState() => _ConfirmarHojaState();
}

class _ConfirmarHojaState extends State<ConfirmarHoja> {
  late Map<String, dynamic> p = widget.plan;
  late final TextEditingController margen = TextEditingController(text: '${p['margen']}');
  bool enviando = false;
  bool recalculando = false;

  @override
  void didUpdateWidget(covariant ConfirmarHoja old) {
    super.didUpdateWidget(old);
    if (old.plan['id'] != widget.plan['id']) {
      p = widget.plan;
      margen.text = '${p['margen']}';
    }
  }

  Future<void> _recalcular() async {
    final v = double.tryParse(margen.text.replaceAll(',', '.'));
    if (v == null || v <= 0) return;
    setState(() => recalculando = true);
    final r = await widget.s.post('/plan/margen', {'id': p['id'], 'margen': v});
    setState(() {
      recalculando = false;
      if (r['ok'] == true) p = Map<String, dynamic>.from(r['plan'] as Map);
    });
  }

  Future<void> _fuego() async {
    setState(() => enviando = true);
    final r = await widget.s.post('/plan/fuego', {'id': p['id']});
    if (!mounted) return;
    setState(() => enviando = false);
    if (r['ok'] == true) {
      widget.s.abrir(Hoja('resultado', {'id': r['resultado']}));
    } else {
      widget.s.aviso('FUEGO', (r['motivo'] ?? 'No se pudo enviar.') as String);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final largo = p['largo'] == true;
    final ok = p['ok'] == true;
    final c = largo ? C.verdeTxt : C.rojo;
    final avisos = (p['avisos'] as List?) ?? [];
    final errores = (p['errores'] as List?) ?? [];
    final panel = (p['panel'] as List?) ?? [];
    return MarcoHoja(
      s: s,
      titulo: 'Confirmar entrada',
      insignia: true,
      pie: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final a in avisos) _linea(Icons.warning_amber_rounded, a as String, C.ambar),
        for (final a in errores) _linea(Icons.cancel, a as String, C.rojo),
        if (avisos.isNotEmpty || errores.isNotEmpty) const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Boton('Cancelar', onTap: () => s.abrir(null), alto: 50, size: 13)),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: Boton(s.real ? 'FUEGO · REAL' : 'FUEGO · PRUEBA',
                onTap: ok && !enviando ? _fuego : null,
                cargando: enviando,
                color: C.verde,
                colorTexto: Colors.white,
                alto: 50,
                size: 15.5,
                brillo: true,
                icono: Icons.my_location_rounded),
          ),
        ]),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tarjeta(
          borde: c.withValues(alpha: 0.6),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [c.withValues(alpha: 0.35), c.withValues(alpha: 0.05)]),
                border: Border.all(color: c.withValues(alpha: 0.8), width: 1.3),
              ),
              child: Icon(largo ? Icons.north_east_rounded : Icons.south_east_rounded, color: c, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${p['sim']}', style: tit(17, espaciado: 1))),
                const SizedBox(height: 6),
                Wrap(spacing: 5, runSpacing: 4, children: [
                  Chip2(largo ? 'LONG' : 'SHORT', c),
                  Chip2('${p['apal']}x', C.ambar),
                  if ('${p['tf'] ?? ''}'.isNotEmpty || p['pts'] != null) Chip2('${p['tf'] ?? ''}${p['pts'] != null ? ' · ${p['pts']}/3' : ''}', C.azul),
                ]),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('EN BITUNIX', style: tit(7.5, color: C.tenue)),
              const SizedBox(height: 4),
              Text('${p['ultimo']}', style: num_(16, color: c, peso: FontWeight.w800)),
            ]),
          ]),
        ),
        // en el telefono va el grafico de velas; si el motor de la PC es viejo (sin niveles) sigue la tabla
        if (esMovil && p['niveles'] is Map) ...[const SizedBox(height: 10), GraficoEntrada(s, p, key: ValueKey('g${p['id']}'))]
        else if (panel.isNotEmpty) ...[const SizedBox(height: 10), PanelIndicador(panel)],
        titulo('Entradas'),
        for (final f0 in (p['filas'] as List)) _filaEntrada(f0 as Map, c),
        titulo('Plan'),
        Tarjeta(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final (i, r0) in (p['resumen'] as List).indexed) ...[
              _filaResumen(r0 as Map, i == (p['resumen'] as List).length - 1),
              if (i == 0) FilaDato('Margen a usar (\$)', '', extra: _margen()),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _margen() => Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        recalculando
            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.azul))
            : Enlace('recalcular', size: 11.5, onTap: _recalcular),
        const SizedBox(width: 10),
        Campo(margen, ancho: 92, alDerecha: true, onSubmitted: (_) => _recalcular()),
      ]);

  Widget _filaResumen(Map r, bool ultima) =>
      FilaDato(r['etiqueta'] as String, r['valor'] as String, colorValor: tono(r['tono'] as String?), nota: r['nota'] as String?, ultima: ultima);

  Widget _linea(IconData i, String t, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 15, color: c),
          const SizedBox(width: 6),
          Expanded(child: Text(t, style: st(11.5, color: c))),
        ]),
      );

  /// Una entrada del plan: numero, tipo, precio, margen y cantidad.
  Widget _filaEntrada(Map f, Color c) {
    final mer = f['tipo'] == 'MERCADO';
    final tono = mer ? c : C.azul;
    Widget dato(String t, String v, int flex, {Color color = C.texto}) => Expanded(
          flex: flex,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(t, style: tit(6.8, color: C.tenue, espaciado: 0.8)),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: Text(v, style: num_(12.5, color: color))),
          ]),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: C.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: tono.withValues(alpha: 0.4))),
      child: Row(children: [
        Text('E${f['n']} ${mer ? '✓' : '○'}', style: tit(11, color: tono, espaciado: 0.5)),
        const SizedBox(width: 8),
        Expanded(flex: 5, child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: Chip2(mer ? 'MERCADO' : 'LÍMITE', tono, size: 9.5)))),
        const SizedBox(width: 6),
        dato('PRECIO', '${f['precio']}', 6),
        const SizedBox(width: 6),
        dato('MARGEN', '${f['margen']}', 4, color: C.suave),
        const SizedBox(width: 6),
        dato('CANTIDAD', '${f['cantidad']}', 4, color: C.suave),
      ]),
    );
  }
}

/// El panel del EZ SNIPER dibujado con sus mismos textos y colores (una miniatura del panel del grafico).
class PanelIndicador extends StatelessWidget {
  const PanelIndicador(this.celdas, {super.key});
  final List celdas;
  static const _peso = [2, 1, 1, 1];

  @override
  Widget build(BuildContext context) {
    final filas = <int, List<Map>>{};
    for (final c0 in celdas) {
      final c = c0 as Map;
      filas.putIfAbsent(c['r'] as int, () => []).add(c);
    }
    final orden = filas.keys.where((r) => filas[r]!.any((c) => (c['x'] as String).trim().isNotEmpty)).toList()..sort();
    // Del mismo tamaño que el panel del EZ SNIPER en TradingView (unos 340 px de ancho), centrado.
    return Center(
      child: ConstrainedBox(
        // si las letras estan agrandadas (tamaño Mediana/Pequeña), el cuadro se ensancha igual para que no se corten los textos
        constraints: BoxConstraints(maxWidth: 340 * MediaQuery.textScalerOf(context).scale(10) / 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            color: const Color(0xFF1F3827),
            padding: const EdgeInsets.all(1),
            child: Column(children: [
              for (final r in orden) Padding(padding: const EdgeInsets.only(bottom: 1), child: _fila(filas[r]!)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _fila(List<Map> cs) {
    cs.sort((a, b) => (a['c'] as int).compareTo(b['c'] as int));
    final hijos = <Widget>[];
    final cubiertas = <int>{};
    final bgFila = cs.map((c) => c['bg'] as String?).firstWhere((b) => b != null, orElse: () => null);
    for (final c in cs) {
      final col = c['c'] as int;
      if (cubiertas.contains(col) || col > 3) continue;
      final span = (c['span'] as int? ?? 1).clamp(1, 4 - col);
      for (var k = col + 1; k < col + span; k++) {
        cubiertas.add(k);
      }
      final flex = [for (var k = col; k < col + span; k++) _peso[k]].reduce((a, b) => a + b);
      final x = (c['x'] as String).replaceAll('🇸🇻', '').trim();
      final al = c['al'];
      hijos.add(Expanded(
        flex: flex,
        child: Container(
          margin: EdgeInsets.only(right: col + span < 4 ? 1 : 0),
          color: colorHex((c['bg'] as String?) ?? (x.isEmpty ? bgFila : null), const Color(0xFF060A07)),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
          alignment: al == 'left' ? Alignment.centerLeft : (al == 'right' ? Alignment.centerRight : Alignment.center),
          child: Text(x,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: st(11, color: colorHex(c['fg'] as String?, const Color(0xFFC9D1D9)), peso: x.startsWith('◆') ? FontWeight.w700 : FontWeight.w400)),
        ),
      ));
    }
    return IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos));
  }
}

// ======================= Resultado =======================
class ResultadoHoja extends StatefulWidget {
  const ResultadoHoja(this.s, this.id, {super.key});
  final SniperEstado s;
  final String id;
  @override
  State<ResultadoHoja> createState() => _ResultadoHojaState();
}

class _ResultadoHojaState extends State<ResultadoHoja> {
  Map<String, dynamic>? r;
  Timer? t;

  @override
  void initState() {
    super.initState();
    _leer();
    t = Timer.periodic(const Duration(milliseconds: 900), (_) => _leer());
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  Future<void> _leer() async {
    final x = await widget.s.motor.get('/resultado?id=${widget.id}');
    if (mounted && x != null && x['ok'] == true) setState(() => r = Map<String, dynamic>.from(x['resultado'] as Map));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final res = r;
    final vig = res?['vigilante'] as Map?;
    return MarcoHoja(
      s: s,
      titulo: 'Resultado',
      insignia: true,
      pie: Row(children: [
        Expanded(
            child: Boton('Parar vigilante',
                onTap: vig != null && vig['activo'] == true ? () => s.post('/vigia/parar', {'clave': res!['clave']}) : null, alto: 44, size: 14)),
        const SizedBox(width: 10),
        Expanded(child: Boton('Cerrar', onTap: () => s.abrir(null), color: C.azulBtn, colorTexto: Colors.white, alto: 44, size: 14, brillo: true)),
      ]),
      child: res == null
          ? const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: C.azul)))
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${res['titulo']}', style: st(14, color: tono(res['tono'] as String?), peso: FontWeight.w700)),
              const SizedBox(height: 10),
              Tarjeta(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(children: [
                  for (final p0 in (res['pasos'] as List)) _paso(p0 as Map),
                ]),
              ),
              if (vig != null) ...[
                const SizedBox(height: 10),
                Tarjeta(
                  borde: vig['activo'] == true ? C.azulBtn : C.borde,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    for (final (i, l) in (vig['lineas'] as List).indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text('$l', style: st(12.5, color: vig['activo'] == true ? (i == 0 ? C.texto : C.suave) : C.suave, peso: i == 0 ? FontWeight.w600 : FontWeight.w400)),
                      ),
                  ]),
                ),
              ],
            ]),
    );
  }

  Widget _paso(Map p) {
    final e = p['estado'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        SizedBox(
          width: 22,
          child: e == 'pend'
              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.suave))
              : Icon(e == 'ok' ? Icons.check_rounded : Icons.close_rounded, size: 18, color: e == 'ok' ? C.verdeTxt : C.rojo),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text('${p['texto']}', style: st(13))),
        Text('${p['ms']}', style: st(11, color: e == 'mal' ? C.rojo : C.tenue)),
      ]),
    );
  }
}

// ======================= Avisos y preguntas =======================
class AvisoHoja extends StatelessWidget {
  const AvisoHoja(this.s, this.d, {super.key});
  final SniperEstado s;
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) => MarcoHoja(
        s: s,
        titulo: '${d['titulo']}',
        pie: Align(alignment: Alignment.centerRight, child: Boton('Entendido', onTap: () => s.abrir(null), color: C.azulBtn, colorTexto: Colors.white, ancho: 140, brillo: true)),
        child: Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: Text('${d['texto']}', style: st(13.5, alto: 1.45))),
      );
}

class PreguntaHoja extends StatelessWidget {
  const PreguntaHoja(this.s, this.d, {super.key});
  final SniperEstado s;
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) => MarcoHoja(
        s: s,
        titulo: '${d['titulo']}',
        pie: Row(children: [
          Expanded(
              child: Boton('${d['no'] ?? 'Cancelar'}', onTap: () {
            s.abrir(null);
            final f = d['accionNo'] as Future<void> Function()?;
            if (f != null) f();
          })),
          const SizedBox(width: 10),
          Expanded(
            child: Boton('${d['si']}',
                onTap: () {
                  s.abrir(null);
                  (d['accion'] as Future<void> Function())();
                },
                color: d['peligro'] == true ? const Color(0xFFDA3633) : C.azulBtn,
                colorTexto: Colors.white,
                brillo: true),
          ),
        ]),
        child: Padding(padding: const EdgeInsets.only(top: 4, bottom: 8), child: Text('${d['texto']}', style: st(13.5, alto: 1.45))),
      );
}

/// Vigilar una posicion abierta a mano: el motor lee Bitunix, dice que va a hacer el Sniper (BE, parciales, TP1) y solo al confirmar lo activa.
class VigilarHoja extends StatefulWidget {
  const VigilarHoja(this.s, this.d, {super.key});
  final SniperEstado s;
  final Map<String, dynamic> d;
  @override
  State<VigilarHoja> createState() => _VigilarHojaState();
}

class _VigilarHojaState extends State<VigilarHoja> {
  final _sl = TextEditingController();
  final _tp = TextEditingController();
  Timer? _t;
  int _seq = 0; // cada peticion nueva invalida las anteriores
  bool _tocoSl = false, _tocoTp = false; // solo cuenta lo que escribe el usuario, no lo que pone el codigo
  bool _leyendo = true;
  bool _enviando = false;
  bool _abierta = false; // ya llego la primera respuesta
  bool _ok = false;
  String _vistoSl = '', _vistoTp = '';
  String _caso = '';
  Map _datos = const {};
  List<String> _lineas = const [], _avisos = const [];
  String _error = '';

  @override
  void initState() {
    super.initState();
    _pedir(primera: true);
  }

  @override
  void dispose() {
    _t?.cancel();
    _sl.dispose();
    _tp.dispose();
    super.dispose();
  }

  String _txt(Object? v) => v == null ? '' : (v is num && v == v.truncate() ? '${v.toInt()}' : '$v');
  List<String> _lista(Object? v) => [for (final x in (v as List? ?? const [])) '$x'];

  void _escribio(bool sl) {
    _t?.cancel();
    _seq++; // lo que venga en camino ya no corresponde a lo escrito
    setState(() {
      if (sl) {
        _tocoSl = true;
      } else {
        _tocoTp = true;
      }
    });
    _t = Timer(const Duration(milliseconds: 500), _pedir);
  }

  Future<void> _pedir({bool primera = false}) async {
    final n = ++_seq;
    final sl = _sl.text, tp = _tp.text;
    if (!primera) setState(() => _leyendo = true);
    final r = await widget.s.post('/posicion/vigilar', {
      'id': widget.d['id'],
      if (_tocoSl || sl.isNotEmpty) 'sl': sl,
      if (_tocoTp) 'tp1': tp,
    });
    if (!mounted || n != _seq) return; // cerrada o respuesta vieja
    if (r['ok'] != true && !_abierta) {
      widget.s.aviso('Vigilar', '${r['motivo'] ?? 'No pude leer la operacion.'}');
      return;
    }
    setState(() {
      _leyendo = false;
      _aplicar(r);
    });
  }

  /// Guarda lo que contesto el motor y rellena los campos que el usuario no ha tocado.
  void _aplicar(Map r) {
    if (r['ok'] != true) {
      _ok = false;
      _error = '${r['motivo'] ?? 'No pude leer la operacion.'}';
      _lineas = const [];
      _avisos = const [];
    } else {
      _abierta = true;
      _ok = true;
      _caso = '${r['caso'] ?? ''}';
      _datos = (r['datos'] as Map?) ?? const {};
      _lineas = _lista(r['lineas']);
      _avisos = _lista(r['avisos']);
      _error = '${r['error'] ?? ''}';
      if (!_tocoSl) _sl.text = _txt(_datos['sl']);
      if (!_tocoTp) _tp.text = _txt(_datos['tp1']);
    }
    _vistoSl = _sl.text;
    _vistoTp = _tp.text;
  }

  bool get _puede => _ok && !_leyendo && !_enviando && !(_t?.isActive ?? false) && _error.isEmpty && _lineas.isNotEmpty && _sl.text == _vistoSl && _tp.text == _vistoTp;

  Future<void> _vigilar() async {
    _t?.cancel();
    _seq++;
    setState(() => _enviando = true);
    final r = await widget.s.post('/posicion/vigilar', {'id': widget.d['id'], 'sl': _sl.text, 'tp1': _tp.text, 'confirmar': true, 'visto': _caso});
    // el resultado de confirmar se avisa siempre, aunque ya hayan cerrado la hoja
    if (r['ok'] != true) {
      widget.s.aviso('Vigilar', '${r['motivo'] ?? 'No pude activar la vigilancia.'}');
    } else if (r['hecho'] == true) {
      widget.s.aviso('Vigilar', '${r['mensaje'] ?? 'Listo: el Sniper vigila esta operacion.'}');
    } else if (mounted) {
      setState(() {
        _enviando = false;
        _leyendo = false;
        _aplicar(r);
      });
    }
  }

  Widget _campo(String rotulo, TextEditingController c, bool sl, {String? pista}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(rotulo, style: st(11.5, color: C.suave)),
          const SizedBox(height: 4),
          Campo(c, pista: pista, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => _escribio(sl)),
        ]),
      );

  Widget _linea(IconData i, String t, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 15, color: c),
          const SizedBox(width: 6),
          Expanded(child: Text(t, style: st(12, color: c, alto: 1.35))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final dt = _datos;
    final cab = dt.isEmpty
        ? '${widget.d['sim'] ?? ''}'
        : '${dt['sim'] ?? widget.d['sim']} · ${dt['largo'] == true ? 'LONG' : 'SHORT'} ${_txt(dt['apal'])}x · ${_txt(dt['qty'])} a ${_txt(dt['avg'])} · precio ${_txt(dt['precio'])}';
    final tp2 = _txt(dt['tp2']);
    return MarcoHoja(
      s: s,
      titulo: 'Vigilar operacion',
      pie: Row(children: [
        Expanded(child: Boton('Cancelar', onTap: () => s.abrir(null))),
        const SizedBox(width: 10),
        Expanded(
          child: Boton('Vigilar', onTap: _puede ? _vigilar : null, cargando: _enviando, color: C.azulBtn, colorTexto: Colors.white, brillo: true),
        ),
      ]),
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tarjeta(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cab, style: st(13, peso: FontWeight.w700)),
              if (tp2.isNotEmpty) ...[const SizedBox(height: 4), Text('TP en Bitunix: $tp2', style: st(11.5, color: C.suave))],
              const SizedBox(height: 8),
              Text('El Sniper cuida esta operacion igual que las suyas: BE, parciales y TP1.', style: st(12, color: C.suave, alto: 1.35)),
            ]),
          ),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _campo('Stop loss', _sl, true),
            const SizedBox(width: 10),
            _campo('TP1 (opcional)', _tp, false, pista: 'sin TP1'),
          ]),
          titulo('Que va a hacer'),
          if (_leyendo)
            Row(children: [
              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: C.azul)),
              const SizedBox(width: 8),
              Text('Leyendo Bitunix...', style: st(12, color: C.suave)),
            ])
          else ...[
            for (final a in _avisos) _linea(Icons.warning_amber_rounded, a, C.ambar),
            if (_error.isNotEmpty) _linea(Icons.cancel, _error, C.rojo),
            for (final l in _lineas) _linea(Icons.check_rounded, l, C.texto),
          ],
        ]),
      ),
    );
  }
}

/// Señal nueva del escaner: moneda, lado, temporalidad y puntos, con Apuntar y Ver en grafico.
class SenalHoja extends StatelessWidget {
  const SenalHoja(this.s, this.d, {super.key});
  final SniperEstado s;
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final largo = d['lado'] == 'LONG';
    final c = largo ? C.verdeTxt : C.rojo;
    final sim = '${d['sim']}', tf = '${d['tf']}';
    return MarcoHoja(
      s: s,
      titulo: d['sube'] == true ? 'La señal subio a 3/3' : 'Nueva señal del EZ SNIPER',
      pie: Row(children: [
        Expanded(
          child: Boton('Ver en grafico', onTap: () async {
            final r = await s.post('/escaner/ver', {'sim': sim, 'tf': tf});
            if (r['ok'] != true) s.aviso('Ver en grafico', '${r['motivo'] ?? ''}');
          }),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Boton(s.apuntando ? 'Calculando...' : 'Apuntar',
              onTap: () => s.apuntarSenal(sim, tf), cargando: s.apuntando, color: C.verde, colorTexto: Colors.white, brillo: true, peso: FontWeight.w800),
        ),
      ]),
      child: Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Tarjeta(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          // Logo de fondo (marca de agua) sin el cuadrado negro (PNG transparente), centrado y tenue para que el texto se lea igual.
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(children: [
              Positioned.fill(
                top: 0,
                bottom: 0,
                child: Center(child: Opacity(opacity: 0.24, child: Image.asset('assets/sniper_logo_marca.png', fit: BoxFit.contain))),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(sim.replaceAll('USDT', ''), style: st(22, peso: FontWeight.w800)),
              const SizedBox(width: 10),
              Chip2(largo ? 'LONG' : 'SHORT', c, size: 12),
              const SizedBox(width: 6),
              Chip2(tf, C.azul, size: 12),
              const Spacer(),
              Text('${d['pts']}/3', style: st(22, color: c, peso: FontWeight.w800)),
            ]),
            const SizedBox(height: 8),
            Text('Precio de la linea: ${d['precio'] ?? '—'}', style: st(12.5, color: C.suave)),
            const SizedBox(height: 4),
            Text('Confirmada en el panel del EZ SNIPER en $tf. Apuntar abre Confirmar entrada con el plan de esa temporalidad; '
                'Ver en grafico pone $tf de ${sim.replaceAll('USDT', '')} en su TradingView.',
                style: st(11.5, color: C.suave, alto: 1.4)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class TvHoja extends StatelessWidget {
  const TvHoja(this.s, {super.key});
  final SniperEstado s;

  @override
  Widget build(BuildContext context) => MarcoHoja(
        s: s,
        titulo: 'Conectar TradingView',
        pie: Row(children: [
          Expanded(child: Boton('Ahora no', onTap: () => s.abrir(null))),
          const SizedBox(width: 10),
          Expanded(
              child: Boton('Reiniciar TradingView', onTap: () {
            s.post('/tv', {'accion': 'reiniciar'});
            s.abrir(null);
          }, color: C.azulBtn, colorTexto: Colors.white, brillo: true)),
        ]),
        child: Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
              'TradingView esta abierto pero no conectado al Sniper.\n\nPara conectarlo hay que cerrarlo y abrirlo de nuevo (sus graficos se guardan solos). '
              '¿Lo hago ahora?\n\nEn Ajustes > Lectura puede hacer que lo haga sin preguntar.',
              style: st(13.5, alto: 1.45)),
        ),
      );
}

// ======================= Entrada manual =======================
class ManualHoja extends StatefulWidget {
  const ManualHoja(this.s, {super.key});
  final SniperEstado s;
  @override
  State<ManualHoja> createState() => _ManualHojaState();
}

class _ManualHojaState extends State<ManualHoja> {
  final sim = TextEditingController(text: 'BTCUSDT');
  final apal = TextEditingController(text: '10');
  final px = List.generate(3, (_) => TextEditingController());
  final mg = List.generate(3, (_) => TextEditingController());
  final sl = TextEditingController();
  final tp = TextEditingController();
  bool largo = true;
  bool enviando = false;

  Future<void> _seguir() async {
    setState(() => enviando = true);
    final r = await widget.s.post('/manual', {
      'sim': sim.text,
      'largo': largo,
      'apal': apal.text,
      'ents': [for (var i = 0; i < 3; i++) [px[i].text.isEmpty ? null : px[i].text, mg[i].text.isEmpty ? '0' : mg[i].text]],
      'sl': sl.text,
      'tp': tp.text.isEmpty ? null : tp.text,
    });
    if (!mounted) return;
    setState(() => enviando = false);
    if (r['ok'] == true) {
      widget.s.abrir(Hoja('confirmar', Map<String, dynamic>.from(r['plan'] as Map)));
    } else {
      widget.s.aviso('Entrada manual', (r['motivo'] ?? '') as String);
    }
  }

  Widget _c(String t, TextEditingController c, {double ancho = 130}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: st(11, color: C.suave)),
        const SizedBox(height: 4),
        Campo(c, ancho: ancho),
      ]);

  @override
  Widget build(BuildContext context) => MarcoHoja(
        s: widget.s,
        titulo: 'Entrada manual',
        pie: Boton('Revisar entrada', onTap: enviando ? null : _seguir, cargando: enviando, color: C.verde, colorTexto: Colors.white, alto: 44, brillo: true),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Para cuando no hay señal en pantalla. Escriba los niveles y revise antes de disparar.', style: st(12, color: C.suave)),
          const SizedBox(height: 12),
          Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
            _c('Moneda', sim, ancho: 150),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Lado', style: st(11, color: C.suave)),
              const SizedBox(height: 4),
              Row(children: [
                Boton('LONG', onTap: () => setState(() => largo = true), color: largo ? C.verde : C.tarjeta2, colorTexto: Colors.white, alto: 34, ancho: 78, relleno: 5),
                const SizedBox(width: 6),
                Boton('SHORT', onTap: () => setState(() => largo = false), color: !largo ? const Color(0xFFDA3633) : C.tarjeta2, colorTexto: Colors.white, alto: 34, ancho: 78, relleno: 5),
              ]),
            ]),
            _c('Apalanc. x', apal, ancho: 80),
          ]),
          const SizedBox(height: 12),
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                _c('E${i + 1} precio', px[i], ancho: 160),
                const SizedBox(width: 12),
                _c('E${i + 1} margen \$', mg[i], ancho: 110),
              ]),
            ),
          Row(children: [_c('Stop loss', sl, ancho: 160), const SizedBox(width: 12), _c('TP (opcional)', tp, ancho: 110)]),
        ]),
      );
}

// ======================= Ajustes =======================
class AjustesHoja extends StatefulWidget {
  const AjustesHoja(this.s, {super.key});
  final SniperEstado s;
  @override
  State<AjustesHoja> createState() => _AjustesHojaState();
}

class _AjustesHojaState extends State<AjustesHoja> {
  late Map<String, dynamic> aj = Map<String, dynamic>.from((widget.s.e?['ajustes'] as Map?) ?? {});
  late final be = TextEditingController(text: '${aj['be_r'] ?? 1}');
  late final parcial = TextEditingController(text: '${aj['parcial_pct'] ?? 25}');
  late final tp1p = TextEditingController(text: '${aj['tp1_parcial_pct'] ?? 25}');
  late final tp1f = TextEditingController(text: '${((aj['tp1_sl_frac'] ?? 0.5) * 100).round()}');
  late final a1 = TextEditingController(text: '${aj['aviso_capital_veces'] ?? 3}');
  late final a2 = TextEditingController(text: '${aj['aviso_riesgo_pct'] ?? 25}');
  late final a3 = TextEditingController(text: '${aj['aviso_precio_pct'] ?? 3}');
  late final atajo = TextEditingController(text: '${aj['atajo'] ?? 'F8'}');
  final key = TextEditingController();
  final sec = TextEditingController();
  String? msgClaves;
  bool okClaves = true;
  String? msgGuardar;
  bool okGuardar = true;
  String? msgModo; // aviso junto al interruptor del modo REAL (antes quedaba escondido abajo, junto a Guardar)

  SniperEstado get s => widget.s;

  Future<void> _claves(String accion) async {
    setState(() => msgClaves = 'Un momento...');
    final r = await s.post('/claves', {'accion': accion, 'key': key.text, 'secret': sec.text});
    setState(() {
      okClaves = r['ok'] == true;
      msgClaves = (r['mensaje'] ?? r['motivo'] ?? '') as String;
      if (okClaves && accion == 'guardar') {
        key.clear();
        sec.clear();
      }
    });
  }

  Future<void> _guardar() async {
    final r = await s.post('/ajustes', {
      // los del escaner se guardan al momento; aqui no se mandan para no deshacerlos con la copia vieja
      for (final k in aj.keys) if (!k.startsWith('escaner') && !k.startsWith('auto')) k: aj[k],
      'be_r': be.text,
      'parcial_pct': parcial.text,
      'tp1_parcial_pct': tp1p.text,
      'tp1_sl_frac': (double.tryParse(tp1f.text.replaceAll(',', '.')) ?? 50) / 100,
      'aviso_capital_veces': a1.text,
      'aviso_riesgo_pct': a2.text,
      'aviso_precio_pct': a3.text,
      'atajo': atajo.text,
    });
    setState(() {
      okGuardar = r['ok'] == true;
      msgGuardar = okGuardar ? 'Ajustes guardados.' : (r['motivo'] ?? '') as String;
    });
  }

  Future<void> _real(bool v) async {
    setState(() => msgModo = null);
    if (v) {
      if (aj['ack_solo_trading'] != true) {
        setState(() => msgModo = 'Primero marque que su clave de API tiene SOLO permiso de trading (sin retiros) y pulse Guardar ajustes.');
        return;
      }
      // El motor exige la casilla ya GUARDADA (no basta con verla encendida en pantalla).
      if (((s.e?['ajustes'] as Map?)?['ack_solo_trading']) != true) {
        setState(() => msgModo = 'La casilla de solo trading todavia no esta guardada: baje, pulse Guardar ajustes y vuelva a activar el modo REAL.');
        return;
      }
      final si = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: C.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.borde)),
          title: Text('Activar modo REAL', style: st(16, peso: FontWeight.w700)),
          content: Text('Las ordenes se enviaran a Bitunix con dinero real.', style: st(13.5, color: C.suave)),
          actions: [
            Boton('Cancelar', onTap: () => Navigator.pop(c, false), ancho: 110),
            Boton('Activar REAL', onTap: () => Navigator.pop(c, true), color: const Color(0xFFDA3633), colorTexto: Colors.white, ancho: 140, brillo: true),
          ],
        ),
      );
      if (si != true) return;
    }
    final r = await s.post('/modo', {'real': v});
    if (r['ok'] != true) setState(() => msgModo = (r['motivo'] ?? 'No se pudo cambiar el modo.') as String);
  }

  Widget _fila(String t, Widget w) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(children: [Expanded(child: Text(t, style: st(13))), const SizedBox(width: 12), w]),
      );

  Widget _num(TextEditingController c) => Campo(c, ancho: 76, alDerecha: true);

  Widget _desplegable(String clave, Map<String, String> opciones) => Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(9), border: Border.all(color: C.borde)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: opciones.containsKey(aj[clave]) ? aj[clave] as String : opciones.keys.first,
            dropdownColor: C.tarjeta2,
            borderRadius: BorderRadius.circular(10),
            style: st(12.5),
            iconEnabledColor: C.suave,
            items: [for (final o in opciones.entries) DropdownMenuItem(value: o.key, child: Text(o.value))],
            onChanged: (v) => setState(() => aj[clave] = v),
          ),
        ),
      );

  /// Ajustes del escaner: se aplican al momento (no hace falta Guardar).
  Widget _escaner(Map e) {
    final x = (e['escaner'] as Map?) ?? {};
    final activo = x['activo'] == true;
    final pts = ((x['pts'] as List?) ?? [2, 3]).map((v) => (v as num).toInt()).toSet();
    final tfs = ((x['tfs'] as List?) ?? []).map((v) => '$v').toSet();
    const todas = ['1m', '3m', '5m', '15m', '1h', '4h', '8h', '1d'];
    final minR = (((e['ajustes'] as Map?)?['escaner_min_r']) as num? ?? 0).toDouble();
    return Tarjeta(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
          child: Text(
              'Revisa el EZ SNIPER de todas sus monedas permitidas en segundo plano, sin tocar su grafico, y avisa cuando nace una señal. '
              'Solo avisa: nunca dispara sin que usted pulse FUEGO.',
              style: st(12, color: C.suave, alto: 1.4)),
        ),
        _fila('Escaner encendido', Interruptor(activo, (v) => s.post('/ajustes', {'escaner': v}))),
        _fila('Decir la señal en voz alta (ej.: "Long en ADA", "Short en B T C")',
            Interruptor(((e['ajustes'] as Map?)?['voz']) != false, (v) => s.post('/ajustes', {'voz': v}))),
        _fila('Señales que avisan (puede marcar las dos)', _puntos(pts, 'escaner_pts')),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
          child: Text('Ganancia minima de esa moneda (panel ESTADISTICAS)', style: st(13)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
          child: Rejilla(hijos: [
            for (final (t, v) in const [('Apagado', 0.0), ('2 R', 2.0), ('4 R', 4.0), ('6 R', 6.0), ('8 R', 8.0), ('10 R', 10.0), ('15 R', 15.0), ('20 R', 20.0)])
              (w) => Boton(t,
                  onTap: () => s.post('/ajustes', {'escaner_min_r': v}),
                  color: minR == v ? C.azulBtn : C.tarjeta2,
                  colorTexto: Colors.white,
                  alto: 30,
                  size: 12,
                  ancho: w,
                  relleno: 4),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
          child: Text(
              minR <= 0
                  ? 'Sin filtro: avisa todas las señales.'
                  : 'Solo avisa si el EZ SNIPER de esa moneda, en esa temporalidad, lleva ${minR.toStringAsFixed(0)} R o mas '
                      '(neto, con comisiones). Las demas se anotan como descartadas.',
              style: st(11.5, color: C.suave, alto: 1.4)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
          child: Text('Temporalidades que avisan', style: st(13)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
          child: Rejilla(hijos: [
            for (final t in todas)
              (w) => Boton(t,
                  onTap: () {
                    final n = Set<String>.from(tfs);
                    n.contains(t) ? n.remove(t) : n.add(t);
                    s.post('/ajustes', {'escaner_tfs': [for (final z in todas) if (n.contains(z)) z]});
                  },
                  color: tfs.contains(t) ? C.azulBtn : C.tarjeta2,
                  colorTexto: Colors.white,
                  alto: 30,
                  size: 12,
                  ancho: w,
                  relleno: 4),
          ]),
        ),
      ]),
    );
  }

  /// Botones 2/3 y 3/3 que se pueden marcar los dos a la vez (al menos uno); se guarda al momento.
  Widget _puntos(Set<int> marcados, String clave) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final p in const [2, 3]) ...[
          const SizedBox(width: 6),
          Boton('$p/3',
              onTap: () {
                final n = Set<int>.from(marcados);
                n.contains(p) ? n.remove(p) : n.add(p);
                if (n.isEmpty) return; // siempre queda una marcada
                s.post('/ajustes', {clave: [for (final z in const [2, 3]) if (n.contains(z)) z]});
              },
              color: marcados.contains(p) ? C.azulBtn : C.tarjeta2,
              colorTexto: Colors.white,
              alto: 32,
              size: 12,
              ancho: 64),
        ],
      ]);

  /// Fila de botones de opcion (uno marcado); se guarda al momento.
  Widget _opciones(String clave, List<(String, Object)> ops, Object? actual, {double? ancho}) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (t, v) in ops) ...[
          const SizedBox(width: 6),
          Boton(t,
              onTap: () => s.post('/ajustes', {clave: v}),
              color: '$actual' == '$v' ? C.azulBtn : C.tarjeta2,
              colorTexto: Colors.white,
              alto: 30,
              size: 12,
              ancho: ancho),
        ],
      ]);

  Future<void> _encenderAuto(bool v, int monedas) async {
    if (v && monedas == 0) {
      setState(() {
        okGuardar = false;
        msgGuardar = 'Primero marque abajo las monedas que pueden entrar solas.';
      });
      return;
    }
    if (v && s.real) {
      final si = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: C.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.borde)),
          title: Text('Encender el automatico', style: st(16, peso: FontWeight.w700)),
          content: Text('Con el modo REAL, el Sniper abrira operaciones con dinero real sin preguntarle, '
              'en las $monedas moneda(s) marcadas.', style: st(13.5, color: C.suave)),
          actions: [
            Boton('Cancelar', onTap: () => Navigator.pop(c, false), ancho: 110),
            Boton('Encender', onTap: () => Navigator.pop(c, true), color: const Color(0xFFDA3633), colorTexto: Colors.white, ancho: 120, brillo: true),
          ],
        ),
      );
      if (si != true) return;
    }
    await s.post('/ajustes', {'auto': v});
  }

  /// Pausa por perdida del dia: Apagado, montos rapidos u "Otro..." para escribir el monto.
  List<Widget> _perdidaDia(Map a) {
    final tope = ((a['auto_perdida_dia'] as num?) ?? 6).toDouble();
    const rapidos = [4.0, 6.0, 10.0, 15.0];
    final propio = tope > 0 && !rapidos.contains(tope);
    String usd(double v) => '\$${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';
    return [
      Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 4), child: Text('Pausa si la cuenta pierde en el dia', style: st(13))),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
        child: Rejilla(columnas: 3, hijos: [
          for (final (t, v) in [('Apagado', 0.0), for (final r in rapidos) (usd(r), r)])
            (w) => Boton(t,
                onTap: () => s.post('/ajustes', {'auto_perdida_dia': v}),
                color: tope == v ? C.azulBtn : C.tarjeta2,
                colorTexto: Colors.white,
                alto: 30,
                size: 12,
                ancho: w,
                relleno: 4),
          (w) => Boton(propio ? '${usd(tope)}  ✎' : 'Otro…',
              onTap: () => _pedirTope(tope),
              color: propio ? C.azulBtn : C.tarjeta2,
              colorTexto: Colors.white,
              alto: 30,
              size: 12,
              ancho: w,
              relleno: 4),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
        child: Text(
            tope <= 0
                ? 'Sin pausa: el automatico sigue entrando aunque la cuenta pierda en el dia.'
                : 'Si la cuenta pierde ${usd(tope)} en el dia, el automatico no abre nada nuevo hasta mañana.',
            style: st(11.5, color: tope <= 0 ? C.rojo : C.suave, alto: 1.4)),
      ),
    ];
  }

  Future<void> _pedirTope(double actual) async {
    final ctl = TextEditingController(text: actual > 0 ? actual.toStringAsFixed(actual == actual.roundToDouble() ? 0 : 2) : '');
    final v = await showDialog<double>(
      context: context,
      builder: (c) {
        void aceptar() {
          final x = double.tryParse(ctl.text.trim().replaceAll('\$', '').replaceAll(',', '.'));
          if (x != null && x >= 0) Navigator.pop(c, x);
        }

        return AlertDialog(
          backgroundColor: C.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.borde)),
          title: Text('Pausa si la cuenta pierde en el dia', style: st(16, peso: FontWeight.w700)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Monto en dolares (0 = sin pausa):', style: st(13, color: C.suave)),
            const SizedBox(height: 10),
            TextField(
              controller: ctl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: st(15),
              cursorColor: Colors.white,
              decoration: InputDecoration(
                prefixText: '\$ ',
                prefixStyle: st(15, color: C.suave),
                filled: true,
                fillColor: C.tarjeta2,
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
              ),
              onSubmitted: (_) => aceptar(),
            ),
          ]),
          actions: [
            Boton('Cancelar', onTap: () => Navigator.pop(c), ancho: 110),
            Boton('Guardar', onTap: aceptar, color: C.azulBtn, colorTexto: Colors.white, ancho: 110),
          ],
        );
      },
    );
    ctl.dispose();
    if (v != null) await s.post('/ajustes', {'auto_perdida_dia': v});
  }

  /// Automatico: entra solo en las monedas marcadas cuando el escaner confirma una señal. Se aplica al momento.
  Widget _automatico(Map e) {
    final a = (e['ajustes'] as Map?) ?? {};
    final x = (e['auto'] as Map?) ?? {};
    final activo = x['activo'] == true;
    final marcadas = ((a['auto_monedas'] as List?) ?? []).map((v) => '$v').toSet();
    final todas = ((e['permitidas'] as List?) ?? []).map((v) => '$v').toList();
    final tfs = ((a['auto_tfs'] as List?) ?? []).map((v) => '$v').toSet();
    const tfsTodas = ['1m', '3m', '5m', '15m', '1h', '4h', '8h', '1d'];
    void monedas(Set<String> n) => s.post('/ajustes', {'auto_monedas': [for (final m in todas) if (n.contains(m)) m]});
    return Tarjeta(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
          child: Text(
              'Cuando el escaner confirma una señal nueva en una moneda marcada, el Sniper arma el plan del indicador y pulsa FUEGO solo. '
              'El vigilante maneja el BE como siempre. Solo entra en señales que nacen despues de encenderlo. '
              '${s.real ? 'Modo REAL: entra con dinero real.' : 'Modo PRUEBA: solo simula (no envia nada).'}',
              style: st(12, color: C.suave, alto: 1.4)),
        ),
        _fila('Automatico encendido', Interruptor(activo, (v) => _encenderAuto(v, marcadas.length))),
        if ((x['parado'] ?? '') != '')
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Text('En pausa desde las ${x['parado']}: llego al tope de perdida del dia. Vuelve mañana.', style: st(12, color: C.rojo)),
          ),
        _fila('Señales que entran solas (puede marcar las dos)',
            _puntos(((a['auto_pts'] as List?) ?? [3]).map((v) => (v as num).toInt()).toSet(), 'auto_pts')),
        _fila('Operaciones automaticas a la vez', _opciones('auto_max_abiertas', const [('1', 1), ('2', 2), ('3', 3), ('5', 5)], a['auto_max_abiertas'])),
        ..._perdidaDia(a),
        _fila('Acierto minimo de esa moneda (panel WIN)',
            _opciones('auto_win_min', const [('Apagado', 0), ('50 %', 50), ('60 %', 60), ('70 %', 70)], a['auto_win_min'])),
        _fila('...con al menos estas operaciones de historial', _opciones('auto_win_n', const [('3', 3), ('5', 5), ('10', 10)], a['auto_win_n'])),
        _fila('No entrar si el precio se alejo de E1 mas de',
            _opciones('auto_dist_pct', const [('0,5 %', 0.5), ('1 %', 1.0), ('2 %', 2.0)], a['auto_dist_pct'])),
        Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 4), child: Text('Temporalidades que entran solas', style: st(13))),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
          child: Rejilla(hijos: [
            for (final t in tfsTodas)
              (w) => Boton(t,
                  onTap: () {
                    final n = Set<String>.from(tfs);
                    n.contains(t) ? n.remove(t) : n.add(t);
                    s.post('/ajustes', {'auto_tfs': [for (final z in tfsTodas) if (n.contains(z)) z]});
                  },
                  color: tfs.contains(t) ? C.azulBtn : C.tarjeta2,
                  colorTexto: Colors.white,
                  alto: 30,
                  size: 12,
                  ancho: w,
                  relleno: 4),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
          child: Row(children: [
            Expanded(child: Text('Monedas que entran solas (${marcadas.length} de ${todas.length})', style: st(13))),
            Enlace('ninguna', size: 11.5, onTap: () => monedas({})),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
          child: Rejilla(columnas: 4, hijos: [
            for (final m in todas)
              (w) => Boton(m.replaceAll('USDT', ''),
                  onTap: () {
                    final n = Set<String>.from(marcadas);
                    n.contains(m) ? n.remove(m) : n.add(m);
                    monedas(n);
                  },
                  color: marcadas.contains(m) ? C.verde : C.tarjeta2,
                  colorTexto: Colors.white,
                  alto: 28,
                  size: 11.5,
                  ancho: w,
                  relleno: 3),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = s.e ?? {};
    final vig = (e['vigias'] as List?) ?? [];
    final clav = e['claves'];
    return MarcoHoja(
      s: s,
      titulo: 'Ajustes',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        titulo('Operaciones vigiladas (BE y parcial)'),
        Tarjeta(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: vig.isEmpty
              ? Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Ninguna operacion vigilada ahora.', style: st(12.5, color: C.suave)))
              : Column(children: [
                  for (final v0 in vig)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text('${(v0 as Map)['sim']}', style: st(14.5, peso: FontWeight.w800)),
                          const SizedBox(width: 8),
                          Chip2(v0['largo'] == true ? 'LONG' : 'SHORT', v0['largo'] == true ? C.verdeTxt : C.rojo),
                          const Spacer(),
                          Text('● vigilando', style: st(12, color: C.verdeTxt)),
                          const SizedBox(width: 10),
                          Boton('Parar', onTap: () => s.post('/vigia/parar', {'clave': v0['clave']}), alto: 28, size: 12),
                        ]),
                        const SizedBox(height: 4),
                        Text('${v0['info']}', style: st(11.5, color: C.suave)),
                      ]),
                    ),
                ]),
        ),
        titulo('Modo'),
        Tarjeta(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
              child: Text(s.real ? 'MODO REAL — las ordenes se envian a Bitunix' : 'MODO PRUEBA — no se envia nada a Bitunix',
                  style: st(13.5, color: s.real ? C.rojo : C.azul, peso: FontWeight.w700)),
            ),
            _fila('Mi clave de API tiene SOLO permiso de trading (sin retiros)',
                Interruptor(aj['ack_solo_trading'] == true, (v) => setState(() => aj['ack_solo_trading'] = v))),
            _fila('Modo REAL (envia ordenes de verdad a Bitunix)', Interruptor(s.real, _real)),
            if (msgModo != null)
              Padding(padding: const EdgeInsets.fromLTRB(14, 0, 14, 8), child: Text(msgModo!, style: st(12, color: C.rojo))),
          ]),
        ),
        if (!esMovil) titulo('Claves de API de Bitunix'),
        if (!esMovil) Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
                clav == 'cifradas'
                    ? 'Claves guardadas y cifradas en este equipo (solo este usuario las puede leer).'
                    : clav == 'archivo'
                        ? 'Claves guardadas en un archivo privado de este equipo (solo tu usuario lo lee), pero SIN cifrar. Para cifrarlas instala libsecret-tools y vuelve a guardarlas.'
                    : clav == 'config'
                        ? 'Las claves estan en config.json en texto plano. Cifrelas con el boton de abajo.'
                        : 'No hay claves guardadas.',
                style: st(12, color: C.suave)),
            const SizedBox(height: 10),
            Row(children: [SizedBox(width: 86, child: Text('API Key', style: st(12.5, color: C.suave))), Expanded(child: Campo(key))]),
            const SizedBox(height: 8),
            Row(children: [SizedBox(width: 86, child: Text('Secret Key', style: st(12.5, color: C.suave))), Expanded(child: Campo(sec, oculto: true))]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Boton('Guardar claves', onTap: () => _claves('guardar'), color: C.azulBtn, colorTexto: Colors.white, brillo: true),
              Boton('Probar conexion', onTap: () => _claves('probar')),
              Boton('Borrar', onTap: () => _claves('borrar')),
              if (clav == 'config') Boton('Cifrar las de config.json', onTap: () => _claves('cifrar_config')),
            ]),
            if (msgClaves != null) ...[const SizedBox(height: 8), Text(msgClaves!, style: st(12, color: okClaves ? C.verdeTxt : C.rojo))],
          ]),
        ),
        titulo('Automatico'),
        _automatico(e),
        if (msgGuardar != null && (e['auto'] as Map?)?['activo'] != true && !okGuardar)
          Padding(padding: const EdgeInsets.only(top: 6, left: 4), child: Text(msgGuardar!, style: st(12, color: C.rojo))),
        titulo('Escaner de señales'),
        _escaner(e),
        if (!esMovil) titulo('Telefono (app Android)'),
        if (!esMovil) TelefonoPC(s),
        if (!esMovil) titulo('Pantalla'),
        if (!esMovil) Tarjeta(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(children: [Row(children: [
            Expanded(child: Text('Tamaño del Sniper (para que ocupe menos grafico)', style: st(13))),
            for (final (nombre, k) in const [('Grande', 1.0), ('Mediana', 0.85), ('Pequeña', 0.72)]) ...[
              const SizedBox(width: 6),
              Boton(nombre,
                  onTap: () => s.ponerEscala(k),
                  color: (s.escala - k).abs() < 0.01 ? C.azulBtn : C.tarjeta2,
                  colorTexto: Colors.white,
                  alto: 32,
                  size: 12,
                  ancho: 84),
            ],
          ]), const SizedBox(height: 10), Row(children: [
            Expanded(child: Text('Radar siempre girando (usa mas procesador). Apagado: gira solo cuando el grafico abierto espera una señal', style: st(13))),
            const SizedBox(width: 12),
            Interruptor(s.radarFijo, s.ponerRadarFijo),
          ])]),
        ),
        titulo('Lectura'),
        Tarjeta(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!esMovil) _fila('Atajo de teclado para Apuntar (F1 a F12, desde cualquier programa)', Campo(atajo, ancho: 76, alDerecha: true)),
            _fila('Si TradingView esta abierto sin conexion, reiniciarlo sin preguntar',
                Interruptor(aj['tv_sin_preguntar'] == true, (v) => setState(() => aj['tv_sin_preguntar'] = v))),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                Boton('Entrada manual...', onTap: () => s.abrir(Hoja('manual')), alto: 32, size: 12),
                Boton('Conectar TradingView', onTap: () => s.post('/tv', {'accion': 'conectar'}), alto: 32, size: 12),
                Boton('Actualizar saldo', onTap: () => s.post('/refrescar'), alto: 32, size: 12),
              ]),
            ),
          ]),
        ),
        titulo('Gestion de la posicion'),
        Tarjeta(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            _fila('Break-even a (R:R, 1 = 1:1 desde el precio medio real)', _num(be)),
            _fila('Parcial al llegar al BE (%; 0 = ninguno)', _num(parcial)),
            _fila('Cerrar los parciales con orden limite (comision barata, no a mercado)',
                Interruptor(aj['parcial_maker'] != false, (v) => setState(() => aj['parcial_maker'] = v))),
            _fila('Cancelar las entradas limite pendientes al llegar al BE',
                Interruptor(aj['cancelar_limites'] != false, (v) => setState(() => aj['cancelar_limites'] = v))),
            _fila('Take profit (TP2) como orden limite (comision barata)',
                Interruptor(aj['tp_limite'] != false, (v) => setState(() => aj['tp_limite'] = v))),
            _fila('Regla del TP1: otro parcial, SL asegurado y el resto corre al TP2',
                Interruptor(aj['tp1_regla'] != false, (v) => setState(() => aj['tp1_regla'] = v))),
            _fila('Parcial al llegar al TP1 (% de la posicion original)', _num(tp1p)),
            _fila('SL asegurado: % del camino de la entrada al TP1', _num(tp1f)),
            _fila('Poner el TP1 del cuadro como orden (se ignora con la regla del TP1)',
                Interruptor(aj['tp1_extra'] == true, (v) => setState(() => aj['tp1_extra'] = v))),
            _fila('Modo de posicion en Bitunix',
                _desplegable('modo_pos', {'auto': 'Automatico (segun su cuenta)', 'HEDGE': 'Cobertura (hedge)', 'ONE_WAY': 'Un solo sentido'})),
            _fila('Manejo de la operacion', _desplegable('manejo', {'B': 'Original: BE + parcial, sin TP', 'A': 'EZ SNIPER: TP1/TP2 en Bitunix'})),
          ]),
        ),
        titulo('Avisos «¿esta seguro?»'),
        Tarjeta(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            _fila('Capital del cuadro vs saldo (veces)', _num(a1)),
            _fila('Riesgo recalculado vs riesgo del panel (%)', _num(a2)),
            _fila('Precio de mercado vs E1 (%)', _num(a3)),
          ]),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Boton('Guardar ajustes', onTap: _guardar, color: C.azulBtn, colorTexto: Colors.white, brillo: true, alto: 40),
          const SizedBox(width: 8),
          if (!esMovil) Boton('Abrir registro', onTap: () => s.post('/registro'), alto: 40),
          const SizedBox(width: 12),
          if (msgGuardar != null) Expanded(child: Text(msgGuardar!, style: st(12, color: okGuardar ? C.verdeTxt : C.rojo))),
        ]),
        titulo('Registro'),
        Tarjeta(
          color: const Color(0xFF070C08),
          child: SizedBox(
            height: 170,
            child: ListView(reverse: true, children: [
              for (final l in s.logs.reversed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text('${l['hora']}  ${l['texto']}',
                      style: TextStyle(
                          fontFamily: 'Consolas',
                          fontSize: 11,
                          color: switch (l['nivel']) { 'ok' => C.verdeTxt, 'mal' => C.rojo, 'aviso' => C.ambar, _ => C.suave })),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('Version ${e['version'] ?? ''} · registro en ${e['registro'] ?? ''}', style: st(10.5, color: C.tenue))),
          if (esMovil)
            Enlace('Desvincular este telefono', color: C.rojo, size: 11.5, onTap: () {
              s.abrir(Hoja('pregunta', {
                'titulo': 'Desvincular este telefono',
                'texto': 'El telefono olvida la conexion con la PC. Para volver a usarlo hay que escanear otra vez el codigo QR '
                    'en el Sniper de la PC (Ajustes > Telefono). El motor de la PC sigue vigilando igual.',
                'si': 'Desvincular',
                'peligro': true,
                'accion': () async => alDesvincular?.call(),
              }));
            })
          else
          Enlace('Apagar el motor', color: C.rojo, size: 11.5, onTap: () {
            s.abrir(Hoja('pregunta', {
              'titulo': 'Apagar el motor',
              'texto': 'El motor es el que vigila las operaciones (BE y parcial). Si lo apaga, nadie las vigila hasta que vuelva a abrir el Sniper.'
                  '${(e['vigilando'] ?? 0) > 0 ? '\n\nAhora hay ${e['vigilando']} operacion(es) vigilada(s).' : ''}',
              'si': 'Apagar el motor',
              'peligro': true,
              'accion': () async {
                await s.motor.post('/apagar');
                await windowManager.close();
              },
            }));
          }),
        ]),
      ]),
    );
  }
}

/// Elige la hoja que toca mostrar (la usan la ventana de la PC y la app del telefono).
Widget hojaPara(SniperEstado s) {
  final h = s.hoja!;
  switch (h.tipo) {
    case 'confirmar':
      return ConfirmarHoja(s, h.datos, key: ValueKey('c${h.datos['id']}'));
    case 'resultado':
      return ResultadoHoja(s, '${h.datos['id']}', key: ValueKey('r${h.datos['id']}'));
    case 'ajustes':
      return AjustesHoja(s);
    case 'manual':
      return ManualHoja(s);
    case 'pregunta':
      return PreguntaHoja(s, h.datos);
    case 'vigilar':
      return VigilarHoja(s, h.datos, key: ValueKey('v${h.datos['id']}'));
    case 'tv':
      return TvHoja(s);
    case 'senal':
      return SenalHoja(s, h.datos, key: ValueKey('s${h.datos['sim']}${h.datos['tf']}${h.datos['lado']}'));
    default:
      return AvisoHoja(s, h.datos);
  }
}

/// PC, Ajustes > Telefono: permitir el control desde la app Android (por Tailscale) y el codigo QR para emparejarla.
class TelefonoPC extends StatefulWidget {
  const TelefonoPC(this.s, {super.key});
  final SniperEstado s;
  @override
  State<TelefonoPC> createState() => _TelefonoPCState();
}

class _TelefonoPCState extends State<TelefonoPC> {
  Map<String, dynamic>? m;
  Timer? _t;
  bool _verQr = false;

  @override
  void initState() {
    super.initState();
    _leer();
    _t = Timer.periodic(const Duration(seconds: 5), (_) => _leer());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _leer() async {
    final r = await widget.s.motor.get('/movil');
    if (mounted) setState(() => m = r);
  }

  Future<void> _mandar(Map<String, dynamic> d) async {
    final r = await widget.s.motor.post('/movil', d);
    if (mounted && r['ok'] == true) setState(() => m = r);
  }

  @override
  Widget build(BuildContext context) {
    final x = m;
    if (x == null || x['ok'] != true) {
      return Tarjeta(child: Text('Reinicie el motor del Sniper para activar esta opcion (version nueva).', style: st(12, color: C.suave)));
    }
    final activo = x['activo'] == true;
    final escuchando = x['escuchando'] == true;
    final error = '${x['error'] ?? ''}';
    final codigo = '${x['codigo'] ?? ''}';
    return Tarjeta(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(children: [
            Expanded(child: Text('Permitir manejar el Sniper desde mi telefono (solo por mi red privada Tailscale)', style: st(13))),
            const SizedBox(width: 12),
            Interruptor(activo, (v) => _mandar({'activo': v})),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: Text(
              !activo
                  ? 'Apagado: nadie puede entrar desde fuera de esta PC.'
                  : escuchando
                      ? 'Listo: el telefono entra por ${x['ip']}:${x['puerto']}. Las claves de Bitunix nunca salen de esta PC.'
                      : (error.isNotEmpty ? error : 'Preparando...'),
              style: st(12, color: !activo ? C.tenue : (escuchando ? C.verdeTxt : C.ambar))),
        ),
        if (activo && escuchando && codigo.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: _verQr
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(8),
                      child: QrImageView(data: codigo, size: 170, backgroundColor: Colors.white),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Abra la app Sniper en el telefono y escanee este codigo.', style: st(12.5)),
                        const SizedBox(height: 6),
                        Text('Este codigo es la llave del telefono: no lo comparta ni le tome foto.', style: st(11.5, color: C.ambar)),
                        const SizedBox(height: 10),
                        Boton('Ocultar codigo', onTap: () => setState(() => _verQr = false), alto: 32, size: 12),
                      ]),
                    ),
                  ])
                : Wrap(spacing: 8, runSpacing: 8, children: [
                    Boton('Mostrar codigo QR', onTap: () => setState(() => _verQr = true), color: C.azulBtn, colorTexto: Colors.white, alto: 32, size: 12),
                    Boton('Desvincular telefonos (llave nueva)', onTap: () => _mandar({'accion': 'nueva_clave'}), alto: 32, size: 12),
                  ]),
          ),
      ]),
    );
  }
}
