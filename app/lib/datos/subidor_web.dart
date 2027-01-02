import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'subidor.dart';

SubidorArchivos crearSubidor() => _SubidorWeb();

class _SubidorWeb implements SubidorArchivos {
  @override
  bool get disponible => true;

  @override
  Future<List<ArchivoElegido>> elegir({required List<String> extensiones}) {
    final listo = Completer<List<ArchivoElegido>>();
    final entrada = web.HTMLInputElement()
      ..type = 'file'
      ..multiple = true
      ..accept = extensiones.map((e) => '.$e').join(',');
    entrada.onchange = ((web.Event _) {
      final fs = entrada.files;
      final elegidos = <ArchivoElegido>[
        if (fs != null)
          for (var i = 0; i < fs.length; i++)
            if (fs.item(i) case final f?) ArchivoElegido(nombre: f.name, tamano: f.size, nativo: f),
      ];
      if (!listo.isCompleted) listo.complete(elegidos);
    }).toJS;
    entrada.addEventListener('cancel', ((web.Event _) {
      if (!listo.isCompleted) listo.complete(const []);
    }).toJS);
    entrada.click();
    return listo.future;
  }

  @override
  Future<String> fotoAchicada(ArchivoElegido archivo, {int lado = 256}) async {
    final f = archivo.nativo as web.File;
    final url = web.URL.createObjectURL(f);
    try {
      final img = web.HTMLImageElement()..src = url;
      await img.decode().toDart;
      final (w, h) = (img.naturalWidth, img.naturalHeight);
      if (w == 0 || h == 0) throw StateError('No se pudo leer la imagen.');
      final corte = w < h ? w : h;
      final lienzo = web.HTMLCanvasElement()
        ..width = lado
        ..height = lado;
      final ctx = lienzo.getContext('2d') as web.CanvasRenderingContext2D;
      ctx.drawImage(img, (w - corte) / 2, (h - corte) / 2, corte, corte, 0, 0, lado, lado);
      // Se dibuja de nuevo: la foto sale sin los datos EXIF (ubicación, equipo).
      return lienzo.toDataURL('image/jpeg', 0.82.toJS);
    } finally {
      web.URL.revokeObjectURL(url);
    }
  }

  @override
  Future<String?> enviar(
    String url,
    ArchivoElegido archivo, {
    required int inicio,
    required int fin,
    String? tipoContenido,
    required void Function(int enviados) alProgreso,
    required Cancelacion cancelacion,
  }) {
    if (cancelacion.cancelada) return Future.error(const SubidaCancelada());
    final archivoWeb = archivo.nativo as web.File;
    // slice no copia: el navegador lee del disco a medida que envía.
    final pedazo = archivoWeb.slice(inicio, fin);
    final listo = Completer<String?>();
    final xhr = web.XMLHttpRequest()..open('PUT', url);
    if (tipoContenido != null) xhr.setRequestHeader('Content-Type', tipoContenido);
    xhr.upload.onprogress = ((web.ProgressEvent e) => alProgreso(e.loaded)).toJS;
    xhr.onload = ((web.Event _) {
      if (xhr.status >= 200 && xhr.status < 300) {
        // S3 manda la ETag; el bucket la expone por CORS (ExposedHeaders).
        listo.complete(xhr.getResponseHeader('ETag'));
      } else {
        listo.completeError(StateError('El almacenamiento respondió ${xhr.status}.'));
      }
    }).toJS;
    xhr.onerror = ((web.Event _) {
      if (!listo.isCompleted) listo.completeError(StateError('Se cortó la conexión al subir.'));
    }).toJS;
    xhr.onabort = ((web.Event _) {
      if (!listo.isCompleted) listo.completeError(const SubidaCancelada());
    }).toJS;
    cancelacion.alCancelar = () => xhr.abort();
    xhr.send(pedazo);
    return listo.future.whenComplete(() => cancelacion.alCancelar = null);
  }
}
