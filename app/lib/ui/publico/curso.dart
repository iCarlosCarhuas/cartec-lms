import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import '../alumno/materiales_alumno.dart';
import '../alumno/ejercicios_alumno.dart';

IconData iconoLeccion(String tipo) => switch (tipo) {
      'video' => Icons.play_circle_outline,
      'archivo' => Icons.description_outlined,
      _ => Icons.article_outlined,
    };

String duracion(int minutos) {
  if (minutos < 60) return '$minutos min';
  final h = minutos ~/ 60, m = minutos % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// Detalle de un curso: qué aprenderás, temario y tu avance.
/// La acción principal cambia según quién mira: visitante → entrar;
/// alumno sin inscribir → inscribirse; inscrito → continuar.
class PantallaCurso extends StatefulWidget {
  const PantallaCurso({super.key, required this.dep, required this.cursoId});
  final Dependencias dep;
  final String cursoId;
  @override
  State<PantallaCurso> createState() => _PantallaCursoState();
}

class _PantallaCursoState extends State<PantallaCurso> {
  bool _inscribiendo = false;
  Key _clave = UniqueKey();

  Future<void> _inscribirme() async {
    setState(() => _inscribiendo = true);
    try {
      await widget.dep.repo.inscribirme(widget.cursoId);
      if (!mounted) return;
      avisar(context, '¡Listo! Ya estás inscrito. Empieza por la primera lección.', exito: true);
      setState(() => _clave = UniqueKey());
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _inscribiendo = false);
    }
  }

  Leccion? _siguiente(DetalleCurso d) {
    for (final m in d.modulos) {
      for (final l in m.lecciones) {
        if (!l.completada) return l;
      }
    }
    return null;
  }

  void _abrir(Leccion l, DetalleCurso d) {
    if (!d.inscrito) {
      avisar(context, widget.dep.sesion.conectado ? 'Inscríbete para ver las lecciones.' : 'Entra al aula para ver las lecciones.');
      return;
    }
    context.go('/lecciones/${l.id}?curso=${widget.cursoId}');
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<DetalleCurso>(
        key: _clave,
        cargar: () => widget.dep.repo.curso(widget.cursoId),
        construir: (context, d, recargar) => RefreshIndicator(
          onRefresh: recargar,
          child: ListView(children: [
            _encabezado(context, d),
            Contenido(
              child: LayoutBuilder(builder: (context, c) {
                final temario = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _temario(context, d),
                  // Solo inscritos (o quien gestiona) piden la lista; la base decide qué ve cada uno.
                  if (d.inscrito || widget.dep.perfil.puedeEnsenar)
                    SeccionMaterialesAlumno(dep: widget.dep, cursoId: widget.cursoId, modulos: d.modulos),
                  if (d.inscrito)
                    SeccionMaterialesAlumno(dep: widget.dep, cursoId: widget.cursoId, modulos: d.modulos, practica: true),
                  if (d.inscrito) SeccionPracticaAlumno(dep: widget.dep, cursoId: widget.cursoId),
                ]);
                final lateral = _lateral(context, d);
                if (c.maxWidth < 880) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    lateral,
                    const SizedBox(height: Espacio.xl),
                    temario,
                  ]);
                }
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 3, child: temario),
                  const SizedBox(width: Espacio.xl),
                  Expanded(flex: 2, child: lateral),
                ]);
              }),
            ),
          ]),
        ),
      );

  Widget _encabezado(BuildContext context, DetalleCurso d) {
    final (icono, _) = iconoArea(d.curso.categoria);
    return Container(
      color: ColoresCartec.azulMarino,
      child: Contenido(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: ColoresCartec.doradoClaro, padding: EdgeInsets.zero),
            onPressed: () => context.go('/cursos'),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: const Text('Todos los cursos'),
          ),
          const SizedBox(height: Espacio.m),
          Wrap(spacing: Espacio.s, runSpacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Icon(icono, color: ColoresCartec.doradoClaro),
            if (d.curso.categoria != null)
              Text(d.curso.categoria!.toUpperCase(),
                  style: const TextStyle(color: ColoresCartec.doradoClaro, letterSpacing: 2, fontWeight: FontWeight.w800)),
            if (d.curso.estado != 'publicado') insigniaEstadoCurso(d.curso.estado),
          ]),
          const SizedBox(height: Espacio.s),
          Semantics(
            header: true,
            child: Text(d.curso.titulo,
                style: Theme.of(context).textTheme.headlineLarge?.copyWith(color: ColoresCartec.crema)),
          ),
          const SizedBox(height: Espacio.m),
          if (d.curso.descripcion.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Text(d.curso.descripcion,
                  style: const TextStyle(color: ColoresCartec.doradoClaro, fontSize: 17, height: 1.5)),
            ),
          const SizedBox(height: Espacio.l),
          Wrap(spacing: Espacio.xl, runSpacing: Espacio.s, children: [
            if (d.curso.autor != null) _Dato(Icons.person_outline, 'Autor: ${d.curso.autor}'),
            if (d.curso.docentes.where((x) => x != d.curso.autor).isNotEmpty)
              _Dato(Icons.co_present_outlined, 'A cargo: ${d.curso.docentes.where((x) => x != d.curso.autor).join(', ')}'),
            _Dato(Icons.view_module_outlined, '${d.modulos.length} módulos'),
            _Dato(Icons.play_lesson_outlined, '${d.totalLecciones} lecciones'),
            if (d.duracionTotalMin > 0) _Dato(Icons.schedule, duracion(d.duracionTotalMin)),
            if (d.evaluaciones.isNotEmpty) _Dato(Icons.quiz_outlined, '${d.evaluaciones.length} evaluaciones'),
          ]),
        ]),
      ),
    );
  }

  Widget _lateral(BuildContext context, DetalleCurso d) {
    final siguiente = _siguiente(d);
    final conectado = widget.dep.sesion.conectado;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Espacio.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (d.inscrito && d.avance != null) ...[
            Text('Tu avance', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Espacio.m),
            BarraAvance(porcentaje: d.avance!.porcentaje),
            const SizedBox(height: Espacio.s),
            Text('${d.avance!.completadas} de ${d.avance!.total} lecciones completadas',
                style: const TextStyle(color: ColoresCartec.gris)),
            const SizedBox(height: Espacio.xl),
            if (siguiente != null)
              FilledButton.icon(
                onPressed: () => _abrir(siguiente, d),
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(d.avance!.completadas == 0 ? 'Empezar el curso' : 'Continuar: ${siguiente.titulo}',
                    overflow: TextOverflow.ellipsis),
              )
            else
              const Insignia('Terminaste todas las lecciones', tono: TonoInsignia.exito, icono: Icons.emoji_events_outlined),
          ] else if (!conectado) ...[
            Text('¿Te interesa este curso?', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Espacio.s),
            const Text('Entra con tu cuenta de la academia para inscribirte y guardar tu avance. Si aún no tienes acceso, consulta con Academia CARTEC.',
                style: TextStyle(color: ColoresCartec.gris)),
            const SizedBox(height: Espacio.l),
            FilledButton(
              onPressed: () => context.go('/ingresar?volver=${Uri.encodeComponent('/cursos/${widget.cursoId}')}'),
              child: const Text('Entrar para inscribirme'),
            ),
          ] else if (d.curso.estado == 'publicado') ...[
            Text('Empieza hoy', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Espacio.s),
            const Text('Está incluido en tu acceso. Tu avance se guarda solo.', style: TextStyle(color: ColoresCartec.gris)),
            const SizedBox(height: Espacio.l),
            FilledButton.icon(
              onPressed: _inscribiendo ? null : _inscribirme,
              icon: _inscribiendo
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.how_to_reg),
              label: Text(_inscribiendo ? 'Inscribiendo...' : 'Inscribirme'),
            ),
          ] else
            const Text('Este curso es un borrador: los alumnos todavía no lo ven.'),
          if (widget.dep.perfil.puedeEnsenar) ...[
            const SizedBox(height: Espacio.l),
            OutlinedButton.icon(
              onPressed: () => context.go('/ensenar/cursos/${widget.cursoId}'),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Editar este curso'),
            ),
          ],
          if (d.evaluaciones.isNotEmpty) ...[
            const SizedBox(height: Espacio.xl),
            const Divider(),
            const SizedBox(height: Espacio.l),
            Text('Evaluaciones', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: Espacio.s),
            for (final e in d.evaluaciones)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(e.esFinal ? Icons.workspace_premium_outlined : Icons.quiz_outlined,
                    color: ColoresCartec.doradoTexto),
                title: Text(e.titulo),
                subtitle: Text(e.esFinal ? 'Evaluación final: al aprobarla recibes tu certificado' : 'Evaluación de módulo'),
                trailing: d.inscrito ? const Icon(Icons.chevron_right) : null,
                onTap: d.inscrito ? () => context.go('/evaluaciones/${e.id}?curso=${widget.cursoId}') : null,
              ),
          ],
        ]),
      ),
    );
  }

  Widget _temario(BuildContext context, DetalleCurso d) {
    if (d.modulos.isEmpty) {
      return const EstadoVacio(icono: Icons.view_module_outlined, titulo: 'Este curso aún no tiene módulos');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const EncabezadoSeccion(titulo: 'Temario'),
      const SizedBox(height: Espacio.l),
      for (final (i, m) in d.modulos.indexed) ...[
        Card(
          child: ExpansionTile(
            initiallyExpanded: i == 0 || m.lecciones.any((l) => !l.completada) && d.inscrito,
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: Espacio.l, vertical: Espacio.xs),
            leading: CircleAvatar(
              backgroundColor: m.lecciones.isNotEmpty && m.lecciones.every((l) => l.completada)
                  ? ColoresCartec.exito
                  : ColoresCartec.azulMarino,
              foregroundColor: ColoresCartec.crema,
              child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            title: Text(m.titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
                '${m.lecciones.where((l) => l.completada).length} de ${m.lecciones.length} lecciones'),
            children: [
              for (final l in m.lecciones)
                ListTile(
                  leading: Icon(l.completada ? Icons.check_circle : iconoLeccion(l.tipo),
                      color: l.completada ? ColoresCartec.exito : ColoresCartec.doradoTexto),
                  title: Text(l.titulo),
                  subtitle: l.duracionMin == null ? null : Text(duracion(l.duracionMin!)),
                  trailing: d.inscrito ? const Icon(Icons.chevron_right) : const Icon(Icons.lock_outline, size: 18),
                  onTap: () => _abrir(l, d),
                ),
            ],
          ),
        ),
        const SizedBox(height: Espacio.m),
      ],
    ]);
  }
}

class _Dato extends StatelessWidget {
  const _Dato(this.icono, this.texto);
  final IconData icono;
  final String texto;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icono, size: 18, color: ColoresCartec.doradoClaro),
        const SizedBox(width: Espacio.xs),
        Flexible(child: Text(texto, style: const TextStyle(color: ColoresCartec.crema, fontWeight: FontWeight.w600))),
      ]);
}
