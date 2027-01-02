// Modelos de la app. Son el "dominio" del cliente: la UI solo conoce
// estas clases, nunca el JSON crudo ni la URL de la API.

import 'video.dart';

export 'video.dart' show VideoExterno;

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
  /// Quién creó el curso y quiénes lo dictan (solo nombres).
  final String? autor;
  final List<String> docentes;
  Curso.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        descripcion = j['descripcion'] as String,
        estado = j['estado'] as String,
        categoria = j['categoria'] as String?,
        autor = j['autor'] as String?,
        docentes = ((j['docentes'] as List?) ?? const []).cast<String>();

  /// "Rosa Quispe" o "Rosa Quispe, con Luis Díaz".
  String? get dictadoPor => textoEquipo(autor, docentes);
}

/// Una línea con el autor y los docentes a cargo, sin repetir.
String? textoEquipo(String? autor, List<String> docentes) {
  final otros = docentes.where((d) => d != autor).toList();
  if (autor == null && otros.isEmpty) return null;
  if (autor == null) return otros.join(', ');
  if (otros.isEmpty) return autor;
  return '$autor, con ${otros.join(', ')}';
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
  final String? moduloId;
  EvaluacionResumen.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        esFinal = j['es_final'] as bool,
        moduloId = j['modulo_id'] as String?;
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
  final VideoExterno? video;
  final bool tieneArchivo;
  ContenidoLeccion.fromJson(Map<String, dynamic> j)
      : cuerpo = j['cuerpo'] as String,
        video = VideoExterno.fromJson(j['video']),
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

// ---------------------------------------------------------------------
// Gestión (docente y admin)
// ---------------------------------------------------------------------

/// Quién soy en la institución. Sirve para ARMAR EL MENÚ, no para dar
/// permisos: la base revisa cada petición con la seguridad por fila.
class MiContexto {
  final String institucion;
  final String? nombre;
  final List<String> roles;
  final bool puedeEnsenar, esAdmin;

  /// Último día con acceso como alumno ("AAAA-MM-DD"), o null.
  final String? accesoVence;

  /// ¿Tiene activo el doble factor? null: el servidor no lo sabe.
  final bool? dobleFactor;
  const MiContexto({
    required this.institucion,
    this.nombre,
    this.roles = const [],
    this.puedeEnsenar = false,
    this.esAdmin = false,
    this.accesoVence,
    this.dobleFactor,
  });

  /// Admin sin doble factor: la base no le deja administrar todavía.
  bool get faltaDobleFactor => esAdmin && dobleFactor == false;
  MiContexto.fromJson(Map<String, dynamic> j)
      : institucion = j['institucion'] as String,
        nombre = j['nombre'] as String?,
        roles = (j['roles'] as List).cast<String>(),
        puedeEnsenar = j['puede_ensenar'] as bool,
        esAdmin = j['es_admin'] as bool,
        accesoVence = j['acceso_vence'] as String?,
        dobleFactor = j['doble_factor'] as bool?;

  /// Días que le quedan (0 = vence hoy). null si no tiene fecha o es docente/admin.
  int? diasParaVencer(DateTime hoy) {
    if (accesoVence == null || puedeEnsenar) return null;
    final v = DateTime.tryParse(accesoVence!);
    if (v == null) return null;
    return DateTime(v.year, v.month, v.day).difference(DateTime(hoy.year, hoy.month, hoy.day)).inDays;
  }

  String get saludo => (nombre == null || nombre!.trim().isEmpty) ? 'Hola' : 'Hola, ${nombre!.split(' ').first}';
}

class CursoGestionado {
  final String id, titulo, descripcion, estado;
  final String? categoria;
  final int modulos, lecciones, evaluaciones, inscritos;
  CursoGestionado.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        titulo = j['titulo'] as String,
        descripcion = j['descripcion'] as String,
        estado = j['estado'] as String,
        categoria = j['categoria'] as String?,
        modulos = j['modulos'] as int,
        lecciones = j['lecciones'] as int,
        evaluaciones = j['evaluaciones'] as int,
        inscritos = j['inscritos'] as int,
        autor = j['autor'] as String?,
        docentes = ((j['docentes'] as List?) ?? const []).cast<String>();
  final String? autor;
  final List<String> docentes;
  String? get dictadoPor => textoEquipo(autor, docentes);
  bool get publicado => estado == 'publicado';
}

/// Un curso en la papelera: se puede restaurar tal cual.
class CursoEnPapelera {
  final String id, titulo, estado, eliminadoEn;
  final int inscritos;
  CursoEnPapelera.fromJson(Map<String, dynamic> j)
      : id = j['curso_id'] as String,
        titulo = j['titulo'] as String,
        estado = j['estado'] as String,
        eliminadoEn = j['eliminado_en'] as String,
        inscritos = (j['inscritos'] as num).toInt();
}

class PanelDocente {
  final MiContexto contexto;
  final List<CursoGestionado> cursos;
  PanelDocente.fromJson(Map<String, dynamic> j)
      : contexto = MiContexto.fromJson(j['contexto'] as Map<String, dynamic>),
        cursos = (j['cursos'] as List).map((c) => CursoGestionado.fromJson(c as Map<String, dynamic>)).toList();
  int get totalInscritos => cursos.fold(0, (s, c) => s + c.inscritos);
  int get publicados => cursos.where((c) => c.publicado).length;
  int get borradores => cursos.where((c) => c.estado == 'borrador').length;
}

class NotaAlumno {
  final String alumnoId, nombre;
  final int completadas, total, porcentaje, intentos;
  final double? mejorNota;
  final bool aprobado;
  final String? certificado;
  NotaAlumno.fromJson(Map<String, dynamic> j)
      : alumnoId = j['alumno_id'] as String,
        nombre = j['nombre'] as String,
        completadas = j['completadas'] as int,
        total = j['total'] as int,
        porcentaje = j['porcentaje'] as int,
        intentos = j['intentos'] as int,
        mejorNota = (j['mejor_nota'] as num?)?.toDouble(),
        aprobado = j['aprobado'] as bool,
        certificado = j['certificado'] as String?;
}

class Miembro {
  final String usuarioId, nombre, desde;
  final List<String> roles;
  /// Es quien mira la lista: no puede quitarse su propio admin.
  final bool esYo;
  Miembro.fromJson(Map<String, dynamic> j)
      : usuarioId = j['usuario_id'] as String,
        nombre = j['nombre'] as String,
        roles = (j['roles'] as List).cast<String>(),
        desde = j['desde'] as String,
        esYo = (j['es_yo'] as bool?) ?? false;
}

class FilaReporte {
  final String cursoId, titulo, estado;
  final int inscritos, certificados, intentos;
  final double avancePromedio, notaPromedio, tasaAprobacion;
  FilaReporte.fromJson(Map<String, dynamic> j)
      : cursoId = j['curso_id'] as String,
        titulo = j['titulo'] as String,
        estado = j['estado'] as String,
        inscritos = j['inscritos'] as int,
        certificados = j['certificados'] as int,
        intentos = j['intentos'] as int,
        avancePromedio = (j['avance_promedio'] as num).toDouble(),
        notaPromedio = (j['nota_promedio'] as num).toDouble(),
        tasaAprobacion = (j['tasa_aprobacion'] as num).toDouble();
}

/// Lo que arma el docente en el constructor de evaluaciones.
class OpcionNueva {
  String texto;
  bool correcta;
  OpcionNueva({this.texto = '', this.correcta = false});
  Map<String, dynamic> toJson() => {'texto': texto.trim(), 'correcta': correcta};
}

class PreguntaNueva {
  String enunciado;
  double puntaje;
  final List<OpcionNueva> opciones;
  PreguntaNueva({this.enunciado = '', this.puntaje = 1, List<OpcionNueva>? opciones})
      : opciones = opciones ?? [OpcionNueva(correcta: true), OpcionNueva()];

  /// Mismas reglas que el backend y la base, para avisar antes de enviar.
  String? problema(int numero) {
    if (enunciado.trim().length < 3) return 'Escribe el enunciado de la pregunta $numero.';
    if (opciones.length < 2) return 'La pregunta $numero necesita al menos 2 opciones.';
    if (opciones.any((o) => o.texto.trim().isEmpty)) return 'Completa todas las opciones de la pregunta $numero.';
    if (!opciones.any((o) => o.correcta)) return 'Marca la respuesta correcta de la pregunta $numero.';
    if (puntaje <= 0) return 'El puntaje de la pregunta $numero debe ser mayor que 0.';
    return null;
  }

  Map<String, dynamic> toJson() => {
        'enunciado': enunciado.trim(),
        'puntaje': puntaje,
        'opciones': [for (final o in opciones) o.toJson()],
      };
}

/// Error con significado que viene de la API: {"error": "...", "mensaje": "..."}
class ErrorLms implements Exception {
  final int estado;
  final String codigo, mensaje;
  const ErrorLms(this.estado, this.codigo, this.mensaje);
  bool get pideSesion => estado == 401;
  bool get sinPermiso => estado == 403;
  @override
  String toString() => mensaje;
}

// ------------------------------ Acceso --------------------------------

/// "2027-01-31" → "31/01/2027".
String fechaCorta(String? iso) {
  if (iso == null || iso.length < 10) return '—';
  return '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';
}

/// 5000 céntimos → "S/ 50.00".
String dinero(int centimos, [String moneda = 'PEN']) {
  final simbolo = moneda == 'PEN' ? 'S/' : moneda;
  return '$simbolo ${(centimos / 100).toStringAsFixed(2)}';
}

/// Un correo autorizado por la academia, con su último periodo.
class AlumnoAutorizado {
  final String id, codigo, email, nombre, estado;
  final bool cuentaCreada;
  final String? plan, inicio, vence, motivoRevocacion;
  final int? diasRestantes;
  AlumnoAutorizado.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        codigo = (j['codigo'] as String?) ?? '',
        email = j['email'] as String,
        nombre = j['nombre'] as String,
        cuentaCreada = j['cuenta_creada'] as bool,
        plan = j['plan'] as String?,
        inicio = j['inicio'] as String?,
        vence = j['vence'] as String?,
        estado = j['estado'] as String,
        diasRestantes = j['dias_restantes'] as int?,
        motivoRevocacion = j['motivo_revocacion'] as String?;
  bool get revocado => estado == 'revocado';
}

class PagoHistorial {
  final String id, autorizadoId, email, nombre, plan, moneda, metodo, pagadoEn, inicio, vence;
  final String? referencia, registradoPor;
  final int montoCentimos;
  PagoHistorial.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        autorizadoId = j['autorizado_id'] as String,
        email = j['email'] as String,
        nombre = j['nombre'] as String,
        plan = j['plan'] as String,
        montoCentimos = j['monto_centimos'] as int,
        moneda = j['moneda'] as String,
        metodo = j['metodo'] as String,
        referencia = j['referencia'] as String?,
        pagadoEn = j['pagado_en'] as String,
        inicio = j['inicio'] as String,
        vence = j['vence'] as String,
        registradoPor = j['registrado_por'] as String?;
}

class PlanSuscripcion {
  final String id, nombre, moneda;
  final int duracionDias, precioCentimos;
  final bool activo;
  PlanSuscripcion.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        nombre = j['nombre'] as String,
        duracionDias = j['duracion_dias'] as int,
        precioCentimos = j['precio_centimos'] as int,
        moneda = j['moneda'] as String,
        activo = j['activo'] as bool;

  String get resumen => '$nombre · $duracionDias días · ${dinero(precioCentimos, moneda)}';
}

/// Lo que el admin llena al autorizar o renovar.
class PeriodoNuevo {
  final String planId;
  final String? inicio, metodo, referencia;
  final int? montoCentimos;
  const PeriodoNuevo({required this.planId, this.inicio, this.metodo, this.referencia, this.montoCentimos});
  Map<String, Object?> toJson() => {
        'plan_id': planId,
        if (inicio != null) 'inicio': inicio,
        if (metodo != null) 'metodo': metodo,
        if (montoCentimos != null) 'monto_centimos': montoCentimos,
        if (referencia != null && referencia!.trim().isNotEmpty) 'referencia': referencia!.trim(),
      };
}

/// Lo que responde la API al dar un periodo.
class PeriodoDado {
  final String inicio, vence;
  PeriodoDado.fromJson(Map<String, dynamic> j)
      : inicio = j['inicio'] as String,
        vence = j['vence'] as String;
}

/// Perfil de un alumno en el dashboard (solo admin).
class PerfilAlumno {
  final String id, codigo, email, nombre, alta;
  final bool cuentaCreada;
  final String? revocadoEn, motivoRevocacion, ultimaApertura;
  final List<({String plan, String inicio, String vence, bool cancelada})> periodos;
  final List<({String titulo, String inscritoEn, int lecciones, int completadas, String? certificado})> cursos;
  final int aperturas30Dias;
  PerfilAlumno.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        codigo = j['codigo'] as String,
        email = j['email'] as String,
        nombre = j['nombre'] as String,
        alta = j['alta'] as String,
        cuentaCreada = j['cuenta_creada'] as bool,
        revocadoEn = j['revocado_en'] as String?,
        motivoRevocacion = j['motivo_revocacion'] as String?,
        ultimaApertura = j['ultima_apertura'] as String?,
        aperturas30Dias = (j['aperturas_30_dias'] as num).toInt(),
        periodos = [
          for (final p in (j['periodos'] as List).cast<Map<String, dynamic>>())
            (plan: p['plan'] as String, inicio: p['inicio'] as String, vence: p['vence'] as String, cancelada: p['cancelada'] as bool),
        ],
        cursos = [
          for (final c in (j['cursos'] as List).cast<Map<String, dynamic>>())
            (
              titulo: c['titulo'] as String,
              inscritoEn: c['inscrito_en'] as String,
              lecciones: (c['lecciones'] as num).toInt(),
              completadas: (c['completadas'] as num).toInt(),
              certificado: c['certificado'] as String?,
            ),
        ];
}

/// Se muestra una sola vez al activar el doble factor.
class ActivacionDobleFactor {
  final String uri;
  final String? clave;
  final List<String> codigosRespaldo;
  ActivacionDobleFactor.fromJson(Map<String, dynamic> j)
      : uri = j['uri'] as String,
        clave = j['clave'] as String?,
        codigosRespaldo = (j['codigos_respaldo'] as List).cast<String>();
}
