import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/busqueda.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Panel del docente: sus cursos (borradores incluidos), cifras rápidas,
/// el botón para crear uno nuevo y la papelera.
///
/// Cada acción que cambia un curso (editar, publicar, archivar, enviar a
/// la papelera) muestra un aviso con "Deshacer": la base guarda la
/// versión anterior, así que deshacer funciona aunque recargues.
class PantallaPanelDocente extends StatefulWidget {
  const PantallaPanelDocente({super.key, required this.dep});
  final Dependencias dep;
  @override
  State<PantallaPanelDocente> createState() => _PantallaPanelDocenteState();
}

class _PantallaPanelDocenteState extends State<PantallaPanelDocente> {
  Key _clave = UniqueKey();
  String _busca = '';
  String? _estado;
  Dependencias get dep => widget.dep;
  void _recargar() => setState(() => _clave = UniqueKey());

  Future<void> _nuevoCurso() async {
    final id = await showDialog<String>(context: context, builder: (_) => _DialogoNuevoCurso(dep: dep));
    if (id != null && mounted) context.go('/ensenar/cursos/$id');
  }

  /// Hace la acción, recarga y ofrece deshacerla.
  Future<void> _hacer(CursoGestionado c, Future<void> Function() accion, String hecho) async {
    try {
      await accion();
      _recargar();
      if (!mounted) return;
      avisar(context, hecho, exito: true, deshacer: () => _deshacer(c));
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _deshacer(CursoGestionado c) async {
    try {
      await dep.repo.deshacerCurso(c.id);
      _recargar();
      if (mounted) avisar(context, 'Listo: "${c.titulo}" volvió a como estaba.', exito: true);
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _editar(CursoGestionado c) async {
    final r = await showDialog<(String, String)>(context: context, builder: (_) => _DialogoEditarCurso(curso: c));
    if (r == null) return;
    final (titulo, descripcion) = r;
    if (titulo.trim() == c.titulo && descripcion.trim() == c.descripcion) return;
    await _hacer(c, () => dep.repo.editarCurso(c.id, titulo, descripcion), 'Guardaste los cambios de "${titulo.trim()}".');
  }

  Future<void> _eliminar(CursoGestionado c) async {
    final alumnos = c.inscritos == 0
        ? ''
        : c.inscritos == 1
            ? ' Su alumno inscrito dejará de verlo hasta que lo restaures.'
            : ' Sus ${c.inscritos} alumnos inscritos dejarán de verlo hasta que lo restaures.';
    final ok = await confirmar(
      context,
      titulo: '¿Enviar "${c.titulo}" a la papelera?',
      mensaje: 'Dejará de verse en el catálogo y en Mis cursos.$alumnos Puedes restaurarlo desde la Papelera cuando quieras.',
      accion: 'Enviar a la papelera',
    );
    if (!ok) return;
    await _hacer(c, () => dep.repo.eliminarCurso(c.id), 'Enviaste "${c.titulo}" a la papelera.');
  }

  void _accion(_Accion a, CursoGestionado c) {
    switch (a) {
      case _Accion.verComoAlumno:
        context.go('/cursos/${c.id}');
      case _Accion.editarDatos:
        _editar(c);
      case _Accion.publicar:
        _hacer(c, () => dep.repo.publicarCurso(c.id), 'Publicaste "${c.titulo}". Ya lo ven los alumnos.');
      case _Accion.aBorrador:
        _hacer(c, () => dep.repo.cambiarEstadoCurso(c.id, 'borrador'), '"${c.titulo}" volvió a borrador: los alumnos ya no lo ven.');
      case _Accion.archivar:
        _hacer(c, () => dep.repo.cambiarEstadoCurso(c.id, 'archivado'), 'Archivaste "${c.titulo}".');
      case _Accion.eliminar:
        _eliminar(c);
    }
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<PanelDocente>(
        key: _clave,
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
                    onPressed: _nuevoCurso,
                    icon: const Icon(Icons.add),
                    label: const Text('Nuevo curso'),
                  ),
                ),
                const SizedBox(height: Espacio.xl),
                GrillaCifras(hijos: [
                  TarjetaCifra(icono: Icons.library_books, valor: '${p.cursos.length}', etiqueta: 'cursos', oscura: true),
                  TarjetaCifra(icono: Icons.public, valor: '${p.publicados}', etiqueta: 'publicados'),
                  TarjetaCifra(icono: Icons.edit_note, valor: '${p.borradores}', etiqueta: 'borradores'),
                  TarjetaCifra(icono: Icons.groups, valor: '${p.totalInscritos}', etiqueta: 'alumnos inscritos'),
                ]),
                const SizedBox(height: Espacio.xxl),
                if (p.cursos.isEmpty)
                  EstadoVacio(
                    icono: Icons.auto_stories_outlined,
                    titulo: 'Crea tu primer curso',
                    mensaje: 'Empieza con un título; los módulos, lecciones y evaluaciones se agregan después.',
                    accion: FilledButton.icon(
                      onPressed: _nuevoCurso,
                      icon: const Icon(Icons.add),
                      label: const Text('Nuevo curso'),
                    ),
                  )
                else ...[
                  Wrap(spacing: Espacio.m, runSpacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SizedBox(
                      width: 340,
                      child: BarraBusqueda(pista: 'Buscar curso, área o docente', alCambiar: (v) => setState(() => _busca = v)),
                    ),
                    for (final (v, t) in const [(null, 'Todos'), ('publicado', 'Publicados'), ('borrador', 'Borradores'), ('archivado', 'Archivados')])
                      ChoiceChip(label: Text(t), selected: _estado == v, onSelected: (_) => setState(() => _estado = v)),
                  ]),
                  const SizedBox(height: Espacio.l),
                  Builder(builder: (context) {
                    final lista = filtrar(p.cursos.where((c) => _estado == null || c.estado == _estado).toList(), _busca,
                        (c) => [c.titulo, c.descripcion, c.categoria ?? '', c.autor ?? '', ...c.docentes].join(' '));
                    if (lista.isEmpty) {
                      return const EstadoVacio(icono: Icons.search_off, titulo: 'Ningún curso coincide', mensaje: 'Prueba con otra palabra o quita el filtro.');
                    }
                    return GrillaTarjetas(anchoMin: 360, hijos: [
                      for (final c in lista) _TarjetaGestion(c: c, alAccion: (a) => _accion(a, c)),
                    ]);
                  }),
                ],
                const SizedBox(height: Espacio.xxl),
                _Papelera(dep: dep, alCambiar: _recargar),
              ]),
            ),
          ]),
        ),
      );
}

enum _Accion { verComoAlumno, editarDatos, publicar, aBorrador, archivar, eliminar }

class _TarjetaGestion extends StatelessWidget {
  const _TarjetaGestion({required this.c, required this.alAccion});
  final CursoGestionado c;
  final void Function(_Accion) alAccion;
  @override
  Widget build(BuildContext context) {
    final (icono, color) = iconoArea(c.categoria);
    final publicable = !c.publicado && c.lecciones > 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Espacio.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(backgroundColor: color, child: Icon(icono, color: ColoresCartec.crema)),
            const Spacer(),
            insigniaEstadoCurso(c.estado),
            PopupMenuButton<_Accion>(
              tooltip: 'Más acciones',
              icon: const Icon(Icons.more_vert),
              onSelected: alAccion,
              itemBuilder: (_) => [
                if (c.publicado)
                  const PopupMenuItem(
                      value: _Accion.verComoAlumno, child: ListTile(leading: Icon(Icons.visibility_outlined), title: Text('Ver como alumno'))),
                const PopupMenuItem(
                    value: _Accion.editarDatos, child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Editar título y descripción'))),
                if (publicable)
                  const PopupMenuItem(value: _Accion.publicar, child: ListTile(leading: Icon(Icons.public), title: Text('Publicar'))),
                if (c.estado != 'borrador')
                  const PopupMenuItem(
                      value: _Accion.aBorrador, child: ListTile(leading: Icon(Icons.edit_note), title: Text('Pasar a borrador'))),
                if (c.estado != 'archivado')
                  const PopupMenuItem(
                      value: _Accion.archivar, child: ListTile(leading: Icon(Icons.inventory_2_outlined), title: Text('Archivar'))),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: _Accion.eliminar,
                  child: ListTile(
                    leading: Icon(Icons.delete_outline, color: ColoresCartec.error),
                    title: Text('Enviar a la papelera', style: TextStyle(color: ColoresCartec.error)),
                  ),
                ),
              ],
            ),
          ]),
          const SizedBox(height: Espacio.l),
          Text(c.titulo, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
          if (c.dictadoPor != null) ...[
            const SizedBox(height: Espacio.xs),
            Text('Dictado por ${c.dictadoPor}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ColoresCartec.azulMarino, fontSize: 13)),
          ],
          if (c.descripcion.isNotEmpty) ...[
            const SizedBox(height: Espacio.xs),
            Text(c.descripcion, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: ColoresCartec.gris)),
          ],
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
          if (c.estado == 'archivado') ...[
            const SizedBox(height: Espacio.m),
            const Text('Archivado: los alumnos no lo ven y no aparece en el catálogo.',
                style: TextStyle(color: ColoresCartec.gris, fontSize: 13)),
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

/// Papelera plegada al final: restaurar, y al admin, borrar para siempre
/// (solo cursos en los que nadie se inscribió).
class _Papelera extends StatefulWidget {
  const _Papelera({required this.dep, required this.alCambiar});
  final Dependencias dep;
  final VoidCallback alCambiar;
  @override
  State<_Papelera> createState() => _PapeleraState();
}

class _PapeleraState extends State<_Papelera> {
  late Future<List<CursoEnPapelera>> _lista = widget.dep.repo.papelera();

  Future<void> _restaurar(CursoEnPapelera c) async {
    try {
      await widget.dep.repo.restaurarCurso(c.id);
      widget.alCambiar();
      if (mounted) avisar(context, 'Restauraste "${c.titulo}". Volvió tal como estaba.', exito: true);
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _borrar(CursoEnPapelera c) async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _DialogoBorrarParaSiempre(titulo: c.titulo));
    if (ok != true) return;
    try {
      await widget.dep.repo.eliminarCursoDefinitivo(c.id);
      widget.alCambiar();
      if (mounted) avisar(context, 'Borraste "${c.titulo}" para siempre.', exito: true);
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<CursoEnPapelera>>(
        future: _lista,
        builder: (context, s) {
          final l = s.data ?? const [];
          if (l.isEmpty) return const SizedBox.shrink();
          final esAdmin = widget.dep.perfil.esAdmin;
          return Card(
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                leading: const Icon(Icons.delete_outline),
                title: Text('Papelera (${l.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Los cursos aquí no los ve nadie. Puedes restaurarlos tal como estaban.'),
                children: [
                  for (final c in l)
                    ListTile(
                      title: Text(c.titulo),
                      subtitle: Text('Enviado el ${fechaCorta(c.eliminadoEn)}'
                          '${c.inscritos > 0 ? ' · ${c.inscritos} ${c.inscritos == 1 ? 'alumno' : 'alumnos'}' : ''}'),
                      trailing: Wrap(spacing: Espacio.s, children: [
                        OutlinedButton(onPressed: () => _restaurar(c), child: const Text('Restaurar')),
                        if (esAdmin && c.inscritos == 0)
                          IconButton(
                            tooltip: 'Borrar para siempre',
                            onPressed: () => _borrar(c),
                            icon: const Icon(Icons.delete_forever_outlined, color: ColoresCartec.error),
                          ),
                      ]),
                    ),
                ],
              ),
            ),
          );
        },
      );
}

class _DialogoBorrarParaSiempre extends StatefulWidget {
  const _DialogoBorrarParaSiempre({required this.titulo});
  final String titulo;
  @override
  State<_DialogoBorrarParaSiempre> createState() => _DialogoBorrarParaSiempreState();
}

class _DialogoBorrarParaSiempreState extends State<_DialogoBorrarParaSiempre> {
  bool _entiendo = false;
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('¿Borrar "${widget.titulo}" para siempre?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Se borran sus módulos, lecciones, evaluaciones, ejercicios y archivos. Esto no se puede deshacer.'),
          const SizedBox(height: Espacio.m),
          CheckboxListTile(
            value: _entiendo,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            onChanged: (v) => setState(() => _entiendo = v ?? false),
            title: const Text('Entiendo que no se puede recuperar'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ColoresCartec.error),
            onPressed: _entiendo ? () => Navigator.pop(context, true) : null,
            child: const Text('Borrar para siempre'),
          ),
        ],
      );
}

class _DialogoEditarCurso extends StatefulWidget {
  const _DialogoEditarCurso({required this.curso});
  final CursoGestionado curso;
  @override
  State<_DialogoEditarCurso> createState() => _DialogoEditarCursoState();
}

class _DialogoEditarCursoState extends State<_DialogoEditarCurso> {
  final _form = GlobalKey<FormState>();
  late final _titulo = TextEditingController(text: widget.curso.titulo);
  late final _descripcion = TextEditingController(text: widget.curso.descripcion);

  @override
  void dispose() {
    _titulo.dispose();
    _descripcion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Editar curso'),
        content: SizedBox(
          width: 480,
          child: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                controller: _titulo,
                autofocus: true,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Título'),
                validator: (v) => (v ?? '').trim().length < 3 ? 'Escribe al menos 3 caracteres' : null,
              ),
              const SizedBox(height: Espacio.s),
              TextFormField(
                controller: _descripcion,
                maxLength: 2000,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(labelText: 'Descripción', alignLabelWithHint: true),
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (_form.currentState!.validate()) Navigator.pop(context, (_titulo.text, _descripcion.text));
            },
            child: const Text('Guardar'),
          ),
        ],
      );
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
