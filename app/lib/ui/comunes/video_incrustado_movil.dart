import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../dominio/video.dart';
import '../../tema/tema_cartec.dart';
import 'estados.dart';

class VideoIncrustado extends StatelessWidget {
  const VideoIncrustado({super.key, required this.video});
  final VideoExterno video;

  Future<void> _abrir(BuildContext context) async {
    if (!await launchUrl(video.urlPagina, mode: LaunchMode.externalApplication) && context.mounted) {
      avisar(context, 'No pudimos abrir el video.');
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Ver el video de la lección en ${video.nombreProveedor}',
        child: InkWell(
          onTap: () => _abrir(context),
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(colors: [ColoresCartec.azulMarino, ColoresCartec.azulProfundo]),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const CircleAvatar(
                  radius: 36,
                  backgroundColor: ColoresCartec.dorado,
                  child: Icon(Icons.play_arrow_rounded, size: 44, color: ColoresCartec.azulMarino),
                ),
                const SizedBox(height: Espacio.l),
                const Text('Ver el video',
                    style: TextStyle(color: ColoresCartec.crema, fontWeight: FontWeight.w800, fontSize: 18)),
                Text('Se abre en ${video.nombreProveedor}', style: const TextStyle(color: ColoresCartec.doradoClaro)),
              ]),
            ),
          ),
        ),
      );
}
