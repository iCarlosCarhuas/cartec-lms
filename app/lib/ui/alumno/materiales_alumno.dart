import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show BrowserContextMenu;
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../app.dart';
import '../../config.dart';
import '../../dominio/materiales.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/marca_agua.dart';
import '../comunes/visor_pdf.dart';
import '../comunes/piezas.dart';
import '../comunes/reproductor_hls.dart';
import '../comunes/visor_paginas.dart';
import '../docente/materiales_docente.dart' show iconoMaterial;

/// Abre un material: video, PDF e imágenes se miran dentro del aula con
/// marca de agua. Word, Excel y PowerPoint no se pueden mostrar sin un
/// servicio de terceros, así que se descargan (el enlace vence en 2 min).
Future<void> abrirMaterial(BuildContext context, Dependencias dep, String cursoId, MaterialCurso m) async {
  if (m.seVeEnElAula) {
    context.go('/materiales/${m.id}?curso=$cursoId');
    return;
  }
  try {
    final e = await dep.repo.enlaceMaterial(m.id);
    final url = e.url ?? e.original;
    if (url == null) throw const ErrorLms(409, 'PREPARANDO', 'Este material se está preparando. Vuelve en unos minutos.');
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank');
  } catch (e) {
    if (context.mounted) avisar(context, e);
  }
}

/// Los archivos de una lección, agrupados como la clase: video, material
/// principal, ejercicios, fuentes y complementario.
class ArchivosDeLeccion extends StatelessWidget {
  const ArchivosDeLeccion({super.key, required this.dep, required this.cursoId, required this.leccionId});
  final Dependencias dep;
  final String cursoId, leccionId;

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<MaterialCurso>>(
        cargar: () async => (await dep.repo.materiales(cursoId)).where((m) => m.leccionId == leccionId).toList(),
        esVacio: (l) => l.isEmpty,
        vacio: const SizedBox.shrink(),
        esqueleto: const SizedBox.shrink(),
        construir: (context, lista, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (s, nombre) in seccionesMaterial)
            if (lista.any((m) => m.seccion == s)) ...[
              const SizedBox(height: Espacio.l),
              Text(nombre, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: Espacio.s),
              Card(
                child: Column(children: [
                  for (final m in lista.where((m) => m.seccion == s))
                    ListTile(
                      leading: Icon(iconoMaterial(m.categoria), color: ColoresCartec.doradoTexto),
                      title: Text(m.titulo),
                      subtitle: Text(formatoTamano(m.tamanoBytes)),
                      trailing: Icon(m.esVideo ? Icons.play_arrow : (m.seVeEnElAula ? Icons.visibility_outlined : Icons.download)),
                      onTap: () => abrirMaterial(context, dep, cursoId, m),
                    ),
                ]),
              ),
            ],
        ]),
      );
}

/// Lista de materiales del curso para el alumno inscrito. La base solo le
/// devuelve los que ya están listos (RLS); el enlace se pide al tocar,
/// así nunca hay URL firmadas viejas en pantalla.
class SeccionMaterialesAlumno extends StatelessWidget {
  const SeccionMaterialesAlumno(
      {super.key, required this.dep, required this.cursoId, required this.modulos, this.practica = false});
  final Dependencias dep;
  final String cursoId;
  final List<Modulo> modulos;

  /// true: solo los documentos de práctica (PDF, Word o imagen subidos
  /// tal cual); false: los demás materiales.
  final bool practica;

  Future<void> _abrir(BuildContext context, MaterialCurso m) => abrirMaterial(context, dep, cursoId, m);

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<MaterialCurso>>(
        // Los de una lección se ven dentro de la lección.
        cargar: () async =>
            (await dep.repo.materiales(cursoId)).where((m) => m.leccionId == null && m.esPractica == practica).toList(),
        esVacio: (l) => l.isEmpty,
        vacio: const SizedBox.shrink(), // sin materiales: la sección no aparece
        esqueleto: const SizedBox.shrink(),
        construir: (context, lista, _) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: Espacio.xl),
            EncabezadoSeccion(
                titulo: practica ? 'Práctica' : 'Materiales del curso',
                subtitulo: practica ? 'Las hojas de práctica del curso. Se abren aquí, con tu nombre de marca de agua.' : null),
            const SizedBox(height: Espacio.l),
            Card(
              child: Column(children: [
                for (final m in lista)
                  ListTile(
                    leading: Icon(iconoMaterial(m.categoria), color: ColoresCartec.doradoTexto),
                    title: Text(m.titulo),
                    subtitle: Text('${ubicacionMaterial(m, modulos, general: 'General')} · ${formatoTamano(m.tamanoBytes)}'),
                    trailing: Icon(m.esVideo ? Icons.play_arrow : (m.seVeEnElAula ? Icons.visibility_outlined : Icons.download)),
                    onTap: () => _abrir(context, m),
                  ),
              ]),
            ),
          ]);
        },
      );
}

/// Un material del curso dentro del aula: video, PDF o imagen, siempre con
/// la marca de agua de quien lo mira. El enlace firmado vence en minutos y
/// cada apertura queda registrada.
class PantallaVideo extends StatefulWidget {
  const PantallaVideo({super.key, required this.dep, required this.materialId, required this.cursoId});
  final Dependencias dep;
  final String materialId, cursoId;
  @override
  State<PantallaVideo> createState() => _PantallaVideoState();
}

class _PantallaVideoState extends State<PantallaVideo> {
  @override
  void initState() {
    super.initState();
    // Quita "Guardar como..." del clic derecho. Estorba, no protege.
    if (kIsWeb) BrowserContextMenu.disableContextMenu();
  }

  @override
  void dispose() {
    if (kIsWeb) BrowserContextMenu.enableContextMenu();
    super.dispose();
  }

  Widget _contenido(EnlaceMaterial e) {
    final m = e.material;
    switch (e.modo) {
      case ModoMaterial.paginas:
        return VisorPaginas(paginas: e.paginas, marcaAgua: e.marcaAgua);
      case ModoMaterial.hls:
        return ReproductorHls(url: '${Config.apiUrl}${e.hls}', marcaAgua: e.marcaAgua);
      case ModoMaterial.preparando:
        return const EstadoVacio(
          icono: Icons.hourglass_top_outlined,
          titulo: 'Se está preparando',
          mensaje: 'La academia acaba de subir este material. Vuelve a abrirlo en unos minutos.',
        );
      case ModoMaterial.original:
        break;
    }
    final url = e.url!;
    final Widget vista;
    if (m.esVideo) {
      return ReproductorVideo(url: url, marcaAgua: e.marcaAgua);
    } else if (m.tipoMime == 'application/pdf') {
      vista = VisorPdf(url: url, titulo: m.titulo);
    } else if (m.categoria == 'imagen') {
      vista = Image.network(url, fit: BoxFit.contain);
    } else {
      // Word, PowerPoint o Excel que no se pudo proteger: se baja (el
      // enlace vence en 2 minutos).
      return EstadoVacio(
        icono: Icons.description_outlined,
        titulo: 'Este archivo se descarga',
        mensaje: 'No se pudo preparar la versión para ver aquí.',
        accion: FilledButton.icon(
          onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication, webOnlyWindowName: '_blank'),
          icon: const Icon(Icons.download),
          label: const Text('Descargar'),
        ),
      );
    }
    return Card(clipBehavior: Clip.antiAlias, child: MarcaDeAgua(texto: e.marcaAgua, child: vista));
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<EnlaceMaterial>(
        cargar: () => widget.dep.repo.enlaceMaterial(widget.materialId),
        construir: (context, e, _) => ListView(children: [
          Contenido(
            anchoMax: 1100,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => context.go(widget.cursoId.isEmpty ? '/mi-aprendizaje' : '/cursos/${widget.cursoId}'),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('Volver al curso'),
              ),
              const SizedBox(height: Espacio.s),
              EncabezadoSeccion(nivel: 1, titulo: e.material.titulo),
              const SizedBox(height: Espacio.s),
              const Text('Material de uso personal. Lleva tu nombre y correo: no lo compartas.',
                  style: TextStyle(color: ColoresCartec.gris)),
              if (e.aviso != null || e.original != null) ...[
                const SizedBox(height: Espacio.m),
                // Solo lo ve quien gestiona el curso.
                Card(
                  color: ColoresCartec.crema,
                  child: Padding(
                    padding: const EdgeInsets.all(Espacio.m),
                    child: Wrap(spacing: Espacio.m, runSpacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      Text(e.aviso ?? 'Los alumnos ven esta versión protegida; el archivo original solo lo bajan docentes y admins.'),
                      if (e.original != null)
                        OutlinedButton.icon(
                          onPressed: () => launchUrl(Uri.parse(e.original!), webOnlyWindowName: '_blank'),
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Bajar el original'),
                        ),
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: Espacio.l),
              _contenido(e),
            ]),
          ),
        ]),
      );
}

class ReproductorVideo extends StatefulWidget {
  const ReproductorVideo({super.key, required this.url, this.marcaAgua = ''});
  final String url;
  final String marcaAgua;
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
            child: MarcaDeAgua(texto: widget.marcaAgua, child: VideoPlayer(_c)),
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
