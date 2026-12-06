// App del telefono (Android): control remoto del Sniper de la PC por Tailscale (red privada cifrada).
// El motor, las claves de Bitunix y TradingView se quedan en la PC; el telefono solo ve y manda lo mismo que la ventana del Sniper.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';

import 'api.dart';
import 'estado.dart';
import 'fondo.dart';
import 'hojas.dart';
import 'main.dart' show temaSniper;
import 'movil_ui.dart';
import 'plataforma.dart';
import 'tema.dart';

/// Datos del emparejamiento (direccion de la PC en Tailscale y la llave del telefono), en la carpeta privada de la app.
class Emparejado {
  Emparejado(this.host, this.puerto, this.token);
  final String host;
  final int puerto;
  final String token;

  static Future<File> _archivo() async => File('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}emparejado.json');

  static Future<Emparejado?> leer() async {
    try {
      final d = jsonDecode(await (await _archivo()).readAsString()) as Map;
      return Emparejado('${d['host']}', (d['puerto'] as num).toInt(), '${d['token']}');
    } catch (_) {
      return null;
    }
  }

  Future<void> guardar() async => (await _archivo()).writeAsString(jsonEncode({'host': host, 'puerto': puerto, 'token': token}));

  static Future<void> borrar() async {
    try {
      await (await _archivo()).delete();
    } catch (_) {}
  }

  /// El codigo QR del Sniper de la PC: ezsniper://100.x.y.z:8791/LLAVE
  static Emparejado? deCodigo(String txt) {
    final u = Uri.tryParse(txt.trim());
    if (u == null || u.scheme != 'ezsniper' || u.host.isEmpty || !u.hasPort) return null;
    final tok = u.path.replaceAll('/', '');
    if (tok.length < 20) return null;
    return Emparejado(u.host, u.port, tok);
  }
}

class MovilApp extends StatefulWidget {
  const MovilApp({super.key});
  @override
  State<MovilApp> createState() => _MovilAppState();
}

class _MovilAppState extends State<MovilApp> {
  bool _cargando = true;
  SniperEstado? _s;

  @override
  void initState() {
    super.initState();
    alDesvincular = _desvincular;
    Emparejado.leer().then((e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        if (e != null) _s = _estado(e);
      });
    });
  }

  SniperEstado _estado(Emparejado e) {
    // el servicio en segundo plano sigue avisando aunque se cierre la app
    WidgetsBinding.instance.addPostFrameCallback((_) => arrancarFondo(e.host, e.puerto, e.token));
    return SniperEstado(Motor.remoto(e.host, e.puerto, e.token))..iniciar();
  }

  Future<void> _desvincular() async {
    await pararFondo();
    await Emparejado.borrar();
    _s?.dispose();
    if (mounted) setState(() => _s = null);
  }

  /// Prueba la llave contra la PC antes de guardarla. Devuelve el error, o null si quedo emparejado.
  Future<String?> _emparejar(Emparejado e) async {
    final m = Motor.remoto(e.host, e.puerto, e.token);
    final r = await m.get('/estado?desde=0');
    if (r == null) {
      return m.rechazado
          ? 'La PC no acepto esta llave. Muestre el codigo QR de nuevo en el Sniper de la PC y vuelva a escanearlo.'
          : 'No pude hablar con la PC (${e.host}). Revise que la PC este prendida con el Sniper abierto y que Tailscale este conectado en la PC y en este telefono.';
    }
    await e.guardar();
    if (mounted) setState(() => _s = _estado(e));
    return null;
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Sniper',
        debugShowCheckedModeBanner: false,
        theme: temaSniper(),
        home: _cargando
            ? const Scaffold(backgroundColor: C.panel)
            : _s == null
                ? PantallaEmparejar(_emparejar)
                : RaizMovil(_s!, key: ObjectKey(_s)),
      );
}

/// Primera vez: explica los pasos y escanea el codigo QR de la PC.
class PantallaEmparejar extends StatefulWidget {
  const PantallaEmparejar(this.emparejar, {super.key});
  final Future<String?> Function(Emparejado) emparejar;
  @override
  State<PantallaEmparejar> createState() => _PantallaEmparejarState();
}

class _PantallaEmparejarState extends State<PantallaEmparejar> {
  String? _error;
  bool _probando = false;

  Future<void> _escanear() async {
    final txt = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _Escaner()));
    if (txt == null || !mounted) return;
    final e = Emparejado.deCodigo(txt);
    if (e == null) {
      setState(() => _error = 'Ese codigo no es del Sniper. Escanee el que aparece en la PC, en Ajustes > Telefono.');
      return;
    }
    setState(() {
      _probando = true;
      _error = null;
    });
    final err = await widget.emparejar(e);
    if (mounted) {
      setState(() {
        _probando = false;
        _error = err;
      });
    }
  }

  Widget _paso(String n, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: C.tarjeta2, shape: BoxShape.circle, border: Border.all(color: C.borde)),
            child: Text(n, style: st(12, peso: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(t, style: st(14, color: C.suave))),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.panel,
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(22, 26, 22, 22), children: [
            Center(child: Image.asset('assets/sniper_logo_marca.png', height: 150)),
            const SizedBox(height: 18),
            Text('Vincular con la PC', style: st(20, peso: FontWeight.w800)),
            const SizedBox(height: 14),
            _paso('1', 'Instale Tailscale en la PC y en este telefono y entre con la MISMA cuenta en los dos.'),
            _paso('2', 'En el Sniper de la PC: Ajustes > Telefono > encienda "Permitir manejar el Sniper desde mi telefono".'),
            _paso('3', 'Pulse "Mostrar codigo QR" en la PC y escaneelo con el boton de abajo.'),
            const SizedBox(height: 14),
            Boton(_probando ? 'Probando la conexion...' : 'Escanear codigo QR',
                onTap: _probando ? null : _escanear,
                cargando: _probando,
                color: C.verde,
                colorTexto: Colors.white,
                alto: 52,
                size: 17,
                peso: FontWeight.w800,
                brillo: true),
            if (_error != null) ...[const SizedBox(height: 14), Text(_error!, style: st(13.5, color: C.rojo))],
            const SizedBox(height: 22),
            Text('Las claves de Bitunix nunca pasan a este telefono: se quedan en la PC.', style: st(12, color: C.tenue)),
          ]),
        ),
      );
}

class _Escaner extends StatefulWidget {
  const _Escaner();
  @override
  State<_Escaner> createState() => _EscanerState();
}

class _EscanerState extends State<_Escaner> {
  bool _listo = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: C.panel, title: Text('Escanee el codigo de la PC', style: st(15, peso: FontWeight.w700))),
        body: MobileScanner(
          onDetect: (cap) {
            if (_listo) return;
            for (final b in cap.barcodes) {
              final v = b.rawValue;
              if (v != null && v.startsWith('ezsniper://')) {
                _listo = true;
                Navigator.of(context).pop(v);
                return;
              }
            }
          },
        ),
      );
}

/// Pantalla principal en el telefono: el mismo panel de la PC a lo ancho; las hojas (Confirmar, Ajustes...) a pantalla completa.
class RaizMovil extends StatefulWidget {
  const RaizMovil(this.s, {super.key});
  final SniperEstado s;
  @override
  State<RaizMovil> createState() => _RaizMovilState();
}

class _RaizMovilState extends State<RaizMovil> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.resumed) {
      widget.s.reanudar();
    } else if (st == AppLifecycleState.paused || st == AppLifecycleState.hidden) {
      widget.s.pausar();
    }
  }

  Widget _rechazado() => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.link_off, size: 48, color: C.ambar),
          const SizedBox(height: 14),
          Text('La PC cambio la llave del telefono', textAlign: TextAlign.center, style: st(17, peso: FontWeight.w700)),
          const SizedBox(height: 8),
          Text('Vuelva a vincular este telefono escaneando el codigo QR del Sniper de la PC.',
              textAlign: TextAlign.center, style: st(13.5, color: C.suave)),
          const SizedBox(height: 18),
          Boton('Vincular de nuevo', onTap: () => alDesvincular?.call(), color: C.azulBtn, colorTexto: Colors.white, alto: 46, brillo: true),
        ]),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.s,
        builder: (context, _) {
          final s = widget.s;
          return PopScope(
            canPop: s.hoja == null, // atras: primero cierra la hoja abierta
            onPopInvokedWithResult: (hecho, _) {
              if (!hecho) s.abrir(null);
            },
            child: s.motor.rechazado
                ? Scaffold(backgroundColor: C.panel, body: SafeArea(child: _rechazado()))
                : Stack(children: [
                    // el centro de mando siempre debajo; las hojas (Confirmar, Ajustes...) suben encima a pantalla completa
                    // el centro de mando tiene su propio tamaño de letra: con la letra grande del sistema se partian los textos
                    Positioned.fill(child: AnchoDiseno(child: CentroMando(s))),
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        switchInCurve: Curves.easeOutCubic,
                        transitionBuilder: (w, a) => SlideTransition(
                          position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(a),
                          child: FadeTransition(opacity: a, child: w),
                        ),
                        child: s.hoja == null
                            ? const SizedBox.shrink(key: ValueKey('nada'))
                            : Material(
                                key: ValueKey('hoja-${s.hoja!.tipo}-${identityHashCode(s.hoja)}'),
                                color: C.panel,
                                child: SafeArea(child: AnchoDiseno(child: hojaPara(s))),
                              ),
                      ),
                    ),
                  ]),
          );
        },
      );
}


/// La app se diseña para un ancho de 392 puntos. Con el "zoom de pantalla" del telefono al maximo quedan solo ~320 y se
/// desbordaban los textos: entonces se dibuja a 392 y se achica entera para que quepa (y sin la letra grande del sistema).
class AnchoDiseno extends StatelessWidget {
  const AnchoDiseno({super.key, required this.child, this.ancho = 392});
  final Widget child;
  final double ancho;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final mq = MediaQuery.of(context);
        final k = c.maxWidth < ancho ? c.maxWidth / ancho : 1.0;
        final w = c.maxWidth / k, h = c.maxHeight / k;
        return FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: w,
            height: h,
            child: MediaQuery(
              data: mq.copyWith(
                size: Size(w, h),
                textScaler: TextScaler.noScaling,
                padding: mq.padding / k,
                viewPadding: mq.viewPadding / k,
                viewInsets: mq.viewInsets / k,
              ),
              child: child,
            ),
          ),
        );
      });
}
