import 'dart:async';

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
/// * Cada estado de la cuenta tiene su propia vista, con qué pasa y qué
///   hacer: "Revisa tu correo", "Tu solicitud está en revisión", "Tu
///   suscripción venció"... Nunca un error genérico.
class PantallaIngreso extends StatefulWidget {
  const PantallaIngreso(
      {super.key, required this.dep, this.volver, this.registro = false, this.verificado = false, this.errorEnlace});
  final Dependencias dep;
  final String? volver;
  final bool registro;

  /// Volvió del enlace de verificación (?verificado=1).
  final bool verificado;

  /// El enlace venció o ya se usó (?error=...).
  final String? errorEnlace;
  @override
  State<PantallaIngreso> createState() => _PantallaIngresoState();
}

enum _Vista { formulario, revisaCorreo, sinAcceso, segundoPaso }

class _PantallaIngresoState extends State<PantallaIngreso> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _email = TextEditingController();
  final _clave = TextEditingController();
  late bool _registro = widget.registro;
  bool _ver = false, _enviando = false, _recordar = false, _correoRegistrado = false;
  String? _error;
  _Vista _vista = _Vista.formulario;
  String _mensajeVista = '';

  // Reenviar el enlace: solo después de ingresar con la contraseña correcta
  // (la API lo vuelve a comprobar). Tras el registro NO hay botón: ahí no
  // sabemos si el correo es de la academia y no gastamos nada por él.
  // Auth manda como mucho uno por minuto.
  Timer? _reloj;
  int _espera = 0;
  String? _avisoReenvio;
  String? _claveReenvio;

  // Doble factor: la contraseña ya fue correcta; falta el código.
  final _codigo = TextEditingController();
  String? _desafio;

  @override
  void dispose() {
    _reloj?.cancel();
    _nombre.dispose();
    _email.dispose();
    _clave.dispose();
    _codigo.dispose();
    super.dispose();
  }

  void _mostrar(_Vista v, String mensaje) => setState(() {
        _vista = v;
        _mensajeVista = mensaje;
        _error = null;
        _avisoReenvio = null;
        _claveReenvio = null;
      });

  void _esperar(int segundos) {
    _reloj?.cancel();
    setState(() => _espera = segundos);
    _reloj = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _espera--);
      if (_espera <= 0) t.cancel();
    });
  }

  Future<void> _reenviar() async {
    setState(() => _avisoReenvio = null);
    try {
      final m = await widget.dep.sesion.reenviarVerificacion(_email.text, _claveReenvio!);
      setState(() => _avisoReenvio = m);
      _esperar(60);
    } on ErrorLms catch (e) {
      setState(() => _avisoReenvio = e.mensaje);
      if (e.estado == 429) _esperar(60);
    } catch (_) {
      setState(() => _avisoReenvio = 'No pudimos conectar. Intenta de nuevo.');
    }
  }

  void _volverAlFormulario({bool ingresar = true}) => setState(() {
        _vista = _Vista.formulario;
        _registro = !ingresar;
        _error = null;
        _clave.clear();
      });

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
      _correoRegistrado = false;
    });
    try {
      final s = widget.dep.sesion;
      if (_registro) {
        final verificar = await s.registrar(_nombre.text, _email.text, _clave.text, recordar: _recordar);
        if (verificar) {
          TextInput.finishAutofillContext();
          _mostrar(_Vista.revisaCorreo,
              'Si la academia registró ${_email.text.trim()}, te enviamos un enlace. Ábrelo para activar tu cuenta y después ingresa aquí. '
              'Si no te llega en unos minutos, pide a la academia que registre tu correo (se hace después de tu pago).');
          return;
        }
      } else {
        final desafio = await s.ingresar(_email.text, _clave.text, recordar: _recordar);
        if (desafio != null) {
          TextInput.finishAutofillContext();
          _codigo.clear();
          setState(() {
            _desafio = desafio;
            _vista = _Vista.segundoPaso;
            _error = null;
          });
          return;
        }
      }
      TextInput.finishAutofillContext();
      if (mounted) context.go(_destino);
    } on ErrorLms catch (e) {
      switch (e.codigo) {
        case 'CORREO_SIN_VERIFICAR':
          final clave = _clave.text;
          _mostrar(_Vista.revisaCorreo,
              'Tu correo todavía no está verificado. Abre el enlace que te enviamos a ${_email.text.trim()} al crear tu cuenta, o pide uno nuevo.');
          setState(() => _claveReenvio = clave);
        case 'ACCESO_NO_AUTORIZADO' || 'ACCESO_REVOCADO' || 'SUSCRIPCION_VENCIDA':
          _mostrar(_Vista.sinAcceso, e.mensaje);
        case 'CORREO_REGISTRADO':
          setState(() {
            _error = e.mensaje;
            _correoRegistrado = true;
          });
        default:
          setState(() => _error = e.mensaje);
      }
    } catch (_) {
      setState(() => _error = 'No pudimos conectar con el aula. Revisa tu conexión e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _enviarCodigo() async {
    final codigo = _codigo.text.replaceAll(RegExp(r'\s'), '');
    if (codigo.length < 6) {
      setState(() => _error = 'Escribe los 6 dígitos que muestra tu app, o un código de respaldo.');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await widget.dep.sesion.segundoPaso(_desafio!, codigo, recordar: _recordar);
      if (mounted) context.go(_destino);
    } on ErrorLms catch (e) {
      switch (e.codigo) {
        case 'SEGUNDO_PASO_VENCIDO':
          _volverAlFormulario();
          setState(() => _error = e.mensaje);
        case 'ACCESO_NO_AUTORIZADO' || 'ACCESO_REVOCADO' || 'SUSCRIPCION_VENCIDA':
          _mostrar(_Vista.sinAcceso, e.mensaje);
        default:
          setState(() => _error = e.mensaje);
      }
    } catch (_) {
      setState(() => _error = 'No pudimos conectar con el aula. Revisa tu conexión e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Segundo paso: el código de la app autenticadora o uno de respaldo.
  Widget _vistaSegundoPaso(TextTheme t) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Center(child: LogoCartec(alto: 56)),
        const SizedBox(height: Espacio.l),
        const Icon(Icons.phonelink_lock_outlined, size: 48, color: ColoresCartec.azulMarino),
        const SizedBox(height: Espacio.m),
        Semantics(header: true, child: Text('Código de tu app', textAlign: TextAlign.center, style: t.headlineSmall)),
        const SizedBox(height: Espacio.s),
        const Text('Abre tu app autenticadora (Google Authenticator, Microsoft Authenticator…) y escribe el código de '
            '"CARTEC Aula Virtual". Si no tienes el celular, usa uno de tus códigos de respaldo.',
            textAlign: TextAlign.center, style: TextStyle(color: ColoresCartec.gris)),
        const SizedBox(height: Espacio.l),
        TextField(
          controller: _codigo,
          autofocus: true,
          autofillHints: const [AutofillHints.oneTimeCode],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, letterSpacing: 4, fontWeight: FontWeight.w700),
          decoration: const InputDecoration(labelText: 'Código', hintText: '123456'),
          onSubmitted: (_) => _enviando ? null : _enviarCodigo(),
        ),
        if (_error != null) ...[
          const SizedBox(height: Espacio.m),
          Semantics(liveRegion: true, child: AvisoCuenta(tono: TonoInsignia.error, icono: Icons.error_outline, texto: _error!)),
        ],
        const SizedBox(height: Espacio.l),
        FilledButton(
          onPressed: _enviando ? null : _enviarCodigo,
          child: _enviando
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Entrar'),
        ),
        const SizedBox(height: Espacio.s),
        TextButton(onPressed: () => _volverAlFormulario(), child: const Text('Volver')),
        const SizedBox(height: Espacio.s),
        const Text('¿Perdiste el celular y tus códigos de respaldo? Pide a otro admin de la academia que te ayude a recuperar la cuenta.',
            textAlign: TextAlign.center, style: TextStyle(color: ColoresCartec.gris, fontSize: 13)),
      ]);

  void _irARecuperar() => context.go(Uri(path: '/recuperar', queryParameters: {
        if (_email.text.trim().isNotEmpty) 'email': _email.text.trim(),
      }).toString());

  /// Vistas de estado: qué pasa con la cuenta y qué puede hacer la persona.
  Widget _vistaEstado(TextTheme t) {
    final (icono, color, titulo) = switch (_vista) {
      _Vista.revisaCorreo => (Icons.mark_email_unread_outlined, ColoresCartec.azulMarino, 'Verifica tu correo'),
      _ => (Icons.lock_clock_outlined, ColoresCartec.error, 'No tienes acceso por ahora'),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Center(child: LogoCartec(alto: 56)),
      const SizedBox(height: Espacio.l),
      Icon(icono, size: 48, color: color),
      const SizedBox(height: Espacio.m),
      Semantics(header: true, child: Text(titulo, textAlign: TextAlign.center, style: t.headlineSmall)),
      const SizedBox(height: Espacio.m),
      Semantics(liveRegion: true, child: Text(_mensajeVista, textAlign: TextAlign.center, style: t.bodyLarge)),
      if (_vista == _Vista.revisaCorreo) ...[
        const SizedBox(height: Espacio.m),
        const Text('El correo llega de "CARTEC Aula Virtual". Si no lo ves en unos minutos, revisa la carpeta de spam o promociones.',
            textAlign: TextAlign.center, style: TextStyle(color: ColoresCartec.gris)),
        const SizedBox(height: Espacio.xl),
        if (_claveReenvio != null)
          OutlinedButton.icon(
            onPressed: _espera > 0 ? null : _reenviar,
            icon: const Icon(Icons.refresh),
            label: Text(_espera > 0 ? 'Puedes reenviarlo en $_espera s' : 'Reenviar el enlace'),
          )
        else
          const Text('¿No te llegó? Cuando la academia haya registrado tu correo, ingresa con tu correo y contraseña: ahí podrás pedir otro enlace.',
              textAlign: TextAlign.center, style: TextStyle(color: ColoresCartec.gris)),
        if (_avisoReenvio != null) ...[
          const SizedBox(height: Espacio.s),
          Text(_avisoReenvio!, textAlign: TextAlign.center, style: const TextStyle(color: ColoresCartec.gris)),
        ],
        const SizedBox(height: Espacio.m),
        FilledButton(onPressed: () => _volverAlFormulario(), child: const Text('Ya lo verifiqué: ingresar')),
      ] else ...[
        const SizedBox(height: Espacio.xl),
        FilledButton(onPressed: () => _volverAlFormulario(), child: const Text('Volver')),
      ],
    ]);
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
            child: _vista == _Vista.segundoPaso
                ? _vistaSegundoPaso(t)
                : _vista != _Vista.formulario
                ? _vistaEstado(t)
                : Form(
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
                  Text(_registro ? 'Usa el correo que registraste en la academia al pagar.' : 'Qué bueno verte de nuevo.',
                      textAlign: TextAlign.center, style: const TextStyle(color: ColoresCartec.gris)),
                  if (widget.verificado) ...[
                    const SizedBox(height: Espacio.l),
                    const AvisoCuenta(
                        tono: TonoInsignia.exito,
                        icono: Icons.mark_email_read_outlined,
                        texto: 'Tu correo quedó verificado. Ya puedes ingresar.'),
                  ] else if (widget.errorEnlace != null) ...[
                    const SizedBox(height: Espacio.l),
                    const AvisoCuenta(
                        tono: TonoInsignia.error,
                        icono: Icons.link_off,
                        texto: 'El enlace venció o ya se usó. Ingresa con tu correo y te mandamos uno nuevo.'),
                  ],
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
                      _correoRegistrado = false;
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
                  if (!_registro)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(onPressed: _irARecuperar, child: const Text('¿Olvidaste tu contraseña?')),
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
                    if (_correoRegistrado)
                      Wrap(spacing: Espacio.s, children: [
                        TextButton.icon(
                            onPressed: () => _volverAlFormulario(),
                            icon: const Icon(Icons.login),
                            label: const Text('Ingresar con este correo')),
                        TextButton.icon(
                            onPressed: _irARecuperar, icon: const Icon(Icons.key), label: const Text('Recuperar contraseña')),
                      ]),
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

/// Aviso de una línea con ícono (verificado, enlace vencido...).
class AvisoCuenta extends StatelessWidget {
  const AvisoCuenta({super.key, required this.texto, required this.icono, this.tono = TonoInsignia.neutro});
  final String texto;
  final IconData icono;
  final TonoInsignia tono;

  @override
  Widget build(BuildContext context) {
    final (fondo, frente) = switch (tono) {
      TonoInsignia.exito => (ColoresCartec.exitoFondo, ColoresCartec.exito),
      TonoInsignia.error => (ColoresCartec.errorFondo, ColoresCartec.error),
      TonoInsignia.aviso => (ColoresCartec.avisoFondo, ColoresCartec.aviso),
      _ => (ColoresCartec.cremaProfunda, ColoresCartec.azulMarino),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(Espacio.m),
        decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Icon(icono, color: frente),
          const SizedBox(width: Espacio.s),
          Expanded(child: Text(texto, style: TextStyle(color: frente, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }
}
