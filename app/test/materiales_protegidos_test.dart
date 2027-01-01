import 'package:cartec_aula/app.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:cartec_aula/ui/comunes/visor_paginas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'falsos.dart';

Future<(Dependencias, RepoFalso)> _dep() async {
  final s = SesionControlador(almacen: AlmacenMemoria('s'));
  await s.cargar();
  final repo = RepoFalso(contexto: const MiContexto(institucion: 'Academia CARTEC', roles: ['alumno']));
  final perfil = PerfilControlador(repo, s);
  await perfil.recargar();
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

void main() {
  testWidgets('un PDF protegido llega como páginas en mosaicos, sin enlace al PDF', (t) async {
    final (d, repo) = await _dep();
    await _abrir(t, d, '/materiales/m1?curso=c1');
    expect(repo.llamadas, contains('enlace:m1'));
    expect(find.byType(VisorPaginas), findsOneWidget);
    expect(find.text('Página 1 de 2'), findsOneWidget);
    expect(find.text('Bajar el original'), findsNothing, reason: 'el alumno no recibe el original');
  });

  testWidgets('recién subido: el alumno ve "Se está preparando"', (t) async {
    final (d, repo) = await _dep();
    repo.enlace = {
      'modo': 'preparando',
      'expira_en_seg': 0,
      'material': {
        'id': 'm2', 'leccion_id': null, 'titulo': 'Clase 1', 'nombre_archivo': 'c.mp4', 'tipo_mime': 'video/mp4',
        'categoria': 'video', 'tamano_bytes': 1, 'estado': 'listo',
      },
      'marca_agua': 'x',
    };
    await _abrir(t, d, '/materiales/m2?curso=c1');
    expect(find.text('Se está preparando'), findsOneWidget);
  });

  testWidgets('el docente ve el aviso y puede bajar el original', (t) async {
    final (d, repo) = await _dep();
    repo.enlace = {
      'modo': 'paginas',
      'expira_en_seg': 600,
      'paginas': [
        {'ancho': 100, 'alto': 141, 'mosaicos': []},
      ],
      'original': 'https://cf.test/original.pdf',
      'aviso': null,
      'material': {
        'id': 'm3', 'leccion_id': null, 'titulo': 'Guía', 'nombre_archivo': 'g.pdf', 'tipo_mime': 'application/pdf',
        'categoria': 'documento', 'tamano_bytes': 1, 'estado': 'listo',
      },
      'marca_agua': 'x',
    };
    await _abrir(t, d, '/materiales/m3?curso=c1');
    expect(find.text('Bajar el original'), findsOneWidget);
    expect(find.textContaining('Los alumnos ven esta versión protegida'), findsOneWidget);
  });
}
