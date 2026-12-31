import 'package:cartec_aula/datos/subidor.dart';
import 'package:cartec_aula/dominio/materiales.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/subida.dart';
import 'package:flutter_test/flutter_test.dart';

import 'falsos.dart';

void main() {
  test('un PDF chico va en un solo PUT con su Content-Type', () async {
    final repo = RepoFalso()..plan = const PlanSimple('m1', 'https://s3.test/simple');
    final sub = SubidorFalso();
    final progreso = <int>[];
    final id = await SubidaMaterial(repo, sub).subir(
      cursoId: 'c1',
      archivo: const ArchivoElegido(nombre: 'guia.pdf', tamano: 2048),
      titulo: 'Guía',
      alProgreso: (n, _) => progreso.add(n),
    );
    expect(id, 'm1');
    expect(sub.envios, ['0-2048:application/pdf']);
    expect(repo.llamadas, containsAllInOrder(['preparar:application/pdf:2048', 'completar']));
    expect(progreso.last, 2048);
  });

  test('un video en 45 partes pide URL por lotes y completa con todas las ETag', () async {
    final repo = RepoFalso()
      ..plan = PlanEnPartes('m2',
          uploadId: 'UP',
          tamanoParte: 100,
          totalPartes: 45,
          urls: {for (var n = 1; n <= 20; n++) n: 'https://s3.test/parte/$n'});
    final sub = SubidorFalso();
    await SubidaMaterial(repo, sub).subir(
      cursoId: 'c1',
      archivo: const ArchivoElegido(nombre: 'clase.mp4', tamano: 4450),
      titulo: 'Clase 1',
      alProgreso: (_, _) {},
    );
    expect(repo.llamadas.where((l) => l.startsWith('partes:')), ['partes:21-40', 'partes:41-45']);
    expect(sub.envios.length, 45);
    expect(sub.envios.last, '4400-4450', reason: 'la última parte es más chica');
    expect(repo.etagsCompletadas!.keys, List.generate(45, (i) => i + 1));
  });

  test('si una parte falla 3 veces, se cancela la subida en el servidor', () async {
    final repo = RepoFalso()
      ..plan = const PlanEnPartes('m3', uploadId: 'UP', tamanoParte: 100, totalPartes: 3, urls: {
        1: 'https://s3.test/parte/1',
        2: 'https://s3.test/parte/2',
        3: 'https://s3.test/parte/3',
      });
    final sub = SubidorFalso()..fallarEnLaParte = 2;
    await expectLater(
      SubidaMaterial(repo, sub).subir(
        cursoId: 'c1',
        archivo: const ArchivoElegido(nombre: 'clase.mp4', tamano: 300),
        titulo: 'Clase',
        alProgreso: (_, _) {},
      ),
      throwsA(isA<StateError>()),
    );
    expect(repo.cancelada, isTrue);
    expect(repo.llamadas, isNot(contains('completar')));
  });

  test('un .exe ni siquiera llega a la API', () async {
    final repo = RepoFalso();
    await expectLater(
      SubidaMaterial(repo, SubidorFalso()).subir(
        cursoId: 'c1',
        archivo: const ArchivoElegido(nombre: 'virus.exe', tamano: 10),
        titulo: 'x',
        alProgreso: (_, _) {},
      ),
      throwsA(isA<ErrorLms>().having((e) => e.codigo, 'codigo', 'ARCHIVO_NO_PERMITIDO')),
    );
    expect(repo.llamadas, isEmpty);
  });

  test('límites por tipo', () {
    expect(problemaArchivo('foto.png', 11 * mib), contains('máximo'));
    expect(problemaArchivo('clase.MP4', 3 * 1024 * mib), isNull);
    expect(formatoTamano(1536 * 1024), '1.5 MB');
  });
}
