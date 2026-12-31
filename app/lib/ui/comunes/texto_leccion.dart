import 'package:flutter/material.dart';

import '../../tema/tema_cartec.dart';

/// Muestra el contenido de una lección escrito en un Markdown sencillo:
///   # Título, ## Subtítulo, - viñeta, 1. lista, > nota, **negrita**.
///
/// SEGURIDAD: es un renderizador propio que solo crea Text. Nunca
/// interpreta HTML ni ejecuta nada: un `<script>` que un docente escriba
/// se muestra como texto (protección contra XSS, OWASP A03).
class TextoLeccion extends StatelessWidget {
  const TextoLeccion(this.markdown, {super.key});
  final String markdown;

  static final _numerada = RegExp(r'^(\d+)\.\s+(.*)$');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const cuerpo = TextStyle(fontSize: 17, height: 1.65, color: ColoresCartec.tinta);
    final bloques = <Widget>[];
    for (final linea in markdown.split('\n')) {
      final l = linea.trimRight();
      if (l.trim().isEmpty) {
        bloques.add(const SizedBox(height: Espacio.s));
      } else if (l.startsWith('## ')) {
        bloques.add(Padding(
          padding: const EdgeInsets.only(top: Espacio.l, bottom: Espacio.s),
          child: Semantics(header: true, child: Text(l.substring(3), style: t.titleLarge)),
        ));
      } else if (l.startsWith('# ')) {
        bloques.add(Padding(
          padding: const EdgeInsets.only(top: Espacio.l, bottom: Espacio.s),
          child: Semantics(header: true, child: Text(l.substring(2), style: t.headlineSmall)),
        ));
      } else if (l.startsWith('- ') || l.startsWith('* ')) {
        bloques.add(Padding(
          padding: const EdgeInsets.only(left: Espacio.s, bottom: Espacio.xs),
          child: _conNegritas('•  ${l.substring(2)}', cuerpo),
        ));
      } else if (_numerada.hasMatch(l)) {
        final m = _numerada.firstMatch(l)!;
        bloques.add(Padding(
          padding: const EdgeInsets.only(left: Espacio.s, bottom: Espacio.xs),
          child: _conNegritas('${m.group(1)}.  ${m.group(2)}', cuerpo),
        ));
      } else if (l.startsWith('> ')) {
        bloques.add(Container(
          margin: const EdgeInsets.symmetric(vertical: Espacio.s),
          padding: const EdgeInsets.all(Espacio.l),
          decoration: const BoxDecoration(
            color: ColoresCartec.crema,
            border: Border(left: BorderSide(color: ColoresCartec.dorado, width: 4)),
          ),
          child: _conNegritas(l.substring(2), cuerpo.copyWith(fontStyle: FontStyle.italic)),
        ));
      } else {
        bloques.add(_conNegritas(l, cuerpo, seleccionable: true));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: bloques);
  }

  /// **negrita** → TextSpan en negrita. Todo lo demás, texto plano.
  static Widget _conNegritas(String texto, TextStyle estilo, {bool seleccionable = false}) {
    if (!texto.contains('**')) {
      return seleccionable ? SelectableText(texto, style: estilo) : Text(texto, style: estilo);
    }
    final partes = texto.split('**');
    final spans = [
      for (var i = 0; i < partes.length; i++)
        TextSpan(text: partes[i], style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w800) : null),
    ];
    final raiz = TextSpan(style: estilo, children: spans);
    return seleccionable ? SelectableText.rich(raiz) : Text.rich(raiz);
  }
}
