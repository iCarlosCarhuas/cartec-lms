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

  test('PreguntaNueva avisa lo que falta antes de enviar', () {
    final p = PreguntaNueva();
    expect(p.problema(1), contains('enunciado'));
    p.enunciado = '¿Cuánto es 2 + 2?';
    expect(p.problema(1), contains('opciones'));
    p.opciones[0].texto = '4';
    p.opciones[1].texto = '5';
    expect(p.problema(1), isNull); // la primera viene marcada como correcta
    p.opciones[0].correcta = false;
    expect(p.problema(1), contains('correcta'));
  });

  test('MiContexto saluda por el primer nombre', () {
    expect(const MiContexto(institucion: 'X', nombre: 'Ana Pérez').saludo, 'Hola, Ana');
    expect(const MiContexto(institucion: 'X').saludo, 'Hola');
  });
}
