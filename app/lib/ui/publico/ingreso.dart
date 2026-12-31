import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInput;
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/piezas.dart';

/// Ingreso y registro en una sola pantalla.
/// * Autocompletar del navegador / gestor de contraseñas (AutofillGroup).
/// * El error se muestra junto al formulario, no solo en un aviso fugaz.
/// * "Recordarme" decide si la sesión sobrevive al cerrar el navegador.
class PantallaIngreso extends StatefulWidget {
  const PantallaIngreso({super.key, required this.dep, this.volver, this.registro = false});
  final Dependencias dep;
  final String? volver;
  final bool registro;
  @override
  State<PantallaIngreso> createState() => _PantallaIngresoState();
}

class _PantallaIngresoState extends State<PantallaIngreso> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _email = TextEditingController();
  final _clave = TextEditingController();
  late bool _registro = widget.registro;
  bool _ver = false, _enviando = false, _recordar = false;
  String? _error;

  @override
  void dispose() {
    _nombre.dispose();
    _email.dispose();
    _clave.dispose();
    super.dispose();
  }

  /// Solo volvemos a rutas internas de la app (evita "open redirect").
  String get _destino {
    final v = widget.volver;
    return (v != null && v.startsWith('/') && !v.startsWith('//')) ? v : '/mi-aprendizaje';
  }

  Future<void> _enviar() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final s = widget.dep.sesion;
      if (_registro) {
        await s.registrar(_nombre.text, _email.text, _clave.text, recordar: _recordar);
      } else {
        await s.ingresar(_email.text, _clave.text, recordar: _recordar);
      }
      TextInput.finishAutofillContext();
      if (mounted) context.go(_destino);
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
    return ListView(children: [
      Contenido(
        anchoMax: 480,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(Espacio.xxl),
            child: Form(
              key: _form,
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Center(child: LogoCartec(alto: 72)),
                  const SizedBox(height: Espacio.l),
                  Semantics(
                    header: true,
                    child: Text(_registro ? 'Crea tu cuenta' : 'Entra al aula',
                        textAlign: TextAlign.center, style: t.headlineSmall),
                  ),
                  const SizedBox(height: Espacio.xs),
                  Text(_registro ? 'Es gratis y toma un minuto.' : 'Qué bueno verte de nuevo.',
                      textAlign: TextAlign.center, style: const TextStyle(color: ColoresCartec.gris)),
                  const SizedBox(height: Espacio.xl),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Ingresar')),
                      ButtonSegment(value: true, label: Text('Crear cuenta')),
                    ],
                    selected: {_registro},
                    onSelectionChanged: (v) => setState(() {
                      _registro = v.first;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: Espacio.xl),
                  if (_registro) ...[
                    TextFormField(
                      controller: _nombre,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.name],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: 'Nombre y apellido', prefixIcon: Icon(Icons.person_outline)),
                      validator: (v) => (v ?? '').trim().length < 2 ? 'Escribe tu nombre' : null,
                    ),
                    const SizedBox(height: Espacio.l),
                  ],
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Correo', prefixIcon: Icon(Icons.mail_outline)),
                    validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim())
                        ? null
                        : 'Escribe un correo válido',
                  ),
                  const SizedBox(height: Espacio.l),
                  TextFormField(
                    controller: _clave,
                    obscureText: !_ver,
                    autofillHints: [_registro ? AutofillHints.newPassword : AutofillHints.password],
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _enviar(),
                    decoration: InputDecoration(
                      labelText: 'Contraseña',
                      helperText: _registro ? 'Al menos 10 caracteres. Una frase es más fácil de recordar.' : null,
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _ver ? 'Ocultar contraseña' : 'Mostrar contraseña',
                        icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setState(() => _ver = !_ver),
                      ),
                    ),
                    validator: (v) {
                      final c = v ?? '';
                      if (c.isEmpty) return 'Escribe tu contraseña';
                      if (_registro && c.length < 10) return 'Usa al menos 10 caracteres';
                      return null;
                    },
                  ),
                  if (kIsWeb) ...[
                    const SizedBox(height: Espacio.s),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _recordar,
                      onChanged: (v) => setState(() => _recordar = v ?? false),
                      title: const Text('Recordarme en este dispositivo'),
                      subtitle: const Text('No lo marques en una computadora compartida.'),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: Espacio.m),
                    Semantics(
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(Espacio.m),
                        decoration: BoxDecoration(color: ColoresCartec.errorFondo, borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          const Icon(Icons.error_outline, color: ColoresCartec.error),
                          const SizedBox(width: Espacio.s),
                          Expanded(child: Text(_error!, style: const TextStyle(color: ColoresCartec.error))),
                        ]),
                      ),
                    ),
                  ],
                  const SizedBox(height: Espacio.xl),
                  FilledButton(
                    onPressed: _enviando ? null : _enviar,
                    child: _enviando
                        ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : Text(_registro ? 'Crear mi cuenta' : 'Ingresar'),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
