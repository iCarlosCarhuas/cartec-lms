import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart';
import '../../dominio/modelos.dart';
import '../../tema/tema_cartec.dart';
import '../comunes/estados.dart';
import '../comunes/piezas.dart';
import 'tarjeta_curso.dart';

/// Portada: propuesta de valor, cifras reales de la base y cursos.
/// Si ya entraste, la portada te saluda y te lleva a continuar.
class PantallaInicio extends StatelessWidget {
  const PantallaInicio({super.key, required this.dep});
  final Dependencias dep;

  @override
  Widget build(BuildContext context) => ListView(children: [
        _Portada(dep: dep),
        Contenido(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Las cifras solo se muestran cuando ya hay cursos: una academia
            // recién abierta no necesita presumir ceros.
            VistaAsincrona<Estadisticas>(
              cargar: dep.repo.estadisticas,
              esqueleto: const Padding(padding: EdgeInsets.all(Espacio.s), child: Esqueleto(alto: 84, radio: 14)),
              construir: (_, s, _) => s.cursosActivos == 0
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: Espacio.xxxl),
                      child: GrillaCifras(hijos: [
                        TarjetaCifra(icono: Icons.menu_book, valor: '${s.cursosActivos}', etiqueta: 'cursos activos'),
                        TarjetaCifra(icono: Icons.groups, valor: '${s.alumnos}', etiqueta: 'alumnos inscritos'),
                        TarjetaCifra(icono: Icons.workspace_premium, valor: '${s.certificados}', etiqueta: 'certificados emitidos'),
                        TarjetaCifra(
                            icono: Icons.trending_up, valor: '${s.tasaAprobacion.toStringAsFixed(0)}%', etiqueta: 'de aprobación'),
                      ]),
                    ),
            ),
            const EncabezadoSeccion(titulo: 'Tres áreas, un mismo método', subtitulo: 'Elige por dónde empezar.'),
            const SizedBox(height: Espacio.l),
            const GrillaTarjetas(anchoMin: 260, hijos: [
              _Area('Ciencia', 'Observa, formula hipótesis y comprueba con experimentos.'),
              _Area('Matemática', 'Del razonamiento a la resolución de problemas, paso a paso.'),
              _Area('Física', 'Movimiento, fuerzas y energía con ejemplos del día a día.'),
            ]),
            const SizedBox(height: Espacio.xxxl),
            EncabezadoSeccion(
              titulo: 'Cursos disponibles',
              accion: TextButton.icon(
                onPressed: () => context.go('/cursos'),
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Ver todos'),
              ),
            ),
            const SizedBox(height: Espacio.l),
            VistaAsincrona<Catalogo>(
              cargar: () => dep.repo.catalogo(),
              esqueleto: const EsqueletoTarjetas(cantidad: 3),
              esVacio: (c) => c.cursos.isEmpty,
              vacio: const EstadoVacio(
                icono: Icons.auto_stories_outlined,
                titulo: 'Pronto habrá cursos aquí',
                mensaje: 'Los docentes están preparando el primer curso.',
              ),
              construir: (_, c, _) =>
                  GrillaTarjetas(hijos: [for (final curso in c.cursos.take(6)) TarjetaCurso(curso: curso)]),
            ),
            const SizedBox(height: Espacio.xxxl),
            const _ComoFunciona(),
            const SizedBox(height: Espacio.xxl),
          ]),
        ),
      ]);
}

class _Portada extends StatelessWidget {
  const _Portada({required this.dep});
  final Dependencias dep;

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final conectado = dep.sesion.conectado;
    final ctx = dep.perfil.contexto;
    final t = Theme.of(context).textTheme;

    final texto = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('CIENCIA · MATEMÁTICA · FÍSICA',
          style: TextStyle(color: ColoresCartec.doradoClaro, letterSpacing: 2.5, fontWeight: FontWeight.w800, fontSize: 13)),
      const SizedBox(height: Espacio.m),
      Semantics(
        header: true,
        child: Text(
          conectado && ctx != null ? '${ctx.saludo}. Sigamos aprendiendo.' : 'Aprende a tu ritmo, con cursos prácticos y certificados.',
          style: (ancho < Pantalla.movil ? t.headlineMedium : t.displaySmall)?.copyWith(color: ColoresCartec.crema),
        ),
      ),
      const SizedBox(height: Espacio.l),
      const Text(
        'Clases cortas, ejercicios evaluados al instante y tu avance siempre a la vista. '
        'Al aprobar, recibes un certificado que cualquiera puede verificar.',
        style: TextStyle(color: ColoresCartec.doradoClaro, fontSize: 17, height: 1.55),
      ),
      const SizedBox(height: Espacio.xl),
      Wrap(spacing: Espacio.m, runSpacing: Espacio.m, children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: ColoresCartec.dorado, foregroundColor: ColoresCartec.azulMarino),
          onPressed: () => context.go(conectado ? '/mi-aprendizaje' : '/cursos'),
          icon: Icon(conectado ? Icons.play_arrow_rounded : Icons.search),
          label: Text(conectado ? 'Continuar donde me quedé' : 'Explorar cursos'),
        ),
        if (!conectado)
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: ColoresCartec.crema, side: const BorderSide(color: ColoresCartec.doradoClaro)),
            onPressed: () => context.go('/registro'),
            child: const Text('Activar mi cuenta'),
          ),
        if (dep.perfil.puedeEnsenar)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: ColoresCartec.crema, side: const BorderSide(color: ColoresCartec.doradoClaro)),
            onPressed: () => context.go('/ensenar'),
            icon: const Icon(Icons.edit_note),
            label: const Text('Ir a mis cursos'),
          ),
      ]),
    ]);

    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Image.asset('assets/logo_completo.jpg', semanticLabel: 'Logo de Academia CARTEC', fit: BoxFit.cover),
    );

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [ColoresCartec.azulMarino, ColoresCartec.azulProfundo],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Contenido(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Espacio.xxl),
          child: ancho >= Pantalla.tableta
              ? Row(children: [
                  Expanded(flex: 3, child: texto),
                  const SizedBox(width: Espacio.xxxl),
                  Expanded(flex: 2, child: ConstrainedBox(constraints: const BoxConstraints(maxHeight: 340), child: logo)),
                ])
              : texto,
        ),
      ),
    );
  }
}

class _Area extends StatelessWidget {
  const _Area(this.nombre, this.texto);
  final String nombre, texto;
  @override
  Widget build(BuildContext context) {
    final (icono, color) = iconoArea(nombre);
    return Card(
      child: InkWell(
        onTap: () => context.go('/cursos?area=${Uri.encodeComponent(nombre)}'),
        child: Padding(
          padding: const EdgeInsets.all(Espacio.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(radius: 26, backgroundColor: color, child: Icon(icono, color: ColoresCartec.crema)),
            const SizedBox(height: Espacio.l),
            Text(nombre, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: Espacio.s),
            Text(texto, style: const TextStyle(color: ColoresCartec.gris)),
          ]),
        ),
      ),
    );
  }
}

class _ComoFunciona extends StatelessWidget {
  const _ComoFunciona();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(Espacio.xxl),
        decoration: BoxDecoration(color: ColoresCartec.blanco, borderRadius: BorderRadius.circular(20), border: Border.all(color: ColoresCartec.doradoClaro)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const EncabezadoSeccion(titulo: 'Así funciona'),
          const SizedBox(height: Espacio.xl),
          LayoutBuilder(builder: (context, c) {
            const pasos = [
              (Icons.how_to_reg_outlined, '1. Inscríbete', 'Elige un curso y únete con un clic.'),
              (Icons.play_lesson_outlined, '2. Avanza', 'Lecciones cortas; marca cada una al terminar.'),
              (Icons.quiz_outlined, '3. Evalúate', 'Resultados al instante y nuevos intentos.'),
              (Icons.workspace_premium_outlined, '4. Certifícate', 'Un código único que cualquiera puede verificar.'),
            ];
            final columnas = c.maxWidth >= 860 ? 4 : (c.maxWidth >= 480 ? 2 : 1);
            final ancho = (c.maxWidth - Espacio.xl * (columnas - 1)) / columnas;
            return Wrap(spacing: Espacio.xl, runSpacing: Espacio.xl, children: [
              for (final (i, titulo, texto) in pasos)
                SizedBox(
                  width: ancho,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(i, color: ColoresCartec.doradoTexto, size: 30),
                    const SizedBox(width: Espacio.m),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(titulo, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        const SizedBox(height: Espacio.xs),
                        Text(texto, style: const TextStyle(color: ColoresCartec.gris)),
                      ]),
                    ),
                  ]),
                ),
            ]);
          }),
        ]),
      );
}
