import 'package:flutter/material.dart';

import '../../app.dart';
import '../../dominio/matricula.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/busqueda.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

const _meses = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

/// Calendario de clases. El alumno ve las de su grupo; el docente, las de
/// los cursos que dicta; el admin, todas (y puede buscar por curso,
/// grupo o docente). Vista semanal y mensual.
class PantallaCalendario extends StatefulWidget {
  const PantallaCalendario({super.key, required this.dep, this.hoy});
  final Dependencias dep;
  /// Solo para pruebas.
  final DateTime? hoy;
  @override
  State<PantallaCalendario> createState() => _PantallaCalendarioState();
}

class _PantallaCalendarioState extends State<PantallaCalendario> {
  late final DateTime _hoy = _soloFecha(widget.hoy ?? DateTime.now());
  late DateTime _ancla = _hoy;
  bool _mes = false;
  String _busca = '';
  late DateTime _dia = _hoy;

  static DateTime _soloFecha(DateTime d) => DateTime(d.year, d.month, d.day);
  DateTime get _lunes => _ancla.subtract(Duration(days: _ancla.weekday - 1));

  (DateTime, DateTime) get _rango {
    if (!_mes) return (_lunes, _lunes.add(const Duration(days: 6)));
    final primero = DateTime(_ancla.year, _ancla.month, 1);
    final desde = primero.subtract(Duration(days: primero.weekday - 1));
    final ultimo = DateTime(_ancla.year, _ancla.month + 1, 0);
    final hasta = ultimo.add(Duration(days: 7 - ultimo.weekday));
    return (desde, hasta);
  }

  void _mover(int paso) => setState(() {
        _ancla = _mes ? DateTime(_ancla.year, _ancla.month + paso, 1) : _ancla.add(Duration(days: 7 * paso));
        _dia = _mes ? _ancla : _lunes;
      });

  String get _titulo {
    if (_mes) return '${_meses[_ancla.month - 1][0].toUpperCase()}${_meses[_ancla.month - 1].substring(1)} ${_ancla.year}';
    final (d, h) = _rango;
    return d.month == h.month
        ? '${d.day} al ${h.day} de ${_meses[h.month - 1]}'
        : '${d.day} de ${_meses[d.month - 1]} al ${h.day} de ${_meses[h.month - 1]}';
  }

  Future<(List<EventoCalendario>, List<MiGrupo>)> _cargar() async {
    final (d, h) = _rango;
    final r = await Future.wait([
      widget.dep.repo.calendario(isoFecha(d), isoFecha(h)),
      widget.dep.repo.miMatricula().catchError((_) => <MiGrupo>[]),
    ]);
    return (r[0] as List<EventoCalendario>, r[1] as List<MiGrupo>);
  }

  @override
  Widget build(BuildContext context) => ListView(children: [
        Contenido(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const EncabezadoSeccion(nivel: 1, titulo: 'Calendario', subtitulo: 'Tus clases por semana o por mes.'),
            const SizedBox(height: Espacio.m),
            Wrap(spacing: Espacio.m, runSpacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.view_week_outlined), label: Text('Semana')),
                  ButtonSegment(value: true, icon: Icon(Icons.calendar_month_outlined), label: Text('Mes')),
                ],
                selected: {_mes},
                onSelectionChanged: (s) => setState(() {
                  _mes = s.first;
                  _dia = _hoy;
                  _ancla = _hoy;
                }),
              ),
              IconButton(tooltip: 'Anterior', onPressed: () => _mover(-1), icon: const Icon(Icons.chevron_left)),
              Text(_titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              IconButton(tooltip: 'Siguiente', onPressed: () => _mover(1), icon: const Icon(Icons.chevron_right)),
              TextButton(
                  onPressed: () => setState(() {
                        _ancla = _hoy;
                        _dia = _hoy;
                      }),
                  child: const Text('Hoy')),
              SizedBox(width: 280, child: BarraBusqueda(pista: 'Buscar curso, grupo o docente', alCambiar: (v) => setState(() => _busca = v))),
            ]),
            const SizedBox(height: Espacio.l),
            VistaAsincrona<(List<EventoCalendario>, List<MiGrupo>)>(
              key: ValueKey('${_mes}_${isoFecha(_ancla)}'),
              cargar: _cargar,
              construir: (context, datos, _) {
                final (todos, grupos) = datos;
                final eventos = filtrar(todos, _busca, (e) => [e.curso, e.grupo, e.lugar ?? '', ...e.docentes].join(' '));
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (grupos.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Espacio.m),
                      child: Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
                        for (final g in grupos)
                          Insignia('${g.grupo}${g.turno == null ? '' : ' · ${turnoLegible(g.turno)}'} · ${g.periodo}',
                              tono: TonoInsignia.marca, icono: Icons.groups_2_outlined),
                      ]),
                    ),
                  if (todos.isEmpty)
                    const EstadoVacio(
                      icono: Icons.event_busy_outlined,
                      titulo: 'Sin clases en estas fechas',
                      mensaje: 'Las clases aparecen cuando la academia arma los grupos con sus horarios.',
                    )
                  else if (_mes)
                    _VistaMes(
                      eventos: eventos,
                      rango: _rango,
                      mes: _ancla.month,
                      hoy: _hoy,
                      elegido: _dia,
                      alElegir: (d) => setState(() => _dia = d),
                    )
                  else
                    _VistaSemana(eventos: eventos, lunes: _lunes, hoy: _hoy),
                ]);
              },
            ),
            const SizedBox(height: Espacio.xxl),
          ]),
        ),
      ]);
}

class _Clase extends StatelessWidget {
  const _Clase(this.e);
  final EventoCalendario e;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: Espacio.s),
        padding: const EdgeInsets.all(Espacio.m),
        decoration: BoxDecoration(
          color: ColoresCartec.crema,
          borderRadius: BorderRadius.circular(10),
          border: const Border(left: BorderSide(color: ColoresCartec.dorado, width: 4)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${e.inicio}–${e.fin}', style: const TextStyle(fontWeight: FontWeight.w800, color: ColoresCartec.azulMarino)),
          Text(e.curso, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(
            [
              '${e.grupo}${e.turno == null ? '' : ' · ${turnoLegible(e.turno)}'}',
              if (e.lugar != null) e.lugar!,
              if (e.docentes.isNotEmpty) e.docentes.join(', '),
            ].join(' · '),
            style: const TextStyle(color: ColoresCartec.gris, fontSize: 12),
          ),
        ]),
      );
}

class _VistaSemana extends StatelessWidget {
  const _VistaSemana({required this.eventos, required this.lunes, required this.hoy});
  final List<EventoCalendario> eventos;
  final DateTime lunes, hoy;

  @override
  Widget build(BuildContext context) {
    final dias = [for (var i = 0; i < 7; i++) lunes.add(Duration(days: i))];
    Widget columna(DateTime d) {
      final suyos = eventos.where((e) => e.fecha == isoFecha(d)).toList();
      final esHoy = d == hoy;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: Espacio.s, horizontal: Espacio.s),
          decoration: BoxDecoration(
            color: esHoy ? ColoresCartec.azulMarino : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text('${diasCortos[d.weekday - 1]} ${d.day}',
              style: TextStyle(fontWeight: FontWeight.w800, color: esHoy ? ColoresCartec.crema : ColoresCartec.azulMarino)),
        ),
        const SizedBox(height: Espacio.s),
        if (suyos.isEmpty)
          const Padding(
            padding: EdgeInsets.all(Espacio.s),
            child: Text('—', style: TextStyle(color: ColoresCartec.gris)),
          ),
        for (final e in suyos) _Clase(e),
      ]);
    }

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 900) {
        // En pantalla angosta: un día debajo del otro.
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final d in dias) Padding(padding: const EdgeInsets.only(bottom: Espacio.m), child: columna(d)),
        ]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final d in dias) Expanded(child: Padding(padding: const EdgeInsets.all(Espacio.xs), child: columna(d))),
      ]);
    });
  }
}

class _VistaMes extends StatelessWidget {
  const _VistaMes({
    required this.eventos,
    required this.rango,
    required this.mes,
    required this.hoy,
    required this.elegido,
    required this.alElegir,
  });
  final List<EventoCalendario> eventos;
  final (DateTime, DateTime) rango;
  final int mes;
  final DateTime hoy, elegido;
  final void Function(DateTime) alElegir;

  @override
  Widget build(BuildContext context) {
    final (desde, hasta) = rango;
    final dias = <DateTime>[];
    for (var d = desde; !d.isAfter(hasta); d = DateTime(d.year, d.month, d.day + 1)) {
      dias.add(d);
    }
    final delDia = eventos.where((e) => e.fecha == isoFecha(elegido)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final n in diasCortos)
          Expanded(child: Center(child: Text(n, style: const TextStyle(fontWeight: FontWeight.w700, color: ColoresCartec.gris)))),
      ]),
      const SizedBox(height: Espacio.xs),
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        childAspectRatio: 1.2,
        children: [
          for (final d in dias)
            Builder(builder: (context) {
              final n = eventos.where((e) => e.fecha == isoFecha(d)).length;
              final fuera = d.month != mes;
              final sel = d == elegido;
              return InkWell(
                onTap: () => alElegir(d),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: sel ? ColoresCartec.azulMarino : (d == hoy ? ColoresCartec.crema : null),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: ColoresCartec.cremaProfunda),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('${d.day}',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: sel ? ColoresCartec.crema : (fuera ? ColoresCartec.gris : ColoresCartec.azulMarino))),
                    if (n > 0)
                      Text(n == 1 ? '1 clase' : '$n clases',
                          style: TextStyle(fontSize: 11, color: sel ? ColoresCartec.doradoClaro : ColoresCartec.doradoTexto)),
                  ]),
                ),
              );
            }),
        ],
      ),
      const SizedBox(height: Espacio.l),
      Text('${diasSemana[elegido.weekday - 1]} ${fechaCorta(isoFecha(elegido))}', style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: Espacio.s),
      if (delDia.isEmpty) const Text('Sin clases este día.', style: TextStyle(color: ColoresCartec.gris)),
      for (final e in delDia) _Clase(e),
    ]);
  }
}
