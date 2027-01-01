/// Práctica y Refuerzo. Un original tiene número (12); sus variantes
/// comparten el número y llevan letra (12a, 12b).
class Ejercicio {
  final String id, enunciado, nivel, estado;
  final int numero;
  final String? variante, origenId, fuente, generadoPor, clave, solucion;
  final List<(String letra, String texto)> opciones;
  Ejercicio.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        numero = (j['numero'] as num).toInt(),
        variante = j['variante'] as String?,
        origenId = j['origen_id'] as String?,
        enunciado = j['enunciado'] as String,
        nivel = j['nivel'] as String,
        estado = j['estado'] as String,
        fuente = j['fuente'] as String?,
        generadoPor = j['generado_por'] as String?,
        clave = j['clave'] as String?,
        solucion = j['solucion'] as String?,
        opciones = [
          for (final o in ((j['opciones'] as List?) ?? const []).cast<Map<String, dynamic>>())
            (o['letra'] as String, o['texto'] as String),
        ];

  bool get esOriginal => origenId == null;
  bool get publicado => estado == 'publicado';
  String get etiqueta => '$numero${variante ?? ''}';
  String get nivelLegible => switch (nivel) { 'basico' => 'Básico', 'intermedio' => 'Intermedio', _ => 'Avanzado' };
}

/// Resultado de responder un ejercicio de práctica.
class RevisionEjercicio {
  final bool correcta;
  final String clave, solucion;
  RevisionEjercicio.fromJson(Map<String, dynamic> j)
      : correcta = j['correcta'] as bool,
        clave = j['clave'] as String,
        solucion = j['solucion'] as String;
}

/// Lo que el docente escribe (o revisa) para un ejercicio o variante.
class EjercicioNuevo {
  final String enunciado, nivel, clave, solucion;
  final List<String> opciones; // A–E
  final String? fuente;
  const EjercicioNuevo(
      {required this.enunciado, required this.nivel, required this.opciones, required this.clave, required this.solucion, this.fuente});
  Map<String, dynamic> toJson() => {
        'enunciado': enunciado.trim(),
        'nivel': nivel,
        'opciones': [for (final o in opciones) o.trim()],
        'clave': clave,
        'solucion': solucion.trim(),
        if (fuente != null && fuente!.trim().isNotEmpty) 'fuente': fuente!.trim(),
      };
}
