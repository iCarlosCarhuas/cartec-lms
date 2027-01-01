import 'package:cartec_aula/ui/comunes/marca_agua.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('la marca de agua pone el nombre y correo encima y no bloquea los toques', (t) async {
    var tocado = false;
    await t.pumpWidget(MaterialApp(
      home: SizedBox(
        width: 600,
        height: 400,
        child: MarcaDeAgua(
          texto: 'Ana Pérez · ana@correo.pe',
          child: ElevatedButton(onPressed: () => tocado = true, child: const Text('Reproducir')),
        ),
      ),
    ));
    expect(find.textContaining('ana@correo.pe'), findsWidgets);
    await t.tap(find.text('Reproducir'));
    expect(tocado, isTrue, reason: 'la marca no recibe toques');
    await t.pump(const Duration(seconds: 21)); // el sello cambia de lugar sin romper nada
  });

  testWidgets('sin texto no dibuja nada encima', (t) async {
    await t.pumpWidget(const MaterialApp(home: MarcaDeAgua(texto: ' ', child: Text('Contenido'))));
    expect(find.descendant(of: find.byType(MarcaDeAgua), matching: find.byType(IgnorePointer)), findsNothing);
  });
}
