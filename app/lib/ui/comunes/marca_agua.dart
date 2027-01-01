import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

/// Marca de agua con el nombre y el correo de quien mira, encima de un
/// video o documento de pago.
///
/// No impide una captura de pantalla ni una grabación (nada en un
/// navegador puede impedirlo). Lo que hace es que cualquier copia que se
/// reparta lleve el nombre de quien la sacó: eso es lo que disuade.
/// - Un texto grande y tenue en diagonal, repetido: difícil de recortar.
/// - Un texto pequeño que cambia de lugar cada 20 segundos: difícil de
///   tapar con un recuadro en una grabación.
/// No recibe toques ([IgnorePointer]): el contenido se usa normal.
class MarcaDeAgua extends StatefulWidget {
  const MarcaDeAgua({super.key, required this.texto, required this.child});
  final String texto;
  final Widget child;

  @override
  State<MarcaDeAgua> createState() => _MarcaDeAguaState();
}

class _MarcaDeAguaState extends State<MarcaDeAgua> {
  final _azar = Random();
  Timer? _reloj;
  Alignment _lugar = const Alignment(-0.8, -0.8);

  @override
  void initState() {
    super.initState();
    _reloj = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _lugar = Alignment(_azar.nextDouble() * 1.6 - 0.8, _azar.nextDouble() * 1.6 - 0.8));
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.texto.trim().isEmpty) return widget.child;
    return Stack(children: [
      widget.child,
      Positioned.fill(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: ClipRect(
              child: LayoutBuilder(builder: (context, c) {
                final filas = max(2, (c.maxHeight / 140).ceil());
                return Stack(children: [
                  // Diagonal repetida, muy tenue.
                  Center(
                    child: Transform.rotate(
                      angle: -0.45,
                      child: OverflowBox(
                        maxWidth: c.maxWidth * 2,
                        maxHeight: c.maxHeight * 2,
                        child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                          for (var i = 0; i < filas * 2; i++)
                            Text(
                              '${widget.texto}     ${widget.texto}',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.10),
                                shadows: [Shadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 2)],
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ),
                  // Sello que se mueve.
                  AnimatedAlign(
                    duration: const Duration(seconds: 2),
                    curve: Curves.easeInOut,
                    alignment: _lugar,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.28),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(widget.texto,
                          style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.75))),
                    ),
                  ),
                ]);
              }),
            ),
          ),
        ),
      ),
    ]);
  }
}
