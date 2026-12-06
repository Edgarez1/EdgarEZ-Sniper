// Telefono: servicio en segundo plano. Mantiene una consulta abierta con el motor de la PC (/avisos espera hasta 50 s a que
// pase algo) y muestra notificaciones aunque la app este cerrada: señales, entradas, BE, parciales, cierres y avisos.
// Va por Tailscale como la app; no usa servidores de terceros.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' show Color;
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

const _idServicio = 4711;

/// Configura el servicio (una vez, al abrir la app).
void prepararFondo() {
  FlutterForegroundTask.initCommunicationPort();
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'sniper_servicio',
      channelName: 'Sniper conectado (fijo)',
      channelDescription: 'Aviso fijo mientras el Sniper escucha a la PC en segundo plano.',
      channelImportance: NotificationChannelImportance.LOW,
      priority: NotificationPriority.LOW,
      onlyAlertOnce: true,
    ),
    iosNotificationOptions: const IOSNotificationOptions(showNotification: false),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.nothing(),
      autoRunOnBoot: true,
      autoRunOnMyPackageReplaced: true,
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );
}

/// Pide los permisos (notificaciones y bateria sin restricciones) y arranca el servicio con la PC emparejada.
Future<void> arrancarFondo(String host, int puerto, String token) async {
  if (await FlutterForegroundTask.checkNotificationPermission() != NotificationPermission.granted) {
    await FlutterForegroundTask.requestNotificationPermission();
  }
  if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
    await FlutterForegroundTask.requestIgnoreBatteryOptimization();
  }
  await FlutterForegroundTask.saveData(key: 'host', value: host);
  await FlutterForegroundTask.saveData(key: 'puerto', value: puerto);
  await FlutterForegroundTask.saveData(key: 'token', value: token);
  if (await FlutterForegroundTask.isRunningService) {
    await FlutterForegroundTask.restartService();
    return;
  }
  await FlutterForegroundTask.startService(
    serviceId: _idServicio,
    serviceTypes: [ForegroundServiceTypes.remoteMessaging],
    notificationTitle: 'Sniper · escuchando a la PC',
    notificationText: 'Le aviso de señales y operaciones aunque la app este cerrada.',
    callback: iniciarTareaAvisos,
  );
}

Future<void> pararFondo() async {
  if (await FlutterForegroundTask.isRunningService) await FlutterForegroundTask.stopService();
}

@pragma('vm:entry-point')
void iniciarTareaAvisos() {
  FlutterForegroundTask.setTaskHandler(TareaAvisos());
}

class TareaAvisos extends TaskHandler {
  final _noti = FlutterLocalNotificationsPlugin();
  bool _parar = false;
  int _desde = -1;
  String _arranque = '';
  int _n = 100;
  DateTime? _caidaDesde;
  bool _avisoCaida = false;

  static const _canales = {
    'senal': ('sniper_senales', 'Señales nuevas'),
    'operacion': ('sniper_operaciones', 'Operaciones (entradas, BE, parciales)'),
    'cierre': ('sniper_operaciones', 'Operaciones (entradas, BE, parciales)'),
    'aviso': ('sniper_avisos', 'Avisos importantes'),
    'enlace': ('sniper_avisos', 'Avisos importantes'),
  };

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    await _noti.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    unawaited(_bucle());
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _parar = true;
  }

  Future<void> _bucle() async {
    final host = await FlutterForegroundTask.getData<String>(key: 'host');
    final puerto = await FlutterForegroundTask.getData<int>(key: 'puerto');
    final token = await FlutterForegroundTask.getData<String>(key: 'token');
    if (host == null || puerto == null || token == null) return;
    final cli = http.Client();
    while (!_parar) {
      final primera = _desde < 0;
      try {
        final r = await cli
            .get(Uri.parse('http://$host:$puerto/avisos?desde=${primera ? 0 : _desde}&espera=${primera ? 0 : 50}'), headers: {'X-Token': token})
            .timeout(const Duration(seconds: 70));
        if (r.statusCode == 403) {
          await _mostrar('enlace', 'Sniper: telefono desvinculado', 'La PC cambio la llave. Abra la app y vuelva a escanear el codigo QR.');
          await FlutterForegroundTask.stopService();
          return;
        }
        if (r.statusCode == 404) {
          // la PC contesta pero su motor es de antes de los avisos: no es una caida, solo falta reiniciar el Sniper de la PC
          await _enlaceOk();
          FlutterForegroundTask.updateService(
              notificationTitle: 'Sniper · reinicie el Sniper de la PC', notificationText: 'El motor de la PC es de una version anterior y no manda avisos.');
          await Future.delayed(const Duration(seconds: 60));
          continue;
        }
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        final d = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        await _enlaceOk();
        final arr = '${d['arranque']}';
        final ultimo = (d['ultimo'] as num).toInt();
        if (primera || arr != _arranque) {
          // al arrancar (o si el motor de la PC se reinicio) no repite avisos viejos
          _arranque = arr;
          _desde = ultimo;
        } else {
          final enFrente = await FlutterForegroundTask.isAppOnForeground;
          for (final a0 in (d['avisos'] as List)) {
            final a = a0 as Map;
            // con la app abierta las señales ya suenan y se abren en pantalla
            if (enFrente && a['clase'] == 'senal') continue;
            await _mostrar('${a['clase']}', '${a['titulo']}', '${a['texto']}');
          }
          _desde = ultimo;
        }
        _resumen(d['resumen'] as Map?);
      } catch (_) {
        await _enlaceMal();
        await Future.delayed(const Duration(seconds: 10));
      }
    }
    cli.close();
  }

  void _resumen(Map? r) {
    if (r == null) return;
    final pos = (r['posiciones'] as num?)?.toInt() ?? 0;
    final pnl = (r['pnl'] as num?)?.toDouble() ?? 0;
    final saldo = (r['saldo'] as num?)?.toDouble() ?? 0;
    FlutterForegroundTask.updateService(
      notificationTitle: 'Sniper ${r['real'] == true ? 'REAL' : 'PRUEBA'} · saldo \$${saldo.toStringAsFixed(2)}',
      notificationText: pos == 0
          ? 'Escuchando a la PC · sin posiciones abiertas'
          : '$pos posicion(es) · no realizado ${pnl >= 0 ? '+' : '-'}\$${pnl.abs().toStringAsFixed(2)} · vigilando ${r['vigilando'] ?? 0}',
    );
  }

  Future<void> _enlaceOk() async {
    if (_avisoCaida) await _mostrar('enlace', 'Sniper: conexion recuperada', 'El telefono vuelve a escuchar a la PC.');
    _caidaDesde = null;
    _avisoCaida = false;
  }

  /// Si la PC no contesta por 3 minutos avisa una vez (sin el motor nadie vigila las operaciones).
  Future<void> _enlaceMal() async {
    _caidaDesde ??= DateTime.now();
    FlutterForegroundTask.updateService(notificationTitle: 'Sniper · sin enlace con la PC', notificationText: 'Reintentando cada 10 s...');
    if (!_avisoCaida && DateTime.now().difference(_caidaDesde!).inMinutes >= 3) {
      _avisoCaida = true;
      await _mostrar('enlace', 'Sniper: perdi la conexion con la PC',
          'Revise que la PC este prendida con el Sniper abierto y que Tailscale este conectado. Sin el motor nadie vigila las operaciones.');
    }
  }

  Future<void> _mostrar(String clase, String titulo, String texto) async {
    final (canal, nombre) = _canales[clase] ?? _canales['aviso']!;
    final color = switch (clase) { 'senal' => const Color(0xFFFFC24B), 'cierre' => const Color(0xFF29E0FF), 'enlace' => const Color(0xFFFF3D6E), _ => const Color(0xFF2CFF8F) };
    await _noti.show(
      id: _n++,
      title: titulo,
      body: texto,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          canal,
          nombre,
          importance: Importance.max,
          priority: Priority.high,
          color: color,
          enableVibration: true,
          styleInformation: BigTextStyleInformation(texto),
          category: AndroidNotificationCategory.message,
        ),
      ),
    );
  }
}
