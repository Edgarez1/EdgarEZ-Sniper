// Colores y piezas visuales del Sniper (estilo oscuro, esquinas redondeadas, paleta del logo EdgarEZ).
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter/services.dart';

import 'plataforma.dart';

class C {
  static const fondo = Color(0xFF030806);
  static const panel = Color(0xFF050B08);
  static const tarjeta = Color(0xFF0A140F);
  static const tarjeta2 = Color(0xFF12221A);
  static const borde = Color(0xFF16432C);
  static const texto = Color(0xFFEFFFF6);
  static const suave = Color(0xFFA3BCAE);
  static const tenue = Color(0xFF5E766A);
  static const verde = Color(0xFF00A85E);
  static const verdeTxt = Color(0xFF2CFF8F);
  static const rojo = Color(0xFFFF3D6E);
  static const azul = Color(0xFF29E0FF);
  static const azulBtn = Color(0xFF0B7C58);
  static const ambar = Color(0xFFFFC24B);
}

Color tono(String? t) {
  switch (t) {
    case 'up':
      return C.verdeTxt;
    case 'down':
      return C.rojo;
    case 'warn':
      return C.ambar;
    case 'info':
      return C.azul;
    default:
      return C.texto;
  }
}

Color colorHex(String? h, Color defecto) {
  if (h == null || h.length < 7) return defecto;
  final v = int.tryParse(h.substring(1, 7), radix: 16);
  return v == null ? defecto : Color(0xFF000000 | v);
}

const fuente = 'Inter';
const _respaldo = ['Segoe UI', 'Segoe UI Symbol'];

List<FontVariation> _peso(FontWeight p) => [FontVariation('wght', p.value.toDouble())];

TextStyle st(double size, {Color color = C.texto, FontWeight peso = FontWeight.w500, double? alto, double espaciado = 0}) => TextStyle(
    fontFamily: fuente, fontFamilyFallback: _respaldo, fontSize: size, color: color, fontWeight: peso, fontVariations: _peso(peso), height: alto,
    letterSpacing: espaciado, fontFeatures: const [FontFeature.tabularFigures()]);

/// Letra de titulos (la misma de la app del telefono).
TextStyle tit(double size, {Color color = C.texto, FontWeight peso = FontWeight.w800, double espaciado = 1.4}) => TextStyle(
    fontFamily: 'Orbitron', fontFamilyFallback: _respaldo, fontSize: size, color: color, fontWeight: peso, fontVariations: _peso(peso),
    letterSpacing: espaciado);

/// Letra de numeros.
TextStyle num_(double size, {Color color = C.texto, FontWeight peso = FontWeight.w700}) => TextStyle(
    fontFamily: 'JetBrainsMono', fontFamilyFallback: _respaldo, fontSize: size, color: color, fontWeight: peso, fontVariations: _peso(peso));

/// Cuadro con esquinas redondeadas y un brillo verde arriba.
class Tarjeta extends StatelessWidget {
  const Tarjeta({super.key, required this.child, this.padding = const EdgeInsets.all(12), this.borde = C.borde, this.color = C.tarjeta, this.radio = 16});
  final Widget child;
  final EdgeInsets padding;
  final Color borde;
  final Color color;
  final double radio;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.alphaBlend(C.verdeTxt.withValues(alpha: 0.07), color), color]),
          borderRadius: BorderRadius.circular(radio),
          border: Border.all(color: borde),
        ),
        child: child,
      );
}

/// Etiqueta pequeña rellena (LONG, 10x, MERCADO...).
class Chip2 extends StatelessWidget {
  const Chip2(this.texto, this.color, {super.key, this.size = 10.5});
  final String texto;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(7), border: Border.all(color: color.withValues(alpha: 0.65))),
        child: Text(texto, style: tit(size - 1.5, color: color, peso: FontWeight.w700, espaciado: 0.8)),
      );
}

/// Etiqueta con solo borde (PRUEBA / REAL).
class Insignia extends StatelessWidget {
  const Insignia(this.real, {super.key});
  final bool real;

  @override
  Widget build(BuildContext context) {
    final c = real ? C.rojo : C.azul;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: c.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(7), border: Border.all(color: c.withValues(alpha: 0.85))),
      child: Text(real ? 'REAL' : 'PRUEBA', style: tit(9.5, color: c, espaciado: 1)),
    );
  }
}

/// Boton con hover suave, degradado opcional y estado de carga.
class Boton extends StatefulWidget {
  const Boton(this.texto,
      {super.key, required this.onTap, this.color = C.tarjeta2, this.colorTexto = C.texto, this.alto = 38, this.size = 13,
      this.peso = FontWeight.w600, this.brillo = false, this.cargando = false, this.ancho, this.icono, this.relleno = 14});
  final String texto;
  final VoidCallback? onTap;
  final Color color;
  final Color colorTexto;
  final double alto;
  final double size;
  final FontWeight peso;
  final bool brillo;
  final bool cargando;
  final double? ancho;
  final IconData? icono;
  final double relleno;     // margen a izquierda y derecha del texto (las casillas de rejilla lo reducen)

  @override
  State<Boton> createState() => _BotonState();
}

/// Casillas en rejilla: [columnas] por fila, todas del mismo ancho (cada hijo recibe su ancho). Un Boton suelto dentro de un Wrap se
/// estira a todo el ancho y la lista queda en vertical.
class Rejilla extends StatelessWidget {
  const Rejilla({super.key, required this.hijos, this.columnas = 4, this.espacio = 6});
  final List<Widget Function(double ancho)> hijos;
  final int columnas;
  final double espacio;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, k) {
        final w = ((k.maxWidth - espacio * (columnas - 1)) / columnas).floorToDouble();
        return Wrap(spacing: espacio, runSpacing: espacio, children: [for (final h in hijos) h(w)]);
      });
}

class _BotonState extends State<Boton> {
  bool _sobre = false;
  bool _abajo = false;

  @override
  Widget build(BuildContext context) {
    final activo = widget.onTap != null && !widget.cargando;
    final base = activo ? widget.color : Color.alphaBlend(C.fondo.withValues(alpha: 0.55), widget.color);
    final claro = Color.lerp(base, Colors.white, _sobre && activo ? 0.10 : 0.0)!;
    final neon = widget.brillo && widget.color == C.verde;
    final grande = widget.alto >= 40;
    final tinta = neon && activo ? const Color(0xFF02140A) : widget.colorTexto;
    return MouseRegion(
      cursor: activo ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _sobre = true),
      onExit: (_) => setState(() => _sobre = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _abajo = true),
        onTapUp: (_) => setState(() => _abajo = false),
        onTapCancel: () => setState(() => _abajo = false),
        onTap: activo ? widget.onTap : null,
        child: AnimatedScale(
          scale: _abajo && activo ? 0.975 : 1.0,
          duration: const Duration(milliseconds: 90),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: widget.alto,
            width: widget.ancho,
            padding: EdgeInsets.symmetric(horizontal: widget.relleno),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.alto >= 44 ? 16 : 11),
              gradient: neon && activo
                  ? const LinearGradient(colors: [C.verde, C.verdeTxt])
                  : widget.brillo
                      ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(claro, Colors.white, 0.10)!, claro])
                      : null,
              color: widget.brillo ? null : claro,
              border: widget.color == C.tarjeta2 ? Border.all(color: C.borde) : null,
              boxShadow: widget.brillo && activo
                  ? [BoxShadow(color: widget.color.withValues(alpha: _sobre ? 0.45 : 0.28), blurRadius: _sobre ? 22 : 14, offset: const Offset(0, 4))]
                  : null,
            ),
            child: widget.cargando
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: widget.colorTexto))
                : grande
                    ? FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (widget.icono != null) ...[Icon(widget.icono, size: widget.size + 3, color: tinta), const SizedBox(width: 6)],
                          Text(widget.texto.toUpperCase(), style: tit(widget.size - 2.5, color: activo ? tinta : tinta.withValues(alpha: 0.45))),
                        ]),
                      )
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    if (widget.icono != null) ...[Icon(widget.icono, size: widget.size + 2, color: tinta), const SizedBox(width: 6)],
                    Flexible(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(widget.texto, style: st(widget.size, color: activo ? tinta : tinta.withValues(alpha: 0.45), peso: widget.peso)))),
                  ]),
          ),
        ),
      ),
    );
  }
}

/// Texto que se comporta como enlace.
/// Zona para arrastrar la ventana (la ventana no tiene barra de titulo). A diferencia de DragToMoveArea de window_manager,
/// el doble clic no hace nada: alli maximizaba el Sniper a toda la pantalla (pasaba con un doble clic sin querer).
class ArrastrarVentana extends StatelessWidget {
  const ArrastrarVentana({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => esMovil
      ? child // en el telefono no hay ventana que mover
      : GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (_) => windowManager.startDragging(),
          child: child,
        );
}

class Enlace extends StatefulWidget {
  const Enlace(this.texto, {super.key, required this.onTap, this.color = C.azul, this.size = 12, this.peso = FontWeight.w600});
  final String texto;
  final FontWeight peso;
  final VoidCallback onTap;
  final Color color;
  final double size;

  @override
  State<Enlace> createState() => _EnlaceState();
}

class _EnlaceState extends State<Enlace> {
  bool _s = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _s = true),
        onExit: (_) => setState(() => _s = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Text(widget.texto,
              style: st(widget.size, color: _s ? Color.lerp(widget.color, Colors.white, 0.3)! : widget.color, peso: widget.peso)),
        ),
      );
}

/// Interruptor verde.
class Interruptor extends StatelessWidget {
  const Interruptor(this.valor, this.onChanged, {super.key});
  final bool valor;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!valor),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 46,
            height: 26,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                color: valor ? C.verde : const Color(0xFF1C2B23),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: valor ? C.verdeTxt : C.borde),
                boxShadow: valor ? [BoxShadow(color: C.verdeTxt.withValues(alpha: 0.35), blurRadius: 10)] : null),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: valor ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 3, offset: const Offset(0, 1)),
                  ])),
            ),
          ),
        ),
      );
}

/// Campo de texto oscuro y redondeado.
class Campo extends StatelessWidget {
  const Campo(this.controller, {super.key, this.ancho, this.oculto = false, this.alDerecha = false, this.pista, this.onSubmitted, this.onChanged, this.keyboardType});
  final TextEditingController controller;
  final double? ancho;
  final bool oculto;
  final bool alDerecha;
  final String? pista;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: ancho,
        height: 34,
        child: TextField(
          controller: controller,
          obscureText: oculto,
          textAlign: alDerecha ? TextAlign.right : TextAlign.left,
          style: st(13),
          cursorColor: C.azul,
          onSubmitted: onSubmitted,
          onChanged: onChanged,
          keyboardType: keyboardType,
          decoration: InputDecoration(
            isDense: true,
            hintText: pista,
            hintStyle: st(12.5, color: C.tenue),
            filled: true,
            fillColor: C.panel,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.borde)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.verdeTxt)),
          ),
        ),
      );
}

/// Titulo de seccion en mayusculas.
Widget titulo(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 16, 0, 8),
      child: Row(children: [
        Container(
            width: 3,
            height: 13,
            decoration: BoxDecoration(
                color: C.verdeTxt, borderRadius: BorderRadius.circular(2), boxShadow: [BoxShadow(color: C.verdeTxt.withValues(alpha: 0.6), blurRadius: 8)])),
        const SizedBox(width: 8),
        Flexible(child: Text(t.toUpperCase(), style: tit(9.5, color: C.suave, peso: FontWeight.w700, espaciado: 1.6))),
      ]),
    );

/// Una fila etiqueta / valor con linea divisoria.
class FilaDato extends StatelessWidget {
  const FilaDato(this.etiqueta, this.valor, {super.key, this.colorValor = C.texto, this.nota, this.ultima = false, this.extra});
  final String etiqueta;
  final String valor;
  final Color colorValor;
  final String? nota;
  final bool ultima;
  final Widget? extra;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8.5, horizontal: 12),
        decoration: BoxDecoration(border: ultima ? null : const Border(bottom: BorderSide(color: C.borde))),
        child: Row(children: [
          Text(etiqueta, style: st(12.5, color: C.suave)),
          const SizedBox(width: 10),
          Expanded(
            child: extra ??
                Wrap(alignment: WrapAlignment.end, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                  if (nota != null && nota!.isNotEmpty) Text(nota!, style: st(10.5, color: C.tenue)),
                  Text(valor, textAlign: TextAlign.right, style: num_(13, color: colorValor)),
                ]),
          ),
        ]),
      );
}

void sonar() {
  SystemSound.play(SystemSoundType.alert);
  if (esMovil) HapticFeedback.heavyImpact(); // en el telefono ademas vibra
}

/// Fondo de las pantallas: brillo arriba y rejilla fina, como en la app del telefono.
class FondoNeon extends CustomPainter {
  const FondoNeon(this.real);
  final bool real;

  @override
  void paint(Canvas c, Size z) {
    c.drawRect(Offset.zero & z, Paint()..color = C.fondo);
    final tono = real ? C.verdeTxt : C.azul;
    final centro = Offset(z.width * 0.5, -z.width * 0.25);
    c.drawCircle(
        centro,
        z.width * 0.95,
        Paint()
          ..shader = RadialGradient(colors: [tono.withValues(alpha: 0.18), tono.withValues(alpha: 0.0)])
              .createShader(Rect.fromCircle(center: centro, radius: z.width * 0.95)));
    final g = Paint()
      ..color = C.verdeTxt.withValues(alpha: 0.04)
      ..strokeWidth = 1;
    for (var y = 0.0; y < z.height; y += 34) {
      c.drawLine(Offset(0, y), Offset(z.width, y), g);
    }
    for (var x = 0.0; x < z.width; x += 34) {
      c.drawLine(Offset(x, 0), Offset(x, z.height), g);
    }
  }

  @override
  bool shouldRepaint(FondoNeon o) => o.real != real;
}
