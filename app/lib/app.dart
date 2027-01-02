import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'datos/api_lms.dart';
import 'datos/subidor.dart';
import 'estado/sesion.dart';
import 'tema/tema_cartec.dart';
import 'ui/admin/panel_admin.dart';
import 'ui/alumno/evaluacion.dart';
import 'ui/alumno/leccion.dart';
import 'ui/alumno/materiales_alumno.dart';
import 'ui/alumno/mi_aprendizaje.dart';
import 'ui/cuenta/ajustes.dart';
import 'ui/cuenta/mi_perfil.dart';
import 'ui/cuenta/seguridad.dart';
import 'ui/docente/constructor_evaluacion.dart';
import 'ui/docente/editor_curso.dart';
import 'ui/docente/notas_curso.dart';
import 'ui/docente/panel_docente.dart';
import 'ui/dashboard/cartec_dashboard.dart';
import 'ui/marco/marco.dart';
import 'ui/matricula/calendario.dart';
import 'ui/matricula/gestor_matricula.dart';
import 'ui/publico/catalogo.dart';
import 'ui/publico/curso.dart';
import 'ui/publico/inicio.dart';
import 'ui/publico/ingreso.dart';
import 'ui/publico/recuperar.dart';
import 'ui/publico/verificar.dart';

/// Todo lo que las pantallas necesitan, en un solo lugar.
class Dependencias {
  const Dependencias({required this.repo, required this.sesion, required this.perfil, required this.subidor});
  final RepositorioLms repo;
  final SubidorArchivos subidor;
  final SesionControlador sesion;
  final PerfilControlador perfil;
}

class AulaCartec extends StatefulWidget {
  const AulaCartec({super.key, required this.dep});
  final Dependencias dep;
  @override
  State<AulaCartec> createState() => _AulaCartecState();
}

class _AulaCartecState extends State<AulaCartec> {
  late final GoRouter _rutas = crearRutas(widget.dep);

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'CARTEC Aula Virtual',
        debugShowCheckedModeBanner: false,
        theme: temaCartec(),
        routerConfig: _rutas,
      );
}

GoRouter crearRutas(Dependencias d) {
  const privadas = ['/mi-aprendizaje', '/lecciones', '/materiales', '/evaluaciones', '/ensenar', '/institucion', '/cartec-dashboard', '/seguridad', '/matricula', '/calendario', '/mi-perfil', '/ajustes'];

  return GoRouter(
    // Al entrar, salir o cambiar de rol se reevalúan las redirecciones.
    refreshListenable: Listenable.merge([d.sesion, d.perfil]),
    redirect: (context, estado) {
      final ruta = estado.matchedLocation;
      if (privadas.any(ruta.startsWith) && !d.sesion.conectado) {
        return '/ingresar?volver=${Uri.encodeComponent(estado.uri.toString())}';
      }
      if ((ruta == '/ingresar' || ruta == '/registro') && d.sesion.conectado) {
        final volver = estado.uri.queryParameters['volver'];
        // Solo rutas internas: nunca redirigimos a otro sitio (OWASP A01, "open redirect").
        return (volver != null && volver.startsWith('/') && !volver.startsWith('//')) ? volver : '/mi-aprendizaje';
      }
      // Mientras el perfil carga no expulsamos a nadie; cuando llega, si
      // no tiene el rol, vuelve al inicio. (La API rechazaría igual.)
      if (!d.perfil.cargando && d.perfil.contexto != null) {
        if (ruta.startsWith('/ensenar') && !d.perfil.puedeEnsenar) return '/';
        if ((ruta.startsWith('/institucion') || ruta.startsWith('/cartec-dashboard') || ruta.startsWith('/matricula')) && !d.perfil.esAdmin) return '/';
        // Admin sin doble factor: primero lo activa (la base tampoco le
        // deja administrar sin él).
        if ((ruta.startsWith('/institucion') || ruta.startsWith('/cartec-dashboard') || ruta.startsWith('/matricula')) && d.perfil.faltaDobleFactor) {
          return '/seguridad?volver=${Uri.encodeComponent(ruta)}';
        }
      }
      return null;
    },
    routes: [
      ShellRoute(
        builder: (context, estado, hijo) =>
            MarcoApp(sesion: d.sesion, perfil: d.perfil, ubicacion: estado.matchedLocation, child: hijo),
        routes: [
          GoRoute(path: '/', builder: (_, _) => PantallaInicio(dep: d)),
          GoRoute(path: '/cursos', builder: (_, s) => PantallaCatalogo(dep: d, area: s.uri.queryParameters['area'])),
          GoRoute(
            path: '/cursos/:id',
            builder: (_, s) => PantallaCurso(key: ValueKey(s.uri.toString()), dep: d, cursoId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/lecciones/:id',
            builder: (_, s) => PantallaLeccion(
              key: ValueKey(s.pathParameters['id']),
              dep: d,
              leccionId: s.pathParameters['id']!,
              cursoId: s.uri.queryParameters['curso'] ?? '',
            ),
          ),
          GoRoute(
            path: '/materiales/:id',
            builder: (_, s) => PantallaVideo(
              key: ValueKey(s.pathParameters['id']),
              dep: d,
              materialId: s.pathParameters['id']!,
              cursoId: s.uri.queryParameters['curso'] ?? '',
            ),
          ),
          GoRoute(path: '/mi-aprendizaje', builder: (_, _) => PantallaMiAprendizaje(dep: d)),
          GoRoute(
            path: '/evaluaciones/:id',
            builder: (_, s) => PantallaEvaluacion(
              dep: d,
              evaluacionId: s.pathParameters['id']!,
              cursoId: s.uri.queryParameters['curso'] ?? '',
            ),
          ),
          GoRoute(path: '/ensenar', builder: (_, _) => PantallaPanelDocente(dep: d)),
          GoRoute(
            path: '/ensenar/cursos/:id',
            builder: (_, s) => PantallaEditorCurso(key: ValueKey(s.uri.toString()), dep: d, cursoId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/ensenar/cursos/:id/notas',
            builder: (_, s) => PantallaNotasCurso(dep: d, cursoId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/ensenar/cursos/:id/evaluacion',
            builder: (_, s) => PantallaConstructorEvaluacion(
              dep: d,
              cursoId: s.pathParameters['id']!,
              moduloId: s.uri.queryParameters['modulo'],
            ),
          ),
          GoRoute(path: '/mi-perfil', builder: (_, _) => PantallaMiPerfil(dep: d)),
          GoRoute(path: '/ajustes', builder: (_, _) => PantallaAjustes(dep: d)),
          GoRoute(path: '/matricula', builder: (_, _) => PantallaMatricula(dep: d)),
          GoRoute(path: '/calendario', builder: (_, _) => PantallaCalendario(dep: d)),
          GoRoute(path: '/institucion', builder: (_, _) => PantallaPanelAdmin(dep: d)),
          GoRoute(path: '/seguridad', builder: (_, s) => PantallaSeguridad(dep: d, volver: s.uri.queryParameters['volver'])),
          GoRoute(
            path: '/ingresar',
            builder: (_, s) => PantallaIngreso(
              // Cambia la clave al volver del enlace, para que se vea el aviso.
              key: ValueKey(s.uri.query),
              dep: d,
              volver: s.uri.queryParameters['volver'],
              verificado: s.uri.queryParameters['verificado'] == '1',
              errorEnlace: s.uri.queryParameters['error'],
            ),
          ),
          GoRoute(path: '/recuperar', builder: (_, s) => PantallaRecuperar(dep: d, email: s.uri.queryParameters['email'])),
          GoRoute(
            path: '/restablecer',
            builder: (_, s) =>
                PantallaRestablecer(dep: d, token: s.uri.queryParameters['token'], error: s.uri.queryParameters['error']),
          ),
          GoRoute(path: '/cartec-dashboard', builder: (_, _) => PantallaCartecDashboard(dep: d)),
          GoRoute(path: '/registro', builder: (_, _) => PantallaIngreso(dep: d, registro: true)),
          GoRoute(path: '/verificar', builder: (_, _) => PantallaVerificar(dep: d)),
          GoRoute(
            path: '/verificar/:codigo',
            builder: (_, s) => PantallaVerificar(
                key: ValueKey(s.pathParameters['codigo']), dep: d, codigoInicial: s.pathParameters['codigo']),
          ),
        ],
      ),
    ],
    errorBuilder: (context, estado) => Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('No encontramos esa página.', style: TextStyle(fontSize: 18)),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => context.go('/'), child: const Text('Ir al inicio')),
        ]),
      ),
    ),
  );
}
