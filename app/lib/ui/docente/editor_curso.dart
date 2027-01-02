import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/ejercicios.dart';
import '../../dominio/materiales.dart';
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

  /// Después de crear la lección se suben sus archivos, ya con el lugar fijo.
  Future<void> _subirALeccion(List<Modulo> modulos, (String, String) l) async {
    final (id, titulo) = l;
    final n = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DialogoSubida(
          dep: widget.dep, cursoId: widget.cursoId, modulos: modulos, destino: 'l:$id', titulo: 'Archivos de "$titulo"'),
    );
    if (n != null && n > 0) {
      if (mounted) avisar(context, n == 1 ? 'Archivo agregado a la clase.' : 'Se agregaron $n archivos a la clase.', exito: true);
      _recargar();
    }
  }

  Future<void> _nuevaLeccion(List<Modulo> modulos, Modulo m) async {
    final r = await showDialog<(String, bool, String)>(context: context, builder: (_) => DialogoLeccion(dep: widget.dep, moduloId: m.id));
    if (r == null) return;
    final (id, conArchivos, titulo) = r;
    if (!mounted) return;
    if (!conArchivos) {
      avisar(context, 'Lección agregada.', exito: true);
      _recargar();
      return;
    }
    // El lugar va fijo: la lección recién creada.
    await _subirALeccion(modulos, (id, titulo));
    _recargar();
  }

  /// Los archivos sueltos de un módulo pasan a una lección nueva.
  Future<void> _leccionConSueltos(Modulo m, List<MaterialCurso> sueltos) async {
    final titulo = await pedirTexto(context,
        titulo: 'Hacer una lección con ${sueltos.length == 1 ? 'este archivo' : 'estos ${sueltos.length} archivos'}',
        etiqueta: 'Título de la lección',
        inicial: 'Clase ${m.lecciones.length + 1}');
    if (titulo == null) return;
    await _hacer(() async {
      final id = await widget.dep.repo.crearLeccion(m.id, titulo: titulo, tipo: 'archivo');
      for (final x in sueltos) {
        await widget.dep.repo.reubicarMaterial(x.id, leccionId: id, seccion: x.seccion);
      }
    }, 'Lección creada con sus archivos.');
  }

  Future<void> _pedirAlternativos(MaterialCurso x) async {
    final p = await showDialog<NuevoPedido>(context: context, builder: (_) => DialogoPedido(sobre: '"${x.titulo}"'));
    if (p == null) return;
    await _hacer(() => widget.dep.repo.crearPedidoEjercicios(widget.cursoId, p, materialId: x.id),
        'Pedido en cola. Los ejercicios llegarán en borrador para que los revises.');
  }

  @override
  Widget build(BuildContext context) => VistaAsincrona<(DetalleCurso, List<MaterialCurso>)>(
        key: _clave,
        cargar: () async {
          final r = await Future.wait([widget.dep.repo.curso(widget.cursoId), widget.dep.repo.materiales(widget.cursoId)]);
          return (r[0] as DetalleCurso, r[1] as List<MaterialCurso>);
        },
        construir: (context, datos, _) {
          final (d, materiales) = datos;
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
                const EncabezadoSeccion(
                    titulo: 'Módulos y lecciones',
                    subtitulo: 'Cada lección es una clase: súbele su video, las diapositivas, los ejercicios y las fuentes.'),
                const SizedBox(height: Espacio.l),
                for (final (i, m) in d.modulos.indexed) ...[
                  _TarjetaModulo(
                    numero: i + 1,
                    modulo: m,
                    ocupado: _ocupado,
                    materiales: materiales,
                    alAgregarLeccion: () => _nuevaLeccion(d.modulos, m),
                    alSubirALeccion: (l) => _subirALeccion(d.modulos, (l.id, l.titulo)),
                    alLeccionConSueltos: (sueltos) => _leccionConSueltos(m, sueltos),
                    alCambiarSeccion: (x, s) => _hacer(
                        () => widget.dep.repo.reubicarMaterial(x.id, moduloId: x.moduloId, leccionId: x.leccionId, seccion: s),
                        '"${x.titulo}" ahora está en ${seccionLegible(s)}.'),
                    alEliminarArchivo: (x) async {
                      if (await confirmar(context, titulo: 'Eliminar "${x.titulo}"', mensaje: 'Los alumnos dejarán de verlo.')) {
                        await _hacer(() => widget.dep.repo.eliminarMaterial(x.id), 'Archivo eliminado.');
                      }
                    },
                    alPedirAlternativos: _pedirAlternativos,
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
                SeccionMaterialesDocente(
                    key: ValueKey(('archivos', _clave)), dep: widget.dep, cursoId: widget.cursoId, modulos: d.modulos, alCambiar: _recargar),
                const SizedBox(height: Espacio.xxl),
                SeccionPracticaDocente(key: ValueKey(('practica', _clave)), dep: widget.dep, cursoId: widget.cursoId, modulos: d.modulos),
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
    required this.materiales,
    required this.alAgregarLeccion,
    required this.alSubirALeccion,
    required this.alLeccionConSueltos,
    required this.alCambiarSeccion,
    required this.alEliminarArchivo,
    required this.alPedirAlternativos,
    required this.alEliminarLeccion,
    required this.alEliminar,
    required this.alCrearEvaluacion,
  });
  final int numero;
  final Modulo modulo;
  final bool ocupado;
  final List<MaterialCurso> materiales;
  final VoidCallback alAgregarLeccion, alEliminar, alCrearEvaluacion;
  final void Function(Leccion) alEliminarLeccion, alSubirALeccion;
  final void Function(List<MaterialCurso>) alLeccionConSueltos;
  final void Function(MaterialCurso, String) alCambiarSeccion;
  final void Function(MaterialCurso) alEliminarArchivo, alPedirAlternativos;

  Widget _archivo(MaterialCurso x) => ListTile(
        dense: true,
        contentPadding: const EdgeInsets.only(left: Espacio.xxl, right: Espacio.s),
        leading: Icon(iconoMaterial(x.categoria), size: 20, color: ColoresCartec.doradoTexto),
        title: Text(x.titulo),
        subtitle: Text('${seccionLegible(x.seccion)} · ${formatoTamano(x.tamanoBytes)}${x.listo ? '' : ' · preparándose'}'),
        trailing: PopupMenuButton<String>(
          tooltip: 'Opciones de ${x.titulo}',
          onSelected: (v) => switch (v) {
            'borrar' => alEliminarArchivo(x),
            'alternativos' => alPedirAlternativos(x),
            _ => alCambiarSeccion(x, v),
          },
          itemBuilder: (_) => [
            if (x.esPractica && x.listo)
              const PopupMenuItem(
                  value: 'alternativos',
                  child: ListTile(leading: Icon(Icons.auto_awesome_outlined), title: Text('Crear ejercicios alternativos'))),
            for (final (v, t) in seccionesMaterial)
              if (v != x.seccion) PopupMenuItem(value: v, child: Text('Pasar a: $t')),
            const PopupMenuItem(
                value: 'borrar',
                child: ListTile(leading: Icon(Icons.delete_outline, color: ColoresCartec.error), title: Text('Eliminar archivo'))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final sueltos = materiales.where((x) => x.moduloId == modulo.id).toList();
    final idsLecciones = {for (final l in modulo.lecciones) l.id};
    final archivos = materiales.where((x) => idsLecciones.contains(x.leccionId)).length + sueltos.length;
    return Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          leading: CircleAvatar(
            backgroundColor: ColoresCartec.azulMarino,
            foregroundColor: ColoresCartec.crema,
            child: Text('$numero', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
          title: Text(modulo.titulo, style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text([
            modulo.lecciones.length == 1 ? '1 lección' : '${modulo.lecciones.length} lecciones',
            if (archivos > 0) archivos == 1 ? '1 archivo' : '$archivos archivos',
          ].join(' · ')),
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
        for (final l in modulo.lecciones) ...[
          Builder(builder: (context) {
            final suyos = materiales.where((x) => x.leccionId == l.id).toList()
              ..sort((a, b) => seccionesMaterial.indexWhere((s) => s.$1 == a.seccion)
                  .compareTo(seccionesMaterial.indexWhere((s) => s.$1 == b.seccion)));
            return Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                leading: Icon(iconoLeccion(l.tipo), color: ColoresCartec.doradoTexto),
                title: Text(l.titulo),
                subtitle: Text([
                  switch (l.tipo) { 'video' => 'Video', 'archivo' => 'Clase con archivos', _ => 'Texto' },
                  suyos.isEmpty ? 'sin archivos' : (suyos.length == 1 ? '1 archivo' : '${suyos.length} archivos'),
                  if (l.duracionMin != null) duracion(l.duracionMin!),
                ].join(' · ')),
                childrenPadding: const EdgeInsets.only(bottom: Espacio.s),
                children: [
                  for (final x in suyos) _archivo(x),
                  Padding(
                    padding: const EdgeInsets.only(left: Espacio.xxl),
                    child: Wrap(spacing: Espacio.s, children: [
                      OutlinedButton.icon(
                        onPressed: ocupado ? null : () => alSubirALeccion(l),
                        icon: const Icon(Icons.upload_file),
                        label: const Text('Subir archivos a esta clase'),
                      ),
                      TextButton.icon(
                        onPressed: ocupado ? null : () => alEliminarLeccion(l),
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Eliminar lección'),
                      ),
                    ]),
                  ),
                ],
              ),
            );
          }),
        ],
        if (sueltos.isNotEmpty)
          Container(
            margin: const EdgeInsets.all(Espacio.m),
            padding: const EdgeInsets.all(Espacio.m),
            decoration: BoxDecoration(color: ColoresCartec.crema, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                  sueltos.length == 1
                      ? '1 archivo está en el módulo pero en ninguna lección'
                      : '${sueltos.length} archivos están en el módulo pero en ninguna lección',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const Text('Los alumnos los ven, pero fuera de una clase. Ponlos en una lección para que tengan orden.',
                  style: TextStyle(color: ColoresCartec.gris, fontSize: 12)),
              for (final x in sueltos) _archivo(x),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  onPressed: ocupado ? null : () => alLeccionConSueltos(sueltos),
                  icon: const Icon(Icons.playlist_add),
                  label: const Text('Hacer una lección con ellos'),
                ),
              ),
            ]),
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
}

/// Nueva lección (una clase). Lo normal es ponerle título y subirle sus
/// archivos en el paso siguiente; el video de YouTube o Vimeo y el texto
/// son opcionales. El texto se escribe con botones (negrita, lista…) y se
/// ve al lado tal como lo verá el alumno.
///
/// Devuelve (id de la lección, si sigue la subida de archivos).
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
  bool _conTexto = false, _guardando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cuerpo.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_titulo, _cuerpo, _video, _minutos]) {
      c.dispose();
    }
    super.dispose();
  }

  static bool _videoValido(String url) => VideoExterno.desdeEnlace(url) != null;

  /// Envuelve lo seleccionado (negrita) o marca el inicio de la línea
  /// (título, viñeta, lista, nota). Así nadie tiene que saber Markdown.
  void _formato({String? envolver, String? linea}) {
    final t = _cuerpo.text;
    var sel = _cuerpo.selection;
    if (!sel.isValid) sel = TextSelection.collapsed(offset: t.length);
    if (envolver != null) {
      final dentro = sel.textInside(t).isEmpty ? 'texto' : sel.textInside(t);
      final nuevo = '${sel.textBefore(t)}$envolver$dentro$envolver${sel.textAfter(t)}';
      _cuerpo.value = TextEditingValue(
        text: nuevo,
        selection: TextSelection(baseOffset: sel.start + envolver.length, extentOffset: sel.start + envolver.length + dentro.length),
      );
    } else if (linea != null) {
      final inicio = t.lastIndexOf('\n', sel.start == 0 ? 0 : sel.start - 1) + 1;
      final nuevo = '${t.substring(0, inicio)}$linea${t.substring(inicio)}';
      _cuerpo.value = TextEditingValue(text: nuevo, selection: TextSelection.collapsed(offset: sel.end + linea.length));
    }
  }

  Future<void> _guardar({required bool conArchivos}) async {
    if (!_form.currentState!.validate()) return;
    final hayVideo = _video.text.trim().isNotEmpty;
    final hayTexto = _cuerpo.text.trim().isNotEmpty;
    if (!conArchivos && !hayVideo && !hayTexto) {
      setState(() => _error = 'Una clase sin archivos necesita un video o un texto. Si tienes archivos, usa "Guardar y subir archivos".');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      final id = await widget.dep.repo.crearLeccion(
        widget.moduloId,
        titulo: _titulo.text,
        tipo: hayVideo ? 'video' : (hayTexto ? 'texto' : 'archivo'),
        duracionMin: int.tryParse(_minutos.text.trim()),
        cuerpo: _cuerpo.text,
        urlVideo: hayVideo ? _video.text : null,
      );
      if (mounted) Navigator.pop(context, (id, conArchivos, _titulo.text.trim()));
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

  Widget _boton(String tip, IconData icono, VoidCallback f) =>
      IconButton(tooltip: tip, onPressed: f, icon: Icon(icono, size: 20), visualDensity: VisualDensity.compact);

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final editor = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        decoration: BoxDecoration(
            color: ColoresCartec.crema, borderRadius: const BorderRadius.vertical(top: Radius.circular(10))),
        child: Wrap(children: [
          _boton('Título', Icons.title, () => _formato(linea: '## ')),
          _boton('Negrita', Icons.format_bold, () => _formato(envolver: '**')),
          _boton('Viñeta', Icons.format_list_bulleted, () => _formato(linea: '- ')),
          _boton('Lista numerada', Icons.format_list_numbered, () => _formato(linea: '1. ')),
          _boton('Nota destacada', Icons.format_quote, () => _formato(linea: '> ')),
        ]),
      ),
      TextField(
        controller: _cuerpo,
        minLines: 6,
        maxLines: 12,
        decoration: const InputDecoration(
          hintText: 'Escribe la explicación, las indicaciones de la clase o la tarea.',
          border: OutlineInputBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(10))),
        ),
      ),
    ]);
    final vista = Container(
      constraints: const BoxConstraints(minHeight: 160),
      padding: const EdgeInsets.all(Espacio.l),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ColoresCartec.doradoClaro),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Así lo verá el alumno', style: TextStyle(color: ColoresCartec.gris, fontSize: 12)),
        const SizedBox(height: Espacio.s),
        _cuerpo.text.trim().isEmpty
            ? const Text('Aún no escribes nada.', style: TextStyle(color: ColoresCartec.gris))
            : TextoLeccion(_cuerpo.text),
      ]),
    );
    return Dialog(
      insetPadding: EdgeInsets.all(ancho < Pantalla.movil ? Espacio.s : Espacio.xxl),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 860),
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xl),
          child: Form(
            key: _form,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Nueva lección', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: Espacio.xs),
              const Text('Una lección es una clase. Ponle título y en el siguiente paso súbele sus archivos: '
                  'video, diapositivas, ejercicios, fuentes.', style: TextStyle(color: ColoresCartec.gris)),
              const SizedBox(height: Espacio.l),
              Expanded(
                child: ListView(children: [
                  Wrap(spacing: Espacio.l, runSpacing: Espacio.m, children: [
                    SizedBox(
                      width: 480,
                      child: TextFormField(
                        controller: _titulo,
                        autofocus: true,
                        maxLength: 160,
                        decoration: const InputDecoration(labelText: 'Título de la clase', hintText: 'Ej.: Clase 1 · Caída libre'),
                        validator: (v) => (v ?? '').trim().length < 2 ? 'Escribe el título' : null,
                      ),
                    ),
                    SizedBox(
                      width: 160,
                      child: TextFormField(
                        controller: _minutos,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Minutos (opcional)', hintText: 'Ej.: 45'),
                        validator: (v) {
                          if ((v ?? '').trim().isEmpty) return null;
                          final n = int.tryParse(v!.trim());
                          return (n == null || n < 1 || n > 600) ? 'Entre 1 y 600' : null;
                        },
                      ),
                    ),
                  ]),
                  const SizedBox(height: Espacio.s),
                  TextFormField(
                    controller: _video,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Video de YouTube o Vimeo (opcional)',
                      hintText: 'https://www.youtube.com/watch?v=...',
                      helperText: 'Si el video es un archivo MP4 tuyo, súbelo en el siguiente paso.',
                    ),
                    validator: (v) {
                      final t = (v ?? '').trim();
                      if (t.isEmpty) return null;
                      if (t.toLowerCase().contains('iframe')) return 'Pega solo el enlace del video, no el código para insertar.';
                      return _videoValido(t) ? null : 'Usa un enlace de un video de YouTube o Vimeo';
                    },
                  ),
                  const SizedBox(height: Espacio.l),
                  if (!_conTexto)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _conTexto = true),
                        icon: const Icon(Icons.notes),
                        label: const Text('Agregar un texto a la clase (opcional)'),
                      ),
                    )
                  else if (ancho >= 900)
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: editor),
                      const SizedBox(width: Espacio.l),
                      Expanded(child: vista),
                    ])
                  else ...[
                    editor,
                    const SizedBox(height: Espacio.m),
                    vista,
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: Espacio.m),
                    Text(_error!, style: const TextStyle(color: ColoresCartec.error)),
                  ],
                ]),
              ),
              const SizedBox(height: Espacio.l),
              Wrap(alignment: WrapAlignment.end, spacing: Espacio.s, runSpacing: Espacio.s, children: [
                TextButton(onPressed: _guardando ? null : () => Navigator.pop(context), child: const Text('Cancelar')),
                OutlinedButton(
                    onPressed: _guardando ? null : () => _guardar(conArchivos: false), child: const Text('Guardar sin archivos')),
                FilledButton.icon(
                  onPressed: _guardando ? null : () => _guardar(conArchivos: true),
                  icon: const Icon(Icons.upload_file),
                  label: Text(_guardando ? 'Guardando...' : 'Guardar y subir archivos'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
