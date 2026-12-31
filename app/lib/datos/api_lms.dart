import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';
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
        _ => _http.get(uri, headers: cabeceras),
      };
      return peticion.timeout(_tiempo);
    }

    var token = conSesion ? await _tokens.tokenVigente() : null;
    var r = await hacer(token);
    if (r.statusCode == 401 && token != null) {
      // El token pudo vencer entre medio: renovamos una vez y reintentamos.
      token = await _tokens.forzarRenovacion();
      r = await hacer(token);
    }
    return decodificar(r);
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
}
