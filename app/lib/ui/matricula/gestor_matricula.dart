import 'package:flutter/material.dart';

import '../../app.dart';
import '../../dominio/matricula.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/busqueda.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Gestor de alumnos y grupos (solo admin).
///
/// Modelo: periodo (mes, ciclo…) → grupo (aula y turno) → cursos del grupo
/// con su horario semanal y su docente a cargo. Cada alumno tiene una
/// matrícula activa por periodo; trasladarlo a otro grupo cierra la
/// matrícula y abre otra, y su avance y notas se quedan (viven en el curso,
/// no en el grupo).
class PantallaMatricula extends StatelessWidget {
  const PantallaMatricula({super.key, required this.dep});
  final Dependencias dep;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Column(children: [
          const Contenido(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              EncabezadoSeccion(
                nivel: 1,
                titulo: 'Alumnos y grupos',
                subtitulo: 'Arma los grupos de cada periodo con sus cursos y horarios, y ubica a cada alumno en su grupo.',
              ),
              SizedBox(height: Espacio.m),
              TabBar(tabs: [
                Tab(icon: Icon(Icons.groups_2_outlined), text: 'Grupos y horarios'),
                Tab(icon: Icon(Icons.person_search_outlined), text: 'Alumnos'),
              ]),
            ]),
          ),
          Expanded(child: TabBarView(children: [_Grupos(dep: dep), _Alumnos(dep: dep)])),
        ]),
      );
}

// ---------------------------------------------------------------------
// Grupos y horarios
// ---------------------------------------------------------------------

class _Datos {
  final EstructuraMatricula e;
  final List<CursoGestionado> cursos;
  final List<Miembro> docentes;
  final List<PlanSuscripcion> planes;
  _Datos(this.e, this.cursos, this.docentes, this.planes);
}

class _Grupos extends StatefulWidget {
  const _Grupos({required this.dep});
  final Dependencias dep;
  @override
  State<_Grupos> createState() => _GruposState();
}

class _GruposState extends State<_Grupos> {
  Key _clave = UniqueKey();
  String _busca = '';
  void _recargar() => setState(() => _clave = UniqueKey());

  Future<void> _hacer(Future<void> Function() f, String exito) async {
    try {
      await f();
      if (mounted) avisar(context, exito, exito: true);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<_Datos> _cargar() async {
    final r = await Future.wait([
      widget.dep.repo.estructuraMatricula(),
      widget.dep.repo.panelDocente(),
      widget.dep.repo.miembros(),
      widget.dep.repo.planes(),
    ]);
    return _Datos(
      r[0] as EstructuraMatricula,
      (r[1] as PanelDocente).cursos.where((c) => c.estado != 'archivado').toList(),
      (r[2] as List<Miembro>).where((m) => m.roles.contains('docente') || m.roles.contains('admin')).toList(),
      (r[3] as List<PlanSuscripcion>).where((p) => p.activo).toList(),
    );
  }

  Future<void> _periodo(_Datos d, [Periodo? p]) async {
    final r = await showDialog<(String, String, String, String?)>(
        context: context, builder: (_) => _DialogoPeriodo(periodo: p, planes: d.planes));
    if (r == null) return;
    await _hacer(() => widget.dep.repo.guardarPeriodo(id: p?.id, nombre: r.$1, inicio: r.$2, fin: r.$3, planId: r.$4),
        p == null ? 'Periodo creado. Ahora agrégale sus grupos.' : 'Periodo guardado.');
  }

  Future<void> _grupo(Periodo p, [Grupo? g]) async {
    final r = await showDialog<(String, String?, int?)>(context: context, builder: (_) => _DialogoGrupo(grupo: g));
    if (r == null) return;
    await _hacer(() => widget.dep.repo.guardarGrupo(p.id, id: g?.id, nombre: r.$1, turno: r.$2, cupo: r.$3),
        g == null ? 'Grupo creado. Ahora agrégale sus cursos.' : 'Grupo guardado.');
  }

  Future<void> _agregarCurso(_Datos d, Grupo g) async {
    final ya = {for (final c in g.cursos) c.cursoId};
    final libres = d.cursos.where((c) => !ya.contains(c.id)).toList();
    if (libres.isEmpty) {
      avisar(context, 'Todos tus cursos ya están en este grupo.');
      return;
    }
    final elegido = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Curso para ${g.titulo}'),
        children: [
          for (final x in libres)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, x.id),
              child: ListTile(
                title: Text(x.titulo),
                subtitle: Text(x.publicado ? 'Publicado' : 'Borrador: los alumnos lo verán cuando lo publiques'),
              ),
            ),
        ],
      ),
    );
    if (elegido == null) return;
    await _hacer(() => widget.dep.repo.cursoEnGrupo(g.id, elegido, poner: true), 'Curso agregado al grupo.');
  }

  Future<void> _horario(Grupo g, CursoDeGrupo c, [Horario? h]) async {
    final r = await showDialog<(int, String, String, String?)>(
        context: context, builder: (_) => _DialogoHorario(curso: c.titulo, horario: h));
    if (r == null) return;
    await _hacer(
        () => widget.dep.repo.guardarHorario(g.id, id: h?.id, cursoId: c.cursoId, dia: r.$1, inicio: r.$2, fin: r.$3, lugar: r.$4),
        'Horario guardado.');
  }

  Future<void> _docentes(_Datos d, Grupo g, CursoDeGrupo c) async {
    final actuales = {for (final x in c.docentes) x.usuarioId};
    final elegidos = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _DialogoDocentes(curso: c.titulo, docentes: d.docentes, actuales: actuales),
    );
    if (elegidos == null) return;
    await _hacer(() async {
      for (final u in elegidos.difference(actuales)) {
        await widget.dep.repo.docenteACargo(c.cursoId, u, grupoId: g.id, poner: true);
      }
      for (final u in actuales.difference(elegidos)) {
        await widget.dep.repo.docenteACargo(c.cursoId, u, grupoId: g.id, poner: false);
      }
    }, 'Docentes a cargo guardados.');
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<_Datos>(
        key: _clave,
        cargar: _cargar,
        construir: (context, d, _) {
          final periodos = filtrar(d.e.periodos, _busca,
              (p) => [p.nombre, for (final g in p.grupos) ...[g.titulo, for (final c in g.cursos) c.titulo]].join(' '));
          return ListView(children: [
            Contenido(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: Espacio.l),
                Card(
                  child: SwitchListTile(
                    value: d.e.porGrupos,
                    onChanged: (v) => _hacer(() => widget.dep.repo.usarMatriculaPorGrupos(v),
                        v ? 'Listo: cada alumno ve solo los cursos de su grupo.' : 'Los alumnos vuelven a ver todos los cursos publicados.'),
                    title: const Text('Cada alumno ve solo los cursos de su grupo'),
                    subtitle: const Text('Los del periodo vigente. Sigue haciendo falta su acceso pagado vigente.'),
                  ),
                ),
                const SizedBox(height: Espacio.m),
                Wrap(spacing: Espacio.m, runSpacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(width: 360, child: BarraBusqueda(pista: 'Buscar periodo, grupo o curso', alCambiar: (v) => setState(() => _busca = v))),
                  FilledButton.icon(onPressed: () => _periodo(d), icon: const Icon(Icons.add), label: const Text('Nuevo periodo')),
                ]),
                const SizedBox(height: Espacio.l),
                if (d.e.periodos.isEmpty)
                  const EstadoVacio(
                    icono: Icons.event_note_outlined,
                    titulo: 'Todavía no hay periodos',
                    mensaje: 'Crea el periodo (por ejemplo "Ciclo 2027-I" o "Enero 2027"), luego sus grupos con cursos y horarios.',
                  )
                else if (periodos.isEmpty)
                  const EstadoVacio(icono: Icons.search_off, titulo: 'Nada coincide con tu búsqueda'),
                for (final p in periodos) _TarjetaPeriodo(
                  periodo: p,
                  alEditar: () => _periodo(d, p),
                  alEliminar: () async {
                    if (await confirmar(context, titulo: 'Eliminar "${p.nombre}"', mensaje: 'Se borran sus grupos y horarios.')) {
                      await _hacer(() => widget.dep.repo.eliminarPeriodo(p.id), 'Periodo eliminado.');
                    }
                  },
                  alNuevoGrupo: () => _grupo(p),
                  alEditarGrupo: (g) => _grupo(p, g),
                  alEliminarGrupo: (g) async {
                    if (await confirmar(context, titulo: 'Eliminar "${g.titulo}"', mensaje: 'Se borran sus cursos y horarios.')) {
                      await _hacer(() => widget.dep.repo.eliminarGrupo(g.id), 'Grupo eliminado.');
                    }
                  },
                  alAgregarCurso: (g) => _agregarCurso(d, g),
                  alQuitarCurso: (g, c) async {
                    if (await confirmar(context,
                        titulo: 'Quitar "${c.titulo}" de ${g.titulo}',
                        mensaje: 'Sus alumnos dejan de verlo. Su avance queda guardado.',
                        accion: 'Quitar')) {
                      await _hacer(() => widget.dep.repo.cursoEnGrupo(g.id, c.cursoId, poner: false), 'Curso quitado del grupo.');
                    }
                  },
                  alHorario: _horario,
                  alQuitarHorario: (h) => _hacer(() => widget.dep.repo.eliminarHorario(h.id), 'Horario quitado.'),
                  alDocentes: (g, c) => _docentes(d, g, c),
                ),
                const SizedBox(height: Espacio.xxl),
              ]),
            ),
          ]);
        },
      );
}

class _TarjetaPeriodo extends StatelessWidget {
  const _TarjetaPeriodo({
    required this.periodo,
    required this.alEditar,
    required this.alEliminar,
    required this.alNuevoGrupo,
    required this.alEditarGrupo,
    required this.alEliminarGrupo,
    required this.alAgregarCurso,
    required this.alQuitarCurso,
    required this.alHorario,
    required this.alQuitarHorario,
    required this.alDocentes,
  });
  final Periodo periodo;
  final VoidCallback alEditar, alEliminar, alNuevoGrupo;
  final void Function(Grupo) alEditarGrupo, alEliminarGrupo, alAgregarCurso;
  final void Function(Grupo, CursoDeGrupo) alQuitarCurso, alDocentes;
  final void Function(Grupo, CursoDeGrupo, [Horario?]) alHorario;
  final void Function(Horario) alQuitarHorario;

  @override
  Widget build(BuildContext context) {
    final p = periodo;
    return Card(
      margin: const EdgeInsets.only(bottom: Espacio.m),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: p.vigente,
          leading: const Icon(Icons.event_note_outlined, color: ColoresCartec.doradoTexto),
          title: Wrap(spacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(p.nombre, style: const TextStyle(fontWeight: FontWeight.w800)),
            if (p.vigente) const Insignia('Vigente', tono: TonoInsignia.exito),
          ]),
          subtitle: Text([
            '${fechaCorta(p.inicio)} al ${fechaCorta(p.fin)}',
            p.grupos.length == 1 ? '1 grupo' : '${p.grupos.length} grupos',
            p.alumnos == 1 ? '1 alumno' : '${p.alumnos} alumnos',
            if (p.plan != null) 'Plan: ${p.plan}',
          ].join(' · ')),
          trailing: PopupMenuButton<String>(
            tooltip: 'Opciones de ${p.nombre}',
            onSelected: (v) => v == 'editar' ? alEditar() : alEliminar(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'editar', child: Text('Editar periodo')),
              PopupMenuItem(value: 'borrar', child: Text('Eliminar periodo')),
            ],
          ),
          childrenPadding: const EdgeInsets.fromLTRB(Espacio.m, 0, Espacio.m, Espacio.m),
          children: [
            for (final g in p.grupos)
              Container(
                margin: const EdgeInsets.only(bottom: Espacio.m),
                padding: const EdgeInsets.all(Espacio.m),
                decoration: BoxDecoration(
                  border: Border.all(color: ColoresCartec.cremaProfunda),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const Icon(Icons.groups_2_outlined, color: ColoresCartec.azulMarino),
                    const SizedBox(width: Espacio.s),
                    Expanded(child: Text(g.titulo, style: const TextStyle(fontWeight: FontWeight.w800))),
                    Insignia(g.cupo == null ? '${g.alumnos} alumnos' : '${g.alumnos}/${g.cupo} alumnos',
                        tono: g.lleno ? TonoInsignia.aviso : TonoInsignia.neutro),
                    PopupMenuButton<String>(
                      tooltip: 'Opciones de ${g.titulo}',
                      onSelected: (v) => v == 'editar' ? alEditarGrupo(g) : alEliminarGrupo(g),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'editar', child: Text('Editar grupo')),
                        PopupMenuItem(value: 'borrar', child: Text('Eliminar grupo')),
                      ],
                    ),
                  ]),
                  if (g.cursos.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: Espacio.s),
                      child: Text('Sin cursos todavía.', style: TextStyle(color: ColoresCartec.gris)),
                    ),
                  for (final c in g.cursos)
                    Padding(
                      padding: const EdgeInsets.only(top: Espacio.s),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          const Icon(Icons.menu_book_outlined, size: 18, color: ColoresCartec.doradoTexto),
                          const SizedBox(width: Espacio.xs),
                          Expanded(child: Text(c.titulo, style: const TextStyle(fontWeight: FontWeight.w700))),
                          IconButton(
                            tooltip: 'Quitar ${c.titulo} del grupo',
                            icon: const Icon(Icons.remove_circle_outline, size: 20),
                            onPressed: () => alQuitarCurso(g, c),
                          ),
                        ]),
                        Wrap(spacing: Espacio.xs, runSpacing: Espacio.xs, children: [
                          for (final h in c.horarios)
                            InputChip(
                              avatar: const Icon(Icons.schedule, size: 16),
                              label: Text(h.legible),
                              onPressed: () => alHorario(g, c, h),
                              onDeleted: () => alQuitarHorario(h),
                              deleteButtonTooltipMessage: 'Quitar este horario',
                            ),
                          ActionChip(
                            avatar: const Icon(Icons.add, size: 16),
                            label: Text(c.horarios.isEmpty ? 'Poner horario' : 'Otro día'),
                            onPressed: () => alHorario(g, c),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.person_outline, size: 16),
                            label: Text(c.docentes.isEmpty ? 'Docente a cargo' : c.docentes.map((x) => x.nombre).join(', ')),
                            onPressed: () => alDocentes(g, c),
                          ),
                        ]),
                      ]),
                    ),
                  const SizedBox(height: Espacio.s),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(onPressed: () => alAgregarCurso(g), icon: const Icon(Icons.add), label: const Text('Agregar curso')),
                  ),
                ]),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(onPressed: alNuevoGrupo, icon: const Icon(Icons.group_add_outlined), label: const Text('Nuevo grupo')),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Alumnos: buscar, filtrar, matricular, trasladar, retirar
// ---------------------------------------------------------------------

const _estadosAcceso = <(String, String)>[
  ('vigente', 'Acceso vigente'),
  ('por_vencer', 'Por vencer'),
  ('vencido', 'Vencido'),
  ('programado', 'Programado'),
  ('revocado', 'Revocado'),
  ('sin_periodo', 'Sin plan'),
];

String accesoLegible(String a) => _estadosAcceso.firstWhere((x) => x.$1 == a, orElse: () => (a, a)).$2;

class _Alumnos extends StatefulWidget {
  const _Alumnos({required this.dep});
  final Dependencias dep;
  @override
  State<_Alumnos> createState() => _AlumnosState();
}

class _AlumnosState extends State<_Alumnos> {
  FiltrosAlumnos _f = const FiltrosAlumnos();
  Key _clave = UniqueKey();
  EstructuraMatricula? _e;

  @override
  void initState() {
    super.initState();
    widget.dep.repo.estructuraMatricula().then((e) {
      if (!mounted) return;
      final vigente = e.periodos.where((p) => p.vigente).firstOrNull;
      setState(() {
        _e = e;
        _f = FiltrosAlumnos(texto: _f.texto, periodo: vigente?.id);
        _clave = UniqueKey();
      });
    }).catchError((_) {});
  }

  void _filtrar(FiltrosAlumnos f) => setState(() {
        _f = f;
        _clave = UniqueKey();
      });

  Periodo? get _periodo => _e?.periodos.where((p) => p.id == _f.periodo).firstOrNull;

  Future<void> _hacer(Future<void> Function() f, String exito) async {
    try {
      await f();
      if (mounted) avisar(context, exito, exito: true);
      final e = await widget.dep.repo.estructuraMatricula();
      if (mounted) {
        setState(() {
          _e = e;
          _clave = UniqueKey();
        });
      }
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<Grupo?> _elegirGrupo(Periodo p, {String? excepto, required String titulo}) => showDialog<Grupo>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Text(titulo),
          children: [
            for (final g in p.grupos.where((g) => g.id != excepto))
              SimpleDialogOption(
                onPressed: g.lleno ? null : () => Navigator.pop(c, g),
                child: ListTile(
                  enabled: !g.lleno,
                  title: Text(g.titulo),
                  subtitle: Text([
                    g.cupo == null ? '${g.alumnos} alumnos' : '${g.alumnos} de ${g.cupo} (${g.lleno ? 'lleno' : 'con cupo'})',
                    if (g.cursos.isNotEmpty) g.cursos.map((c) => c.titulo).join(', '),
                  ].join(' · ')),
                ),
              ),
            if (p.grupos.where((g) => g.id != excepto).isEmpty)
              const Padding(padding: EdgeInsets.all(Espacio.l), child: Text('No hay otro grupo en este periodo.')),
          ],
        ),
      );

  Future<void> _acciones(AlumnoGestor a) async {
    final p = _periodo;
    if (p == null) {
      avisar(context, 'Elige primero el periodo arriba.');
      return;
    }
    final m = a.matricula?.periodoId == p.id ? a.matricula : null;
    if (m == null) {
      final g = await _elegirGrupo(p, titulo: 'Matricular a ${a.nombre} en ${p.nombre}');
      if (g == null) return;
      final aviso = (a.vence != null && a.vence!.compareTo(p.fin) < 0)
          ? ' Ojo: su acceso vence el ${fechaCorta(a.vence)}, antes de que acabe el periodo (${fechaCorta(p.fin)}).'
          : (a.vence == null ? ' Ojo: no tiene un plan de acceso vigente; no entrará hasta que se lo des en el Dashboard.' : '');
      await _hacer(() => widget.dep.repo.matricular(g.id, a.id), '${a.nombre} quedó en ${g.titulo}.$aviso');
      return;
    }
    final accion = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(a.nombre, style: const TextStyle(fontWeight: FontWeight.w800)), subtitle: Text('${m.grupo} · ${m.periodo}')),
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: const Text('Trasladar a otro grupo'),
            subtitle: const Text('Por ejemplo, de la mañana a la tarde. Conserva su avance y notas.'),
            onTap: () => Navigator.pop(c, 'trasladar'),
          ),
          ListTile(
            leading: const Icon(Icons.person_remove_outlined, color: ColoresCartec.error),
            title: const Text('Retirar del grupo'),
            subtitle: const Text('Deja de ver los cursos del grupo. Su avance queda guardado.'),
            onTap: () => Navigator.pop(c, 'retirar'),
          ),
        ]),
      ),
    );
    if (accion == 'trasladar') {
      final g = await _elegirGrupo(p, excepto: m.grupoId, titulo: 'Trasladar a ${a.nombre}');
      if (g == null) return;
      await _hacer(() => widget.dep.repo.trasladar(m.matriculaId, g.id), '${a.nombre} pasó a ${g.titulo}. Su avance y notas se conservan.');
    } else if (accion == 'retirar') {
      if (!mounted) return;
      if (await confirmar(context, titulo: 'Retirar a ${a.nombre}', mensaje: 'Deja de ver los cursos de ${m.grupo}.', accion: 'Retirar')) {
        await _hacer(() => widget.dep.repo.retirarMatricula(m.matriculaId), '${a.nombre} fue retirado de ${m.grupo}.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _periodo;
    return ListView(children: [
      Contenido(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: Espacio.l),
          BarraBusqueda(
            pista: 'Buscar por nombre, correo o código (CAR-2027-0001)',
            alCambiar: (v) => _filtrar(FiltrosAlumnos(
                texto: v, periodo: _f.periodo, grupo: _f.grupo, curso: _f.curso, acceso: _f.acceso, sinGrupo: _f.sinGrupo)),
          ),
          const SizedBox(height: Espacio.m),
          Wrap(spacing: Espacio.m, runSpacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                initialValue: _f.periodo,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Periodo', isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Todos')),
                  for (final x in _e?.periodos ?? const <Periodo>[]) DropdownMenuItem(value: x.id, child: Text(x.nombre)),
                ],
                onChanged: (v) => _filtrar(FiltrosAlumnos(texto: _f.texto, periodo: v, acceso: _f.acceso, sinGrupo: _f.sinGrupo)),
              ),
            ),
            if (p != null)
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('grupo-${p.id}'),
                  initialValue: _f.grupo,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Grupo', isDense: true),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Todos')),
                    for (final g in p.grupos) DropdownMenuItem(value: g.id, child: Text(g.titulo)),
                  ],
                  onChanged: (v) => _filtrar(FiltrosAlumnos(texto: _f.texto, periodo: _f.periodo, grupo: v, acceso: _f.acceso)),
                ),
              ),
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String?>(
                initialValue: _f.acceso,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Acceso', isDense: true),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Todos')),
                  for (final (v, t) in _estadosAcceso) DropdownMenuItem(value: v, child: Text(t)),
                ],
                onChanged: (v) => _filtrar(FiltrosAlumnos(
                    texto: _f.texto, periodo: _f.periodo, grupo: _f.grupo, acceso: v, sinGrupo: _f.sinGrupo)),
              ),
            ),
            FilterChip(
              label: const Text('Sin grupo'),
              selected: _f.sinGrupo,
              onSelected: (v) => _filtrar(FiltrosAlumnos(texto: _f.texto, periodo: _f.periodo, acceso: _f.acceso, sinGrupo: v)),
            ),
          ]),
          const SizedBox(height: Espacio.l),
          VistaAsincrona<List<AlumnoGestor>>(
            key: _clave,
            cargar: () => widget.dep.repo.buscarAlumnos(_f),
            esVacio: (l) => l.isEmpty,
            vacio: EstadoVacio(
              icono: Icons.person_search_outlined,
              titulo: _f.texto.isEmpty ? 'No hay alumnos con esos filtros' : 'Nadie coincide con "${_f.texto}"',
              mensaje: 'Los alumnos se dan de alta en el Dashboard (Accesos). Aquí se ubican en su grupo.',
            ),
            construir: (context, lista, _) => Card(
              child: Column(children: [
                for (final a in lista)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: ColoresCartec.crema,
                      foregroundColor: ColoresCartec.azulMarino,
                      child: Text(a.nombre.isEmpty ? '?' : a.nombre.characters.first.toUpperCase()),
                    ),
                    title: Text(a.nombre),
                    subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text([if (a.codigo != null) a.codigo!, a.email].join(' · '), overflow: TextOverflow.ellipsis),
                      const SizedBox(height: Espacio.xs),
                      Wrap(spacing: Espacio.xs, runSpacing: Espacio.xs, children: [
                        Insignia(accesoLegible(a.acceso),
                            tono: switch (a.acceso) {
                              'vigente' => TonoInsignia.exito,
                              'por_vencer' || 'programado' => TonoInsignia.aviso,
                              'vencido' || 'revocado' => TonoInsignia.error,
                              _ => TonoInsignia.neutro,
                            }),
                        Insignia(a.matricula == null ? 'Sin grupo' : a.matricula!.grupo,
                            tono: a.matricula == null ? TonoInsignia.neutro : TonoInsignia.marca),
                        if (!a.cuentaCreada) const Insignia('Aún no crea su cuenta', tono: TonoInsignia.neutro),
                      ]),
                    ]),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _acciones(a),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: Espacio.xxl),
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------
// Diálogos
// ---------------------------------------------------------------------

class _DialogoPeriodo extends StatefulWidget {
  const _DialogoPeriodo({this.periodo, required this.planes});
  final Periodo? periodo;
  final List<PlanSuscripcion> planes;
  @override
  State<_DialogoPeriodo> createState() => _DialogoPeriodoState();
}

class _DialogoPeriodoState extends State<_DialogoPeriodo> {
  late final _nombre = TextEditingController(text: widget.periodo?.nombre ?? '');
  late DateTime? _inicio = widget.periodo == null ? null : DateTime.parse(widget.periodo!.inicio);
  late DateTime? _fin = widget.periodo == null ? null : DateTime.parse(widget.periodo!.fin);
  late String? _plan = widget.periodo?.planId;

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  Future<void> _fecha(bool inicio) async {
    final hoy = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: (inicio ? _inicio : _fin) ?? _inicio ?? hoy,
      firstDate: DateTime(hoy.year - 1),
      lastDate: DateTime(hoy.year + 3),
    );
    if (d != null) setState(() => inicio ? _inicio = d : _fin = d);
  }

  @override
  Widget build(BuildContext context) {
    final valido = _nombre.text.trim().length >= 2 && _inicio != null && _fin != null && !_fin!.isBefore(_inicio!);
    return AlertDialog(
      title: Text(widget.periodo == null ? 'Nuevo periodo' : 'Editar periodo'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _nombre,
            autofocus: true,
            maxLength: 60,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Ej.: Ciclo 2027-I, Enero 2027, Verano'),
          ),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _fecha(true),
                icon: const Icon(Icons.event),
                label: Text(_inicio == null ? 'Inicio' : 'Inicio: ${fechaCorta(isoFecha(_inicio!))}'),
              ),
            ),
            const SizedBox(width: Espacio.s),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _fecha(false),
                icon: const Icon(Icons.event_available),
                label: Text(_fin == null ? 'Fin' : 'Fin: ${fechaCorta(isoFecha(_fin!))}'),
              ),
            ),
          ]),
          if (_inicio != null && _fin != null && _fin!.isBefore(_inicio!))
            const Padding(
              padding: EdgeInsets.only(top: Espacio.s),
              child: Text('El fin va después del inicio.', style: TextStyle(color: ColoresCartec.error)),
            ),
          const SizedBox(height: Espacio.m),
          DropdownButtonFormField<String?>(
            initialValue: _plan,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Plan que se vende para este periodo (opcional)',
              helperText: 'Te avisa si el acceso de un alumno vence antes de que acabe.',
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('Ninguno')),
              for (final p in widget.planes) DropdownMenuItem(value: p.id, child: Text(p.nombre)),
            ],
            onChanged: (v) => setState(() => _plan = v),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: valido ? () => Navigator.pop(context, (_nombre.text.trim(), isoFecha(_inicio!), isoFecha(_fin!), _plan)) : null,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _DialogoGrupo extends StatefulWidget {
  const _DialogoGrupo({this.grupo});
  final Grupo? grupo;
  @override
  State<_DialogoGrupo> createState() => _DialogoGrupoState();
}

class _DialogoGrupoState extends State<_DialogoGrupo> {
  late final _nombre = TextEditingController(text: widget.grupo?.nombre ?? '');
  late final _cupo = TextEditingController(text: widget.grupo?.cupo?.toString() ?? '');
  late String? _turno = widget.grupo?.turno;

  @override
  void dispose() {
    _nombre.dispose();
    _cupo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cupo = int.tryParse(_cupo.text.trim());
    final cupoOk = _cupo.text.trim().isEmpty || (cupo != null && cupo >= 1 && cupo <= 1000);
    return AlertDialog(
      title: Text(widget.grupo == null ? 'Nuevo grupo' : 'Editar grupo'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _nombre,
            autofocus: true,
            maxLength: 60,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Ej.: 5to A, Pre Sábado, Repaso'),
          ),
          DropdownButtonFormField<String?>(
            initialValue: _turno,
            decoration: const InputDecoration(labelText: 'Turno'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Sin turno')),
              for (final (v, t) in turnos) DropdownMenuItem(value: v, child: Text(t)),
            ],
            onChanged: (v) => setState(() => _turno = v),
          ),
          const SizedBox(height: Espacio.m),
          TextField(
            controller: _cupo,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Cupo (opcional)',
              errorText: cupoOk ? null : 'Entre 1 y 1000',
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _nombre.text.trim().isNotEmpty && cupoOk ? () => Navigator.pop(context, (_nombre.text.trim(), _turno, cupo)) : null,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _DialogoHorario extends StatefulWidget {
  const _DialogoHorario({required this.curso, this.horario});
  final String curso;
  final Horario? horario;
  @override
  State<_DialogoHorario> createState() => _DialogoHorarioState();
}

class _DialogoHorarioState extends State<_DialogoHorario> {
  late int _dia = widget.horario?.dia ?? 1;
  late TimeOfDay _inicio = _hora(widget.horario?.inicio) ?? const TimeOfDay(hour: 8, minute: 0);
  late TimeOfDay _fin = _hora(widget.horario?.fin) ?? const TimeOfDay(hour: 9, minute: 30);
  late final _lugar = TextEditingController(text: widget.horario?.lugar ?? '');

  static TimeOfDay? _hora(String? t) =>
      t == null ? null : TimeOfDay(hour: int.parse(t.substring(0, 2)), minute: int.parse(t.substring(3, 5)));
  static String _txt(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  int get _minI => _inicio.hour * 60 + _inicio.minute;
  int get _minF => _fin.hour * 60 + _fin.minute;

  @override
  void dispose() {
    _lugar.dispose();
    super.dispose();
  }

  Future<void> _elegir(bool inicio) async {
    final t = await showTimePicker(context: context, initialTime: inicio ? _inicio : _fin);
    if (t != null) setState(() => inicio ? _inicio = t : _fin = t);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Horario de ${widget.curso}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<int>(
              initialValue: _dia,
              decoration: const InputDecoration(labelText: 'Día'),
              items: [for (var i = 1; i <= 7; i++) DropdownMenuItem(value: i, child: Text(diasSemana[i - 1]))],
              onChanged: (v) => setState(() => _dia = v ?? 1),
            ),
            const SizedBox(height: Espacio.m),
            Row(children: [
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: () => _elegir(true), icon: const Icon(Icons.schedule), label: Text('De ${_txt(_inicio)}'))),
              const SizedBox(width: Espacio.s),
              Expanded(
                  child: OutlinedButton.icon(
                      onPressed: () => _elegir(false), icon: const Icon(Icons.schedule), label: Text('a ${_txt(_fin)}'))),
            ]),
            if (_minF <= _minI)
              const Padding(
                padding: EdgeInsets.only(top: Espacio.s),
                child: Text('La clase termina después de empezar.', style: TextStyle(color: ColoresCartec.error)),
              ),
            const SizedBox(height: Espacio.m),
            TextField(
              controller: _lugar,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Lugar (opcional)', hintText: 'Ej.: Aula 3, Laboratorio'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: _minF > _minI
                ? () => Navigator.pop(context, (_dia, _txt(_inicio), _txt(_fin), _lugar.text.trim().isEmpty ? null : _lugar.text.trim()))
                : null,
            child: const Text('Guardar'),
          ),
        ],
      );
}

class _DialogoDocentes extends StatefulWidget {
  const _DialogoDocentes({required this.curso, required this.docentes, required this.actuales});
  final String curso;
  final List<Miembro> docentes;
  final Set<String> actuales;
  @override
  State<_DialogoDocentes> createState() => _DialogoDocentesState();
}

class _DialogoDocentesState extends State<_DialogoDocentes> {
  late final Set<String> _elegidos = {...widget.actuales};
  String _busca = '';

  @override
  Widget build(BuildContext context) {
    final lista = filtrar(widget.docentes, _busca, (m) => m.nombre);
    return AlertDialog(
      title: Text('Docentes a cargo de ${widget.curso}'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.docentes.length > 6) BarraBusqueda(pista: 'Buscar docente', alCambiar: (v) => setState(() => _busca = v)),
          if (widget.docentes.isEmpty)
            const Padding(
              padding: EdgeInsets.all(Espacio.l),
              child: Text('No hay docentes en la academia. Invítalos desde el Dashboard (Equipo).'),
            ),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final m in lista)
                CheckboxListTile(
                  value: _elegidos.contains(m.usuarioId),
                  onChanged: (v) => setState(() => v == true ? _elegidos.add(m.usuarioId) : _elegidos.remove(m.usuarioId)),
                  title: Text(m.nombre),
                  subtitle: Text(m.roles.contains('admin') ? 'Admin' : 'Docente'),
                ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, _elegidos), child: const Text('Guardar')),
      ],
    );
  }
}
