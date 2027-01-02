import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/cuenta.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Iniciales para el círculo cuando no hay foto.
String iniciales(String? nombre) {
  final partes = (nombre ?? '').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (partes.isEmpty) return '·';
  return (partes.first[0] + (partes.length > 1 ? partes[1][0] : '')).toUpperCase();
}

/// Foto de perfil (data URL) o iniciales.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.nombre, this.foto, this.radio = 20, this.oscuro = false});
  final String? nombre, foto;
  final double radio;
  final bool oscuro;

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes(foto);
    return CircleAvatar(
      radius: radio,
      backgroundColor: oscuro ? ColoresCartec.dorado : ColoresCartec.azulMarino,
      foregroundImage: bytes == null ? null : MemoryImage(bytes),
      // Si la imagen no se puede leer, quedan las iniciales.
      onForegroundImageError: bytes == null ? null : (_, _) {},
      child: Text(iniciales(nombre),
          style: TextStyle(
              fontSize: radio * 0.8,
              fontWeight: FontWeight.w800,
              color: oscuro ? ColoresCartec.azulMarino : ColoresCartec.crema)),
    );
  }

  static final _cache = <String, Uint8List?>{};
  static Uint8List? _bytes(String? foto) {
    if (foto == null) return null;
    return _cache.putIfAbsent(foto, () {
      final i = foto.indexOf('base64,');
      if (i < 0) return null;
      try {
        return base64Decode(foto.substring(i + 7));
      } catch (_) {
        return null;
      }
    });
  }
}

/// Mi perfil: foto, nombre, teléfono; correo y código solo se muestran.
class PantallaMiPerfil extends StatefulWidget {
  const PantallaMiPerfil({super.key, required this.dep});
  final Dependencias dep;
  @override
  State<PantallaMiPerfil> createState() => _PantallaMiPerfilState();
}

class _PantallaMiPerfilState extends State<PantallaMiPerfil> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _telefono = TextEditingController();
  MiPerfil? _p;
  Object? _errorCarga;
  bool _guardando = false, _subiendoFoto = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _nombre.dispose();
    _telefono.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _errorCarga = null);
    try {
      final p = await widget.dep.repo.miPerfil();
      if (!mounted) return;
      _nombre.text = p.nombre;
      _telefono.text = p.telefono ?? '';
      setState(() => _p = p);
      widget.dep.perfil.usarPerfil(p);
    } catch (e) {
      if (mounted) setState(() => _errorCarga = e);
    }
  }

  Future<void> _guardar() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _guardando = true);
    try {
      await widget.dep.repo.guardarMiPerfil(_nombre.text, _telefono.text.trim().isEmpty ? null : _telefono.text);
      if (mounted) avisar(context, 'Tus datos quedaron guardados.', exito: true);
      await _cargar();
      await widget.dep.perfil.recargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _cambiarFoto() async {
    final sub = widget.dep.subidor;
    if (!sub.disponible) {
      avisar(context, 'Por ahora la foto se cambia desde la versión web del aula.');
      return;
    }
    final elegidos = await sub.elegir(extensiones: const ['jpg', 'jpeg', 'png', 'webp']);
    if (elegidos.isEmpty) return;
    final a = elegidos.first;
    if (a.tamano > 15 * 1024 * 1024) {
      if (mounted) avisar(context, 'Esa imagen pesa más de 15 MB. Elige otra.');
      return;
    }
    setState(() => _subiendoFoto = true);
    try {
      final foto = await sub.fotoAchicada(a);
      await widget.dep.repo.guardarMiFoto(foto);
      if (mounted) avisar(context, 'Foto actualizada.', exito: true);
      await _cargar();
    } catch (e) {
      if (mounted) avisar(context, e is UnsupportedError ? '${e.message}' : e);
    } finally {
      if (mounted) setState(() => _subiendoFoto = false);
    }
  }

  Future<void> _quitarFoto() async {
    setState(() => _subiendoFoto = true);
    try {
      await widget.dep.repo.guardarMiFoto(null);
      if (mounted) avisar(context, 'Quitaste tu foto.', exito: true);
      await _cargar();
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _subiendoFoto = false);
    }
  }

  static String _rol(String r) => switch (r) { 'admin' => 'Administración', 'docente' => 'Docente', _ => 'Alumno' };

  @override
  Widget build(BuildContext context) {
    final p = _p;
    if (p == null) {
      return _errorCarga == null
          ? const Center(child: CircularProgressIndicator())
          : EstadoError(error: _errorCarga!, reintentar: _cargar);
    }
    return ListView(children: [
      Contenido(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const EncabezadoSeccion(nivel: 1, titulo: 'Mi perfil', subtitulo: 'Así te ven tu academia y tus docentes.'),
          const SizedBox(height: Espacio.l),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Espacio.l),
              child: Wrap(spacing: Espacio.l, runSpacing: Espacio.m, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Avatar(nombre: p.nombre, foto: p.foto, radio: 44),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(p.nombre, style: Theme.of(context).textTheme.titleLarge),
                  if (p.roles.isNotEmpty)
                    Text(p.roles.map(_rol).join(' · '), style: const TextStyle(color: ColoresCartec.gris)),
                  const SizedBox(height: Espacio.s),
                  Wrap(spacing: Espacio.s, runSpacing: Espacio.xs, children: [
                    OutlinedButton.icon(
                      onPressed: _subiendoFoto ? null : _cambiarFoto,
                      icon: _subiendoFoto
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.photo_camera_outlined),
                      label: Text(p.foto == null ? 'Poner foto' : 'Cambiar foto'),
                    ),
                    if (p.foto != null)
                      TextButton(onPressed: _subiendoFoto ? null : _quitarFoto, child: const Text('Quitar foto')),
                  ]),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: Espacio.l),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Espacio.l),
              child: Form(
                key: _form,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  TextFormField(
                    controller: _nombre,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Nombre completo'),
                    validator: (v) => (v ?? '').trim().length < 2 ? 'Escribe tu nombre.' : null,
                  ),
                  TextFormField(
                    controller: _telefono,
                    keyboardType: TextInputType.phone,
                    maxLength: 20,
                    decoration: const InputDecoration(
                      labelText: 'Teléfono (opcional)',
                      hintText: '+51 987 654 321',
                      helperText: 'Lo ve solo tu academia.',
                    ),
                    validator: (v) => errorTelefono(v ?? ''),
                  ),
                  const SizedBox(height: Espacio.m),
                  _Dato('Correo', p.email ?? '—', 'Es el que registró tu academia. Si cambió, pídeles que lo actualicen.'),
                  if (p.codigo != null) _Dato('Código de estudiante', p.codigo!, 'Tu academia te ubica más rápido con él.'),
                  const SizedBox(height: Espacio.l),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      onPressed: _guardando ? null : _guardar,
                      child: Text(_guardando ? 'Guardando…' : 'Guardar cambios'),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: Espacio.l),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => context.go('/ajustes'),
              icon: const Icon(Icons.tune),
              label: const Text('Ajustes: contraseña, sesiones y avisos'),
            ),
          ),
          const SizedBox(height: Espacio.xxl),
        ]),
      ),
    ]);
  }
}

class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor, this.ayuda);
  final String etiqueta, valor, ayuda;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Espacio.m),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(etiqueta, style: const TextStyle(fontSize: 12, color: ColoresCartec.gris)),
          SelectableText(valor, style: const TextStyle(fontWeight: FontWeight.w700, color: ColoresCartec.azulMarino)),
          Text(ayuda, style: const TextStyle(fontSize: 12, color: ColoresCartec.gris)),
        ]),
      );
}
