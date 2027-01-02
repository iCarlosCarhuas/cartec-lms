import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/datos/subidor.dart';
import 'package:cartec_aula/dominio/materiales.dart';
import 'package:cartec_aula/ui/docente/materiales_docente.dart';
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

  testWidgets('subir material: se puede elegir un módulo aunque no tenga lecciones', (t) async {
    final (d, _) = await _dep();
    final modulos = [Modulo.fromJson({'id': 'm1', 'titulo': 'das', 'lecciones': []})];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: DialogoSubida(dep: d, cursoId: 'c1', modulos: modulos))));
    await t.pumpAndSettle();
    await t.tap(find.text('Todo el curso'));
    await t.pumpAndSettle();
    expect(find.text('Módulo 1: das'), findsWidgets);
    await t.tap(find.text('Módulo 1: das').last);
    await t.pumpAndSettle();
    expect(find.text('Módulo 1: das'), findsOneWidget);
  });

  test('la ubicación del material dice el módulo o la lección', () {
    final modulos = [
      Modulo.fromJson({
        'id': 'm1',
        'titulo': 'Caída libre',
        'lecciones': [
          {'id': 'l1', 'titulo': 'Gravedad', 'tipo': 'texto', 'duracion_min': 5, 'completada': false}
        ]
      })
    ];
    MaterialCurso m(String? mo, String? le) => MaterialCurso.fromJson({
          'id': 'x', 'modulo_id': mo, 'leccion_id': le, 'titulo': 't', 'nombre_archivo': 'a.pdf', 'tipo_mime': 'application/pdf',
          'categoria': 'documento', 'tamano_bytes': 1, 'estado': 'listo',
        });
    expect(ubicacionMaterial(m('m1', null), modulos), 'Módulo: Caída libre');
    expect(ubicacionMaterial(m(null, 'l1'), modulos), 'Caída libre › Gravedad');
    expect(ubicacionMaterial(m(null, null), modulos), 'Todo el curso');
  });

  testWidgets('subir varios archivos: cada uno con su título, y el que falla se puede reintentar', (t) async {
    final (d, repo) = await _dep();
    final subidor = d.subidor as SubidorFalso;
    subidor.elegidos = const [
      ArchivoElegido(nombre: 'guia_semana-1.pdf', tamano: 1000),
      ArchivoElegido(nombre: 'clase.mp4', tamano: 1000),
      ArchivoElegido(nombre: 'virus.exe', tamano: 10),
    ];
    repo.plan = PlanSubida.fromJson({'material_id': 'm1', 'modo': 'simple', 'url': 'https://s3/put', 'tipo_contenido': 'application/pdf'});
    final modulos = [Modulo.fromJson({'id': 'm1', 'titulo': 'das', 'lecciones': []})];
    int? resultado;
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => Scaffold(
          body: TextButton(
            onPressed: () async => resultado = await showDialog<int>(
                context: c, builder: (_) => DialogoSubida(dep: d, cursoId: 'c1', modulos: modulos)),
            child: const Text('abrir'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('abrir'));
    await t.pumpAndSettle();
    await t.tap(find.text('Elegir archivos'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'guia semana 1'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'clase'), findsOneWidget);
    expect(find.textContaining('no se puede subir'), findsOneWidget, reason: 'el .exe se marca y no se sube');
    expect(find.text('Subir 2 archivos'), findsOneWidget);
    await t.tap(find.text('Subir 2 archivos'));
    await t.pumpAndSettle();
    expect(repo.llamadas.where((l) => l.startsWith('preparar:')).length, 2);
    expect(resultado, 2);
  });
}
