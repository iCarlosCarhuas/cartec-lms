import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/busqueda.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Notas de un curso: una fila por alumno con avance, intentos, mejor
/// nota y certificado. Tabla en escritorio, tarjetas en celular.
class PantallaNotasCurso extends StatefulWidget {
  const PantallaNotasCurso({super.key, required this.dep, required this.cursoId});
  final Dependencias dep;
  final String cursoId;
  @override
  State<PantallaNotasCurso> createState() => _PantallaNotasCursoState();
}

enum _Filtro { todos, aprobados, pendientes }

class _PantallaNotasCursoState extends State<PantallaNotasCurso> {
  String _buscar = '';
  _Filtro _filtro = _Filtro.todos;

  /// CSV para pegar en Excel o Google Sheets. Las celdas que empiezan con
  /// = + - @ se escapan: así una hoja no ejecuta una fórmula escondida en
  /// un nombre ("CSV injection", OWASP A03).
  static String _csv(List<NotaAlumno> notas) {
    String celda(String v) {
      final seguro = RegExp(r'^[=+\-@]').hasMatch(v) ? "'$v" : v;
      return '"${seguro.replaceAll('"', '""')}"';
    }

    return [
      'alumno,avance,intentos,mejor_nota,aprobado,certificado',
      for (final n in notas)
        [
          celda(n.nombre),
          '${n.porcentaje}%',
          '${n.intentos}',
          n.mejorNota?.toStringAsFixed(1) ?? '',
          n.aprobado ? 'sí' : 'no',
          celda(n.certificado ?? ''),
        ].join(','),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<NotaAlumno>>(
        cargar: () => widget.dep.repo.notas(widget.cursoId),
        esVacio: (l) => l.isEmpty,
        vacio: EstadoVacio(
          icono: Icons.groups_outlined,
          titulo: 'Este curso aún no tiene alumnos',
          mensaje: 'Cuando alguien se inscriba, verás aquí su avance y sus notas.',
          accion: OutlinedButton(onPressed: () => context.go('/ensenar/cursos/${widget.cursoId}'), child: const Text('Volver al curso')),
        ),
        construir: (context, notas, recargar) {
          final aprobados = notas.where((n) => n.aprobado).length;
          final avance = notas.fold<int>(0, (s, n) => s + n.porcentaje) / notas.length;
          final conNota = notas.where((n) => n.mejorNota != null).toList();
          final promedio = conNota.isEmpty ? null : conNota.fold<double>(0, (s, n) => s + n.mejorNota!) / conNota.length;
          final visibles = filtrar(
              notas
                  .where((n) =>
                      switch (_filtro) { _Filtro.todos => true, _Filtro.aprobados => n.aprobado, _Filtro.pendientes => !n.aprobado })
                  .toList(),
              _buscar,
              (n) => n.nombre);

          return RefreshIndicator(
            onRefresh: recargar,
            child: ListView(children: [
              Contenido(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => context.go('/ensenar/cursos/${widget.cursoId}'),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: const Text('Volver al curso'),
                  ),
                  const SizedBox(height: Espacio.s),
                  EncabezadoSeccion(
                    nivel: 1,
                    titulo: 'Notas del curso',
                    accion: OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _csv(visibles)));
                        avisar(context, 'Copiado. Pégalo en Excel o Google Sheets.', exito: true);
                      },
                      icon: const Icon(Icons.table_view_outlined),
                      label: const Text('Copiar como tabla'),
                    ),
                  ),
                  const SizedBox(height: Espacio.xl),
                  GrillaCifras(hijos: [
                    TarjetaCifra(icono: Icons.groups, valor: '${notas.length}', etiqueta: 'alumnos', oscura: true),
                    TarjetaCifra(icono: Icons.verified, valor: '$aprobados', etiqueta: 'aprobaron'),
                    TarjetaCifra(icono: Icons.trending_up, valor: '${avance.toStringAsFixed(0)}%', etiqueta: 'avance promedio'),
                    TarjetaCifra(
                        icono: Icons.grade_outlined,
                        valor: promedio == null ? '—' : promedio.toStringAsFixed(1),
                        etiqueta: 'nota promedio'),
                  ]),
                  const SizedBox(height: Espacio.xl),
                  Wrap(spacing: Espacio.m, runSpacing: Espacio.m, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SizedBox(
                      width: 320,
                      child: TextField(
                        decoration: const InputDecoration(hintText: 'Buscar alumno', prefixIcon: Icon(Icons.search), isDense: true),
                        onChanged: (v) => setState(() => _buscar = v.trim()),
                      ),
                    ),
                    SegmentedButton<_Filtro>(
                      segments: const [
                        ButtonSegment(value: _Filtro.todos, label: Text('Todos')),
                        ButtonSegment(value: _Filtro.aprobados, label: Text('Aprobados')),
                        ButtonSegment(value: _Filtro.pendientes, label: Text('Pendientes')),
                      ],
                      selected: {_filtro},
                      onSelectionChanged: (s) => setState(() => _filtro = s.first),
                    ),
                  ]),
                  const SizedBox(height: Espacio.l),
                  if (visibles.isEmpty)
                    const EstadoVacio(icono: Icons.search_off, titulo: 'Nadie coincide con el filtro')
                  else if (Pantalla.esAncha(context))
                    _Tabla(notas: visibles)
                  else
                    Column(children: [for (final n in visibles) _TarjetaNota(n: n)]),
                ]),
              ),
            ]),
          );
        },
      );
}

class _Tabla extends StatelessWidget {
  const _Tabla({required this.notas});
  final List<NotaAlumno> notas;
  @override
  Widget build(BuildContext context) => Card(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingTextStyle: const TextStyle(fontWeight: FontWeight.w800, color: ColoresCartec.azulMarino),
            columns: const [
              DataColumn(label: Text('Alumno')),
              DataColumn(label: Text('Avance')),
              DataColumn(label: Text('Intentos'), numeric: true),
              DataColumn(label: Text('Mejor nota'), numeric: true),
              DataColumn(label: Text('Estado')),
              DataColumn(label: Text('Certificado')),
            ],
            rows: [
              for (final n in notas)
                DataRow(cells: [
                  DataCell(Text(n.nombre, style: const TextStyle(fontWeight: FontWeight.w600))),
                  DataCell(SizedBox(width: 180, child: BarraAvance(porcentaje: n.porcentaje.toDouble(), alto: 8))),
                  DataCell(Text('${n.intentos}')),
                  DataCell(Text(n.mejorNota?.toStringAsFixed(1) ?? '—')),
                  DataCell(n.aprobado
                      ? const Insignia('Aprobado', tono: TonoInsignia.exito)
                      : n.intentos == 0
                          ? const Insignia('Sin rendir')
                          : const Insignia('No aprobado', tono: TonoInsignia.aviso)),
                  DataCell(n.certificado == null
                      ? const Text('—')
                      : TextButton(
                          onPressed: () => context.go('/verificar/${n.certificado}'),
                          child: Text(n.certificado!, style: const TextStyle(fontFamily: 'monospace')),
                        )),
                ]),
            ],
          ),
        ),
      );
}

class _TarjetaNota extends StatelessWidget {
  const _TarjetaNota({required this.n});
  final NotaAlumno n;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Espacio.m),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(Espacio.l),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(n.nombre, style: const TextStyle(fontWeight: FontWeight.w800))),
                if (n.aprobado) const Insignia('Aprobado', tono: TonoInsignia.exito),
              ]),
              const SizedBox(height: Espacio.m),
              BarraAvance(porcentaje: n.porcentaje.toDouble(), alto: 8),
              const SizedBox(height: Espacio.s),
              Text('${n.intentos} intentos · mejor nota ${n.mejorNota?.toStringAsFixed(1) ?? '—'}',
                  style: const TextStyle(color: ColoresCartec.gris)),
            ]),
          ),
        ),
      );
}
