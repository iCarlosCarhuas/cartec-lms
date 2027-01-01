import 'dart:convert';

import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'falsos.dart';

/// La API falsa del login: responde según la ruta.
http.Client _api(Map<String, (int, Map<String, dynamic>)> respuestas, List<String> pedidos) => MockClient((r) async {
      pedidos.add('${r.url.path} ${r.body}');
      final (estado, cuerpo) = respuestas[r.url.path] ?? (404, {'error': 'NO_ENCONTRADO', 'mensaje': 'x'});
      return http.Response(jsonEncode(cuerpo), estado, headers: {'content-type': 'application/json; charset=utf-8'});
    });

Future<(Dependencias, RepoFalso)> _dep({String? sesion, MiContexto? contexto, http.Client? cliente}) async {
  final s = SesionControlador(almacen: AlmacenMemoria(sesion), cliente: cliente);
  await s.cargar();
  final repo = RepoFalso(contexto: contexto);
  final perfil = PerfilControlador(repo, s);
  if (s.conectado) await perfil.recargar();
  return (Dependencias(repo: repo, sesion: s, perfil: perfil, subidor: SubidorFalso()), repo);
}

Future<void> _abrir(WidgetTester t, Dependencias d, String ruta) async {
  t.view.physicalSize = const Size(1300, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(AulaCartec(dep: d));
  await t.pumpAndSettle();
  GoRouter.of(t.element(find.byType(Scaffold).first)).go(ruta);
  await t.pumpAndSettle();
}

Future<void> _escribir(WidgetTester t, String etiqueta, String texto) =>
    t.enterText(find.widgetWithText(TextFormField, etiqueta), texto);

void main() {
  testWidgets('crear cuenta: "Verifica tu correo" SIN botón de reenviar (no gasta nada por correos no aprobados)', (t) async {
    final pedidos = <String>[];
    final (d, _) = await _dep(
        cliente: _api({
      '/v1/auth/registro': (202, {'verificar_correo': true, 'mensaje': 'Te enviamos un enlace'}),
    }, pedidos));
    await _abrir(t, d, '/registro');
    await _escribir(t, 'Nombre y apellido', 'Carla Nueva');
    await _escribir(t, 'Correo', 'carla@correo.pe');
    await _escribir(t, 'Contraseña', 'una frase larga');
    await t.tap(find.text('Crear mi cuenta'));
    await t.pump();
    await t.pump();
    expect(find.text('Verifica tu correo'), findsOneWidget);
    expect(find.textContaining('carla@correo.pe'), findsOneWidget);
    expect(find.text('Reenviar el enlace'), findsNothing);
    expect(find.textContaining('Puedes reenviarlo'), findsNothing);
    expect(find.textContaining('ahí podrás pedir otro enlace'), findsOneWidget);
    expect(d.sesion.conectado, isFalse, reason: 'sin verificar no hay sesión');
    expect(pedidos.single, contains('"institucion":"cartec"'));
  });

  testWidgets('ingresar sin verificar: recién ahí aparece "Reenviar el enlace", con la contraseña y un minuto de espera', (t) async {
    final pedidos = <String>[];
    final (d, _) = await _dep(
        cliente: _api({
      '/v1/auth/ingreso': (403, {'error': 'CORREO_SIN_VERIFICAR', 'mensaje': 'Tu correo todavía no está verificado.'}),
      '/v1/auth/verificacion/reenviar': (202, {'ok': true, 'mensaje': 'Te enviamos un enlace nuevo.'}),
    }, pedidos));
    await _abrir(t, d, '/ingresar');
    await _escribir(t, 'Correo', 'carla@correo.pe');
    await _escribir(t, 'Contraseña', 'una frase larga');
    await t.tap(find.widgetWithText(FilledButton, 'Ingresar'));
    await t.pumpAndSettle();
    expect(find.text('Verifica tu correo'), findsOneWidget);
    expect(pedidos, hasLength(1), reason: 'ingresar no manda ningún correo por sí solo');
    await t.tap(find.text('Reenviar el enlace'));
    await t.pump();
    await t.pump();
    expect(pedidos.last, allOf(contains('"contrasena":"una frase larga"'), contains('"email":"carla@correo.pe"')));
    expect(find.text('Te enviamos un enlace nuevo.'), findsOneWidget);
    expect(find.textContaining('Puedes reenviarlo en'), findsOneWidget);
    await t.pump(const Duration(seconds: 61));
    await t.pump();
    expect(find.text('Reenviar el enlace'), findsOneWidget);
  });

  testWidgets('ingresar con un correo no autorizado: "No tienes acceso por ahora" y qué hacer', (t) async {
    final pedidos = <String>[];
    final (d, _) = await _dep(
        cliente: _api({
      '/v1/auth/ingreso': (403, {'error': 'ACCESO_NO_AUTORIZADO', 'mensaje': 'Ese correo no tiene acceso al aula. Si ya pagaste, pide a la academia que registre este correo.'}),
    }, pedidos));
    await _abrir(t, d, '/ingresar');
    await _escribir(t, 'Correo', 'carla@correo.pe');
    await _escribir(t, 'Contraseña', 'una frase larga');
    await t.tap(find.widgetWithText(FilledButton, 'Ingresar'));
    await t.pumpAndSettle();
    expect(find.text('No tienes acceso por ahora'), findsOneWidget);
    expect(find.textContaining('registre este correo'), findsOneWidget);
    expect(d.sesion.conectado, isFalse);
    expect(pedidos.single, contains('"institucion":"cartec"'), reason: 'la API revisa el acceso de esta academia');
  });

  testWidgets('correo ya registrado ofrece ingresar o recuperar la contraseña', (t) async {
    final (d, _) = await _dep(
        cliente: _api({
      '/v1/auth/registro': (409, {'error': 'CORREO_REGISTRADO', 'mensaje': 'Ese correo ya tiene una cuenta.'}),
    }, []));
    await _abrir(t, d, '/registro');
    await _escribir(t, 'Nombre y apellido', 'Carla Nueva');
    await _escribir(t, 'Correo', 'carla@correo.pe');
    await _escribir(t, 'Contraseña', 'una frase larga');
    await t.tap(find.text('Crear mi cuenta'));
    await t.pumpAndSettle();
    expect(find.text('Recuperar contraseña'), findsOneWidget);
    await t.tap(find.text('Recuperar contraseña'));
    await t.pumpAndSettle();
    expect(find.text('Recupera tu contraseña'), findsOneWidget);
    expect(find.text('carla@correo.pe'), findsOneWidget, reason: 'lleva el correo escrito');
  });

  testWidgets('al volver del enlace de verificación se ve el aviso', (t) async {
    final (d, _) = await _dep();
    await _abrir(t, d, '/ingresar?verificado=1');
    expect(find.text('Tu correo quedó verificado. Ya puedes ingresar.'), findsOneWidget);
  });

  testWidgets('restablecer sin token explica que el enlace venció', (t) async {
    final (d, _) = await _dep();
    await _abrir(t, d, '/restablecer');
    expect(find.text('El enlace venció o ya se usó. Pide uno nuevo.'), findsOneWidget);
  });

  testWidgets('admin da un acceso nuevo desde /cartec-dashboard con plan y pago', (t) async {
    final (d, repo) = await _dep(
      sesion: 's',
      contexto: const MiContexto(institucion: 'Academia CARTEC', roles: ['admin'], puedeEnsenar: true, esAdmin: true),
    );
    await _abrir(t, d, '/cartec-dashboard');
    expect(find.text('CARTEC Dashboard'), findsOneWidget);
    expect(find.text('Beto Ríos'), findsOneWidget);
    expect(find.text('Vence en 2 días'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Nuevo acceso'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'Correo con el que creará su cuenta'), 'Carla@Correo.pe');
    await t.enterText(find.widgetWithText(TextFormField, 'Nombre y apellido'), 'Carla Nueva');
    await t.tap(find.text('Continuar'));
    await t.pumpAndSettle();
    expect(find.text('Periodo de Carla Nueva'), findsOneWidget);
    await t.tap(find.text('Guardar acceso'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('autorizar:carla@correo.pe:Carla Nueva:yape:8000'), reason: 'toma el precio del plan');
    expect(find.textContaining('30/01/2027'), findsOneWidget);
  });

  testWidgets('admin busca por código y abre el perfil del alumno', (t) async {
    final (d, repo) = await _dep(
      sesion: 's',
      contexto: const MiContexto(institucion: 'Academia CARTEC', roles: ['admin'], puedeEnsenar: true, esAdmin: true),
    );
    await _abrir(t, d, '/cartec-dashboard');
    expect(find.text('CAR-2027-0007'), findsOneWidget, reason: 'el código se ve en la tarjeta');
    await t.enterText(find.widgetWithText(TextField, 'Buscar por código, correo o nombre'), 'car-2027-0007');
    await t.pumpAndSettle();
    expect(find.text('Beto Ríos'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Buscar por código, correo o nombre'), 'CAR-2027-9999');
    await t.pumpAndSettle();
    expect(find.text('Beto Ríos'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'Buscar por código, correo o nombre'), '0007');
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Perfil'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('perfil:a1'));
    expect(find.text('Cinemática'), findsOneWidget);
    expect(find.textContaining('4 de 10 lecciones'), findsOneWidget);
    expect(find.textContaining('12 veces'), findsOneWidget);
    expect(find.text('Periodos'), findsOneWidget);
    expect(find.text('Pagos'), findsWidgets);
  });

  testWidgets('el admin no puede quitarse su propio rol desde Miembros', (t) async {
    final (d, _) = await _dep(
      sesion: 's',
      contexto: const MiContexto(institucion: 'Academia CARTEC', roles: ['admin'], puedeEnsenar: true, esAdmin: true),
    );
    await _abrir(t, d, '/institucion');
    await t.tap(find.text('Miembros y roles'));
    await t.pumpAndSettle();
    expect(find.text('Carlos (tú)'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget, reason: 'su admin sale con candado, sin botón');
    expect(find.textContaining('Tu admin no se puede quitar'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'Admin'), findsOneWidget, reason: 'a la otra persona sí se le puede dar');
  });

  testWidgets('cuenta con doble factor: después de la contraseña pide el código de la app', (t) async {
    final pedidos = <String>[];
    final (d, _) = await _dep(
        cliente: _api({
      '/v1/auth/ingreso': (200, {'segundo_paso': true, 'desafio': 'tf=paso', 'metodos': ['app', 'respaldo']}),
      '/v1/auth/doble-factor': (200, {'sesion': 's2', 'acceso': 'jwt2', 'acceso_expira_en_seg': 840}),
    }, pedidos));
    await _abrir(t, d, '/ingresar');
    await _escribir(t, 'Correo', 'carlos@correo.pe');
    await _escribir(t, 'Contraseña', 'una frase larga');
    await t.tap(find.widgetWithText(FilledButton, 'Ingresar'));
    await t.pumpAndSettle();
    expect(find.text('Código de tu app'), findsOneWidget);
    expect(d.sesion.conectado, isFalse, reason: 'la contraseña sola no abre sesión');
    await t.enterText(find.widgetWithText(TextField, 'Código'), '123 456');
    await t.tap(find.widgetWithText(FilledButton, 'Entrar'));
    await t.pumpAndSettle();
    expect(d.sesion.conectado, isTrue);
    expect(pedidos.last, contains('"desafio":"tf=paso"'));
    expect(pedidos.last, contains('"codigo":"123456"'));
  });

  testWidgets('admin sin doble factor: el Dashboard lo lleva a activarlo con QR y códigos de respaldo', (t) async {
    final pedidos = <String>[];
    final (d, _) = await _dep(
      sesion: 's',
      contexto: const MiContexto(institucion: 'Academia CARTEC', roles: ['admin'], esAdmin: true, dobleFactor: false),
      cliente: _api({
        '/v1/auth/doble-factor/activar': (200, {
          'uri': 'otpauth://totp/CARTEC:carlos?secret=JBSWY3DPEHPK3PXP&issuer=CARTEC',
          'clave': 'JBSWY3DPEHPK3PXP',
          'codigos_respaldo': ['aaaa-1111', 'bbbb-2222'],
        }),
        '/v1/auth/doble-factor/confirmar': (200, {'activo': true, 'sesion': {'sesion': 's3', 'acceso': 'jwt3', 'acceso_expira_en_seg': 840}}),
      }, pedidos),
    );
    await _abrir(t, d, '/cartec-dashboard');
    expect(find.text('Seguridad de tu cuenta'), findsOneWidget, reason: 'sin doble factor no entra al Dashboard');
    expect(find.textContaining('Como eres admin'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Tu contraseña'), 'una frase larga');
    await t.tap(find.widgetWithText(FilledButton, 'Continuar'));
    await t.pumpAndSettle();
    expect(find.text('JBSWY3DPEHPK3PXP'), findsOneWidget, reason: 'clave para escribir a mano');
    expect(find.text('aaaa-1111'), findsOneWidget);
    final activar = find.widgetWithText(FilledButton, 'Activar doble factor');
    expect(t.widget<FilledButton>(activar).onPressed, isNull, reason: 'primero confirma que guardó los códigos');
    await t.ensureVisible(find.byType(Checkbox));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox));
    await t.enterText(find.widgetWithText(TextField, 'Código de 6 dígitos'), '654321');
    await t.pump();
    await t.ensureVisible(activar);
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(activar).onPressed, isNotNull, reason: 'con la casilla marcada');
    await t.tap(activar);
    await t.pumpAndSettle();
    expect(find.textContaining('el doble factor quedó activo'), findsOneWidget);
    expect(pedidos.where((p) => p.contains('doble-factor/confirmar')).single, contains('"codigo":"654321"'));
  });

  testWidgets('un docente que escribe /cartec-dashboard vuelve al inicio', (t) async {
    final (d, repo) = await _dep(
      sesion: 's',
      contexto: const MiContexto(institucion: 'Academia CARTEC', roles: ['docente'], puedeEnsenar: true),
    );
    await _abrir(t, d, '/cartec-dashboard');
    expect(find.text('CARTEC Dashboard'), findsNothing);
    expect(find.text('Dashboard'), findsNothing, reason: 'tampoco está en el menú');
    expect(repo.llamadas, isNot(contains('autorizados')));
  });

  testWidgets('alumno con la suscripción por vencer ve el aviso', (t) async {
    final en3dias = DateTime.now().add(const Duration(days: 3));
    final iso = '${en3dias.year}-${en3dias.month.toString().padLeft(2, '0')}-${en3dias.day.toString().padLeft(2, '0')}';
    final (d, _) = await _dep(
      sesion: 's',
      contexto: MiContexto(institucion: 'Academia CARTEC', roles: const ['alumno'], accesoVence: iso),
    );
    await _abrir(t, d, '/');
    expect(find.textContaining('Tu suscripción vence en 3 días'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing, reason: 'el alumno no ve el dashboard');
  });
}
