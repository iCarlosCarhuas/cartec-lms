import 'package:flutter/material.dart';

import '../../app.dart';
import '../../dominio/ejercicios.dart';
import '../../dominio/materiales.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import 'materiales_docente.dart';

/// Práctica del curso, para el docente: se sube la hoja tal cual (PDF,
/// Word o imagen) y los alumnos la ven en el mismo visor protegido que los
/// materiales. Desde cada hoja se piden ejercicios alternativos: el pedido
/// queda en cola y lo resuelve el Claude de la academia con el conector
/// del LMS (aquí no se llama a ninguna IA). Lo que sale llega a
/// "Ejercicios y refuerzo" en borrador, para revisarlo antes de publicar.
class SeccionPracticaDocente extends StatefulWidget {
  const SeccionPracticaDocente({super.key, required this.dep, required this.cursoId, required this.modulos});
  final Dependencias dep;
  final String cursoId;
  final List<Modulo> modulos;
  @override
  State<SeccionPracticaDocente> createState() => _SeccionPracticaDocenteState();
}

class _SeccionPracticaDocenteState extends State<SeccionPracticaDocente> {
  Key _clave = UniqueKey();
  void _recargar() => setState(() => _clave = UniqueKey());

  Future<void> _subir() async {
    final n = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DialogoSubida(dep: widget.dep, cursoId: widget.cursoId, modulos: widget.modulos, practica: true),
    );
    if (n != null && n > 0) {
      if (mounted) avisar(context, n == 1 ? 'Práctica subida.' : 'Se subieron $n prácticas.', exito: true);
      _recargar();
    }
  }

  Future<void> _pedir(MaterialCurso m) async {
    final p = await showDialog<NuevoPedido>(context: context, builder: (_) => DialogoPedido(sobre: '"${m.titulo}"'));
    if (p == null) return;
    try {
      await widget.dep.repo.crearPedidoEjercicios(widget.cursoId, p, materialId: m.id);
      if (mounted) {
        avisar(context, 'Pedido en cola. Los ejercicios llegarán en borrador para que los revises.', exito: true);
      }
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _eliminar(MaterialCurso m) async {
    if (!await confirmar(context, titulo: 'Eliminar "${m.titulo}"', mensaje: 'Los alumnos dejarán de verla.')) return;
    try {
      await widget.dep.repo.eliminarMaterial(m.id);
      if (mounted) avisar(context, 'Práctica eliminada.', exito: true);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _cancelar(PedidoEjercicios p) async {
    try {
      await widget.dep.repo.cancelarPedidoEjercicios(p.id);
      if (mounted) avisar(context, 'Pedido cancelado. Lo que ya se hizo se queda en borrador.', exito: true);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        EncabezadoSeccion(
          titulo: 'Práctica',
          subtitulo: 'Hojas de práctica del curso o de un módulo, tal cual (PDF, Word o imagen). La de una clase súbela dentro de su lección.',
          accion: FilledButton.icon(onPressed: _subir, icon: const Icon(Icons.upload_file), label: const Text('Subir práctica')),
        ),
        const SizedBox(height: Espacio.l),
        VistaAsincrona<(List<MaterialCurso>, List<PedidoEjercicios>)>(
          key: _clave,
          cargar: () async {
            final r = await Future.wait([widget.dep.repo.materiales(widget.cursoId), widget.dep.repo.pedidosEjercicios(widget.cursoId)]);
            return (
              (r[0] as List<MaterialCurso>).where((m) => m.esPractica && m.leccionId == null).toList(),
              r[1] as List<PedidoEjercicios>,
            );
          },
          construir: (context, datos, _) {
            final (hojas, pedidos) = datos;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (hojas.isEmpty)
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.assignment_outlined),
                    title: Text('Todavía no hay prácticas'),
                    subtitle: Text('Sube la hoja como la tienes. Después puedes pedir ejercicios alternativos de ella.'),
                  ),
                )
              else
                Card(
                  child: Column(children: [
                    for (final m in hojas)
                      ListTile(
                        leading: Icon(iconoMaterial(m.categoria), color: ColoresCartec.doradoTexto),
                        title: Text(m.titulo),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text([m.nombreArchivo, formatoTamano(m.tamanoBytes), ubicacionMaterial(m, widget.modulos)].join(' · ')),
                          const SizedBox(height: Espacio.xs),
                          if (!m.listo)
                            Insignia(m.estado == 'error' ? 'Con error' : 'Subiendo',
                                tono: m.estado == 'error' ? TonoInsignia.error : TonoInsignia.aviso)
                          else
                            OutlinedButton.icon(
                              onPressed: () => _pedir(m),
                              icon: const Icon(Icons.auto_awesome_outlined),
                              label: const Text('Crear alternativos'),
                            ),
                        ]),
                        trailing: IconButton(
                            tooltip: 'Eliminar ${m.titulo}', onPressed: () => _eliminar(m), icon: const Icon(Icons.delete_outline)),
                      ),
                  ]),
                ),
              if (pedidos.isNotEmpty) ...[
                const SizedBox(height: Espacio.l),
                const Text('Pedidos de ejercicios alternativos', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: Espacio.xs),
                const Text('Los resuelve tu Claude con el conector del LMS. Cada ejercicio se guarda apenas sale, en borrador.',
                    style: TextStyle(color: ColoresCartec.gris, fontSize: 12)),
                const SizedBox(height: Espacio.s),
                Card(
                  child: Column(children: [
                    for (final p in pedidos)
                      ListTile(
                        leading: Icon(p.abierto ? Icons.hourglass_top : Icons.check_circle_outline,
                            color: p.abierto ? ColoresCartec.doradoTexto : ColoresCartec.exito),
                        title: Text('${p.material ?? 'Ejercicio ${p.ejercicio ?? ''}'} · ${p.cantidad} ejercicios · ${p.grado}'),
                        subtitle: Wrap(spacing: Espacio.s, runSpacing: Espacio.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          Text([
                            'Básico ${p.pctBasico} %, intermedio ${p.pctIntermedio} %, avanzado ${p.pctAvanzado} %',
                            if (p.resultado != null && p.resultado!.isNotEmpty) p.resultado!,
                          ].join('\n')),
                          Insignia(p.estadoLegible,
                              tono: switch (p.estado) {
                                'listo' => TonoInsignia.exito,
                                'fallido' => TonoInsignia.aviso,
                                'cancelado' => TonoInsignia.neutro,
                                _ => TonoInsignia.aviso,
                              }),
                          if (p.abierto)
                            TextButton(onPressed: () => _cancelar(p), child: const Text('Cancelar')),
                        ]),
                      ),
                  ]),
                ),
              ],
            ]);
          },
        ),
      ]);
}

/// Las preguntas del método antes de crear ejercicios: grado, cuántos,
/// reparto de dificultad, figuras y de dónde sacar referencias.
class DialogoPedido extends StatefulWidget {
  const DialogoPedido({super.key, required this.sobre});

  /// De qué se piden: "la hoja X" o "el ejercicio 12".
  final String sobre;
  @override
  State<DialogoPedido> createState() => _DialogoPedidoState();
}

class _DialogoPedidoState extends State<DialogoPedido> {
  final _grado = TextEditingController(text: '5to de secundaria');
  final _notas = TextEditingController();
  int _cantidad = 10;
  int _basico = 40, _intermedio = 40;
  bool _figuras = false;
  String _fuentes = 'documento';

  int get _avanzado => 100 - _basico - _intermedio;

  @override
  void dispose() {
    _grado.dispose();
    _notas.dispose();
    super.dispose();
  }

  Widget _porcentaje(String etiqueta, int valor, void Function(int) cambiar, int maximo) => Row(children: [
        SizedBox(width: 96, child: Text(etiqueta)),
        Expanded(
          child: Slider(
            value: valor.toDouble(),
            max: 100,
            divisions: 20,
            label: '$valor %',
            onChanged: (v) => setState(() => cambiar(v.round().clamp(0, maximo))),
          ),
        ),
        SizedBox(width: 48, child: Text('$valor %', textAlign: TextAlign.end)),
      ]);

  @override
  Widget build(BuildContext context) {
    final valido = _grado.text.trim().isNotEmpty && _avanzado >= 0;
    return AlertDialog(
      title: const Text('Crear ejercicios alternativos'),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Se detectan los ejercicios de ${widget.sobre}, se clasifican por dificultad y se crean otros con el mismo '
                'razonamiento y datos nuevos. Todo llega en borrador para que lo revises.'),
            const SizedBox(height: Espacio.m),
            TextField(
              controller: _grado,
              decoration: const InputDecoration(labelText: 'Grado o nivel del grupo'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Espacio.m),
            DropdownButtonFormField<int>(
              initialValue: _cantidad,
              decoration: const InputDecoration(labelText: 'Cuántos ejercicios nuevos en total'),
              items: [for (final n in const [3, 5, 10, 15, 20, 30]) DropdownMenuItem(value: n, child: Text('$n'))],
              onChanged: (v) => setState(() => _cantidad = v ?? 10),
            ),
            const SizedBox(height: Espacio.m),
            const Text('Dificultad', style: TextStyle(fontWeight: FontWeight.w700)),
            _porcentaje('Básico', _basico, (v) => _basico = v, 100 - _intermedio),
            _porcentaje('Intermedio', _intermedio, (v) => _intermedio = v, 100 - _basico),
            Padding(
              padding: const EdgeInsets.only(left: 96),
              child: Text('Avanzado: $_avanzado %', style: const TextStyle(color: ColoresCartec.gris)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _figuras,
              onChanged: (v) => setState(() => _figuras = v),
              title: const Text('Con figura o gráfica cuando el ejercicio lo pida'),
            ),
            DropdownButtonFormField<String>(
              initialValue: _fuentes,
              decoration: const InputDecoration(labelText: 'Referencias'),
              items: const [
                DropdownMenuItem(value: 'documento', child: Text('Solo este documento')),
                DropdownMenuItem(value: 'buscar_mas', child: Text('Este documento y buscar más si no alcanza')),
              ],
              onChanged: (v) => setState(() => _fuentes = v ?? 'documento'),
            ),
            const SizedBox(height: Espacio.m),
            TextField(
              controller: _notas,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Notas (opcional)', hintText: 'Por ejemplo: g = 10 m/s², evitar radicales'),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: valido
              ? () => Navigator.pop(
                    context,
                    NuevoPedido(
                      grado: _grado.text,
                      cantidad: _cantidad,
                      pctBasico: _basico,
                      pctIntermedio: _intermedio,
                      pctAvanzado: _avanzado,
                      conFiguras: _figuras,
                      fuentes: _fuentes,
                      notas: _notas.text,
                    ),
                  )
              : null,
          child: const Text('Pedir'),
        ),
      ],
    );
  }
}
