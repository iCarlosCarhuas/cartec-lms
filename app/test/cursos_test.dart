import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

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

Future<void> _abrir(WidgetTester t, Dependencias d) async {
  t.view.physicalSize = const Size(1300, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(AulaCartec(dep: d));
  await t.pumpAndSettle();
  GoRouter.of(t.element(find.byType(Scaffold).first)).go('/ensenar');
  await t.pumpAndSettle();
}

Future<void> _menu(WidgetTester t, String curso, String opcion) async {
  final tarjeta = find.ancestor(of: find.text(curso), matching: find.byType(Card)).first;
  await t.tap(find.descendant(of: tarjeta, matching: find.byTooltip('Más acciones')));
  await t.pumpAndSettle();
  await t.tap(find.text(opcion).last);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('enviar a la papelera pide confirmación y se puede deshacer', (t) async {
    final (d, repo) = await _dep();
    await _abrir(t, d);
    await _menu(t, 'Cinemática', 'Enviar a la papelera');
    expect(find.textContaining('Sus 12 alumnos inscritos dejarán de verlo'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Enviar a la papelera'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('eliminarCurso:c1'));
    expect(find.text('Papelera (1)'), findsOneWidget);
    await t.tap(find.text('Deshacer'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('deshacerCurso:c1'));
    expect(find.text('Papelera (1)'), findsNothing);
    expect(find.text('Cinemática'), findsOneWidget);
  });

  testWidgets('cancelar la confirmación no borra nada', (t) async {
    final (d, repo) = await _dep();
    await _abrir(t, d);
    await _menu(t, 'Óptica', 'Enviar a la papelera');
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(repo.llamadas.where((l) => l.startsWith('eliminarCurso')), isEmpty);
  });

  testWidgets('editar título y restaurar desde la papelera', (t) async {
    final (d, repo) = await _dep();
    await _abrir(t, d);
    await _menu(t, 'Óptica', 'Editar título y descripción');
    await t.enterText(find.widgetWithText(TextFormField, 'Título'), 'Óptica geométrica');
    await t.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('editarCurso:c9:Óptica geométrica'));
    expect(find.text('Óptica geométrica'), findsOneWidget);

    await _menu(t, 'Óptica geométrica', 'Enviar a la papelera');
    await t.tap(find.widgetWithText(FilledButton, 'Enviar a la papelera'));
    await t.pumpAndSettle();
    await t.tap(find.text('Papelera (1)'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'Restaurar'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('restaurarCurso:c9'));
    expect(find.text('Papelera (1)'), findsNothing);
  });

  testWidgets('despublicar y archivar desde el menú', (t) async {
    final (d, repo) = await _dep();
    await _abrir(t, d);
    await _menu(t, 'Cinemática', 'Pasar a borrador');
    expect(repo.llamadas, contains('estadoCurso:c1:borrador'));
    await _menu(t, 'Cinemática', 'Archivar');
    expect(repo.llamadas, contains('estadoCurso:c1:archivado'));
    expect(find.textContaining('Archivado: los alumnos no lo ven'), findsOneWidget);
  });
}
