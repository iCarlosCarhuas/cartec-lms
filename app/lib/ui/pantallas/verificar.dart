import 'package:flutter/material.dart';

import '../../datos/api_lms.dart';
import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';

/// Página pública: cualquiera (un empleador, un colegio) comprueba un
/// certificado con su código.
class PantallaVerificar extends StatefulWidget {
  const PantallaVerificar({super.key, required this.repo, required this.sesion, this.codigoInicial});
  final RepositorioLms repo;
  final SesionControlador sesion;
  final String? codigoInicial;
  @override
  State<PantallaVerificar> createState() => _PantallaVerificarState();
}

class _PantallaVerificarState extends State<PantallaVerificar> {
  late final _codigo = TextEditingController(text: widget.codigoInicial ?? '');
  Future<Certificado>? _resultado;

  @override
  void initState() {
    super.initState();
    if ((widget.codigoInicial ?? '').isNotEmpty) _resultado = widget.repo.verificar(widget.codigoInicial!);
  }

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: BarraCartec(sesion: widget.sesion),
        bottomNavigationBar: const NavInferior(indice: 3),
        body: ListView(children: [
          Contenido(
            anchoMax: 640,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Verificar un certificado', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              const Text('Escribe el código que aparece en el certificado, por ejemplo A1B2-C3D4-E5F6-0718.'),
              const SizedBox(height: 16),
              TextField(
                controller: _codigo,
                textCapitalization: TextCapitalization.characters,
                maxLength: 19,
                decoration: const InputDecoration(labelText: 'Código', counterText: ''),
                onSubmitted: (_) => setState(() => _resultado = widget.repo.verificar(_codigo.text)),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => setState(() => _resultado = widget.repo.verificar(_codigo.text)),
                child: const Text('Verificar'),
              ),
              const SizedBox(height: 20),
              if (_resultado != null)
                Cargando<Certificado>(
                  future: _resultado!,
                  builder: (context, c) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Row(children: [
                          Icon(Icons.verified, color: ColoresCartec.exito),
                          SizedBox(width: 8),
                          Text('Certificado válido', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                        ]),
                        const SizedBox(height: 12),
                        Text(c.institucion, style: const TextStyle(color: ColoresCartec.dorado, fontWeight: FontWeight.w700)),
                        Text('Otorgado a ${c.alumno}', style: Theme.of(context).textTheme.titleLarge),
                        Text('por aprobar "${c.curso}"'),
                        const SizedBox(height: 8),
                        Text('Emitido: ${c.emitidoEn.split('T').first} · Código ${c.codigo}'),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      );
}
