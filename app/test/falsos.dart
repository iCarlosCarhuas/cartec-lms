import 'package:cartec_aula/datos/almacen.dart';
import 'package:cartec_aula/datos/api_lms.dart';
import 'package:cartec_aula/dominio/modelos.dart';

/// Almacén en memoria para pruebas.
class AlmacenMemoria implements AlmacenSesion {
  String? valor;
  AlmacenMemoria([this.valor]);
  @override
  Future<String?> leer() async => valor;
  @override
  Future<void> guardar(String v, {required bool recordar}) async => valor = v;
  @override
  Future<void> borrar() async => valor = null;
}

/// Repositorio falso: devuelve datos fijos y anota lo que se pidió.
/// Gracias al puerto RepositorioLms, la UI se prueba sin red ni backend.
class RepoFalso implements RepositorioLms {
  RepoFalso({this.contexto});
  MiContexto? contexto;
  final llamadas = <String>[];

  static Map<String, dynamic> _curso(String id, String titulo, String categoria) =>
      {'id': id, 'titulo': titulo, 'descripcion': 'Descripción de $titulo', 'estado': 'publicado', 'categoria': categoria};

  @override
  Future<MiContexto> miContexto() async {
    llamadas.add('miContexto');
    return contexto ?? const MiContexto(institucion: 'Academia CARTEC', roles: ['alumno']);
  }

  @override
  Future<Estadisticas> estadisticas() async => Estadisticas.fromJson(
      {'cursos_activos': 3, 'alumnos': 120, 'certificados': 40, 'tasa_aprobacion': 78.5});

  @override
  Future<Catalogo> catalogo({String? busqueda}) async {
    llamadas.add('catalogo:${busqueda ?? ''}');
    return Catalogo.fromJson({
      'institucion': {'id': 'i', 'slug': 'cartec', 'nombre': 'Academia CARTEC', 'registro_abierto': true},
      'cursos': [
        _curso('c1', 'Cinemática y caída libre', 'Física'),
        _curso('c2', 'Divisibilidad y números primos', 'Matemática'),
      ],
    });
  }

  @override
  Future<PanelDocente> panelDocente() async => PanelDocente.fromJson({
        'contexto': {'institucion': 'Academia CARTEC', 'nombre': 'Ana', 'roles': ['docente'], 'puede_ensenar': true, 'es_admin': false},
        'cursos': [
          {'id': 'c1', 'titulo': 'Cinemática', 'descripcion': '', 'estado': 'publicado', 'categoria': 'Física',
           'modulos': 2, 'lecciones': 6, 'evaluaciones': 1, 'inscritos': 12},
          {'id': 'c9', 'titulo': 'Óptica', 'descripcion': '', 'estado': 'borrador', 'categoria': null,
           'modulos': 0, 'lecciones': 0, 'evaluaciones': 0, 'inscritos': 0},
        ],
      });

  @override
  Future<List<MiCurso>> miAprendizaje() async => [
        MiCurso.fromJson({
          'curso_id': 'c1',
          'titulo': 'Cinemática y caída libre',
          'avance': {'completadas': 2, 'total': 6, 'porcentaje': 33.3},
          'siguiente': {'id': 'l3', 'titulo': 'Aceleración de la gravedad'},
        })
      ];

  @override
  Future<DetalleCurso> curso(String id) async => DetalleCurso.fromJson({
        'curso': _curso(id, 'Cinemática y caída libre: el movimiento de los cuerpos', 'Física'),
        'modulos': [
          {
            'id': 'm1',
            'titulo': 'Movimiento rectilíneo uniforme y uniformemente variado',
            'lecciones': [
              {'id': 'l1', 'titulo': 'Velocidad', 'tipo': 'video', 'duracion_min': 8, 'completada': true},
              {'id': 'l2', 'titulo': 'Aceleración', 'tipo': 'texto', 'duracion_min': 12, 'completada': false},
            ]
          }
        ],
        'total_lecciones': 2,
        'duracion_total_min': 20,
        'inscrito': true,
        'avance': {'completadas': 1, 'total': 2, 'porcentaje': 50},
        'evaluaciones': [
          {'id': 'e1', 'titulo': 'Examen final de cinemática', 'es_final': true, 'modulo_id': null}
        ],
      });

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName} no se usa en esta prueba');
}
