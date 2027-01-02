import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import '../comunes/texto_leccion.dart';
import '../publico/curso.dart' show duracion, iconoLeccion;
import 'ejercicios_docente.dart';
import 'practica_docente.dart';
import 'materiales_docente.dart';

/// Editor de un curso: módulos, lecciones, evaluaciones y publicación.
/// Cada cambio se guarda al instante (no hay botón "Guardar todo" que
/// se pueda olvidar) y la lista se recarga desde la base.
class PantallaEditorCurso extends StatefulWidget {
  const PantallaEditorCurso({super.key, required this.dep, required this.cursoId});
  final Dependencias dep;
  final String cursoId;
  @override
  State<PantallaEditorCurso> createState() => _PantallaEditorCursoState();
}

class _PantallaEditorCursoState extends State<PantallaEditorCurso> {
  Key _clave = UniqueKey();
  final _nuevoModulo = TextEditingController();
  bool _ocupado = false;

  void _recargar() => setState(() => _clave = UniqueKey());

  @override
  void dispose() {
    _nuevoModulo.dispose();
    super.dispose();
  }

  Future<void> _hacer(Future<void> Function() accion, String exito) async {
    setState(() => _ocupado = true);
    try {
      await accion();
      if (!mounted) return;
      avisar(context, exito, exito: true);
      _recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _agregarModulo() async {
    final titulo = _nuevoModulo.text.trim();
    if (titulo.length < 2) {
      avisar(context, 'Escribe el nombre del módulo.');
      return;
    }
    await _hacer(() async {
      await widget.dep.repo.crearModulo(widget.cursoId, titulo);
      _nuevoModulo.clear();
    }, 'Módulo agregado.');
  }

  Future<void> _publicar(DetalleCurso d) async {
    final ok = await confirmar(
      context,
      titulo: 'Publicar "${d.curso.titulo}"',
      mensaje: 'Los alumnos podrán verlo e inscribirse. Podrás seguir agregando lecciones después.',
      accion: 'Publicar',
      peligro: false,
    );
    if (ok) await _hacer(() => widget.dep.repo.publicarCurso(widget.cursoId), '¡Curso publicado!');
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<DetalleCurso>(
        key: _clave,
        cargar: () => widget.dep.repo.curso(widget.cursoId),
        construir: (context, d, _) {
          final tieneFinal = d.evaluaciones.any((e) => e.esFinal);
          return ListView(children: [
            Contenido(
              anchoMax: 980,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextButton.icon(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => context.go('/ensenar'),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('Mis cursos'),
                ),
                const SizedBox(height: Espacio.s),
                EncabezadoSeccion(
                  nivel: 1,
                  titulo: d.curso.titulo,
                  subtitulo: '${d.modulos.length} módulos · ${d.totalLecciones} lecciones'
                      '${d.duracionTotalMin > 0 ? ' · ${duracion(d.duracionTotalMin)}' : ''}',
                  accion: Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
                    insigniaEstadoCurso(d.curso.estado),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/cursos/${widget.cursoId}'),
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Ver como alumno'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.go('/ensenar/cursos/${widget.cursoId}/notas'),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('Notas'),
                    ),
                  ]),
                ),
                const SizedBox(height: Espacio.xl),
                if (d.curso.estado != 'publicado') _ListaParaPublicar(d: d, tieneFinal: tieneFinal, ocupado: _ocupado, onPublicar: () => _publicar(d)),
                const SizedBox(height: Espacio.xl),
                const EncabezadoSeccion(titulo: 'Módulos y lecciones'),
                const SizedBox(height: Espacio.l),
                for (final (i, m) in d.modulos.indexed) ...[
                  _TarjetaModulo(
                    numero: i + 1,
                    modulo: m,
                    ocupado: _ocupado,
                    alAgregarLeccion: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (_) => DialogoLeccion(dep: widget.dep, moduloId: m.id),
                      );
                      if (ok == true) {
                        if (context.mounted) avisar(context, 'Lección agregada.', exito: true);
                        _recargar();
                      }
                    },
                    alEliminarLeccion: (l) async {
                      if (await confirmar(context,
                          titulo: 'Eliminar "${l.titulo}"',
                          mensaje: 'Se borra la lección y el avance de los alumnos en ella. No se puede deshacer.')) {
                        await _hacer(() => widget.dep.repo.eliminarLeccion(l.id), 'Lección eliminada.');
                      }
                    },
                    alEliminar: () async {
                      if (await confirmar(context,
                          titulo: 'Eliminar el módulo "${m.titulo}"',
                          mensaje: 'Se borran sus ${m.lecciones.length} lecciones. No se puede deshacer.')) {
                        await _hacer(() => widget.dep.repo.eliminarModulo(m.id), 'Módulo eliminado.');
                      }
                    },
                    alCrearEvaluacion: () => context.go('/ensenar/cursos/${widget.cursoId}/evaluacion?modulo=${m.id}'),
                  ),
                  const SizedBox(height: Espacio.m),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Espacio.l),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          controller: _nuevoModulo,
                          maxLength: 120,
                          decoration: InputDecoration(
                            labelText: 'Nuevo módulo',
                            hintText: d.modulos.isEmpty ? 'Ej.: Módulo 1 · Conceptos básicos' : 'Nombre del siguiente módulo',
                            counterText: '',
                          ),
                          onSubmitted: (_) => _agregarModulo(),
                        ),
                      ),
                      const SizedBox(width: Espacio.m),
                      FilledButton.icon(
                        onPressed: _ocupado ? null : _agregarModulo,
                        icon: const Icon(Icons.add),
                        label: const Text('Agregar'),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: Espacio.xxl),
                SeccionMaterialesDocente(dep: widget.dep, cursoId: widget.cursoId, modulos: d.modulos),
                const SizedBox(height: Espacio.xxl),
                SeccionPracticaDocente(dep: widget.dep, cursoId: widget.cursoId, modulos: d.modulos),
                const SizedBox(height: Espacio.xxl),
                SeccionEjerciciosDocente(dep: widget.dep, cursoId: widget.cursoId),
                const SizedBox(height: Espacio.xxl),
                EncabezadoSeccion(
                  titulo: 'Evaluaciones',
                  subtitulo: 'La evaluación final entrega el certificado al aprobarla.',
                  accion: tieneFinal
                      ? null
                      : FilledButton.icon(
                          onPressed: () => context.go('/ensenar/cursos/${widget.cursoId}/evaluacion'),
                          icon: const Icon(Icons.workspace_premium_outlined),
                          label: const Text('Crear evaluación final'),
                        ),
                ),
                const SizedBox(height: Espacio.l),
                if (d.evaluaciones.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.quiz_outlined),
                      title: Text('Todavía no hay evaluaciones'),
                      subtitle: Text('Puedes crear una por módulo y una final para el certificado.'),
                    ),
                  )
                else
                  Card(
                    child: Column(children: [
                      for (final e in d.evaluaciones)
                        ListTile(
                          leading: Icon(e.esFinal ? Icons.workspace_premium : Icons.quiz_outlined,
                              color: ColoresCartec.doradoTexto),
                          title: Text(e.titulo),
                          subtitle: Text(e.esFinal
                              ? 'Final del curso'
                              : 'Del módulo: ${d.modulos.where((m) => m.id == e.moduloId).map((m) => m.titulo).firstOrNull ?? '—'}'),
                        ),
                    ]),
                  ),
                const SizedBox(height: Espacio.xxl),
              ]),
            ),
          ]);
        },
      );
}

class _ListaParaPublicar extends StatelessWidget {
  const _ListaParaPublicar({required this.d, required this.tieneFinal, required this.ocupado, required this.onPublicar});
  final DetalleCurso d;
  final bool tieneFinal, ocupado;
  final VoidCallback onPublicar;

  @override
  Widget build(BuildContext context) {
    final conLecciones = d.totalLecciones > 0;
    final conDescripcion = d.curso.descripcion.trim().isNotEmpty;
    Widget paso(bool listo, String texto, {bool obligatorio = false}) => Padding(
          padding: const EdgeInsets.only(bottom: Espacio.s),
          child: Row(children: [
            Icon(listo ? Icons.check_circle : (obligatorio ? Icons.radio_button_unchecked : Icons.info_outline),
                color: listo ? ColoresCartec.exito : (obligatorio ? ColoresCartec.aviso : ColoresCartec.gris), size: 20),
            const SizedBox(width: Espacio.s),
            Expanded(child: Text(texto + (obligatorio ? '' : ' (recomendado)'))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(Espacio.xl),
      decoration: BoxDecoration(
        color: ColoresCartec.avisoFondo,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ColoresCartec.doradoClaro),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Antes de publicar', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: Espacio.m),
        paso(conLecciones, 'Al menos una lección', obligatorio: true),
        paso(conDescripcion, 'Una descripción para el catálogo'),
        paso(tieneFinal, 'Una evaluación final para entregar certificados'),
        const SizedBox(height: Espacio.m),
        FilledButton.icon(
          onPressed: conLecciones && !ocupado ? onPublicar : null,
          icon: const Icon(Icons.public),
          label: const Text('Publicar curso'),
        ),
      ]),
    );
  }
}

class _TarjetaModulo extends StatelessWidget {
  const _TarjetaModulo({
    required this.numero,
    required this.modulo,
    required this.ocupado,
    required this.alAgregarLeccion,
    required this.alEliminarLeccion,
    required this.alEliminar,
    required this.alCrearEvaluacion,
  });
  final int numero;
  final Modulo modulo;
  final bool ocupado;
  final VoidCallback alAgregarLeccion, alEliminar, alCrearEvaluacion;
  final void Function(Leccion) alEliminarLeccion;

  @override
  Widget build(BuildContext context) => Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: ColoresCartec.azulMarino,
              foregroundColor: ColoresCartec.crema,
              child: Text('$numero', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            title: Text(modulo.titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('${modulo.lecciones.length} lecciones'),
            trailing: PopupMenuButton<String>(
              tooltip: 'Opciones del módulo',
              onSelected: (v) => v == 'eval' ? alCrearEvaluacion() : alEliminar(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'eval', child: ListTile(leading: Icon(Icons.quiz_outlined), title: Text('Crear evaluación del módulo'))),
                PopupMenuItem(
                    value: 'borrar',
                    child: ListTile(leading: Icon(Icons.delete_outline, color: ColoresCartec.error), title: Text('Eliminar módulo'))),
              ],
            ),
          ),
          const Divider(),
          for (final l in modulo.lecciones)
            ListTile(
              leading: Icon(iconoLeccion(l.tipo), color: ColoresCartec.doradoTexto),
              title: Text(l.titulo),
              subtitle: Text([
                switch (l.tipo) { 'video' => 'Video', 'archivo' => 'Archivo', _ => 'Texto' },
                if (l.duracionMin != null) duracion(l.duracionMin!),
              ].join(' · ')),
              trailing: IconButton(
                tooltip: 'Eliminar lección',
                icon: const Icon(Icons.delete_outline),
                onPressed: ocupado ? null : () => alEliminarLeccion(l),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(Espacio.m),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: ocupado ? null : alAgregarLeccion,
                icon: const Icon(Icons.add),
                label: const Text('Agregar lección'),
              ),
            ),
          ),
        ]),
      );
}

/// Formulario de lección con vista previa: el docente ve exactamente lo
/// que verá el alumno antes de guardar.
class DialogoLeccion extends StatefulWidget {
  const DialogoLeccion({super.key, required this.dep, required this.moduloId});
  final Dependencias dep;
  final String moduloId;
  @override
  State<DialogoLeccion> createState() => _DialogoLeccionState();
}

class _DialogoLeccionState extends State<DialogoLeccion> {
  final _form = GlobalKey<FormState>();
  final _titulo = TextEditingController();
  final _cuerpo = TextEditingController();
  final _video = TextEditingController();
  final _minutos = TextEditingController();
  String _tipo = 'texto';
  bool _vistaPrevia = false, _guardando = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_titulo, _cuerpo, _video, _minutos]) {
      c.dispose();
    }
    super.dispose();
  }

  static bool _videoValido(String url) => VideoExterno.desdeEnlace(url) != null;

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await widget.dep.repo.crearLeccion(
        widget.moduloId,
        titulo: _titulo.text,
        tipo: _tipo,
        duracionMin: int.tryParse(_minutos.text.trim()),
        cuerpo: _cuerpo.text,
        urlVideo: _tipo == 'video' ? _video.text : null,
      );
      if (mounted) Navigator.pop(context, true);
    } on ErrorLms catch (e) {
      setState(() {
        _guardando = false;
        _error = e.mensaje;
      });
    } catch (_) {
      setState(() {
        _guardando = false;
        _error = 'No pudimos guardar. Revisa tu conexión.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    return Dialog(
      insetPadding: EdgeInsets.all(ancho < Pantalla.movil ? Espacio.s : Espacio.xxl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 820),
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xl),
          child: Form(
            key: _form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Nueva lección', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: Espacio.l),
              Expanded(
                child: ListView(children: [
                  TextFormField(
                    controller: _titulo,
                    autofocus: true,
                    maxLength: 160,
                    decoration: const InputDecoration(labelText: 'Título de la lección'),
                    validator: (v) => (v ?? '').trim().length < 2 ? 'Escribe el título' : null,
                  ),
                  const SizedBox(height: Espacio.s),
                  Wrap(spacing: Espacio.l, runSpacing: Espacio.m, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'texto', icon: Icon(Icons.article_outlined), label: Text('Texto')),
                        ButtonSegment(value: 'video', icon: Icon(Icons.play_circle_outline), label: Text('Video')),
                      ],
                      selected: {_tipo},
                      onSelectionChanged: (s) => setState(() => _tipo = s.first),
                    ),
                    SizedBox(
                      width: 160,
                      child: TextFormField(
                        controller: _minutos,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Minutos', hintText: 'Ej.: 10'),
                        validator: (v) {
                          if ((v ?? '').trim().isEmpty) return null;
                          final n = int.tryParse(v!.trim());
                          return (n == null || n < 1 || n > 600) ? 'Entre 1 y 600' : null;
                        },
                      ),
                    ),
                  ]),
                  if (_tipo == 'video') ...[
                    const SizedBox(height: Espacio.l),
                    TextFormField(
                      controller: _video,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Enlace del video',
                        hintText: 'https://www.youtube.com/watch?v=...',
                        helperText: 'Pega el enlace de YouTube o Vimeo (el de la barra o el de "Compartir"), no el código <iframe>.',
                        helperMaxLines: 2,
                      ),
                      validator: (v) => (v ?? '').toLowerCase().contains('iframe')
                          ? 'Pega solo el enlace del video, no el código para insertar.'
                          : _videoValido(v ?? '')
                              ? null
                              : 'Usa un enlace de un video de YouTube o Vimeo',
                    ),
                  ],
                  const SizedBox(height: Espacio.l),
                  Row(children: [
                    Text(_tipo == 'video' ? 'Notas de la lección (opcional)' : 'Contenido',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => setState(() => _vistaPrevia = !_vistaPrevia),
                      icon: Icon(_vistaPrevia ? Icons.edit : Icons.visibility_outlined),
                      label: Text(_vistaPrevia ? 'Editar' : 'Vista previa'),
                    ),
                  ]),
                  const SizedBox(height: Espacio.s),
                  if (_vistaPrevia)
                    Container(
                      constraints: const BoxConstraints(minHeight: 220),
                      padding: const EdgeInsets.all(Espacio.l),
                      decoration: BoxDecoration(
                        color: ColoresCartec.crema,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: ColoresCartec.doradoClaro),
                      ),
                      child: _cuerpo.text.trim().isEmpty
                          ? const Text('Aún no escribes nada.', style: TextStyle(color: ColoresCartec.gris))
                          : TextoLeccion(_cuerpo.text),
                    )
                  else
                    TextFormField(
                      controller: _cuerpo,
                      minLines: 10,
                      maxLines: 18,
                      decoration: const InputDecoration(
                        alignLabelWithHint: true,
                        hintText: '# Título\n\nTexto del párrafo con **negrita**.\n\n- Una viñeta\n1. Un paso\n> Una nota importante',
                      ),
                      validator: (v) => (_tipo == 'texto' && (v ?? '').trim().isEmpty) ? 'Escribe el contenido' : null,
                    ),
                  const SizedBox(height: Espacio.s),
                  const Text('Formato: # título, ## subtítulo, - viñeta, 1. lista, > nota, **negrita**.',
                      style: TextStyle(color: ColoresCartec.gris, fontSize: 12)),
                  if (_error != null) ...[
                    const SizedBox(height: Espacio.m),
                    Text(_error!, style: const TextStyle(color: ColoresCartec.error)),
                  ],
                ]),
              ),
              const SizedBox(height: Espacio.l),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(onPressed: _guardando ? null : () => Navigator.pop(context, false), child: const Text('Cancelar')),
                const SizedBox(width: Espacio.s),
                FilledButton(onPressed: _guardando ? null : _guardar, child: Text(_guardando ? 'Guardando...' : 'Guardar lección')),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
