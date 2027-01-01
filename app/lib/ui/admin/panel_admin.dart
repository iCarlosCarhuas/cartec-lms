import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Panel de la institución (solo admin): reportes por curso y miembros
/// con sus roles. Las cifras salen de la vista materializada de la base
/// (se refresca sola cada pocos minutos), no de contar filas aquí.
class PantallaPanelAdmin extends StatelessWidget {
  const PantallaPanelAdmin({super.key, required this.dep});
  final Dependencias dep;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Column(children: [
          Container(
            color: ColoresCartec.blanco,
            child: Contenido(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                EncabezadoSeccion(
                  nivel: 1,
                  titulo: dep.perfil.contexto?.institucion ?? 'Institución',
                  subtitulo: 'Resultados de la academia y quién puede hacer qué.',
                ),
                const SizedBox(height: Espacio.l),
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(icon: Icon(Icons.insights_outlined), text: 'Resumen'),
                    Tab(icon: Icon(Icons.manage_accounts_outlined), text: 'Miembros y roles'),
                  ],
                ),
              ]),
            ),
          ),
          Expanded(
            child: TabBarView(children: [
              _Resumen(dep: dep),
              _Miembros(dep: dep),
            ]),
          ),
        ]),
      );
}

class _Resumen extends StatelessWidget {
  const _Resumen({required this.dep});
  final Dependencias dep;
  @override
  Widget build(BuildContext context) => VistaAsincrona<List<FilaReporte>>(
        cargar: dep.repo.reporte,
        esVacio: (l) => l.isEmpty,
        vacio: const EstadoVacio(icono: Icons.insights_outlined, titulo: 'Todavía no hay cursos para reportar'),
        construir: (context, filas, recargar) {
          final inscritos = filas.fold<int>(0, (s, f) => s + f.inscritos);
          final certificados = filas.fold<int>(0, (s, f) => s + f.certificados);
          final intentos = filas.fold<int>(0, (s, f) => s + f.intentos);
          final aprobacion =
              intentos == 0 ? 0 : filas.fold<double>(0, (s, f) => s + f.tasaAprobacion * f.intentos) / intentos;
          return RefreshIndicator(
            onRefresh: recargar,
            child: ListView(children: [
              Contenido(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GrillaCifras(hijos: [
                    TarjetaCifra(icono: Icons.library_books, valor: '${filas.length}', etiqueta: 'cursos', oscura: true),
                    TarjetaCifra(icono: Icons.groups, valor: '$inscritos', etiqueta: 'inscripciones'),
                    TarjetaCifra(icono: Icons.workspace_premium, valor: '$certificados', etiqueta: 'certificados'),
                    TarjetaCifra(icono: Icons.trending_up, valor: '${aprobacion.toStringAsFixed(0)}%', etiqueta: 'aprobación'),
                  ]),
                  const SizedBox(height: Espacio.xl),
                  const EncabezadoSeccion(
                    titulo: 'Por curso',
                    subtitulo: 'Se actualiza cada pocos minutos. Desliza hacia abajo para recargar.',
                  ),
                  const SizedBox(height: Espacio.l),
                  for (final f in filas) ...[
                    Card(
                      child: InkWell(
                        onTap: () => context.go('/ensenar/cursos/${f.cursoId}/notas'),
                        child: Padding(
                          padding: const EdgeInsets.all(Espacio.l),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text(f.titulo, style: Theme.of(context).textTheme.titleMedium)),
                              insigniaEstadoCurso(f.estado),
                            ]),
                            const SizedBox(height: Espacio.m),
                            BarraAvance(porcentaje: f.avancePromedio),
                            const SizedBox(height: Espacio.s),
                            Wrap(spacing: Espacio.xl, runSpacing: Espacio.xs, children: [
                              Text('${f.inscritos} inscritos'),
                              Text('${f.certificados} certificados'),
                              Text('${f.intentos} intentos'),
                              Text('nota promedio ${f.notaPromedio.toStringAsFixed(1)}'),
                              Text('aprobación ${f.tasaAprobacion.toStringAsFixed(0)}%'),
                            ]),
                          ]),
                        ),
                      ),
                    ),
                    const SizedBox(height: Espacio.m),
                  ],
                ]),
              ),
            ]),
          );
        },
      );
}

class _Miembros extends StatefulWidget {
  const _Miembros({required this.dep});
  final Dependencias dep;
  @override
  State<_Miembros> createState() => _MiembrosState();
}

class _MiembrosState extends State<_Miembros> {
  Key _clave = UniqueKey();
  String _buscar = '';
  String? _rol;
  final Set<String> _cambiando = {};

  static const _roles = [
    ('alumno', 'Alumno', Icons.school_outlined),
    ('docente', 'Docente', Icons.edit_note),
    ('admin', 'Admin', Icons.admin_panel_settings_outlined),
  ];

  Future<void> _alternar(Miembro m, String rol, bool dar) async {
    if (!dar && rol == 'admin') {
      final ok = await confirmar(
        context,
        titulo: 'Quitar el rol de admin a ${m.nombre}',
        mensaje: 'Dejará de ver este panel y de gestionar miembros. La academia siempre debe tener al menos un admin.',
        accion: 'Quitar admin',
      );
      if (!ok) return;
    }
    setState(() => _cambiando.add(m.usuarioId));
    try {
      dar ? await widget.dep.repo.asignarRol(m.usuarioId, rol) : await widget.dep.repo.quitarRol(m.usuarioId, rol);
      if (!mounted) return;
      avisar(context, dar ? '${m.nombre} ahora es $rol.' : 'Se quitó el rol $rol a ${m.nombre}.', exito: true);
      setState(() => _clave = UniqueKey());
      // Si me cambié a mí mismo, el menú debe reflejarlo.
      await widget.dep.perfil.recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _cambiando.remove(m.usuarioId));
    }
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<Miembro>>(
        key: _clave,
        cargar: widget.dep.repo.miembros,
        esVacio: (l) => l.isEmpty,
        construir: (context, miembros, recargar) {
          final visibles = miembros
              .where((m) =>
                  m.nombre.toLowerCase().contains(_buscar.toLowerCase()) && (_rol == null || m.roles.contains(_rol)))
              .toList();
          return ListView(children: [
            Contenido(
              anchoMax: 960,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: Espacio.m, runSpacing: Espacio.m, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  SizedBox(
                    width: 320,
                    child: TextField(
                      decoration: const InputDecoration(hintText: 'Buscar por nombre', prefixIcon: Icon(Icons.search), isDense: true),
                      onChanged: (v) => setState(() => _buscar = v.trim()),
                    ),
                  ),
                  ChoiceChip(label: Text('Todos (${miembros.length})'), selected: _rol == null, onSelected: (_) => setState(() => _rol = null)),
                  for (final (codigo, nombre, _) in _roles)
                    ChoiceChip(
                      label: Text('$nombre (${miembros.where((m) => m.roles.contains(codigo)).length})'),
                      selected: _rol == codigo,
                      onSelected: (_) => setState(() => _rol = codigo),
                    ),
                ]),
                const SizedBox(height: Espacio.l),
                const Text(
                  'Toca un rol para darlo o quitarlo. Los alumnos entran cuando registras su correo en el Dashboard.',
                  style: TextStyle(color: ColoresCartec.gris),
                ),
                const SizedBox(height: Espacio.l),
                if (visibles.isEmpty) const EstadoVacio(icono: Icons.person_search_outlined, titulo: 'Nadie coincide con la búsqueda'),
                for (final m in visibles) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Espacio.l),
                      child: Wrap(
                        spacing: Espacio.l,
                        runSpacing: Espacio.m,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              CircleAvatar(
                                backgroundColor: ColoresCartec.crema,
                                child: Text(m.nombre.isEmpty ? '?' : m.nombre[0].toUpperCase(),
                                    style: const TextStyle(fontWeight: FontWeight.w800, color: ColoresCartec.azulMarino)),
                              ),
                              const SizedBox(width: Espacio.m),
                              Flexible(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(m.esYo ? '${m.nombre} (tú)' : m.nombre, style: const TextStyle(fontWeight: FontWeight.w800)),
                                  Text('Desde ${_fecha(m.desde)}', style: const TextStyle(color: ColoresCartec.gris, fontSize: 13)),
                                ]),
                              ),
                            ]),
                          ),
                          if (_cambiando.contains(m.usuarioId))
                            const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                          else
                            Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
                              for (final (codigo, nombre, icono) in _roles)
                                if (m.esYo && codigo == 'admin' && m.roles.contains('admin'))
                                  // La base tampoco lo permite (ADMIN_PROPIO): así nadie
                                  // se deja fuera del panel por un toque.
                                  Tooltip(
                                    message: 'No puedes quitarte tu propio rol de admin',
                                    child: Chip(avatar: const Icon(Icons.lock_outline, size: 18), label: Text(nombre)),
                                  )
                                else
                                  FilterChip(
                                    avatar: Icon(icono, size: 18),
                                    label: Text(nombre),
                                    selected: m.roles.contains(codigo),
                                    tooltip: m.roles.contains(codigo) ? 'Quitar rol $nombre' : 'Dar rol $nombre',
                                    onSelected: (dar) => _alternar(m, codigo, dar),
                                  ),
                            ]),
                            if (m.esYo && m.roles.contains('admin'))
                              const Padding(
                                padding: EdgeInsets.only(top: Espacio.xs),
                                child: Text('Tu admin no se puede quitar desde tu cuenta. Si hace falta, otro admin te lo quita.',
                                    style: TextStyle(color: ColoresCartec.gris)),
                              ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Espacio.m),
                ],
              ]),
            ),
          ]);
        },
      );

  static String _fecha(String iso) {
    final f = DateTime.tryParse(iso)?.toLocal();
    if (f == null) return iso;
    const meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    return '${f.day} ${meses[f.month - 1]} ${f.year}';
  }
}
