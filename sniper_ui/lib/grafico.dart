// Grafico de velas de 'Confirmar entrada' en el telefono: velas de Bitunix (las manda el motor) con las entradas, el SL y los TP.
// Tiene una vista grande (pantalla completa, con zoom) para quien ve poco. Aqui no hay nada que envie ordenes.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'estado.dart';
import 'movil.dart' show AnchoDiseno;
import 'tema.dart';

typedef Vela = ({double o, double h, double l, double c});
typedef Nivel = ({String n, double px, String tono});

/// Tamaños del dibujo: uno para el grafico dentro de la hoja y otro para la vista grande.
class _Medidas {
  const _Medidas(
      {required this.letra,
      required this.altoEtiqueta,
      required this.paso,
      required this.columna,
      required this.linea,
      required this.lineaPrecio,
      required this.mecha});
  final double letra, altoEtiqueta, paso, columna, linea, lineaPrecio, mecha;

  static const chica = _Medidas(letra: 12.5, altoEtiqueta: 22, paso: 24, columna: 122, linea: 1, lineaPrecio: 0.6, mecha: 1);
  static const grande = _Medidas(letra: 17, altoEtiqueta: 30, paso: 33, columna: 158, linea: 1.6, lineaPrecio: 2.2, mecha: 1.5);
}

const _altoChico = 270.0;
const _separacion = 6.0;
const _zoom = [70, 50, 35, 24, 16, 10]; // velas visibles en la vista grande, siempre las mas nuevas

/// Escala vertical: lo que ocupan las velas, ampliado con los niveles cercanos al precio (sin pasar de 2,5 veces el rango de las velas).
/// [fuera] va en el mismo orden que [niveles]: 1 = queda arriba de lo que se ve, -1 = abajo, 0 = se ve.
({double lo, double hi, List<int> fuera}) escalaVelas(double minimo, double maximo, double precio, List<double> niveles) {
  var lo = minimo, hi = maximo;
  var base = hi - lo;
  if (base <= 0) base = precio.abs() > 0 ? precio.abs() * 0.001 : 1;
  final cercanos = [...niveles]..sort((a, b) => (a - precio).abs().compareTo((b - precio).abs()));
  for (final px in cercanos) {
    final nlo = math.min(lo, px), nhi = math.max(hi, px);
    if (nhi - nlo <= base * 2.5) {
      lo = nlo;
      hi = nhi;
    }
  }
  if (hi - lo <= 0) {
    lo -= base / 2;
    hi += base / 2;
  }
  final margen = (hi - lo) * 0.06;
  lo -= margen;
  hi += margen;
  return (lo: lo, hi: hi, fuera: [for (final px in niveles) px > hi ? 1 : (px < lo ? -1 : 0)]);
}

/// Separa las etiquetas para que no se monten: recibe la altura deseada del centro de cada una y devuelve la definitiva
/// (en el mismo orden), al menos a [paso] una de otra y dentro de 0..[alto].
List<double> separarEtiquetas(List<double> deseadas, double alto, double paso, double altoEtiqueta) {
  final medio = altoEtiqueta / 2;
  final orden = List<int>.generate(deseadas.length, (i) => i)
    ..sort((a, b) {
      final r = deseadas[a].compareTo(deseadas[b]);
      return r != 0 ? r : a.compareTo(b);
    });
  final y = List<double>.of(deseadas);
  var tope = medio;
  for (final i in orden) {
    y[i] = math.max(y[i], tope);
    tope = y[i] + paso;
  }
  tope = alto - medio;
  for (final i in orden.reversed) {
    y[i] = math.min(y[i], tope);
    tope = y[i] - paso;
  }
  return [for (final v in y) v.clamp(medio, math.max(medio, alto - medio)).toDouble()];
}

/// Precio en formato español, igual que el motor: miles con punto y decimales con coma.
String _miles(double x, int dec) {
  final partes = x.abs().toStringAsFixed(dec.clamp(0, 12)).split('.');
  final entero = partes[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '${x < 0 ? '-' : ''}$entero${partes.length > 1 ? ',${partes[1]}' : ''}';
}

/// Velas y temporalidad elegida. Lo crea el grafico chico y lo comparte con la vista grande: hay un solo reloj pidiendo.
class _Velas extends ChangeNotifier {
  _Velas(this.s, this.plan) {
    tf = '${plan['tf'] ?? ''}'.toLowerCase();
    if (tf == '30m') tfs.insert(tfs.indexOf('1h'), '30m');
    if (!tfs.contains(tf)) tf = '15m';
    _pedir();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      final vida = WidgetsBinding.instance.lifecycleState;
      if (_enVuelo == _pedido || (vida != null && vida != AppLifecycleState.resumed)) return;
      _pedir();
    });
  }

  final SniperEstado s;
  Map<String, dynamic> plan;
  final List<String> tfs = ['1m', '3m', '5m', '15m', '1h', '2h', '4h', '8h', '1d'];
  late String tf;
  List<Vela>? velas;
  String? error;
  bool cerrado = false; // el grafico chico ya no existe: la vista grande se cierra
  Timer? _reloj;
  int _pedido = 0; // sube al cambiar de temporalidad: las respuestas de antes se descartan
  int _enVuelo = -1; // pedido que se esta esperando

  int get dec => ((plan['niveles'] as Map)['dec'] as num?)?.toInt() ?? 4;

  List<Nivel> get lineas => [
        for (final l in ((plan['niveles'] as Map)['lineas'] as List?) ?? [])
          (n: '${(l as Map)['n']}', px: (l['px'] as num).toDouble(), tono: '${l['tono']}'),
      ];

  /// Donde esta el precio dentro de TODAS las velas cargadas (no cambia con el zoom).
  String get lugar {
    final v = velas;
    if (v == null) return '';
    final minimo = v.map((x) => x.l).reduce(math.min);
    final maximo = v.map((x) => x.h).reduce(math.max);
    if (maximo <= minimo) return 'PRECIO AL MEDIO';
    final pos = ((v.last.c - minimo) / (maximo - minimo) * 100).clamp(0, 100).round();
    return 'PRECIO ${pos >= 67 ? 'ARRIBA' : (pos <= 33 ? 'ABAJO' : 'AL MEDIO')} · $pos %';
  }

  String get precio => velas == null ? '' : _miles(velas!.last.c, dec);

  Future<void> _pedir() async {
    final n = _pedido;
    _enVuelo = n;
    List<Vela>? nuevas;
    String? motivo;
    try {
      final r = await s.motor.get('/velas?sim=${Uri.encodeQueryComponent('${plan['sim']}')}&tf=$tf');
      if (r == null) {
        motivo = 'El motor del Sniper no responde.';
      } else if (r['ok'] != true) {
        motivo = '${r['motivo'] ?? 'Sin datos.'}';
      } else {
        nuevas = [
          for (final v in r['velas'] as List)
            (
              o: ((v as List)[1] as num).toDouble(),
              h: (v[2] as num).toDouble(),
              l: (v[3] as num).toDouble(),
              c: (v[4] as num).toDouble(),
            )
        ];
        if (nuevas.isEmpty) {
          nuevas = null;
          motivo = 'No llego ninguna vela.';
        }
      }
    } catch (_) {
      motivo = 'Respuesta no valida del motor.';
    }
    if (cerrado || n != _pedido) return;
    _enVuelo = -1;
    if (nuevas != null) velas = nuevas;
    error = motivo;
    notifyListeners();
  }

  void elegir(String t) {
    if (t == tf || cerrado) return;
    tf = t;
    velas = null;
    error = null;
    _pedido++;
    notifyListeners();
    _pedir();
  }

  void cerrar() {
    cerrado = true;
    _reloj?.cancel();
    scheduleMicrotask(notifyListeners); // se llama desde dispose: se avisa cuando termine
  }
}

/// El dibujo, o el aviso de carga / error en su lugar.
Widget _dibujo(_Velas d, _Medidas m, int visibles) {
  final v = d.velas;
  if (v != null) {
    return RepaintBoundary(child: ClipRect(child: CustomPaint(size: Size.infinite, painter: _PintaVelas(v, visibles, d.lineas, d.dec, v.last.c, m))));
  }
  return Center(
    child: d.error == null
        ? const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3, color: C.azul))
        : FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: 260,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('No pude cargar el grafico', textAlign: TextAlign.center, style: st(16, color: C.ambar)),
                const SizedBox(height: 8),
                Text(d.error!, maxLines: 4, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: st(13, color: C.suave)),
              ]),
            ),
          ),
  );
}

Widget _botonTf(_Velas d, String t, double alto, double letra) {
  final elegido = t == d.tf;
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => d.elegir(t),
    child: Container(
      height: alto,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        color: elegido ? C.tarjeta2 : null,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: elegido ? C.verdeTxt : Colors.transparent),
      ),
      child: FittedBox(
          fit: BoxFit.scaleDown, child: Text(t.toUpperCase(), style: tit(letra, color: elegido ? C.texto : C.suave, espaciado: 0.3))),
    ),
  );
}

class GraficoEntrada extends StatefulWidget {
  const GraficoEntrada(this.s, this.plan, {super.key});
  final SniperEstado s;
  final Map<String, dynamic> plan;
  @override
  State<GraficoEntrada> createState() => _GraficoEntradaState();
}

class _GraficoEntradaState extends State<GraficoEntrada> {
  late final _Velas d;
  bool _grande = false; // la vista grande esta abierta

  @override
  void initState() {
    super.initState();
    d = _Velas(widget.s, widget.plan);
  }

  @override
  void didUpdateWidget(covariant GraficoEntrada old) {
    super.didUpdateWidget(old);
    d.plan = widget.plan; // al recalcular el margen cambian los niveles, no la temporalidad
  }

  @override
  void dispose() {
    d.cerrar();
    super.dispose();
  }

  Future<void> _abrirGrande() async {
    if (_grande) return;
    _grande = true;
    // la temporalidad vive en [d], compartido: al cerrar (X o atras) el grafico chico ya queda en la elegida
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => _VistaGrande(d)));
    _grande = false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: d,
        builder: (context, _) => Tarjeta(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 28,
              child: Row(children: [
                Expanded(
                  child: FittedBox(
                      fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(d.lugar, style: tit(11.5, espaciado: 0.5))),
                ),
                if (d.velas != null && d.error != null) ...[const SizedBox(width: 6), Text('sin actualizar', style: st(11, color: C.ambar))],
                const SizedBox(width: 8),
                Text(d.precio, style: num_(20)),
              ]),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _abrirGrande,
              child: SizedBox(height: _altoChico, child: _dibujo(d, _Medidas.chica, _zoom.first)),
            ),
            const SizedBox(height: 6),
            Row(children: [for (final t in d.tfs) Expanded(child: _botonTf(d, t, 40, 11))]),
            const SizedBox(height: 8),
            Boton('VER EN GRANDE', onTap: _abrirGrande, alto: 48, size: 17.5, icono: Icons.zoom_in_rounded),
          ]),
        ),
      );
}

/// El grafico a pantalla completa, con zoom (botones, pellizco y doble toque).
class _VistaGrande extends StatefulWidget {
  const _VistaGrande(this.d);
  final _Velas d;
  @override
  State<_VistaGrande> createState() => _VistaGrandeState();
}

class _VistaGrandeState extends State<_VistaGrande> {
  int _nivel = 2; // posicion en _zoom: abre en 35 velas
  double _referencia = 1; // separacion de los dedos desde el ultimo cambio de nivel
  ModalRoute<Object?>? _ruta;

  @override
  void initState() {
    super.initState();
    widget.d.addListener(_alCambiar);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ruta = ModalRoute.of(context);
  }

  @override
  void dispose() {
    widget.d.removeListener(_alCambiar);
    super.dispose();
  }

  void _alCambiar() {
    if (!mounted) return;
    if (!widget.d.cerrado) {
      setState(() {});
    } else if (_ruta?.isActive ?? false) {
      Navigator.of(context).removeRoute(_ruta!); // cambio la hoja de abajo
    }
  }

  void _ponerNivel(int n) {
    final nuevo = n.clamp(0, _zoom.length - 1);
    if (nuevo == _nivel) return;
    HapticFeedback.selectionClick();
    setState(() => _nivel = nuevo);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.panel,
        body: SafeArea(
          child: AnchoDiseno(
            child: LayoutBuilder(builder: (context, k) {
              // telefono acostado o pantalla muy baja: se desplaza en vez de aplastar el grafico
              final bajo = k.maxHeight < 640;
              final col = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _cabecera(),
                ..._precio(),
                const SizedBox(height: 8),
                if (bajo) SizedBox(height: 320, child: _grafico()) else Expanded(child: _grafico()),
                const SizedBox(height: 8),
                _filaZoom(),
                const SizedBox(height: 8),
                ..._temporalidades(),
              ]);
              return Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                child: bajo ? SingleChildScrollView(child: col) : col,
              );
            }),
          ),
        ),
      );

  Widget _cabecera() {
    final largo = widget.d.plan['largo'] == true;
    return Row(children: [
      Expanded(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('${widget.d.plan['sim']}', style: tit(20, espaciado: 0.8)),
            const SizedBox(width: 10),
            Chip2(largo ? 'LONG' : 'SHORT', largo ? C.verdeTxt : C.rojo, size: 14),
          ]),
        ),
      ),
      IconButton(
        onPressed: () => Navigator.of(context).pop(),
        tooltip: 'Cerrar',
        iconSize: 32,
        color: C.texto,
        constraints: const BoxConstraints.tightFor(width: 56, height: 56),
        icon: const Icon(Icons.close_rounded),
      ),
    ]);
  }

  List<Widget> _precio() {
    final d = widget.d;
    return [
      SizedBox(height: 62, child: FittedBox(fit: BoxFit.scaleDown, child: Text(d.precio, style: num_(46, peso: FontWeight.w800)))),
      SizedBox(height: 24, child: FittedBox(fit: BoxFit.scaleDown, child: Text(d.lugar, style: tit(16, espaciado: 0.5)))),
      SizedBox(
          height: 20,
          child: d.velas != null && d.error != null ? Center(child: Text('sin actualizar', style: st(14, color: C.ambar))) : null),
    ];
  }

  Widget _grafico() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => _ponerNivel(_nivel == _zoom.length - 1 ? 0 : _nivel + 1),
        onScaleStart: (_) => _referencia = 1,
        onScaleUpdate: (g) {
          if (g.pointerCount < 2) return;
          final cambio = g.scale / _referencia;
          if (cambio >= 1.25) {
            _referencia = g.scale;
            _ponerNivel(_nivel + 1);
          } else if (cambio <= 0.8) {
            _referencia = g.scale;
            _ponerNivel(_nivel - 1);
          }
        },
        child: SizedBox.expand(child: _dibujo(widget.d, _Medidas.grande, _zoom[_nivel])),
      );

  Widget _filaZoom() {
    final cuantas = math.min(_zoom[_nivel], widget.d.velas?.length ?? _zoom[_nivel]);
    return Row(children: [
      Expanded(child: _botonZoom('−', Icons.zoom_out_rounded, _nivel > 0 ? () => _ponerNivel(_nivel - 1) : null)),
      SizedBox(
          width: 92,
          child: FittedBox(fit: BoxFit.scaleDown, child: Text('$cuantas velas', style: st(14, peso: FontWeight.w700)))),
      Expanded(child: _botonZoom('+', Icons.zoom_in_rounded, _nivel < _zoom.length - 1 ? () => _ponerNivel(_nivel + 1) : null)),
    ]);
  }

  Widget _botonZoom(String signo, IconData icono, VoidCallback? onTap) {
    final color = onTap == null ? C.tenue : C.texto;
    return Material(
      color: onTap == null ? C.tarjeta : C.tarjeta2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: onTap == null ? C.borde : C.verdeTxt)),
      child: InkWell(
        key: ValueKey('zoom$signo'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 60,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icono, size: 32, color: color),
            const SizedBox(width: 8),
            Text(signo, style: num_(30, color: color)),
          ]),
        ),
      ),
    );
  }

  List<Widget> _temporalidades() {
    final d = widget.d;
    final mitad = (d.tfs.length / 2).ceil();
    Widget fila(List<String> ts) => Row(children: [
          for (var i = 0; i < mitad; i++) Expanded(child: i < ts.length ? _botonTf(d, ts[i], 50, 15) : const SizedBox()),
        ]);
    return [fila(d.tfs.sublist(0, mitad)), const SizedBox(height: 4), fila(d.tfs.sublist(mitad))];
  }
}

class _PintaVelas extends CustomPainter {
  _PintaVelas(this.velas, this.visibles, this.lineas, this.dec, this.precio, this.m);
  final List<Vela> velas;
  final int visibles; // cuantas de las mas nuevas se dibujan
  final _Medidas m;
  final List<Nivel> lineas;
  final int dec;
  final double precio;

  @override
  void paint(Canvas canvas, Size size) {
    // en pantallas angostas la columna de etiquetas se achica en proporcion
    final columna = size.width < 360 && m.columna > _Medidas.chica.columna ? m.columna * size.width / 360 : m.columna;
    final zona = size.width - columna - _separacion;
    if (velas.isEmpty || zona <= 0) return;
    final vistas = velas.sublist(math.max(0, velas.length - visibles));
    // la escala sale solo de lo que se ve, y el precio actual siempre queda dentro
    final e = escalaVelas(math.min(precio, vistas.map((x) => x.l).reduce(math.min)), math.max(precio, vistas.map((x) => x.h).reduce(math.max)),
        precio, [for (final l in lineas) l.px]);
    double alturaDe(double px) => (e.hi - px) / (e.hi - e.lo) * size.height;

    // velas
    final ancho = zona / vistas.length;
    final cuerpo = math.max(1.5, ancho * 0.65);
    for (var i = 0; i < vistas.length; i++) {
      final v = vistas[i];
      final pintura = Paint()..color = v.c >= v.o ? C.verdeTxt : C.rojo;
      final x = ancho * (i + 0.5);
      canvas.drawRect(Rect.fromLTRB(x - m.mecha / 2, alturaDe(v.h), x + m.mecha / 2, alturaDe(v.l)), pintura);
      final arriba = alturaDe(math.max(v.o, v.c));
      canvas.drawRect(Rect.fromLTWH(x - cuerpo / 2, arriba, cuerpo, math.max(1.0, alturaDe(math.min(v.o, v.c)) - arriba)), pintura);
    }

    // niveles y precio actual, de mayor a menor precio (de arriba abajo)
    final marcas = <({String texto, double px, Color color, int fuera, bool actual})>[
      for (final (i, l) in lineas.indexed) (texto: l.n, px: l.px, color: tono(l.tono), fuera: e.fuera[i], actual: false),
      (texto: '', px: precio, color: C.texto, fuera: 0, actual: true),
    ]..sort((a, b) => b.px.compareTo(a.px));

    for (final q in marcas) {
      if (q.fuera != 0) continue;
      _punteada(canvas, alturaDe(q.px), zona, q.color.withValues(alpha: q.actual ? 0.6 : 0.7), q.actual ? m.lineaPrecio : m.linea);
    }

    final deseadas = [for (final q in marcas) q.fuera > 0 ? 0.0 : (q.fuera < 0 ? size.height : alturaDe(q.px))];
    // 1 px de aire arriba y abajo para que no se corte el borde de las etiquetas de la orilla
    final puestas = [for (final y in separarEtiquetas([for (final y in deseadas) y - 1], size.height - 2, m.paso, m.altoEtiqueta)) y + 1];
    final izquierda = zona + _separacion;
    for (final (i, q) in marcas.indexed) {
      final y = puestas[i];
      if (q.fuera == 0 && (y - deseadas[i]).abs() > 3) {
        canvas.drawLine(
            Offset(zona, deseadas[i]),
            Offset(izquierda, y),
            Paint()
              ..color = q.color.withValues(alpha: 0.7)
              ..strokeWidth = 0.8);
      }
      final caja = RRect.fromRectAndRadius(
          Rect.fromLTWH(izquierda + 1, y - m.altoEtiqueta / 2, columna - 2, m.altoEtiqueta), const Radius.circular(7));
      canvas.drawRRect(caja, Paint()..color = q.actual ? C.texto : C.tarjeta);
      if (!q.actual) {
        canvas.drawRRect(
            caja,
            Paint()
              ..color = q.color
              ..style = PaintingStyle.stroke
              ..strokeWidth = m.linea);
      }
      final flecha = q.fuera > 0 ? '↑ ' : (q.fuera < 0 ? '↓ ' : '');
      final texto = TextPainter(
        text: TextSpan(children: [
          if (!q.actual) TextSpan(text: '$flecha${q.texto} ', style: num_(m.letra, color: q.color)),
          TextSpan(text: _miles(q.px, dec), style: num_(m.letra, color: q.actual ? C.fondo : C.texto)),
        ]),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      // si no cabe en el ancho se achica
      final k = math.min(1.0, (columna - 8) / texto.width);
      canvas.save();
      canvas.translate(izquierda + columna / 2, y);
      canvas.scale(k);
      texto.paint(canvas, Offset(-texto.width / 2, -texto.height / 2));
      canvas.restore();
      texto.dispose();
    }
  }

  void _punteada(Canvas canvas, double y, double ancho, Color color, double grosor) {
    final p = Paint()
      ..color = color
      ..strokeWidth = grosor;
    for (var x = 0.0; x < ancho; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 4, ancho), y), p);
    }
  }

  @override
  bool shouldRepaint(_PintaVelas o) => !identical(o.velas, velas) || o.visibles != visibles || o.m != m || !listEquals(o.lineas, lineas) || o.precio != precio || o.dec != dec;
}
