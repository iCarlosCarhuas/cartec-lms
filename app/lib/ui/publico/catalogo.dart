import 'dart:async';

import 'package:flutter/material.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/busqueda.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import 'tarjeta_curso.dart';

/// Catálogo con búsqueda (en la base, con texto completo en español) y
/// filtros por área (en la app, sobre lo que ya llegó: cero peticiones).
class PantallaCatalogo extends StatefulWidget {
  const PantallaCatalogo({super.key, required this.dep, this.area});
  final Dependencias dep;
  final String? area;
  @override
  State<PantallaCatalogo> createState() => _PantallaCatalogoState();
}

class _PantallaCatalogoState extends State<PantallaCatalogo> {
  final _buscar = TextEditingController();
  Timer? _espera;
  String _consulta = '';
  late String? _area = widget.area;
  Key _clave = UniqueKey();

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    super.dispose();
  }

  /// "Debounce": esperamos 250 ms después de la última tecla. La búsqueda
  /// corre aquí mismo sobre el catálogo ya cargado: sin tildes, sin
  /// mayúsculas y perdonando una letra equivocada ("cinematica", "caida
  /// libe"), en título, descripción, área y docentes.
  void _alEscribir(String texto) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || texto.trim() == _consulta) return;
      setState(() => _consulta = texto.trim());
    });
  }

  @override
  Widget build(BuildContext context) => ListView(children: [
        Contenido(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const EncabezadoSeccion(
              nivel: 1,
              titulo: 'Cursos',
              subtitulo: 'Busca por tema o filtra por área. Todos los cursos son de Academia CARTEC.',
            ),
            const SizedBox(height: Espacio.xl),
            TextField(
              controller: _buscar,
              onChanged: _alEscribir,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Buscar: caída libre, números primos, método científico...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _buscar.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Borrar búsqueda',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _buscar.clear();
                          _alEscribir('');
                        }),
              ),
            ),
            const SizedBox(height: Espacio.l),
            VistaAsincrona<Catalogo>(
              key: _clave,
              cargar: () => widget.dep.repo.catalogo(),
              esqueleto: const EsqueletoTarjetas(),
              construir: (context, c, recargar) {
                final areas = {for (final x in c.cursos) if (x.categoria != null) x.categoria!}.toList()..sort();
                final delArea = _area == null ? c.cursos : c.cursos.where((x) => x.categoria == _area).toList();
                final visibles = filtrar(
                    delArea, _consulta, (x) => [x.titulo, x.descripcion, x.categoria ?? '', x.autor ?? '', ...x.docentes].join(' '));
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (areas.isNotEmpty)
                    Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
                      ChoiceChip(label: const Text('Todas'), selected: _area == null, onSelected: (_) => setState(() => _area = null)),
                      for (final a in areas)
                        ChoiceChip(label: Text(a), selected: _area == a, onSelected: (_) => setState(() => _area = a)),
                    ]),
                  const SizedBox(height: Espacio.l),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '${visibles.length} ${visibles.length == 1 ? 'curso' : 'cursos'}'
                      '${_consulta.isEmpty ? '' : ' para "$_consulta"'}',
                      style: const TextStyle(color: ColoresCartec.gris),
                    ),
                  ),
                  const SizedBox(height: Espacio.l),
                  if (visibles.isEmpty && _consulta.isEmpty && _area == null)
                    const EstadoVacio(
                      icono: Icons.auto_stories_outlined,
                      titulo: 'Muy pronto, nuevos cursos',
                      mensaje: 'Los docentes de la academia están preparando los primeros cursos. Vuelve en unos días.',
                    )
                  else if (visibles.isEmpty)
                    EstadoVacio(
                      icono: Icons.search_off,
                      titulo: 'No encontramos cursos',
                      mensaje: 'Prueba con otra palabra o quita el filtro de área.',
                      accion: OutlinedButton(
                        onPressed: () {
                          _buscar.clear();
                          setState(() {
                            _area = null;
                            _consulta = '';
                            _clave = UniqueKey();
                          });
                        },
                        child: const Text('Ver todos los cursos'),
                      ),
                    )
                  else
                    GrillaTarjetas(hijos: [for (final x in visibles) TarjetaCurso(curso: x)]),
                ]);
              },
            ),
          ]),
        ),
      ]);
}
