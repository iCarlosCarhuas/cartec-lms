import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Panel del docente: sus cursos (borradores incluidos), cifras rápidas
/// y el botón para crear uno nuevo.
class PantallaPanelDocente extends StatelessWidget {
  const PantallaPanelDocente({super.key, required this.dep});
  final Dependencias dep;

  Future<void> _nuevoCurso(BuildContext context) async {
    final id = await showDialog<String>(context: context, builder: (_) => _DialogoNuevoCurso(dep: dep));
    if (id != null && context.mounted) context.go('/ensenar/cursos/$id');
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<PanelDocente>(
        cargar: dep.repo.panelDocente,
        construir: (context, p, recargar) => RefreshIndicator(
          onRefresh: recargar,
          child: ListView(children: [
            Contenido(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                EncabezadoSeccion(
                  nivel: 1,
                  titulo: 'Mis cursos',
                  subtitulo: 'Arma tus cursos, publícalos cuando estén listos y sigue el avance de tus alumnos.',
                  accion: FilledButton.icon(
                    onPressed: () => _nuevoCurso(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Nuevo curso'),
                  ),
                ),
                const SizedBox(height: Espacio.xl),
                GrillaCifras(hijos: [
                  TarjetaCifra(icono: Icons.library_books, valor: '${p.cursos.length}', etiqueta: 'cursos', oscura: true),
                  TarjetaCifra(icono: Icons.public, valor: '${p.publicados}', etiqueta: 'publicados'),
                  TarjetaCifra(icono: Icons.edit_note, valor: '${p.cursos.length - p.publicados}', etiqueta: 'borradores'),
                  TarjetaCifra(icono: Icons.groups, valor: '${p.totalInscritos}', etiqueta: 'alumnos inscritos'),
                ]),
                const SizedBox(height: Espacio.xxl),
                if (p.cursos.isEmpty)
                  EstadoVacio(
                    icono: Icons.auto_stories_outlined,
                    titulo: 'Crea tu primer curso',
                    mensaje: 'Empieza con un título; los módulos, lecciones y evaluaciones se agregan después.',
                    accion: FilledButton.icon(
                      onPressed: () => _nuevoCurso(context),
                      icon: const Icon(Icons.add),
                      label: const Text('Nuevo curso'),
                    ),
                  )
                else
                  GrillaTarjetas(anchoMin: 360, hijos: [for (final c in p.cursos) _TarjetaGestion(c: c)]),
              ]),
            ),
          ]),
        ),
      );
}

class _TarjetaGestion extends StatelessWidget {
  const _TarjetaGestion({required this.c});
  final CursoGestionado c;
  @override
  Widget build(BuildContext context) {
    final (icono, color) = iconoArea(c.categoria);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Espacio.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(backgroundColor: color, child: Icon(icono, color: ColoresCartec.crema)),
            const Spacer(),
            insigniaEstadoCurso(c.estado),
          ]),
          const SizedBox(height: Espacio.l),
          Text(c.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Espacio.s),
          Wrap(spacing: Espacio.l, runSpacing: Espacio.xs, children: [
            _Mini(Icons.view_module_outlined, '${c.modulos} módulos'),
            _Mini(Icons.play_lesson_outlined, '${c.lecciones} lecciones'),
            _Mini(Icons.quiz_outlined, '${c.evaluaciones} evaluaciones'),
            _Mini(Icons.groups_outlined, '${c.inscritos} alumnos'),
          ]),
          if (!c.publicado && c.lecciones == 0) ...[
            const SizedBox(height: Espacio.m),
            const Text('Agrega al menos una lección para poder publicarlo.',
                style: TextStyle(color: ColoresCartec.aviso, fontSize: 13)),
          ],
          const SizedBox(height: Espacio.l),
          Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
            FilledButton.icon(
              onPressed: () => context.go('/ensenar/cursos/${c.id}'),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Editar'),
            ),
            OutlinedButton.icon(
              onPressed: c.inscritos == 0 ? null : () => context.go('/ensenar/cursos/${c.id}/notas'),
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Notas'),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini(this.icono, this.texto);
  final IconData icono;
  final String texto;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icono, size: 16, color: ColoresCartec.doradoTexto),
        const SizedBox(width: Espacio.xs),
        Text(texto, style: const TextStyle(color: ColoresCartec.gris, fontSize: 13)),
      ]);
}

class _DialogoNuevoCurso extends StatefulWidget {
  const _DialogoNuevoCurso({required this.dep});
  final Dependencias dep;
  @override
  State<_DialogoNuevoCurso> createState() => _DialogoNuevoCursoState();
}

class _DialogoNuevoCursoState extends State<_DialogoNuevoCurso> {
  final _form = GlobalKey<FormState>();
  final _titulo = TextEditingController();
  final _descripcion = TextEditingController();
  bool _guardando = false;

  @override
  void dispose() {
    _titulo.dispose();
    _descripcion.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _guardando = true);
    try {
      final id = await widget.dep.repo.crearCurso(_titulo.text, _descripcion.text);
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        setState(() => _guardando = false);
        avisar(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Nuevo curso'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                controller: _titulo,
                autofocus: true,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Título', hintText: 'Ej.: Óptica geométrica'),
                validator: (v) => (v ?? '').trim().length < 3 ? 'Escribe al menos 3 caracteres' : null,
              ),
              const SizedBox(height: Espacio.s),
              TextFormField(
                controller: _descripcion,
                maxLength: 2000,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                    labelText: 'Descripción', hintText: '¿Qué aprenderá el alumno? ¿Para quién es?', alignLabelWithHint: true),
              ),
              const SizedBox(height: Espacio.s),
              const Text('Se crea como borrador: nadie lo verá hasta que lo publiques.',
                  style: TextStyle(color: ColoresCartec.gris, fontSize: 13)),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: _guardando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: _guardando ? null : _guardar,
            child: Text(_guardando ? 'Creando...' : 'Crear y armar el curso'),
          ),
        ],
      );
}
