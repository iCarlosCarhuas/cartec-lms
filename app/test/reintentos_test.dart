import 'dart:convert';

import 'package:cartec_aula/datos/api_lms.dart';
import 'package:cartec_aula/dominio/modelos.dart';
import 'package:cartec_aula/estado/sesion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'falsos.dart';

void main() {
  test('una lectura que falla mientras la base despierta se repite sola', () async {
    var llamadas = 0;
    final cliente = MockClient((r) async {
      llamadas++;
      if (llamadas == 1) return http.Response(jsonEncode({'error': 'NO_DISPONIBLE', 'mensaje': 'x'}), 503);
      return http.Response(jsonEncode({'cursos_activos': 0, 'alumnos': 0, 'certificados': 0, 'tasa_aprobacion': 0}), 200);
    });
    final sesion = SesionControlador(almacen: AlmacenMemoria(null), cliente: cliente);
    final api = ApiLms(sesion, cliente: cliente);
    final e = await api.estadisticas();
    expect(e.cursosActivos, 0);
    expect(llamadas, 2);
  });

  test('una escritura que falla NO se repite (podría duplicarse)', () async {
    var llamadas = 0;
    final cliente = MockClient((r) async {
      llamadas++;
      return http.Response(jsonEncode({'error': 'NO_DISPONIBLE', 'mensaje': 'x'}), 503);
    });
    final sesion = SesionControlador(almacen: AlmacenMemoria(null), cliente: cliente);
    final api = ApiLms(sesion, cliente: cliente);
    await expectLater(api.inscribirme('c1'), throwsA(isA<ErrorLms>()));
    expect(llamadas, 1);
  });
}
