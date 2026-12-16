// La ventana de la PC: muestra el panel (compacto o grande) o, en su mismo lugar, la pantalla que se abra, y toma su tamaño exacto.
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'estado.dart';
import 'hojas.dart';
import 'movil_ui.dart';
import 'tema.dart';

const posPanel = Offset(24, 90); // donde vive el panel (arriba a la izquierda)
const anchoHojaAncha = 540.0; // Ajustes y Entrada manual
const anchoHojaAngosta = 430.0; // Confirmar, Resultado, señal y avisos

/// En Windows la ventana de Flutter no deja pasar la transparencia (el logo salia en un cuadro negro), asi que la presentacion la
/// pinta el propio programa en una ventana aparte (windows/runner/presentacion.cpp) y esta ventana se queda oculta hasta que termina:
/// la muestra el programa, no este codigo.
final presentacionNativa = Platform.isWindows;

/// Mientras la ventana esta oculta no se le cambia el tamaño: en Windows eso dejaba el dibujo estirado y cortado al mostrarla.
bool ventanaVisible = !presentacionNativa;

class Raiz extends StatefulWidget {
  const Raiz(this.s, {super.key});
  final SniperEstado s;

  @override
  State<Raiz> createState() => _RaizState();
}

class _RaizState extends State<Raiz> with WindowListener {
  final _k = GlobalKey();
  Size? _ultima;
  bool _cambiando = false;
  bool _tapar = false;
  double _altoMax = 840;
  double _escala = 1; // la que se esta aplicando a lo que se ve

  // Minimizada, Windows no aplica los cambios de tamaño: al restaurarla se vuelve a ajustar al contenido.
  void _reajustar() {
    _ultima = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _ajustarVentana());
  }

  @override
  void onWindowRestore() => _reajustar();

  // El Sniper nunca va a pantalla completa (un doble clic de Windows en la zona de arrastre podria maximizarlo): vuelve a su tamaño.
  @override
  void onWindowMaximize() {
    windowManager.unmaximize();
    _reajustar();
  }

  @override
  void onWindowFocus() => _reajustar();

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    if (!ventanaVisible) _esperarVentana();
    screenRetriever.getPrimaryDisplay().then((d) {
      final h = (d.visibleSize ?? d.size).height;
      if (mounted) setState(() => _altoMax = h - 110);
    });
  }

  /// Windows: espera a que el programa muestre la ventana (al terminar el logo) y entonces la ajusta al panel.
  Future<void> _esperarVentana() async {
    while (mounted && !ventanaVisible) {
      await Future.delayed(const Duration(milliseconds: 30));
      try {
        ventanaVisible = await windowManager.isVisible();
      } catch (_) {}
    }
    if (mounted) _reajustar();
  }

  /// La ventana toma el tamaño exacto de lo que muestra.
  Future<void> _ajustarVentana() async {
    if (_cambiando || !ventanaVisible) return;
    final ctx = _k.currentContext;
    if (ctx == null) return;
    final s = ctx.size;
    if (s == null) return;
    final k = _escala;
    final obj = Size((s.width * k).ceilToDouble(), (s.height * k).ceilToDouble());
    final ant = _ultima;
    if (ant != null && (obj.width - ant.width).abs() < 1 && (obj.height - ant.height).abs() < 1) return;
    if (await windowManager.isMinimized()) {
      _ultima = null; // no se puede cambiar el tamaño ahora; se hace al restaurar
      return;
    }
    _ultima = obj;
    // Cambio chico (un renglon que crece): se ajusta directo. Cambio grande (tamaño, modo mini, abrir una pantalla):
    // Windows estiraria el dibujo viejo hasta que Flutter pinte el nuevo, asi que se tapa con el fondo liso mientras tanto.
    final grande = ant != null && ((obj.width - ant.width).abs() >= 40 || (obj.height - ant.height).abs() >= 40);
    if (!grande) {
      windowManager.setSize(obj);
      return;
    }
    _cambiando = true;
    setState(() => _tapar = true);
    await Future.delayed(const Duration(milliseconds: 50));
    await windowManager.setSize(obj);
    await Future.delayed(const Duration(milliseconds: 100));
    if (!mounted) return;
    setState(() => _tapar = false);
    _cambiando = false;
    WidgetsBinding.instance.addPostFrameCallback((_) => _ajustarVentana());
  }

  /// El panel segun el tamaño elegido en Ajustes > Pantalla: Pequeña y Mediana usan la version compacta; Grande, la del telefono.
  (Widget, double, double) _panel(SniperEstado s) {
    void minimizar() => windowManager.minimize();
    if (s.escala > 0.95) {
      final alto = s.compacto ? altoMiniPC : math.min(altoPC, _altoMax);
      return (
        SizedBox(key: const ValueKey('grande'), width: anchoPC, height: alto, child: VentanaPC(s, onMin: minimizar)),
        1.0,
        1.08,
      );
    }
    return (
      SizedBox(key: const ValueKey('compacta'), width: anchoC, height: s.compacto ? altoMiniC : altoCompacta(s), child: VentanaCompacta(s, onMin: minimizar)),
      s.escala > 0.8 ? 1.2 : 1.0,
      1.0,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.fondo,
        body: ListenableBuilder(
          listenable: widget.s,
          builder: (context, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _ajustarVentana());
            final s = widget.s;
            final Widget hijo;
            final double letra;
            if (s.hoja == null) {
              final (w, escala, tam) = _panel(s);
              hijo = w;
              _escala = escala;
              letra = tam;
            } else {
              final ancho = s.hoja!.tipo == 'ajustes' || s.hoja!.tipo == 'manual' ? anchoHojaAncha : anchoHojaAngosta;
              _escala = s.escala;
              // En Mediana y Pequeña la pantalla se achica, pero las letras se achican mucho menos (para que se lean bien).
              letra = math.pow(1 / s.escala, 0.85).toDouble();
              hijo = ConstrainedBox(
                key: ValueKey('hoja-${s.hoja!.tipo}'),
                constraints: BoxConstraints(maxHeight: _altoMax / s.escala, minWidth: ancho, maxWidth: ancho),
                child: hojaPara(s),
              );
            }
            return OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 0,
              minHeight: 0,
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              // Una sola pieza a la vez: el panel, o en su mismo lugar la pantalla que se abra (Confirmar, Ajustes...).
              // La escala va por fuera: con Opacity fuera, en Mediana los toques mas alla del tamaño sin agrandar se perdian.
              child: Transform.scale(
                scale: _escala,
                alignment: Alignment.topLeft,
                child: Opacity(
                  opacity: _tapar ? 0 : 1,
                  child: MediaQuery(
                    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(letra)),
                    child: KeyedSubtree(
                      key: _k,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 160),
                        switchInCurve: Curves.easeOut,
                        layoutBuilder: (actual, _) => actual ?? const SizedBox.shrink(),
                        child: hijo,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
}
