/// Muestra un PDF dentro del aula. En la web va en un marco de la página,
/// sin barra de herramientas; en el celular abre el visor del sistema.
library;

export 'visor_pdf_movil.dart' if (dart.library.js_interop) 'visor_pdf_web.dart';
