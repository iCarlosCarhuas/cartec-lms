import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import '../comunes/texto_leccion.dart';
import '../publico/curso.dart' show duracion, iconoLeccion;

/// Una lección: contenido, botón de completar y navegación anterior/siguiente.
/// En escritorio, el temario queda a la izquierda para no perderse.
class PantallaLeccion extends StatefulWidget {
  const PantallaLeccion({super.key, required this.dep, required this.leccionId, required this.cursoId});
  final Dependencias dep;
  final String leccionId, cursoId;
  @override
  State<PantallaLeccion> createState() => _PantallaLeccionState();
}

class _Datos {
  _Datos(this.curso, this.contenido);
  final DetalleCurso curso;
  final ContenidoLeccion contenido;
}

class _PantallaLeccionState extends State<PantallaLeccion> {
  bool _marcando = false;
  bool? _completadaLocal;

  Future<_Datos> _cargar() async {
    // Las dos peticiones salen a la vez (no una después de la otra).
    final r = await Future.wait([
      widget.dep.repo.curso(widget.cursoId),
      widget.dep.repo.contenido(widget.leccionId),
    ]);
    return _Datos(r[0] as DetalleCurso, r[1] as ContenidoLeccion);
  }

  Future<void> _completar(Leccion? siguiente) async {
    setState(() => _marcando = true);
    try {
      await widget.dep.repo.completar(widget.leccionId);
      if (!mounted) return;
      setState(() => _completadaLocal = true);
      avisar(context, siguiente == null ? '¡Terminaste la última lección!' : 'Lección completada. ¡Sigue así!', exito: true);
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _marcando = false);
    }
  }

  Future<void> _abrirVideo(String url) async {
    final uri = Uri.parse(url);
    // Solo abrimos los dominios permitidos (la base ya lo exige; aquí lo
    // revisamos otra vez porque abrir enlaces es una acción sensible).
    const permitidos = {'www.youtube.com', 'youtu.be', 'player.vimeo.com'};
    if (uri.scheme != 'https' || !permitidos.contains(uri.host)) {
      avisar(context, 'Este enlace de video no es válido.');
      return;
    }
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) {
      avisar(context, 'No pudimos abrir el video.');
    }
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<_Datos>(
        cargar: _cargar,
        construir: (context, d, _) {
          final todas = [for (final m in d.curso.modulos) ...m.lecciones];
          final i = todas.indexWhere((l) => l.id == widget.leccionId);
          final actual = i >= 0 ? todas[i] : null;
          final anterior = i > 0 ? todas[i - 1] : null;
          final siguiente = (i >= 0 && i < todas.length - 1) ? todas[i + 1] : null;
          final completada = _completadaLocal ?? actual?.completada ?? false;

          final cuerpo = ListView(children: [
            Contenido(
              anchoMax: 820,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => context.go('/cursos/${widget.cursoId}'),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(d.curso.curso.titulo, overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(height: Espacio.s),
                if (i >= 0)
                  Text('Lección ${i + 1} de ${todas.length}',
                      style: const TextStyle(color: ColoresCartec.doradoTexto, fontWeight: FontWeight.w800)),
                const SizedBox(height: Espacio.xs),
                Semantics(
                  header: true,
                  child: Text(actual?.titulo ?? 'Lección', style: Theme.of(context).textTheme.headlineMedium),
                ),
                if (actual?.duracionMin != null) ...[
                  const SizedBox(height: Espacio.s),
                  Row(children: [
                    const Icon(Icons.schedule, size: 16, color: ColoresCartec.gris),
                    const SizedBox(width: Espacio.xs),
                    Text(duracion(actual!.duracionMin!), style: const TextStyle(color: ColoresCartec.gris)),
                  ]),
                ],
                const SizedBox(height: Espacio.xl),
                if (d.contenido.urlVideo != null) ...[
                  _TarjetaVideo(onTap: () => _abrirVideo(d.contenido.urlVideo!)),
                  const SizedBox(height: Espacio.xl),
                ],
                if (d.contenido.cuerpo.trim().isNotEmpty)
                  Card(
                    child: Padding(padding: const EdgeInsets.all(Espacio.xl), child: TextoLeccion(d.contenido.cuerpo)),
                  ),
                if (d.contenido.tieneArchivo) ...[
                  const SizedBox(height: Espacio.l),
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.attach_file),
                      title: Text('Esta lección tiene un archivo adjunto'),
                      subtitle: Text('La descarga se habilitará pronto.'),
                    ),
                  ),
                ],
                const SizedBox(height: Espacio.xl),
                _BarraAcciones(
                  completada: completada,
                  marcando: _marcando,
                  onCompletar: () => _completar(siguiente),
                  anterior: anterior == null ? null : () => context.go('/lecciones/${anterior.id}?curso=${widget.cursoId}'),
                  siguiente: siguiente == null ? null : () => context.go('/lecciones/${siguiente.id}?curso=${widget.cursoId}'),
                  alTerminar: siguiente == null ? () => context.go('/cursos/${widget.cursoId}') : null,
                ),
                const SizedBox(height: Espacio.xxl),
              ]),
            ),
          ]);

          if (MediaQuery.sizeOf(context).width < 1100) return cuerpo;
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 300, child: _Temario(curso: d.curso, actualId: widget.leccionId, cursoId: widget.cursoId)),
            const VerticalDivider(width: 1),
            Expanded(child: cuerpo),
          ]);
        },
      );
}

class _TarjetaVideo extends StatelessWidget {
  const _TarjetaVideo({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Ver el video de la lección',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(colors: [ColoresCartec.azulMarino, ColoresCartec.azulProfundo]),
              ),
              child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                CircleAvatar(
                  radius: 36,
                  backgroundColor: ColoresCartec.dorado,
                  child: Icon(Icons.play_arrow_rounded, size: 44, color: ColoresCartec.azulMarino),
                ),
                SizedBox(height: Espacio.l),
                Text('Ver el video', style: TextStyle(color: ColoresCartec.crema, fontWeight: FontWeight.w800, fontSize: 18)),
                Text('Se abre en YouTube o Vimeo', style: TextStyle(color: ColoresCartec.doradoClaro)),
              ]),
            ),
          ),
        ),
      );
}

class _BarraAcciones extends StatelessWidget {
  const _BarraAcciones({
    required this.completada,
    required this.marcando,
    required this.onCompletar,
    this.anterior,
    this.siguiente,
    this.alTerminar,
  });
  final bool completada, marcando;
  final VoidCallback onCompletar;
  final VoidCallback? anterior, siguiente, alTerminar;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: Espacio.m,
        runSpacing: Espacio.m,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(onPressed: anterior, icon: const Icon(Icons.chevron_left), label: const Text('Anterior')),
          if (completada)
            const Insignia('Completada', tono: TonoInsignia.exito, icono: Icons.check_circle)
          else
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: ColoresCartec.exito),
              onPressed: marcando ? null : onCompletar,
              icon: marcando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.check),
              label: const Text('Marcar como completada'),
            ),
          if (siguiente != null)
            FilledButton.icon(onPressed: siguiente, icon: const Icon(Icons.chevron_right), label: const Text('Siguiente'))
          else
            FilledButton.icon(onPressed: alTerminar, icon: const Icon(Icons.flag_outlined), label: const Text('Volver al curso')),
        ],
      );
}

class _Temario extends StatelessWidget {
  const _Temario({required this.curso, required this.actualId, required this.cursoId});
  final DetalleCurso curso;
  final String actualId, cursoId;
  @override
  Widget build(BuildContext context) => Container(
        color: ColoresCartec.blanco,
        child: ListView(padding: const EdgeInsets.symmetric(vertical: Espacio.l), children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Espacio.l),
            child: Text('Temario', style: Theme.of(context).textTheme.titleMedium),
          ),
          if (curso.avance != null)
            Padding(
              padding: const EdgeInsets.all(Espacio.l),
              child: BarraAvance(porcentaje: curso.avance!.porcentaje, alto: 8),
            ),
          for (final m in curso.modulos) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(Espacio.l, Espacio.l, Espacio.l, Espacio.xs),
              child: Text(m.titulo.toUpperCase(),
                  style: const TextStyle(fontSize: 12, letterSpacing: 1, fontWeight: FontWeight.w800, color: ColoresCartec.doradoTexto)),
            ),
            for (final l in m.lecciones)
              ListTile(
                dense: true,
                selected: l.id == actualId,
                selectedTileColor: ColoresCartec.crema,
                leading: Icon(l.completada ? Icons.check_circle : iconoLeccion(l.tipo),
                    size: 20, color: l.completada ? ColoresCartec.exito : ColoresCartec.gris),
                title: Text(l.titulo, maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => context.go('/lecciones/${l.id}?curso=$cursoId'),
              ),
          ],
        ]),
      );
}
