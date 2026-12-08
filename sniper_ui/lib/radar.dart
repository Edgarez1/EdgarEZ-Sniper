// El radar con vida propia: sigue SOLO al grafico abierto en TradingView.
// Quieto sin confirmaciones; gira mientras hay alguna y se espera la señal; se apaga cuando la señal dispara.
part of 'movil_ui.dart';

/// Lo que dice el panel del EZ SNIPER del grafico abierto (llega en e['tv']['radar']).
class RadarTv {
  RadarTv(Map m)
      : sim = '${m['sim'] ?? ''}'.replaceAll('.P', '').replaceAll('USDT', ''),
        tf = '${m['tf'] ?? ''}',
        largo = m['lado'] != 'SHORT',
        senal = m['senal'] == true,
        t = m['t'] == true,
        d = m['d'] == true,
        w = m['w'] == true;
  final String sim, tf;
  final bool largo, senal, t, d, w;
  int get n => (t ? 1 : 0) + (d ? 1 : 0) + (w ? 1 : 0);
  bool get esperando => !senal && n > 0;
  String get lado => largo ? 'LONG' : 'SHORT';
  Color get color => senal ? (largo ? N.verde : N.rojo) : (n > 0 ? N.ambar : N.verde);

  static RadarTv? de(SniperEstado s) {
    final tv = s.e?['tv'] as Map?;
    final m = tv?['radar'];
    return s.conectado && tv?['estado'] == 'conectado' && m is Map ? RadarTv(m) : null;
  }
}

/// Si la mira de la ventana debe estar girando ahora.
bool _debeGirar(SniperEstado s) => s.apuntando || (s.conectado && s.radarFijo) || (RadarTv.de(s)?.esperando ?? false);

/// El fondo se pinta rojo cuando el grafico abierto va para abajo (SHORT).
bool _vaAbajo(SniperEstado s) => !(RadarTv.de(s)?.largo ?? true);

/// T, D y W sobre el aro de la mira.
void _marcasTdw(Canvas k, Offset o, double r, RadarTv g, bool letras) {
  for (final (letra, ok, grados) in [('T', g.t, 130.0), ('D', g.d, 90.0), ('W', g.w, 50.0)]) {
    final a = grados * math.pi / 180;
    final p = o + Offset(math.cos(a), math.sin(a)) * (r * 0.78);
    final radio = r * (letras ? 0.14 : 0.12);
    k.drawCircle(p, radio, Paint()..color = ok ? g.color : const Color(0xFF07130C));
    k.drawCircle(
        p,
        radio,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.02
          ..color = ok ? g.color : N.tenue);
    if (!letras) continue;
    final tp = TextPainter(
        text: TextSpan(text: letra, style: inter(radio * 1.25, color: ok ? N.fondo : N.suave, peso: FontWeight.w900)), textDirection: TextDirection.ltr)
      ..layout();
    tp.paint(k, p - Offset(tp.width / 2, tp.height / 2));
  }
}

/// A los lados de la mira: que grafico esta mirando y como va.
Widget _flancos(RadarTv? g, Widget mira, double letra) {
  Widget flanco(CrossAxisAlignment al, List<(String, TextStyle)> lineas) => Expanded(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: al, children: [
          for (final (x, estilo) in lineas) FittedBox(fit: BoxFit.scaleDown, child: Text(x, style: estilo)),
        ]),
      );
  final c = g == null || (!g.senal && g.n == 0) ? N.tenue : g.color;
  return Row(children: [
    flanco(CrossAxisAlignment.start, g == null ? const [] : [(g.sim, orb(letra, peso: FontWeight.w800, esp: 0.5)), (g.tf, mono(letra, color: N.suave))]),
    mira,
    flanco(CrossAxisAlignment.end, g == null ? const [] : [(g.lado, orb(letra, color: c, peso: FontWeight.w800, esp: 0.5)), ('${g.n}/3', mono(letra + 3, color: c, peso: FontWeight.w800))]),
  ]);
}
