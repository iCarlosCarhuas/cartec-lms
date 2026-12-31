/// PUERTO: dónde se guarda el token de sesión entre visitas.
///
/// Hay dos adaptadores y Dart elige uno al compilar (import condicional):
///   * web:   almacen_web.dart   → sessionStorage o localStorage (package:web)
///   * móvil: almacen_movil.dart → Keychain / Keystore (flutter_secure_storage)
/// Así la app compila a WebAssembly (sin dart:html) y en el celular usa
/// el almacenamiento cifrado del sistema.
library;

import 'almacen_movil.dart' if (dart.library.js_interop) 'almacen_web.dart' as impl;

abstract class AlmacenSesion {
  Future<String?> leer();

  /// `recordar` = mantener la sesión al cerrar el navegador.
  Future<void> guardar(String valor, {required bool recordar});
  Future<void> borrar();

  factory AlmacenSesion() => impl.crearAlmacen();
}
