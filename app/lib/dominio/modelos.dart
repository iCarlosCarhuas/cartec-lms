// Modelos de la app. Son el "dominio" del cliente: la UI solo conoce
// estas clases, nunca el JSON crudo ni la URL de la API.

class Institucion {
  final String id, slug, nombre;
  final bool registroAbierto;
  Institucion.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        slug = j['slug'] as String,
        nombre = j['nombre'] as String,
        registroAbierto = j['registro_abierto'] as bool;
}

class Curso {
  final String id, titulo, descripcion, estado;
  final String? categoria;
  Curso.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        descripcion = j['descripcion'] as String,
        estado = j['estado'] as String,
        categoria = j['categoria'] as String?;
}

class Catalogo {
  final Institucion institucion;
  final List<Curso> cursos;
  Catalogo.fromJson(Map<String, dynamic> j)
      : institucion = Institucion.fromJson(j['institucion'] as Map<String, dynamic>),
        cursos = (j['cursos'] as List).map((c) => Curso.fromJson(c as Map<String, dynamic>)).toList();
}

class Avance {
  final int completadas, total;
  final double porcentaje;
  Avance.fromJson(Map<String, dynamic> j)
      : completadas = j['completadas'] as int,
        total = j['total'] as int,
        porcentaje = (j['porcentaje'] as num).toDouble();
}

class Leccion {
  final String id, titulo, tipo;
  final int? duracionMin;
  final bool completada;
  Leccion.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        tipo = j['tipo'] as String,
        duracionMin = j['duracion_min'] as int?,
        completada = j['completada'] as bool;
}

class Modulo {
  final String id, titulo;
  final List<Leccion> lecciones;
  Modulo.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        lecciones = (j['lecciones'] as List).map((l) => Leccion.fromJson(l as Map<String, dynamic>)).toList();
}

class EvaluacionResumen {
  final String id, titulo;
  final bool esFinal;
  EvaluacionResumen.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        esFinal = j['es_final'] as bool;
}

class DetalleCurso {
  final Curso curso;
  final List<Modulo> modulos;
  final int totalLecciones, duracionTotalMin;
  final bool inscrito;
  final Avance? avance;
  final List<EvaluacionResumen> evaluaciones;
  DetalleCurso.fromJson(Map<String, dynamic> j)
      : curso = Curso.fromJson(j['curso'] as Map<String, dynamic>),
        modulos = (j['modulos'] as List).map((m) => Modulo.fromJson(m as Map<String, dynamic>)).toList(),
        totalLecciones = j['total_lecciones'] as int,
        duracionTotalMin = j['duracion_total_min'] as int,
        inscrito = j['inscrito'] as bool,
        avance = j['avance'] == null ? null : Avance.fromJson(j['avance'] as Map<String, dynamic>),
        evaluaciones =
            (j['evaluaciones'] as List).map((e) => EvaluacionResumen.fromJson(e as Map<String, dynamic>)).toList();
}

class ContenidoLeccion {
  final String cuerpo;
  final String? urlVideo;
  final bool tieneArchivo;
  ContenidoLeccion.fromJson(Map<String, dynamic> j)
      : cuerpo = j['cuerpo'] as String,
        urlVideo = j['url_video'] as String?,
        tieneArchivo = j['tiene_archivo'] as bool;
}

class MiCurso {
  final String cursoId, titulo;
  final Avance avance;
  final String? siguienteId, siguienteTitulo;
  MiCurso.fromJson(Map<String, dynamic> j)
      : cursoId = j['curso_id'] as String,
        titulo = j['titulo'] as String,
        avance = Avance.fromJson(j['avance'] as Map<String, dynamic>),
        siguienteId = (j['siguiente'] as Map<String, dynamic>?)?['id'] as String?,
        siguienteTitulo = (j['siguiente'] as Map<String, dynamic>?)?['titulo'] as String?;
}

class Opcion {
  final String id, texto;
  Opcion.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        texto = j['texto'] as String;
}

class Pregunta {
  final String id, enunciado;
  final List<Opcion> opciones;
  Pregunta.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        enunciado = j['enunciado'] as String,
        opciones = (j['opciones'] as List).map((o) => Opcion.fromJson(o as Map<String, dynamic>)).toList();
}

class Evaluacion {
  final String id, titulo;
  final double notaAprobacion;
  final int maxIntentos;
  final bool esFinal;
  final List<Pregunta> preguntas;
  Evaluacion.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        notaAprobacion = (j['nota_aprobacion'] as num).toDouble(),
        maxIntentos = j['max_intentos'] as int,
        esFinal = j['es_final'] as bool,
        preguntas = (j['preguntas'] as List).map((p) => Pregunta.fromJson(p as Map<String, dynamic>)).toList();
}

class ResultadoIntento {
  final int numero, intentosRestantes;
  final double nota, notaAprobacion;
  final bool aprobado;
  final String? certificado;
  ResultadoIntento.fromJson(Map<String, dynamic> j)
      : numero = j['numero'] as int,
        intentosRestantes = j['intentos_restantes'] as int,
        nota = (j['nota'] as num).toDouble(),
        notaAprobacion = (j['nota_aprobacion'] as num).toDouble(),
        aprobado = j['aprobado'] as bool,
        certificado = j['certificado'] as String?;
}

class Certificado {
  final String codigo, institucion, curso, alumno, emitidoEn;
  Certificado.fromJson(Map<String, dynamic> j)
      : codigo = j['codigo'] as String,
        institucion = j['institucion'] as String,
        curso = j['curso'] as String,
        alumno = j['alumno'] as String,
        emitidoEn = j['emitido_en'] as String;
}

class Estadisticas {
  final int cursosActivos, alumnos, certificados;
  final double tasaAprobacion;
  Estadisticas.fromJson(Map<String, dynamic> j)
      : cursosActivos = j['cursos_activos'] as int,
        alumnos = j['alumnos'] as int,
        certificados = j['certificados'] as int,
        tasaAprobacion = (j['tasa_aprobacion'] as num).toDouble();
}

/// Error con significado que viene de la API: {"error": "...", "mensaje": "..."}
class ErrorLms implements Exception {
  final int estado;
  final String codigo, mensaje;
  const ErrorLms(this.estado, this.codigo, this.mensaje);
  bool get pideSesion => estado == 401;
  @override
  String toString() => mensaje;
}
