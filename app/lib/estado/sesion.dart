import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../datos/api_lms.dart';
import '../dominio/modelos.dart';

/// Estado de la sesión, compartido por toda la app.
///
/// * `sesion` (dura 7 días): se guarda en el almacenamiento seguro del
///   dispositivo (Keychain en iOS, Keystore en Android). En la web se
///   guarda en el navegador: por eso la web NUNCA debe cargar scripts de
///   terceros que no controlemos (XSS = robo de sesión).
/// * `acceso` (14 min): solo en memoria. Se renueva solo.
class SesionControlador extends ChangeNotifier implements FuenteDeTokens {
  SesionControlador({FlutterSecureStorage? almacen, http.Client? cliente})
      : _almacen = almacen ?? const FlutterSecureStorage(),
        _http = cliente ?? http.Client();

  static const _clave = 'cartec.sesion';
  final FlutterSecureStorage _almacen;
  final http.Client _http;

  String? _sesion;
  String? _acceso;
  DateTime _vence = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String?>? _renovando;

  bool get conectado => _sesion != null;

  Future<void> cargar() async {
    try {
      _sesion = await _almacen.read(key: _clave);
    } catch (_) {
      _sesion = null; // almacenamiento no disponible (p. ej. navegación privada)
    }
    notifyListeners();
  }

  Future<dynamic> _post(String ruta, Map<String, String> cuerpo) async {
    final r = await _http
        .post(Uri.parse('${Config.apiUrl}$ruta'),
            headers: {'content-type': 'application/json', 'accept': 'application/json'}, body: jsonEncode(cuerpo))
        .timeout(const Duration(seconds: 30));
    return ApiLms.decodificar(r);
  }

  Future<void> _guardar(Map<String, dynamic> s) async {
    _sesion = s['sesion'] as String;
    _acceso = s['acceso'] as String;
    _vence = DateTime.now().add(Duration(seconds: (s['acceso_expira_en_seg'] as int)));
    try {
      await _almacen.write(key: _clave, value: _sesion);
    } catch (_) {/* seguirá funcionando mientras la app esté abierta */}
    notifyListeners();
  }

  Future<void> ingresar(String email, String contrasena) async =>
      _guardar(await _post('/v1/auth/ingreso', {'email': email, 'contrasena': contrasena}));

  Future<void> registrar(String nombre, String email, String contrasena) async => _guardar(await _post(
      '/v1/auth/registro', {'institucion': Config.institucion, 'nombre': nombre, 'email': email, 'contrasena': contrasena}));

  Future<void> salir() async {
    final s = _sesion;
    _sesion = null;
    _acceso = null;
    await _almacen.delete(key: _clave).catchError((_) {});
    notifyListeners();
    if (s != null) {
      try {
        await _post('/v1/auth/salir', {'sesion': s});
      } catch (_) {/* la sesión local ya se borró */}
    }
  }

  @override
  Future<String?> tokenVigente() async {
    if (_sesion == null) return null;
    if (_acceso != null && DateTime.now().isBefore(_vence)) return _acceso;
    return forzarRenovacion();
  }

  @override
  Future<String?> forzarRenovacion() {
    // Si varias pantallas piden token a la vez, se hace UNA sola renovación.
    return _renovando ??= _renovar().whenComplete(() => _renovando = null);
  }

  Future<String?> _renovar() async {
    final s = _sesion;
    if (s == null) return null;
    try {
      final r = await _post('/v1/auth/renovar', {'sesion': s}) as Map<String, dynamic>;
      _acceso = r['acceso'] as String;
      _vence = DateTime.now().add(Duration(seconds: r['acceso_expira_en_seg'] as int));
      return _acceso;
    } on ErrorLms catch (e) {
      if (e.pideSesion) {
        await salir(); // la sesión venció o se cerró en otro lado
        return null;
      }
      rethrow;
    }
  }
}
