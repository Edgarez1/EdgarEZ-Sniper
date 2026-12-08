// EdgarEZ Sniper · pantalla (Flutter). La logica vive en el motor (sniper/motor.py); esta ventana solo lo muestra y lo maneja.
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'api.dart';
import 'estado.dart';
import 'fondo.dart';
import 'movil.dart';
import 'plataforma.dart';
import 'tema.dart';
import 'ventana.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (esMovil) {
    prepararFondo(); // avisos con la app cerrada (fondo.dart)
    runApp(const MovilApp()); // telefono: control remoto del motor de la PC (movil.dart)
    return;
  }
  await windowManager.ensureInitialized();
  final opciones = WindowOptions(
    size: presentacionNativa ? null : const Size(392, 392), // tamaño de la presentacion; el panel lo reajusta al entrar
    backgroundColor: presentacionNativa ? C.fondo : Colors.transparent, // la presentacion flota sin cuadro; el panel pinta su propio fondo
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
