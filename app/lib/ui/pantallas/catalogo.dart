import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../datos/api_lms.dart';
import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';

class PantallaCatalogo extends StatefulWidget {
  const PantallaCatalogo({super.key, required this.repo, required this.sesion});
  final RepositorioLms repo;
  final SesionControlador sesion;
  @override
  State<PantallaCatalogo> createState() => _PantallaCatalogoState();
}

class _PantallaCatalogoState extends State<PantallaCatalogo> {
  final _busqueda = TextEditingController();
  late Future<Catalogo> _catalogo = widget.repo.catalogo();

  void _buscar() => setState(() => _catalogo = widget.repo.catalogo(busqueda: _busqueda.text));

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BarraCartec(sesion: widget.sesion),
        bottomNavigationBar: const NavInferior(indice: 1),
        body: ListView(children: [
          Contenido(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cursos', style: Theme.of(context).textTheme.headlineLarge),
              const SizedBox(height: 16),
              TextField(
                controller: _busqueda,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _buscar(),
                maxLength: 80,
                decoration: InputDecoration(
                  hintText: 'Busca por tema: caída libre, divisibilidad, hipótesis...',
                  prefixIcon: const Icon(Icons.search),
                  counterText: '',
                  suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: _buscar),
                ),
              ),
              const SizedBox(height: 20),
              Cargando<Catalogo>(
                future: _catalogo,
                reintentar: _buscar,
                builder: (context, c) => c.cursos.isEmpty
                    ? const Padding(padding: EdgeInsets.all(24), child: Text('No encontramos cursos con esa búsqueda.'))
                    : GrillaCursos(cursos: c.cursos),
              ),
            ]),
          ),
        ]),
      );
}

class GrillaCursos extends StatelessWidget {
  const GrillaCursos({super.key, required this.cursos});
  final List<Curso> cursos;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, r) {
        final columnas = r.maxWidth > 900 ? 3 : (r.maxWidth > 560 ? 2 : 1);
        final ancho = (r.maxWidth - (columnas - 1) * 16) / columnas;
        return Wrap(spacing: 16, runSpacing: 16, children: [
          for (final c in cursos) SizedBox(width: ancho, child: TarjetaCurso(curso: c)),
        ]);
      });
}

class TarjetaCurso extends StatelessWidget {
  const TarjetaCurso({super.key, required this.curso});
  final Curso curso;

  IconData get _icono => switch (curso.categoria) {
        'Física' => Icons.rocket_launch_outlined,
        'Matemática' => Icons.calculate_outlined,
        'Ciencia' => Icons.science_outlined,
        _ => Icons.menu_book_outlined,
      };

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.go('/cursos/${curso.id}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 96,
              color: ColoresCartec.azulMarino,
              alignment: Alignment.center,
              child: Icon(_icono, size: 44, color: ColoresCartec.dorado),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (curso.categoria != null) EtiquetaCategoria(curso.categoria!),
                const SizedBox(height: 8),
                Text(curso.titulo, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 6),
                Text(curso.descripcion, maxLines: 3, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
      );
}
