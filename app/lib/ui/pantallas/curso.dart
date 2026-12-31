import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../datos/api_lms.dart';
import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';

class PantallaCurso extends StatefulWidget {
  const PantallaCurso({super.key, required this.repo, required this.sesion, required this.cursoId});
  final RepositorioLms repo;
  final SesionControlador sesion;
  final String cursoId;
  @override
  State<PantallaCurso> createState() => _PantallaCursoState();
}

class _PantallaCursoState extends State<PantallaCurso> {
  late Future<DetalleCurso> _detalle = widget.repo.curso(widget.cursoId);
  bool _ocupado = false;

  void _recargar() => setState(() => _detalle = widget.repo.curso(widget.cursoId));

  Future<void> _inscribirme() async {
    if (!widget.sesion.conectado) {
      context.go('/ingresar?volver=${Uri.encodeComponent('/cursos/${widget.cursoId}')}');
      return;
    }
    setState(() => _ocupado = true);
    try {
      await widget.repo.inscribirme(widget.cursoId);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BarraCartec(sesion: widget.sesion),
        bottomNavigationBar: const NavInferior(indice: 1),
        body: ListView(children: [
          Contenido(
            anchoMax: 880,
            child: Cargando<DetalleCurso>(
              future: _detalle,
              reintentar: _recargar,
              builder: (context, d) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (d.curso.categoria != null) EtiquetaCategoria(d.curso.categoria!),
                const SizedBox(height: 8),
                Text(d.curso.titulo, style: Theme.of(context).textTheme.headlineLarge),
                const SizedBox(height: 8),
                Text(d.curso.descripcion, style: const TextStyle(fontSize: 16, height: 1.5)),
                const SizedBox(height: 8),
                Text('${d.modulos.length} módulos · ${d.totalLecciones} lecciones · '
                    '${d.duracionTotalMin} min · Certificado',
                    style: const TextStyle(color: ColoresCartec.dorado, fontWeight: FontWeight.w600)),
                const SizedBox(height: 20),
                if (d.inscrito && d.avance != null) ...[
                  BarraAvance(porcentaje: d.avance!.porcentaje),
                  const SizedBox(height: 20),
                ] else
                  FilledButton.icon(
                    onPressed: _ocupado ? null : _inscribirme,
                    icon: const Icon(Icons.how_to_reg),
                    label: Text(widget.sesion.conectado ? 'Inscribirme gratis' : 'Inicia sesión para inscribirte'),
                  ),
                const SizedBox(height: 20),
                for (final (i, m) in d.modulos.indexed)
                  Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ExpansionTile(
                      initiallyExpanded: i == 0,
                      shape: const Border(),
                      title: Text('Módulo ${i + 1}: ${m.titulo}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      children: [
                        for (final l in m.lecciones)
                          ListTile(
                            leading: Icon(
                              l.completada
                                  ? Icons.check_circle
                                  : switch (l.tipo) {
                                      'video' => Icons.play_circle_outline,
                                      'archivo' => Icons.attach_file,
                                      _ => Icons.article_outlined,
                                    },
                              color: l.completada ? ColoresCartec.exito : ColoresCartec.dorado,
                            ),
                            title: Text(l.titulo),
                            subtitle: l.duracionMin == null ? null : Text('${l.duracionMin} min'),
                            trailing: d.inscrito ? const Icon(Icons.chevron_right) : const Icon(Icons.lock_outline),
                            onTap: d.inscrito
                                ? () => context.go('/lecciones/${l.id}?curso=${widget.cursoId}&titulo=${Uri.encodeComponent(l.titulo)}')
                                : null,
                          ),
                      ],
                    ),
                  ),
                if (d.inscrito)
                  for (final e in d.evaluaciones)
                    Card(
                      color: ColoresCartec.azulMarino,
                      child: ListTile(
                        leading: const Icon(Icons.workspace_premium, color: ColoresCartec.dorado),
                        title: Text(e.titulo, style: const TextStyle(color: ColoresCartec.crema)),
                        subtitle: Text(e.esFinal ? 'Apruébala para obtener tu certificado' : 'Evaluación del módulo',
                            style: const TextStyle(color: ColoresCartec.doradoClaro)),
                        trailing: const Icon(Icons.chevron_right, color: ColoresCartec.crema),
                        onTap: () => context.go('/evaluaciones/${e.id}?curso=${widget.cursoId}'),
                      ),
                    ),
              ]),
            ),
          ),
        ]),
      );
}
