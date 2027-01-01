import 'package:flutter/material.dart';

import '../../dominio/materiales.dart';
import '../../tema/tema_cartec.dart';
import 'marca_agua.dart';

/// Documento convertido en imágenes: cada página es una grilla de
/// mosaicos que Flutter pinta en su lienzo (canvas). No hay PDF que bajar
/// ni <img> con "Guardar imagen como…"; la marca de agua va encima de
/// cada página.
class VisorPaginas extends StatelessWidget {
  const VisorPaginas({super.key, required this.paginas, required this.marcaAgua});
  final List<PaginaMaterial> paginas;
  final String marcaAgua;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (i, p) in paginas.indexed) ...[
          Card(
            clipBehavior: Clip.antiAlias,
            child: AspectRatio(
              aspectRatio: p.ancho / p.alto,
              child: MarcaDeAgua(
                texto: marcaAgua,
                child: LayoutBuilder(builder: (context, c) {
                  final escala = c.maxWidth / p.ancho;
                  return Stack(children: [
                    const Positioned.fill(child: ColoredBox(color: Colors.white)),
                    for (final m in p.mosaicos)
                      Positioned(
                        left: m.x * escala,
                        top: m.y * escala,
                        // +1 px tapa la costura entre mosaicos al redondear.
                        width: m.ancho * escala + 1,
                        height: m.alto * escala + 1,
                        child: Image.network(
                          m.url,
                          fit: BoxFit.fill,
                          filterQuality: FilterQuality.medium,
                          errorBuilder: (_, _, _) => const ColoredBox(color: ColoresCartec.crema),
                        ),
                      ),
                  ]);
                }),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: Espacio.l, top: Espacio.xs),
            child: Text('Página ${i + 1} de ${paginas.length}', style: const TextStyle(color: ColoresCartec.gris, fontSize: 12)),
          ),
        ],
      ]);
}
