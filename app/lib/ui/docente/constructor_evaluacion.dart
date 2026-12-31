import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Constructor de evaluaciones de opción múltiple.
/// Las reglas (2 a 8 opciones, al menos una correcta) se revisan aquí
/// para ayudar, en el backend para validar y en la base para proteger.
/// Todo se guarda en UNA transacción: o entra la evaluación completa, o nada.
class PantallaConstructorEvaluacion extends StatefulWidget {
  const PantallaConstructorEvaluacion({super.key, required this.dep, required this.cursoId, this.moduloId});
  final Dependencias dep;
  final String cursoId;
  final String? moduloId;
  @override
  State<PantallaConstructorEvaluacion> createState() => _PantallaConstructorEvaluacionState();
}

class _PantallaConstructorEvaluacionState extends State<PantallaConstructorEvaluacion> {
  final _titulo = TextEditingController();
  final List<PreguntaNueva> _preguntas = [PreguntaNueva()];
  late String? _moduloId = widget.moduloId;
  double _nota = 60;
  int _intentos = 3;
  bool _guardando = false;
  String? _problema;

  @override
  void dispose() {
    _titulo.dispose();
    super.dispose();
  }

  String? _validar() {
    if (_titulo.text.trim().length < 3) return 'Escribe el título de la evaluación.';
    for (final (i, p) in _preguntas.indexed) {
      final x = p.problema(i + 1);
      if (x != null) return x;
    }
    return null;
  }

  Future<void> _guardar() async {
    final problema = _validar();
    setState(() => _problema = problema);
    if (problema != null) return;
    setState(() => _guardando = true);
    try {
      await widget.dep.repo.crearEvaluacion(
        widget.cursoId,
        titulo: _titulo.text,
        moduloId: _moduloId,
        notaAprobacion: _nota,
        maxIntentos: _intentos,
        preguntas: _preguntas,
      );
      if (!mounted) return;
      avisar(context, 'Evaluación creada con ${_preguntas.length} preguntas.', exito: true);
      context.go('/ensenar/cursos/${widget.cursoId}');
    } catch (e) {
      if (mounted) {
        setState(() => _guardando = false);
        avisar(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<DetalleCurso>(
        cargar: () => widget.dep.repo.curso(widget.cursoId),
        construir: (context, d, _) {
          final hayFinal = d.evaluaciones.any((e) => e.esFinal);
          final total = _preguntas.fold<double>(0, (s, p) => s + p.puntaje);
          return ListView(children: [
            Contenido(
              anchoMax: 860,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => context.go('/ensenar/cursos/${widget.cursoId}'),
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: Text(d.curso.titulo, overflow: TextOverflow.ellipsis),
                  ),
                ),
                const SizedBox(height: Espacio.s),
                const EncabezadoSeccion(nivel: 1, titulo: 'Nueva evaluación'),
                const SizedBox(height: Espacio.xl),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Espacio.xl),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextField(
                        controller: _titulo,
                        maxLength: 160,
                        decoration: const InputDecoration(labelText: 'Título', hintText: 'Ej.: Examen final de cinemática'),
                      ),
                      const SizedBox(height: Espacio.m),
                      DropdownButtonFormField<String?>(
                        initialValue: _moduloId,
                        decoration: const InputDecoration(labelText: '¿A qué corresponde?'),
                        items: [
                          DropdownMenuItem(
                            value: null,
                            enabled: !hayFinal,
                            child: Text(hayFinal ? 'Final del curso (ya existe)' : 'Final del curso: entrega certificado'),
                          ),
                          for (final m in d.modulos) DropdownMenuItem(value: m.id, child: Text('Módulo: ${m.titulo}')),
                        ],
                        onChanged: (v) => setState(() => _moduloId = v),
                      ),
                      const SizedBox(height: Espacio.xl),
                      Text('Nota para aprobar: ${_nota.toStringAsFixed(0)} de 100',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Slider(
                        value: _nota,
                        min: 0,
                        max: 100,
                        divisions: 20,
                        label: _nota.toStringAsFixed(0),
                        semanticFormatterCallback: (v) => 'Nota para aprobar ${v.toStringAsFixed(0)}',
                        onChanged: (v) => setState(() => _nota = v),
                      ),
                      const SizedBox(height: Espacio.s),
                      Row(children: [
                        const Expanded(child: Text('Intentos permitidos', style: TextStyle(fontWeight: FontWeight.w700))),
                        IconButton.outlined(
                          tooltip: 'Menos intentos',
                          onPressed: _intentos > 1 ? () => setState(() => _intentos--) : null,
                          icon: const Icon(Icons.remove),
                        ),
                        SizedBox(
                          width: 48,
                          child: Text('$_intentos',
                              textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                        ),
                        IconButton.outlined(
                          tooltip: 'Más intentos',
                          onPressed: _intentos < 20 ? () => setState(() => _intentos++) : null,
                          icon: const Icon(Icons.add),
                        ),
                      ]),
                    ]),
                  ),
                ),
                const SizedBox(height: Espacio.xl),
                EncabezadoSeccion(
                  titulo: 'Preguntas (${_preguntas.length})',
                  subtitulo: 'Puntaje total: ${total.toStringAsFixed(total % 1 == 0 ? 0 : 1)}. '
                      'La nota se calcula sobre 100; cada pregunta vale su puntaje.',
                ),
                const SizedBox(height: Espacio.l),
                for (final (i, p) in _preguntas.indexed) ...[
                  _EditorPregunta(
                    key: ObjectKey(p),
                    numero: i + 1,
                    pregunta: p,
                    alCambiar: () => setState(() {}),
                    alEliminar: _preguntas.length == 1 ? null : () => setState(() => _preguntas.removeAt(i)),
                  ),
                  const SizedBox(height: Espacio.l),
                ],
                OutlinedButton.icon(
                  onPressed: _preguntas.length >= 100 ? null : () => setState(() => _preguntas.add(PreguntaNueva())),
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar pregunta'),
                ),
                if (_problema != null) ...[
                  const SizedBox(height: Espacio.l),
                  Semantics(
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.all(Espacio.m),
                      decoration: BoxDecoration(color: ColoresCartec.errorFondo, borderRadius: BorderRadius.circular(10)),
                      child: Text(_problema!, style: const TextStyle(color: ColoresCartec.error)),
                    ),
                  ),
                ],
                const SizedBox(height: Espacio.xl),
                FilledButton.icon(
                  onPressed: _guardando ? null : _guardar,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(_guardando ? 'Guardando...' : 'Guardar evaluación'),
                ),
                const SizedBox(height: Espacio.xxl),
              ]),
            ),
          ]);
        },
      );
}

class _EditorPregunta extends StatelessWidget {
  const _EditorPregunta({super.key, required this.numero, required this.pregunta, required this.alCambiar, this.alEliminar});
  final int numero;
  final PreguntaNueva pregunta;
  final VoidCallback alCambiar;
  final VoidCallback? alEliminar;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: ColoresCartec.azulMarino,
                child: Text('$numero', style: const TextStyle(color: ColoresCartec.crema, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: Espacio.m),
              const Expanded(child: Text('Pregunta', style: TextStyle(fontWeight: FontWeight.w800))),
              SizedBox(
                width: 110,
                child: TextFormField(
                  initialValue: pregunta.puntaje.toStringAsFixed(0),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Puntos', isDense: true),
                  onChanged: (v) {
                    pregunta.puntaje = double.tryParse(v.replaceAll(',', '.')) ?? 0;
                    alCambiar();
                  },
                ),
              ),
              if (alEliminar != null)
                IconButton(tooltip: 'Eliminar pregunta $numero', onPressed: alEliminar, icon: const Icon(Icons.delete_outline)),
            ]),
            const SizedBox(height: Espacio.l),
            TextFormField(
              initialValue: pregunta.enunciado,
              minLines: 2,
              maxLines: 5,
              maxLength: 4000,
              decoration: const InputDecoration(labelText: 'Enunciado', alignLabelWithHint: true),
              onChanged: (v) => pregunta.enunciado = v,
            ),
            const SizedBox(height: Espacio.s),
            const Text('Opciones: marca la casilla de las correctas (puede haber más de una).',
                style: TextStyle(color: ColoresCartec.gris, fontSize: 13)),
            const SizedBox(height: Espacio.s),
            for (final (j, o) in pregunta.opciones.indexed)
              Padding(
                key: ObjectKey(o),
                padding: const EdgeInsets.only(bottom: Espacio.s),
                child: Row(children: [
                  Checkbox(
                    value: o.correcta,
                    semanticLabel: 'Opción ${j + 1} es correcta',
                    onChanged: (v) {
                      o.correcta = v ?? false;
                      alCambiar();
                    },
                  ),
                  Expanded(
                    child: TextFormField(
                      initialValue: o.texto,
                      maxLength: 1000,
                      decoration: InputDecoration(
                        hintText: 'Opción ${String.fromCharCode(65 + j)}',
                        counterText: '',
                        isDense: true,
                        filled: true,
                        fillColor: o.correcta ? ColoresCartec.exitoFondo : ColoresCartec.blanco,
                      ),
                      onChanged: (v) => o.texto = v,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Quitar opción ${j + 1}',
                    onPressed: pregunta.opciones.length <= 2
                        ? null
                        : () {
                            pregunta.opciones.removeAt(j);
                            alCambiar();
                          },
                    icon: const Icon(Icons.close),
                  ),
                ]),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: pregunta.opciones.length >= 8
                    ? null
                    : () {
                        pregunta.opciones.add(OpcionNueva());
                        alCambiar();
                      },
                icon: const Icon(Icons.add),
                label: const Text('Agregar opción'),
              ),
            ),
          ]),
        ),
      );
}
