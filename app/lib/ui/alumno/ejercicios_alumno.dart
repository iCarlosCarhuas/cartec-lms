import 'package:flutter/material.dart';

import '../../app.dart';
import '../../dominio/ejercicios.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Práctica y Refuerzo para el alumno. Los originales van en "Práctica"
/// y las variantes publicadas en "Refuerzo", ligadas solo por el número
/// (las del 12 son 12a, 12b). Al responder recibe si acertó y la solución.
class SeccionPracticaAlumno extends StatelessWidget {
  const SeccionPracticaAlumno({super.key, required this.dep, required this.cursoId});
  final Dependencias dep;
  final String cursoId;

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<Ejercicio>>(
        cargar: () => dep.repo.ejercicios(cursoId),
        esVacio: (l) => l.isEmpty,
        vacio: const SizedBox.shrink(),
        esqueleto: const SizedBox.shrink(),
        construir: (context, todos, _) {
          final practica = todos.where((e) => e.esOriginal).toList();
          final refuerzo = todos.where((e) => !e.esOriginal).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: Espacio.xl),
            if (practica.isNotEmpty) ...[
              const EncabezadoSeccion(titulo: 'Ejercicios para responder', subtitulo: 'Marca tu respuesta y mira la solución.'),
              const SizedBox(height: Espacio.m),
              for (final e in practica) _EjercicioAlumno(dep: dep, e: e),
            ],
            if (refuerzo.isNotEmpty) ...[
              const SizedBox(height: Espacio.l),
              const EncabezadoSeccion(titulo: 'Refuerzo', subtitulo: 'Más ejercicios para afianzar lo que practicaste.'),
              const SizedBox(height: Espacio.m),
              for (final e in refuerzo) _EjercicioAlumno(dep: dep, e: e),
            ],
          ]);
        },
      );
}

class _EjercicioAlumno extends StatefulWidget {
  const _EjercicioAlumno({required this.dep, required this.e});
  final Dependencias dep;
  final Ejercicio e;
  @override
  State<_EjercicioAlumno> createState() => _EjercicioAlumnoState();
}

class _EjercicioAlumnoState extends State<_EjercicioAlumno> {
  String? _elegida;
  RevisionEjercicio? _revision;
  bool _enviando = false;

  Future<void> _revisar() async {
    setState(() => _enviando = true);
    try {
      final r = await widget.dep.repo.revisarEjercicio(widget.e.id, _elegida!);
      setState(() => _revision = r);
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final r = _revision;
    return Card(
      margin: const EdgeInsets.only(bottom: Espacio.m),
      child: Padding(
        padding: const EdgeInsets.all(Espacio.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '${e.etiqueta}. ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: e.enunciado),
          ])),
          const SizedBox(height: Espacio.s),
          RadioGroup<String>(
            groupValue: _elegida,
            onChanged: (v) => r == null ? setState(() => _elegida = v) : null,
            child: Column(children: [
              for (final (l, t) in e.opciones)
                RadioListTile<String>(
                  value: l,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('$l) $t',
                      style: TextStyle(
                        fontWeight: r != null && l == r.clave ? FontWeight.w800 : FontWeight.normal,
                        color: r != null && l == r.clave ? ColoresCartec.exito : null,
                      )),
                ),
            ]),
          ),
          if (r == null)
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(onPressed: _elegida == null || _enviando ? null : _revisar, child: const Text('Revisar')),
            )
          else ...[
            Insignia(r.correcta ? '¡Correcto!' : 'La respuesta es la ${r.clave}',
                tono: r.correcta ? TonoInsignia.exito : TonoInsignia.aviso),
            const SizedBox(height: Espacio.s),
            Text('Solución', style: Theme.of(context).textTheme.titleSmall),
            Text(r.solucion),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => setState(() {
                    _revision = null;
                    _elegida = null;
                  }), child: const Text('Intentar de nuevo')),
            ),
          ],
        ]),
      ),
    );
  }
}
