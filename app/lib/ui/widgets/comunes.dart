import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';

/// Barra superior con la marca y la navegación principal.
class BarraCartec extends StatelessWidget implements PreferredSizeWidget {
  const BarraCartec({super.key, required this.sesion, this.titulo});
  final SesionControlador sesion;
  final String? titulo;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    return AppBar(
      toolbarHeight: 64,
      titleSpacing: 12,
      title: InkWell(
        onTap: () => context.go('/'),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.asset('assets/logo_icono.jpg', height: 40, semanticLabel: 'Academia CARTEC'),
          ),
          const SizedBox(width: 10),
          Text(titulo ?? 'CARTEC Aula Virtual', style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ),
      actions: [
        if (ancho > 640) ...[
          TextButton(onPressed: () => context.go('/cursos'), child: const _TextoBarra('Cursos')),
          TextButton(onPressed: () => context.go('/mi-aprendizaje'), child: const _TextoBarra('Mi aprendizaje')),
          TextButton(onPressed: () => context.go('/verificar'), child: const _TextoBarra('Certificados')),
        ],
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: sesion.conectado
              ? IconButton(
                  tooltip: 'Cerrar sesión',
                  icon: const Icon(Icons.logout, color: ColoresCartec.crema),
                  onPressed: () async {
                    await sesion.salir();
                    if (context.mounted) context.go('/');
                  })
              : FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: ColoresCartec.dorado, foregroundColor: ColoresCartec.azulMarino),
                  onPressed: () => context.go('/ingresar'),
                  child: const Text('Entrar al aula')),
        ),
      ],
    );
  }
}

class _TextoBarra extends StatelessWidget {
  const _TextoBarra(this.texto);
  final String texto;
  @override
  Widget build(BuildContext context) => Text(texto, style: const TextStyle(color: ColoresCartec.crema));
}

/// Menú inferior para pantallas angostas (celulares).
class NavInferior extends StatelessWidget {
  const NavInferior({super.key, required this.indice});
  final int indice;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width > 640) return const SizedBox.shrink();
    const rutas = ['/', '/cursos', '/mi-aprendizaje', '/verificar'];
    return NavigationBar(
      selectedIndex: indice,
      onDestinationSelected: (i) => context.go(rutas[i]),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Inicio'),
        NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'Cursos'),
        NavigationDestination(icon: Icon(Icons.trending_up), label: 'Mi avance'),
        NavigationDestination(icon: Icon(Icons.verified_outlined), label: 'Certificados'),
      ],
    );
  }
}

/// Contenedor centrado con ancho máximo legible.
class Contenido extends StatelessWidget {
  const Contenido({super.key, required this.child, this.anchoMax = 1080});
  final Widget child;
  final double anchoMax;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: anchoMax),
          child: Padding(padding: const EdgeInsets.all(20), child: child),
        ),
      );
}

/// Muestra carga / error / datos de un Future de forma uniforme.
class Cargando<T> extends StatelessWidget {
  const Cargando({super.key, required this.future, required this.builder, this.reintentar});
  final Future<T> future;
  final Widget Function(BuildContext, T) builder;
  final VoidCallback? reintentar;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()));
          }
          if (s.hasError) return MensajeError(error: s.error!, reintentar: reintentar);
          return builder(context, s.data as T);
        },
      );
}

class MensajeError extends StatelessWidget {
  const MensajeError({super.key, required this.error, this.reintentar});
  final Object error;
  final VoidCallback? reintentar;
  @override
  Widget build(BuildContext context) {
    final e = error;
    final pideSesion = e is ErrorLms && e.pideSesion;
    final texto = e is ErrorLms ? e.mensaje : 'No pudimos conectar con el aula. Revisa tu conexión.';
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(pideSesion ? Icons.lock_outline : Icons.cloud_off, size: 40, color: ColoresCartec.dorado),
        const SizedBox(height: 12),
        Text(texto, textAlign: TextAlign.center),
        const SizedBox(height: 16),
        if (pideSesion)
          FilledButton(onPressed: () => context.go('/ingresar'), child: const Text('Iniciar sesión'))
        else if (reintentar != null)
          OutlinedButton(onPressed: reintentar, child: const Text('Reintentar')),
      ]),
    );
  }
}

class BarraAvance extends StatelessWidget {
  const BarraAvance({super.key, required this.porcentaje});
  final double porcentaje;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: (porcentaje / 100).clamp(0, 1), minHeight: 10),
          ),
        ),
        const SizedBox(width: 10),
        Text('${porcentaje.toStringAsFixed(0)}%', style: const TextStyle(fontWeight: FontWeight.w700)),
      ]);
}

class EtiquetaCategoria extends StatelessWidget {
  const EtiquetaCategoria(this.texto, {super.key});
  final String texto;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: ColoresCartec.doradoClaro, borderRadius: BorderRadius.circular(20)),
        child: Text(texto.toUpperCase(),
            style: const TextStyle(
                fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: ColoresCartec.azulMarino)),
      );
}

void avisar(BuildContext context, Object error) {
  final texto = error is ErrorLms ? error.mensaje : 'No pudimos completar la acción. Intenta de nuevo.';
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texto)));
}
