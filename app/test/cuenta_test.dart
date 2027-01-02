import 'dart:convert';

import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/cuenta.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'falsos.dart';

/// API de Auth falsa: sesiones abiertas, cerrar y cambiar contraseña.
http.Client _auth(List<String> pedidos) => MockClient((r) async {
      pedidos.add('${r.url.path} ${r.body}');
      final cuerpo = switch (r.url.path) {
        '/v1/auth/sesiones' => [
            {'id': 's1', 'dispositivo': 'Chrome en Windows', 'creada': '2027-01-02T10:00:00Z', 'ultima': '2027-01-02T16:00:00Z', 'actual': true},
            {'id': 's2', 'dispositivo': 'Safari en iPhone o iPad', 'creada': '2026-12-30T10:00:00Z', 'ultima': '2027-01-01T20:00:00Z', 'actual': false},
          ],
        '/v1/auth/contrasena/cambiar' => (jsonDecode(r.body) as Map)['actual'] == 'mala-clave-123'
            ? {'error': 'CREDENCIALES_INVALIDAS', 'mensaje': 'x'}
            : {'ok': true, 'sesion': null},
        _ => null,
      };
      final estado = (cuerpo is Map && cuerpo['error'] != null) ? 401 : (cuerpo == null ? 204 : 200);
      return http.Response(cuerpo == null ? '' : jsonEncode(cuerpo), estado, headers: {'content-type': 'application/json; charset=utf-8'});
    });

Future<(Dependencias, RepoFalso, List<String>)> _dep({bool admin = false}) async {
  final pedidos = <String>[];
  final s = SesionControlador(almacen: AlmacenMemoria('s'), cliente: _auth(pedidos));
  await s.cargar();
  final repo = RepoFalso(
    contexto: MiContexto(
      institucion: 'Academia CARTEC',
      nombre: 'Ana Alumna',
      roles: admin ? const ['admin'] : const ['alumno'],
      puedeEnsenar: admin,
      esAdmin: admin,
      dobleFactor: admin ? true : null,
    ),
  );
  final perfil = PerfilControlador(repo, s);
  await perfil.recargar();
  return (Dependencias(repo: repo, sesion: s, perfil: perfil, subidor: SubidorFalso()), repo, pedidos);
}

Future<void> _ir(WidgetTester t, Dependencias d, String ruta, {Size tam = const Size(1300, 1800)}) async {
  t.view.physicalSize = tam;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  final r = crearRutas(d);
  await t.pumpWidget(MaterialApp.router(routerConfig: r));
  r.go(ruta);
  await t.pumpAndSettle();
}

void main() {
  test('teléfono: mismo criterio que la base', () {
    expect(errorTelefono(''), isNull);
    expect(errorTelefono('+51 987 654 321'), isNull);
    expect(errorTelefono('llámame'), isNotNull);
    expect(errorTelefono('12'), isNotNull);
    expect(errorTelefono('51+987654'), isNotNull);
  });

  testWidgets('el menú de la cuenta tiene Mi perfil y Ajustes', (t) async {
    final (d, _, _) = await _dep();
    await _ir(t, d, '/cursos');
    await t.tap(find.byTooltip('Tu cuenta'));
    await t.pumpAndSettle();
    expect(find.text('Mi perfil'), findsOneWidget);
    expect(find.text('Ajustes'), findsOneWidget);
  });

  testWidgets('mi perfil: ver código y correo, guardar nombre y teléfono, poner foto', (t) async {
    final (d, repo, _) = await _dep();
    await _ir(t, d, '/mi-perfil');
    expect(find.text('CAR-2027-0001'), findsOneWidget);
    expect(find.text('ana@correo.pe'), findsOneWidget);

    await t.enterText(find.widgetWithText(TextFormField, 'Teléfono (opcional)'), 'llámame');
    await t.tap(find.text('Guardar cambios'));
    await t.pumpAndSettle();
    expect(find.textContaining('Solo números'), findsOneWidget);
    expect(repo.llamadasCuenta.where((l) => l.startsWith('perfil:')), isEmpty);

    await t.enterText(find.widgetWithText(TextFormField, 'Teléfono (opcional)'), '+51 987 654 321');
    await t.tap(find.text('Guardar cambios'));
    await t.pumpAndSettle();
    expect(repo.llamadasCuenta, contains('perfil:Ana Alumna:+51 987 654 321'));

    await t.tap(find.text('Poner foto'));
    await t.pumpAndSettle();
    expect(repo.llamadasCuenta, contains('foto:poner'));
    expect(find.text('Cambiar foto'), findsOneWidget);
    expect(find.text('Quitar foto'), findsOneWidget);
  });

  testWidgets('ajustes: sesiones abiertas, cerrar otra, y el aviso de acceso', (t) async {
    final (d, repo, pedidos) = await _dep();
    await _ir(t, d, '/ajustes');
    expect(find.text('Chrome en Windows'), findsOneWidget);
    expect(find.text('Este equipo'), findsOneWidget);
    expect(find.text('Safari en iPhone o iPad'), findsOneWidget);
    expect(pedidos.first, startsWith('/v1/auth/sesiones'));
    expect(pedidos.first, isNot(contains('token')), reason: 'nunca se piden ni muestran tokens de otras sesiones');

    await t.tap(find.widgetWithText(TextButton, 'Cerrar'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await t.pumpAndSettle();
    expect(pedidos.any((p) => p.startsWith('/v1/auth/sesiones/cerrar ') && p.contains('"id":"s2"')), isTrue);

    await t.tap(find.text('Avisarme cuando mi acceso esté por vencer'));
    await t.pumpAndSettle();
    expect(repo.llamadasCuenta.last, contains('avisos_acceso: false'));
    expect(d.perfil.preferencias.avisosAcceso, isFalse);
  });

  testWidgets('cambiar contraseña: valida antes de enviar y avisa si la actual no es', (t) async {
    final (d, _, pedidos) = await _dep();
    await _ir(t, d, '/ajustes');
    await t.tap(find.text('Cambiar contraseña'));
    await t.pumpAndSettle();
    final cambiar = find.widgetWithText(FilledButton, 'Cambiar');
    expect(t.widget<FilledButton>(cambiar).onPressed, isNull);
    await t.enterText(find.widgetWithText(TextField, 'Contraseña actual'), 'mala-clave-123');
    await t.enterText(find.widgetWithText(TextField, 'Contraseña nueva (10 caracteres o más)'), 'nueva-clave-456');
    await t.enterText(find.widgetWithText(TextField, 'Repite la contraseña nueva'), 'otra-cosa-789');
    await t.pumpAndSettle();
    expect(find.text('Las dos contraseñas nuevas no coinciden.'), findsOneWidget);
    expect(t.widget<FilledButton>(cambiar).onPressed, isNull);
    await t.enterText(find.widgetWithText(TextField, 'Repite la contraseña nueva'), 'nueva-clave-456');
    await t.pumpAndSettle();
    await t.tap(cambiar);
    await t.pumpAndSettle();
    expect(find.text('La contraseña actual no es correcta.'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Contraseña actual'), 'buena-clave-123');
    await t.pumpAndSettle();
    await t.tap(cambiar);
    await t.pumpAndSettle();
    expect(find.text('Tu contraseña cambió.'), findsOneWidget);
    expect(pedidos.where((p) => p.startsWith('/v1/auth/contrasena/cambiar')).last, contains('"cerrar_otras":true'));
  });

  testWidgets('sin desbordes a 390 px: mi perfil y ajustes', (t) async {
    final (d, _, _) = await _dep(admin: true);
    await _ir(t, d, '/mi-perfil', tam: const Size(390, 1600));
    expect(t.takeException(), isNull);
    await _ir(t, d, '/ajustes', tam: const Size(390, 1800));
    expect(t.takeException(), isNull);
  });
}
