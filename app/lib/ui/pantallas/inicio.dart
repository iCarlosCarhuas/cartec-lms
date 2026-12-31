import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../datos/api_lms.dart';
import '../../dominio/modelos.dart';
import '../../estado/sesion.dart';
import '../../tema/tema_cartec.dart';
import '../widgets/comunes.dart';
import 'catalogo.dart';

/// Portada: propuesta de valor, cifras reales y cursos destacados.
class PantallaInicio extends StatefulWidget {
  const PantallaInicio({super.key, required this.repo, required this.sesion});
  final RepositorioLms repo;
  final SesionControlador sesion;
  @override
  State<PantallaInicio> createState() => _PantallaInicioState();
}

class _PantallaInicioState extends State<PantallaInicio> {
  late Future<Estadisticas> _stats = widget.repo.estadisticas();
  late Future<Catalogo> _catalogo = widget.repo.catalogo();

  void _recargar() => setState(() {
        _stats = widget.repo.estadisticas();
        _catalogo = widget.repo.catalogo();
      });

  Widget _logoHero() => ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Image.asset('assets/logo_completo.jpg', semanticLabel: 'Logo de Academia CARTEC'),
      );

  Widget _textoHero(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('CIENCIA · MATEMÁTICA · FÍSICA',
            style: TextStyle(color: ColoresCartec.dorado, letterSpacing: 2, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Text('Aprende a tu ritmo, con cursos prácticos y certificados',
            style: Theme.of(context).textTheme.headlineLarge?.copyWith(color: ColoresCartec.crema)),
        const SizedBox(height: 12),
        const Text(
          'Clases, ejercicios evaluados y seguimiento de tu avance, todo en un solo lugar. '
          'Los docentes publican, los alumnos avanzan y la academia ve los resultados.',
          style: TextStyle(color: ColoresCartec.doradoClaro, fontSize: 16, height: 1.5),
        ),
        const SizedBox(height: 24),
        Wrap(spacing: 12, runSpacing: 12, children: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ColoresCartec.dorado, foregroundColor: ColoresCartec.azulMarino),
            onPressed: () => context.go('/cursos'),
            child: const Text('Ver cursos'),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: ColoresCartec.crema),
            onPressed: () => context.go(widget.sesion.conectado ? '/mi-aprendizaje' : '/ingresar'),
            child: const Text('Entrar al aula'),
          ),
        ]),
      ]);

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    return Scaffold(
      appBar: BarraCartec(sesion: widget.sesion),
      bottomNavigationBar: const NavInferior(indice: 0),
      body: ListView(children: [
        Container(
          color: ColoresCartec.azulMarino,
          child: Contenido(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: ancho > 860
                  ? Row(children: [
                      Expanded(flex: 3, child: _textoHero(context)),
                      const SizedBox(width: 40),
                      Expanded(flex: 2, child: _logoHero()),
                    ])
                  : Column(children: [_textoHero(context), const SizedBox(height: 28), _logoHero()]),
            ),
          ),
        ),
        Contenido(
          child: Cargando<Estadisticas>(
            future: _stats,
            reintentar: _recargar,
            builder: (context, s) => Wrap(spacing: 16, runSpacing: 16, children: [
              _Cifra(valor: '${s.cursosActivos}', etiqueta: 'cursos activos'),
              _Cifra(valor: '${s.alumnos}', etiqueta: 'alumnos'),
              _Cifra(valor: '${s.certificados}', etiqueta: 'certificados emitidos'),
              _Cifra(valor: '${s.tasaAprobacion.toStringAsFixed(0)}%', etiqueta: 'aprobación'),
            ]),
          ),
        ),
        Contenido(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Cursos', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            const Text('Cada curso tiene módulos, lecciones y una evaluación final con certificado.'),
            const SizedBox(height: 16),
            Cargando<Catalogo>(
              future: _catalogo,
              reintentar: _recargar,
              builder: (context, c) => GrillaCursos(cursos: c.cursos.take(6).toList()),
            ),
          ]),
        ),
        const Contenido(child: _QuienHaceQue()),
      ]),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra({required this.valor, required this.etiqueta});
  final String valor, etiqueta;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 230,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(valor,
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: ColoresCartec.azulMarino)),
              Text(etiqueta, style: const TextStyle(color: ColoresCartec.dorado, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );
}

class _QuienHaceQue extends StatelessWidget {
  const _QuienHaceQue();
  @override
  Widget build(BuildContext context) {
    Widget rol(IconData icono, String titulo, String texto) => SizedBox(
          width: 330,
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icono, color: ColoresCartec.dorado, size: 32),
                const SizedBox(height: 8),
                Text(titulo, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(texto),
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Quién hace qué', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 16),
      Wrap(spacing: 16, runSpacing: 16, children: [
        rol(Icons.school_outlined, 'Alumno', 'Se inscribe, ve lecciones, rinde evaluaciones y obtiene su certificado.'),
        rol(Icons.co_present_outlined, 'Docente', 'Crea cursos y lecciones, arma evaluaciones y revisa notas.'),
        rol(Icons.admin_panel_settings_outlined, 'Administrador', 'Gestiona usuarios, roles y reportes de la academia.'),
      ]),
    ]);
  }
}
