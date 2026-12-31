import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../datos/almacen.dart';
import '../datos/api_lms.dart';
import '../dominio/modelos.dart';

/// Estado de la sesión, compartido por toda la app.
///
/// * `sesion` (dura días): se guarda con el AlmacenSesion de la plataforma.
/// * `acceso` (14 min): SOLO en memoria. Se renueva solo y una sola vez
///   aunque varias pantallas lo pidan a la vez.
class SesionControlador extends ChangeNotifier implements FuenteDeTokens {
  SesionControlador({AlmacenSesion? almacen, http.Client? cliente})
      : _almacen = almacen ?? AlmacenSesion(),
        _http = cliente ?? http.Client();

  final AlmacenSesion _almacen;
  final http.Client _http;

  String? _sesion;
  String? _acceso;
  DateTime _vence = DateTime.fromMillisecondsSinceEpoch(0);
  Future<String?>? _renovando;

  bool get conectado => _sesion != null;

  Future<void> cargar() async {
    _sesion = await _almacen.leer();
    notifyListeners();
  }

  Future<dynamic> _post(String ruta, Map<String, String> cuerpo) async {
    final r = await _http
        .post(Uri.parse('${Config.apiUrl}$ruta'),
            headers: {'content-type': 'application/json', 'accept': 'application/json'}, body: jsonEncode(cuerpo))
        .timeout(const Duration(seconds: 30));
    return ApiLms.decodificar(r);
  }

  Future<void> _guardar(Map<String, dynamic> s, bool recordar) async {
    _sesion = s['sesion'] as String;
    _acceso = s['acceso'] as String;
    // 30 s de margen: renovamos antes de que venza en pleno pedido.
    _vence = DateTime.now().add(Duration(seconds: (s['acceso_expira_en_seg'] as int) - 30));
    await _almacen.guardar(_sesion!, recordar: recordar);
    notifyListeners();
  }

  Future<void> ingresar(String email, String contrasena, {bool recordar = false}) async =>
      _guardar(await _post('/v1/auth/ingreso', {'email': email.trim(), 'contrasena': contrasena}), recordar);

  Future<void> registrar(String nombre, String email, String contrasena, {bool recordar = false}) async => _guardar(
      await _post('/v1/auth/registro',
          {'institucion': Config.institucion, 'nombre': nombre.trim(), 'email': email.trim(), 'contrasena': contrasena}),
      recordar);

  Future<void> salir() async {
    final s = _sesion;
    _sesion = null;
    _acceso = null;
    await _almacen.borrar();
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
  Future<String?> forzarRenovacion() => _renovando ??= _renovar().whenComplete(() => _renovando = null);

  Future<String?> _renovar() async {
    final s = _sesion;
    if (s == null) return null;
    try {
      final r = await _post('/v1/auth/renovar', {'sesion': s}) as Map<String, dynamic>;
      _acceso = r['acceso'] as String;
      _vence = DateTime.now().add(Duration(seconds: (r['acceso_expira_en_seg'] as int) - 30));
      return _acceso;
    } on ErrorLms catch (e) {
      if (e.pideSesion) {
        await salir(); // la sesión venció o se cerró en otro dispositivo
        return null;
      }
      rethrow;
    }
  }
}

/// Mi rol en la institución, recargado cada vez que entro o salgo.
/// Solo decide QUÉ SE MUESTRA. Los permisos los aplica la base.
class PerfilControlador extends ChangeNotifier {
  PerfilControlador(this._repo, this._sesion) : _conectadoAntes = _sesion.conectado {
    _sesion.addListener(_alCambiarSesion);
  }

  final RepositorioLms _repo;
  final SesionControlador _sesion;
  MiContexto? _contexto;
  bool _cargando = false;
  bool _conectadoAntes;

  MiContexto? get contexto => _contexto;
  bool get cargando => _cargando;
  bool get puedeEnsenar => _contexto?.puedeEnsenar ?? false;
  bool get esAdmin => _contexto?.esAdmin ?? false;

  void _alCambiarSesion() {
    if (_sesion.conectado == _conectadoAntes) return;
    _conectadoAntes = _sesion.conectado;
    if (_sesion.conectado) {
      recargar();
    } else {
      _contexto = null;
      notifyListeners();
    }
  }

  Future<void> recargar() async {
    if (!_sesion.conectado) return;
    _cargando = true;
    notifyListeners();
    try {
      _contexto = await _repo.miContexto();
    } catch (_) {
      _contexto = null; // sin red: la app sigue como alumno
    } finally {
      _cargando = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sesion.removeListener(_alCambiarSesion);
    super.dispose();
  }
}
