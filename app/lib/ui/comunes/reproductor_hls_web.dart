import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'marca_agua.dart';

/// hls.js (cargado por web/index.html desde nuestro propio sitio).
@JS('Hls')
extension type _Hls._(JSObject _) implements JSObject {
  external _Hls();
  external static bool isSupported();
  external void loadSource(String url);
  external void attachMedia(web.HTMLVideoElement video);
  external void destroy();
}

@JS('Hls')
external JSAny? get _claseHls;

class ReproductorHls extends StatefulWidget {
  const ReproductorHls({super.key, required this.url, this.marcaAgua = ''});
  final String url;
  final String marcaAgua;
  @override
  State<ReproductorHls> createState() => _ReproductorHlsState();
}

class _ReproductorHlsState extends State<ReproductorHls> {
  _Hls? _hls;

  @override
  void dispose() {
    _hls?.destroy();
    super.dispose();
  }

  void _preparar(web.HTMLVideoElement v) {
    v
      ..controls = true
      ..preload = 'metadata'
      ..disablePictureInPicture = true
      ..setAttribute('controlsList', 'nodownload noremoteplayback')
      ..setAttribute('playsinline', '')
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = '#000';
    // Sin menú "Guardar video como…" (estorba, no protege: el archivo
    // real son trozos cifrados que no sirven sueltos).
    v.oncontextmenu = ((web.Event e) => e.preventDefault()).toJS;
    if (_claseHls != null && _Hls.isSupported()) {
      _hls = _Hls()
        ..loadSource(widget.url)
        ..attachMedia(v);
    } else {
      // Safari reproduce HLS (con AES-128) por sí mismo.
      v.src = widget.url;
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: MarcaDeAgua(
            texto: widget.marcaAgua,
            child: HtmlElementView.fromTagName(
              key: ValueKey(widget.url),
              tagName: 'video',
              onElementCreated: (e) => _preparar(e as web.HTMLVideoElement),
            ),
          ),
        ),
      );
}
