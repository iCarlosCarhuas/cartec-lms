import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';

/// Los 4 estados de toda pantalla que carga datos: cargando, error,
/// vacío y con datos. Tenerlos en UN widget evita pantallas en blanco
/// y que cada pantalla invente su propio "spinner".
class VistaAsincrona<T> extends StatefulWidget {
  const VistaAsincrona({
    super.key,
    required this.cargar,
    required this.construir,
    this.esVacio,
    this.vacio,
    this.esqueleto,
  });

  /// Se llama al abrir y al reintentar.
  final Future<T> Function() cargar;
  final Widget Function(BuildContext context, T datos, Future<void> Function() recargar) construir;
  final bool Function(T datos)? esVacio;
  final Widget? vacio;
  final Widget? esqueleto;

  @override
  State<VistaAsincrona<T>> createState() => _VistaAsincronaState<T>();
}

class _VistaAsincronaState<T> extends State<VistaAsincrona<T>> {
  late Future<T> _futuro = widget.cargar();

  Future<void> _recargar() async {
    final f = widget.cargar();
    setState(() => _futuro = f);
    try {
      await f;
    } catch (_) {/* el error se muestra en pantalla */}
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _futuro,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return Semantics(
              label: 'Cargando',
              liveRegion: true,
              child: widget.esqueleto ?? const EsqueletoLista(),
            );
          }
          if (s.hasError) return EstadoError(error: s.error!, reintentar: _recargar);
          final datos = s.data as T;
          if (widget.esVacio?.call(datos) ?? false) return widget.vacio ?? const EstadoVacio();
          return widget.construir(context, datos, _recargar);
        },
      );
}

/// Bloques grises que "dibujan" la forma del contenido mientras carga.
/// Se siente más rápido que un spinner y evita saltos de diseño.
class Esqueleto extends StatefulWidget {
  const Esqueleto({super.key, this.alto = 16, this.ancho, this.radio = 8});
  final double alto;
  final double? ancho;
  final double radio;
  @override
  State<Esqueleto> createState() => _EsqueletoState();
}

class _EsqueletoState extends State<Esqueleto> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Respeta "reducir movimiento" del sistema (accesibilidad).
    final sinAnimacion = MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        height: widget.alto,
        width: widget.ancho,
        decoration: BoxDecoration(
          color: Color.lerp(ColoresCartec.cremaProfunda, ColoresCartec.doradoClaro, sinAnimacion ? 0.3 : _c.value * 0.6),
          borderRadius: BorderRadius.circular(widget.radio),
        ),
      ),
    );
  }
}

class EsqueletoLista extends StatelessWidget {
  const EsqueletoLista({super.key, this.filas = 4});
  final int filas;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xl),
          child: Column(children: [
            for (var i = 0; i < filas; i++) ...[
              const Row(children: [
                Esqueleto(alto: 48, ancho: 48, radio: 12),
                SizedBox(width: Espacio.l),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Esqueleto(alto: 16, ancho: 220),
                    SizedBox(height: Espacio.s),
                    Esqueleto(alto: 12),
                  ]),
                ),
              ]),
              const SizedBox(height: Espacio.xl),
            ],
          ]),
        ),
      );
}

class EsqueletoTarjetas extends StatelessWidget {
  const EsqueletoTarjetas({super.key, this.cantidad = 6});
  final int cantidad;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xl),
          child: Wrap(spacing: Espacio.l, runSpacing: Espacio.l, children: [
            for (var i = 0; i < cantidad; i++)
              const SizedBox(width: 320, child: Esqueleto(alto: 180, radio: 14)),
          ]),
        ),
      );
}

/// Estado vacío que explica qué falta y qué hacer, en vez de una pantalla en blanco.
class EstadoVacio extends StatelessWidget {
  const EstadoVacio({
    super.key,
    this.icono = Icons.inbox_outlined,
    this.titulo = 'Todavía no hay nada aquí',
    this.mensaje,
    this.accion,
  });
  final IconData icono;
  final String titulo;
  final String? mensaje;
  final Widget? accion;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xxl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                padding: const EdgeInsets.all(Espacio.l),
                decoration: const BoxDecoration(color: ColoresCartec.doradoClaro, shape: BoxShape.circle),
                child: Icon(icono, size: 36, color: ColoresCartec.azulMarino),
              ),
              const SizedBox(height: Espacio.l),
              Text(titulo, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
              if (mensaje != null) ...[
                const SizedBox(height: Espacio.s),
                Text(mensaje!, textAlign: TextAlign.center, style: const TextStyle(color: ColoresCartec.gris)),
              ],
              if (accion != null) ...[const SizedBox(height: Espacio.xl), accion!],
            ]),
          ),
        ),
      );
}

/// Error con significado y una salida: reintentar, iniciar sesión o volver.
class EstadoError extends StatelessWidget {
  const EstadoError({super.key, required this.error, this.reintentar});
  final Object error;
  final VoidCallback? reintentar;

  @override
  Widget build(BuildContext context) {
    final e = error;
    final pideSesion = e is ErrorLms && e.pideSesion;
    final sinPermiso = e is ErrorLms && e.sinPermiso;
    final sinRed = e is! ErrorLms;
    final (icono, titulo) = pideSesion
        ? (Icons.lock_outline, 'Inicia sesión para continuar')
        : sinPermiso
            ? (Icons.block, 'No tienes acceso a esta sección')
            : sinRed
                ? (Icons.wifi_off_rounded, 'No pudimos conectar con el aula')
                : (Icons.error_outline, 'Algo no salió bien');
    final mensaje = e is ErrorLms
        ? e.mensaje
        : e is TimeoutException
            ? 'El servidor tardó demasiado. Puede estar despertando: intenta otra vez.'
            : 'Revisa tu conexión a internet e intenta de nuevo.';
    return EstadoVacio(
      icono: icono,
      titulo: titulo,
      mensaje: mensaje,
      accion: pideSesion
          ? FilledButton(onPressed: () => context.go('/ingresar'), child: const Text('Iniciar sesión'))
          : sinPermiso
              ? OutlinedButton(onPressed: () => context.go('/'), child: const Text('Ir al inicio'))
              : reintentar == null
                  ? null
                  : FilledButton.icon(onPressed: reintentar, icon: const Icon(Icons.refresh), label: const Text('Reintentar')),
    );
  }
}

/// Mensaje corto abajo de la pantalla.
/// Con [deshacer], el aviso dura más y trae el botón "Deshacer".
void avisar(BuildContext context, Object mensajeOError, {bool exito = false, VoidCallback? deshacer}) {
  final texto = switch (mensajeOError) {
    String s => s,
    ErrorLms e => e.mensaje,
    TimeoutException _ => 'El servidor tardó demasiado. Intenta de nuevo.',
    _ => 'No pudimos completar la acción. Revisa tu conexión.',
  };
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      duration: deshacer == null ? const Duration(seconds: 4) : const Duration(seconds: 10),
      action: deshacer == null
          ? null
          : SnackBarAction(label: 'Deshacer', textColor: ColoresCartec.doradoClaro, onPressed: deshacer),
      content: Row(children: [
        Icon(exito ? Icons.check_circle : Icons.info_outline, color: ColoresCartec.doradoClaro),
        const SizedBox(width: Espacio.m),
        Expanded(child: Text(texto)),
      ]),
    ));
}

/// Pide confirmación antes de algo que no se puede deshacer.
Future<bool> confirmar(BuildContext context,
    {required String titulo, required String mensaje, String accion = 'Eliminar', bool peligro = true}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: Text(mensaje),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(
          style: peligro ? FilledButton.styleFrom(backgroundColor: ColoresCartec.error) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(accion),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Pide un texto corto (un título). Devuelve null si se cancela.
Future<String?> pedirTexto(BuildContext context,
        {required String titulo, required String etiqueta, String inicial = '', String accion = 'Crear'}) =>
    showDialog<String>(
        context: context, builder: (_) => _DialogoTexto(titulo: titulo, etiqueta: etiqueta, inicial: inicial, accion: accion));

class _DialogoTexto extends StatefulWidget {
  const _DialogoTexto({required this.titulo, required this.etiqueta, required this.inicial, required this.accion});
  final String titulo, etiqueta, inicial, accion;
  @override
  State<_DialogoTexto> createState() => _DialogoTextoState();
}

class _DialogoTextoState extends State<_DialogoTexto> {
  late final _c = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _listo() {
    if (_c.text.trim().length >= 2) Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.titulo),
        content: TextField(
          controller: _c,
          autofocus: true,
          maxLength: 160,
          decoration: InputDecoration(labelText: widget.etiqueta),
          onSubmitted: (_) => _listo(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _listo, child: Text(widget.accion)),
        ],
      );
}
