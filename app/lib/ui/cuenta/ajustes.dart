import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/cuenta.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Ajustes de la cuenta, para todos los roles: avisos, contraseña, doble
/// factor y dónde está abierta la cuenta.
class PantallaAjustes extends StatefulWidget {
  const PantallaAjustes({super.key, required this.dep});
  final Dependencias dep;
  @override
  State<PantallaAjustes> createState() => _PantallaAjustesState();
}

class _PantallaAjustesState extends State<PantallaAjustes> {
  Key _claveSesiones = UniqueKey();
  bool _guardandoAviso = false;

  Future<void> _avisos(bool v) async {
    setState(() => _guardandoAviso = true);
    try {
      await widget.dep.repo.guardarPreferencias({'avisos_acceso': v});
      final p = await widget.dep.repo.miPerfil();
      widget.dep.perfil.usarPerfil(p);
      if (mounted) avisar(context, v ? 'Te avisaremos cuando tu acceso esté por vencer.' : 'Ya no verás ese aviso.', exito: true);
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _guardandoAviso = false);
    }
  }

  Future<void> _cambiarContrasena() async {
    final hecho = await showDialog<bool>(context: context, builder: (_) => _DialogoContrasena(dep: widget.dep));
    if (hecho == true && mounted) {
      avisar(context, 'Tu contraseña cambió.', exito: true);
      setState(() => _claveSesiones = UniqueKey());
    }
  }

  Future<void> _cerrar(SesionAbierta s) async {
    if (!await confirmar(context,
        titulo: 'Cerrar la sesión de ${s.dispositivo}',
        mensaje: 'Ese equipo tendrá que volver a entrar con la contraseña.',
        accion: 'Cerrar sesión')) {
      return;
    }
    try {
      await widget.dep.sesion.cerrarSesion(s.id);
      if (mounted) avisar(context, 'Sesión cerrada en ${s.dispositivo}.', exito: true);
      setState(() => _claveSesiones = UniqueKey());
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  Future<void> _cerrarOtras() async {
    if (!await confirmar(context,
        titulo: 'Cerrar las demás sesiones',
        mensaje: 'Todos los otros equipos tendrán que volver a entrar. Este se queda abierto.',
        accion: 'Cerrar las demás')) {
      return;
    }
    try {
      await widget.dep.sesion.cerrarOtrasSesiones();
      if (mounted) avisar(context, 'Cerraste las demás sesiones.', exito: true);
      setState(() => _claveSesiones = UniqueKey());
    } catch (e) {
      if (mounted) avisar(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.dep.perfil.preferencias;
    final ctx = widget.dep.perfil.contexto;
    return ListView(children: [
      Contenido(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const EncabezadoSeccion(nivel: 1, titulo: 'Ajustes', subtitulo: 'Tu cuenta, tu seguridad y tus avisos.'),
          const SizedBox(height: Espacio.l),
          const _Titulo('Avisos'),
          Card(
            child: SwitchListTile(
              value: prefs.avisosAcceso,
              onChanged: _guardandoAviso || widget.dep.perfil.miPerfil == null ? null : _avisos,
              secondary: const Icon(Icons.schedule),
              title: const Text('Avisarme cuando mi acceso esté por vencer'),
              subtitle: const Text('Una franja arriba, desde 7 días antes. No manda correos.'),
            ),
          ),
          const SizedBox(height: Espacio.l),
          const _Titulo('Seguridad'),
          Card(
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.password),
                title: const Text('Cambiar contraseña'),
                subtitle: const Text('Necesitas la actual. Puedes cerrar las demás sesiones a la vez.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _cambiarContrasena,
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.phonelink_lock_outlined),
                title: const Text('Doble factor'),
                subtitle: Text(switch (ctx?.dobleFactor) {
                  true => 'Activo: al entrar te pedimos el código de tu app.',
                  false when ctx?.esAdmin == true => 'Obligatorio para administrar. Actívalo ahora.',
                  _ => 'Opcional: un código de tu celular además de la contraseña.',
                }),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/seguridad?volver=/ajustes'),
              ),
            ]),
          ),
          const SizedBox(height: Espacio.l),
          const _Titulo('Dónde está abierta tu cuenta'),
          VistaAsincrona<List<SesionAbierta>>(
            key: _claveSesiones,
            cargar: widget.dep.sesion.sesiones,
            esVacio: (l) => l.isEmpty,
            vacio: const EstadoVacio(icono: Icons.devices_outlined, titulo: 'No hay otras sesiones abiertas'),
            construir: (context, lista, _) {
              final otras = lista.where((s) => !s.actual).length;
              return Card(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final s in lista)
                    ListTile(
                      leading: Icon(s.dispositivo.contains('Android') || s.dispositivo.contains('iPhone')
                          ? Icons.smartphone
                          : Icons.computer),
                      title: Text(s.dispositivo),
                      subtitle: Text(s.actual ? 'Este equipo · ahora' : 'Última vez: ${fechaHora(s.ultima)}'),
                      trailing: s.actual
                          ? const Insignia('Este equipo', tono: TonoInsignia.exito)
                          : TextButton(onPressed: () => _cerrar(s), child: const Text('Cerrar')),
                    ),
                  if (otras > 0)
                    Padding(
                      padding: const EdgeInsets.all(Espacio.m),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: _cerrarOtras,
                          icon: const Icon(Icons.logout),
                          label: Text(otras == 1 ? 'Cerrar la otra sesión' : 'Cerrar las $otras demás sesiones'),
                        ),
                      ),
                    ),
                ]),
              );
            },
          ),
          const SizedBox(height: Espacio.l),
          const _Titulo('Apariencia e idioma'),
          const Card(
            child: ListTile(
              leading: Icon(Icons.palette_outlined),
              title: Text('Tema claro · Español'),
              subtitle: Text('El tema oscuro y otros idiomas llegan en una próxima versión.'),
            ),
          ),
          const SizedBox(height: Espacio.xxl),
        ]),
      ),
    ]);
  }
}

/// "2 de ene., 10:41" en la hora del equipo.
String fechaHora(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '—';
  const m = ['ene.', 'feb.', 'mar.', 'abr.', 'may.', 'jun.', 'jul.', 'ago.', 'sep.', 'oct.', 'nov.', 'dic.'];
  return '${d.day} de ${m[d.month - 1]}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

class _Titulo extends StatelessWidget {
  const _Titulo(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Espacio.s, left: Espacio.xs),
        child: Text(texto, style: const TextStyle(fontWeight: FontWeight.w800, color: ColoresCartec.azulMarino)),
      );
}

class _DialogoContrasena extends StatefulWidget {
  const _DialogoContrasena({required this.dep});
  final Dependencias dep;
  @override
  State<_DialogoContrasena> createState() => _DialogoContrasenaState();
}

class _DialogoContrasenaState extends State<_DialogoContrasena> {
  final _actual = TextEditingController();
  final _nueva = TextEditingController();
  final _repetir = TextEditingController();
  bool _cerrarOtras = true, _enviando = false, _ver = false;
  String? _error;

  @override
  void dispose() {
    _actual.dispose();
    _nueva.dispose();
    _repetir.dispose();
    super.dispose();
  }

  String? get _problema {
    if (_actual.text.isEmpty) return 'Escribe tu contraseña actual.';
    if (_nueva.text.length < 10) return 'La nueva debe tener al menos 10 caracteres.';
    if (_nueva.text == _actual.text) return 'La nueva debe ser distinta de la actual.';
    if (_nueva.text != _repetir.text) return 'Las dos contraseñas nuevas no coinciden.';
    return null;
  }

  Future<void> _enviar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await widget.dep.sesion.cambiarContrasena(_actual.text, _nueva.text, cerrarOtras: _cerrarOtras);
      if (mounted) Navigator.pop(context, true);
    } on ErrorLms catch (e) {
      setState(() => _error = e.codigo == 'CREDENCIALES_INVALIDAS' ? 'La contraseña actual no es correcta.' : e.mensaje);
    } catch (_) {
      setState(() => _error = 'No se pudo cambiar. Revisa tu conexión e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final problema = _problema;
    InputDecoration deco(String etiqueta) => InputDecoration(
          labelText: etiqueta,
          suffixIcon: IconButton(
            tooltip: _ver ? 'Ocultar' : 'Mostrar',
            icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
            onPressed: () => setState(() => _ver = !_ver),
          ),
        );
    return AlertDialog(
      title: const Text('Cambiar contraseña'),
      content: SizedBox(
        width: 420,
        child: AutofillGroup(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _actual,
              obscureText: !_ver,
              autofillHints: const [AutofillHints.password],
              onChanged: (_) => setState(() {}),
              decoration: deco('Contraseña actual'),
            ),
            const SizedBox(height: Espacio.m),
            TextField(
              controller: _nueva,
              obscureText: !_ver,
              autofillHints: const [AutofillHints.newPassword],
              onChanged: (_) => setState(() {}),
              decoration: deco('Contraseña nueva (10 caracteres o más)'),
            ),
            const SizedBox(height: Espacio.m),
            TextField(
              controller: _repetir,
              obscureText: !_ver,
              autofillHints: const [AutofillHints.newPassword],
              onChanged: (_) => setState(() {}),
              decoration: deco('Repite la contraseña nueva'),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _cerrarOtras,
              onChanged: (v) => setState(() => _cerrarOtras = v ?? true),
              title: const Text('Cerrar las sesiones en otros equipos'),
            ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: ColoresCartec.error))
            else if (problema != null && (_nueva.text.isNotEmpty || _repetir.text.isNotEmpty))
              Text(problema, style: const TextStyle(color: ColoresCartec.gris, fontSize: 13)),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: problema == null && !_enviando ? _enviar : null,
          child: Text(_enviando ? 'Cambiando…' : 'Cambiar'),
        ),
      ],
    );
  }
}
