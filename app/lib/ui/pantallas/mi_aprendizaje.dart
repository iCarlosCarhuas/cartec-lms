import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../datos/api_lms.dart';
import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';

class PantallaMiAprendizaje extends StatefulWidget {
  const PantallaMiAprendizaje({super.key, required this.repo, required this.sesion});
  final RepositorioLms repo;
  final SesionControlador sesion;
  @override
  State<PantallaMiAprendizaje> createState() => _PantallaMiAprendizajeState();
}

class _PantallaMiAprendizajeState extends State<PantallaMiAprendizaje> {
  late Future<List<MiCurso>> _cursos = widget.repo.miAprendizaje();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BarraCartec(sesion: widget.sesion),
        bottomNavigationBar: const NavInferior(indice: 2),
        body: ListView(children: [
          Contenido(
            anchoMax: 880,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Mi aprendizaje', style: Theme.of(context).textTheme.headlineLarge),
              const SizedBox(height: 16),
              Cargando<List<MiCurso>>(
                future: _cursos,
                reintentar: () => setState(() => _cursos = widget.repo.miAprendizaje()),
                builder: (context, cursos) => cursos.isEmpty
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Todavía no te inscribiste en ningún curso.'),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => context.go('/cursos'), child: const Text('Ver cursos')),
                      ])
                    : Column(children: [
                        for (final c in cursos)
                          Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                InkWell(
                                  onTap: () => context.go('/cursos/${c.cursoId}'),
                                  child: Text(c.titulo, style: Theme.of(context).textTheme.titleLarge),
                                ),
                                const SizedBox(height: 12),
                                BarraAvance(porcentaje: c.avance.porcentaje),
                                const SizedBox(height: 8),
                                Text('${c.avance.completadas} de ${c.avance.total} lecciones'),
                                const SizedBox(height: 12),
                                if (c.siguienteId != null)
                                  OutlinedButton.icon(
                                    onPressed: () => context.go('/lecciones/${c.siguienteId}?curso=${c.cursoId}'
                                        '&titulo=${Uri.encodeComponent(c.siguienteTitulo ?? '')}'),
                                    icon: const Icon(Icons.play_arrow),
                                    label: Text('Sigue con: ${c.siguienteTitulo}'),
                                  )
                                else
                                  const Row(children: [
                                    Icon(Icons.emoji_events, color: ColoresCartec.dorado),
                                    SizedBox(width: 8),
                                    Text('Completaste todas las lecciones. ¡Rinde la evaluación final!'),
                                  ]),
                              ]),
                            ),
                          ),
                      ]),
              ),
            ]),
          ),
        ]),
      );
}
