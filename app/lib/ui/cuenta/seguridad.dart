import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import '../publico/ingreso.dart' show AvisoCuenta;

/// Seguridad de la cuenta: doble factor con app autenticadora.
///
/// Obligatorio para admin (la base no deja administrar sin él), opcional
/// para los demás. Tres pasos: contraseña → QR y códigos de respaldo →
/// primer código de la app. El QR y los códigos se ven UNA sola vez.
class PantallaSeguridad extends StatefulWidget {
  const PantallaSeguridad({super.key, required this.dep, this.volver});
  final Dependencias dep;
  final String? volver;
  @override
  State<PantallaSeguridad> createState() => _PantallaSeguridadState();
}

enum _Paso { contrasena, escanear, listo }

class _PantallaSeguridadState extends State<PantallaSeguridad> {
  final _clave = TextEditingController();
  final _codigo = TextEditingController();
  _Paso _paso = _Paso.contrasena;
  ActivacionDobleFactor? _activacion;
  List<String>? _codigosNuevos;
  ActivacionDobleFactor? _qrOtraVez;
  bool _guardados = false, _enviando = false, _ver = false;
  String? _error;

  @override
  void dispose() {
    _clave.dispose();
    _codigo.dispose();
    super.dispose();
  }

  /// Solo rutas internas (evita "open redirect").
  String? get _volver {
    final v = widget.volver;
    return (v != null && v.startsWith('/') && !v.startsWith('//')) ? v : null;
  }

  Future<void> _correr(Future<void> Function() accion) async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await accion();
    } on ErrorLms catch (e) {
      setState(() => _error = e.codigo == 'CREDENCIALES_INVALIDAS' ? 'La contraseña no es correcta.' : e.mensaje);
    } catch (_) {
      setState(() => _error = 'No pudimos conectar con el aula. Revisa tu conexión e intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _empezar() => _correr(() async {
        final a = await widget.dep.sesion.activarDobleFactor(_clave.text);
        _clave.clear();
        setState(() {
          _activacion = a;
          _paso = _Paso.escanear;
        });
      });

  Future<void> _confirmar() => _correr(() async {
        await widget.dep.sesion.confirmarDobleFactor(_codigo.text.replaceAll(RegExp(r'\s'), ''));
        await widget.dep.perfil.recargar();
        setState(() {
          _activacion = null; // el QR ya no se vuelve a mostrar
          _paso = _Paso.listo;
        });
      });

  Future<void> _regenerar() => _correr(() async {
        final c = await widget.dep.sesion.nuevosCodigosRespaldo(_clave.text);
        _clave.clear();
        setState(() => _codigosNuevos = c);
      });

  Future<void> _verQr() => _correr(() async {
        final a = await widget.dep.sesion.qrDobleFactor(_clave.text);
        _clave.clear();
        setState(() => _qrOtraVez = a);
      });

  Widget _qr(ActivacionDobleFactor a) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Container(
            color: Colors.white,
            padding: const EdgeInsets.all(Espacio.m),
            child: QrImageView(data: a.uri, size: 220, semanticsLabel: 'Código QR para tu app autenticadora'),
          ),
        ),
        if (a.clave != null) ...[
          const SizedBox(height: Espacio.s),
          const Text('¿No puedes escanear? En la app elige "ingresar clave" y escribe:', textAlign: TextAlign.center),
          SelectableText(a.clave!,
              textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1)),
        ],
      ]);

  Widget _campoClave(String etiqueta, VoidCallback alEnviar) => TextField(
        controller: _clave,
        obscureText: !_ver,
        autofillHints: const [AutofillHints.password],
        decoration: InputDecoration(
          labelText: etiqueta,
          suffixIcon: IconButton(
            tooltip: _ver ? 'Ocultar' : 'Mostrar',
            icon: Icon(_ver ? Icons.visibility_off_outlined : Icons.visibility_outlined),
            onPressed: () => setState(() => _ver = !_ver),
          ),
        ),
        onSubmitted: (_) => _enviando ? null : alEnviar(),
      );

  Widget _boton(String texto, VoidCallback? accion) => FilledButton(
        onPressed: _enviando ? null : accion,
        child: _enviando ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(texto),
      );

  Widget get _aviso => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: Espacio.m),
          child: Semantics(liveRegion: true, child: AvisoCuenta(tono: TonoInsignia.error, icono: Icons.error_outline, texto: _error!)),
        );

  Widget _codigos(List<String> codigos) => Container(
        padding: const EdgeInsets.all(Espacio.m),
        decoration: BoxDecoration(color: ColoresCartec.crema, borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: Espacio.l, runSpacing: Espacio.s, children: [
            for (final c in codigos)
              SelectableText(c, style: const TextStyle(fontFamily: 'monospace', fontSize: 16, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: Espacio.s),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: codigos.join('\n')));
                if (mounted) avisar(context, 'Copiaste los ${codigos.length} códigos.', exito: true);
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copiar todos'),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final perfil = widget.dep.perfil;
    final activo = perfil.contexto?.dobleFactor == true;
    return ListView(children: [
      Contenido(
        anchoMax: 640,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(Espacio.xxl),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Semantics(header: true, child: Text('Seguridad de tu cuenta', style: t.headlineSmall)),
              const SizedBox(height: Espacio.s),
              const Text('Con el doble factor, para entrar necesitas tu contraseña y un código de 6 dígitos que cambia cada 30 segundos en tu celular. '
                  'Si alguien roba tu contraseña, igual no puede entrar.'),
              if (perfil.faltaDobleFactor) ...[
                const SizedBox(height: Espacio.l),
                const AvisoCuenta(
                  tono: TonoInsignia.aviso,
                  icono: Icons.admin_panel_settings_outlined,
                  texto: 'Como eres admin, la academia te pide el doble factor. Actívalo para volver a usar el Dashboard y la Institución.',
                ),
              ],
              const SizedBox(height: Espacio.xl),
              ..._contenido(t, activo),
            ]),
          ),
        ),
      ),
    ]);
  }

  List<Widget> _contenido(TextTheme t, bool activo) {
    if (_paso == _Paso.listo) {
      final volver = _volver;
      return [
        const AvisoCuenta(
            tono: TonoInsignia.exito,
            icono: Icons.verified_user_outlined,
            texto: 'Listo: el doble factor quedó activo. Desde ahora, al entrar te pediremos el código de tu app.'),
        const SizedBox(height: Espacio.l),
        _boton(volver == null ? 'Ir a mi aprendizaje' : 'Continuar', () => context.go(volver ?? '/mi-aprendizaje')),
      ];
    }
    if (activo && _paso == _Paso.contrasena) {
      return [
        const Insignia('Doble factor activo', tono: TonoInsignia.exito, icono: Icons.verified_user_outlined),
        const SizedBox(height: Espacio.l),
        Text('Códigos de respaldo', style: t.titleMedium),
        const SizedBox(height: Espacio.xs),
        const Text('Si los perdiste o ya usaste varios, crea 10 nuevos. Los anteriores dejan de servir.'),
        const SizedBox(height: Espacio.m),
        if (_codigosNuevos != null) ...[
          _codigos(_codigosNuevos!),
          const SizedBox(height: Espacio.s),
          const Text('Guárdalos fuera del celular: en papel o en tu gestor de contraseñas.',
              style: TextStyle(color: ColoresCartec.gris)),
        ] else if (_qrOtraVez != null) ...[
          const Text('Escanéalo con la app del celular nuevo. El código de la app vieja sigue sirviendo igual.'),
          const SizedBox(height: Espacio.m),
          _qr(_qrOtraVez!),
        ] else ...[
          const Text('¿Cambiaste de celular? Con tu contraseña puedes ver el QR otra vez y escanearlo en el nuevo.',
              style: TextStyle(color: ColoresCartec.gris)),
          const SizedBox(height: Espacio.m),
          _campoClave('Tu contraseña', _regenerar),
          _aviso,
          const SizedBox(height: Espacio.m),
          Wrap(spacing: Espacio.m, runSpacing: Espacio.s, children: [
            _boton('Crear códigos nuevos', _regenerar),
            OutlinedButton(onPressed: _enviando ? null : _verQr, child: const Text('Ver el QR para un celular nuevo')),
          ]),
        ],
      ];
    }
    if (_paso == _Paso.contrasena) {
      return [
        Text('1. Confirma que eres tú', style: t.titleMedium),
        const SizedBox(height: Espacio.xs),
        const Text('Necesitas una app autenticadora gratuita en tu celular, por ejemplo Google Authenticator o Microsoft Authenticator.'),
        const SizedBox(height: Espacio.m),
        _campoClave('Tu contraseña', _empezar),
        _aviso,
        const SizedBox(height: Espacio.m),
        _boton('Continuar', _empezar),
      ];
    }
    final a = _activacion!;
    return [
      Text('2. Escanea el código con tu app', style: t.titleMedium),
      const SizedBox(height: Espacio.m),
      _qr(a),
      const SizedBox(height: Espacio.xl),
      Text('3. Guarda tus códigos de respaldo', style: t.titleMedium),
      const SizedBox(height: Espacio.xs),
      const Text('Cada uno sirve una vez para entrar si pierdes el celular. Es la única vez que los verás: guárdalos en papel o en tu gestor de contraseñas.'),
      const SizedBox(height: Espacio.m),
      _codigos(a.codigosRespaldo),
      CheckboxListTile(
        value: _guardados,
        onChanged: (v) => setState(() => _guardados = v ?? false),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text('Ya guardé mis códigos de respaldo'),
      ),
      const SizedBox(height: Espacio.l),
      Text('4. Escribe el código que muestra tu app', style: t.titleMedium),
      const SizedBox(height: Espacio.s),
      TextField(
        controller: _codigo,
        autofillHints: const [AutofillHints.oneTimeCode],
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Código de 6 dígitos'),
        onSubmitted: (_) => (_enviando || !_guardados) ? null : _confirmar(),
      ),
      _aviso,
      const SizedBox(height: Espacio.m),
      _boton('Activar doble factor', _guardados ? _confirmar : null),
    ];
  }
}
