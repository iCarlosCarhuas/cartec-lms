/// Reproductor de video HLS cifrado (AES-128).
/// En la web usa hls.js (en web/hls/) o el HLS nativo de Safari; en el
/// celular, el reproductor del sistema (ExoPlayer / AVPlayer) lo entiende.
library;

export 'reproductor_hls_movil.dart' if (dart.library.js_interop) 'reproductor_hls_web.dart';
