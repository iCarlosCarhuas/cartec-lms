import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/matricula.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:cartec_aula/ui/comunes/busqueda.dart';
import 'package:cartec_aula/ui/matricula/calendario.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos.dart';

Future<(Dependencias, RepoFalso)> _dep({bool admin = true}) async {
  final s = SesionControlador(almacen: AlmacenMemoria('s'));
  await s.cargar();
  final repo = RepoFalso(
    contexto: MiContexto(
      institucion: 'Academia CARTEC',
      nombre: 'Carlos',
      roles: admin ? const ['admin', 'docente'] : const ['alumno'],
      puedeEnsenar: admin,
      esAdmin: admin,
      dobleFactor: admin ? true : null,
    ),
  );
  final perfil = PerfilControlador(repo, s);
  await perfil.recargar();
  return (Dependencias(repo: repo, sesion: s, perfil: perfil, subidor: SubidorFalso()), repo);
}

Future<void> _ir(WidgetTester t, Dependencias d, String ruta, {Size tam = const Size(1300, 2000)}) async {
  t.view.physicalSize = tam;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  final r = crearRutas(d);
  await t.pumpWidget(MaterialApp.router(routerConfig: r));
  r.go(ruta);
  await t.pumpAndSettle();
}

void main() {
  group('búsqueda sin tildes ni errores de tipeo', () {
    test('normaliza tildes y mayúsculas', () {
      expect(normalizar('Óptica BÁSICA'), 'optica basica');
    });
    test('encuentra con una letra cambiada y por partes', () {
      expect(coincide('Ana Alumna · ana@correo.pe', 'ana alumma'), isTrue);
      expect(coincide('Cinemática 5to A', 'cinematica'), isTrue);
      expect(coincide('Cinemática 5to A', 'química'), isFalse);
      expect(coincide('CAR-2027-0001', 'car-2027-0001'), isTrue);
      expect(coincide('CAR-2027-0007', 'car-2027-9999'), isFalse, reason: 'con números, tal cual');
      expect(coincide('Divisibilidad Matemática', 'cinematica'), isFalse, reason: 'palabras distintas no se confunden');
      expect(coincide('Cinemática y caída libre', 'caida libe'), isTrue);
      expect(coincide('Cinemática y caída libre', 'cinem'), isTrue);
    });
  });

  testWidgets('el admin ve periodos, grupos, cursos con horario y docente a cargo', (t) async {
    final (d, _) = await _dep();
    await _ir(t, d, '/matricula');
    expect(find.text('Alumnos y grupos'), findsWidgets);
    expect(find.text('Ciclo 2027-I'), findsOneWidget);
    expect(find.text('Vigente'), findsOneWidget);
    expect(find.text('5to A · Mañana'), findsOneWidget);
    expect(find.text('Cinemática'), findsOneWidget);
    expect(find.textContaining('Lun 08:00–09:30'), findsOneWidget);
    expect(find.text('Rosa Docente'), findsOneWidget);
  });

  testWidgets('crear un periodo pide nombre y fechas válidas', (t) async {
    final (d, repo) = await _dep();
    await _ir(t, d, '/matricula');
    await t.tap(find.text('Nuevo periodo'));
    await t.pumpAndSettle();
    final guardar = find.widgetWithText(FilledButton, 'Guardar');
    expect(t.widget<FilledButton>(guardar).onPressed, isNull, reason: 'sin nombre ni fechas no se guarda');
    await t.enterText(find.widgetWithText(TextField, 'Nombre'), 'Ciclo 2027-II');
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(guardar).onPressed, isNull, reason: 'faltan las fechas');
    expect(repo.llamadasMatricula.where((l) => l.startsWith('periodo:')), isEmpty);
  });

  testWidgets('alumnos: buscar, matricular al que no tiene grupo y trasladar al que sí', (t) async {
    final (d, repo) = await _dep();
    await _ir(t, d, '/matricula');
    await t.tap(find.text('Alumnos'));
    await t.pumpAndSettle();
    expect(find.text('Ana Alumna'), findsOneWidget);
    expect(find.text('Bruno Pérez'), findsOneWidget);
    expect(find.text('Sin grupo'), findsWidgets);

    // Bruno: sin grupo → matricular en 5to A. 5to B está lleno (1 de 1).
    await t.tap(find.text('Bruno Pérez'));
    await t.pumpAndSettle();
    expect(find.text('Matricular a Bruno Pérez en Ciclo 2027-I'), findsOneWidget);
    expect(find.textContaining('(lleno)'), findsOneWidget);
    await t.tap(find.text('5to A · Mañana').last);
    await t.pumpAndSettle();
    expect(repo.llamadasMatricula, contains('matricular:gru-m:aut-2'));
    expect(find.textContaining('su acceso vence'), findsOneWidget, reason: 'vence en abril, antes del fin del ciclo');

    // Ana: está en 5to A → trasladar.
    await t.tap(find.text('Ana Alumna'));
    await t.pumpAndSettle();
    await t.tap(find.text('Trasladar a otro grupo'));
    await t.pumpAndSettle();
    expect(find.text('Trasladar a Ana Alumna'), findsOneWidget);
  });

  testWidgets('el buscador filtra la lista de alumnos', (t) async {
    final (d, repo) = await _dep();
    await _ir(t, d, '/matricula');
    await t.tap(find.text('Alumnos'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'bruno');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(find.text('Ana Alumna'), findsNothing);
    expect(find.text('Bruno Pérez'), findsOneWidget);
    expect(repo.llamadasMatricula.last, startsWith('buscar:bruno'));
  });

  testWidgets('el alumno no entra al gestor', (t) async {
    final (d, _) = await _dep(admin: false);
    await _ir(t, d, '/matricula');
    expect(find.text('Ciclo 2027-I'), findsNothing);
  });

  testWidgets('calendario: semana con su grupo y mes con el detalle del día', (t) async {
    final (d, repo) = await _dep(admin: false);
    t.view.physicalSize = const Size(1300, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PantallaCalendario(dep: d, hoy: DateTime(2027, 3, 10)))));
    await t.pumpAndSettle();
    expect(repo.llamadasMatricula, contains('calendario:2027-03-08:2027-03-14'));
    expect(find.textContaining('5to A · Mañana · Ciclo 2027-I'), findsOneWidget);
    expect(find.text('Cinemática'), findsOneWidget);
    expect(find.text('08:00–09:30'), findsOneWidget);
    expect(find.text('8 al 14 de marzo'), findsOneWidget);

    await t.tap(find.text('Mes'));
    await t.pumpAndSettle();
    expect(repo.llamadasMatricula, contains('calendario:2027-03-01:2027-04-04'));
    expect(find.text('Marzo 2027'), findsOneWidget);
    // Hoy (10) tiene Óptica básica.
    expect(find.text('Óptica básica'), findsOneWidget);
    await t.tap(find.text('8'));
    await t.pumpAndSettle();
    expect(find.text('Cinemática'), findsOneWidget);
  });

  testWidgets('sin desbordes a 390 px: gestor y calendario', (t) async {
    final (d, _) = await _dep();
    await _ir(t, d, '/matricula', tam: const Size(390, 1600));
    expect(t.takeException(), isNull);
    await t.tap(find.text('Alumnos'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await _ir(t, d, '/calendario', tam: const Size(390, 1600));
    expect(t.takeException(), isNull);
    await t.tap(find.text('Mes'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  test('quién dicta: autor y docentes a cargo sin repetir', () {
    expect(textoEquipo('Carlos', ['Carlos', 'Rosa']), 'Carlos, con Rosa');
    expect(textoEquipo('Carlos', []), 'Carlos');
    expect(textoEquipo(null, ['Rosa']), 'Rosa');
    expect(textoEquipo(null, []), isNull);
  });

  testWidgets('el catálogo muestra quién dicta cada curso', (t) async {
    final (d, _) = await _dep(admin: false);
    await _ir(t, d, '/cursos');
    expect(find.text('Carlos Carhuas, con Rosa Docente'), findsWidgets);
  });

  testWidgets('catálogo: busca sin tildes y con una letra mal', (t) async {
    final (d, _) = await _dep(admin: false);
    await _ir(t, d, '/cursos');
    await t.enterText(find.byType(TextField).first, 'cinematica');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(find.textContaining('1 curso'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'rosa docente');
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(find.textContaining('para "rosa docente"'), findsOneWidget);
    expect(find.textContaining('0 cursos'), findsNothing, reason: 'también busca por docente a cargo');
  });

  test('isoFecha y horario legible', () {
    expect(isoFecha(DateTime(2027, 3, 8)), '2027-03-08');
    final h = Horario.fromJson({'id': 'h', 'dia': 3, 'inicio': '15:00', 'fin': '16:30', 'lugar': null});
    expect(h.legible, contains('Mié'));
  });
}
