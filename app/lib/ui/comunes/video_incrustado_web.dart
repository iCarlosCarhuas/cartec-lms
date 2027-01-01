import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../dominio/video.dart';

class VideoIncrustado extends StatelessWidget {
  const VideoIncrustado({super.key, required this.video});
  final VideoExterno video;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: HtmlElementView.fromTagName(
            key: ValueKey('${video.proveedor}:${video.id}'),
            tagName: 'iframe',
            onElementCreated: (elemento) {
              final f = elemento as web.HTMLIFrameElement;
              // La dirección sale de VideoExterno (dominios fijos), nunca del usuario.
              f.src = video.urlReproductor.toString();
              f.title = 'Video de la lección en ${video.nombreProveedor}';
              f.allow = 'autoplay; fullscreen; picture-in-picture; encrypted-media';
              f.allowFullscreen = true;
              f.referrerPolicy = 'strict-origin-when-cross-origin';
              f.style
                ..border = 'none'
                ..width = '100%'
                ..height = '100%';
            },
          ),
        ),
      );
}
