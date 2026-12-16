// Ventana de la PC en tamaño Grande: el mismo estilo de la app del telefono, con sus mismas piezas (movil_ui.dart).
part of 'movil_ui.dart';

const anchoPC = 360.0, altoPC = 724.0, altoMiniPC = 128.0;

/// La pestaña elegida se recuerda al volver de Confirmar, Ajustes, etc.
int pestanaPC = 0;

/// El fondo (rejilla y franja que baja) va con la mira: se mueve mientras el grafico abierto espera su señal o mientras lee
/// (o siempre, si se elige en Ajustes) y se queda quieto si no, a pocos cuadros para no gastar.
/// Los puntos laten con el mouse encima, mientras lee y unos segundos al llegar una señal nueva.
mixin _Vida<T extends StatefulWidget> on TickerProviderStateMixin<T> {
  late final fondo = AnimationController(vsync: this, duration: const Duration(seconds: 14));
  final mira = ValueNotifier<double>(0.82);
  Timer? _giro;
  late final pulso = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  SniperEstado get s;
  bool _sobre = false;
  int _resta = 6; // segundos que le quedan de movimiento sin el mouse encima
  Set<String>? _vistas;
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_resta > 0) _resta--;
      latir();
    });
    latir();
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _giro?.cancel();
    fondo.dispose();
    mira.dispose();
    pulso.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant T anterior) {
    super.didUpdateWidget(anterior);
    latir();
  }

  void encima(bool v) {
    _sobre = v;
    latir();
  }

  void latir() {
    if (!mounted) return;
    final sen = ((s.e?['escaner'] as Map?)?['senales'] as List?) ?? const [];
    final claves = {for (final x in sen) '${(x as Map)['sim']} ${x['tf']} ${x['lado']}'};
    if (_vistas != null && claves.difference(_vistas!).isNotEmpty) _resta = 20;
    if (s.e != null) _vistas = claves;
    final vivo = _sobre || s.apuntando || _resta > 0;
    if (_debeGirar(s)) {
      _giro ??= Timer.periodic(const Duration(milliseconds: 80), (_) {
        mira.value = (mira.value + (s.apuntando ? 80 / 700 : 80 / 3200)) % 1;
        fondo.value = (fondo.value + 80 / 14000) % 1;
      });
    } else {
      _giro?.cancel();
      _giro = null;
    }
    if (vivo && !pulso.isAnimating) {
      pulso.repeat(reverse: true);
    } else if (!vivo && pulso.isAnimating) {
      pulso.stop();
    }
  }
}

/// Botoncito de ventana (cerrar, minimizar, ajustes...).
Widget _boton(IconData i, String ayuda, VoidCallback? f, {Color color = N.suave, double tam = 13}) => Tooltip(
      message: ayuda,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: f,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4), child: Icon(i, size: tam, color: color)),
        ),
      ),
    );

/// Texto que se toca (apagar, encender, conectar...).
Widget _enlace(String t, VoidCallback f, {Color color = N.cian, double size = 9.5}) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: f,
        child: Padding(padding: const EdgeInsets.only(left: 6), child: Text(t, style: inter(size, color: color, peso: FontWeight.w700))),
      ),
    );

Widget _pulsar(VoidCallback f, Widget w) => MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: f, child: w));

void _modoMini(SniperEstado s) {
  s.compacto = !s.compacto;
  s.abrir(s.hoja);
}

void _ajustes(SniperEstado s) => s.abrir(Hoja('ajustes'));

class VentanaPC extends StatefulWidget {
  const VentanaPC(this.s, {super.key, this.onMin, this.tabInicial});
  final SniperEstado s;
  final VoidCallback? onMin;
  final int? tabInicial;
  @override
  State<VentanaPC> createState() => _VentanaPCState();
}

class _VentanaPCState extends State<VentanaPC> with TickerProviderStateMixin, _Vida {
  late int _tab = widget.tabInicial ?? pestanaPC;

  @override
  SniperEstado get s => widget.s;

  void _ir(int i) => setState(() => _tab = pestanaPC = i);

  @override
  Widget build(BuildContext context) {
    final e = s.e;
    final listo = s.conectado && e != null;
    final sen = ((e?['escaner'] as Map?)?['senales'] as List?) ?? const [];
    final pos = (e?['posiciones'] as List?) ?? const [];
    return MouseRegion(
      onEnter: (_) => encima(true),
      onExit: (_) => encima(false),
      child: Material(
        color: N.fondo,
        child: Stack(children: [
          Positioned.fill(child: _Fondo(fondo, real: s.real, baja: _vaAbajo(s))),
          Column(children: [
            _franja(),
            if (s.compacto)
              Expanded(child: _Mini(s, mira, pulso))
            else ...[
              ArrastrarVentana(child: _cabecera(listo)),
              Expanded(
                child: ScrollConfiguration(
                  behavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
                  child: !listo
                      ? _Esperando(s)
                      : IndexedStack(index: _tab, children: [_comando(e, sen, pos), _Senales(s, pulso), _Posiciones(s, alCerrarTodas: () => cerrarTodas(s)), _Actividad(s)]),
                ),
              ),
              _BarraInferior(_tab, _ir, senales: sen.length, posiciones: pos.length),
            ],
          ]),
        ]),
      ),
    );
  }

  Widget _franja() => SizedBox(
        height: 22,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Expanded(child: ArrastrarVentana(child: SizedBox.expand())),
          _boton(Icons.remove_rounded, 'Minimizar', widget.onMin),
          _boton(s.compacto ? Icons.open_in_full_rounded : Icons.close_fullscreen_rounded, s.compacto ? 'Mostrar todo' : 'Modo mini', () => _modoMini(s)),
          _boton(Icons.close_rounded, 'Cerrar', () => preguntarCierre(s), color: N.rojo),
          const SizedBox(width: 6),
        ]),
      );

  Widget _cabecera(bool listo) => Container(
        color: Colors.transparent,
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: N.verde.withValues(alpha: 0.7), width: 1.4),
              boxShadow: [BoxShadow(color: N.verde.withValues(alpha: 0.35), blurRadius: 14)],
            ),
            child: ClipOval(child: Image.asset('assets/sniper_logo.png', fit: BoxFit.cover)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ShaderMask(
                shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFE9FFF3), N.verde]).createShader(r),
                child: Text('SNIPER', style: orb(18, peso: FontWeight.w900, esp: 3.5)),
              ),
              Row(children: [
                _Punto(pulso, listo ? N.verde : N.ambar, tam: 6),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(listo ? 'MOTOR ACTIVO · EdgarEZ' : 'CONECTANDO...',
                      overflow: TextOverflow.ellipsis, style: orb(7.8, color: listo ? N.verde : N.ambar, esp: 1.2)),
                ),
              ]),
            ]),
          ),
          _Insignia(s.real ? 'REAL' : 'PRUEBA', s.real ? N.rojo : N.cian, relleno: true, size: 10),
          IconButton(onPressed: () => _ajustes(s), tooltip: 'Ajustes', icon: const Icon(Icons.tune_rounded, color: N.suave, size: 21)),
        ]),
      );

  Widget _comando(Map e, List sen, List pos) {
    final x = e['escaner'] as Map? ?? {};
    final tv = e['tv'] as Map? ?? {};
    final indicador = '${tv['indicador'] ?? ''}';
    final avisos = problemas(e).where((a) => a.$1 != tv['flash']).toList(); // el mensaje del momento ya lo muestran los sensores
    return ListView(padding: const EdgeInsets.fromLTRB(14, 2, 14, 14), children: [
      _SaldoPC(s),
      const SizedBox(height: 12),
      _flancos(RadarTv.de(s), MouseRegion(cursor: SystemMouseCursors.click, child: SizedBox(width: 176, height: 176, child: FittedBox(child: _Mira(s, mira, sen)))), 13),
      const SizedBox(height: 10),
      _Sensores(s, pulso, rotuloTv: 'TV'),
      for (final (t, grave) in avisos)
        Padding(padding: const EdgeInsets.only(top: 8), child: Text(t, style: inter(11.5, color: grave ? N.rojo : N.ambar, peso: FontWeight.w600))),
      if (tv['estado'] == 'sin_conectar' || x['activo'] != true)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (tv['estado'] == 'sin_conectar') _enlace('Conectar TradingView', () => s.post('/tv', {'accion': 'conectar'}), size: 11.5),
            if (x['activo'] != true) _enlace('Encender escaner', () => s.post('/ajustes', {'escaner': true}), size: 11.5),
          ]),
        ),
      _Etiqueta('SEÑALES', derecha: sen.isEmpty ? null : _VerTodo(() => _ir(1))),
      if (sen.isEmpty)
        const _Vacio(Icons.radar, 'Sin señales confirmadas', 'El escaner sigue revisando las monedas.')
      else
        for (final y in sen.take(3)) Padding(padding: const EdgeInsets.only(bottom: 9), child: _TarjetaSenal(s, y as Map, pulso)),
      _Etiqueta('AUTOMATICO'),
      _Auto(s),
      _Etiqueta('POSICIONES', derecha: pos.isEmpty ? null : _VerTodo(() => _ir(2))),
      if (pos.isEmpty)
        const _Vacio(Icons.shield_moon_outlined, 'Sin posiciones abiertas', 'Cuando entre a una operacion la vera aqui con su SL, BE y TP.')
      else
        for (final p in pos) Padding(padding: const EdgeInsets.only(bottom: 10), child: _TarjetaPosicion(s, p as Map)),
      const SizedBox(height: 8),
      Text(textoTv(e), style: inter(10.5, color: N.tenue)),
      if (indicador.isNotEmpty) Text(indicador, style: inter(10.5, color: N.tenue)),
    ]);
  }
}

/// Mientras no contesta el motor.
class _Esperando extends StatelessWidget {
  const _Esperando(this.s);
  final SniperEstado s;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: N.ambar)),
            const SizedBox(height: 12),
            Text(textoConectando(s), textAlign: TextAlign.center, style: inter(11.5, color: N.ambar)),
          ]),
        ),
      );
}

/// Saldo mas bajo que el del telefono, para que las señales se vean sin bajar.
class _SaldoPC extends StatelessWidget {
  const _SaldoPC(this.s);
  final SniperEstado s;

  Widget _dato(String t, String v, Color c) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t, style: orb(7.2, color: N.tenue, esp: 1.2)),
          const SizedBox(height: 3),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, style: mono(13.5, color: c, peso: FontWeight.w700))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final e = s.e!;
    final saldo = (e['saldo'] as num?)?.toDouble();
    final hoy = -(((e['auto'] as Map?)?['perdida'] as num?)?.toDouble() ?? 0);
    final r = e['resumen'] as Map?;
    return Cristal(
      fuerte: true,
      padding: const EdgeInsets.fromLTRB(16, 11, 16, 11),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('\$', style: mono(18, color: N.verde, sombra: brillo(N.verde))),
          const SizedBox(width: 3),
          Text(saldo?.toStringAsFixed(2) ?? '—', style: mono(30, peso: FontWeight.w800, sombra: brillo(N.verde, 18))),
          const Spacer(),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('SALDO', style: orb(8, color: N.suave, esp: 2)),
            const SizedBox(height: 2),
            Text('BITUNIX · USDT', style: orb(7, color: N.tenue, esp: 1.2)),
          ]),
        ]),
        const SizedBox(height: 7),
        Container(height: 1, color: N.linea),
        const SizedBox(height: 7),
        Row(children: [
          _dato('NO REALIZADO', r == null ? '—' : '${(r['total'] as List)[0]}', r == null ? N.suave : _tono('${(r['total'] as List)[1]}')),
          _dato('HOY AUTO', '${hoy >= 0 ? '+' : '-'}\$${hoy.abs().toStringAsFixed(2)}', hoy >= 0 ? N.verde : N.rojo),
          _dato('VIGILANDO', '${e['vigilando'] ?? 0}', N.cian),
        ]),
      ]),
    );
  }
}

/// Modo mini del tamaño Grande: la mira para apuntar y lo justo (saldo, abiertas y la señal mas nueva).
class _Mini extends StatelessWidget {
  const _Mini(this.s, this.mira, this.pulso);
  final SniperEstado s;
  final ValueListenable<double> mira;
  final Animation<double> pulso;

  @override
  Widget build(BuildContext context) {
    final e = s.e;
    final sen = ((e?['escaner'] as Map?)?['senales'] as List?) ?? const [];
    final abiertas = ((e?['posiciones'] as List?) ?? const []).length;
    final saldo = (e?['saldo'] as num?)?.toDouble();
    final x = sen.isEmpty ? null : sen.first as Map;
    final c = x?['lado'] == 'LONG' ? N.verde : N.rojo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Row(children: [
        MouseRegion(cursor: SystemMouseCursors.click, child: SizedBox(width: 96, height: 96, child: FittedBox(child: _Mira(s, mira, sen)))),
        const SizedBox(width: 14),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('\$${saldo?.toStringAsFixed(2) ?? '—'}', style: mono(21, peso: FontWeight.w800, sombra: brillo(N.verde))),
              const Spacer(),
              _Insignia(s.real ? 'REAL' : 'PRUEBA', s.real ? N.rojo : N.cian, relleno: true, size: 8.5),
            ]),
            const SizedBox(height: 3),
            Text(s.conectado ? '$abiertas abiertas · ${sen.length} señales' : textoConectando(s), style: inter(11, color: N.suave)),
            const SizedBox(height: 7),
            if (x != null)
              _pulsar(
                () => verSenal(s, x),
                Row(children: [
                  _Punto(pulso, N.ambar, tam: 7),
                  const SizedBox(width: 7),
                  Text('${x['sim']}'.replaceAll('USDT', ''), style: orb(11.5, peso: FontWeight.w800)),
                  const SizedBox(width: 7),
                  _Insignia('${x['lado']} ${x['tf']}', c, relleno: true, size: 7.5),
                  const Spacer(),
                  Text('VER ›', style: orb(8.5, color: c)),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }
}
