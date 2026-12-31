import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'almacen.dart';

/// Android: Keystore. iOS/macOS: Keychain. Windows/Linux: almacén del sistema.
class AlmacenMovil implements AlmacenSesion {
  static const _clave = 'cartec.sesion';
  final _seguro = const FlutterSecureStorage();

  @override
  Future<String?> leer() async {
    try {
      return await _seguro.read(key: _clave);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> guardar(String valor, {required bool recordar}) async {
    // En el celular la sesión siempre se recuerda: el dispositivo ya está
    // protegido por su bloqueo de pantalla.
    try {
      await _seguro.write(key: _clave, value: valor);
    } catch (_) {}
  }

  @override
  Future<void> borrar() async {
    try {
      await _seguro.delete(key: _clave);
    } catch (_) {}
  }
}

AlmacenSesion crearAlmacen() => AlmacenMovil();
