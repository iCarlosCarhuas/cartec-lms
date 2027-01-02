import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos.dart';

Future<(Dependencias, RepoFalso)> _dep() async {
  final s = SesionControlador(almacen: AlmacenMemoria('s'));
  await s.cargar();
  final repo = RepoFalso(
      contexto: const MiContexto(institucion: 'Academia CARTEC', nombre: 'Ana', roles: ['docente'], puedeEnsenar: true));
  final perfil = PerfilControlador(repo, s);
  await perfil.recargar();
  return (Dependencias(repo: repo, sesion: s, perfil: perfil, subidor: SubidorFalso()), repo);
}

Future<void> _ir(WidgetTester t, Dependencias d, String ruta, {Size tam = const Size(1300, 2400)}) async {
  t.view.physicalSize = tam;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  final r = crearRutas(d);
  await t.pumpWidget(MaterialApp.router(routerConfig: r));
  r.go(ruta);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('la lección es la clase: se crea y en el paso siguiente se suben sus archivos con su grupo', (t) async {
    final (d, repo) = await _dep();
    await _ir(t, d, '/ensenar/cursos/c1');
    expect(find.textContaining('1 archivo está en el módulo pero en ninguna lección'), findsOneWidget);
    await t.ensureVisible(find.text('Agregar lección'));
    await t.tap(find.text('Agregar lección'));
    await t.pumpAndSettle();
    expect(find.text('Guardar y subir archivos'), findsOneWidget);
    expect(find.textContaining('# Título'), findsNothing, reason: 'sin Markdown a la vista');
    await t.enterText(find.widgetWithText(TextFormField, 'Título de la clase'), 'Clase 3 · Tiro vertical');
    await t.tap(find.text('Guardar y subir archivos'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('crearLeccion:m1:archivo:Clase 3 · Tiro vertical'));
    expect(find.text('Archivos de "Clase 3 · Tiro vertical"'), findsOneWidget);
    expect(find.text('Dónde aparecen'), findsNothing, reason: 'el lugar ya es la lección');
    await t.tap(find.text('Elegir archivos'));
    await t.pumpAndSettle();
    expect(find.text('Video de la clase'), findsOneWidget, reason: 'un MP4 se propone como video de la clase');
    await t.tap(find.widgetWithText(FilledButton, 'Subir'));
    await t.pumpAndSettle();
    expect(repo.llamadas, containsAll(['video', 'enLeccion:lnueva']));
  });

  testWidgets('sin archivos, la clase necesita video o texto', (t) async {
    final (d, repo) = await _dep();
    await _ir(t, d, '/ensenar/cursos/c1');
    await t.ensureVisible(find.text('Agregar lección'));
    await t.tap(find.text('Agregar lección'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'Título de la clase'), 'Clase 4');
    await t.tap(find.text('Guardar sin archivos'));
    await t.pumpAndSettle();
    expect(find.textContaining('necesita un video o un texto'), findsOneWidget);
    expect(repo.llamadas.any((l) => l.startsWith('crearLeccion')), isFalse);
    await t.tap(find.text('Agregar un texto a la clase (opcional)'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Negrita'));
    await t.pumpAndSettle();
    expect(find.text('Así lo verá el alumno'), findsOneWidget);
    await t.tap(find.text('Guardar sin archivos'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('crearLeccion:m1:texto:Clase 4'));
  });

  testWidgets('los archivos sueltos del módulo pasan a una lección nueva', (t) async {
    final (d, repo) = await _dep();
    await _ir(t, d, '/ensenar/cursos/c1');
    await t.ensureVisible(find.text('Hacer una lección con ellos'));
    await t.tap(find.text('Hacer una lección con ellos'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Crear'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('crearLeccion:m1:archivo:Clase 3'));
    expect(repo.llamadas, contains('reubicar:sue1:lnueva:material'));
  });

  testWidgets('alumno: dentro de la lección los archivos van agrupados', (t) async {
    final (d, _) = await _dep();
    await _ir(t, d, '/lecciones/l1?curso=c1', tam: const Size(900, 2400));
    expect(find.text('Material principal'), findsOneWidget);
    expect(find.text('Clase grabada: velocidad'), findsOneWidget);
    expect(find.text('Fuentes'), findsOneWidget);
    expect(find.text('Libro de Física, cap. 2'), findsOneWidget);
  });
}
