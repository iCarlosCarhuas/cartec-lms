import 'package:cartec_aula/datos/almacen.dart';
import 'package:cartec_aula/datos/api_lms.dart';
import 'package:cartec_aula/datos/subidor.dart';
import 'package:cartec_aula/dominio/cuenta.dart';
import 'package:cartec_aula/dominio/ejercicios.dart';
import 'package:cartec_aula/dominio/materiales.dart';
import 'package:cartec_aula/dominio/matricula.dart';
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
      {'id': id, 'titulo': titulo, 'descripcion': 'Descripción de $titulo', 'estado': 'publicado', 'categoria': categoria,
       'autor': 'Carlos Carhuas', 'docentes': ['Carlos Carhuas', 'Rosa Docente']};

  @override
  Future<MiContexto> miContexto() async {
    llamadas.add('miContexto');
    return contexto ?? const MiContexto(institucion: 'Academia CARTEC', roles: ['alumno']);
  }

  @override
  Future<List<AlumnoAutorizado>> autorizados() async {
    llamadas.add('autorizados');
    return [
      AlumnoAutorizado.fromJson({
        'id': 'a1', 'codigo': 'CAR-2027-0007', 'email': 'beto@correo.pe', 'nombre': 'Beto Ríos', 'cuenta_creada': true, 'plan': 'Mensual',
        'inicio': '2026-12-05', 'vence': '2027-01-03', 'estado': 'por_vencer', 'dias_restantes': 2, 'motivo_revocacion': null,
      }),
    ];
  }

  @override
  Future<PeriodoDado> autorizar({required String email, required String nombre, required PeriodoNuevo periodo}) async {
    llamadas.add('autorizar:$email:$nombre:${periodo.metodo}:${periodo.montoCentimos}');
    return PeriodoDado.fromJson({'inicio': '2027-01-01', 'vence': '2027-01-30'});
  }

  @override
  Future<void> editarAutorizado(String id, {required String email, required String nombre}) async =>
      llamadas.add('editar:$id:$email:$nombre');

  @override
  Future<PeriodoDado> renovarAcceso(String id, PeriodoNuevo periodo) async {
    llamadas.add('renovar:$id');
    return PeriodoDado.fromJson({'inicio': '2027-01-04', 'vence': '2027-02-02'});
  }

  @override
  Future<void> revocarAcceso(String id, {String? motivo}) async => llamadas.add('revocar:$id:$motivo');

  @override
  Future<void> restaurarAcceso(String id) async => llamadas.add('restaurar:$id');

  @override
  Future<List<Miembro>> miembros() async => [
        Miembro.fromJson({'usuario_id': 'yo', 'nombre': 'Carlos', 'roles': ['admin', 'docente'], 'desde': '2027-01-01T00:00:00Z', 'es_yo': true}),
        Miembro.fromJson({'usuario_id': 'otra', 'nombre': 'Ana Docente', 'roles': ['docente'], 'desde': '2027-01-01T00:00:00Z', 'es_yo': false}),
      ];

  @override
  Future<List<FilaReporte>> reporte() async => [];

  /// Lo que devuelve /enlace (modo paginas, hls, preparando u original).
  Map<String, dynamic>? enlace;

  @override
  Future<EnlaceMaterial> enlaceMaterial(String materialId) async {
    llamadas.add('enlace:$materialId');
    return EnlaceMaterial.fromJson(enlace ??
        {
          'modo': 'paginas',
          'expira_en_seg': 600,
          'paginas': [
            {
              'ancho': 1400,
              'alto': 1980,
              'mosaicos': [
                {'url': 'https://cf.test/p1-00.jpg', 'x': 0, 'y': 0, 'ancho': 700, 'alto': 990},
                {'url': 'https://cf.test/p1-01.jpg', 'x': 700, 'y': 0, 'ancho': 700, 'alto': 990},
              ],
            },
            {'ancho': 1400, 'alto': 1980, 'mosaicos': []},
          ],
          'material': {
            'id': materialId, 'leccion_id': null, 'titulo': 'Caída libre', 'nombre_archivo': 'caida.pdf',
            'tipo_mime': 'application/pdf', 'categoria': 'documento', 'tamano_bytes': 188000, 'estado': 'listo',
          },
          'marca_agua': 'Ana · ana@correo.pe',
        });
  }

  @override
  Future<PerfilAlumno> perfilAlumno(String autorizadoId) async {
    llamadas.add('perfil:$autorizadoId');
    return PerfilAlumno.fromJson({
      'id': autorizadoId, 'codigo': 'CAR-2027-0007', 'email': 'beto@correo.pe', 'nombre': 'Beto Ríos',
      'alta': '2026-12-05T10:00:00Z', 'cuenta_creada': true, 'revocado_en': null, 'motivo_revocacion': null,
      'ultima_apertura': '2027-01-01T12:00:00Z', 'aperturas_30_dias': 12,
      'periodos': [
        {'plan': 'Mensual', 'inicio': '2026-12-05', 'vence': '2027-01-03', 'cancelada': false},
      ],
      'cursos': [
        {'titulo': 'Cinemática', 'inscrito_en': '2026-12-06T10:00:00Z', 'lecciones': 10, 'completadas': 4, 'certificado': null},
      ],
    });
  }

  @override
  Future<List<PagoHistorial>> pagos({String? autorizadoId}) async => [
        PagoHistorial.fromJson({
          'id': 'pg1', 'autorizado_id': 'a1', 'email': 'beto@correo.pe', 'nombre': 'Beto Ríos', 'plan': 'Mensual',
          'monto_centimos': 8000, 'moneda': 'PEN', 'metodo': 'yape', 'referencia': 'op 1',
          'pagado_en': '2026-12-05T15:00:00Z', 'inicio': '2026-12-05', 'vence': '2027-01-03', 'registrado_por': 'Carlos',
        }),
      ];

  @override
  Future<List<PlanSuscripcion>> planes() async => [
        PlanSuscripcion.fromJson(
            {'id': 'p1', 'nombre': 'Mensual', 'duracion_dias': 30, 'precio_centimos': 8000, 'moneda': 'PEN', 'activo': true}),
      ];

  @override
  Future<String> crearPlan({required String nombre, required int duracionDias, required int precioCentimos}) async {
    llamadas.add('plan:$nombre:$duracionDias:$precioCentimos');
    return 'p2';
  }

  @override
  Future<void> activarPlan(String planId, bool activo) async => llamadas.add('activar:$planId:$activo');

  @override
  Future<void> darRolPorCorreo(String email, String rol) async => llamadas.add('rol:$email:$rol');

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
        'cursos': [for (final c in cursosDocente) if (c['eliminado'] != true) c],
      });

  /// Cursos del docente, con papelera y deshacer en memoria (como la base).
  final List<Map<String, dynamic>> cursosDocente = [
    {'id': 'c1', 'titulo': 'Cinemática', 'descripcion': '', 'estado': 'publicado', 'categoria': 'Física',
     'modulos': 2, 'lecciones': 6, 'evaluaciones': 1, 'inscritos': 12, 'autor': 'Carlos Carhuas', 'docentes': []},
    {'id': 'c9', 'titulo': 'Óptica', 'descripcion': '', 'estado': 'borrador', 'categoria': null,
     'modulos': 0, 'lecciones': 0, 'evaluaciones': 0, 'inscritos': 0},
  ];
  final List<(String, Map<String, dynamic>)> _historial = [];
  Map<String, dynamic> _cursoDocente(String id) => cursosDocente.firstWhere((c) => c['id'] == id);
  void _guardarVersion(String id) => _historial.add((id, Map.of(_cursoDocente(id))));

  @override
  Future<void> editarCurso(String cursoId, String titulo, String descripcion) async {
    llamadas.add('editarCurso:$cursoId:${titulo.trim()}');
    _guardarVersion(cursoId);
    _cursoDocente(cursoId)
      ..['titulo'] = titulo.trim()
      ..['descripcion'] = descripcion.trim();
  }

  @override
  Future<void> cambiarEstadoCurso(String cursoId, String estado) async {
    llamadas.add('estadoCurso:$cursoId:$estado');
    _guardarVersion(cursoId);
    _cursoDocente(cursoId)['estado'] = estado;
  }

  @override
  Future<void> eliminarCurso(String cursoId) async {
    llamadas.add('eliminarCurso:$cursoId');
    _guardarVersion(cursoId);
    _cursoDocente(cursoId)['eliminado'] = true;
  }

  @override
  Future<void> restaurarCurso(String cursoId) async {
    llamadas.add('restaurarCurso:$cursoId');
    _guardarVersion(cursoId);
    _cursoDocente(cursoId)['eliminado'] = false;
  }

  @override
  Future<String> deshacerCurso(String cursoId) async {
    llamadas.add('deshacerCurso:$cursoId');
    final i = _historial.lastIndexWhere((h) => h.$1 == cursoId);
    if (i < 0) throw const ErrorLms(422, 'SIN_CAMBIOS', 'No hay nada que deshacer en este curso.');
    final (_, antes) = _historial.removeAt(i);
    final c = _cursoDocente(cursoId)
      ..clear()
      ..addAll(antes);
    return c['eliminado'] == true ? 'restaurar' : 'eliminar';
  }

  @override
  Future<List<CursoEnPapelera>> papelera() async => [
        for (final c in cursosDocente)
          if (c['eliminado'] == true)
            CursoEnPapelera.fromJson({
              'curso_id': c['id'], 'titulo': c['titulo'], 'estado': c['estado'],
              'eliminado_en': '2027-01-02T12:00:00Z', 'inscritos': c['inscritos'],
            }),
      ];

  @override
  Future<void> eliminarCursoDefinitivo(String cursoId) async {
    llamadas.add('definitivo:$cursoId');
    cursosDocente.removeWhere((c) => c['id'] == cursoId);
  }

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

  /// Lo que devuelve la base: el docente ve claves; el alumno no.
  List<Map<String, dynamic>> ejerciciosJson = [];

  @override
  Future<List<Ejercicio>> ejercicios(String cursoId) async {
    llamadas.add('ejercicios:$cursoId');
    return [for (final j in ejerciciosJson) Ejercicio.fromJson(j)];
  }

  @override
  Future<void> crearEjercicio(String cursoId, EjercicioNuevo e) async => llamadas.add('crearEjercicio:${e.clave}:${e.fuente}');

  @override
  Future<void> crearVariante(String origenId, EjercicioNuevo e) async => llamadas.add('crearVariante:$origenId:${e.clave}');

  /// null = la IA está apagada en la academia.
  int? creadasPorIa;

  @override
  Future<int> generarVariantes(String cursoId, String origenId, {required String grado, required int cantidad, String? nivel}) async {
    llamadas.add('generar:$origenId:$cantidad');
    if (creadasPorIa == null) {
      throw const ErrorLms(422, 'IA_NO_ACTIVADA', 'La generación con IA no está activada en esta academia. Puedes agregar variantes a mano.');
    }
    return creadasPorIa!;
  }

  @override
  Future<void> publicarEjercicio(String id, {bool publicar = true}) async => llamadas.add('publicar:$id:$publicar');

  @override
  Future<void> borrarEjercicio(String id) async => llamadas.add('borrarEjercicio:$id');

  List<Map<String, dynamic>> pedidosJson = [];
  @override
  Future<List<PedidoEjercicios>> pedidosEjercicios(String cursoId) async => [for (final j in pedidosJson) PedidoEjercicios.fromJson(j)];
  @override
  Future<void> crearPedidoEjercicios(String cursoId, NuevoPedido p, {String? materialId, String? ejercicioId}) async {
    llamadas.add('pedido:${materialId ?? ejercicioId}:${p.cantidad}:${p.pctBasico}-${p.pctIntermedio}-${p.pctAvanzado}');
    pedidosJson.add({
      'id': 'p${pedidosJson.length + 1}', 'estado': 'pendiente', 'grado': p.grado, 'fuentes': p.fuentes, 'notas': p.notas,
      'material_id': materialId, 'material': 'Práctica', 'ejercicio_id': ejercicioId, 'cantidad': p.cantidad,
      'ejercicios_hechos': 0, 'con_figuras': p.conFiguras,
      'reparto': {'basico': p.pctBasico, 'intermedio': p.pctIntermedio, 'avanzado': p.pctAvanzado},
    });
  }
  @override
  Future<void> cancelarPedidoEjercicios(String pedidoId) async => llamadas.add('cancelarPedido:$pedidoId');

  @override
  Future<RevisionEjercicio> revisarEjercicio(String id, String letra) async {
    llamadas.add('revisar:$id:$letra');
    return RevisionEjercicio.fromJson({'correcta': letra == 'C', 'clave': 'C', 'solucion': 'h = 5·3² = 45 m'});
  }

  @override
  Future<List<MaterialCurso>> materiales(String cursoId) async {
    llamadas.add('materiales:$cursoId');
    return [
      MaterialCurso.fromJson({
        'id': 'mat1', 'leccion_id': 'l1', 'titulo': 'Clase grabada: velocidad', 'nombre_archivo': 'velocidad.mp4',
        'tipo_mime': 'video/mp4', 'categoria': 'video', 'tamano_bytes': 120 * mib, 'estado': 'listo',
      }),
      MaterialCurso.fromJson({
        'id': 'mat2', 'leccion_id': null, 'titulo': 'Separata de ejercicios', 'nombre_archivo': 'separata.pdf',
        'tipo_mime': 'application/pdf', 'categoria': 'documento', 'tamano_bytes': 2 * mib, 'estado': 'listo',
      }),
      MaterialCurso.fromJson({
        'id': 'pra1', 'leccion_id': null, 'titulo': 'Práctica 4: caída libre', 'nombre_archivo': 'practica4.pdf',
        'tipo_mime': 'application/pdf', 'categoria': 'documento', 'tamano_bytes': 1 * mib, 'estado': 'listo',
        'seccion': 'practica',
      }),
      MaterialCurso.fromJson({
        'id': 'fue1', 'leccion_id': 'l1', 'titulo': 'Libro de Física, cap. 2', 'nombre_archivo': 'cap2.pdf',
        'tipo_mime': 'application/pdf', 'categoria': 'documento', 'tamano_bytes': 1 * mib, 'estado': 'listo',
        'seccion': 'fuentes',
      }),
      MaterialCurso.fromJson({
        'id': 'sue1', 'modulo_id': 'm1', 'leccion_id': null, 'titulo': 'Diapositivas sesión 1', 'nombre_archivo': 's1.pptx',
        'tipo_mime': 'application/vnd.openxmlformats-officedocument.presentationml.presentation', 'categoria': 'documento',
        'tamano_bytes': 1 * mib, 'estado': 'listo',
      }),
    ];
  }

  @override
  Future<String> crearLeccion(String moduloId,
      {required String titulo, required String tipo, int? duracionMin, String cuerpo = '', String? urlVideo}) async {
    llamadas.add('crearLeccion:$moduloId:$tipo:$titulo');
    return 'lnueva';
  }

  @override
  Future<ContenidoLeccion> contenido(String leccionId) async =>
      ContenidoLeccion.fromJson({'cuerpo': 'Texto de la clase.', 'video': null, 'tiene_archivo': false});

  @override
  Future<void> reubicarMaterial(String materialId, {String? moduloId, String? leccionId, required String seccion}) async =>
      llamadas.add('reubicar:$materialId:${leccionId ?? moduloId ?? 'curso'}:$seccion');

  @override
  Future<List<AperturasAlumno>> aperturas(String cursoId, {int dias = 7}) async {
    llamadas.add('aperturas:$cursoId:$dias');
    return [
      AperturasAlumno.fromJson(
          {'nombre': 'Beto Ríos', 'aperturas': 55, 'materiales_distintos': 2, 'ultima': '2027-01-01T12:00:00Z'}),
    ];
  }

  // ---- Subida: un plan configurable para probar el orquestador ----
  PlanSubida? plan;
  Map<int, String>? etagsCompletadas;
  bool cancelada = false;

  @override
  Future<PlanSubida> prepararSubida(String cursoId,
      {required String titulo, required String nombreArchivo, required String tipoMime, required int tamanoBytes, String? moduloId, String? leccionId, String seccion = 'material'}) async {
    if (seccion != 'material') llamadas.add(seccion);
    if (leccionId != null) llamadas.add('enLeccion:$leccionId');
    llamadas.add('preparar:$tipoMime:$tamanoBytes');
    if (moduloId != null) llamadas.add('en-modulo:$moduloId');
    if (leccionId != null) llamadas.add('en-leccion:$leccionId');
    return plan!;
  }

  @override
  Future<Map<int, String>> urlsPartes(String materialId, String uploadId, List<int> numeros) async {
    llamadas.add('partes:${numeros.first}-${numeros.last}');
    return {for (final n in numeros) n: 'https://s3.test/parte/$n'};
  }

  @override
  Future<String> completarSubida(String materialId, {String? uploadId, Map<int, String> etags = const {}}) async {
    llamadas.add('completar');
    etagsCompletadas = etags;
    return 'listo';
  }

  @override
  Future<void> cancelarSubida(String materialId, {String? uploadId}) async {
    llamadas.add('cancelar');
    cancelada = true;
  }

  // ----- Matrícula por grupos -----
  final List<String> llamadasMatricula = [];
  bool porGrupos = true;
  static Map<String, dynamic> _grupo(String id, String nombre, String turno, int alumnos, {int? cupo, List<Map<String, dynamic>>? cursos}) => {
        'id': id,
        'nombre': nombre,
        'turno': turno,
        'cupo': cupo,
        'alumnos': alumnos,
        'cursos': cursos ?? [],
      };
  @override
  Future<EstructuraMatricula> estructuraMatricula() async => EstructuraMatricula.fromJson({
        'matricula_por_grupos': porGrupos,
        'hoy': '2027-03-10',
        'periodos': [
          {
            'id': 'per-1',
            'nombre': 'Ciclo 2027-I',
            'inicio': '2027-03-01',
            'fin': '2027-07-31',
            'plan_id': null,
            'plan': null,
            'vigente': true,
            'alumnos': 2,
            'grupos': [
              _grupo('gru-m', '5to A', 'manana', 1, cupo: 30, cursos: [
                {
                  'curso_id': 'curso-1',
                  'titulo': 'Cinemática',
                  'docentes': [
                    {'usuario_id': 'usr-doc', 'nombre': 'Rosa Docente'}
                  ],
                  'horarios': [
                    {'id': 'hor-1', 'dia': 1, 'inicio': '08:00', 'fin': '09:30', 'lugar': 'Aula 3'}
                  ],
                }
              ]),
              _grupo('gru-t', '5to B', 'tarde', 1, cupo: 1),
            ],
          }
        ],
      });
  @override
  Future<void> usarMatriculaPorGrupos(bool usar) async {
    porGrupos = usar;
    llamadasMatricula.add('modo:$usar');
  }
  @override
  Future<String> guardarPeriodo({String? id, required String nombre, required String inicio, required String fin, String? planId}) async {
    llamadasMatricula.add('periodo:$nombre:$inicio:$fin');
    return id ?? 'per-nuevo';
  }
  @override
  Future<void> eliminarPeriodo(String id) async => llamadasMatricula.add('borrar-periodo:$id');
  @override
  Future<String> guardarGrupo(String periodoId, {String? id, required String nombre, String? turno, int? cupo}) async {
    llamadasMatricula.add('grupo:$periodoId:$nombre:$turno:$cupo');
    return id ?? 'gru-nuevo';
  }
  @override
  Future<void> eliminarGrupo(String id) async => llamadasMatricula.add('borrar-grupo:$id');
  @override
  Future<void> cursoEnGrupo(String grupoId, String cursoId, {required bool poner}) async =>
      llamadasMatricula.add('curso:$grupoId:$cursoId:$poner');
  @override
  Future<String> guardarHorario(String grupoId,
      {String? id, required String cursoId, required int dia, required String inicio, required String fin, String? lugar}) async {
    llamadasMatricula.add('horario:$grupoId:$cursoId:$dia:$inicio-$fin');
    return id ?? 'hor-nuevo';
  }
  @override
  Future<void> eliminarHorario(String id) async => llamadasMatricula.add('borrar-horario:$id');
  @override
  Future<void> docenteACargo(String cursoId, String usuarioId, {String? grupoId, required bool poner}) async =>
      llamadasMatricula.add('docente:$cursoId:$usuarioId:$grupoId:$poner');
  @override
  Future<List<AlumnoGestor>> buscarAlumnos(FiltrosAlumnos f) async {
    llamadasMatricula.add('buscar:${f.texto}:${f.periodo}');
    final todos = [
      AlumnoGestor.fromJson({
        'id': 'aut-1',
        'codigo': 'CAR-2027-0001',
        'nombre': 'Ana Alumna',
        'email': 'ana@correo.pe',
        'acceso': 'vigente',
        'vence': '2027-12-31',
        'cuenta_creada': true,
        'matricula': {
          'matricula_id': 'mat-1',
          'grupo_id': 'gru-m',
          'grupo': '5to A',
          'turno': 'manana',
          'periodo_id': 'per-1',
          'periodo': 'Ciclo 2027-I',
        },
      }),
      AlumnoGestor.fromJson({
        'id': 'aut-2',
        'codigo': 'CAR-2027-0002',
        'nombre': 'Bruno Pérez',
        'email': 'bruno@correo.pe',
        'acceso': 'vigente',
        'vence': '2027-04-30',
        'cuenta_creada': false,
        'matricula': null,
      }),
    ];
    return todos.where((a) => f.texto.isEmpty || a.nombre.toLowerCase().contains(f.texto.toLowerCase())).toList();
  }
  @override
  Future<String> matricular(String grupoId, String autorizadoId) async {
    llamadasMatricula.add('matricular:$grupoId:$autorizadoId');
    return 'mat-nueva';
  }
  @override
  Future<void> retirarMatricula(String matriculaId) async => llamadasMatricula.add('retirar:$matriculaId');
  @override
  Future<String> trasladar(String matriculaId, String grupoId) async {
    llamadasMatricula.add('trasladar:$matriculaId:$grupoId');
    return 'mat-trasladada';
  }
  @override
  Future<void> asignarCursoAlumno(String autorizadoId, String cursoId, String periodoId, String? tipo) async =>
      llamadasMatricula.add('asignar:$autorizadoId:$cursoId:$tipo');
  @override
  Future<List<MiGrupo>> miMatricula() async => [
        MiGrupo.fromJson({'periodo': 'Ciclo 2027-I', 'inicio': '2027-03-01', 'fin': '2027-07-31', 'grupo': '5to A', 'turno': 'manana'})
      ];
  @override
  Future<List<EventoCalendario>> calendario(String desde, String hasta, {String? grupoId}) async {
    llamadasMatricula.add('calendario:$desde:$hasta');
    return [
      EventoCalendario.fromJson({
        'fecha': '2027-03-08',
        'inicio': '08:00',
        'fin': '09:30',
        'curso_id': 'curso-1',
        'curso': 'Cinemática',
        'grupo': '5to A',
        'turno': 'manana',
        'lugar': 'Aula 3',
        'docentes': ['Rosa Docente'],
      }),
      EventoCalendario.fromJson({
        'fecha': '2027-03-10',
        'inicio': '15:00',
        'fin': '16:30',
        'curso_id': 'curso-2',
        'curso': 'Óptica básica',
        'grupo': '5to A',
        'turno': 'manana',
        'lugar': null,
        'docentes': [],
      }),
    ];
  }

  // ----- Mi perfil y Ajustes -----
  Map<String, dynamic> perfilJson = {
    'nombre': 'Ana Alumna',
    'email': 'ana@correo.pe',
    'telefono': null,
    'foto': null,
    'codigo': 'CAR-2027-0001',
    'roles': ['alumno'],
    'preferencias': {'tema': 'sistema', 'idioma': 'es', 'avisos_acceso': true, 'avisos_clases': true},
  };
  final List<String> llamadasCuenta = [];
  @override
  Future<MiPerfil> miPerfil() async => MiPerfil.fromJson(perfilJson);
  @override
  Future<void> guardarMiPerfil(String nombre, String? telefono) async {
    llamadasCuenta.add('perfil:$nombre:$telefono');
    perfilJson = {...perfilJson, 'nombre': nombre.trim(), 'telefono': telefono};
  }
  @override
  Future<void> guardarMiFoto(String? foto) async {
    llamadasCuenta.add('foto:${foto == null ? 'quitar' : 'poner'}');
    perfilJson = {...perfilJson, 'foto': foto};
  }
  @override
  Future<PreferenciasCuenta> guardarPreferencias(Map<String, Object> cambios) async {
    llamadasCuenta.add('prefs:$cambios');
    final p = {...(perfilJson['preferencias'] as Map<String, dynamic>), ...cambios};
    perfilJson = {...perfilJson, 'preferencias': p};
    return PreferenciasCuenta.fromJson(p);
  }

  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName} no se usa en esta prueba');
}

/// Subidor falso: "envía" al instante y anota qué pedazo se pidió.
class SubidorFalso implements SubidorArchivos {
  final envios = <String>[];
  int fallarEnLaParte = 0;
  @override
  bool get disponible => true;
  List<ArchivoElegido> elegidos = const [ArchivoElegido(nombre: 'clase.mp4', tamano: 1000)];
  @override
  Future<String> fotoAchicada(ArchivoElegido archivo, {int lado = 256}) async => 'data:image/jpeg;base64,AAAA';
  @override
  Future<List<ArchivoElegido>> elegir({required List<String> extensiones}) async => elegidos;
  @override
  Future<String?> enviar(String url, ArchivoElegido archivo,
      {required int inicio,
      required int fin,
      String? tipoContenido,
      required void Function(int enviados) alProgreso,
      required Cancelacion cancelacion}) async {
    if (fallarEnLaParte > 0 && url.endsWith('/parte/$fallarEnLaParte')) throw StateError('red caída');
    envios.add('$inicio-$fin${tipoContenido == null ? '' : ':$tipoContenido'}');
    alProgreso(fin - inicio);
    return '"etag-${envios.length}"';
  }
}
