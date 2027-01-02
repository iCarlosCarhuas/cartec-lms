import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/piezas.dart';

/// Tarjeta de curso: franja de color por área, título, resumen y acción.
/// Toda la tarjeta es un botón (más fácil de tocar en el celular) y el
/// lector de pantalla la anuncia como un solo elemento.
class TarjetaCurso extends StatelessWidget {
  const TarjetaCurso({super.key, required this.curso});
  final Curso curso;

  @override
  Widget build(BuildContext context) {
    final (icono, color) = iconoArea(curso.categoria);
    return Semantics(
      button: true,
      label: 'Curso ${curso.titulo}${curso.categoria == null ? '' : ', de ${curso.categoria}'}'
          '${curso.dictadoPor == null ? '' : ', dictado por ${curso.dictadoPor}'}',
      child: Card(
        child: InkWell(
          onTap: () => context.go('/cursos/${curso.id}'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: 96,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [color, Color.lerp(color, ColoresCartec.azulProfundo, 0.55)!],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              padding: const EdgeInsets.all(Espacio.l),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icono, size: 36, color: ColoresCartec.doradoClaro),
                const Spacer(),
                if (curso.categoria != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: ColoresCartec.crema.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(curso.categoria!.toUpperCase(),
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: ColoresCartec.azulMarino)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(Espacio.l),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(curso.titulo,
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                if (curso.dictadoPor != null) ...[
                  const SizedBox(height: Espacio.xs),
                  Row(children: [
                    const Icon(Icons.person_outline, size: 16, color: ColoresCartec.doradoTexto),
                    const SizedBox(width: Espacio.xs),
                    Expanded(
                      child: Text(curso.dictadoPor!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600, color: ColoresCartec.azulMarino, fontSize: 13)),
                    ),
                  ]),
                ],
                const SizedBox(height: Espacio.s),
                Text(
                  curso.descripcion.isEmpty ? 'Curso de Academia CARTEC.' : curso.descripcion,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: ColoresCartec.gris, height: 1.45),
                ),
                const SizedBox(height: Espacio.l),
                const Row(children: [
                  Text('Ver curso', style: TextStyle(fontWeight: FontWeight.w800, color: ColoresCartec.azulMarino)),
                  SizedBox(width: Espacio.xs),
                  Icon(Icons.arrow_forward, size: 18, color: ColoresCartec.doradoTexto),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
