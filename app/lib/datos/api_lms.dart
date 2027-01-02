import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
import '../dominio/ejercicios.dart';
import '../dominio/materiales.dart';
import '../dominio/cuenta.dart';
import '../dominio/matricula.dart';
import '../dominio/modelos.dart';

/// PUERTO del lado de la app: lo que la UI necesita del backend.
/// La UI depende de esta interfaz, no de HTTP. Para pruebas o para un
/// modo sin conexión se puede crear otra implementación.
abstract class RepositorioLms {
  Future<Estadisticas> estadisticas();
  Future<Catalogo> catalogo({String? busqueda});
  Future<DetalleCurso> curso(String id);
  Future<void> inscribirme(String cursoId);
  Future<ContenidoLeccion> contenido(String leccionId);
  Future<void> completar(String leccionId);
  Future<List<MiCurso>> miAprendizaje();
  Future<Evaluacion> evaluacion(String id);
  Future<ResultadoIntento> rendir(String evaluacionId, Map<String, Set<String>> respuestas);
  Future<Certificado> verificar(String codigo);

  // Gestión. La app muestra u oculta estas pantallas según el rol, pero
  // quien decide de verdad es la base: si alguien llama sin permiso,
  // recibe 403.
  Future<MiContexto> miContexto();
  Future<MiPerfil> miPerfil();
  Future<void> guardarMiPerfil(String nombre, String? telefono);
  Future<void> guardarMiFoto(String? foto);
  Future<PreferenciasCuenta> guardarPreferencias(Map<String, Object> cambios);
  Future<PanelDocente> panelDocente();
  Future<String> crearCurso(String titulo, String descripcion);
  Future<void> publicarCurso(String cursoId);
  Future<void> editarCurso(String cursoId, String titulo, String descripcion);
  /// 'borrador' o 'archivado' (publicar va por [publicarCurso]).
  Future<void> cambiarEstadoCurso(String cursoId, String estado);
  Future<void> eliminarCurso(String cursoId);
  Future<void> restaurarCurso(String cursoId);
  /// Vuelve el curso a como estaba antes del último cambio.
  Future<String> deshacerCurso(String cursoId);
  Future<List<CursoEnPapelera>> papelera();
  // Matrícula por grupos
  Future<EstructuraMatricula> estructuraMatricula();
  Future<void> usarMatriculaPorGrupos(bool usar);
  Future<String> guardarPeriodo({String? id, required String nombre, required String inicio, required String fin, String? planId});
  Future<void> eliminarPeriodo(String id);
  Future<String> guardarGrupo(String periodoId, {String? id, required String nombre, String? turno, int? cupo});
  Future<void> eliminarGrupo(String id);
  Future<void> cursoEnGrupo(String grupoId, String cursoId, {required bool poner});
  Future<String> guardarHorario(String grupoId,
      {String? id, required String cursoId, required int dia, required String inicio, required String fin, String? lugar});
  Future<void> eliminarHorario(String id);
  Future<void> docenteACargo(String cursoId, String usuarioId, {String? grupoId, required bool poner});
  Future<List<AlumnoGestor>> buscarAlumnos(FiltrosAlumnos f);
  Future<String> matricular(String grupoId, String autorizadoId);
  Future<void> retirarMatricula(String matriculaId);
  Future<String> trasladar(String matriculaId, String grupoId);
  Future<void> asignarCursoAlumno(String autorizadoId, String cursoId, String periodoId, String? tipo);
  Future<List<MiGrupo>> miMatricula();
  Future<List<EventoCalendario>> calendario(String desde, String hasta, {String? grupoId});
  Future<void> eliminarCursoDefinitivo(String cursoId);
  Future<String> crearModulo(String cursoId, String titulo);
  Future<void> eliminarModulo(String moduloId);
  Future<String> crearLeccion(String moduloId,
      {required String titulo, required String tipo, int? duracionMin, String cuerpo = '', String? urlVideo});
  Future<void> eliminarLeccion(String leccionId);
  Future<String> crearEvaluacion(String cursoId,
      {required String titulo,
      String? moduloId,
      double notaAprobacion = 60,
      int maxIntentos = 3,
      required List<PreguntaNueva> preguntas});
  Future<List<NotaAlumno>> notas(String cursoId);
  Future<List<FilaReporte>> reporte();
  Future<List<Miembro>> miembros();
  Future<void> asignarRol(String usuarioId, String rol);
  Future<void> quitarRol(String usuarioId, String rol);

  // /cartec-dashboard (solo admin): correos autorizados, pagos, planes y equipo.
  Future<List<AlumnoAutorizado>> autorizados();
  Future<PeriodoDado> autorizar({required String email, required String nombre, required PeriodoNuevo periodo});
  Future<void> editarAutorizado(String id, {required String email, required String nombre});
  Future<PeriodoDado> renovarAcceso(String id, PeriodoNuevo periodo);
  Future<void> revocarAcceso(String id, {String? motivo});
  Future<void> restaurarAcceso(String id);
  Future<List<PagoHistorial>> pagos({String? autorizadoId});
  Future<PerfilAlumno> perfilAlumno(String autorizadoId);
  Future<List<PlanSuscripcion>> planes();
  Future<String> crearPlan({required String nombre, required int duracionDias, required int precioCentimos});
  Future<void> activarPlan(String planId, bool activo);
  Future<void> darRolPorCorreo(String email, String rol);

  // Materiales. La API solo firma URL: el archivo va directo a S3.
  Future<List<MaterialCurso>> materiales(String cursoId);

  // Práctica y Refuerzo
  Future<List<Ejercicio>> ejercicios(String cursoId);
  Future<void> crearEjercicio(String cursoId, EjercicioNuevo e);
  Future<void> crearVariante(String origenId, EjercicioNuevo e);
  Future<int> generarVariantes(String cursoId, String origenId, {required String grado, required int cantidad, String? nivel});
  Future<void> publicarEjercicio(String id, {bool publicar = true});
  Future<void> borrarEjercicio(String id);
  Future<RevisionEjercicio> revisarEjercicio(String id, String letra);
  Future<List<PedidoEjercicios>> pedidosEjercicios(String cursoId);
  Future<void> crearPedidoEjercicios(String cursoId, NuevoPedido p, {String? materialId, String? ejercicioId});
  Future<void> cancelarPedidoEjercicios(String pedidoId);
  Future<PlanSubida> prepararSubida(String cursoId,
      {required String titulo, required String nombreArchivo, required String tipoMime, required int tamanoBytes, String? moduloId, String? leccionId, String seccion = 'material'});
  Future<void> reubicarMaterial(String materialId, {String? moduloId, String? leccionId, required String seccion});
  Future<Map<int, String>> urlsPartes(String materialId, String uploadId, List<int> numeros);
  Future<String> completarSubida(String materialId, {String? uploadId, Map<int, String> etags = const {}});
  Future<void> cancelarSubida(String materialId, {String? uploadId});
  Future<EnlaceMaterial> enlaceMaterial(String materialId);
  Future<List<AperturasAlumno>> aperturas(String cursoId, {int dias = 7});
  Future<void> eliminarMaterial(String materialId);
}

/// Tokens que maneja la sesión (ver estado/sesion.dart).
abstract class FuenteDeTokens {
  /// Token de acceso vigente, renovándolo si hace falta. null = visitante.
  Future<String?> tokenVigente();

  /// Se llama cuando la API respondió 401 con un token: fuerza renovar.
  Future<String?> forzarRenovacion();
}

/// ADAPTADOR HTTP: implementa el puerto hablando con la API Rust.
class ApiLms implements RepositorioLms {
  ApiLms(this._tokens, {http.Client? cliente}) : _http = cliente ?? http.Client();

  final FuenteDeTokens _tokens;
  final http.Client _http;
  static const _tiempo = Duration(seconds: 30);

  Uri _uri(String ruta, [Map<String, String>? q]) =>
      Uri.parse('${Config.apiUrl}$ruta').replace(queryParameters: q == null || q.isEmpty ? null : q);

  String get _inst => Uri.encodeComponent(Config.institucion);

  Future<dynamic> _pedir(String metodo, String ruta,
      {Map<String, String>? q, Object? cuerpo, bool conSesion = true}) async {
    Future<http.Response> hacer(String? token) {
      final cabeceras = <String, String>{
        'accept': 'application/json',
        if (cuerpo != null) 'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
      };
      final uri = _uri(ruta, q);
      final peticion = switch (metodo) {
        'POST' => _http.post(uri, headers: cabeceras, body: jsonEncode(cuerpo ?? {})),
        'PATCH' => _http.patch(uri, headers: cabeceras, body: jsonEncode(cuerpo ?? {})),
        'DELETE' => _http.delete(uri, headers: cabeceras),
        'GET' => _http.get(uri, headers: cabeceras),
        _ => throw ArgumentError('Método HTTP no soportado: $metodo'),
      };
      return peticion.timeout(_tiempo);
    }

    var token = conSesion ? await _tokens.tokenVigente() : null;
    var r = await _conReintentos(metodo, () => hacer(token));
    if (r.statusCode == 401 && token != null) {
      // El token pudo vencer entre medio: renovamos una vez y reintentamos.
      token = await _tokens.forzarRenovacion();
      r = await hacer(token);
    }
    return decodificar(r);
  }

  /// La base de preview "duerme" tras unos minutos sin uso y la primera
  /// consulta puede fallar mientras despierta. Solo las lecturas (GET) se
  /// repiten, hasta 2 veces con una pausa corta: repetir una escritura
  /// podría duplicarla.
  static const pausaReintento = Duration(seconds: 2);
  Future<http.Response> _conReintentos(String metodo, Future<http.Response> Function() hacer) async {
    if (metodo != 'GET') return hacer();
    for (var intento = 0;; intento++) {
      final ultimo = intento == 2;
      try {
        final r = await hacer();
        if (ultimo || !{502, 503, 504}.contains(r.statusCode)) return r;
      } on Exception {
        if (ultimo) rethrow;
      }
      await Future<void>.delayed(pausaReintento * (intento + 1));
    }
  }

  static dynamic decodificar(http.Response r) {
    final texto = utf8.decode(r.bodyBytes);
    final datos = texto.isEmpty ? null : jsonDecode(texto);
    if (r.statusCode >= 200 && r.statusCode < 300) return datos;
    if (datos is Map<String, dynamic>) {
      throw ErrorLms(r.statusCode, '${datos['error'] ?? 'ERROR'}', '${datos['mensaje'] ?? 'Algo salió mal.'}');
    }
    throw ErrorLms(r.statusCode, 'ERROR', 'El servidor respondió ${r.statusCode}.');
  }

  @override
  Future<Estadisticas> estadisticas() async =>
      Estadisticas.fromJson(await _pedir('GET', '/v1/instituciones/$_inst/estadisticas', conSesion: false));

  @override
  Future<Catalogo> catalogo({String? busqueda}) async => Catalogo.fromJson(await _pedir(
      'GET', '/v1/instituciones/$_inst/cursos',
      q: {if (busqueda != null && busqueda.trim().isNotEmpty) 'q': busqueda.trim()}));

  @override
  Future<DetalleCurso> curso(String id) async => DetalleCurso.fromJson(await _pedir('GET', '/v1/cursos/$id'));

  @override
  Future<void> inscribirme(String cursoId) => _pedir('POST', '/v1/instituciones/$_inst/cursos/$cursoId/inscripcion');

  @override
  Future<ContenidoLeccion> contenido(String leccionId) async =>
      ContenidoLeccion.fromJson(await _pedir('GET', '/v1/lecciones/$leccionId/contenido'));

  @override
  Future<void> completar(String leccionId) => _pedir('POST', '/v1/lecciones/$leccionId/completar');

  @override
  Future<List<MiCurso>> miAprendizaje() async => ((await _pedir('GET', '/v1/mi-aprendizaje')) as List)
      .map((c) => MiCurso.fromJson(c as Map<String, dynamic>))
      .toList();

  @override
  Future<Evaluacion> evaluacion(String id) async => Evaluacion.fromJson(await _pedir('GET', '/v1/evaluaciones/$id'));

  @override
  Future<ResultadoIntento> rendir(String evaluacionId, Map<String, Set<String>> respuestas) async =>
      ResultadoIntento.fromJson(await _pedir('POST', '/v1/evaluaciones/$evaluacionId/intentos', cuerpo: {
        'respuestas': [
          for (final e in respuestas.entries) {'pregunta_id': e.key, 'opciones': e.value.toList()}
        ]
      }));

  @override
  Future<Certificado> verificar(String codigo) async => Certificado.fromJson(
      await _pedir('GET', '/v1/certificados/${Uri.encodeComponent(codigo.trim())}', conSesion: false));

  // ----------------------------- Gestión ------------------------------

  static String _id(dynamic j) => (j as Map<String, dynamic>)['id'] as String;
  static List<T> _lista<T>(dynamic j, T Function(Map<String, dynamic>) f) =>
      (j as List).map((e) => f(e as Map<String, dynamic>)).toList();

  @override
  Future<MiContexto> miContexto() async => MiContexto.fromJson(await _pedir('GET', '/v1/instituciones/$_inst/yo'));

  @override
  Future<MiPerfil> miPerfil() async => MiPerfil.fromJson(await _pedir('GET', '/v1/instituciones/$_inst/mi-perfil'));

  @override
  Future<void> guardarMiPerfil(String nombre, String? telefono) =>
      _pedir('POST', '/v1/mi-perfil', cuerpo: {'nombre': nombre.trim(), 'telefono': telefono?.trim()});

  @override
  Future<void> guardarMiFoto(String? foto) => _pedir('POST', '/v1/mi-perfil/foto', cuerpo: {'foto': foto});

  @override
  Future<PreferenciasCuenta> guardarPreferencias(Map<String, Object> cambios) async =>
      PreferenciasCuenta.fromJson(await _pedir('POST', '/v1/mi-perfil/preferencias', cuerpo: cambios));

  @override
  Future<PanelDocente> panelDocente() async =>
      PanelDocente.fromJson(await _pedir('GET', '/v1/instituciones/$_inst/panel-docente'));

  @override
  Future<String> crearCurso(String titulo, String descripcion) async => _id(await _pedir(
      'POST', '/v1/instituciones/$_inst/cursos',
      cuerpo: {'titulo': titulo.trim(), 'descripcion': descripcion.trim()}));

  @override
  Future<void> publicarCurso(String cursoId) => _pedir('POST', '/v1/cursos/$cursoId/publicar');

  @override
  Future<void> editarCurso(String cursoId, String titulo, String descripcion) =>
      _pedir('PATCH', '/v1/cursos/$cursoId', cuerpo: {'titulo': titulo.trim(), 'descripcion': descripcion.trim()});

  @override
  Future<void> cambiarEstadoCurso(String cursoId, String estado) =>
      _pedir('POST', '/v1/cursos/$cursoId/estado', cuerpo: {'estado': estado});

  @override
  Future<void> eliminarCurso(String cursoId) => _pedir('DELETE', '/v1/cursos/$cursoId');

  @override
  Future<void> restaurarCurso(String cursoId) => _pedir('POST', '/v1/cursos/$cursoId/restaurar');

  @override
  Future<String> deshacerCurso(String cursoId) async =>
      ((await _pedir('POST', '/v1/cursos/$cursoId/deshacer')) as Map<String, dynamic>)['deshecho'] as String;

  @override
  Future<EstructuraMatricula> estructuraMatricula() async =>
      EstructuraMatricula.fromJson(await _pedir('GET', '/v1/instituciones/$_inst/matricula') as Map<String, dynamic>);

  @override
  Future<void> usarMatriculaPorGrupos(bool usar) =>
      _pedir('POST', '/v1/instituciones/$_inst/matricula/modo', cuerpo: {'usar': usar});

  @override
  Future<String> guardarPeriodo({String? id, required String nombre, required String inicio, required String fin, String? planId}) async =>
      _id(await _pedir('POST', '/v1/instituciones/$_inst/periodos',
          cuerpo: {'id': id, 'nombre': nombre.trim(), 'inicio': inicio, 'fin': fin, 'plan_id': planId}));

  @override
  Future<void> eliminarPeriodo(String id) => _pedir('DELETE', '/v1/periodos/${Uri.encodeComponent(id)}');

  @override
  Future<String> guardarGrupo(String periodoId, {String? id, required String nombre, String? turno, int? cupo}) async =>
      _id(await _pedir('POST', '/v1/periodos/${Uri.encodeComponent(periodoId)}/grupos',
          cuerpo: {'id': id, 'nombre': nombre.trim(), 'turno': turno, 'cupo': cupo}));

  @override
  Future<void> eliminarGrupo(String id) => _pedir('DELETE', '/v1/grupos/${Uri.encodeComponent(id)}');

  @override
  Future<void> cursoEnGrupo(String grupoId, String cursoId, {required bool poner}) =>
      _pedir('POST', '/v1/grupos/${Uri.encodeComponent(grupoId)}/cursos', cuerpo: {'curso_id': cursoId, 'poner': poner});

  @override
  Future<String> guardarHorario(String grupoId,
          {String? id, required String cursoId, required int dia, required String inicio, required String fin, String? lugar}) async =>
      _id(await _pedir('POST', '/v1/grupos/${Uri.encodeComponent(grupoId)}/horarios',
          cuerpo: {'id': id, 'curso_id': cursoId, 'dia': dia, 'inicio': inicio, 'fin': fin, 'lugar': lugar}));

  @override
  Future<void> eliminarHorario(String id) => _pedir('DELETE', '/v1/horarios/${Uri.encodeComponent(id)}');

  @override
  Future<void> docenteACargo(String cursoId, String usuarioId, {String? grupoId, required bool poner}) =>
      _pedir('POST', '/v1/cursos/${Uri.encodeComponent(cursoId)}/docentes',
          cuerpo: {'grupo_id': grupoId, 'usuario_id': usuarioId, 'poner': poner});

  @override
  Future<List<AlumnoGestor>> buscarAlumnos(FiltrosAlumnos f) async {
    final q = Uri(queryParameters: f.consulta.isEmpty ? null : f.consulta).query;
    return _lista(await _pedir('GET', '/v1/instituciones/$_inst/alumnos/buscar${q.isEmpty ? '' : '?$q'}'), AlumnoGestor.fromJson);
  }

  @override
  Future<String> matricular(String grupoId, String autorizadoId) async =>
      _id(await _pedir('POST', '/v1/grupos/${Uri.encodeComponent(grupoId)}/matriculas', cuerpo: {'autorizado_id': autorizadoId}));

  @override
  Future<void> retirarMatricula(String matriculaId) => _pedir('POST', '/v1/matriculas/${Uri.encodeComponent(matriculaId)}/retirar');

  @override
  Future<String> trasladar(String matriculaId, String grupoId) async =>
      _id(await _pedir('POST', '/v1/matriculas/${Uri.encodeComponent(matriculaId)}/trasladar', cuerpo: {'grupo_id': grupoId}));

  @override
  Future<void> asignarCursoAlumno(String autorizadoId, String cursoId, String periodoId, String? tipo) =>
      _pedir('POST', '/v1/alumnos/${Uri.encodeComponent(autorizadoId)}/cursos',
          cuerpo: {'curso_id': cursoId, 'periodo_id': periodoId, 'tipo': tipo});

  @override
  Future<List<MiGrupo>> miMatricula() async => _lista(await _pedir('GET', '/v1/instituciones/$_inst/mi-matricula'), MiGrupo.fromJson);

  @override
  Future<List<EventoCalendario>> calendario(String desde, String hasta, {String? grupoId}) async => _lista(
      await _pedir('GET', '/v1/instituciones/$_inst/calendario?desde=$desde&hasta=$hasta${grupoId == null ? '' : '&grupo=$grupoId'}'),
      EventoCalendario.fromJson);

  @override
  Future<List<CursoEnPapelera>> papelera() async =>
      _lista(await _pedir('GET', '/v1/instituciones/$_inst/papelera'), CursoEnPapelera.fromJson);

  @override
  Future<void> eliminarCursoDefinitivo(String cursoId) => _pedir('DELETE', '/v1/cursos/$cursoId/definitivo');

  @override
  Future<String> crearModulo(String cursoId, String titulo) async =>
      _id(await _pedir('POST', '/v1/cursos/$cursoId/modulos', cuerpo: {'titulo': titulo.trim()}));

  @override
  Future<void> eliminarModulo(String moduloId) => _pedir('DELETE', '/v1/modulos/$moduloId');

  @override
  Future<String> crearLeccion(String moduloId,
          {required String titulo, required String tipo, int? duracionMin, String cuerpo = '', String? urlVideo}) async =>
      _id(await _pedir('POST', '/v1/modulos/$moduloId/lecciones', cuerpo: {
        'titulo': titulo.trim(),
        'tipo': tipo,
        'duracion_min': duracionMin,
        'cuerpo': cuerpo,
        'url_video': (urlVideo == null || urlVideo.trim().isEmpty) ? null : urlVideo.trim(),
      }));

  @override
  Future<void> eliminarLeccion(String leccionId) => _pedir('DELETE', '/v1/lecciones/$leccionId');

  @override
  Future<String> crearEvaluacion(String cursoId,
          {required String titulo,
          String? moduloId,
          double notaAprobacion = 60,
          int maxIntentos = 3,
          required List<PreguntaNueva> preguntas}) async =>
      _id(await _pedir('POST', '/v1/cursos/$cursoId/evaluaciones', cuerpo: {
        'titulo': titulo.trim(),
        'modulo_id': moduloId,
        'nota_aprobacion': notaAprobacion,
        'max_intentos': maxIntentos,
        'preguntas': [for (final p in preguntas) p.toJson()],
      }));

  @override
  Future<List<NotaAlumno>> notas(String cursoId) async =>
      _lista(await _pedir('GET', '/v1/cursos/$cursoId/notas'), NotaAlumno.fromJson);

  @override
  Future<List<FilaReporte>> reporte() async =>
      _lista(await _pedir('GET', '/v1/instituciones/$_inst/reporte'), FilaReporte.fromJson);

  @override
  Future<List<Miembro>> miembros() async =>
      _lista(await _pedir('GET', '/v1/instituciones/$_inst/miembros'), Miembro.fromJson);

  @override
  Future<void> asignarRol(String usuarioId, String rol) => _pedir(
      'POST', '/v1/instituciones/$_inst/miembros/${Uri.encodeComponent(usuarioId)}/roles',
      cuerpo: {'rol': rol});

  @override
  Future<void> quitarRol(String usuarioId, String rol) => _pedir(
      'DELETE', '/v1/instituciones/$_inst/miembros/${Uri.encodeComponent(usuarioId)}/roles/${Uri.encodeComponent(rol)}');

  @override
  Future<List<AlumnoAutorizado>> autorizados() async =>
      _lista(await _pedir('GET', '/v1/instituciones/$_inst/autorizados'), AlumnoAutorizado.fromJson);

  @override
  Future<PeriodoDado> autorizar({required String email, required String nombre, required PeriodoNuevo periodo}) async =>
      PeriodoDado.fromJson(await _pedir('POST', '/v1/instituciones/$_inst/autorizados',
          cuerpo: {'email': email.trim(), 'nombre': nombre.trim(), ...periodo.toJson()}));

  @override
  Future<void> editarAutorizado(String id, {required String email, required String nombre}) =>
      _pedir('POST', '/v1/autorizados/${Uri.encodeComponent(id)}', cuerpo: {'email': email.trim(), 'nombre': nombre.trim()});

  @override
  Future<PeriodoDado> renovarAcceso(String id, PeriodoNuevo periodo) async => PeriodoDado.fromJson(
      await _pedir('POST', '/v1/autorizados/${Uri.encodeComponent(id)}/renovar', cuerpo: periodo.toJson()));

  @override
  Future<void> revocarAcceso(String id, {String? motivo}) => _pedir('POST', '/v1/autorizados/${Uri.encodeComponent(id)}/revocar',
      cuerpo: {if (motivo != null && motivo.trim().isNotEmpty) 'motivo': motivo.trim()});

  @override
  Future<void> restaurarAcceso(String id) => _pedir('POST', '/v1/autorizados/${Uri.encodeComponent(id)}/restaurar');

  @override
  Future<PerfilAlumno> perfilAlumno(String autorizadoId) async => PerfilAlumno.fromJson(
      await _pedir('GET', '/v1/autorizados/${Uri.encodeComponent(autorizadoId)}/perfil') as Map<String, dynamic>);

  @override
  Future<List<PagoHistorial>> pagos({String? autorizadoId}) async => _lista(
      await _pedir('GET', '/v1/instituciones/$_inst/pagos', q: {if (autorizadoId != null) 'autorizado': autorizadoId}),
      PagoHistorial.fromJson);

  @override
  Future<void> darRolPorCorreo(String email, String rol) =>
      _pedir('POST', '/v1/instituciones/$_inst/equipo', cuerpo: {'email': email.trim(), 'rol': rol});

  @override
  Future<List<PlanSuscripcion>> planes() async =>
      _lista(await _pedir('GET', '/v1/instituciones/$_inst/planes'), PlanSuscripcion.fromJson);

  @override
  Future<String> crearPlan({required String nombre, required int duracionDias, required int precioCentimos}) async =>
      (await _pedir('POST', '/v1/instituciones/$_inst/planes',
              cuerpo: {'nombre': nombre, 'duracion_dias': duracionDias, 'precio_centimos': precioCentimos}))['id']
          as String;

  @override
  Future<void> activarPlan(String planId, bool activo) =>
      _pedir('POST', '/v1/planes/${Uri.encodeComponent(planId)}/activo', cuerpo: {'activo': activo});

  @override
  Future<List<Ejercicio>> ejercicios(String cursoId) async =>
      _lista(await _pedir('GET', '/v1/cursos/${Uri.encodeComponent(cursoId)}/ejercicios'), Ejercicio.fromJson);

  @override
  Future<void> crearEjercicio(String cursoId, EjercicioNuevo e) =>
      _pedir('POST', '/v1/cursos/${Uri.encodeComponent(cursoId)}/ejercicios', cuerpo: e.toJson());

  @override
  Future<void> crearVariante(String origenId, EjercicioNuevo e) =>
      _pedir('POST', '/v1/ejercicios/${Uri.encodeComponent(origenId)}/variantes', cuerpo: e.toJson()..remove('fuente'));

  @override
  Future<int> generarVariantes(String cursoId, String origenId, {required String grado, required int cantidad, String? nivel}) async {
    final r = await _pedir('POST', '/v1/ejercicios/${Uri.encodeComponent(origenId)}/variantes/generar',
        cuerpo: {'curso': cursoId, 'grado': grado.trim(), 'cantidad': cantidad, if (nivel != null) 'nivel': nivel});
    return ((r as Map<String, dynamic>)['creadas'] as List).length;
  }

  @override
  Future<void> publicarEjercicio(String id, {bool publicar = true}) =>
      _pedir('POST', '/v1/ejercicios/${Uri.encodeComponent(id)}/publicar', cuerpo: {'publicar': publicar});

  @override
  Future<void> borrarEjercicio(String id) => _pedir('DELETE', '/v1/ejercicios/${Uri.encodeComponent(id)}');

  @override
  Future<List<PedidoEjercicios>> pedidosEjercicios(String cursoId) async =>
      _lista(await _pedir('GET', '/v1/cursos/${Uri.encodeComponent(cursoId)}/pedidos-ejercicios'), PedidoEjercicios.fromJson);

  @override
  Future<void> crearPedidoEjercicios(String cursoId, NuevoPedido p, {String? materialId, String? ejercicioId}) =>
      _pedir('POST', '/v1/cursos/${Uri.encodeComponent(cursoId)}/pedidos-ejercicios', cuerpo: {
        ...p.toJson(),
        if (materialId != null) 'material_id': materialId,
        if (ejercicioId != null) 'ejercicio_id': ejercicioId,
      });

  @override
  Future<void> cancelarPedidoEjercicios(String pedidoId) =>
      _pedir('POST', '/v1/pedidos-ejercicios/${Uri.encodeComponent(pedidoId)}/cancelar');

  @override
  Future<RevisionEjercicio> revisarEjercicio(String id, String letra) async => RevisionEjercicio.fromJson(
      await _pedir('POST', '/v1/ejercicios/${Uri.encodeComponent(id)}/revisar', cuerpo: {'letra': letra}) as Map<String, dynamic>);

  @override
  Future<List<MaterialCurso>> materiales(String cursoId) async =>
      _lista(await _pedir('GET', '/v1/cursos/$cursoId/materiales'), MaterialCurso.fromJson);

  @override
  Future<PlanSubida> prepararSubida(String cursoId,
          {required String titulo,
          required String nombreArchivo,
          required String tipoMime,
          required int tamanoBytes,
          String? moduloId,
          String? leccionId,
          String seccion = 'material'}) async =>
      PlanSubida.fromJson(await _pedir('POST', '/v1/cursos/$cursoId/materiales', cuerpo: {
        'titulo': titulo.trim(),
        'nombre_archivo': nombreArchivo,
        'tipo_mime': tipoMime,
        'tamano_bytes': tamanoBytes,
        'modulo_id': moduloId,
        'leccion_id': leccionId,
        if (seccion != 'material') 'seccion': seccion,
      }) as Map<String, dynamic>);

  @override
  Future<void> reubicarMaterial(String materialId, {String? moduloId, String? leccionId, required String seccion}) =>
      _pedir('PATCH', '/v1/materiales/${Uri.encodeComponent(materialId)}',
          cuerpo: {'modulo_id': moduloId, 'leccion_id': leccionId, 'seccion': seccion});

  @override
  Future<Map<int, String>> urlsPartes(String materialId, String uploadId, List<int> numeros) async =>
      urlsDeJson(await _pedir('POST', '/v1/materiales/$materialId/partes', cuerpo: {'upload_id': uploadId, 'numeros': numeros})
          as List);

  @override
  Future<String> completarSubida(String materialId, {String? uploadId, Map<int, String> etags = const {}}) async {
    final r = await _pedir('POST', '/v1/materiales/$materialId/completar', cuerpo: {
      'upload_id': uploadId,
      'partes': [for (final e in etags.entries) {'numero': e.key, 'etag': e.value}],
    });
    return (r as Map<String, dynamic>)['estado'] as String;
  }

  @override
  Future<void> cancelarSubida(String materialId, {String? uploadId}) =>
      _pedir('POST', '/v1/materiales/$materialId/cancelar', cuerpo: {'upload_id': uploadId});

  @override
  Future<EnlaceMaterial> enlaceMaterial(String materialId) async =>
      EnlaceMaterial.fromJson(await _pedir('GET', '/v1/materiales/$materialId/enlace') as Map<String, dynamic>);

  @override
  Future<List<AperturasAlumno>> aperturas(String cursoId, {int dias = 7}) async =>
      ((await _pedir('GET', '/v1/cursos/$cursoId/aperturas', q: {'dias': '$dias'})) as List)
          .map((e) => AperturasAlumno.fromJson(e as Map<String, dynamic>))
          .toList();

  @override
  Future<void> eliminarMaterial(String materialId) => _pedir('DELETE', '/v1/materiales/$materialId');
}
