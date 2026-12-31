import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';

/// Verificación pública de certificados: cualquiera (un colegio, una
/// empresa) confirma que el certificado es real con su código.
/// Solo muestra lo que el certificado dice; no expone otros datos.
class PantallaVerificar extends StatefulWidget {
  const PantallaVerificar({super.key, required this.dep, this.codigoInicial});
  final Dependencias dep;
  final String? codigoInicial;
  @override
  State<PantallaVerificar> createState() => _PantallaVerificarState();
}

class _PantallaVerificarState extends State<PantallaVerificar> {
  late final _codigo = TextEditingController(text: widget.codigoInicial?.toUpperCase() ?? '');
  Future<Certificado>? _resultado;

  @override
  void initState() {
    super.initState();
    if ((widget.codigoInicial ?? '').isNotEmpty) _resultado = widget.dep.repo.verificar(widget.codigoInicial!);
  }

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  void _verificar() {
    final c = _codigo.text.trim().toUpperCase();
    if (c.length != 19) {
      avisar(context, 'El código tiene 16 caracteres en 4 grupos, por ejemplo A1B2-C3D4-E5F6-0789.');
      return;
    }
    context.go('/verificar/$c');
  }

  @override
  Widget build(BuildContext context) => ListView(children: [
        Contenido(
          anchoMax: 640,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const EncabezadoSeccion(
              nivel: 1,
              titulo: 'Verificar un certificado',
              subtitulo: 'Escribe el código que aparece en el certificado.',
            ),
            const SizedBox(height: Espacio.xl),
            TextField(
              controller: _codigo,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [_FormatoCodigo()],
              style: const TextStyle(fontSize: 22, letterSpacing: 3, fontWeight: FontWeight.w700, fontFamily: 'monospace'),
              decoration: const InputDecoration(labelText: 'Código', hintText: 'XXXX-XXXX-XXXX-XXXX'),
              onSubmitted: (_) => _verificar(),
            ),
            const SizedBox(height: Espacio.l),
            FilledButton.icon(onPressed: _verificar, icon: const Icon(Icons.verified_outlined), label: const Text('Verificar')),
            const SizedBox(height: Espacio.xxl),
            if (_resultado != null)
              FutureBuilder<Certificado>(
                future: _resultado,
                builder: (context, s) {
                  if (s.connectionState != ConnectionState.done) return const EsqueletoLista(filas: 2);
                  if (s.hasError) {
                    final e = s.error;
                    final noExiste = e is ErrorLms && e.estado == 404;
                    return noExiste
                        ? const EstadoVacio(
                            icono: Icons.gpp_bad_outlined,
                            titulo: 'No encontramos ese certificado',
                            mensaje: 'Revisa el código. Si lo copiaste bien, el certificado no es válido.',
                          )
                        : EstadoError(error: e!, reintentar: _verificar);
                  }
                  return _Certificado(c: s.data!);
                },
              ),
          ]),
        ),
      ]);
}

class _Certificado extends StatelessWidget {
  const _Certificado({required this.c});
  final Certificado c;
  @override
  Widget build(BuildContext context) {
    final fecha = DateTime.tryParse(c.emitidoEn)?.toLocal();
    final textoFecha = fecha == null ? c.emitidoEn : '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(Espacio.xxl),
        decoration: BoxDecoration(
          color: ColoresCartec.blanco,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: ColoresCartec.dorado, width: 2),
        ),
        child: Column(children: [
          const Insignia('Certificado válido', tono: TonoInsignia.exito, icono: Icons.verified),
          const SizedBox(height: Espacio.xl),
          const LogoCartec(alto: 64),
          const SizedBox(height: Espacio.l),
          Text(c.institucion, style: const TextStyle(color: ColoresCartec.doradoTexto, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
          const SizedBox(height: Espacio.l),
          const Text('certifica que'),
          const SizedBox(height: Espacio.s),
          Text(c.alumno, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: Espacio.s),
          const Text('aprobó el curso'),
          const SizedBox(height: Espacio.s),
          Text(c.curso, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: Espacio.xl),
          Text('Emitido el $textoFecha · Código ${c.codigo}', style: const TextStyle(color: ColoresCartec.gris)),
        ]),
      ),
    );
  }
}

/// Escribe el guion solo: "a1b2c3" → "A1B2-C3". Acepta solo 0-9 y A-F.
class _FormatoCodigo extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue anterior, TextEditingValue nuevo) {
    final limpio = nuevo.text.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
    final cortado = limpio.length > 16 ? limpio.substring(0, 16) : limpio;
    final grupos = <String>[for (var i = 0; i < cortado.length; i += 4) cortado.substring(i, (i + 4).clamp(0, cortado.length))];
    final texto = grupos.join('-');
    return TextEditingValue(text: texto, selection: TextSelection.collapsed(offset: texto.length));
  }
}
