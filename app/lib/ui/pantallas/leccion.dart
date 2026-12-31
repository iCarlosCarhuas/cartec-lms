import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../datos/api_lms.dart';
import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';

class PantallaLeccion extends StatefulWidget {
  const PantallaLeccion(
      {super.key, required this.repo, required this.sesion, required this.leccionId, required this.cursoId, this.titulo});
  final RepositorioLms repo;
  final SesionControlador sesion;
  final String leccionId, cursoId;
  final String? titulo;
  @override
  State<PantallaLeccion> createState() => _PantallaLeccionState();
}

class _PantallaLeccionState extends State<PantallaLeccion> {
  late Future<ContenidoLeccion> _contenido = widget.repo.contenido(widget.leccionId);
  bool _ocupado = false;

  Future<void> _completar() async {
    setState(() => _ocupado = true);
    try {
      await widget.repo.completar(widget.leccionId);
      if (mounted) context.go('/cursos/${widget.cursoId}');
    } catch (e) {
      if (mounted) avisar(context, e);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BarraCartec(sesion: widget.sesion),
        body: ListView(children: [
          Contenido(
            anchoMax: 760,
            child: Cargando<ContenidoLeccion>(
              future: _contenido,
              reintentar: () => setState(() => _contenido = widget.repo.contenido(widget.leccionId)),
              builder: (context, c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextButton.icon(
                  onPressed: () => context.go('/cursos/${widget.cursoId}'),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Volver al curso'),
                ),
                if (widget.titulo != null) Text(widget.titulo!, style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                if (c.urlVideo != null)
                  Card(
                    color: ColoresCartec.azulMarino,
                    child: ListTile(
                      leading: const Icon(Icons.play_circle_fill, color: ColoresCartec.dorado, size: 36),
                      title: const Text('Ver el video de la lección', style: TextStyle(color: ColoresCartec.crema)),
                      onTap: () => launchUrl(Uri.parse(c.urlVideo!), mode: LaunchMode.externalApplication),
                    ),
                  ),
                const SizedBox(height: 12),
                Card(child: Padding(padding: const EdgeInsets.all(20), child: TextoLeccion(c.cuerpo))),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _ocupado ? null : _completar,
                  icon: const Icon(Icons.check),
                  label: const Text('Marcar como completada'),
                ),
              ]),
            ),
          ),
        ]),
      );
}

/// Muestra Markdown sencillo (títulos con #, viñetas con -, párrafos)
/// sin depender de paquetes extra. El texto se pinta como texto: nunca
/// se interpreta como HTML (sin riesgo de XSS).
class TextoLeccion extends StatelessWidget {
  const TextoLeccion(this.markdown, {super.key});
  final String markdown;
  @override
  Widget build(BuildContext context) {
    final estilos = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final linea in markdown.split('\n'))
        if (linea.trim().isEmpty)
          const SizedBox(height: 8)
        else if (linea.startsWith('## '))
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(linea.substring(3), style: estilos.titleLarge?.copyWith(fontWeight: FontWeight.w700)))
        else if (linea.startsWith('# '))
          Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(linea.substring(2), style: estilos.headlineSmall))
        else if (linea.startsWith('- '))
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 4),
            child: Text('•  ${linea.substring(2)}', style: const TextStyle(fontSize: 16, height: 1.5)),
          )
        else
          SelectableText(linea, style: const TextStyle(fontSize: 16, height: 1.6)),
    ]);
  }
}
