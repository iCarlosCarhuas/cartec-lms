import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:cartec_aula/ui/alumno/ejercicios_alumno.dart';
import 'package:cartec_aula/ui/docente/ejercicios_docente.dart';
import 'package:cartec_aula/ui/docente/practica_docente.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos.dart';

Map<String, dynamic> _ej(String id, int n, {String? v, String? origen, String estado = 'publicado', bool conClave = true}) => {
      'id': id,
      'numero': n,
      'variante': v,
      'origen_id': origen,
      'enunciado': v == null ? 'Se suelta una piedra. ¿Cuánto cae en 3 s?' : 'Se suelta una pelota. ¿Cuánto cae en 4 s?',
      'nivel': 'basico',
      'estado': estado,
      if (origen == null && conClave) 'fuente': 'Práctica CEPRE, semana 3',
      if (conClave) 'clave': 'C',
      if (conClave) 'solucion': 'h = 45 m',
      if (conClave && v != null) 'generado_por': 'ia',
      'opciones': [for (final (i, t) in ['5 m', '20 m', '45 m', '80 m', '125 m'].indexed) {'letra': 'ABCDE'[i], 'texto': t}],
    };

Future<(Dependencias, RepoFalso)> _dep(List<String> roles) async {
  final s = SesionControlador(almacen: AlmacenMemoria('s'));
  await s.cargar();
  final repo = RepoFalso(contexto: MiContexto(institucion: 'Academia CARTEC', roles: roles));
  final perfil = PerfilControlador(repo, s);
  await perfil.recargar();
  return (Dependencias(repo: repo, sesion: s, perfil: perfil, subidor: SubidorFalso()), repo);
}

Future<void> _montar(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(1300, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('alumno: originales en Práctica, variantes en Refuerzo numeradas 12a, sin decir "variante"', (t) async {
    final (d, repo) = await _dep(['alumno']);
    repo.ejerciciosJson = [_ej('o', 12, conClave: false), _ej('v', 12, v: 'a', origen: 'o', conClave: false)];
    await _montar(t, SeccionPracticaAlumno(dep: d, cursoId: 'c1'));
    expect(find.text('Ejercicios para responder'), findsOneWidget);
    expect(find.text('Refuerzo'), findsOneWidget);
    expect(find.textContaining('variante', findRichText: true), findsNothing);
    expect(find.textContaining('12a. ', findRichText: true), findsOneWidget);
    // Responde el 12 con la B: ve que es la C y la solución.
    await t.tap(find.text('B) 20 m').first);
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Revisar').first);
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('revisar:o:B'));
    expect(find.text('La respuesta es la C'), findsOneWidget);
    expect(find.text('h = 5·3² = 45 m'), findsOneWidget);
  });

  testWidgets('docente: original con Refuerzo plegado, aprobar publica la variante', (t) async {
    final (d, repo) = await _dep(['docente']);
    repo.ejerciciosJson = [_ej('o', 12), _ej('v', 12, v: 'a', origen: 'o', estado: 'borrador')];
    await _montar(t, SeccionEjerciciosDocente(dep: d, cursoId: 'c1'));
    expect(find.text('Fuente: Práctica CEPRE, semana 3'), findsOneWidget);
    expect(find.text('Refuerzo (1)'), findsOneWidget);
    expect(find.text('1 por revisar'), findsOneWidget);
    expect(find.text('Aprobar y publicar'), findsNothing, reason: 'plegado al abrir');
    await t.tap(find.text('Refuerzo (1)'));
    await t.pumpAndSettle();
    expect(find.text('Propuesta por IA'), findsOneWidget);
    await t.tap(find.text('Aprobar y publicar'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('publicar:v:true'));
  });

  testWidgets('docente: pedir variantes deja un pedido en cola y no llama a ninguna IA', (t) async {
    final (d, repo) = await _dep(['docente']);
    repo.ejerciciosJson = [_ej('o', 12)];
    await _montar(t, SeccionEjerciciosDocente(dep: d, cursoId: 'c1'));
    await t.tap(find.text('Pedir variantes'));
    await t.pumpAndSettle();
    expect(find.text('Crear ejercicios alternativos'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Pedir'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('pedido:o:10:40-40-20'));
    expect(repo.llamadas.any((l) => l.startsWith('generar:')), isFalse);
    expect(find.textContaining('Pedido en cola'), findsOneWidget);
  });

  testWidgets('docente: original que llega de un pedido en borrador se aprueba y publica', (t) async {
    final (d, repo) = await _dep(['docente']);
    repo.ejerciciosJson = [_ej('o', 3, estado: 'borrador')];
    await _montar(t, SeccionEjerciciosDocente(dep: d, cursoId: 'c1'));
    expect(find.text('Borrador: el alumno aún no lo ve'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Aprobar y publicar'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('publicar:o:true'));
  });

  testWidgets('docente: la hoja de práctica se sube tal cual y desde ella se piden alternativos', (t) async {
    final (d, repo) = await _dep(['docente']);
    await _montar(t, SeccionPracticaDocente(dep: d, cursoId: 'c1', modulos: const []));
    expect(find.text('Práctica 4: caída libre'), findsOneWidget);
    expect(find.text('Separata de ejercicios'), findsNothing, reason: 'los materiales van en su sección');
    expect(find.text('Subir práctica'), findsOneWidget);
    await t.tap(find.text('Crear alternativos'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Pedir'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('pedido:pra1:10:40-40-20'));
    expect(find.text('Pedidos de ejercicios alternativos'), findsOneWidget);
    expect(find.text('Pendiente'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Cancelar'));
    await t.pumpAndSettle();
    expect(repo.llamadas, contains('cancelarPedido:p1'));
  });

  testWidgets('docente: el solucionario pone cada variante después de su original', (t) async {
    final (d, repo) = await _dep(['docente']);
    repo.ejerciciosJson = [_ej('o', 12), _ej('v', 12, v: 'a', origen: 'o')];
    await _montar(t, SeccionEjerciciosDocente(dep: d, cursoId: 'c1'));
    await t.tap(find.text('Solucionario'));
    await t.pumpAndSettle();
    final a = t.getTopLeft(find.text('12. Clave C')).dy;
    final b = t.getTopLeft(find.text('12a. Clave C')).dy;
    expect(a < b, isTrue);
  });
}
