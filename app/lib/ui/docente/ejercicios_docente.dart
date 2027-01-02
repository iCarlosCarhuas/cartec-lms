import 'package:flutter/material.dart';

import '../../app.dart';
import '../../dominio/ejercicios.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import 'practica_docente.dart' show DialogoPedido;

/// Práctica y Refuerzo del curso, para el docente.
///
/// Cada original muestra su enunciado, clave y fuente, y debajo un grupo
/// plegado "Refuerzo (N)" con sus variantes (12a, 12b…). Una variante nace
/// en borrador (escrita a mano o propuesta por la IA) y el alumno la ve
/// solo cuando el docente la publica.
class SeccionEjerciciosDocente extends StatefulWidget {
  const SeccionEjerciciosDocente({super.key, required this.dep, required this.cursoId});
  final Dependencias dep;
  final String cursoId;
  @override
  State<SeccionEjerciciosDocente> createState() => _SeccionEjerciciosDocenteState();
}

class _SeccionEjerciciosDocenteState extends State<SeccionEjerciciosDocente> {
  Key _clave = UniqueKey();
  void _recargar() => setState(() => _clave = UniqueKey());

  Future<void> _hacer(Future<void> Function() accion, String exito) async {
    try {
      await accion();
      if (mounted) avisar(context, exito, exito: true);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _nuevo({Ejercicio? origen}) async {
    final e = await showDialog<EjercicioNuevo>(
      context: context,
      builder: (_) => DialogoEjercicio(origen: origen),
    );
    if (e == null) return;
    await _hacer(
      () => origen == null ? widget.dep.repo.crearEjercicio(widget.cursoId, e) : widget.dep.repo.crearVariante(origen.id, e),
      origen == null ? 'Ejercicio agregado a Práctica.' : 'Variante guardada en borrador.',
    );
  }

  /// Variantes de un ejercicio: queda un pedido en cola que resuelve el
  /// Claude de la academia con el conector (no se llama a una IA aquí).
  Future<void> _generar(Ejercicio origen) async {
    final p = await showDialog<NuevoPedido>(context: context, builder: (_) => DialogoPedido(sobre: 'el ejercicio ${origen.etiqueta}'));
    if (p == null) return;
    try {
      await widget.dep.repo.crearPedidoEjercicios(widget.cursoId, p, ejercicioId: origen.id);
      if (mounted) avisar(context, 'Pedido en cola. Las variantes llegarán en borrador.', exito: true);
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  void _solucionario(List<Ejercicio> todos) => showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Solucionario'),
          content: SizedBox(
            width: 640,
            child: ListView(shrinkWrap: true, children: [
              // Orden: cada original y después sus variantes (12, 12a, 12b).
              for (final e in todos)
                Padding(
                  padding: const EdgeInsets.only(bottom: Espacio.m),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${e.etiqueta}. Clave ${e.clave ?? '?'}${e.publicado ? '' : ' (borrador)'}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    SelectableText(e.solucion ?? ''),
                  ]),
                ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cerrar'))],
        ),
      );

  @override
  Widget build(BuildContext context) => VistaAsincrona<List<Ejercicio>>(
        key: _clave,
        cargar: () => widget.dep.repo.ejercicios(widget.cursoId),
        construir: (context, todos, _) {
          final originales = todos.where((e) => e.esOriginal).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EncabezadoSeccion(
              titulo: 'Ejercicios y refuerzo',
              subtitulo: 'Ejercicios que el alumno responde en el aula, con nota y solución. Llegan de los pedidos o los escribes tú.',
              accion: Wrap(spacing: Espacio.s, children: [
                if (todos.isNotEmpty)
                  OutlinedButton.icon(
                      onPressed: () => _solucionario(todos), icon: const Icon(Icons.menu_book_outlined), label: const Text('Solucionario')),
                TextButton.icon(onPressed: () => _nuevo(), icon: const Icon(Icons.add), label: const Text('Escribir uno')),
              ]),
            ),
            const SizedBox(height: Espacio.l),
            if (originales.isEmpty)
              const EstadoVacio(
                icono: Icons.edit_note_outlined,
                titulo: 'Todavía no hay ejercicios para responder',
                mensaje: 'Pide alternativos desde una hoja de Práctica, o escribe uno si hace falta.',
              ),
            for (final o in originales)
              _TarjetaOriginal(
                original: o,
                variantes: todos.where((v) => v.origenId == o.id).toList(),
                alAgregar: () => _nuevo(origen: o),
                alPublicarOriginal: (p) => _hacer(() => widget.dep.repo.publicarEjercicio(o.id, publicar: p),
                    p ? 'Ejercicio ${o.etiqueta} publicado.' : 'Ejercicio ${o.etiqueta} de vuelta en borrador.'),
                alGenerar: () => _generar(o),
                alPublicar: (v, p) => _hacer(() => widget.dep.repo.publicarEjercicio(v.id, publicar: p),
                    p ? 'Variante ${v.etiqueta} publicada.' : 'Variante ${v.etiqueta} de vuelta en borrador.'),
                alBorrar: (e) => _hacer(() => widget.dep.repo.borrarEjercicio(e.id), 'Se borró el ejercicio ${e.etiqueta}.'),
              ),
          ]);
        },
      );
}

class _TarjetaOriginal extends StatelessWidget {
  const _TarjetaOriginal({
    required this.original,
    required this.variantes,
    required this.alAgregar,
    required this.alPublicarOriginal,
    required this.alGenerar,
    required this.alPublicar,
    required this.alBorrar,
  });
  final Ejercicio original;
  final List<Ejercicio> variantes;
  final VoidCallback alAgregar, alGenerar;
  final void Function(Ejercicio, bool) alPublicar;
  final void Function(bool) alPublicarOriginal;
  final void Function(Ejercicio) alBorrar;

  @override
  Widget build(BuildContext context) {
    final borradores = variantes.where((v) => !v.publicado).length;
    return Card(
      margin: const EdgeInsets.only(bottom: Espacio.m),
      child: Padding(
        padding: const EdgeInsets.all(Espacio.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!original.publicado)
            Padding(
              padding: const EdgeInsets.only(bottom: Espacio.s),
              child: Wrap(spacing: Espacio.s, crossAxisAlignment: WrapCrossAlignment.center, children: [
                const Insignia('Borrador: el alumno aún no lo ve', tono: TonoInsignia.aviso),
                FilledButton(onPressed: () => alPublicarOriginal(true), child: const Text('Aprobar y publicar')),
              ]),
            ),
          _CuerpoEjercicio(e: original),
          if (original.fuente != null)
            Padding(
              padding: const EdgeInsets.only(top: Espacio.xs),
              child: Text('Fuente: ${original.fuente}', style: const TextStyle(color: ColoresCartec.gris, fontSize: 12)),
            ),
          const SizedBox(height: Espacio.s),
          Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
            OutlinedButton.icon(onPressed: alAgregar, icon: const Icon(Icons.add), label: const Text('Agregar variante')),
            OutlinedButton.icon(onPressed: alGenerar, icon: const Icon(Icons.auto_awesome_outlined), label: const Text('Pedir variantes')),
            if (original.publicado)
              TextButton(onPressed: () => alPublicarOriginal(false), child: const Text('Pasar a borrador')),
            TextButton.icon(onPressed: () => alBorrar(original), icon: const Icon(Icons.delete_outline), label: const Text('Borrar')),
          ]),
          if (variantes.isNotEmpty)
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Refuerzo (${variantes.length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: borradores > 0 ? Text('$borradores por revisar') : null,
                children: [
                  for (final v in variantes)
                    Container(
                      margin: const EdgeInsets.only(bottom: Espacio.s),
                      padding: const EdgeInsets.all(Espacio.m),
                      decoration: BoxDecoration(
                        color: v.publicado ? null : ColoresCartec.crema,
                        border: Border.all(color: ColoresCartec.cremaProfunda),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Wrap(spacing: Espacio.s, children: [
                          Insignia(v.publicado ? 'Publicada' : 'Borrador', tono: v.publicado ? TonoInsignia.exito : TonoInsignia.aviso),
                          if (v.generadoPor == 'ia') const Insignia('Propuesta por IA', tono: TonoInsignia.neutro),
                        ]),
                        const SizedBox(height: Espacio.s),
                        _CuerpoEjercicio(e: v),
                        if (v.solucion != null)
                          Padding(
                            padding: const EdgeInsets.only(top: Espacio.xs),
                            child: Text('Solución: ${v.solucion}', style: const TextStyle(color: ColoresCartec.gris)),
                          ),
                        Wrap(spacing: Espacio.s, children: [
                          v.publicado
                              ? TextButton(onPressed: () => alPublicar(v, false), child: const Text('Quitar de Refuerzo'))
                              : FilledButton(onPressed: () => alPublicar(v, true), child: const Text('Aprobar y publicar')),
                          TextButton.icon(onPressed: () => alBorrar(v), icon: const Icon(Icons.delete_outline), label: const Text('Borrar')),
                        ]),
                      ]),
                    ),
                ],
              ),
            ),
        ]),
      ),
    );
  }
}

class _CuerpoEjercicio extends StatelessWidget {
  const _CuerpoEjercicio({required this.e});
  final Ejercicio e;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${e.etiqueta}. ', style: const TextStyle(fontWeight: FontWeight.w800)),
          Expanded(child: Text(e.enunciado)),
          Insignia(e.nivelLegible, tono: TonoInsignia.neutro),
        ]),
        const SizedBox(height: Espacio.xs),
        for (final (l, t) in e.opciones)
          Text('$l) $t',
              style: TextStyle(fontWeight: l == e.clave ? FontWeight.w800 : FontWeight.normal, color: l == e.clave ? ColoresCartec.exito : null)),
      ]);
}

/// Formulario de un ejercicio (original o variante): enunciado, A–E,
/// clave, nivel, solución y, solo en el original, la fuente.
class DialogoEjercicio extends StatefulWidget {
  const DialogoEjercicio({super.key, this.origen});
  final Ejercicio? origen;
  @override
  State<DialogoEjercicio> createState() => _DialogoEjercicioState();
}

class _DialogoEjercicioState extends State<DialogoEjercicio> {
  final _form = GlobalKey<FormState>();
  final _enunciado = TextEditingController();
  final _opciones = List.generate(5, (_) => TextEditingController());
  final _solucion = TextEditingController();
  final _fuente = TextEditingController();
  String _clave = 'A';
  late String _nivel = widget.origen?.nivel ?? 'basico';

  @override
  void dispose() {
    for (final c in [_enunciado, ..._opciones, _solucion, _fuente]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _requerido(String? v) => (v == null || v.trim().isEmpty) ? 'Completa este campo' : null;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.origen == null ? 'Nuevo ejercicio' : 'Variante del ejercicio ${widget.origen!.numero}'),
        content: SizedBox(
          width: 560,
          child: Form(
            key: _form,
            child: ListView(shrinkWrap: true, children: [
              TextFormField(controller: _enunciado, maxLines: 4, decoration: const InputDecoration(labelText: 'Enunciado'), validator: _requerido),
              const SizedBox(height: Espacio.m),
              for (final (i, c) in _opciones.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: Espacio.s),
                  child: TextFormField(
                      controller: c, decoration: InputDecoration(labelText: 'Alternativa ${'ABCDE'[i]}'), validator: _requerido),
                ),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _clave,
                    decoration: const InputDecoration(labelText: 'Clave'),
                    items: [for (final l in 'ABCDE'.split('')) DropdownMenuItem(value: l, child: Text(l))],
                    onChanged: (v) => setState(() => _clave = v ?? 'A'),
                  ),
                ),
                const SizedBox(width: Espacio.m),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _nivel,
                    decoration: const InputDecoration(labelText: 'Nivel'),
                    items: const [
                      DropdownMenuItem(value: 'basico', child: Text('Básico')),
                      DropdownMenuItem(value: 'intermedio', child: Text('Intermedio')),
                      DropdownMenuItem(value: 'avanzado', child: Text('Avanzado')),
                    ],
                    onChanged: (v) => setState(() => _nivel = v ?? 'basico'),
                  ),
                ),
              ]),
              const SizedBox(height: Espacio.m),
              TextFormField(
                  controller: _solucion, maxLines: 4, decoration: const InputDecoration(labelText: 'Solución paso a paso'), validator: _requerido),
              if (widget.origen == null) ...[
                const SizedBox(height: Espacio.m),
                TextFormField(
                    controller: _fuente, decoration: const InputDecoration(labelText: 'Fuente (opcional)', hintText: 'Práctica CEPRE, semana 3')),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                EjercicioNuevo(
                  enunciado: _enunciado.text,
                  nivel: _nivel,
                  opciones: [for (final c in _opciones) c.text],
                  clave: _clave,
                  solucion: _solucion.text,
                  fuente: widget.origen == null ? _fuente.text : null,
                ),
              );
            },
            child: Text(widget.origen == null ? 'Agregar' : 'Guardar en borrador'),
          ),
        ],
      );
}
