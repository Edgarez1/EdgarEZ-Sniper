// EdgarEZ Sniper · pantalla (Flutter). La logica vive en el motor (sniper/motor.py); esta ventana solo lo muestra y lo maneja.
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'api.dart';
import 'estado.dart';
import 'fondo.dart';
import 'hojas.dart';
import 'movil.dart';
import 'panel.dart';
import 'plataforma.dart';
import 'tema.dart';

const anchoPanel = 292.0;
const anchoHoja = 540.0;
const posPanel = Offset(24, 90); // donde vive el panel (arriba a la izquierda)
const altoPanelMax = 560.0; // alto maximo del panel; lo que no quepa se baja con la barra

/// En Windows la ventana de Flutter no deja pasar la transparencia (el logo salia en un cuadro negro), asi que la presentacion la
/// pinta el propio programa en una ventana aparte (windows/runner/presentacion.cpp) y esta ventana se queda oculta hasta que termina:
/// la muestra el programa, no este codigo.
final presentacionNativa = Platform.isWindows;

/// Mientras la ventana esta oculta no se le cambia el tamaño: en Windows eso dejaba el dibujo estirado y cortado al mostrarla.
bool ventanaVisible = !presentacionNativa;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (esMovil) {
    prepararFondo(); // avisos con la app cerrada (fondo.dart)
    runApp(const MovilApp()); // telefono: control remoto del motor de la PC (movil.dart)
    return;
  }
  await windowManager.ensureInitialized();
  final opciones = WindowOptions(
    size: presentacionNativa ? null : const Size(anchoPanel + 100, anchoPanel + 100), // tamaño de la presentacion; el panel lo reajusta al entrar
    backgroundColor: presentacionNativa ? C.panel : Colors.transparent, // la presentacion flota sin cuadro; el panel pinta su propio fondo
    titleBarStyle: TitleBarStyle.hidden,
    alwaysOnTop: true,
    title: 'Sniper',
  );
  await windowManager.waitUntilReadyToShow(opciones, () async {
    await windowManager.setAsFrameless();
    // En Linux una ventana "no redimensionable" no se deja achicar con setSize: al pasar de Grande a Pequeña quedaba el fondo del
    // tamaño grande ("sombra"). Sin marco no hay con que arrastrarla, asi que alli no hace falta bloquearla.
    if (!Platform.isLinux) await windowManager.setResizable(false);
    if (presentacionNativa) return; // ya esta en su esquina (24, 90) y la muestra el programa al terminar el logo
    // Presentacion: el logo grande en el centro de la pantalla (55 % del alto). Al entrar al panel vuelve a la esquina (24, 90).
    try {
      final d = await screenRetriever.getPrimaryDisplay();
      final area = d.visibleSize ?? d.size;
      final origen = d.visiblePosition ?? Offset.zero;
      final lado = (area.height * 0.55).clamp(300.0, 720.0).toDouble();
      await windowManager.setSize(Size(lado, lado));
      await windowManager.setPosition(Offset(origen.dx + (area.width - lado) / 2, origen.dy + (area.height - lado) / 2));
    } catch (_) {
      await windowManager.setPosition(posPanel);
    }
    await windowManager.show();
    await windowManager.focus();
  });
  final estado = SniperEstado(Motor(Motor.buscarCarpeta()))..iniciar();
  runApp(SniperApp(estado));
}

class SniperApp extends StatelessWidget {
  const SniperApp(this.s, {super.key});
  final SniperEstado s;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Sniper',
        debugShowCheckedModeBanner: false,
        theme: temaSniper(),
        home: presentacionNativa ? Raiz(s) : Presentacion(hijo: Raiz(s)),
      );
}

class Raiz extends StatefulWidget {
  const Raiz(this.s, {super.key});
  final SniperEstado s;

  @override
  State<Raiz> createState() => _RaizState();
}

class _RaizState extends State<Raiz> with WindowListener {
  final _k = GlobalKey();
  final _scroll = ScrollController();
  Size? _ultima;
  bool _cambiando = false;
  bool _tapar = false;
  double _altoMax = 840;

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

  /// La ventana toma el tamaño exacto de lo que muestra (panel solo, o panel + hoja).
  Future<void> _ajustarVentana() async {
    if (_cambiando || !ventanaVisible) return;
    final ctx = _k.currentContext;
    if (ctx == null) return;
    final s = ctx.size;
    if (s == null) return;
    final k = widget.s.escala;
    final obj = Size((s.width * k).ceilToDouble(), (s.height * k).ceilToDouble());
    final ant = _ultima;
    if (ant != null && (obj.width - ant.width).abs() < 1 && (obj.height - ant.height).abs() < 1) return;
    if (await windowManager.isMinimized()) {
      _ultima = null; // no se puede cambiar el tamaño ahora; se hace al restaurar
      return;
    }
    _ultima = obj;
    // Cambio chico (un renglon que crece): se ajusta directo. Cambio grande (tamaño, Solo Apuntar, abrir una hoja):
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

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.panel,
        body: ListenableBuilder(
          listenable: widget.s,
          builder: (context, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _ajustarVentana());
            final s = widget.s;
            return OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 0,
              minHeight: 0,
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              // Una sola pieza a la vez: el panel, o en su mismo lugar la hoja que se abra (Confirmar, Ajustes...).
              child: Opacity(
                opacity: _tapar ? 0 : 1,
                child: Transform.scale(
                scale: s.escala,
                alignment: Alignment.topLeft,
                // En Mediana y Pequeña el cuadro se achica, pero las letras se achican mucho menos (para que se lean bien).
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(math.pow(1 / s.escala, 0.85).toDouble())),
                  child: KeyedSubtree(
                key: _k,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  switchInCurve: Curves.easeOut,
                  layoutBuilder: (actual, _) => actual ?? const SizedBox.shrink(),
                  child: s.hoja == null
                      ? ConstrainedBox(
                          key: const ValueKey('panel'),
                          constraints: BoxConstraints(maxHeight: math.min(_altoMax / s.escala, altoPanelMax), minWidth: anchoPanel, maxWidth: anchoPanel),
                          // Si no cabe todo, el panel no crece mas: la cabecera queda fija y lo de abajo se desplaza.
                          child: PanelPrincipal(s, _scroll),
                        )
                      : ConstrainedBox(
                          key: ValueKey('hoja-${s.hoja!.tipo}'),
                          constraints: BoxConstraints(maxHeight: _altoMax / s.escala, minWidth: anchoHoja, maxWidth: anchoHoja),
                          child: hojaPara(s),
                        ),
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

/// Presentacion al abrir: el logo en grande unos segundos (se salta con un clic) y luego entra el panel.
/// El motor ya esta arrancando por detras, asi que no se pierde tiempo.
class Presentacion extends StatefulWidget {
  const Presentacion({super.key, required this.hijo});
  final Widget hijo;

  @override
  State<Presentacion> createState() => _PresentacionState();
}

class _PresentacionState extends State<Presentacion> {
  bool _visible = false;
  bool _listo = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 80), () => mounted ? setState(() => _visible = true) : null);
    Future.delayed(const Duration(milliseconds: 4000), _entrar); // 4 s
  }

  Future<void> _entrar() async {
    if (!mounted || _listo) return;
    _listo = true; // evita doble entrada (clic + temporizador)
    await windowManager.setPosition(posPanel); // de vuelta a la esquina; el panel ajusta el tamaño
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: _listo
            ? KeyedSubtree(key: const ValueKey('panel'), child: widget.hijo)
            : GestureDetector(
                key: const ValueKey('logo'),
                onTap: _entrar,
                child: ColoredBox(
                  color: Colors.transparent, // sin cuadro: solo el logo flotando
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: _visible ? 1 : 0,
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.easeOut,
                      child: AnimatedScale(
                        scale: _visible ? 1 : 0.92,
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutCubic,
                        child: Image.asset('assets/sniper_logo_marca.png', fit: BoxFit.contain), // logo sin fondo negro
                      ),
                    ),
                  ),
                ),
              ),
      );
}

/// Tema del Sniper (PC y telefono).
ThemeData temaSniper() => ThemeData(
  brightness: Brightness.dark,
  fontFamily: fuente,
  scaffoldBackgroundColor: C.fondo,
  colorScheme: const ColorScheme.dark(primary: C.azul, surface: C.panel),
  scrollbarTheme: ScrollbarThemeData(
    thumbColor: WidgetStateProperty.resolveWith((e) => e.contains(WidgetState.hovered) ? const Color(0xFF4C6556) : const Color(0xFF2B3A31)),
    radius: const Radius.circular(8),
    thickness: WidgetStateProperty.all(6),
  ),
  tooltipTheme: TooltipThemeData(
    decoration: BoxDecoration(color: C.tarjeta2, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.borde)),
    textStyle: st(11.5),
  ),
);
