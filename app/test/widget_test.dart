import 'package:cartec_aula/ui/pantallas/leccion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('TextoLeccion muestra títulos y viñetas como texto plano', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: TextoLeccion('## Caída libre\n\n- g = 9,8 m/s²\n<script>alert(1)</script>')),
    ));
    expect(find.text('Caída libre'), findsOneWidget);
    expect(find.text('•  g = 9,8 m/s²'), findsOneWidget);
    // El HTML no se interpreta: se muestra tal cual, como texto.
    expect(find.text('<script>alert(1)</script>'), findsOneWidget);
  });
}
