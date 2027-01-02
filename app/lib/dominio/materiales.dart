import 'modelos.dart' show Modulo;
// Materiales del curso (documentos, imágenes y videos). Se llama
// MaterialCurso para no chocar con el widget Material de Flutter.

/// Tipos permitidos, por extensión. Es la misma lista blanca de la base
/// (tabla tipos_archivo) y del backend: aquí sirve para avisar antes de
/// subir, pero quien decide de verdad es el servidor.
const tiposPermitidos = <String, ({String mime, String categoria, int maxBytes})>{
  'pdf': (mime: 'application/pdf', categoria: 'documento', maxBytes: 50 * mib),
  'docx': (mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', categoria: 'documento', maxBytes: 50 * mib),
  'pptx': (mime: 'application/vnd.openxmlformats-officedocument.presentationml.presentation', categoria: 'documento', maxBytes: 100 * mib),
  'xlsx': (mime: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', categoria: 'documento', maxBytes: 50 * mib),
  'png': (mime: 'image/png', categoria: 'imagen', maxBytes: 10 * mib),
  'jpg': (mime: 'image/jpeg', categoria: 'imagen', maxBytes: 10 * mib),
  'jpeg': (mime: 'image/jpeg', categoria: 'imagen', maxBytes: 10 * mib),
  'webp': (mime: 'image/webp', categoria: 'imagen', maxBytes: 10 * mib),
  'mp4': (mime: 'video/mp4', categoria: 'video', maxBytes: 4096 * mib),
};

const mib = 1024 * 1024;

String extensionDe(String nombre) {
  final i = nombre.lastIndexOf('.');
  return i < 0 ? '' : nombre.substring(i + 1).toLowerCase();
}

/// null si el archivo se puede subir; si no, el motivo para la persona.
String? problemaArchivo(String nombre, int tamano) {
  final t = tiposPermitidos[extensionDe(nombre)];
  if (t == null) return 'Ese tipo de archivo no se puede subir. Usa PDF, Word, Excel, PowerPoint, PNG, JPG, WebP o MP4.';
  if (tamano <= 0) return 'El archivo está vacío.';
  if (tamano > t.maxBytes) return 'El archivo pesa ${formatoTamano(tamano)}; el máximo para ${t.categoria}s es ${formatoTamano(t.maxBytes)}.';
  return null;
}

String formatoTamano(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < mib) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * mib) return '${(bytes / mib).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * mib)).toStringAsFixed(2)} GB';
}

class MaterialCurso {
  final String id, titulo, nombreArchivo, tipoMime, categoria, estado;
  final String? moduloId, leccionId;
  /// Grupo en que lo ve el alumno: ver [seccionesMaterial].
  final String seccion;
  final int tamanoBytes;
  bool get esPractica => seccion == 'practica';
  MaterialCurso.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        moduloId = j['modulo_id'] as String?,
        leccionId = j['leccion_id'] as String?,
        seccion = (j['seccion'] as String?) ?? 'material',
        titulo = j['titulo'] as String,
        nombreArchivo = j['nombre_archivo'] as String,
        tipoMime = j['tipo_mime'] as String,
        categoria = j['categoria'] as String,
        tamanoBytes = (j['tamano_bytes'] as num).toInt(),
        estado = j['estado'] as String;
  bool get esVideo => categoria == 'video';
  /// Se mira dentro del aula, con marca de agua (no se descarga).
  /// Video, imagen, PDF, Word, PowerPoint y Excel se ven en el aula (los de
  /// Office ya convertidos a páginas con marca de agua).
  bool get seVeEnElAula => esVideo || categoria == 'imagen' || tipoMime == 'application/pdf' || esOfimatica;
  bool get esOfimatica => tipoMime.startsWith('application/vnd.openxmlformats-officedocument.');
  bool get listo => estado == 'listo';
}

/// Cómo subir: de una vez, o en partes (videos grandes).
sealed class PlanSubida {
  const PlanSubida(this.materialId);
  final String materialId;
  factory PlanSubida.fromJson(Map<String, dynamic> j) => switch (j['modo']) {
        'simple' => PlanSimple(j['material_id'] as String, j['url'] as String),
        'multiparte' => PlanEnPartes(
            j['material_id'] as String,
            uploadId: j['upload_id'] as String,
            tamanoParte: (j['tamano_parte'] as num).toInt(),
            totalPartes: (j['total_partes'] as num).toInt(),
            urls: urlsDeJson(j['urls'] as List),
          ),
        _ => throw const FormatException('modo de subida desconocido'),
      };
}

class PlanSimple extends PlanSubida {
  const PlanSimple(super.materialId, this.url);
  final String url;
}

class PlanEnPartes extends PlanSubida {
  const PlanEnPartes(super.materialId,
      {required this.uploadId, required this.tamanoParte, required this.totalPartes, required this.urls});
  final String uploadId;
  final int tamanoParte, totalPartes;
  final Map<int, String> urls;
}

Map<int, String> urlsDeJson(List l) => {
      for (final e in l.cast<Map<String, dynamic>>()) (e['numero'] as num).toInt(): e['url'] as String,
    };

/// Cómo llega un material: el archivo tal cual, páginas en imágenes
/// (PDF protegido), video HLS cifrado, o "se está preparando".
enum ModoMaterial { original, paginas, hls, preparando }

class MosaicoMaterial {
  final String url;
  final int x, y, ancho, alto;
  MosaicoMaterial.fromJson(Map<String, dynamic> j)
      : url = j['url'] as String,
        x = (j['x'] as num).toInt(),
        y = (j['y'] as num).toInt(),
        ancho = (j['ancho'] as num).toInt(),
        alto = (j['alto'] as num).toInt();
}

class PaginaMaterial {
  final int ancho, alto;
  final List<MosaicoMaterial> mosaicos;
  PaginaMaterial.fromJson(Map<String, dynamic> j)
      : ancho = (j['ancho'] as num).toInt(),
        alto = (j['alto'] as num).toInt(),
        mosaicos = [for (final m in (j['mosaicos'] as List).cast<Map<String, dynamic>>()) MosaicoMaterial.fromJson(m)];
}

class EnlaceMaterial {
  final ModoMaterial modo;
  /// Solo en modo original.
  final String? url;
  final int expiraEnSeg;
  final List<PaginaMaterial> paginas;
  /// Ruta de la API (relativa) del playlist HLS, con su pase.
  final String? hls;
  /// Solo para quien gestiona el curso: bajar el archivo original.
  final String? original;
  final String? aviso;
  final MaterialCurso material;
  /// Nombre y correo de quien abre, para la marca de agua (lo da la base).
  final String marcaAgua;
  EnlaceMaterial.fromJson(Map<String, dynamic> j)
      : modo = ModoMaterial.values.firstWhere((m) => m.name == (j['modo'] as String? ?? 'original'),
            orElse: () => ModoMaterial.original),
        url = j['url'] as String?,
        expiraEnSeg = (j['expira_en_seg'] as num).toInt(),
        paginas = [for (final p in ((j['paginas'] as List?) ?? const []).cast<Map<String, dynamic>>()) PaginaMaterial.fromJson(p)],
        hls = j['hls'] as String?,
        original = j['original'] as String?,
        aviso = j['aviso'] as String?,
        material = MaterialCurso.fromJson(j['material'] as Map<String, dynamic>),
        marcaAgua = (j['marca_agua'] as String?) ?? '';
}

/// Cuántas veces abrió cada alumno los materiales de un curso.
class AperturasAlumno {
  final String nombre, ultima;
  final int aperturas, materialesDistintos;
  AperturasAlumno.fromJson(Map<String, dynamic> j)
      : nombre = (j['nombre'] as String?)?.trim().isNotEmpty == true ? j['nombre'] as String : 'Sin nombre',
        aperturas = (j['aperturas'] as num).toInt(),
        materialesDistintos = (j['materiales_distintos'] as num).toInt(),
        ultima = j['ultima'] as String;
}

/// Texto de "dónde aparece" un material: el módulo, la lección o todo el curso.
String ubicacionMaterial(MaterialCurso m, List<Modulo> modulos,
    {String general = 'Todo el curso'}) {
  for (final mo in modulos) {
    if (mo.id == m.moduloId) return 'Módulo: ${mo.titulo}';
    for (final l in mo.lecciones) {
      if (l.id == m.leccionId) return '${mo.titulo} › ${l.titulo}';
    }
  }
  return general;
}

/// Los grupos de archivos dentro de una lección (y del curso), en el
/// orden en que el alumno los ve.
const seccionesMaterial = <(String, String)>[
  ('video', 'Video de la clase'),
  ('material', 'Material principal'),
  ('practica', 'Ejercicios y práctica'),
  ('fuentes', 'Fuentes'),
  ('complementario', 'Material complementario'),
];

String seccionLegible(String s) => seccionesMaterial.firstWhere((e) => e.$1 == s, orElse: () => ('', 'Material principal')).$2;

/// Grupo que se propone al elegir el archivo: un video va a "Video de la
/// clase" y el resto a "Material principal". El docente lo cambia.
String seccionSugerida(String nombreArchivo) =>
    tiposPermitidos[extensionDe(nombreArchivo)]?.categoria == 'video' ? 'video' : 'material';

/// Archivos del curso que NO están dentro de una lección (los de una
/// lección se ven dentro de ella).
bool fueraDeLeccion(MaterialCurso m) => m.leccionId == null;
