import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';

/// Ingreso y registro en una sola pantalla.
class PantallaIngreso extends StatefulWidget {
  const PantallaIngreso({super.key, required this.sesion, this.volver, this.registro = false});
  final SesionControlador sesion;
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
  bool _ocupado = false;

  @override
  void dispose() {
    _nombre.dispose();
    _email.dispose();
    _clave.dispose();
    super.dispose();
  }

  /// Solo se permite volver a rutas internas ("/..."), nunca a otra web
  /// (evita redirecciones abiertas que se usan en phishing).
  String get _destino {
    final v = widget.volver;
    return (v != null && v.startsWith('/') && !v.startsWith('//')) ? v : '/mi-aprendizaje';
  }

  Future<void> _enviar() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _ocupado = true);
    try {
      if (_registro) {
        await widget.sesion.registrar(_nombre.text.trim(), _email.text.trim(), _clave.text);
      } else {
        await widget.sesion.ingresar(_email.text.trim(), _clave.text);
      }
      if (mounted) context.go(_destino);
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BarraCartec(sesion: widget.sesion),
        body: ListView(children: [
          Contenido(
            anchoMax: 440,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _form,
                  child: AutofillGroup(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Image.asset('assets/logo_icono.jpg', height: 96),
                      const SizedBox(height: 12),
                      Text(_registro ? 'Crea tu cuenta' : 'Entra al aula',
                          textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 20),
                      if (_registro) ...[
                        TextFormField(
                          controller: _nombre,
                          autofillHints: const [AutofillHints.name],
                          decoration: const InputDecoration(labelText: 'Nombre y apellido'),
                          validator: (v) => (v ?? '').trim().length < 2 ? 'Escribe tu nombre' : null,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'Correo'),
                        validator: (v) => (v ?? '').contains('@') ? null : 'Escribe un correo válido',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _clave,
                        obscureText: true,
                        autofillHints: [_registro ? AutofillHints.newPassword : AutofillHints.password],
                        decoration: InputDecoration(
                            labelText: 'Contraseña', helperText: _registro ? 'Mínimo 10 caracteres. Una frase es ideal.' : null),
                        validator: (v) => _registro && (v ?? '').length < 10 ? 'Usa al menos 10 caracteres' : null,
                        onFieldSubmitted: (_) => _enviar(),
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _ocupado ? null : _enviar,
                        child: Text(_ocupado ? 'Un momento...' : (_registro ? 'Crear cuenta' : 'Entrar')),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => setState(() => _registro = !_registro),
                        child: Text(_registro ? 'Ya tengo cuenta' : 'Soy nuevo: crear cuenta',
                            style: const TextStyle(color: ColoresCartec.azulMarino)),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
      );
}
