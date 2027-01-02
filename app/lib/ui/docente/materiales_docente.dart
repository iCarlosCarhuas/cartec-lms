import 'package:flutter/material.dart';

import '../../app.dart';
import '../../datos/subidor.dart';
import '../../dominio/materiales.dart';
import '../../dominio/modelos.dart';
import '../../estado/subida.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

IconData iconoMaterial(String categoria) => switch (categoria) {
      'video' => Icons.play_circle_outline,
      'imagen' => Icons.image_outlined,
      _ => Icons.description_outlined,
    };

/// Sección "Materiales" del editor del curso: lista y subida.
class SeccionMaterialesDocente extends StatefulWidget {
  const SeccionMaterialesDocente({super.key, required this.dep, required this.cursoId, required this.modulos, this.alCambiar});
  final Dependencias dep;
  final String cursoId;
  final List<Modulo> modulos;
  /// Avisa al editor cuando algo cambió (p. ej. se subió a una lección).
  final VoidCallback? alCambiar;
  @override
  State<SeccionMaterialesDocente> createState() => _SeccionMaterialesDocenteState();
}

class _SeccionMaterialesDocenteState extends State<SeccionMaterialesDocente> {
  Key _clave = UniqueKey();

  Future<void> _subir() async {
    final n = await showDialog<int>(
      context: context,
      barrierDismissible: false, // no se cierra a mitad de una subida por un toque afuera
      builder: (_) => DialogoSubida(dep: widget.dep, cursoId: widget.cursoId, modulos: widget.modulos),
    );
    if (n != null && n > 0) {
      if (mounted) avisar(context, n == 1 ? 'Archivo subido.' : 'Se subieron $n archivos.', exito: true);
      setState(() => _clave = UniqueKey());
      widget.alCambiar?.call();
    }
  }

  Future<void> _eliminar(MaterialCurso m) async {
    if (!await confirmar(context,
        titulo: 'Eliminar "${m.titulo}"', mensaje: 'Los alumnos dejarán de verlo. No se puede deshacer.')) {
      return;
    }
    try {
      await widget.dep.repo.eliminarMaterial(m.id);
      if (mounted) avisar(context, 'Material eliminado.', exito: true);
      setState(() => _clave = UniqueKey());
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  /// Quién abrió más materiales en los últimos 7 días. Alguien que abre
  /// todo muchas veces puede estar descargándolo para repartirlo.
  Future<void> _verAperturas() => showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Aperturas de materiales (7 días)'),
          content: SizedBox(
            width: 480,
            child: VistaAsincrona<List<AperturasAlumno>>(
              cargar: () => widget.dep.repo.aperturas(widget.cursoId),
              esVacio: (l) => l.isEmpty,
              vacio: const EstadoVacio(icono: Icons.visibility_off_outlined, titulo: 'Nadie abrió materiales esta semana'),
              construir: (context, lista, _) => ListView(shrinkWrap: true, children: [
                const Text('Cada apertura queda registrada y la marca de agua lleva el nombre de quien mira.',
                    style: TextStyle(color: ColoresCartec.gris)),
                const SizedBox(height: Espacio.m),
                for (final a in lista)
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text(a.nombre),
                    subtitle: Text('${a.aperturas} aperturas de ${a.materialesDistintos} materiales · última ${fechaCorta(a.ultima)}'),
                    trailing: a.aperturas >= 40
                        ? const Insignia('Revisar', tono: TonoInsignia.aviso, icono: Icons.flag_outlined)
                        : null,
                  ),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cerrar'))],
        ),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        EncabezadoSeccion(
          titulo: 'Archivos generales del curso',
          subtitulo: 'Lo de una clase súbelo dentro de su lección. Aquí va lo que sirve para todo el curso: sílabo, formulario, reglamento.',
          accion: Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
            OutlinedButton.icon(
              onPressed: _verAperturas,
              icon: const Icon(Icons.manage_search),
              label: const Text('Quién abrió'),
            ),
            FilledButton.icon(
              onPressed: _subir,
              icon: const Icon(Icons.upload_file),
              label: const Text('Subir archivos generales'),
            ),
          ]),
        ),
        const SizedBox(height: Espacio.l),
        VistaAsincrona<List<MaterialCurso>>(
          key: _clave,
          cargar: () async => (await widget.dep.repo.materiales(widget.cursoId))
              .where((m) => !m.esPractica && m.moduloId == null && m.leccionId == null)
              .toList(),
          esVacio: (l) => l.isEmpty,
          vacio: const Card(
            child: ListTile(
              leading: Icon(Icons.folder_open_outlined),
              title: Text('Sin archivos generales'),
              subtitle: Text('Opcional. Los archivos de cada clase se suben dentro de su lección.'),
            ),
          ),
          construir: (context, lista, _) => Card(
            child: Column(children: [
              for (final m in lista)
                ListTile(
                  leading: Icon(iconoMaterial(m.categoria), color: ColoresCartec.doradoTexto),
                  title: Text(m.titulo),
                  subtitle: Text([
                    m.nombreArchivo,
                    formatoTamano(m.tamanoBytes),
                    seccionLegible(m.seccion),
                  ].join(' · ')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (!m.listo)
                      Insignia(m.estado == 'error' ? 'Con error' : 'Subiendo',
                          tono: m.estado == 'error' ? TonoInsignia.error : TonoInsignia.aviso),
                    IconButton(
                      tooltip: 'Eliminar ${m.titulo}',
                      onPressed: () => _eliminar(m),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ]),
                ),
            ]),
          ),
        ),
      ]);
}

/// Subir uno o varios materiales de una vez. Cada archivo lleva su
/// título (se propone desde el nombre) y todos van al mismo lugar.
/// Se suben uno tras otro; si alguno falla, los demás siguen y el que
/// falló queda marcado para reintentar.
class DialogoSubida extends StatefulWidget {
  const DialogoSubida({
    super.key,
    required this.dep,
    required this.cursoId,
    required this.modulos,
    this.practica = false,
    this.destino,
    this.titulo,
  });
  final Dependencias dep;
  final String cursoId;
  final List<Modulo> modulos;
  /// Documentos de práctica: aparecen en "Práctica" y no en "Materiales".
  final bool practica;
  /// Lugar fijo ('l:<id>' o 'm:<id>'): no se muestra el selector de lugar.
  final String? destino;
  /// Título del diálogo (por ejemplo, el de la lección).
  final String? titulo;
  @override
  State<DialogoSubida> createState() => _DialogoSubidaState();
}

enum _EstadoArchivo { espera, subiendo, listo, error }

class _Pendiente {
  _Pendiente(this.archivo, {bool practica = false})
      : titulo = TextEditingController(text: _tituloDesde(archivo.nombre)),
        seccion = practica ? 'practica' : seccionSugerida(archivo.nombre),
        problema = problemaArchivo(archivo.nombre, archivo.tamano);
  final ArchivoElegido archivo;
  final TextEditingController titulo;
  String seccion;
  final String? problema; // tipo o tamaño no permitido: no se sube
  _EstadoArchivo estado = _EstadoArchivo.espera;
  int enviados = 0;
  String? error;

  static String _tituloDesde(String nombre) {
    final punto = nombre.lastIndexOf('.');
    return (punto > 0 ? nombre.substring(0, punto) : nombre).replaceAll(RegExp(r'[_-]+'), ' ').trim();
  }
}

class _DialogoSubidaState extends State<DialogoSubida> {
  final List<_Pendiente> _archivos = [];
  /// null = todo el curso; 'm:<id>' = un módulo; 'l:<id>' = una lección.
  late String? _donde = widget.destino;
  String? _error;
  SubidaMaterial? _subida;
  bool _cancelado = false;

  bool get _subiendo => _subida != null;
  Iterable<_Pendiente> get _porSubir =>
      _archivos.where((p) => p.problema == null && (p.estado == _EstadoArchivo.espera || p.estado == _EstadoArchivo.error));
  int get _subidos => _archivos.where((p) => p.estado == _EstadoArchivo.listo).length;

  @override
  void dispose() {
    _subida?.cancelar();
    for (final p in _archivos) {
      p.titulo.dispose();
    }
    super.dispose();
  }

  Future<void> _elegir() async {
    try {
      final elegidos = await widget.dep.subidor.elegir(extensiones: tiposPermitidos.keys.toList());
      if (elegidos.isEmpty) return;
      setState(() {
        _error = null;
        final ya = {for (final p in _archivos) '${p.archivo.nombre}|${p.archivo.tamano}'};
        _archivos.addAll([for (final a in elegidos) if (!ya.contains('${a.nombre}|${a.tamano}')) _Pendiente(a, practica: widget.practica)]);
      });
    } on UnsupportedError catch (e) {
      setState(() => _error = e.message);
    }
  }

  void _quitar(_Pendiente p) => setState(() {
        _archivos.remove(p);
        p.titulo.dispose();
      });

  Future<void> _subirTodos() async {
    final lista = _porSubir.toList();
    if (lista.isEmpty) return;
    for (final p in lista) {
      if (p.titulo.text.trim().length < 2) {
        setState(() => _error = 'Cada archivo necesita un título de al menos 2 letras.');
        return;
      }
    }
    setState(() {
      _error = null;
      _cancelado = false;
    });
    final moduloId = _donde != null && _donde!.startsWith('m:') ? _donde!.substring(2) : null;
    final leccionId = _donde != null && _donde!.startsWith('l:') ? _donde!.substring(2) : null;
    for (final p in lista) {
      if (_cancelado || !mounted) break;
      final subida = SubidaMaterial(widget.dep.repo, widget.dep.subidor);
      setState(() {
        _subida = subida;
        p
          ..estado = _EstadoArchivo.subiendo
          ..enviados = 0
          ..error = null;
      });
      try {
        await subida.subir(
          cursoId: widget.cursoId,
          archivo: p.archivo,
          titulo: p.titulo.text,
          moduloId: moduloId,
          leccionId: leccionId,
          seccion: p.seccion,
          alProgreso: (n, _) {
            if (mounted) setState(() => p.enviados = n);
          },
        );
        if (mounted) setState(() => p.estado = _EstadoArchivo.listo);
      } on SubidaCancelada {
        if (mounted) setState(() => p.estado = _EstadoArchivo.espera);
        break;
      } catch (e) {
        if (mounted) {
          setState(() {
            p
              ..estado = _EstadoArchivo.error
              ..error = switch (e) {
                ErrorLms(:final mensaje) => mensaje,
                _ => 'No se pudo subir. Revisa tu conexión e intenta de nuevo.',
              };
          });
        }
      }
    }
    if (!mounted) return;
    setState(() => _subida = null);
    final fallaron = _archivos.where((p) => p.estado == _EstadoArchivo.error).length;
    if (!_cancelado && fallaron == 0 && _porSubir.isEmpty && _subidos > 0) Navigator.of(context).pop(_subidos);
  }

  void _cancelar() {
    _cancelado = true;
    _subida?.cancelar();
  }

  Widget _fila(_Pendiente p) {
    final a = p.archivo;
    final fraccion = a.tamano == 0 ? 0.0 : (p.enviados / a.tamano).clamp(0.0, 1.0);
    final (icono, color) = switch (p.estado) {
      _EstadoArchivo.listo => (Icons.check_circle, ColoresCartec.exito),
      _EstadoArchivo.error => (Icons.error_outline, ColoresCartec.error),
      _EstadoArchivo.subiendo => (Icons.cloud_upload_outlined, ColoresCartec.doradoTexto),
      _EstadoArchivo.espera => (Icons.insert_drive_file_outlined, ColoresCartec.gris),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: Espacio.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(icono, color: color, size: 20),
          const SizedBox(width: Espacio.s),
          Expanded(
            child: Text('${a.nombre} · ${formatoTamano(a.tamano)}',
                overflow: TextOverflow.ellipsis, style: const TextStyle(color: ColoresCartec.gris, fontSize: 13)),
          ),
          if (!_subiendo && p.estado != _EstadoArchivo.listo)
            IconButton(
              tooltip: 'Quitar ${a.nombre}',
              visualDensity: VisualDensity.compact,
              onPressed: () => _quitar(p),
              icon: const Icon(Icons.close, size: 18),
            ),
        ]),
        if (p.problema != null)
          Text(p.problema!, style: const TextStyle(color: ColoresCartec.error, fontSize: 13))
        else
          TextField(
            controller: p.titulo,
            enabled: !_subiendo && p.estado != _EstadoArchivo.listo,
            maxLength: 160,
            decoration: const InputDecoration(labelText: 'Título que verán los alumnos', counterText: '', isDense: true),
          ),
        if (p.problema == null && !widget.practica) ...[
          const SizedBox(height: Espacio.xs),
          DropdownButtonFormField<String>(
            initialValue: p.seccion,
            isExpanded: true,
            isDense: true,
            decoration: const InputDecoration(labelText: 'Qué es', isDense: true),
            items: [for (final (v, t) in seccionesMaterial) DropdownMenuItem(value: v, child: Text(t))],
            onChanged: (_subiendo || p.estado == _EstadoArchivo.listo) ? null : (v) => setState(() => p.seccion = v ?? 'material'),
          ),
        ],
        if (p.estado == _EstadoArchivo.subiendo) ...[
          const SizedBox(height: Espacio.xs),
          Semantics(
            label: 'Progreso de ${a.nombre}',
            value: '${(fraccion * 100).round()} por ciento',
            child: LinearProgressIndicator(value: fraccion, minHeight: 6),
          ),
          if (a.tamano > 64 * mib)
            const Text('Archivo grande: se envía por partes. No cierres esta pestaña.',
                style: TextStyle(color: ColoresCartec.gris, fontSize: 12)),
        ],
        if (p.error != null) Text(p.error!, style: const TextStyle(color: ColoresCartec.error, fontSize: 13)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final porSubir = _porSubir.length;
    final hayErrores = _archivos.any((p) => p.estado == _EstadoArchivo.error);
    return AlertDialog(
      title: Text(widget.titulo ?? (widget.practica ? 'Subir práctica' : 'Subir materiales')),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            OutlinedButton.icon(
              onPressed: _subiendo ? null : _elegir,
              icon: const Icon(Icons.attach_file),
              label: Text(_archivos.isEmpty ? 'Elegir archivos' : 'Agregar más archivos'),
            ),
            const SizedBox(height: Espacio.s),
            const Text('Puedes elegir varios a la vez (Ctrl o Mayús al seleccionar).',
                style: TextStyle(color: ColoresCartec.gris, fontSize: 12)),
            const SizedBox(height: Espacio.m),
            for (final p in _archivos) _fila(p),
            if (widget.destino == null)
            DropdownButtonFormField<String?>(
              initialValue: _donde,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Dónde aparecen'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Todo el curso')),
                for (final (i, m) in widget.modulos.indexed) ...[
                  DropdownMenuItem(
                      value: 'm:${m.id}',
                      child: Text('Módulo ${i + 1}: ${m.titulo}',
                          overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                  for (final l in m.lecciones)
                    DropdownMenuItem(
                      value: 'l:${l.id}',
                      child: Padding(
                        padding: const EdgeInsets.only(left: Espacio.l),
                        child: Text('Lección: ${l.titulo}', overflow: TextOverflow.ellipsis),
                      ),
                    ),
                ],
              ],
              onChanged: _subiendo ? null : (v) => setState(() => _donde = v),
            ),
            if (_subidos > 0 && (hayErrores || _cancelado)) ...[
              const SizedBox(height: Espacio.m),
              Text('Se subieron $_subidos. ${hayErrores ? 'Revisa los marcados en rojo y vuelve a intentarlo.' : ''}',
                  style: const TextStyle(color: ColoresCartec.gris)),
            ],
            if (_error != null) ...[
              const SizedBox(height: Espacio.m),
              Text(_error!, style: const TextStyle(color: ColoresCartec.error)),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _subiendo ? _cancelar : () => Navigator.of(context).pop(_subidos),
          child: Text(_subiendo ? 'Cancelar subida' : 'Cerrar'),
        ),
        FilledButton.icon(
          onPressed: _subiendo || porSubir == 0 ? null : _subirTodos,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(_subiendo
              ? 'Subiendo...'
              : hayErrores
                  ? 'Reintentar ($porSubir)'
                  : porSubir <= 1
                      ? 'Subir'
                      : 'Subir $porSubir archivos'),
        ),
      ],
    );
  }
}
