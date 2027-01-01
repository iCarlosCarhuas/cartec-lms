import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

class VisorPdf extends StatelessWidget {
  const VisorPdf({super.key, required this.url, required this.titulo});
  final String url, titulo;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: (MediaQuery.sizeOf(context).height * 0.78).clamp(420, 1400),
        child: HtmlElementView.fromTagName(
          key: ValueKey(url),
          tagName: 'iframe',
          onElementCreated: (elemento) {
            final f = elemento as web.HTMLIFrameElement;
            // La URL es el enlace firmado que dio nuestra API (vence en
            // minutos). "#toolbar=0" oculta los botones de descargar e
            // imprimir del visor del navegador: estorba, no protege.
            f.src = '$url#toolbar=0&navpanes=0';
            f.title = titulo;
            f.referrerPolicy = 'no-referrer';
            f.style
              ..border = 'none'
              ..width = '100%'
              ..height = '100%';
          },
        ),
      );
}
