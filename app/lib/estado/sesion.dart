import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../datos/almacen.dart';
import '../datos/api_lms.dart';
import '../dominio/cuenta.dart';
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

  Future<dynamic> _post(String ruta, Map<String, Object?> cuerpo) async {
    final r = await _http
        .post(Uri.parse('${Config.apiUrl}$ruta'),
            headers: {'content-type': 'application/json', 'accept': 'application/json'}, body: jsonEncode(cuerpo))
        .timeout(const Duration(seconds: 30));
    return ApiLms.decodificar(r);
  }

  bool _recordar = false;

  Future<void> _guardar(Map<String, dynamic> s, bool recordar) async {
    _recordar = recordar;
    _sesion = s['sesion'] as String;
    _acceso = s['acceso'] as String;
    // 30 s de margen: renovamos antes de que venza en pleno pedido.
    _vence = DateTime.now().add(Duration(seconds: (s['acceso_expira_en_seg'] as int) - 30));
    await _almacen.guardar(_sesion!, recordar: recordar);
    notifyListeners();
  }

  /// Ingresa. Manda la institución para que la API revise el acceso:
  /// si está pendiente, rechazada o vencida, la API responde 403 con un
  /// código (ACCESO_NO_AUTORIZADO, SUSCRIPCION_VENCIDA...) y un mensaje claro, y no abre sesión.
  ///
  /// Si la cuenta tiene doble factor, la contraseña fue correcta pero
  /// todavía no hay sesión: devuelve el "desafío" para [segundoPaso].
  Future<String?> ingresar(String email, String contrasena, {bool recordar = false}) async {
    final r = await _post('/v1/auth/ingreso', {'email': email.trim(), 'contrasena': contrasena, 'institucion': Config.institucion})
        as Map<String, dynamic>;
    if (r['segundo_paso'] == true) return r['desafio'] as String;
    await _guardar(r, recordar);
    return null;
  }

  /// Termina el ingreso con el código de la app (6 dígitos) o uno de respaldo.
  Future<void> segundoPaso(String desafio, String codigo, {bool recordar = false}) async => _guardar(
      await _post('/v1/auth/doble-factor', {'desafio': desafio, 'codigo': codigo.trim(), 'institucion': Config.institucion})
          as Map<String, dynamic>,
      recordar);

  /// Paso 1 de activar el doble factor: pide la contraseña otra vez.
  Future<ActivacionDobleFactor> activarDobleFactor(String contrasena) async => ActivacionDobleFactor.fromJson(
      await _post('/v1/auth/doble-factor/activar', {'sesion': _sesionActual, 'contrasena': contrasena}) as Map<String, dynamic>);

  /// Paso 2: el primer código de la app lo deja activo. Auth cambia la
  /// sesión por una nueva, que guardamos.
  Future<void> confirmarDobleFactor(String codigo) async {
    final r = await _post('/v1/auth/doble-factor/confirmar', {'sesion': _sesionActual, 'codigo': codigo.trim()})
        as Map<String, dynamic>;
    final nueva = r['sesion'];
    if (nueva is Map<String, dynamic>) {
      await _guardar(nueva, _recordar);
    } else {
      notifyListeners();
    }
  }

  /// El QR otra vez, para pasar el doble factor a un celular nuevo.
  Future<ActivacionDobleFactor> qrDobleFactor(String contrasena) async => ActivacionDobleFactor.fromJson(
      await _post('/v1/auth/doble-factor/qr', {'sesion': _sesionActual, 'contrasena': contrasena}) as Map<String, dynamic>);

  /// Reemplaza los 10 códigos de respaldo (los viejos dejan de servir).
  Future<List<String>> nuevosCodigosRespaldo(String contrasena) async {
    final r = await _post('/v1/auth/doble-factor/respaldo', {'sesion': _sesionActual, 'contrasena': contrasena})
        as Map<String, dynamic>;
    return (r['codigos_respaldo'] as List).cast<String>();
  }

  /// Cambia la contraseña con la actual. Con [cerrarOtras], Auth cierra
  /// las demás sesiones y entrega una nueva para este equipo.
  Future<void> cambiarContrasena(String actual, String nueva, {required bool cerrarOtras}) async {
    final r = await _post('/v1/auth/contrasena/cambiar',
        {'sesion': _sesionActual, 'actual': actual, 'nueva': nueva, 'cerrar_otras': cerrarOtras}) as Map<String, dynamic>;
    final s = r['sesion'];
    if (s is Map<String, dynamic>) await _guardar(s, _recordar);
  }

  /// Dónde está abierta la cuenta (sin tokens: solo id, equipo y fechas).
  Future<List<SesionAbierta>> sesiones() async {
    final r = await _post('/v1/auth/sesiones', {'sesion': _sesionActual}) as List;
    return [for (final x in r.cast<Map<String, dynamic>>()) SesionAbierta.fromJson(x)];
  }

  Future<void> cerrarSesion(String id) => _post('/v1/auth/sesiones/cerrar', {'sesion': _sesionActual, 'id': id});

  Future<void> cerrarOtrasSesiones() => _post('/v1/auth/sesiones/cerrar-otras', {'sesion': _sesionActual});

  String get _sesionActual {
    final s = _sesion;
    if (s == null) throw const ErrorLms(401, 'SIN_SESION', 'Inicia sesión para continuar.');
    return s;
  }

  /// Crea la cuenta. Devuelve true cuando hay que verificar el correo
  /// (Auth mandó un enlace) y todavía no hay sesión.
  Future<bool> registrar(String nombre, String email, String contrasena, {bool recordar = false}) async {
    final r = await _post('/v1/auth/registro',
        {'institucion': Config.institucion, 'nombre': nombre.trim(), 'email': email.trim(), 'contrasena': contrasena});
    if (r is Map<String, dynamic> && r['verificar_correo'] == true) return true;
    await _guardar(r as Map<String, dynamic>, recordar);
    return false;
  }

  /// Los tres pedidos de correo devuelven el mensaje que muestra la app.
  /// Pide otro enlace de verificación. Exige la contraseña: solo quien ya
  /// tiene cuenta (y la academia aprobó) puede pedirlo.
  Future<String> reenviarVerificacion(String email, String contrasena) async => _mensaje(await _post(
      '/v1/auth/verificacion/reenviar', {'email': email.trim(), 'contrasena': contrasena, 'institucion': Config.institucion}));

  Future<String> olvideContrasena(String email) async =>
      _mensaje(await _post('/v1/auth/contrasena/olvide', {'email': email.trim(), 'institucion': Config.institucion}));

  Future<String> restablecerContrasena(String token, String contrasena) async =>
      _mensaje(await _post('/v1/auth/contrasena/restablecer', {'token': token, 'contrasena': contrasena}));

  static String _mensaje(dynamic r) =>
      (r is Map<String, dynamic> ? r['mensaje'] as String? : null) ?? 'Listo.';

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
  MiPerfil? _miPerfil;
  bool _cargando = false;
  bool _conectadoAntes;

  MiContexto? get contexto => _contexto;
  /// Foto, teléfono y preferencias (null mientras carga o sin red).
  MiPerfil? get miPerfil => _miPerfil;
  PreferenciasCuenta get preferencias => _miPerfil?.preferencias ?? const PreferenciasCuenta();

  /// Tras guardar en Mi perfil o Ajustes, para que el menú y los avisos
  /// cambien sin recargar todo.
  void usarPerfil(MiPerfil p) {
    _miPerfil = p;
    notifyListeners();
  }
  bool get cargando => _cargando;
  bool get puedeEnsenar => _contexto?.puedeEnsenar ?? false;
  bool get esAdmin => _contexto?.esAdmin ?? false;
  bool get faltaDobleFactor => _contexto?.faltaDobleFactor ?? false;

  void _alCambiarSesion() {
    if (_sesion.conectado == _conectadoAntes) return;
    _conectadoAntes = _sesion.conectado;
    if (_sesion.conectado) {
      recargar();
    } else {
      _contexto = null;
      _miPerfil = null;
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
    }
    try {
      _miPerfil = await _repo.miPerfil();
    } catch (_) {
      _miPerfil = null; // la foto y los ajustes no son imprescindibles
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
