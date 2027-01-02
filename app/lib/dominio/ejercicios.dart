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

/// Pedido de ejercicios alternativos: lo resuelve el Claude del dueño con
/// el conector del LMS; lo que sale queda en borrador para revisar.
class PedidoEjercicios {
  final String id, estado, grado, fuentes, notas;
  final String? materialId, material, ejercicioId, ejercicio, resultado;
  final int cantidad, hechos, pctBasico, pctIntermedio, pctAvanzado;
  final bool conFiguras;
  PedidoEjercicios.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        estado = j['estado'] as String,
        grado = j['grado'] as String,
        fuentes = j['fuentes'] as String,
        notas = (j['notas'] as String?) ?? '',
        materialId = j['material_id'] as String?,
        material = j['material'] as String?,
        ejercicioId = j['ejercicio_id'] as String?,
        ejercicio = j['ejercicio'] as String?,
        resultado = j['resultado'] as String?,
        cantidad = (j['cantidad'] as num).toInt(),
        hechos = ((j['ejercicios_hechos'] as num?) ?? 0).toInt(),
        pctBasico = ((j['reparto'] as Map)['basico'] as num).toInt(),
        pctIntermedio = ((j['reparto'] as Map)['intermedio'] as num).toInt(),
        pctAvanzado = ((j['reparto'] as Map)['avanzado'] as num).toInt(),
        conFiguras = j['con_figuras'] as bool;
  bool get abierto => estado == 'pendiente' || estado == 'en_proceso' || estado == 'fallido';
  String get estadoLegible => switch (estado) {
        'pendiente' => 'Pendiente',
        'en_proceso' => 'En proceso ($hechos hechos)',
        'listo' => 'Listo',
        'fallido' => 'Se cortó ($hechos hechos); se retoma',
        _ => 'Cancelado',
      };
}

/// Lo que el docente responde antes de pedir alternativos.
class NuevoPedido {
  final String grado, fuentes, notas;
  final int cantidad, pctBasico, pctIntermedio, pctAvanzado;
  final bool conFiguras;
  const NuevoPedido({
    required this.grado,
    required this.cantidad,
    required this.pctBasico,
    required this.pctIntermedio,
    required this.pctAvanzado,
    this.conFiguras = false,
    this.fuentes = 'documento',
    this.notas = '',
  });
  Map<String, dynamic> toJson() => {
        'grado': grado.trim(),
        'cantidad': cantidad,
        'pct_basico': pctBasico,
        'pct_intermedio': pctIntermedio,
        'pct_avanzado': pctAvanzado,
        'con_figuras': conFiguras,
        'fuentes': fuentes,
        'notas': notas.trim(),
      };
}
