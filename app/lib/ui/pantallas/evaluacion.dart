import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../datos/api_lms.dart';
import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';

class PantallaEvaluacion extends StatefulWidget {
  const PantallaEvaluacion(
      {super.key, required this.repo, required this.sesion, required this.evaluacionId, required this.cursoId});
  final RepositorioLms repo;
  final SesionControlador sesion;
  final String evaluacionId, cursoId;
  @override
  State<PantallaEvaluacion> createState() => _PantallaEvaluacionState();
}

class _PantallaEvaluacionState extends State<PantallaEvaluacion> {
  late Future<Evaluacion> _evaluacion = widget.repo.evaluacion(widget.evaluacionId);
  final Map<String, Set<String>> _marcadas = {};
  ResultadoIntento? _resultado;
  bool _enviando = false;

  Future<void> _enviar(Evaluacion e) async {
    final faltan = e.preguntas.where((p) => (_marcadas[p.id] ?? {}).isEmpty).length;
    if (faltan > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Te falta responder $faltan ${faltan == 1 ? 'pregunta' : 'preguntas'}.')));
      return;
    }
    setState(() => _enviando = true);
    try {
      final r = await widget.repo.rendir(e.id, _marcadas);
      setState(() => _resultado = r);
    } catch (err) {
      if (mounted) avisar(context, err);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BarraCartec(sesion: widget.sesion),
        body: ListView(children: [
          Contenido(
            anchoMax: 760,
            child: Cargando<Evaluacion>(
              future: _evaluacion,
              builder: (context, e) => _resultado != null ? _vistaResultado(e, _resultado!) : _vistaPreguntas(e),
            ),
          ),
        ]),
      );

  Widget _vistaPreguntas(Evaluacion e) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e.titulo, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 4),
        Text('Apruebas con ${e.notaAprobacion.toStringAsFixed(0)} de 100 · Hasta ${e.maxIntentos} intentos · '
            'Marca la o las respuestas correctas.'),
        const SizedBox(height: 16),
        for (final (i, p) in e.preguntas.indexed)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${i + 1}. ${p.enunciado}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                for (final o in p.opciones)
                  CheckboxListTile(
                    value: _marcadas[p.id]?.contains(o.id) ?? false,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: ColoresCartec.azulMarino,
                    title: Text(o.texto),
                    onChanged: (v) => setState(() {
                      final set = _marcadas.putIfAbsent(p.id, () => <String>{});
                      v == true ? set.add(o.id) : set.remove(o.id);
                    }),
                  ),
              ]),
            ),
          ),
        FilledButton.icon(
          onPressed: _enviando ? null : () => _enviar(e),
          icon: const Icon(Icons.send),
          label: Text(_enviando ? 'Calificando...' : 'Enviar respuestas'),
        ),
      ]);

  Widget _vistaResultado(Evaluacion e, ResultadoIntento r) => Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Icon(r.aprobado ? Icons.emoji_events : Icons.refresh,
                size: 56, color: r.aprobado ? ColoresCartec.dorado : ColoresCartec.azulMarino),
            const SizedBox(height: 8),
            Text(r.aprobado ? '¡Aprobaste!' : 'Todavía no',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text('Tu nota: ${r.nota.toStringAsFixed(0)} de 100 (necesitas ${r.notaAprobacion.toStringAsFixed(0)}).'),
            if (!r.aprobado) Text('Te quedan ${r.intentosRestantes} intentos.'),
            if (r.certificado != null) ...[
              const SizedBox(height: 16),
              const Text('Tu certificado ya está emitido. Código de verificación:'),
              const SizedBox(height: 6),
              SelectableText(r.certificado!,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 2)),
              const SizedBox(height: 8),
              OutlinedButton(
                  onPressed: () => context.go('/verificar/${r.certificado}'), child: const Text('Ver certificado')),
            ],
            const SizedBox(height: 16),
            Wrap(spacing: 12, children: [
              if (!r.aprobado && r.intentosRestantes > 0)
                FilledButton(
                    onPressed: () => setState(() {
                          _resultado = null;
                          _marcadas.clear();
                        }),
                    child: const Text('Intentar de nuevo')),
              OutlinedButton(onPressed: () => context.go('/cursos/${widget.cursoId}'), child: const Text('Volver al curso')),
            ]),
          ]),
        ),
      );
}
