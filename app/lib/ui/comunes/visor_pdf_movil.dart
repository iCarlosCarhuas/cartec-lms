import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../tema/tema_cartec.dart';

class VisorPdf extends StatelessWidget {
  const VisorPdf({super.key, required this.url, required this.titulo});
  final String url, titulo;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(Espacio.xl),
        child: FilledButton.icon(
          onPressed: () => launchUrl(Uri.parse(url)),
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('Abrir el documento'),
        ),
      );
}
