import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos.dart';

Future<Dependencias> _dep({String? sesion, MiContexto? contexto}) async {
  final s = SesionControlador(almacen: AlmacenMemoria(sesion));
  await s.cargar();
  final repo = RepoFalso(contexto: contexto);
  final perfil = PerfilControlador(repo, s);
  if (s.conectado) await perfil.recargar();
  return Dependencias(repo: repo, sesion: s, perfil: perfil, subidor: SubidorFalso());
}

Future<void> _abrir(WidgetTester t, Dependencias d, {Size tam = const Size(1300, 900)}) async {
  t.view.physicalSize = tam;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(AulaCartec(dep: d));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('visitante: portada con cifras y cursos, sin menú de docente', (t) async {
    await _abrir(t, await _dep());
    expect(find.text('Entrar al aula'), findsOneWidget);
    expect(find.text('120'), findsOneWidget); // alumnos inscritos
    expect(find.text('Cinemática y caída libre'), findsOneWidget);
    expect(find.text('Enseñar'), findsNothing);
    expect(find.text('Institución'), findsNothing);
  });

  testWidgets('docente: ve "Enseñar" en el menú y su panel', (t) async {
    final d = await _dep(
      sesion: 'sesion-guardada',
      contexto: const MiContexto(institucion: 'Academia CARTEC', nombre: 'Ana Pérez', roles: ['docente'], puedeEnsenar: true),
    );
    await _abrir(t, d);
    expect(find.text('Enseñar'), findsOneWidget);
    expect(find.text('Institución'), findsNothing);
    await t.tap(find.text('Enseñar'));
    await t.pumpAndSettle();
    expect(find.text('Mis cursos'), findsOneWidget);
    expect(find.text('Óptica'), findsOneWidget);
    expect(find.text('Agrega al menos una lección para poder publicarlo.'), findsOneWidget);
  });

  testWidgets('admin: ve "Institución"', (t) async {
    final d = await _dep(
      sesion: 's',
      contexto: const MiContexto(institucion: 'Academia CARTEC', roles: ['admin'], puedeEnsenar: true, esAdmin: true),
    );
    await _abrir(t, d);
    expect(find.text('Institución'), findsOneWidget);
  });

  testWidgets('celular: con sesión, menú inferior en vez del riel lateral', (t) async {
    await _abrir(t, await _dep(sesion: 's'), tam: const Size(390, 844));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  for (final (nombre, tam) in [('web', const Size(1300, 900)), ('celular', const Size(390, 844))]) {
    testWidgets('visitante en $nombre: sin menú lateral ni inferior, solo "Entrar al aula"', (t) async {
      await _abrir(t, await _dep(), tam: tam);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Mi aprendizaje'), findsNothing);
      expect(find.text('Dashboard'), findsNothing);
      expect(find.text('Entrar al aula'), findsOneWidget);
    });
  }

  testWidgets('visitante: cada ruta del aula y del Dashboard lo manda a ingresar', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    final d = await _dep();
    final r = crearRutas(d);
    await t.pumpWidget(MaterialApp.router(routerConfig: r));
    for (final ruta in ['/mi-aprendizaje', '/lecciones/l1?curso=c1', '/materiales/m1?curso=c1', '/evaluaciones/e1?curso=c1',
      '/ensenar', '/ensenar/cursos/c1', '/institucion', '/cartec-dashboard', '/seguridad']) {
      r.go(ruta);
      await t.pumpAndSettle();
      expect(r.routerDelegate.currentConfiguration.uri.path, '/ingresar', reason: ruta);
      expect(find.byType(NavigationBar), findsNothing, reason: ruta);
    }
  });

  testWidgets('un alumno que abre /ensenar vuelve al inicio; un visitante va a ingresar', (t) async {
    t.view.physicalSize = const Size(1300, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);

    final alumno = await _dep(sesion: 's');
    final r = crearRutas(alumno);
    await t.pumpWidget(MaterialApp.router(routerConfig: r));
    r.go('/ensenar');
    await t.pumpAndSettle();
    expect(r.routerDelegate.currentConfiguration.uri.path, '/');

    final visitante = await _dep();
    final r2 = crearRutas(visitante);
    await t.pumpWidget(MaterialApp.router(routerConfig: r2));
    r2.go('/mi-aprendizaje');
    await t.pumpAndSettle();
    expect(r2.routerDelegate.currentConfiguration.uri.path, '/ingresar');
  });

  for (final tam in const [Size(390, 844), Size(1300, 900)]) {
    testWidgets('sin desbordes a ${tam.width.toInt()} px: curso, mi aprendizaje y panel docente', (t) async {
      final d = await _dep(
        sesion: 's',
        contexto: const MiContexto(institucion: 'Academia CARTEC', nombre: 'Ana', roles: ['docente', 'admin'], puedeEnsenar: true, esAdmin: true),
      );
      t.view.physicalSize = tam;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      final r = crearRutas(d);
      await t.pumpWidget(MaterialApp.router(routerConfig: r));
      for (final ruta in ['/cursos/c1', '/mi-aprendizaje', '/ensenar', '/ensenar/cursos/c1', '/cursos']) {
        r.go(ruta);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: ruta);
      }
      r.go('/cursos/c1');
      await t.pumpAndSettle();
      expect(find.textContaining('Continuar'), findsOneWidget);
    });
  }

  testWidgets('alumno inscrito ve los materiales; docente sube desde el editor', (t) async {
    final d = await _dep(
      sesion: 's',
      contexto: const MiContexto(institucion: 'Academia CARTEC', nombre: 'Ana', roles: ['docente'], puedeEnsenar: true),
    );
    t.view.physicalSize = const Size(1300, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    final r = crearRutas(d);
    await t.pumpWidget(MaterialApp.router(routerConfig: r));
    r.go('/cursos/c1');
    await t.pumpAndSettle();
    expect(find.text('Materiales del curso'), findsOneWidget);
    expect(find.text('Separata de ejercicios'), findsOneWidget);
    expect(find.text('Clase grabada: velocidad'), findsNothing, reason: 'el de una lección se ve dentro de la lección');

    r.go('/ensenar/cursos/c1');
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Subir archivos generales'));
    await t.pumpAndSettle();
    await t.tap(find.text('Subir archivos generales'));
    await t.pumpAndSettle();
    await t.tap(find.text('Elegir archivos'));
    await t.pumpAndSettle();
    expect(find.textContaining('clase.mp4'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'clase'), findsOneWidget, reason: 'el título se propone desde el nombre');
  });
}
