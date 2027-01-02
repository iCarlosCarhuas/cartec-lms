import 'package:flutter/material.dart';

import '../../tema/tema_cartec.dart';

/// Contenedor centrado con ancho máximo legible (~70 caracteres por
/// línea en textos largos). En celular deja márgenes más chicos.
class Contenido extends StatelessWidget {
  const Contenido({super.key, required this.child, this.anchoMax = 1160});
  final Widget child;
  final double anchoMax;
  @override
  Widget build(BuildContext context) {
    final margen = Pantalla.esMovil(context) ? Espacio.l : Espacio.xxl;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: anchoMax),
        child: Padding(padding: EdgeInsets.symmetric(horizontal: margen, vertical: Espacio.xl), child: child),
      ),
    );
  }
}

/// Título de sección con subtítulo y una acción opcional a la derecha.
class EncabezadoSeccion extends StatelessWidget {
  const EncabezadoSeccion({super.key, required this.titulo, this.subtitulo, this.accion, this.nivel = 2});
  final String titulo;
  final String? subtitulo;
  final Widget? accion;
  final int nivel;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final estilo = nivel == 1 ? t.headlineMedium : t.titleLarge;
    final texto = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text(titulo, style: estilo)),
      if (subtitulo != null) ...[
        const SizedBox(height: Espacio.xs),
        Text(subtitulo!, style: t.bodyMedium?.copyWith(color: ColoresCartec.gris)),
      ],
    ]);
    if (accion == null) return texto;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Espacio.l,
      runSpacing: Espacio.m,
      children: [texto, accion!],
    );
  }
}

/// Píldora de color para estados (publicado, borrador, aprobado...).
enum TonoInsignia { neutro, exito, aviso, error, marca }

class Insignia extends StatelessWidget {
  const Insignia(this.texto, {super.key, this.tono = TonoInsignia.neutro, this.icono});
  final String texto;
  final TonoInsignia tono;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    final (fondo, frente) = switch (tono) {
      TonoInsignia.exito => (ColoresCartec.exitoFondo, ColoresCartec.exito),
      TonoInsignia.aviso => (ColoresCartec.avisoFondo, ColoresCartec.aviso),
      TonoInsignia.error => (ColoresCartec.errorFondo, ColoresCartec.error),
      TonoInsignia.marca => (ColoresCartec.azulMarino, ColoresCartec.crema),
      TonoInsignia.neutro => (ColoresCartec.doradoClaro, ColoresCartec.azulMarino),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icono != null) ...[Icon(icono, size: 14, color: frente), const SizedBox(width: 4)],
        Flexible(
          child: Text(texto,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: frente, letterSpacing: 0.3)),
        ),
      ]),
    );
  }
}

Insignia insigniaEstadoCurso(String estado) => switch (estado) {
      'publicado' => const Insignia('Publicado', tono: TonoInsignia.exito, icono: Icons.public),
      'archivado' => const Insignia('Archivado', tono: TonoInsignia.neutro, icono: Icons.inventory_2_outlined),
      _ => const Insignia('Borrador', tono: TonoInsignia.aviso, icono: Icons.edit_note),
    };

/// Barra de avance con su porcentaje, legible por lectores de pantalla.
class BarraAvance extends StatelessWidget {
  const BarraAvance({super.key, required this.porcentaje, this.alto = 10, this.mostrarTexto = true});
  final double porcentaje;
  final double alto;
  final bool mostrarTexto;
  @override
  Widget build(BuildContext context) {
    final p = porcentaje.clamp(0, 100);
    return Semantics(
      label: 'Avance',
      value: '${p.toStringAsFixed(0)} por ciento',
      child: ExcludeSemantics(
        child: Row(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(alto),
              child: LinearProgressIndicator(
                value: p / 100,
                minHeight: alto,
                color: p >= 100 ? ColoresCartec.exito : ColoresCartec.dorado,
              ),
            ),
          ),
          if (mostrarTexto) ...[
            const SizedBox(width: Espacio.m),
            SizedBox(
              width: 44,
              child: Text('${p.toStringAsFixed(0)}%',
                  textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ]),
      ),
    );
  }
}

/// Cifra grande con su etiqueta (para paneles).
class TarjetaCifra extends StatelessWidget {
  const TarjetaCifra({super.key, required this.icono, required this.valor, required this.etiqueta, this.oscura = false});
  final IconData icono;
  final String valor, etiqueta;
  final bool oscura;
  @override
  Widget build(BuildContext context) {
    final frente = oscura ? ColoresCartec.crema : ColoresCartec.azulMarino;
    return Semantics(
      label: '$etiqueta: $valor',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(Espacio.l),
          decoration: BoxDecoration(
            color: oscura ? ColoresCartec.azulMarino : ColoresCartec.blanco,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: oscura ? ColoresCartec.azulSuave : ColoresCartec.doradoClaro),
          ),
          child: Row(children: [
            Container(
              padding: const EdgeInsets.all(Espacio.s),
              decoration: BoxDecoration(
                color: oscura ? ColoresCartec.azulSuave : ColoresCartec.crema,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icono, color: oscura ? ColoresCartec.doradoClaro : ColoresCartec.doradoTexto),
            ),
            const SizedBox(width: Espacio.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(valor, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: frente)),
                Text(etiqueta,
                    style: TextStyle(color: oscura ? ColoresCartec.doradoClaro : ColoresCartec.gris, fontSize: 13)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Fila de cifras que se reacomoda sola: 4 columnas en escritorio,
/// 2 en tableta, 1 en celular.
class GrillaCifras extends StatelessWidget {
  const GrillaCifras({super.key, required this.hijos});
  final List<Widget> hijos;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        // En el celular, dos por fila: cuatro cifras una bajo otra ocupan toda la pantalla.
        final columnas = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 300 ? 2 : 1);
        final ancho = (c.maxWidth - Espacio.l * (columnas - 1)) / columnas;
        return Wrap(spacing: Espacio.l, runSpacing: Espacio.l, children: [
          for (final h in hijos) SizedBox(width: ancho, child: h),
        ]);
      });
}

/// Grilla responsiva de tarjetas con un ancho mínimo por tarjeta.
class GrillaTarjetas extends StatelessWidget {
  const GrillaTarjetas({super.key, required this.hijos, this.anchoMin = 300});
  final List<Widget> hijos;
  final double anchoMin;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final columnas = (c.maxWidth / anchoMin).floor().clamp(1, 4);
        final ancho = (c.maxWidth - Espacio.l * (columnas - 1)) / columnas;
        return Wrap(spacing: Espacio.l, runSpacing: Espacio.l, children: [
          for (final h in hijos) SizedBox(width: ancho, child: h),
        ]);
      });
}

class EtiquetaCategoria extends StatelessWidget {
  const EtiquetaCategoria(this.texto, {super.key});
  final String texto;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: ColoresCartec.crema, borderRadius: BorderRadius.circular(20)),
        child: Text(texto.toUpperCase(),
            style: const TextStyle(
                fontSize: 11, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: ColoresCartec.doradoTexto)),
      );
}

/// Ícono y color por área: así el alumno reconoce la materia de un vistazo.
(IconData, Color) iconoArea(String? categoria) => switch ((categoria ?? '').toLowerCase()) {
      'física' || 'fisica' => (Icons.rocket_launch_outlined, const Color(0xFF2A4365)),
      'matemática' || 'matematica' => (Icons.calculate_outlined, const Color(0xFF7A6230)),
      'ciencia' => (Icons.science_outlined, const Color(0xFF2E7D5B)),
      _ => (Icons.auto_stories_outlined, ColoresCartec.azulMarino),
    };

/// Logo cuadrado de la marca.
class LogoCartec extends StatelessWidget {
  const LogoCartec({super.key, this.alto = 40});
  final double alto;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(alto / 5),
        child: Image.asset('assets/logo_icono.jpg', height: alto, width: alto, semanticLabel: 'Academia CARTEC'),
      );
}

/// Texto que se lee bien en un fondo azul.
class TextoSobreAzul extends StatelessWidget {
  const TextoSobreAzul(this.texto, {super.key, this.estilo});
  final String texto;
  final TextStyle? estilo;
  @override
  Widget build(BuildContext context) =>
      Text(texto, style: (estilo ?? const TextStyle()).copyWith(color: ColoresCartec.crema));
}
