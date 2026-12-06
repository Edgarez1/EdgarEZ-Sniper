// Donde corre esta pantalla: en la PC (Windows/Linux, junto al motor) o en el telefono (Android, control remoto por Tailscale).
import 'dart:io' show Platform;

final bool esMovil = Platform.isAndroid || Platform.isIOS;

/// Telefono: lo que hace "Desvincular este telefono" (lo pone la app del telefono al arrancar).
Future<void> Function()? alDesvincular;
