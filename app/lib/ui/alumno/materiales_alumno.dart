import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../app.dart';
import '../../dominio/materiales.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import '../docente/materiales_docente.dart' show iconoMaterial;

/// Lista de materiales del curso para el alumno inscrito. La base solo le
/// devuelve los que ya están listos (RLS); el enlace se pide al tocar,
/// así nunca hay URL firmadas viejas en pantalla.
class SeccionMaterialesAlumno extends StatelessWidget {
  const SeccionMaterialesAlumno({super.key, required this.dep, required this.cursoId, required this.modulos});
  final Dependencias dep;
  final String cursoId;
  final List<Modulo> modulos;

  Future<void> _abrir(BuildContext context, MaterialCurso m) async {
    if (m.esVideo) {
      context.go('/materiales/${m.id}?curso=$cursoId');
      return;
    }
    try {
      final e = await dep.repo.enlaceMaterial(m.id);
      await launchUrl(Uri.parse(e.url), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
    } catch (e) {
      if (context.mounted) avisar(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<MaterialCurso>>(
        cargar: () => dep.repo.materiales(cursoId),
        esVacio: (l) => l.isEmpty,
        vacio: const SizedBox.shrink(), // sin materiales: la sección no aparece
        esqueleto: const SizedBox.shrink(),
        construir: (context, lista, _) {
          final leccion = {for (final m in modulos) for (final l in m.lecciones) l.id: l.titulo};
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: Espacio.xl),
            const EncabezadoSeccion(titulo: 'Materiales del curso'),
            const SizedBox(height: Espacio.l),
            Card(
              child: Column(children: [
                for (final m in lista)
                  ListTile(
                    leading: Icon(iconoMaterial(m.categoria), color: ColoresCartec.doradoTexto),
                    title: Text(m.titulo),
                    subtitle: Text('${leccion[m.leccionId] ?? 'General'} · ${formatoTamano(m.tamanoBytes)}'),
                    trailing: Icon(m.esVideo ? Icons.play_arrow : Icons.open_in_new),
                    onTap: () => _abrir(context, m),
                  ),
              ]),
            ),
          ]);
        },
      );
}

/// Reproductor de un video del curso (MP4 servido por CloudFront).
class PantallaVideo extends StatelessWidget {
  const PantallaVideo({super.key, required this.dep, required this.materialId, required this.cursoId});
  final Dependencias dep;
  final String materialId, cursoId;

  @override
  Widget build(BuildContext context) => VistaAsincrona<EnlaceMaterial>(
        cargar: () => dep.repo.enlaceMaterial(materialId),
        construir: (context, e, _) => ListView(children: [
          Contenido(
            anchoMax: 1100,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => context.go(cursoId.isEmpty ? '/mi-aprendizaje' : '/cursos/$cursoId'),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('Volver al curso'),
              ),
              const SizedBox(height: Espacio.s),
              EncabezadoSeccion(nivel: 1, titulo: e.material.titulo),
              const SizedBox(height: Espacio.l),
              if (e.material.esVideo)
                ReproductorVideo(url: e.url)
              else
                const EstadoVacio(icono: Icons.description_outlined, titulo: 'Este material no es un video'),
            ]),
          ),
        ]),
      );
}

class ReproductorVideo extends StatefulWidget {
  const ReproductorVideo({super.key, required this.url});
  final String url;
  @override
  State<ReproductorVideo> createState() => _ReproductorVideoState();
}

class _ReproductorVideoState extends State<ReproductorVideo> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  Object? _error;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (mounted) setState(() {});
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e);
    });
    _c.addListener(_cambio);
  }

  void _cambio() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c.removeListener(_cambio);
    _c.dispose();
    super.dispose();
  }

  String _tiempo(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return const EstadoVacio(
        icono: Icons.videocam_off_outlined,
        titulo: 'No se pudo reproducir el video',
        mensaje: 'Puede que el enlace haya vencido (vuelve a abrirlo) o que el video no esté en MP4 con H.264.',
      );
    }
    final v = _c.value;
    if (!v.isInitialized) {
      return const AspectRatio(aspectRatio: 16 / 9, child: Center(child: CircularProgressIndicator()));
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        AspectRatio(
          aspectRatio: v.aspectRatio,
          child: GestureDetector(
            onTap: () => v.isPlaying ? _c.pause() : _c.play(),
            child: VideoPlayer(_c),
          ),
        ),
        VideoProgressIndicator(
          _c,
          allowScrubbing: true,
          colors: const VideoProgressColors(playedColor: ColoresCartec.dorado),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Espacio.s),
          child: Row(children: [
            IconButton(
              tooltip: v.isPlaying ? 'Pausar' : 'Reproducir',
              onPressed: () => v.isPlaying ? _c.pause() : _c.play(),
              icon: Icon(v.isPlaying ? Icons.pause : Icons.play_arrow),
            ),
            IconButton(
              tooltip: 'Retroceder 10 segundos',
              onPressed: () => _c.seekTo(v.position - const Duration(seconds: 10)),
              icon: const Icon(Icons.replay_10),
            ),
            IconButton(
              tooltip: 'Adelantar 10 segundos',
              onPressed: () => _c.seekTo(v.position + const Duration(seconds: 10)),
              icon: const Icon(Icons.forward_10),
            ),
            const SizedBox(width: Espacio.s),
            Text('${_tiempo(v.position)} / ${_tiempo(v.duration)}'),
            const Spacer(),
            PopupMenuButton<double>(
              tooltip: 'Velocidad',
              initialValue: v.playbackSpeed,
              onSelected: _c.setPlaybackSpeed,
              itemBuilder: (_) => [for (final s in [0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem(value: s, child: Text('${s}x'))],
              child: Padding(padding: const EdgeInsets.all(Espacio.s), child: Text('${v.playbackSpeed}x')),
            ),
          ]),
        ),
      ]),
    );
  }
}
