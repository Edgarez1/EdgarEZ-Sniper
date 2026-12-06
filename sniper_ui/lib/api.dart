// Cliente del motor del Sniper (sniper/motor.py). En la PC: HTTP local con la clave de sesion de motor.token.
// En el telefono: HTTP a la PC por Tailscale (red privada cifrada) con la clave fija del emparejamiento.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class Motor {
  Motor(this.carpeta)
      : host = '127.0.0.1',
        puertoUsado = puerto,
        remoto = false;

  /// Telefono: el motor esta en la PC, en su direccion de Tailscale.
  Motor.remoto(this.host, this.puertoUsado, String token)
      : carpeta = '',
        remoto = true {
    _token = token;
  }

  /// Carpeta "sniper" (donde estan motor.py, config y claves). Vacia en el telefono.
  final String carpeta;
  final String host;
  final int puertoUsado;
  final bool remoto;

  /// Telefono: la PC rechazo la clave (la cambiaron desde Ajustes > Telefono): hay que emparejar de nuevo.
  bool rechazado = false;

  /// Cuanto tardo en contestar el motor la ultima vez (ms); la app del telefono lo muestra junto a "PC conectada".
  int ms = 0;
  static const puerto = 8790;
  String? _token;
  DateTime _ultimoArranque = DateTime(2000);

  static final _sep = Platform.pathSeparator;

  /// Une partes de una ruta con el separador del sistema (\\ en Windows, / en Linux).
  static String ruta(String a, String b) => '$a$_sep$b';

  static String buscarCarpeta() {
    final env = Platform.environment['SNIPER_CARPETA']; // se puede forzar desde el lanzador
    if (env != null && File(ruta(env, 'motor.py')).existsSync()) return env;
    var dir = File(Platform.resolvedExecutable).parent;
    for (var i = 0; i < 9; i++) {
      if (File(ruta(ruta(dir.path, 'sniper'), 'motor.py')).existsSync()) return ruta(dir.path, 'sniper');
      if (File(ruta(dir.path, 'motor.py')).existsSync()) return dir.path;
      if (dir.parent.path == dir.path) break;
      dir = dir.parent;
    }
    if (Platform.isWindows) return r'C:\dev\EZ_Tactica\sniper';
    return ruta(ruta(Platform.environment['HOME'] ?? '', 'EZ_Tactica'), 'sniper');
  }

  Future<String?> _leerToken() async {
    if (remoto) return _token;
    final f = File(ruta(carpeta, 'motor.token'));
    if (await f.exists()) return (await f.readAsString()).trim();
    return null;
  }

  Uri _uri(String ruta) => Uri.parse('http://$host:$puertoUsado$ruta');

  Future<Map<String, dynamic>?> get(String ruta) => _pedir(ruta, null);

  Future<Map<String, dynamic>> post(String ruta, [Map<String, dynamic>? datos]) async =>
      await _pedir(ruta, datos ?? {}) ?? {'ok': false, 'motivo': 'El motor del Sniper no responde.'};

  Future<Map<String, dynamic>?> _pedir(String ruta, Map<String, dynamic>? datos, {bool reintento = true}) async {
    _token ??= await _leerToken();
    if (_token == null) return null;
    try {
      final h = {'X-Token': _token!, 'Content-Type': 'application/json'};
      final t0 = DateTime.now();
      final r = datos == null
          ? await http.get(_uri(ruta), headers: h).timeout(Duration(seconds: remoto ? 10 : 25))
          : await http.post(_uri(ruta), headers: h, body: jsonEncode(datos)).timeout(const Duration(seconds: 40));
      if (r.statusCode == 403 && remoto) {
        rechazado = true;
        return null;
      }
      rechazado = false;
      if (r.statusCode == 403 && reintento) {
        _token = await _leerToken(); // el motor se reinicio: clave nueva
        return _pedir(ruta, datos, reintento: false);
      }
      if (r.statusCode != 200) return null;
      if (datos == null) ms = DateTime.now().difference(t0).inMilliseconds;
      return jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  /// Arranca el motor en segundo plano (si no esta corriendo). Sigue vigilando aunque se cierre esta ventana.
  Future<void> arrancar() async {
    if (remoto) return; // desde el telefono no se arranca nada: el motor vive en la PC
    if (DateTime.now().difference(_ultimoArranque).inSeconds < 12) return;
    _ultimoArranque = DateTime.now();
    final String exe;
    if (Platform.isWindows) {
      final local = Platform.environment['LOCALAPPDATA'] ?? '';
      final candidatos = [
        // el Python que trae el instalador (carpeta "python" junto a "sniper"), luego el instalado en el equipo
        ruta(ruta(File(carpeta).parent.path, 'python'), 'pythonw.exe'),
        for (final v in ['Python312', 'Python313', 'Python311', 'Python310']) '$local\\Programs\\Python\\$v\\pythonw.exe',
      ];
      exe = candidatos.firstWhere((p) => File(p).existsSync(), orElse: () => 'pythonw');
    } else {
      // Mac y Linux: el Python que trae el paquete (carpeta "python" junto a "sniper"), el entorno virtual de instalar_linux.sh
      // o el python3 del sistema (en Mac /usr/bin/python3 va al final: sin las herramientas de Apple abre un aviso de instalacion)
      final candidatos = [
        ruta(ruta(ruta(File(carpeta).parent.path, 'python'), 'bin'), 'python3'),
        ruta(ruta(ruta(carpeta, '.venv'), 'bin'), 'python3'),
        if (Platform.isMacOS) ...['/opt/homebrew/bin/python3', '/usr/local/bin/python3', '/Library/Frameworks/Python.framework/Versions/Current/bin/python3'],
        '/usr/bin/python3',
        '/usr/local/bin/python3',
      ];
      exe = candidatos.firstWhere((p) => File(p).existsSync(), orElse: () => 'python3');
    }
    try {
      await Process.start(exe, ['motor.py'], workingDirectory: carpeta, mode: ProcessStartMode.detached);
    } catch (_) {}
    _token = null;
  }
}
