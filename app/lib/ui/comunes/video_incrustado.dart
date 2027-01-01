/// Muestra un video de YouTube o Vimeo. En la web va dentro de la página
/// (iframe); en el celular abre la app de YouTube o Vimeo.
library;

export 'video_incrustado_movil.dart' if (dart.library.js_interop) 'video_incrustado_web.dart';
