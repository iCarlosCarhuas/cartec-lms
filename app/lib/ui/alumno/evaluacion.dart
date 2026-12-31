import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Rendir una evaluación: una pregunta a la vez (menos carga mental,
/// mejor en celular), con mapa de preguntas, revisión antes de enviar y
/// resultado inmediato. La CALIFICACIÓN ocurre en la base, nunca en la
/// app: las respuestas correctas jamás viajan al navegador.
class PantallaEvaluacion extends StatefulWidget {
  const PantallaEvaluacion({super.key, required this.dep, required this.evaluacionId, required this.cursoId});
  final Dependencias dep;
  final String evaluacionId, cursoId;
  @override
  State<PantallaEvaluacion> createState() => _PantallaEvaluacionState();
}

class _PantallaEvaluacionState extends State<PantallaEvaluacion> {
  final Map<String, Set<String>> _respuestas = {};
  int _actual = -1; // -1 = portada
  bool _enviando = false;
  ResultadoIntento? _resultado;

  Future<void> _enviar(Evaluacion e) async {
    final sinResponder = e.preguntas.where((p) => (_respuestas[p.id] ?? {}).isEmpty).length;
    final ok = await confirmar(
      context,
      titulo: '¿Enviar tus respuestas?',
      mensaje: sinResponder == 0
          ? 'Respondiste todas las preguntas. Después de enviar no podrás cambiarlas.'
          : 'Te faltan $sinResponder ${sinResponder == 1 ? 'pregunta' : 'preguntas'}. Las que dejes en blanco cuentan como incorrectas.',
      accion: 'Enviar',
      peligro: false,
    );
    if (!ok || !mounted) return;
    setState(() => _enviando = true);
    try {
      final r = await widget.dep.repo.rendir(e.id, {
        for (final p in e.preguntas)
          if ((_respuestas[p.id] ?? {}).isNotEmpty) p.id: _respuestas[p.id]!,
      });
      if (mounted) setState(() => _resultado = r);
    } catch (err) {
      if (mounted) avisar(context, err);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _reintentar() => setState(() {
        _resultado = null;
        _respuestas.clear();
        _actual = 0;
      });

  @override
  Widget build(BuildContext context) => VistaAsincrona<Evaluacion>(
        cargar: () => widget.dep.repo.evaluacion(widget.evaluacionId),
        esVacio: (e) => e.preguntas.isEmpty,
        vacio: const EstadoVacio(icono: Icons.quiz_outlined, titulo: 'Esta evaluación todavía no tiene preguntas'),
        construir: (context, e, _) => ListView(children: [
          Contenido(
            anchoMax: 760,
            child: _resultado != null
                ? _Resultado(r: _resultado!, cursoId: widget.cursoId, alReintentar: _reintentar)
                : _actual < 0
                    ? _portada(context, e)
                    : _pregunta(context, e),
          ),
        ]),
      );

  Widget _portada(BuildContext context, Evaluacion e) => Card(
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xxl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Insignia(e.esFinal ? 'Evaluación final' : 'Evaluación de módulo',
                tono: e.esFinal ? TonoInsignia.marca : TonoInsignia.neutro,
                icono: e.esFinal ? Icons.workspace_premium : Icons.quiz_outlined),
            const SizedBox(height: Espacio.l),
            Semantics(header: true, child: Text(e.titulo, style: Theme.of(context).textTheme.headlineMedium)),
            const SizedBox(height: Espacio.xl),
            _Regla(Icons.format_list_numbered, '${e.preguntas.length} preguntas'),
            _Regla(Icons.flag_outlined, 'Apruebas con ${e.notaAprobacion.toStringAsFixed(0)} de 100'),
            _Regla(Icons.replay, 'Tienes hasta ${e.maxIntentos} ${e.maxIntentos == 1 ? 'intento' : 'intentos'}'),
            const _Regla(Icons.checklist, 'Algunas preguntas tienen más de una respuesta correcta: marca todas.'),
            if (e.esFinal) const _Regla(Icons.workspace_premium_outlined, 'Si apruebas, recibes tu certificado al instante.'),
            const SizedBox(height: Espacio.xl),
            FilledButton.icon(
              onPressed: () => setState(() => _actual = 0),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Comenzar'),
            ),
          ]),
        ),
      );

  Widget _pregunta(BuildContext context, Evaluacion e) {
    final p = e.preguntas[_actual];
    final marcadas = _respuestas[p.id] ?? <String>{};
    final respondidas = e.preguntas.where((q) => (_respuestas[q.id] ?? {}).isNotEmpty).length;
    final ultima = _actual == e.preguntas.length - 1;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(e.titulo, style: const TextStyle(color: ColoresCartec.doradoTexto, fontWeight: FontWeight.w800)),
      const SizedBox(height: Espacio.s),
      BarraAvance(porcentaje: respondidas / e.preguntas.length * 100, alto: 8),
      const SizedBox(height: Espacio.l),
      // Mapa de preguntas: saltar a cualquiera y ver cuáles faltan.
      Wrap(spacing: Espacio.s, runSpacing: Espacio.s, children: [
        for (final (i, q) in e.preguntas.indexed)
          Semantics(
            button: true,
            selected: i == _actual,
            label: 'Pregunta ${i + 1}${(_respuestas[q.id] ?? {}).isNotEmpty ? ', respondida' : ', sin responder'}',
            child: InkWell(
              onTap: () => setState(() => _actual = i),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == _actual
                      ? ColoresCartec.azulMarino
                      : (_respuestas[q.id] ?? {}).isNotEmpty
                          ? ColoresCartec.doradoClaro
                          : ColoresCartec.blanco,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: ColoresCartec.doradoClaro),
                ),
                child: Text('${i + 1}',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: i == _actual ? ColoresCartec.crema : ColoresCartec.azulMarino)),
              ),
            ),
          ),
      ]),
      const SizedBox(height: Espacio.xl),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Pregunta ${_actual + 1} de ${e.preguntas.length}', style: const TextStyle(color: ColoresCartec.gris)),
            const SizedBox(height: Espacio.s),
            Semantics(header: true, child: Text(p.enunciado, style: Theme.of(context).textTheme.titleLarge)),
            const SizedBox(height: Espacio.l),
            for (final o in p.opciones)
              Padding(
                padding: const EdgeInsets.only(bottom: Espacio.s),
                child: Material(
                  color: marcadas.contains(o.id) ? ColoresCartec.crema : ColoresCartec.blanco,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                        color: marcadas.contains(o.id) ? ColoresCartec.azulMarino : ColoresCartec.doradoClaro,
                        width: marcadas.contains(o.id) ? 2 : 1),
                  ),
                  child: CheckboxListTile(
                    value: marcadas.contains(o.id),
                    onChanged: (v) => setState(() {
                      final s = _respuestas.putIfAbsent(p.id, () => <String>{});
                      v == true ? s.add(o.id) : s.remove(o.id);
                    }),
                    title: Text(o.texto, style: const TextStyle(fontSize: 16)),
                    controlAffinity: ListTileControlAffinity.leading,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: Espacio.xl),
      Row(children: [
        OutlinedButton.icon(
          onPressed: _actual == 0 ? null : () => setState(() => _actual--),
          icon: const Icon(Icons.chevron_left),
          label: const Text('Anterior'),
        ),
        const Spacer(),
        if (ultima)
          FilledButton.icon(
            onPressed: _enviando ? null : () => _enviar(e),
            icon: _enviando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.send),
            label: Text(_enviando ? 'Calificando...' : 'Enviar respuestas'),
          )
        else
          FilledButton.icon(
            onPressed: () => setState(() => _actual++),
            icon: const Icon(Icons.chevron_right),
            label: const Text('Siguiente'),
          ),
      ]),
    ]);
  }
}

class _Regla extends StatelessWidget {
  const _Regla(this.icono, this.texto);
  final IconData icono;
  final String texto;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Espacio.m),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icono, size: 20, color: ColoresCartec.doradoTexto),
          const SizedBox(width: Espacio.m),
          Expanded(child: Text(texto, style: const TextStyle(fontSize: 16))),
        ]),
      );
}

class _Resultado extends StatelessWidget {
  const _Resultado({required this.r, required this.cursoId, required this.alReintentar});
  final ResultadoIntento r;
  final String cursoId;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xxl),
          child: Column(children: [
            Icon(r.aprobado ? Icons.emoji_events : Icons.psychology_alt_outlined,
                size: 64, color: r.aprobado ? ColoresCartec.dorado : ColoresCartec.azulSuave),
            const SizedBox(height: Espacio.l),
            Text(r.aprobado ? '¡Aprobaste!' : 'Esta vez no alcanzó', style: t.headlineMedium),
            const SizedBox(height: Espacio.s),
            Text('Intento ${r.numero}', style: const TextStyle(color: ColoresCartec.gris)),
            const SizedBox(height: Espacio.xl),
            Text(r.nota.toStringAsFixed(r.nota % 1 == 0 ? 0 : 1),
                style: t.displaySmall?.copyWith(color: r.aprobado ? ColoresCartec.exito : ColoresCartec.azulMarino)),
            Text('de 100 · necesitabas ${r.notaAprobacion.toStringAsFixed(0)}', style: const TextStyle(color: ColoresCartec.gris)),
            if (r.certificado != null) ...[
              const SizedBox(height: Espacio.xl),
              Container(
                padding: const EdgeInsets.all(Espacio.l),
                decoration: BoxDecoration(
                  color: ColoresCartec.crema,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: ColoresCartec.dorado),
                ),
                child: Column(children: [
                  const Text('Tu certificado', style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: Espacio.s),
                  SelectableText(r.certificado!,
                      style: const TextStyle(fontSize: 22, letterSpacing: 3, fontWeight: FontWeight.w800, fontFamily: 'monospace')),
                  const SizedBox(height: Espacio.s),
                  Wrap(spacing: Espacio.s, children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: r.certificado!));
                        avisar(context, 'Código copiado.', exito: true);
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copiar código'),
                    ),
                    TextButton.icon(
                      onPressed: () => context.go('/verificar/${r.certificado}'),
                      icon: const Icon(Icons.verified_outlined),
                      label: const Text('Ver certificado'),
                    ),
                  ]),
                ]),
              ),
            ],
            const SizedBox(height: Espacio.xl),
            Wrap(spacing: Espacio.m, runSpacing: Espacio.m, alignment: WrapAlignment.center, children: [
              if (!r.aprobado && r.intentosRestantes > 0)
                FilledButton.icon(
                  onPressed: alReintentar,
                  icon: const Icon(Icons.replay),
                  label: Text('Intentar otra vez (${r.intentosRestantes} ${r.intentosRestantes == 1 ? 'queda' : 'quedan'})'),
                ),
              if (!r.aprobado && r.intentosRestantes == 0)
                const Text('Ya usaste todos tus intentos. Habla con tu docente.', textAlign: TextAlign.center),
              OutlinedButton(onPressed: () => context.go('/cursos/$cursoId'), child: const Text('Volver al curso')),
            ]),
          ]),
        ),
      ),
    );
  }
}
