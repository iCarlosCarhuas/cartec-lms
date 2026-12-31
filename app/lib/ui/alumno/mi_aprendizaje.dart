import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Mi aprendizaje: "¿qué hago ahora?" respondido en un vistazo.
/// Primero lo que está en curso (con la siguiente lección a un clic),
/// después lo terminado.
class PantallaMiAprendizaje extends StatelessWidget {
  const PantallaMiAprendizaje({super.key, required this.dep});
  final Dependencias dep;

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<MiCurso>>(
        cargar: dep.repo.miAprendizaje,
        esVacio: (l) => l.isEmpty,
        vacio: EstadoVacio(
          icono: Icons.school_outlined,
          titulo: 'Aún no te inscribes en ningún curso',
          mensaje: 'Explora el catálogo y elige por dónde empezar.',
          accion: FilledButton(onPressed: () => context.go('/cursos'), child: const Text('Ver cursos')),
        ),
        construir: (context, cursos, recargar) {
          final enCurso = cursos.where((c) => c.avance.porcentaje < 100).toList();
          final terminados = cursos.where((c) => c.avance.porcentaje >= 100).toList();
          final ctx = dep.perfil.contexto;
          return RefreshIndicator(
            onRefresh: recargar,
            child: ListView(children: [
              Contenido(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  EncabezadoSeccion(
                    nivel: 1,
                    titulo: ctx == null ? 'Mi aprendizaje' : '${ctx.saludo}.',
                    subtitulo: enCurso.isEmpty
                        ? 'Terminaste todos tus cursos. ¡Excelente trabajo!'
                        : 'Tienes ${enCurso.length} ${enCurso.length == 1 ? 'curso' : 'cursos'} en marcha.',
                  ),
                  const SizedBox(height: Espacio.xl),
                  GrillaCifras(hijos: [
                    TarjetaCifra(icono: Icons.play_lesson, valor: '${enCurso.length}', etiqueta: 'en curso', oscura: true),
                    TarjetaCifra(icono: Icons.emoji_events_outlined, valor: '${terminados.length}', etiqueta: 'terminados'),
                    TarjetaCifra(
                        icono: Icons.check_circle_outline,
                        valor: '${cursos.fold<int>(0, (s, c) => s + c.avance.completadas)}',
                        etiqueta: 'lecciones completadas'),
                  ]),
                  if (enCurso.isNotEmpty) ...[
                    const SizedBox(height: Espacio.xxl),
                    const EncabezadoSeccion(titulo: 'Continúa'),
                    const SizedBox(height: Espacio.l),
                    GrillaTarjetas(anchoMin: 340, hijos: [for (final c in enCurso) _TarjetaProgreso(c: c)]),
                  ],
                  if (terminados.isNotEmpty) ...[
                    const SizedBox(height: Espacio.xxl),
                    const EncabezadoSeccion(titulo: 'Terminados'),
                    const SizedBox(height: Espacio.l),
                    GrillaTarjetas(anchoMin: 340, hijos: [for (final c in terminados) _TarjetaProgreso(c: c)]),
                  ],
                ]),
              ),
            ]),
          );
        },
      );
}

class _TarjetaProgreso extends StatelessWidget {
  const _TarjetaProgreso({required this.c});
  final MiCurso c;
  @override
  Widget build(BuildContext context) {
    final terminado = c.avance.porcentaje >= 100;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Espacio.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.titulo, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: Espacio.m),
          BarraAvance(porcentaje: c.avance.porcentaje),
          const SizedBox(height: Espacio.s),
          Text('${c.avance.completadas} de ${c.avance.total} lecciones', style: const TextStyle(color: ColoresCartec.gris)),
          const SizedBox(height: Espacio.l),
          if (!terminado && c.siguienteId != null)
            FilledButton.icon(
              onPressed: () => context.go('/lecciones/${c.siguienteId}?curso=${c.cursoId}'),
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text('Seguir: ${c.siguienteTitulo ?? 'siguiente lección'}', overflow: TextOverflow.ellipsis),
            )
          else
            OutlinedButton.icon(
              onPressed: () => context.go('/cursos/${c.cursoId}'),
              icon: Icon(terminado ? Icons.workspace_premium_outlined : Icons.menu_book_outlined),
              label: Text(terminado ? 'Ver evaluaciones y certificado' : 'Abrir el curso'),
            ),
        ]),
      ),
    );
  }
}
