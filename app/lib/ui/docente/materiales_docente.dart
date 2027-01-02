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
  const SeccionMaterialesDocente({super.key, required this.dep, required this.cursoId, required this.modulos});
  final Dependencias dep;
  final String cursoId;
  final List<Modulo> modulos;
  @override
  State<SeccionMaterialesDocente> createState() => _SeccionMaterialesDocenteState();
}

class _SeccionMaterialesDocenteState extends State<SeccionMaterialesDocente> {
  Key _clave = UniqueKey();

  Future<void> _subir() async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false, // no se cierra a mitad de una subida por un toque afuera
      builder: (_) => DialogoSubida(dep: widget.dep, cursoId: widget.cursoId, modulos: widget.modulos),
    );
    if (ok == true) {
      if (mounted) avisar(context, 'Material subido.', exito: true);
      setState(() => _clave = UniqueKey());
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
          titulo: 'Materiales',
          subtitulo: 'PDF, Word, Excel, PowerPoint, imágenes y videos MP4 (hasta 4 GB).',
          accion: Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
            OutlinedButton.icon(
              onPressed: _verAperturas,
              icon: const Icon(Icons.manage_search),
              label: const Text('Quién abrió'),
            ),
            FilledButton.icon(
              onPressed: _subir,
              icon: const Icon(Icons.upload_file),
              label: const Text('Subir material'),
            ),
          ]),
        ),
        const SizedBox(height: Espacio.l),
        VistaAsincrona<List<MaterialCurso>>(
          key: _clave,
          cargar: () => widget.dep.repo.materiales(widget.cursoId),
          esVacio: (l) => l.isEmpty,
          vacio: const Card(
            child: ListTile(
              leading: Icon(Icons.folder_open_outlined),
              title: Text('Todavía no hay materiales'),
              subtitle: Text('Sube guías, separatas o los videos de tus clases.'),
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
                    ubicacionMaterial(m, widget.modulos),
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

/// Diálogo de subida: elegir archivo, título y lección; barra de progreso.
class DialogoSubida extends StatefulWidget {
  const DialogoSubida({super.key, required this.dep, required this.cursoId, required this.modulos});
  final Dependencias dep;
  final String cursoId;
  final List<Modulo> modulos;
  @override
  State<DialogoSubida> createState() => _DialogoSubidaState();
}

class _DialogoSubidaState extends State<DialogoSubida> {
  final _titulo = TextEditingController();
  ArchivoElegido? _archivo;
  /// null = todo el curso; 'm:<id>' = un módulo; 'l:<id>' = una lección.
  String? _donde;
  String? _error;
  SubidaMaterial? _subida;
  int _enviados = 0;

  bool get _subiendo => _subida != null;

  @override
  void dispose() {
    _subida?.cancelar();
    _titulo.dispose();
    super.dispose();
  }

  Future<void> _elegir() async {
    try {
      final a = await widget.dep.subidor.elegir(extensiones: tiposPermitidos.keys.toList());
      if (a == null) return;
      setState(() {
        _archivo = a;
        _error = problemaArchivo(a.nombre, a.tamano);
        if (_titulo.text.trim().isEmpty) {
          final punto = a.nombre.lastIndexOf('.');
          _titulo.text = (punto > 0 ? a.nombre.substring(0, punto) : a.nombre).replaceAll(RegExp(r'[_-]+'), ' ');
        }
      });
    } on UnsupportedError catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _subir() async {
    final a = _archivo;
    if (a == null) return;
    if (_titulo.text.trim().length < 2) {
      setState(() => _error = 'Escribe un título de al menos 2 letras.');
      return;
    }
    final subida = SubidaMaterial(widget.dep.repo, widget.dep.subidor);
    setState(() {
      _subida = subida;
      _error = null;
      _enviados = 0;
    });
    try {
      await subida.subir(
        cursoId: widget.cursoId,
        archivo: a,
        titulo: _titulo.text,
        moduloId: _donde != null && _donde!.startsWith('m:') ? _donde!.substring(2) : null,
        leccionId: _donde != null && _donde!.startsWith('l:') ? _donde!.substring(2) : null,
        alProgreso: (n, _) {
          if (mounted) setState(() => _enviados = n);
        },
      );
      if (mounted) Navigator.of(context).pop(true);
    } on SubidaCancelada {
      if (mounted) setState(() => _subida = null);
    } catch (e) {
      if (mounted) {
        setState(() {
          _subida = null;
          _error = switch (e) {
            ErrorLms(:final mensaje) => mensaje,
            _ => 'No se pudo subir el archivo. Revisa tu conexión e intenta de nuevo.',
          };
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _archivo;
    final fraccion = a == null || a.tamano == 0 ? 0.0 : (_enviados / a.tamano).clamp(0.0, 1.0);
    return AlertDialog(
      title: const Text('Subir material'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          OutlinedButton.icon(
            onPressed: _subiendo ? null : _elegir,
            icon: const Icon(Icons.attach_file),
            label: Text(a == null ? 'Elegir archivo' : '${a.nombre} · ${formatoTamano(a.tamano)}',
                overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(height: Espacio.m),
          TextField(
            controller: _titulo,
            enabled: !_subiendo,
            maxLength: 160,
            decoration: const InputDecoration(labelText: 'Título que verán los alumnos', counterText: ''),
          ),
          const SizedBox(height: Espacio.m),
          DropdownButtonFormField<String?>(
            initialValue: _donde,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Dónde aparece'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Todo el curso')),
              for (final (i, m) in widget.modulos.indexed) ...[
                DropdownMenuItem(
                    value: 'm:${m.id}',
                    child: Text('Módulo ${i + 1}: ${m.titulo}', overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600))),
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
          if (_subiendo) ...[
            const SizedBox(height: Espacio.l),
            Semantics(
              label: 'Progreso de la subida',
              value: '${(fraccion * 100).round()} por ciento',
              child: LinearProgressIndicator(value: fraccion, minHeight: 8),
            ),
            const SizedBox(height: Espacio.s),
            Text('${(fraccion * 100).round()} % · ${formatoTamano(_enviados)} de ${formatoTamano(a!.tamano)}',
                style: const TextStyle(color: ColoresCartec.gris)),
            if (a.tamano > 64 * mib)
              const Text('Archivo grande: se envía por partes. No cierres esta pestaña.',
                  style: TextStyle(color: ColoresCartec.gris)),
          ],
          if (_error != null) ...[
            const SizedBox(height: Espacio.m),
            Text(_error!, style: const TextStyle(color: ColoresCartec.error)),
          ],
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => _subiendo ? _subida!.cancelar() : Navigator.of(context).pop(false),
          child: Text(_subiendo ? 'Cancelar subida' : 'Cerrar'),
        ),
        FilledButton.icon(
          onPressed: _subiendo || a == null || problemaArchivo(a.nombre, a.tamano) != null ? null : _subir,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(_subiendo ? 'Subiendo...' : 'Subir'),
        ),
      ],
    );
  }
}
