/// Si el celular guardó una versión vieja del sitio, la app lo nota y se
/// recarga sola (una vez por sesión de pestaña). En móvil nativo no hace nada.
library;

export 'actualizar_otro.dart' if (dart.library.js_interop) 'actualizar_web.dart';
