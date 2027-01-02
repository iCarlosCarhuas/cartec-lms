import 'dart:math';

import '../datos/api_lms.dart';
import '../datos/subidor.dart';
import '../dominio/materiales.dart';
import '../dominio/modelos.dart';

/// Orquesta una subida de principio a fin, sin saber nada de la UI:
///   1. pide permiso y URL a la API (que primero consulta la base),
///   2. envía el archivo directo a S3, de una vez o por partes,
///   3. avisa a la API, que comprueba en S3 tamaño y tipo reales.
/// Si algo falla o la persona cancela, se avisa a la API para que borre
/// la fila y el objeto a medias.
class SubidaMaterial {
  SubidaMaterial(this.repo, this.subidor);
  final RepositorioLms repo;
  final SubidorArchivos subidor;
  final cancelacion = Cancelacion();

  static const reintentos = 3;
  static const lote = 20;

  void cancelar() => cancelacion.cancelar();

  /// Devuelve el id del material ya listo.
  Future<String> subir({
    required String cursoId,
    required ArchivoElegido archivo,
    required String titulo,
    String? moduloId,
    String? leccionId,
    String seccion = 'material',
    required void Function(int enviados, int total) alProgreso,
  }) async {
    final problema = problemaArchivo(archivo.nombre, archivo.tamano);
    if (problema != null) throw ErrorLms(0, 'ARCHIVO_NO_PERMITIDO', problema);
    final tipo = tiposPermitidos[extensionDe(archivo.nombre)]!;

    final plan = await repo.prepararSubida(cursoId,
        titulo: titulo, nombreArchivo: archivo.nombre, tipoMime: tipo.mime, tamanoBytes: archivo.tamano, moduloId: moduloId, leccionId: leccionId, seccion: seccion);
    final uploadId = plan is PlanEnPartes ? plan.uploadId : null;
    try {
      switch (plan) {
        case PlanSimple(:final url):
          await _conReintentos(() => subidor.enviar(url, archivo,
              inicio: 0,
              fin: archivo.tamano,
              tipoContenido: tipo.mime, // va dentro de la firma: debe ser el mismo
              alProgreso: (n) => alProgreso(n, archivo.tamano),
              cancelacion: cancelacion));
          await repo.completarSubida(plan.materialId);
        case PlanEnPartes():
          final etags = await _enPartes(plan, archivo, alProgreso);
          await repo.completarSubida(plan.materialId, uploadId: uploadId, etags: etags);
      }
      alProgreso(archivo.tamano, archivo.tamano);
      return plan.materialId;
    } catch (_) {
      try {
        await repo.cancelarSubida(plan.materialId, uploadId: uploadId);
      } catch (_) {
        // Si tampoco se pudo avisar, S3 borra la subida a medias en un día.
      }
      rethrow;
    }
  }

  Future<Map<int, String>> _enPartes(
      PlanEnPartes plan, ArchivoElegido archivo, void Function(int, int) alProgreso) async {
    final urls = Map<int, String>.of(plan.urls);
    final etags = <int, String>{};
    var enviadoAntes = 0;
    for (var n = 1; n <= plan.totalPartes; n++) {
      if (cancelacion.cancelada) throw const SubidaCancelada();
      if (!urls.containsKey(n)) {
        // Las URL vencen: se piden por lotes, a medida que avanza.
        final numeros = [for (var i = n; i <= min(n + lote - 1, plan.totalPartes); i++) i];
        urls.addAll(await repo.urlsPartes(plan.materialId, plan.uploadId, numeros));
      }
      final inicio = (n - 1) * plan.tamanoParte;
      final fin = min(n * plan.tamanoParte, archivo.tamano);
      final etag = await _conReintentos(() => subidor.enviar(urls[n]!, archivo,
          inicio: inicio,
          fin: fin,
          alProgreso: (enviados) => alProgreso(enviadoAntes + enviados, archivo.tamano),
          cancelacion: cancelacion));
      if (etag == null || etag.isEmpty) {
        throw const ErrorLms(0, 'SUBIDA_INCOMPLETA',
            'El almacenamiento no devolvió la ETag de la parte. Revisa el CORS del bucket (ExposedHeaders: ETag).');
      }
      etags[n] = etag;
      enviadoAntes += fin - inicio;
    }
    return etags;
  }

  /// Un corte de red en una parte no tira toda la subida: se reintenta.
  Future<T> _conReintentos<T>(Future<T> Function() f) async {
    for (var intento = 1;; intento++) {
      try {
        return await f();
      } on SubidaCancelada {
        rethrow;
      } catch (_) {
        if (intento >= reintentos || cancelacion.cancelada) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 500 * intento));
      }
    }
  }
}
