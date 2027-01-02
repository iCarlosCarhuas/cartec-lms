import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../dominio/modelos.dart' show fechaCorta;
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/piezas.dart';

class _Destino {
  const _Destino(this.ruta, this.etiqueta, this.icono, this.iconoActivo);
  final String ruta, etiqueta;
  final IconData icono, iconoActivo;
}

/// Marco de la app: el mismo menú en todas las pantallas, adaptado al ancho.
///   * celular (< 900 px): barra superior + menú inferior (máx. 5 destinos)
///   * tableta/escritorio: riel lateral azul; extendido con etiquetas ≥ 1200 px
/// Sin sesión no se muestra ningún menú, solo la barra con "Ingresar".
/// Los destinos dependen del rol (alumno / docente / admin). Ocultar un
/// botón NO es seguridad: la API y la base rechazan lo que no corresponde.
class MarcoApp extends StatelessWidget {
  const MarcoApp({super.key, required this.sesion, required this.perfil, required this.ubicacion, required this.child});
  final SesionControlador sesion;
  final PerfilControlador perfil;
  final String ubicacion;
  final Widget child;

  List<_Destino> _destinos() => [
        const _Destino('/', 'Inicio', Icons.home_outlined, Icons.home),
        const _Destino('/cursos', 'Cursos', Icons.menu_book_outlined, Icons.menu_book),
        const _Destino('/mi-aprendizaje', 'Mi aprendizaje', Icons.school_outlined, Icons.school),
        if (sesion.conectado) const _Destino('/calendario', 'Calendario', Icons.calendar_month_outlined, Icons.calendar_month),
        if (perfil.puedeEnsenar) const _Destino('/ensenar', 'Enseñar', Icons.edit_note_outlined, Icons.edit_note),
        if (perfil.esAdmin) const _Destino('/institucion', 'Institución', Icons.apartment_outlined, Icons.apartment),
        if (perfil.esAdmin) const _Destino('/matricula', 'Alumnos y grupos', Icons.groups_2_outlined, Icons.groups_2),
        if (perfil.esAdmin) const _Destino('/cartec-dashboard', 'Dashboard', Icons.how_to_reg_outlined, Icons.how_to_reg),
        const _Destino('/verificar', 'Certificados', Icons.verified_outlined, Icons.verified),
      ];

  int _indice(List<_Destino> d) {
    // El destino más largo que coincide con la ruta actual.
    var mejor = 0;
    for (var i = 0; i < d.length; i++) {
      final r = d[i].ruta;
      if (r == '/' ? ubicacion == '/' : ubicacion.startsWith(r)) {
        if (r.length >= d[mejor].ruta.length) mejor = i;
      }
    }
    if (ubicacion.startsWith('/lecciones') || ubicacion.startsWith('/evaluaciones')) {
      final i = d.indexWhere((x) => x.ruta == '/mi-aprendizaje');
      if (i >= 0) return i;
    }
    return mejor;
  }

  @override
  Widget build(BuildContext context) {
    // Sin sesión no hay aula: solo la barra con el logo y "Ingresar".
    // Nada de menú lateral ni inferior (ni en la web ni en el celular).
    if (!sesion.conectado) {
      return Scaffold(
        appBar: _BarraSuperior(sesion: sesion, perfil: perfil, conLogo: true),
        body: SafeArea(child: child),
      );
    }
    final destinos = _destinos();
    final indice = _indice(destinos);
    final ancho = MediaQuery.sizeOf(context).width;

    if (ancho < Pantalla.tableta) {
      // En el celular caben 5 destinos; el resto va al menú de usuario.
      // Lo que no entra va al menú de la cuenta (Mi aprendizaje, Certificados).
      const prioridad = ['/', '/cursos', '/ensenar', '/mi-aprendizaje', '/calendario', '/matricula', '/institucion', '/cartec-dashboard', '/verificar'];
      final abajo = [
        for (final r in prioridad) ...destinos.where((d) => d.ruta == r),
      ].take(5).toList();
      final i = abajo.indexWhere((d) => d.ruta == destinos[indice].ruta);
      return Scaffold(
        appBar: _BarraSuperior(sesion: sesion, perfil: perfil, conLogo: true),
        body: SafeArea(child: Column(children: [_AvisoVencimiento(perfil: perfil), Expanded(child: child)])),
        bottomNavigationBar: NavigationBar(
          selectedIndex: i < 0 ? 0 : i,
          onDestinationSelected: (n) => context.go(abajo[n].ruta),
          destinations: [
            for (final d in abajo)
              NavigationDestination(icon: Icon(d.icono), selectedIcon: Icon(d.iconoActivo), label: d.etiqueta),
          ],
        ),
      );
    }

    final extendido = ancho >= Pantalla.escritorio;
    return Scaffold(
      body: Row(children: [
        NavigationRail(
          extended: extendido,
          minExtendedWidth: 232,
          selectedIndex: indice,
          onDestinationSelected: (n) => context.go(destinos[n].ruta),
          labelType: extendido ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: Espacio.l),
            child: InkWell(
              onTap: () => context.go('/'),
              borderRadius: BorderRadius.circular(12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const LogoCartec(alto: 44),
                if (extendido) ...[
                  const SizedBox(width: Espacio.m),
                  const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('CARTEC',
                        style: TextStyle(color: ColoresCartec.crema, fontWeight: FontWeight.w800, fontSize: 18, letterSpacing: 2)),
                    Text('Aula Virtual', style: TextStyle(color: ColoresCartec.doradoClaro, fontSize: 12)),
                  ]),
                ],
              ]),
            ),
          ),
          destinations: [
            for (final d in destinos)
              NavigationRailDestination(icon: Icon(d.icono), selectedIcon: Icon(d.iconoActivo), label: Text(d.etiqueta)),
          ],
        ),
        Expanded(
          child: Column(children: [
            _BarraSuperior(sesion: sesion, perfil: perfil, conLogo: false),
            _AvisoVencimiento(perfil: perfil),
            Expanded(child: child),
          ]),
        ),
      ]),
    );
  }
}

/// Aviso al alumno: su suscripción vence en 7 días o menos. Al vencer,
/// la base le corta el acceso sola; este aviso es para que no lo tome
/// por sorpresa.
class _AvisoVencimiento extends StatelessWidget {
  const _AvisoVencimiento({required this.perfil});
  final PerfilControlador perfil;

  @override
  Widget build(BuildContext context) {
    final c = perfil.contexto;
    final dias = c?.diasParaVencer(DateTime.now());
    if (c == null || dias == null || dias < 0 || dias > 7) return const SizedBox.shrink();
    final cuando = dias == 0 ? 'hoy' : (dias == 1 ? 'mañana' : 'en $dias días');
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        color: ColoresCartec.avisoFondo,
        padding: const EdgeInsets.symmetric(horizontal: Espacio.l, vertical: Espacio.m),
        child: Row(children: [
          const Icon(Icons.schedule, color: ColoresCartec.aviso),
          const SizedBox(width: Espacio.s),
          Expanded(
            child: Text(
              'Tu suscripción vence $cuando (${fechaCorta(c.accesoVence)}). Pide a la academia que la renueve para no perder el acceso.',
              style: const TextStyle(color: ColoresCartec.aviso, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      ),
    );
  }
}

class _BarraSuperior extends StatelessWidget implements PreferredSizeWidget {
  const _BarraSuperior({required this.sesion, required this.perfil, required this.conLogo});
  final SesionControlador sesion;
  final PerfilControlador perfil;
  final bool conLogo;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final ctx = perfil.contexto;
    return AppBar(
      toolbarHeight: 64,
      automaticallyImplyLeading: false,
      backgroundColor: conLogo ? ColoresCartec.azulMarino : ColoresCartec.blanco,
      foregroundColor: conLogo ? ColoresCartec.crema : ColoresCartec.azulMarino,
      shape: conLogo ? null : const Border(bottom: BorderSide(color: ColoresCartec.doradoClaro)),
      titleSpacing: Espacio.l,
      title: conLogo
          ? InkWell(
              onTap: () => context.go('/'),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                LogoCartec(alto: 36),
                SizedBox(width: Espacio.s),
                Flexible(
                  child: Text('CARTEC',
                      overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                ),
              ]),
            )
          : Text(ctx?.institucion ?? 'Academia CARTEC',
              style: const TextStyle(fontWeight: FontWeight.w700, color: ColoresCartec.azulMarino)),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: Espacio.l),
          child: sesion.conectado
              ? _MenuUsuario(sesion: sesion, perfil: perfil, oscuro: conLogo)
              : FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: ColoresCartec.dorado,
                    foregroundColor: ColoresCartec.azulMarino,
                    minimumSize: const Size(48, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  ),
                  onPressed: () => context.go('/ingresar'),
                  child: const Text('Entrar al aula'),
                ),
        ),
      ],
    );
  }
}

class _MenuUsuario extends StatelessWidget {
  const _MenuUsuario({required this.sesion, required this.perfil, required this.oscuro});
  final SesionControlador sesion;
  final PerfilControlador perfil;
  final bool oscuro;

  static String _iniciales(String? nombre) {
    final partes = (nombre ?? '').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return '·';
    return (partes.first[0] + (partes.length > 1 ? partes[1][0] : '')).toUpperCase();
  }

  static String _rol(String r) => switch (r) { 'admin' => 'Administración', 'docente' => 'Docente', _ => 'Alumno' };

  @override
  Widget build(BuildContext context) {
    final c = perfil.contexto;
    return PopupMenuButton<String>(
      tooltip: 'Tu cuenta',
      position: PopupMenuPosition.under,
      onSelected: (v) async {
        if (v == 'salir') {
          await sesion.salir();
          if (context.mounted) context.go('/');
        } else {
          context.go(v);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c?.nombre ?? 'Tu cuenta',
                style: const TextStyle(fontWeight: FontWeight.w800, color: ColoresCartec.azulMarino)),
            if (c != null && c.roles.isNotEmpty)
              Text(c.roles.map(_rol).join(' · '), style: const TextStyle(fontSize: 12, color: ColoresCartec.gris)),
          ]),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(value: '/mi-aprendizaje', child: ListTile(leading: Icon(Icons.school_outlined), title: Text('Mi aprendizaje'))),
        const PopupMenuItem(value: '/calendario', child: ListTile(leading: Icon(Icons.calendar_month_outlined), title: Text('Calendario'))),
        if (perfil.esAdmin)
          const PopupMenuItem(value: '/matricula', child: ListTile(leading: Icon(Icons.groups_2_outlined), title: Text('Alumnos y grupos'))),
        if (perfil.esAdmin)
          const PopupMenuItem(value: '/institucion', child: ListTile(leading: Icon(Icons.apartment_outlined), title: Text('Institución'))),
        if (perfil.esAdmin)
          const PopupMenuItem(
              value: '/cartec-dashboard', child: ListTile(leading: Icon(Icons.how_to_reg_outlined), title: Text('CARTEC Dashboard'))),
        const PopupMenuItem(
            value: '/seguridad', child: ListTile(leading: Icon(Icons.phonelink_lock_outlined), title: Text('Seguridad (doble factor)'))),
        const PopupMenuItem(value: '/verificar', child: ListTile(leading: Icon(Icons.verified_outlined), title: Text('Verificar certificado'))),
        const PopupMenuItem(value: 'salir', child: ListTile(leading: Icon(Icons.logout), title: Text('Cerrar sesión'))),
      ],
      child: Semantics(
        button: true,
        label: 'Tu cuenta',
        child: CircleAvatar(
          radius: 20,
          backgroundColor: oscuro ? ColoresCartec.dorado : ColoresCartec.azulMarino,
          child: Text(_iniciales(c?.nombre),
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: oscuro ? ColoresCartec.azulMarino : ColoresCartec.crema)),
        ),
      ),
    );
  }
}
