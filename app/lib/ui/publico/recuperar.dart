import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/piezas.dart';
import 'ingreso.dart' show AvisoCuenta;

/// "¿Olvidaste tu contraseña?": pide el correo y manda un enlace.
/// La respuesta es la misma exista o no la cuenta (no revelamos quién
/// tiene cuenta: OWASP A07).
class PantallaRecuperar extends StatefulWidget {
  const PantallaRecuperar({super.key, required this.dep, this.email});
  final Dependencias dep;
  final String? email;
  @override
  State<PantallaRecuperar> createState() => _PantallaRecuperarState();
}

class _PantallaRecuperarState extends State<PantallaRecuperar> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email ?? '');
  bool _enviando = false;
  String? _listo, _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final m = await widget.dep.sesion.olvideContrasena(_email.text);
      setState(() => _listo = m);
    } on ErrorLms catch (e) {
      setState(() => _error = e.mensaje);
    } catch (_) {
      setState(() => _error = 'No pudimos conectar con el aula. Revisa tu conexión e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Tarjeta(children: [
      Semantics(header: true, child: Text('Recupera tu contraseña', textAlign: TextAlign.center, style: t.headlineSmall)),
      const SizedBox(height: Espacio.xs),
      const Text('Te mandamos un enlace para que elijas una contraseña nueva.',
          textAlign: TextAlign.center, style: TextStyle(color: ColoresCartec.gris)),
      const SizedBox(height: Espacio.xl),
      if (_listo != null) ...[
        AvisoCuenta(tono: TonoInsignia.exito, icono: Icons.mark_email_read_outlined, texto: _listo!),
        const SizedBox(height: Espacio.m),
        const Text('El enlace sirve una vez y vence en una hora.', textAlign: TextAlign.center),
        const SizedBox(height: Espacio.xl),
        FilledButton(onPressed: () => context.go('/ingresar'), child: const Text('Volver a ingresar')),
      ] else
        Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              onFieldSubmitted: (_) => _enviar(),
              decoration: const InputDecoration(labelText: 'Correo de tu cuenta', prefixIcon: Icon(Icons.mail_outline)),
              validator: (v) =>
                  RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Escribe un correo válido',
            ),
            if (_error != null) ...[
              const SizedBox(height: Espacio.m),
              AvisoCuenta(tono: TonoInsignia.error, icono: Icons.error_outline, texto: _error!),
            ],
            const SizedBox(height: Espacio.xl),
            FilledButton(
              onPressed: _enviando ? null : _enviar,
              child: _enviando
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Text('Enviarme el enlace'),
            ),
            TextButton(onPressed: () => context.go('/ingresar'), child: const Text('Volver a ingresar')),
          ]),
        ),
    ]);
  }
}

/// Página a la que vuelve el enlace del correo: /restablecer?token=...
class PantallaRestablecer extends StatefulWidget {
  const PantallaRestablecer({super.key, required this.dep, this.token, this.error});
  final Dependencias dep;
  final String? token;
  final String? error;
  @override
  State<PantallaRestablecer> createState() => _PantallaRestablecerState();
}

class _PantallaRestablecerState extends State<PantallaRestablecer> {
  final _form = GlobalKey<FormState>();
  final _clave = TextEditingController();
  final _repite = TextEditingController();
  bool _ver = false, _enviando = false, _listo = false;
  String? _error;

  @override
  void dispose() {
    _clave.dispose();
    _repite.dispose();
    super.dispose();
  }

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await widget.dep.sesion.restablecerContrasena(widget.token!, _clave.text);
      setState(() => _listo = true);
    } on ErrorLms catch (e) {
      setState(() => _error = e.mensaje);
    } catch (_) {
      setState(() => _error = 'No pudimos conectar con el aula. Revisa tu conexión e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final sinToken = widget.token == null || widget.token!.isEmpty || widget.error != null;
    return _Tarjeta(children: [
      Semantics(header: true, child: Text('Elige tu contraseña nueva', textAlign: TextAlign.center, style: t.headlineSmall)),
      const SizedBox(height: Espacio.xl),
      if (sinToken) ...[
        const AvisoCuenta(
            tono: TonoInsignia.error, icono: Icons.link_off, texto: 'El enlace venció o ya se usó. Pide uno nuevo.'),
        const SizedBox(height: Espacio.xl),
        FilledButton(onPressed: () => context.go('/recuperar'), child: const Text('Pedir un enlace nuevo')),
      ] else if (_listo) ...[
        const AvisoCuenta(
            tono: TonoInsignia.exito,
            icono: Icons.check_circle_outline,
            texto: 'Listo, ya tienes tu contraseña nueva. Por seguridad cerramos tus sesiones abiertas.'),
        const SizedBox(height: Espacio.xl),
        FilledButton(onPressed: () => context.go('/ingresar'), child: const Text('Ingresar')),
      ] else
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextFormField(
                controller: _clave,
                obscureText: !_ver,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: 'Contraseña nueva',
                  helperText: 'Al menos 10 caracteres. Una frase es más fácil de recordar.',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _ver ? 'Ocultar contraseña' : 'Mostrar contraseña',
                    icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _ver = !_ver),
                  ),
                ),
                validator: (v) => (v ?? '').length < 10 ? 'Usa al menos 10 caracteres' : null,
              ),
              const SizedBox(height: Espacio.l),
              TextFormField(
                controller: _repite,
                obscureText: !_ver,
                autofillHints: const [AutofillHints.newPassword],
                onFieldSubmitted: (_) => _enviar(),
                decoration: const InputDecoration(labelText: 'Repite la contraseña', prefixIcon: Icon(Icons.lock_outline)),
                validator: (v) => v != _clave.text ? 'Las dos contraseñas no coinciden' : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: Espacio.m),
                AvisoCuenta(tono: TonoInsignia.error, icono: Icons.error_outline, texto: _error!),
              ],
              const SizedBox(height: Espacio.xl),
              FilledButton(
                onPressed: _enviando ? null : _enviar,
                child: _enviando
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : const Text('Guardar contraseña'),
              ),
            ]),
          ),
        ),
    ]);
  }
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ListView(children: [
        Contenido(
          anchoMax: 480,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(Espacio.xxl),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: LogoCartec(alto: 56)),
                const SizedBox(height: Espacio.l),
                ...children,
              ]),
            ),
          ),
        ),
      ]);
}
