// Video de YouTube o Vimeo dentro de una lección.
//
// La API guarda y entrega solo (proveedor, id). La dirección del
// reproductor la arma la app con dominios FIJOS: nadie puede hacer que
// el aula cargue otra página dentro de un iframe.

final _idYoutube = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _idVimeo = RegExp(r'^[0-9]{1,12}$');

class VideoExterno {
  const VideoExterno._(this.proveedor, this.id);
  final String proveedor, id;

  /// null si el proveedor o el id no tienen la forma esperada.
  static VideoExterno? desdePartes(String proveedor, String id) => switch (proveedor) {
        'youtube' when _idYoutube.hasMatch(id) => VideoExterno._('youtube', id),
        'vimeo' when _idVimeo.hasMatch(id) => VideoExterno._('vimeo', id),
        _ => null,
      };

  static VideoExterno? fromJson(Object? j) =>
      j is Map<String, dynamic> ? desdePartes('${j['proveedor']}', '${j['id']}') : null;

  /// Las mismas formas que acepta el backend (dominio/src/video.rs), para
  /// avisar al docente antes de guardar. El backend vuelve a revisar.
  static VideoExterno? desdeEnlace(String enlace) {
    final e = enlace.trim();
    if (e.isEmpty || e.startsWith('<') || e.toLowerCase().contains('iframe') || e.contains(RegExp(r'\s'))) return null;
    final u = Uri.tryParse(e.contains('://') ? e : 'https://$e');
    if (u == null || !{'http', 'https'}.contains(u.scheme)) return null;
    final host = u.host.toLowerCase();
    final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
    const youtube = {'youtube.com', 'www.youtube.com', 'm.youtube.com', 'youtube-nocookie.com', 'www.youtube-nocookie.com'};
    if (host == 'youtu.be' && seg.isNotEmpty) return desdePartes('youtube', seg.first);
    if (youtube.contains(host)) {
      if (seg.length == 1 && seg.first == 'watch') return desdePartes('youtube', u.queryParameters['v'] ?? '');
      if (seg.length >= 2 && {'embed', 'shorts', 'live', 'v'}.contains(seg.first)) return desdePartes('youtube', seg[1]);
    }
    if ((host == 'vimeo.com' || host == 'www.vimeo.com') && seg.isNotEmpty) return desdePartes('vimeo', seg.first);
    if (host == 'player.vimeo.com' && seg.length >= 2 && seg.first == 'video') return desdePartes('vimeo', seg[1]);
    return null;
  }

  String get nombreProveedor => proveedor == 'youtube' ? 'YouTube' : 'Vimeo';

  /// Reproductor para el iframe. YouTube en su dominio "sin cookies";
  /// Vimeo con dnt=1 (no rastrear).
  Uri get urlReproductor => proveedor == 'youtube'
      ? Uri.https('www.youtube-nocookie.com', '/embed/$id', {'rel': '0'})
      : Uri.https('player.vimeo.com', '/video/$id', {'dnt': '1'});

  /// Página del video, para abrirlo en la app de YouTube o Vimeo.
  Uri get urlPagina =>
      proveedor == 'youtube' ? Uri.https('www.youtube.com', '/watch', {'v': id}) : Uri.https('vimeo.com', '/$id');
}
