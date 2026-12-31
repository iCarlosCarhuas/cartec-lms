import 'package:web/web.dart' as web;

import 'almacen.dart';

/// En la web no existe un "llavero" como en el celular: lo que guarda el
/// navegador lo puede leer cualquier script de la página. Por eso:
///   * por defecto usamos sessionStorage: se borra al cerrar la pestaña;
///   * solo con "Recordarme" usamos localStorage;
///   * la página NO carga scripts de terceros (ver web/index.html y la CSP).
/// El token de acceso (14 min) nunca se guarda: vive solo en memoria.
class AlmacenWeb implements AlmacenSesion {
  static const _clave = 'cartec.sesion';

  @override
  Future<String?> leer() async {
    try {
      return web.window.sessionStorage.getItem(_clave) ?? web.window.localStorage.getItem(_clave);
    } catch (_) {
      return null; // almacenamiento bloqueado (modo privado estricto)
    }
  }

  @override
  Future<void> guardar(String valor, {required bool recordar}) async {
    try {
      await borrar();
      (recordar ? web.window.localStorage : web.window.sessionStorage).setItem(_clave, valor);
    } catch (_) {/* la sesión sigue viva mientras la pestaña esté abierta */}
  }

  @override
  Future<void> borrar() async {
    try {
      web.window.sessionStorage.removeItem(_clave);
      web.window.localStorage.removeItem(_clave);
    } catch (_) {}
  }
}

AlmacenSesion crearAlmacen() => AlmacenWeb();
