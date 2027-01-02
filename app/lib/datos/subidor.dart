/// PUERTO: elegir un archivo del dispositivo y enviar un pedazo a una URL.
///
/// Igual que el almacén de sesión, Dart elige la implementación al
/// compilar: en la web usa XMLHttpRequest (para ver el progreso de
/// subida) y Blob.slice (para mandar el archivo por partes sin cargarlo
/// entero en memoria). En el celular, por ahora, avisa que se use la web.
library;

import 'subidor_movil.dart' if (dart.library.js_interop) 'subidor_web.dart' as impl;

/// Un archivo elegido. `nativo` es el objeto de la plataforma (File de la web).
class ArchivoElegido {
  const ArchivoElegido({required this.nombre, required this.tamano, this.nativo});
  final String nombre;
  final int tamano;
  final Object? nativo;
}

/// Permite cortar una subida en curso.
class Cancelacion {
  bool _cancelada = false;
  void Function()? _alCancelar;
  bool get cancelada => _cancelada;
  void cancelar() {
    _cancelada = true;
    _alCancelar?.call();
  }

  /// Lo usa el adaptador para abortar la petición en curso.
  set alCancelar(void Function()? f) => _alCancelar = f;
}

class SubidaCancelada implements Exception {
  const SubidaCancelada();
  @override
  String toString() => 'Subida cancelada.';
}

abstract class SubidorArchivos {
  /// Uno o varios archivos; lista vacía si la persona cerró el selector.
  Future<List<ArchivoElegido>> elegir({required List<String> extensiones});

  /// PUT de los bytes [inicio, fin) a `url`. Devuelve la ETag de S3.
  Future<String?> enviar(
    String url,
    ArchivoElegido archivo, {
    required int inicio,
    required int fin,
    String? tipoContenido,
    required void Function(int enviados) alProgreso,
    required Cancelacion cancelacion,
  });

  bool get disponible;

  /// Foto de perfil: recorta al centro en cuadrado, la achica a [lado]
  /// píxeles y la devuelve como JPEG en data URL (unos 20-40 KB).
  Future<String> fotoAchicada(ArchivoElegido archivo, {int lado = 256});

  factory SubidorArchivos() => impl.crearSubidor();
}
