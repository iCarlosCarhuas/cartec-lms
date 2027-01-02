import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'app.dart';
import 'datos/api_lms.dart';
import 'datos/subidor.dart';
import 'estado/actualizar.dart';
import 'estado/sesion.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy(); // URLs limpias en la web: /cursos/... (sin #)
  // Accesibilidad en la web: Flutter dibuja en un canvas y, por defecto,
  // los lectores de pantalla solo ven un botón "Enable accessibility".
  // Así el árbol de etiquetas (botones, campos, títulos) siempre existe.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();

  // "Composition root" del cliente: aquí se conectan el adaptador HTTP,
  // el almacén de sesión de la plataforma y el estado. Las pantallas
  // solo reciben el puerto (RepositorioLms).
  final sesion = SesionControlador();
  await sesion.cargar();
  final repo = ApiLms(sesion);
  final perfil = PerfilControlador(repo, sesion);
  if (sesion.conectado) await perfil.recargar();

  vigilarVersion();
  runApp(AulaCartec(dep: Dependencias(repo: repo, sesion: sesion, perfil: perfil, subidor: SubidorArchivos())));
}
