import 'subidor.dart';

SubidorArchivos crearSubidor() => _SubidorNoDisponible();

/// En Android e iOS la subida llegará con un selector de archivos nativo.
/// Mientras tanto, los docentes suben desde la versión web.
class _SubidorNoDisponible implements SubidorArchivos {
  @override
  bool get disponible => false;

  @override
  Future<String> fotoAchicada(ArchivoElegido archivo, {int lado = 256}) =>
      throw UnsupportedError('Por ahora la foto se cambia desde la versión web del aula.');

  @override
  Future<List<ArchivoElegido>> elegir({required List<String> extensiones}) =>
      throw UnsupportedError('Por ahora los materiales se suben desde la versión web del aula.');

  @override
  Future<String?> enviar(String url, ArchivoElegido archivo,
          {required int inicio,
          required int fin,
          String? tipoContenido,
          required void Function(int enviados) alProgreso,
          required Cancelacion cancelacion}) =>
      throw UnsupportedError('Por ahora los materiales se suben desde la versión web del aula.');
}
