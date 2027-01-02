import 'dart:async';

import 'package:flutter/material.dart';

import '../../tema/tema_cartec.dart';

/// Búsqueda que perdona tildes, mayúsculas y errores de tipeo, igual que
/// la de la base (private.coincide). Sirve para filtrar cualquier lista que
/// ya está en pantalla sin pedir nada al servidor.
String normalizar(String s) {
  const de = 'ÁÉÍÓÚÜÑáéíóúüñÀÈÌÒÙàèìòùÂÊÎÔÛâêîôû';
  const a = 'AEIOUUNaeiouunAEIOUaeiouAEIOUaeiou';
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? a[i] : c);
  }
  return b.toString().toLowerCase();
}

Set<String> _trigramas(String s) {
  final t = '  ${normalizar(s)} ';
  return {for (var i = 0; i + 3 <= t.length; i++) t.substring(i, i + 3)};
}

/// 0 a 1: cuántos trigramas comparten.
double parecido(String a, String b) {
  final ta = _trigramas(a), tb = _trigramas(b);
  if (ta.isEmpty && tb.isEmpty) return 0;
  return ta.intersection(tb).length / (ta.length > tb.length ? ta.length : tb.length);
}

/// ¿[texto] cumple [consulta]? Cada palabra buscada tiene que estar o
/// parecerse a una palabra del texto ("alumma" encuentra "Alumna").
bool coincide(String texto, String consulta) {
  final q = normalizar(consulta).trim();
  if (q.isEmpty) return true;
  final donde = normalizar(texto);
  final palabras = donde.split(RegExp(r'[^a-z0-9@._-]+')).where((w) => w.isNotEmpty).toList();
  for (final w in q.split(RegExp(r'\s+'))) {
    if (w.isEmpty || donde.contains(w)) continue;
    if (w.length >= 3 && palabras.any((p) => parecido(p, w) >= 0.5)) continue;
    return false;
  }
  return true;
}

/// Filtra [lista] por [consulta] usando el texto que da [campos].
List<T> filtrar<T>(List<T> lista, String consulta, String Function(T) campos) =>
    consulta.trim().isEmpty ? lista : [for (final x in lista) if (coincide(campos(x), consulta)) x];

/// La barra de búsqueda de todas las vistas: tolera tildes y errores,
/// con botón para borrar y una espera corta antes de buscar.
class BarraBusqueda extends StatefulWidget {
  const BarraBusqueda({super.key, required this.alCambiar, this.pista = 'Buscar', this.espera = const Duration(milliseconds: 250)});
  final void Function(String) alCambiar;
  final String pista;
  final Duration espera;
  @override
  State<BarraBusqueda> createState() => _BarraBusquedaState();
}

class _BarraBusquedaState extends State<BarraBusqueda> {
  final _c = TextEditingController();
  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _cambio(String v) {
    setState(() {});
    _t?.cancel();
    _t = Timer(widget.espera, () => widget.alCambiar(v));
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _c,
        onChanged: _cambio,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          hintText: widget.pista,
          isDense: true,
          suffixIcon: _c.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Borrar búsqueda',
                  icon: const Icon(Icons.close, color: ColoresCartec.gris),
                  onPressed: () {
                    _c.clear();
                    _cambio('');
                  },
                ),
        ),
      );
}
