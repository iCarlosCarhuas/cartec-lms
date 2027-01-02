import 'dart:js_interop';

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;

import '../config.dart';

const _marca = 'cartec-recargado-a';

/// Pregunta al sitio qué versión está publicada (sin caché) al abrir y
/// cada vez que la pestaña vuelve a estar visible. Si no coincide con la
/// que corre, recarga la página para traer la nueva.
void vigilarVersion() {
  if (Config.version.isEmpty) return; // compilación local, sin versión
  unawaited(_revisar());
  web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'visible') unawaited(_revisar());
      }).toJS);
}

Future<void> _revisar() async {
  try {
    final r = await http
        .get(Uri.parse('/version-app.txt?t=${DateTime.now().millisecondsSinceEpoch}'))
        .timeout(const Duration(seconds: 8));
    if (r.statusCode != 200) return;
    final publicada = r.body.trim();
    // Si el archivo falta, el sitio responde index.html: eso no es una versión.
    if (!RegExp(r'^[0-9a-z]{6,40}$').hasMatch(publicada) || publicada == Config.version) return;
    // Evita un bucle si algo intermedio sigue sirviendo lo viejo.
    final s = web.window.sessionStorage;
    if (s.getItem(_marca) == publicada) return;
    s.setItem(_marca, publicada);
    web.window.location.reload();
  } catch (_) {
    // Sin red o sin el archivo: seguimos con la versión que hay.
  }
}
