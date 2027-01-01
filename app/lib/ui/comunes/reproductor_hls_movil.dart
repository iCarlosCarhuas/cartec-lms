import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'estados.dart';
import 'marca_agua.dart';

class ReproductorHls extends StatefulWidget {
  const ReproductorHls({super.key, required this.url, this.marcaAgua = ''});
  final String url;
  final String marcaAgua;
  @override
  State<ReproductorHls> createState() => _ReproductorHlsState();
}

class _ReproductorHlsState extends State<ReproductorHls> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url), formatHint: VideoFormat.hls);
  Object? _error;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (mounted) setState(() {});
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e);
    });
    _c.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return const EstadoVacio(icono: Icons.videocam_off_outlined, titulo: 'No se pudo reproducir el video', mensaje: 'Vuelve a abrirlo.');
    }
    final v = _c.value;
    if (!v.isInitialized) return const AspectRatio(aspectRatio: 16 / 9, child: Center(child: CircularProgressIndicator()));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        AspectRatio(
          aspectRatio: v.aspectRatio,
          child: GestureDetector(
            onTap: () => v.isPlaying ? _c.pause() : _c.play(),
            child: MarcaDeAgua(texto: widget.marcaAgua, child: VideoPlayer(_c)),
          ),
        ),
        VideoProgressIndicator(_c, allowScrubbing: true),
        IconButton(
          tooltip: v.isPlaying ? 'Pausar' : 'Reproducir',
          onPressed: () => v.isPlaying ? _c.pause() : _c.play(),
          icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow),
        ),
      ]),
    );
  }
}
