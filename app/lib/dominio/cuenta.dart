/// Mi perfil, Ajustes y sesiones abiertas (migración 25).
library;

class PreferenciasCuenta {
  final String tema;
  final bool avisosAcceso, avisosClases;
  const PreferenciasCuenta({this.tema = 'sistema', this.avisosAcceso = true, this.avisosClases = true});
  PreferenciasCuenta.fromJson(Map<String, dynamic> j)
      : tema = (j['tema'] as String?) ?? 'sistema',
        avisosAcceso = (j['avisos_acceso'] as bool?) ?? true,
        avisosClases = (j['avisos_clases'] as bool?) ?? true;
}

class MiPerfil {
  final String nombre;
  final String? email, telefono, foto, codigo;
  final List<String> roles;
  final PreferenciasCuenta preferencias;
  MiPerfil.fromJson(Map<String, dynamic> j)
      : nombre = j['nombre'] as String,
        email = j['email'] as String?,
        telefono = j['telefono'] as String?,
        foto = j['foto'] as String?,
        codigo = j['codigo'] as String?,
        roles = ((j['roles'] as List?) ?? const []).cast<String>(),
        preferencias = PreferenciasCuenta.fromJson((j['preferencias'] as Map?)?.cast<String, dynamic>() ?? const {});
}

/// Dónde está abierta la cuenta. Nunca trae el token.
class SesionAbierta {
  final String id, dispositivo, creada, ultima;
  final bool actual;
  SesionAbierta.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        dispositivo = j['dispositivo'] as String,
        creada = j['creada'] as String,
        ultima = j['ultima'] as String,
        actual = j['actual'] as bool;
}

/// Teléfono con el mismo criterio que la base: + opcional al inicio,
/// números y espacios, de 6 a 20 cifras.
String? errorTelefono(String t) {
  final v = t.trim();
  if (v.isEmpty) return null;
  final forma = RegExp(r'^\+?[0-9 ]+$').hasMatch(v);
  final cifras = v.replaceAll(RegExp(r'[^0-9]'), '').length;
  if (!forma || cifras < 6 || cifras > 20 || v.length > 20) return 'Solo números (puede empezar con +), de 6 a 20 cifras.';
  return null;
}
