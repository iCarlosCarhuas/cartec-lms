import 'package:cartec_aula/dominio/modelos.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DetalleCurso se lee del JSON de la API', () {
    final d = DetalleCurso.fromJson({
      'curso': {'id': 'c1', 'titulo': 'Cinemática', 'descripcion': 'x', 'categoria': 'Física', 'estado': 'publicado'},
      'modulos': [
        {
          'id': 'm1',
          'titulo': 'Movimiento',
          'lecciones': [
            {'id': 'l1', 'titulo': 'Velocidad', 'tipo': 'video', 'duracion_min': 8, 'completada': true}
          ]
        }
      ],
      'total_lecciones': 1,
      'duracion_total_min': 8,
      'inscrito': true,
      'avance': {'completadas': 1, 'total': 1, 'porcentaje': 100},
      'evaluaciones': [
        {'id': 'e1', 'titulo': 'Final', 'es_final': true, 'modulo_id': null}
      ],
    });
    expect(d.avance!.porcentaje, 100.0);
    expect(d.modulos.first.lecciones.first.completada, isTrue);
    expect(d.evaluaciones.single.esFinal, isTrue);
  });
}
