import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';

import 'datos/api_lms.dart';
import 'estado/sesion.dart';
import 'tema/tema_cartec.dart';
import 'ui/pantallas/catalogo.dart';
import 'ui/pantallas/curso.dart';
import 'ui/pantallas/evaluacion.dart';
import 'ui/pantallas/ingreso.dart';
import 'ui/pantallas/inicio.dart';
import 'ui/pantallas/leccion.dart';
import 'ui/pantallas/mi_aprendizaje.dart';
import 'ui/pantallas/verificar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy(); // URLs limpias en la web: /cursos/... (sin #)

  // "Composition root" del cliente: aquí se conectan el adaptador HTTP
  // y el estado de sesión. Las pantallas solo reciben el puerto.
  final sesion = SesionControlador();
  await sesion.cargar();
  final repo = ApiLms(sesion);

  runApp(AulaCartec(repo: repo, sesion: sesion));
}

class AulaCartec extends StatefulWidget {
  const AulaCartec({super.key, required this.repo, required this.sesion});
  final RepositorioLms repo;
  final SesionControlador sesion;
  @override
  State<AulaCartec> createState() => _AulaCartecState();
}

class _AulaCartecState extends State<AulaCartec> {
  late final GoRouter _rutas = _crearRutas();

  GoRouter _crearRutas() {
    final repo = widget.repo;
    final sesion = widget.sesion;
    const privadas = ['/mi-aprendizaje', '/lecciones', '/evaluaciones'];

    return GoRouter(
      refreshListenable: sesion, // al entrar o salir, se reevalúan las redirecciones
      redirect: (context, estado) {
        final ruta = estado.matchedLocation;
        final esPrivada = privadas.any(ruta.startsWith);
        if (esPrivada && !sesion.conectado) {
          return '/ingresar?volver=${Uri.encodeComponent(estado.uri.toString())}';
        }
        return null;
      },
      routes: [
        GoRoute(path: '/', builder: (_, __) => PantallaInicio(repo: repo, sesion: sesion)),
        GoRoute(path: '/cursos', builder: (_, __) => PantallaCatalogo(repo: repo, sesion: sesion)),
        GoRoute(
          path: '/cursos/:id',
          builder: (_, s) => PantallaCurso(
              key: ValueKey('curso-${s.pathParameters['id']}-${s.uri}'),
              repo: repo,
              sesion: sesion,
              cursoId: s.pathParameters['id']!),
        ),
        GoRoute(
          path: '/lecciones/:id',
          builder: (_, s) => PantallaLeccion(
            repo: repo,
            sesion: sesion,
            leccionId: s.pathParameters['id']!,
            cursoId: s.uri.queryParameters['curso'] ?? '',
            titulo: s.uri.queryParameters['titulo'],
          ),
        ),
        GoRoute(path: '/mi-aprendizaje', builder: (_, __) => PantallaMiAprendizaje(repo: repo, sesion: sesion)),
        GoRoute(
          path: '/evaluaciones/:id',
          builder: (_, s) => PantallaEvaluacion(
            repo: repo,
            sesion: sesion,
            evaluacionId: s.pathParameters['id']!,
            cursoId: s.uri.queryParameters['curso'] ?? '',
          ),
        ),
        GoRoute(
          path: '/ingresar',
          builder: (_, s) => PantallaIngreso(sesion: sesion, volver: s.uri.queryParameters['volver']),
        ),
        GoRoute(path: '/registro', builder: (_, __) => PantallaIngreso(sesion: sesion, registro: true)),
        GoRoute(path: '/verificar', builder: (_, __) => PantallaVerificar(repo: repo, sesion: sesion)),
        GoRoute(
          path: '/verificar/:codigo',
          builder: (_, s) =>
              PantallaVerificar(repo: repo, sesion: sesion, codigoInicial: s.pathParameters['codigo']),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'CARTEC Aula Virtual',
        debugShowCheckedModeBanner: false,
        theme: temaCartec(),
        routerConfig: _rutas,
      );
}
