// Ventana compacta (Pequeña y Mediana), la de usar encima del grafico: el estilo del telefono acomodado para poco espacio.
part of 'movil_ui.dart';

const anchoC = 208.0, altoC = 366.0, altoMiniC = 64.0;

/// Con posiciones abiertas la ventana se alarga un poco, para que quepan bajo las señales sin tapar la mira.
double altoCompacta(SniperEstado s) => ((s.e?['posiciones'] as List?)?.isNotEmpty ?? false) ? altoC + 68 : altoC;

Widget _marco(Widget child, {Color acento = N.verde, EdgeInsets padding = const EdgeInsets.fromLTRB(9, 6, 9, 6)}) => Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: acento.withValues(alpha: 0.38)),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [acento.withValues(alpha: 0.10), const Color(0xF0070D0A)]),
      ),
      child: child,
    );

class VentanaCompacta extends StatefulWidget {
  const VentanaCompacta(this.s, {super.key, this.onMin, this.tabInicial});
  final SniperEstado s;
  final VoidCallback? onMin;
  final int? tabInicial;
  @override
  State<VentanaCompacta> createState() => _VentanaCompactaState();
}

class _VentanaCompactaState extends State<VentanaCompacta> with TickerProviderStateMixin, _Vida {
  late int _tab = widget.tabInicial ?? pestanaPC;
  final _scrollPos = ScrollController();

  @override
  void dispose() {
    _scrollPos.dispose();
    super.dispose();
  }

  @override
  SniperEstado get s => widget.s;
  bool get _listo => s.conectado && s.e != null;
  List get _sen => ((s.e?['escaner'] as Map?)?['senales'] as List?) ?? const [];
  List get _pos => (s.e?['posiciones'] as List?) ?? const [];

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => encima(true),
        onExit: (_) => encima(false),
        child: Material(
          color: N.fondo,
          child: Stack(children: [
            Positioned.fill(child: _Fondo(fondo, real: s.real, baja: _vaAbajo(s))),
            if (s.compacto)
              _mini()
            else
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _franja(),
                if (_listo) Padding(padding: const EdgeInsets.fromLTRB(7, 0, 7, 4), child: _saldo()),
                Expanded(
                  child: ScrollConfiguration(
                    behavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
                    child: !_listo ? _Esperando(s) : IndexedStack(index: _tab, children: [_comando(), _senales(), _posiciones(), _actividad()]),
                  ),
                ),
                _barra(),
              ]),
          ]),
        ),
      );

  Widget _franja() => SizedBox(
        height: 26,
        child: Row(children: [
          Expanded(
            child: ArrastrarVentana(
              child: Container(
                color: Colors.transparent,
                padding: const EdgeInsets.only(left: 9),
                child: Row(children: [
                  ClipOval(child: Image.asset('assets/sniper_logo.png', width: 17, height: 17, fit: BoxFit.cover)),
                  const SizedBox(width: 6),
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFE9FFF3), N.verde]).createShader(r),
                    child: Text('SNIPER', style: orb(11.5, peso: FontWeight.w900, esp: 2)),
                  ),
                  const SizedBox(width: 5),
                  _Punto(pulso, _listo ? N.verde : N.ambar, tam: 5),
                ]),
              ),
            ),
          ),
          _boton(Icons.tune_rounded, 'Ajustes', () => _ajustes(s)),
          _boton(Icons.remove_rounded, 'Minimizar', widget.onMin),
          _boton(Icons.close_fullscreen_rounded, 'Modo mini', () => _modoMini(s), tam: 11),
          _boton(Icons.close_rounded, 'Cerrar', () => preguntarCierre(s), color: N.rojo),
          const SizedBox(width: 3),
        ]),
      );

  Widget _saldo() {
    final saldo = (s.e!['saldo'] as num?)?.toDouble();
    final r = s.e!['resumen'] as Map?;
    return _marco(Row(children: [
      Text('\$${saldo?.toStringAsFixed(2) ?? '—'}', style: mono(17, peso: FontWeight.w800, sombra: brillo(N.verde, 12))),
      const SizedBox(width: 6),
      Expanded(
        child: r == null
            ? const SizedBox.shrink()
            : FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('${(r['total'] as List)[0]}', style: mono(10.5, color: _tono('${(r['total'] as List)[1]}'))),
              ),
      ),
      const SizedBox(width: 4),
      _Insignia(s.real ? 'REAL' : 'PRUEBA', s.real ? N.rojo : N.cian, relleno: true, size: 7.5),
    ]));
  }

  /// La mira: el boton Apuntar.
  Widget _radar(double lado, {bool texto = true}) {
    final activo = s.conectado && !s.apuntando;
    final g = RadarTv.de(s);
    final c = s.conectado ? (g?.color ?? N.verde) : N.tenue;
    final vivo = _debeGirar(s);
    final rotulo = s.apuntando ? 'LEYENDO' : (g?.senal == true ? '${g!.lado} ${g.n}/3' : 'APUNTAR');
    return MouseRegion(
      cursor: activo ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: activo ? s.apuntar : null,
        child: SizedBox(
          width: lado,
          height: lado,
          child: Stack(alignment: Alignment.center, children: [
            RepaintBoundary(
              child: AnimatedBuilder(animation: mira, builder: (_, __) => CustomPaint(size: Size(lado, lado), painter: _PintaMira(mira.value, c, _sen, vivo: vivo, g: g))),
            ),
            Container(
              width: lado * 0.54,
              height: lado * 0.54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [(g?.senal == true ? c : N.verde2).withValues(alpha: 0.6), const Color(0xFF04140B)]),
                border: Border.all(color: c, width: 1.3),
                boxShadow: [BoxShadow(color: c.withValues(alpha: 0.45), blurRadius: 16)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(s.apuntando ? Icons.hourglass_top_rounded : Icons.my_location_rounded, color: N.texto, size: texto ? 14 : 17),
                if (texto) ...[
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(rotulo, style: orb(9, peso: FontWeight.w900, esp: 1))),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _estado(String t, bool ok, {VoidCallback? alTocar, String? ayuda}) {
    Widget w = Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 5, height: 5, decoration: BoxDecoration(color: ok ? N.verde : N.ambar, shape: BoxShape.circle)),
      const SizedBox(width: 4),
      Text(t, style: inter(9, color: N.suave, peso: FontWeight.w600)),
    ]);
    if (ayuda != null) w = Tooltip(message: ayuda, child: w);
    return alTocar == null ? w : _pulsar(alTocar, w);
  }

  Widget _comando() {
    final e = s.e!;
    final x = e['escaner'] as Map? ?? {};
    final tv = e['tv'] as Map? ?? {};
    final au = e['auto'] as Map? ?? {};
    final on = au['activo'] == true;
    final parado = (au['parado'] ?? '') != '';
    final colorAuto = !on ? N.tenue : (parado ? N.rojo : (s.real ? N.verde : N.ambar));
    final indicador = '${tv['indicador'] ?? ''}';
    final tope = (au['tope'] as num?)?.toDouble();
    final arriba = <Widget>[
      _flancos(RadarTv.de(s), _radar(112), 10),
      const SizedBox(height: 3),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        _estado('TV', tv['estado'] == 'conectado',
            ayuda: indicador.isEmpty ? textoTv(e) : '${textoTv(e)}\n$indicador', alTocar: tv['estado'] == 'sin_conectar' ? () => s.post('/tv', {'accion': 'conectar'}) : null),
        _estado('Bitunix', (e['bitunix'] as Map?)?['estado'] == 'ok'),
        _estado(x['activo'] == true ? 'Escaner ${x['monedas'] ?? 0}' : 'Encender escaner', x['activo'] == true && x['estado'] == 'escaneando',
            ayuda: textoEscaner(e), alTocar: x['activo'] == true ? null : () => s.post('/ajustes', {'escaner': true})),
      ]),
      for (final (t, grave) in problemas(e))
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(t, style: inter(9.5, color: grave ? N.rojo : N.ambar, peso: FontWeight.w600))),
      const SizedBox(height: 5),
      Row(children: [
        Icon(Icons.bolt_rounded, size: 12, color: colorAuto),
        const SizedBox(width: 3),
        Expanded(
          child: Tooltip(
            message: on && tope != null ? '${textoAuto(e, s.real)} · tope \$${tope.toStringAsFixed(0)}' : textoAuto(e, s.real),
            child: Text(textoAuto(e, s.real, corto: true), overflow: TextOverflow.ellipsis, style: inter(9.5, color: colorAuto, peso: FontWeight.w600)),
          ),
        ),
        _enlace(on ? 'apagar' : 'ajustes', () => on ? s.post('/ajustes', {'auto': false}) : _ajustes(s), color: on ? N.rojo : N.cian),
      ]),
      const SizedBox(height: 5),
      if (_sen.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('Sin señales por ahora', textAlign: TextAlign.center, style: inter(10, color: N.tenue))),
      for (final y in _sen.take(2)) _filaSenal(y as Map), // las 2 mas nuevas; el resto en la pestaña Señales
      if (_pos.isNotEmpty) const SizedBox(height: 3),
    ];
    final posiciones = [for (final p in _pos) _posicion(p as Map)];
    // La mira y las señales quedan fijas y solo las posiciones se desplazan. Sin posiciones, o con avisos de problemas
    // (que ocupan mas), se desplaza todo junto.
    if (_pos.isEmpty || problemas(e).isNotEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(7, 0, 7, 4), children: [...arriba, ...posiciones]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(7, 0, 7, 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...arriba,
        Expanded(
          child: RawScrollbar(
            controller: _scrollPos,
            thumbVisibility: _pos.length > 1,
            thickness: 3,
            radius: const Radius.circular(2),
            thumbColor: N.verde.withValues(alpha: 0.55),
            child: ListView(controller: _scrollPos, padding: EdgeInsets.only(right: _pos.length > 1 ? 6 : 0), children: posiciones),
          ),
        ),
      ]),
    );
  }

  Widget _filaSenal(Map x) {
    final largo = x['lado'] == 'LONG';
    final c = largo ? N.verde : N.rojo;
    final min = (x['min'] as num?)?.toInt() ?? 0;
    final pts = (x['pts'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: _Pulsable(
          onTap: () => verSenal(s, x),
          child: _marco(
              Row(children: [
                Icon(largo ? Icons.north_east_rounded : Icons.south_east_rounded, color: c, size: 13),
                const SizedBox(width: 5),
                Expanded(child: Text('${x['sim']}'.replaceAll('USDT', ''), overflow: TextOverflow.ellipsis, maxLines: 1, style: orb(10.5, peso: FontWeight.w800, esp: 1))),
                Text('${x['tf']}', style: mono(9.5, color: N.cian)),
                const SizedBox(width: 6),
                for (var i = 0; i < 3; i++)
                  Container(
                    margin: const EdgeInsets.only(right: 2),
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: i < pts ? c : Colors.transparent, border: Border.all(color: c.withValues(alpha: 0.8))),
                  ),
                SizedBox(width: 34, child: Text(min == 0 ? 'ahora' : haceCuanto(min), textAlign: TextAlign.right, style: inter(9, color: x['nueva'] == true ? N.ambar : N.tenue))),
              ]),
              acento: c,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6)),
        ),
      ),
    );
  }

  Widget _senales() => ListView(padding: const EdgeInsets.fromLTRB(7, 2, 7, 4), children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(_sen.isEmpty ? textoEscaner(s.e!) : '${_sen.length} ${_sen.length == 1 ? 'señal' : 'señales'} · toque una para apuntar',
              style: inter(9.5, color: N.suave)),
        ),
        for (final y in _sen) _filaSenal(y as Map),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('${(s.e!['tv'] as Map?)?['indicador'] ?? ''}', style: inter(9, color: N.tenue)),
        ),
      ]);

  Widget _posiciones() {
    final r = s.e!['resumen'] as Map?;
    Widget dato(String t, List v) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t, style: inter(8.5, color: N.tenue, peso: FontWeight.w600)),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('${v[0]}', style: mono(10.5, color: _tono('${v[1]}')))),
          ]),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(7, 2, 7, 4), children: [
      if (r != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _marco(Row(children: [
            dato('No realizado', r['total'] as List),
            if (r['riesgo'] != null) dato('Riesgo', r['riesgo'] as List),
            dato('Margen', r['margen'] as List),
          ])),
        ),
      for (final p0 in _pos) _posicion(p0 as Map),
      if (_pos.isEmpty) Text('Sin posiciones abiertas', style: inter(10, color: N.suave)),
    ]);
  }

  Widget _posicion(Map p) {
    final largo = p['largo'] == true;
    final pnl = p['pnl'] as List;
    final pct = p['pct'] as List;
    final c = _tono('${pnl[1]}');
    final riesgo = p['riesgo'] as List?;
    final mapa = p['mapa'] as Map?;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: _marco(
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _pulsar(
                    () => verPosicion(s, p),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${p['sim']}', style: orb(11.5, peso: FontWeight.w900, esp: 1)),
                      const SizedBox(width: 5),
                      Text('${largo ? 'L' : 'S'} ${p['apal']}x', style: mono(9.5, color: largo ? N.verde : N.rojo)),
                      if (p['vigilada'] == true) ...[const SizedBox(width: 4), const Icon(Icons.verified_user_rounded, size: 11, color: N.cian)],
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text('${pnl[0]}', style: mono(12.5, color: c, peso: FontWeight.w800)),
            ]),
            Row(children: [
              Expanded(child: Text('${p['info']}', overflow: TextOverflow.ellipsis, style: inter(9, color: N.suave))),
              Text('${pct[0]}', style: mono(9, color: c)),
            ]),
            if (mapa != null) ...[
              const SizedBox(height: 3),
              SizedBox(height: 33, width: double.infinity, child: CustomPaint(painter: _PintaRiesgo(mapa, largo))),
            ],
            Row(children: [
              Expanded(
                child: Text(riesgo == null ? '' : '${riesgo[0]}', overflow: TextOverflow.ellipsis, style: inter(9, color: riesgo == null ? N.suave : _tono('${riesgo[1]}'))),
              ),
              if (p['puede_vigilar'] == true) ...[_enlace('vigilar', () => vigilarPosicion(s, p), color: N.cian), const SizedBox(width: 8)],
              _enlace('cerrar', () => cerrarPosicion(s, p), color: N.rojo),
            ]),
          ]),
          acento: c),
    );
  }

  Widget _actividad() => ListView(padding: const EdgeInsets.fromLTRB(9, 2, 9, 4), children: [
        if (s.logs.isEmpty) Text('Todavia nada', style: inter(10, color: N.suave)),
        for (final x in s.logs.reversed.take(80))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('${'${x['hora']}'.padRight(5).substring(0, 5)}  ${x['texto']}',
                style: inter(9.5, color: switch (x['nivel']) { 'ok' => N.verde, 'mal' => N.rojo, 'aviso' => N.ambar, _ => N.suave })),
          ),
      ]);

  Widget _barra() {
    const iconos = [Icons.my_location_rounded, Icons.radar_rounded, Icons.candlestick_chart_rounded, Icons.timeline_rounded];
    const nombres = ['Comando', 'Señales', 'Posiciones', 'Actividad'];
    return Container(
      margin: const EdgeInsets.fromLTRB(7, 2, 7, 6),
      height: 30,
      decoration: BoxDecoration(color: const Color(0xF20A130F), borderRadius: BorderRadius.circular(11), border: Border.all(color: N.linea)),
      child: Row(children: [
        for (var i = 0; i < 4; i++)
          Expanded(
            child: Tooltip(
              message: nombres[i],
              waitDuration: const Duration(milliseconds: 500),
              child: _pulsar(
                () => setState(() => _tab = pestanaPC = i),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(iconos[i], size: 15, color: _tab == i ? N.verde : N.tenue, shadows: _tab == i ? brillo(N.verde, 10) : null),
                  if (i == 1 || i == 2) ...[
                    const SizedBox(width: 3),
                    Text('${i == 1 ? _sen.length : _pos.length}', style: mono(9, color: i == 1 ? N.ambar : N.cian, peso: FontWeight.w800)),
                  ],
                ]),
              ),
            ),
          ),
        Container(width: 1, height: 16, color: N.linea),
        Expanded(
          child: Tooltip(
            message: 'Cerrar todas las posiciones',
            waitDuration: const Duration(milliseconds: 500),
            child: _pos.isNotEmpty
                ? _pulsar(() => cerrarTodas(s), const Center(child: Icon(Icons.cancel_outlined, size: 15, color: N.rojo)))
                : Center(child: Icon(Icons.cancel_outlined, size: 15, color: N.tenue.withValues(alpha: 0.4))),
          ),
        ),
      ]),
    );
  }

  /// Modo mini: la mira, el saldo y la señal mas nueva.
  Widget _mini() {
    final saldo = (s.e?['saldo'] as num?)?.toDouble();
    final x = _sen.isEmpty ? null : _sen.first as Map;
    final c = x?['lado'] == 'LONG' ? N.verde : N.rojo;
    return Row(children: [
      const SizedBox(width: 6),
      _radar(52, texto: false),
      const SizedBox(width: 8),
      Expanded(
        child: ArrastrarVentana(
          child: Container(
            color: Colors.transparent,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('\$${saldo?.toStringAsFixed(2) ?? '—'}', style: mono(15, peso: FontWeight.w800)),
                  const SizedBox(width: 6),
                  _Insignia(s.real ? 'REAL' : 'PRUEBA', s.real ? N.rojo : N.cian, relleno: true, size: 7),
                ]),
              ),
              if (x != null) ...[
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: _pulsar(
                    () => verSenal(s, x),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      _Punto(pulso, N.ambar, tam: 5),
                      const SizedBox(width: 5),
                      Text('${x['sim']}'.replaceAll('USDT', ''), style: orb(9.5, peso: FontWeight.w800, esp: 1)),
                      const SizedBox(width: 5),
                      Text('${x['lado']} ${x['tf']}', style: mono(9, color: c)),
                    ]),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
      Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        _boton(Icons.close_rounded, 'Cerrar', () => preguntarCierre(s), color: N.rojo),
        _boton(Icons.open_in_full_rounded, 'Mostrar todo', () => _modoMini(s), tam: 11),
      ]),
      const SizedBox(width: 3),
    ]);
  }
}
