// App del telefono: "Centro de mando" del Sniper (estilo premium, neon sobre negro).
// Usa el mismo estado que la ventana de la PC (SniperEstado) y las mismas hojas (Confirmar, Resultado, Ajustes...).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'acciones.dart';
import 'estado.dart';
import 'tema.dart' show ArrastrarVentana;

part 'diseno_pc.dart';
part 'compacta.dart';
part 'radar.dart';

/// Paleta neon de la app.
class N {
  static const fondo = Color(0xFF030806);
  static const verde = Color(0xFF2CFF8F);
  static const verde2 = Color(0xFF00B862);
  static const cian = Color(0xFF29E0FF);
  static const rojo = Color(0xFFFF3D6E);
  static const ambar = Color(0xFFFFC24B);
  static const texto = Color(0xFFEFFFF6);
  static const suave = Color(0xFFA3BCAE);
  static const tenue = Color(0xFF5E766A);
  static const vidrio = Color(0xD90A1410);
  static const linea = Color(0x332CFF8F);
}

List<FontVariation> _w(FontWeight p) => [FontVariation('wght', p.value.toDouble())];

TextStyle orb(double size, {Color color = N.texto, FontWeight peso = FontWeight.w700, double esp = 1.6, List<Shadow>? sombra}) =>
    TextStyle(fontFamily: 'Orbitron', fontFamilyFallback: const ['Segoe UI', 'Segoe UI Symbol'], fontSize: size, color: color, fontWeight: peso, letterSpacing: esp, fontVariations: _w(peso), shadows: sombra);

TextStyle inter(double size, {Color color = N.texto, FontWeight peso = FontWeight.w500, double alto = 1.3}) =>
    TextStyle(fontFamily: 'Inter', fontSize: size, color: color, fontWeight: peso, height: alto, fontVariations: _w(peso));

TextStyle mono(double size, {Color color = N.texto, FontWeight peso = FontWeight.w600, List<Shadow>? sombra}) =>
    TextStyle(fontFamily: 'JetBrainsMono', fontSize: size, color: color, fontWeight: peso, fontVariations: _w(peso), shadows: sombra);

List<Shadow> brillo(Color c, [double r = 14]) => [Shadow(color: c.withValues(alpha: 0.75), blurRadius: r)];

Color _tono(String t) => switch (t) { 'up' => N.verde, 'down' => N.rojo, 'warn' => N.ambar, 'info' => N.cian, _ => N.suave };

/// Pantalla principal del telefono: cabecera, cuatro pestañas (Comando, Señales, Posiciones, Actividad) y barra inferior.
class CentroMando extends StatefulWidget {
  const CentroMando(this.s, {super.key});
  final SniperEstado s;
  @override
  State<CentroMando> createState() => _CentroMandoState();
}

class _CentroMandoState extends State<CentroMando> with TickerProviderStateMixin {
  late final _fondo = AnimationController(vsync: this, duration: const Duration(seconds: 14));
  late final _mira = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  late final _pulso = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
  int _tab = 0;

  SniperEstado get s => widget.s;

  @override
  void dispose() {
    _fondo.dispose();
    _mira.dispose();
    _pulso.dispose();
    super.dispose();
  }

  void _ir(int i) {
    HapticFeedback.selectionClick();
    setState(() => _tab = i);
  }

  @override
  Widget build(BuildContext context) {
    final e = s.e;
    final sen = ((e?['escaner'] as Map?)?['senales'] as List?) ?? const [];
    final pos = (e?['posiciones'] as List?) ?? const [];
    // la mira sigue al grafico abierto en la PC: gira mientras espera la señal (o mientras lee, mas rapido)
    _mira.duration = Duration(milliseconds: s.apuntando ? 700 : 3200);
    if (_debeGirar(s)) {
      if (!_mira.isAnimating) _mira.repeat();
      if (!_fondo.isAnimating) _fondo.repeat(); // el fondo va con la mira
    } else {
      if (_mira.isAnimating) _mira.stop();
      if (_fondo.isAnimating) _fondo.stop();
    }
    return Scaffold(
      backgroundColor: N.fondo,
      extendBody: true,
      body: Stack(children: [
        Positioned.fill(child: _Fondo(_fondo, real: s.real, baja: _vaAbajo(s))),
        SafeArea(
          bottom: false,
          child: Column(children: [
            _Cabecera(s, _pulso),
            Expanded(
              child: IndexedStack(index: _tab, children: [
                _Comando(s, _mira, _pulso, irA: _ir),
                _Senales(s, _pulso),
                _Posiciones(s, alCerrarTodas: () => cerrarTodas(s)),
                _Actividad(s),
              ]),
            ),
          ]),
        ),
      ]),
      bottomNavigationBar: _BarraInferior(_tab, _ir, senales: sen.length, posiciones: pos.length),
    );
  }
}

// ---------------------------------------------------------------- fondo animado
class _Fondo extends StatelessWidget {
  const _Fondo(this.a, {required this.real, this.baja = false});
  final Animation<double> a;
  final bool real, baja;
  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(animation: a, builder: (_, __) => CustomPaint(painter: _PintaFondo(a.value, real, baja))),
      );
}

class _PintaFondo extends CustomPainter {
  _PintaFondo(this.t, this.real, this.baja);
  final double t;
  final bool real, baja;

  @override
  void paint(Canvas c, Size z) {
    c.drawRect(Offset.zero & z, Paint()..color = N.fondo);
    // brillo superior que respira (verde en REAL, cian en PRUEBA)
    final tono = real ? const Color(0xFF2CFF8F) : const Color(0xFF29E0FF);
    final r = z.width * (0.95 + 0.08 * math.sin(t * 2 * math.pi));
    c.drawCircle(
        Offset(z.width * 0.5, -z.width * 0.25),
        r,
        Paint()
          ..shader = RadialGradient(colors: [tono.withValues(alpha: 0.20), tono.withValues(alpha: 0.0)])
              .createShader(Rect.fromCircle(center: Offset(z.width * 0.5, -z.width * 0.25), radius: r)));
    c.drawCircle(
        Offset(z.width * 1.1, z.height * 0.75),
        z.width * 0.8,
        Paint()
          ..shader = RadialGradient(colors: [N.cian.withValues(alpha: 0.07), N.cian.withValues(alpha: 0.0)])
              .createShader(Rect.fromCircle(center: Offset(z.width * 1.1, z.height * 0.75), radius: z.width * 0.8)));
    // rejilla en perspectiva suave
    final linea = baja ? const Color(0xFFFF9C9C) : N.verde; // rojo muy claro si el grafico abierto va para abajo
    final g = Paint()
      ..color = linea.withValues(alpha: baja ? 0.09 : 0.045)
      ..strokeWidth = 1;
    const paso = 34.0;
    final dy = (t * paso * 4) % paso;
    for (var y = -paso + dy; y < z.height; y += paso) {
      c.drawLine(Offset(0, y), Offset(z.width, y), g);
    }
    for (var x = 0.0; x < z.width; x += paso) {
      c.drawLine(Offset(x, 0), Offset(x, z.height), g);
    }
    // linea de barrido que baja
    final yb = z.height * ((t * 2) % 1.0);
    c.drawRect(
        Rect.fromLTWH(0, yb - 60, z.width, 60),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [linea.withValues(alpha: 0), linea.withValues(alpha: baja ? 0.09 : 0.05)],
          ).createShader(Rect.fromLTWH(0, yb - 60, z.width, 60)));
  }

  @override
  bool shouldRepaint(_PintaFondo o) => o.t != t || o.real != real || o.baja != baja;
}

// ---------------------------------------------------------------- piezas comunes
/// Tarjeta de vidrio con borde degradado neon.
class Cristal extends StatelessWidget {
  const Cristal({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.acento = N.verde, this.fuerte = false, this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final Color acento;
  final bool fuerte;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final caja = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [acento.withValues(alpha: fuerte ? 0.75 : 0.40), acento.withValues(alpha: 0.04), N.cian.withValues(alpha: fuerte ? 0.35 : 0.14)],
        ),
        boxShadow: fuerte ? [BoxShadow(color: acento.withValues(alpha: 0.22), blurRadius: 26, spreadRadius: -6)] : null,
      ),
      padding: const EdgeInsets.all(1.2),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(19),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF00E1A14), Color(0xF0070D0A)]),
        ),
        padding: padding,
        child: child,
      ),
    );
    if (onTap == null) return caja;
    return _Pulsable(onTap: onTap!, child: caja);
  }
}

/// Se hunde un poco al tocarlo y vibra.
class _Pulsable extends StatefulWidget {
  const _Pulsable({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;
  @override
  State<_Pulsable> createState() => _PulsableState();
}

class _PulsableState extends State<_Pulsable> {
  bool _abajo = false;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _abajo = true),
        onTapCancel: () => setState(() => _abajo = false),
        onTapUp: (_) => setState(() => _abajo = false),
        onTap: () {
          HapticFeedback.lightImpact();
          widget.onTap();
        },
        child: AnimatedScale(scale: _abajo ? 0.97 : 1, duration: const Duration(milliseconds: 110), child: widget.child),
      );
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.t, {this.derecha});
  final String t;
  final Widget? derecha;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Row(children: [
          Container(width: 3, height: 14, decoration: BoxDecoration(color: N.verde, borderRadius: BorderRadius.circular(2), boxShadow: [BoxShadow(color: N.verde.withValues(alpha: 0.6), blurRadius: 8)])),
          const SizedBox(width: 9),
          Text(t, style: orb(11.5, color: N.suave, esp: 2.4)),
          const Spacer(),
          if (derecha != null) derecha!,
        ]),
      );
}

class _Punto extends StatelessWidget {
  const _Punto(this.pulso, this.color, {this.tam = 8});
  final Animation<double> pulso;
  final Color color;
  final double tam;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: pulso,
        builder: (_, __) => Container(
          width: tam,
          height: tam,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35 + 0.5 * pulso.value), blurRadius: 4 + 8 * pulso.value, spreadRadius: 1 * pulso.value)],
          ),
        ),
      );
}

class _Insignia extends StatelessWidget {
  const _Insignia(this.texto, this.color, {this.relleno = false, this.size = 10});
  final String texto;
  final Color color;
  final bool relleno;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: relleno ? color.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: color.withValues(alpha: 0.75), width: 1.1),
        ),
        child: Text(texto, style: orb(size, color: color, esp: 1.2)),
      );
}

// ---------------------------------------------------------------- cabecera
class _Cabecera extends StatelessWidget {
  const _Cabecera(this.s, this.pulso);
  final SniperEstado s;
  final Animation<double> pulso;

  @override
  Widget build(BuildContext context) {
    final ok = s.conectado;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 12, 6),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: N.verde.withValues(alpha: 0.7), width: 1.4),
            boxShadow: [BoxShadow(color: N.verde.withValues(alpha: 0.35), blurRadius: 14)],
          ),
          child: ClipOval(child: Image.asset('assets/sniper_logo.png', fit: BoxFit.cover)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ShaderMask(
              shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFE9FFF3), N.verde]).createShader(r),
              child: Text('SNIPER', style: orb(20, peso: FontWeight.w900, esp: 3.5)),
            ),
            const SizedBox(height: 2),
            Row(children: [
              _Punto(pulso, ok ? N.verde : N.rojo, tam: 6),
              const SizedBox(width: 6),
              Flexible(
                child: Text(ok ? 'PC CONECTADA · ${s.motor.ms} ms' : 'BUSCANDO LA PC...',
                    overflow: TextOverflow.ellipsis, style: orb(8.5, color: ok ? N.verde : N.rojo, esp: 1.6)),
              ),
            ]),
          ]),
        ),
        _Insignia(s.real ? 'REAL' : 'PRUEBA', s.real ? N.rojo : N.cian, relleno: true, size: 10.5),
        IconButton(
          onPressed: () {
            HapticFeedback.selectionClick();
            s.abrir(Hoja('ajustes'));
          },
          icon: const Icon(Icons.tune_rounded, color: N.suave, size: 24),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- pestaña COMANDO
class _Comando extends StatelessWidget {
  const _Comando(this.s, this.mira, this.pulso, {required this.irA});
  final SniperEstado s;
  final Animation<double> mira;
  final Animation<double> pulso;
  final void Function(int) irA;

  @override
  Widget build(BuildContext context) {
    final e = s.e;
    final sen = ((e?['escaner'] as Map?)?['senales'] as List?) ?? const [];
    final pos = (e?['posiciones'] as List?) ?? const [];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 120), children: [
      if (!s.conectado) _SinConexion(s) else _Saldo(s),
      const SizedBox(height: 18),
      _flancos(RadarTv.de(s), _Mira(s, mira, sen), 13),
      const SizedBox(height: 16),
      if (e != null) _Sensores(s, pulso),
      if (e != null) ...[
        _Etiqueta('AUTOMATICO'),
        _Auto(s),
      ],
      _Etiqueta('SEÑALES', derecha: sen.isEmpty ? null : _VerTodo(() => irA(1))),
      if (sen.isEmpty)
        _Vacio(Icons.radar, 'Sin señales confirmadas', 'El escaner sigue revisando las monedas.')
      else
        for (final x in sen.take(3)) Padding(padding: const EdgeInsets.only(bottom: 10), child: _TarjetaSenal(s, x as Map, pulso)),
      _Etiqueta('POSICIONES', derecha: pos.isEmpty ? null : _VerTodo(() => irA(2))),
      if (pos.isEmpty)
        _Vacio(Icons.shield_moon_outlined, 'Sin posiciones abiertas', 'Cuando entre a una operacion la vera aqui con su SL, BE y TP.')
      else
        for (final p in pos) Padding(padding: const EdgeInsets.only(bottom: 12), child: _TarjetaPosicion(s, p as Map)),
    ]);
  }
}

class _VerTodo extends StatelessWidget {
  const _VerTodo(this.f);
  final VoidCallback f;
  @override
  Widget build(BuildContext context) => GestureDetector(onTap: f, child: Text('VER TODO  ›', style: orb(9.5, color: N.cian, esp: 1.6)));
}

class _SinConexion extends StatelessWidget {
  const _SinConexion(this.s);
  final SniperEstado s;
  @override
  Widget build(BuildContext context) => Cristal(
        acento: N.rojo,
        fuerte: true,
        child: Row(children: [
          const Icon(Icons.wifi_tethering_error_rounded, color: N.rojo, size: 34),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('SIN ENLACE CON LA PC', style: orb(12.5, color: N.rojo)),
              const SizedBox(height: 6),
              Text('Revise que la PC este prendida con el Sniper abierto y que Tailscale este conectado en la PC y en este telefono.',
                  style: inter(12.5, color: N.suave)),
            ]),
          ),
        ]),
      );
}

class _Saldo extends StatelessWidget {
  const _Saldo(this.s);
  final SniperEstado s;

  Widget _mini(String t, String v, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(12), border: Border.all(color: N.linea)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t, style: orb(7.5, color: N.tenue, esp: 1.4)),
            const SizedBox(height: 5),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, style: mono(15, color: c, peso: FontWeight.w700))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = s.e!;
    final saldo = (e['saldo'] as num?)?.toDouble() ?? 0;
    final au = e['auto'] as Map? ?? {};
    final hoy = -((au['perdida'] as num?)?.toDouble() ?? 0); // el motor manda la perdida del dia (negativa = ganancia)
    final r = e['resumen'] as Map?;
    final abiertas = ((e['posiciones'] as List?) ?? const []).length;
    return Cristal(
      fuerte: true,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('SALDO DISPONIBLE', style: orb(9.5, color: N.suave, esp: 2.4)),
          const Spacer(),
          Text('BITUNIX · USDT', style: orb(8, color: N.tenue, esp: 1.4)),
        ]),
        const SizedBox(height: 8),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: saldo),
          duration: const Duration(milliseconds: 1100),
          curve: Curves.easeOutCubic,
          builder: (_, v, __) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('\$', style: mono(24, color: N.verde, sombra: brillo(N.verde))),
            const SizedBox(width: 4),
            Text(v.toStringAsFixed(2), style: mono(44, peso: FontWeight.w800, sombra: brillo(N.verde, 22))),
          ]),
        ),
        if (r != null) ...[
          const SizedBox(height: 2),
          Text('No realizado ${(r['total'] as List)[0]}', style: mono(13, color: _tono('${(r['total'] as List)[1]}'))),
        ],
        const SizedBox(height: 14),
        Row(children: [
          _mini('HOY AUTO', '${hoy >= 0 ? '+' : '-'}\$${hoy.abs().toStringAsFixed(2)}', hoy >= 0 ? N.verde : N.rojo),
          const SizedBox(width: 8),
          _mini('VIGILANDO', '${e['vigilando'] ?? 0}', N.cian),
          const SizedBox(width: 8),
          _mini('ABIERTAS', '$abiertas', abiertas > 0 ? N.ambar : N.texto),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- la mira (boton Apuntar)
class _Mira extends StatefulWidget {
  const _Mira(this.s, this.a, this.sen);
  final SniperEstado s;
  final ValueListenable<double> a;
  final List sen;
  @override
  State<_Mira> createState() => _MiraState();
}

class _MiraState extends State<_Mira> {
  bool _abajo = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final activo = s.conectado && !s.apuntando;
    const lado = 236.0;
    final g = RadarTv.de(s);
    final c = s.conectado ? (g?.color ?? N.verde) : N.tenue;
    final fondoC = s.conectado ? (g?.senal == true ? c : N.verde2) : N.tenue;
    final vivo = _debeGirar(s);
    final rotulo = s.apuntando ? 'LEYENDO' : (g?.senal == true ? '${g!.lado} ${g.n}/3' : 'APUNTAR');
    return GestureDetector(
      onTapDown: (_) => setState(() => _abajo = true),
      onTapCancel: () => setState(() => _abajo = false),
      onTapUp: (_) => setState(() => _abajo = false),
      onTap: activo
          ? () {
              HapticFeedback.heavyImpact();
              s.apuntar();
            }
          : null,
      child: AnimatedScale(
        scale: _abajo ? 0.95 : 1,
        duration: const Duration(milliseconds: 120),
        child: SizedBox(
          width: lado,
          height: lado,
          child: Stack(alignment: Alignment.center, children: [
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: widget.a,
                builder: (_, __) => CustomPaint(
                  size: const Size(lado, lado),
                  painter: _PintaMira(widget.a.value, c, widget.sen, vivo: vivo, g: g),
                ),
              ),
            ),
            Container(
              width: lado * 0.46,
              height: lado * 0.46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  fondoC.withValues(alpha: 0.55),
                  const Color(0xFF04140B),
                ]),
                border: Border.all(color: c.withValues(alpha: 0.9), width: 1.6),
                boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 30)],
              ),
              alignment: Alignment.center,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(s.apuntando ? Icons.hourglass_top_rounded : Icons.my_location_rounded, color: N.texto, size: 22),
                const SizedBox(height: 5),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: FittedBox(fit: BoxFit.scaleDown, child: Text(rotulo, style: orb(14.5, peso: FontWeight.w900, esp: 2.2, sombra: brillo(c))))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _PintaMira extends CustomPainter {
  _PintaMira(this.t, this.c, this.sen, {this.vivo = true, this.g});
  final bool vivo;
  final RadarTv? g;
  final double t;
  final Color c;
  final List sen;

  @override
  void paint(Canvas k, Size z) {
    final o = z.center(Offset.zero);
    final r = z.width / 2 - 4;
    final fino = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = c.withValues(alpha: 0.28);
    // barrido del radar
    final ang = t * 2 * math.pi;
    if (vivo) k.drawCircle(
        o,
        r,
        Paint()
          ..shader = SweepGradient(
            colors: [c.withValues(alpha: 0.0), c.withValues(alpha: 0.0), c.withValues(alpha: 0.34)],
            stops: const [0.0, 0.78, 1.0],
            transform: GradientRotation(ang),
          ).createShader(Rect.fromCircle(center: o, radius: r)));
    // anillos
    k.drawCircle(o, r, fino..color = c.withValues(alpha: 0.55));
    k.drawCircle(o, r * 0.78, fino..color = c.withValues(alpha: 0.22));
    k.drawCircle(o, r * 0.56, fino..color = c.withValues(alpha: 0.18));
    // marcas del borde
    for (var i = 0; i < 72; i++) {
      final a = i * math.pi / 36;
      final largo = i % 18 == 0 ? 14.0 : (i % 6 == 0 ? 8.0 : 4.0);
      final p1 = o + Offset(math.cos(a), math.sin(a)) * r;
      final p2 = o + Offset(math.cos(a), math.sin(a)) * (r - largo);
      k.drawLine(p1, p2, Paint()
        ..color = c.withValues(alpha: i % 18 == 0 ? 0.9 : 0.35)
        ..strokeWidth = i % 18 == 0 ? 2 : 1);
    }
    // cruz con hueco al centro
    final cruz = Paint()
      ..color = c.withValues(alpha: 0.5)
      ..strokeWidth = 1.2;
    for (final d in const [Offset(1, 0), Offset(-1, 0), Offset(0, 1), Offset(0, -1)]) {
      k.drawLine(o + d * (r * 0.5), o + d * (r * 0.97), cruz);
    }
    // arco que gira en sentido contrario
    if (vivo) k.drawArc(Rect.fromCircle(center: o, radius: r * 0.88), -ang * 0.6, math.pi / 3, false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = N.cian.withValues(alpha: 0.7));
    // señales como puntos en el radar (angulo fijo por moneda, mas al centro = mas reciente)
    // con el grafico a la vista la mira habla solo de el: T D W en vez de los puntos del escaner
    if (g != null) _marcasTdw(k, o, r, g!, z.width > 80);
    for (final x0 in g == null ? sen : const []) {
      final x = x0 as Map;
      final h = '${x['sim']}${x['tf']}'.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
      final a = (h % 360) * math.pi / 180;
      final min = ((x['min'] as num?) ?? 0).toDouble().clamp(0, 30);
      final rr = r * (0.6 + 0.32 * min / 30);
      final p = o + Offset(math.cos(a), math.sin(a)) * rr;
      final col = x['lado'] == 'LONG' ? N.verde : N.rojo;
      // se enciende cuando el barrido pasa encima
      final dif = ((ang - a) % (2 * math.pi)) / (2 * math.pi);
      final luz = vivo ? (1 - dif).clamp(0.25, 1.0) : 1.0;
      k.drawCircle(p, 9, Paint()..color = col.withValues(alpha: 0.18 * luz));
      k.drawCircle(p, 4, Paint()..color = col.withValues(alpha: luz));
    }
  }

  @override
  bool shouldRepaint(_PintaMira o) => true;
}

// ---------------------------------------------------------------- sensores (TV, Bitunix, escaner)
class _Sensores extends StatelessWidget {
  const _Sensores(this.s, this.pulso, {this.rotuloTv = 'GRAFICO TV'});
  final String rotuloTv; // la PC usa el corto
  final SniperEstado s;
  final Animation<double> pulso;

  Widget _uno(IconData i, String t, String v, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          decoration: BoxDecoration(color: N.vidrio, borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withValues(alpha: 0.35))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(i, size: 13, color: c),
              const SizedBox(width: 5),
              Expanded(child: Text(t, overflow: TextOverflow.ellipsis, style: orb(7.5, color: N.suave, esp: 1.2))),
              _Punto(pulso, c, tam: 5),
            ]),
            const SizedBox(height: 6),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, maxLines: 1, style: inter(11.5, color: N.texto, peso: FontWeight.w600))),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final e = s.e!;
    final tv = e['tv'] as Map? ?? {};
    final b = e['bitunix'] as Map? ?? {};
    final x = e['escaner'] as Map? ?? {};
    final tvOk = tv['estado'] == 'conectado';
    final bOk = b['estado'] == 'ok';
    final xOk = x['activo'] == true && x['estado'] == 'escaneando';
    final flash = tv['flash'] as String?;
    return Column(children: [
      Row(children: [
        _uno(Icons.candlestick_chart_rounded, rotuloTv, tvOk ? 'Conectado' : '${tv['estado'] ?? 'sin conectar'}', tvOk ? N.verde : N.ambar),
        const SizedBox(width: 8),
        _uno(Icons.account_balance_rounded, 'BITUNIX', bOk ? 'En linea' : (b['estado'] == 'ip' ? 'IP no permitida' : 'Sin conexion'), bOk ? N.verde : N.rojo),
        const SizedBox(width: 8),
        _uno(Icons.radar_rounded, 'ESCANER',
            x['activo'] != true ? 'Apagado' : (xOk ? '${x['monedas']} mon · ${x['vuelta'] ?? '…'} s' : 'Esperando TV'), xOk ? N.cian : N.ambar),
      ]),
      if (flash != null) ...[
        const SizedBox(height: 8),
        Text(flash, style: inter(12, color: N.ambar)),
      ],
    ]);
  }
}

// ---------------------------------------------------------------- automatico
class _Auto extends StatelessWidget {
  const _Auto(this.s);
  final SniperEstado s;
  @override
  Widget build(BuildContext context) {
    final au = s.e?['auto'] as Map? ?? {};
    final on = au['activo'] == true;
    final parado = '${au['parado'] ?? ''}'.isNotEmpty;
    final hoy = -((au['perdida'] as num?)?.toDouble() ?? 0);
    final tope = (au['tope'] as num?)?.toDouble() ?? 0;
    final usado = tope > 0 && hoy < 0 ? (-hoy / tope).clamp(0.0, 1.0) : 0.0;
    final c = !on ? N.tenue : (parado ? N.rojo : (s.real ? N.verde : N.ambar));
    return Cristal(
      acento: c,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      onTap: () => on ? s.post('/ajustes', {'auto': false}) : s.abrir(Hoja('ajustes')),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.bolt_rounded, color: c, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(!on ? 'APAGADO' : (parado ? 'EN PAUSA · TOPE DEL DIA' : (s.real ? 'ACTIVO' : 'ACTIVO · PRUEBA')),
                style: orb(12, color: c, esp: 1.8)),
          ),
          _Insignia(on ? 'APAGAR' : 'AJUSTES', on ? N.rojo : N.cian, size: 9),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _dato('MONEDAS', '${au['monedas'] ?? 0}'),
          _dato('ABIERTAS', '${au['abiertas'] ?? 0}/${au['max'] ?? 0}'),
          _dato('ENTRADAS HOY', '${au['hoy'] ?? 0}'),
          _dato('RESULTADO', '${hoy >= 0 ? '+' : '-'}\$${hoy.abs().toStringAsFixed(2)}', color: hoy >= 0 ? N.verde : N.rojo),
        ]),
        if (tope > 0) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: usado, minHeight: 5, backgroundColor: Colors.white.withValues(alpha: 0.06), color: usado > 0.7 ? N.rojo : N.ambar),
          ),
          const SizedBox(height: 4),
          Text('Tope de perdida del dia: \$${tope.toStringAsFixed(2)}', style: inter(10.5, color: N.tenue)),
        ],
      ]),
    );
  }

  Widget _dato(String t, String v, {Color color = N.texto}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: orb(6.8, color: N.tenue, esp: 1.0)),
          const SizedBox(height: 4),
          Text(v, style: mono(13.5, color: color, peso: FontWeight.w700)),
        ]),
      );
}

// ---------------------------------------------------------------- señales
class _Senales extends StatelessWidget {
  const _Senales(this.s, this.pulso);
  final SniperEstado s;
  final Animation<double> pulso;
  @override
  Widget build(BuildContext context) {
    final x = s.e?['escaner'] as Map? ?? {};
    final sen = (x['senales'] as List?) ?? const [];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 120), children: [
      _Etiqueta('SEÑALES CONFIRMADAS', derecha: Text('${sen.length}', style: mono(12, color: N.cian))),
      Text(
          x['activo'] != true
              ? 'El escaner esta apagado.'
              : 'Revisando ${x['monedas'] ?? 0} monedas en ${((x['tfs'] as List?) ?? const []).join(' · ')} · cada ${x['vuelta'] ?? '…'} s. '
                  'Toque una señal para apuntar.',
          style: inter(12, color: N.suave)),
      const SizedBox(height: 12),
      if (sen.isEmpty) _Vacio(Icons.radar, 'Sin señales por ahora', 'Le aviso con sonido y vibracion cuando aparezca una.'),
      for (final y in sen) Padding(padding: const EdgeInsets.only(bottom: 10), child: _TarjetaSenal(s, y as Map, pulso)),
    ]);
  }
}

class _TarjetaSenal extends StatelessWidget {
  const _TarjetaSenal(this.s, this.x, this.pulso);
  final SniperEstado s;
  final Map x;
  final Animation<double> pulso;

  @override
  Widget build(BuildContext context) {
    final largo = x['lado'] == 'LONG';
    final c = largo ? N.verde : N.rojo;
    final pts = (x['pts'] as num?)?.toInt() ?? 0;
    final min = (x['min'] as num?)?.toInt() ?? 0;
    final nueva = x['nueva'] == true;
    return Cristal(
      acento: c,
      fuerte: nueva,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      onTap: () {
        s.verEnGrafico('${x['sim']}', '${x['tf']}');
        s.apuntarSenal('${x['sim']}', '${x['tf']}');
      },
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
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
            Row(children: [
              Flexible(child: Text('${x['sim']}'.replaceAll('USDT', ''), overflow: TextOverflow.ellipsis, style: orb(15.5, peso: FontWeight.w800))),
              if (nueva) ...[const SizedBox(width: 8), _Punto(pulso, N.ambar, tam: 7)],
            ]),
            const SizedBox(height: 6),
            Row(children: [
              _Insignia(largo ? 'LONG' : 'SHORT', c, relleno: true, size: 8.5),
              const SizedBox(width: 6),
              _Insignia('${x['tf']}', N.cian, size: 8.5),
              const SizedBox(width: 8),
              for (var i = 0; i < 3; i++)
                Container(
                  margin: const EdgeInsets.only(right: 3),
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < pts ? c : Colors.transparent,
                    border: Border.all(color: c.withValues(alpha: 0.7)),
                    boxShadow: i < pts ? [BoxShadow(color: c.withValues(alpha: 0.6), blurRadius: 5)] : null,
                  ),
                ),
            ]),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(min == 0 ? 'AHORA' : 'HACE ${haceCuanto(min).toUpperCase()}', style: orb(8.5, color: nueva ? N.ambar : N.tenue, esp: 1.2)),
          const SizedBox(height: 8),
          Text('APUNTAR ›', style: orb(9, color: c, esp: 1.4)),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- posiciones
class _Posiciones extends StatelessWidget {
  const _Posiciones(this.s, {this.alCerrarTodas});
  final SniperEstado s;
  final VoidCallback? alCerrarTodas;
  @override
  Widget build(BuildContext context) {
    final e = s.e;
    final pos = (e?['posiciones'] as List?) ?? const [];
    final r = e?['resumen'] as Map?;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 120), children: [
      _Etiqueta('POSICIONES ABIERTAS', derecha: Text('${pos.length}', style: mono(12, color: N.cian))),
      if (r != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Cristal(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              _res('NO REALIZADO', r['total'] as List),
              if (r['riesgo'] != null) _res('RIESGO', r['riesgo'] as List),
              _res('MARGEN', r['margen'] as List),
            ]),
          ),
        ),
      if (alCerrarTodas != null && pos.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(alignment: Alignment.centerRight, child: _Pulsable(onTap: alCerrarTodas!, child: _Insignia('CERRAR TODAS', N.rojo, relleno: true, size: 9.5))),
        ),
      if (pos.isEmpty) _Vacio(Icons.shield_moon_outlined, 'Sin posiciones abiertas', 'El vigilante cuida el BE, el parcial y el stop de cada operacion.'),
      for (final p in pos) Padding(padding: const EdgeInsets.only(bottom: 12), child: _TarjetaPosicion(s, p as Map)),
    ]);
  }

  Widget _res(String t, List v) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: orb(7, color: N.tenue, esp: 1.2)),
          const SizedBox(height: 5),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${v[0]}', style: mono(14, color: _tono('${v[1]}'), peso: FontWeight.w700))),
        ]),
      );
}

class _TarjetaPosicion extends StatelessWidget {
  const _TarjetaPosicion(this.s, this.p);
  final SniperEstado s;
  final Map p;

  void _cerrar() {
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

  @override
  Widget build(BuildContext context) {
    final largo = p['largo'] == true;
    final pnl = p['pnl'] as List;
    final pct = p['pct'] as List;
    final up = pnl[1] == 'up';
    final c = up ? N.verde : N.rojo;
    final mapa = p['mapa'] as Map?;
    final riesgo = p['riesgo'] as List?;
    return Cristal(
      acento: c,
      fuerte: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          // nombre e insignias se achican si no caben; la ganancia siempre queda entera a la derecha
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${p['sim']}', style: orb(17, peso: FontWeight.w900)),
                const SizedBox(width: 8),
                _Insignia('${largo ? 'LONG' : 'SHORT'} ${p['apal']}x', largo ? N.verde : N.rojo, relleno: true, size: 8.5),
                if (p['vigilada'] == true) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.verified_user_rounded, size: 17, color: N.cian),
                ],
              ]),
            ),
          ),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${pnl[0]}', style: mono(19, color: c, peso: FontWeight.w800, sombra: brillo(c, 10))),
            Text('${pct[0]}', style: mono(11.5, color: c)),
          ]),
        ]),
        const SizedBox(height: 6),
        Text('${p['info']}', style: inter(11.5, color: N.suave)),
        if (mapa != null) ...[
          const SizedBox(height: 14),
          SizedBox(height: 46, width: double.infinity, child: CustomPaint(painter: _PintaRiesgo(mapa, largo))),
        ],
        const SizedBox(height: 8),
        Row(children: [
          if (riesgo != null)
            Expanded(child: Text('${riesgo[0]}', style: inter(11.5, color: _tono('${riesgo[1]}'), peso: FontWeight.w600)))
          else
            const Spacer(),
          _Pulsable(onTap: () => s.verEnGrafico('${p['par'] ?? '${p['sim']}USDT'}', '${p['tf'] ?? ''}'), child: _Insignia('GRAFICO', N.cian, size: 8.5)),
          const SizedBox(width: 8),
          if (p['puede_vigilar'] == true) ...[
            _Pulsable(onTap: () => vigilarPosicion(s, p), child: _Insignia('VIGILAR', N.cian, size: 8.5)),
            const SizedBox(width: 8),
          ],
          _Pulsable(onTap: _cerrar, child: _Insignia('CERRAR', N.rojo, relleno: true, size: 8.5)),
        ]),
      ]),
    );
  }
}

/// Barra SL -> entrada -> BE -> TP1 -> TP2 con el precio actual (lo favorable siempre a la derecha).
class _PintaRiesgo extends CustomPainter {
  _PintaRiesgo(this.m, this.largo);
  final Map m;
  final bool largo;

  double? _n(String k) => (m[k] as num?)?.toDouble();

  @override
  void paint(Canvas k, Size z) {
    // con el stop ya en el BE se dibuja una sola marca "SL=BE"
    final slEnBe = _n('sl') != null && _n('be') != null && (_n('sl')! - _n('be')!).abs() <= (_n('be')!.abs() * 1e-6);
    final marcas = <(String, double, Color)>[
      if (_n('sl') != null) (slEnBe ? 'SL=BE' : 'SL', _n('sl')!, m['sl_ok'] == true ? N.cian : N.rojo),
      if ((_n('avg') ?? 0) > 0) ('E', _n('avg')!, N.texto),
      if (_n('be') != null && !slEnBe) ('BE', _n('be')!, N.ambar),
      if (_n('tp1') != null) ('TP1', _n('tp1')!, N.verde),
      if (_n('tp2') != null) ('TP2', _n('tp2')!, N.verde),
    ];
    final ult = _n('ult');
    final vals = [for (final x in marcas) x.$2, if (ult != null) ult];
    if (vals.length < 2) return;
    final lo = vals.reduce(math.min), hi = vals.reduce(math.max);
    if (hi <= lo) return;
    const mx = 12.0;
    final ancho = z.width - 2 * mx;
    double x(double v) => mx + ancho * (largo ? (v - lo) / (hi - lo) : (hi - v) / (hi - lo));
    final y = 16.0;
    final pista = Rect.fromLTWH(mx, y - 2.5, ancho, 5);
    k.drawRRect(
        RRect.fromRectAndRadius(pista, const Radius.circular(3)),
        Paint()
          ..shader = const LinearGradient(colors: [N.rojo, Color(0xFF3A4A42), N.verde]).createShader(pista));
    final tp = TextPainter(textDirection: TextDirection.ltr);
    var arriba = false;
    for (final (nombre, v, col) in marcas) {
      final px = x(v);
      k.drawLine(Offset(px, y - 7), Offset(px, y + 7), Paint()
        ..color = col
        ..strokeWidth = 2);
      tp.text = TextSpan(text: nombre, style: orb(7.5, color: col, esp: 0.8));
      tp.layout();
      final ty = arriba ? y - 9 - tp.height : y + 9;
      tp.paint(k, Offset((px - tp.width / 2).clamp(0, z.width - tp.width), ty));
      arriba = !arriba;
    }
    if (ult != null) {
      final px = x(ult);
      k.drawCircle(Offset(px, y), 9, Paint()..color = N.cian.withValues(alpha: 0.25));
      k.drawCircle(Offset(px, y), 5, Paint()..color = N.cian);
      k.drawCircle(Offset(px, y), 5, Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.white
        ..strokeWidth = 1.4);
    }
  }

  @override
  bool shouldRepaint(_PintaRiesgo o) => true;
}

// ---------------------------------------------------------------- actividad
class _Actividad extends StatelessWidget {
  const _Actividad(this.s);
  final SniperEstado s;
  @override
  Widget build(BuildContext context) {
    final l = s.logs.reversed.toList();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
      itemCount: l.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Etiqueta('ACTIVIDAD DEL MOTOR'),
            if (l.isEmpty) _Vacio(Icons.timeline_rounded, 'Todavia nada', 'Aqui aparece lo que hace el motor: señales, entradas, BE, parciales.'),
          ]);
        }
        final x = l[i - 1];
        final c = switch (x['nivel']) { 'ok' => N.verde, 'mal' => N.rojo, 'aviso' => N.ambar, _ => N.cian };
        return IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 52, child: Padding(padding: const EdgeInsets.only(top: 2), child: Text('${x['hora']}'.substring(0, 5), style: mono(11, color: N.tenue)))),
            Column(children: [
              const SizedBox(height: 4),
              Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle, boxShadow: [BoxShadow(color: c.withValues(alpha: 0.6), blurRadius: 6)])),
              Expanded(child: Container(width: 1.2, color: N.linea)),
            ]),
            const SizedBox(width: 12),
            Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('${x['texto']}', style: inter(12.5, color: N.texto)))),
          ]),
        );
      },
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio(this.i, this.t, this.sub);
  final IconData i;
  final String t;
  final String sub;
  @override
  Widget build(BuildContext context) => Cristal(
        acento: N.tenue,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        child: Row(children: [
          Icon(i, color: N.tenue, size: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: inter(14, peso: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(sub, style: inter(12, color: N.suave)),
            ]),
          ),
        ]),
      );
}

// ---------------------------------------------------------------- barra inferior
class _BarraInferior extends StatelessWidget {
  const _BarraInferior(this.tab, this.ir, {required this.senales, required this.posiciones});
  final int tab;
  final void Function(int) ir;
  final int senales;
  final int posiciones;

  @override
  Widget build(BuildContext context) {
    final abajo = MediaQuery.of(context).padding.bottom;
    const items = [
      (Icons.my_location_rounded, 'COMANDO'),
      (Icons.radar_rounded, 'SEÑALES'),
      (Icons.candlestick_chart_rounded, 'POSICIONES'),
      (Icons.timeline_rounded, 'ACTIVIDAD'),
    ];
    return Container(
      margin: EdgeInsets.fromLTRB(14, 0, 14, 10 + abajo),
      height: 66,
      decoration: BoxDecoration(
        color: const Color(0xF20A130F),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: N.linea),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: Row(children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => ir(i),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Stack(clipBehavior: Clip.none, children: [
                  Icon(items[i].$1, size: 24, color: tab == i ? N.verde : N.tenue, shadows: tab == i ? brillo(N.verde, 12) : null),
                  if ((i == 1 && senales > 0) || (i == 2 && posiciones > 0))
                    Positioned(
                      right: -9,
                      top: -5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(color: i == 1 ? N.ambar : N.cian, borderRadius: BorderRadius.circular(8)),
                        child: Text('${i == 1 ? senales : posiciones}', style: mono(9.5, color: Colors.black, peso: FontWeight.w800)),
                      ),
                    ),
                ]),
                const SizedBox(height: 5),
                Text(items[i].$2, style: orb(7.2, color: tab == i ? N.verde : N.tenue, esp: 1.2)),
                const SizedBox(height: 3),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: tab == i ? 18 : 0,
                  height: 2.5,
                  decoration: BoxDecoration(color: N.verde, borderRadius: BorderRadius.circular(2), boxShadow: [BoxShadow(color: N.verde.withValues(alpha: 0.8), blurRadius: 6)]),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}
