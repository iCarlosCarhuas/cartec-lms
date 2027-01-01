import 'package:cartec_aula/dominio/video.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('enlaces comunes de YouTube y Vimeo se vuelven proveedor + id', () {
    for (final e in [
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=30s',
      'https://youtu.be/dQw4w9WgXcQ?si=xyz',
      'youtube.com/shorts/dQw4w9WgXcQ',
      'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ',
    ]) {
      final v = VideoExterno.desdeEnlace(e);
      expect('${v?.proveedor}:${v?.id}', 'youtube:dQw4w9WgXcQ', reason: e);
    }
    expect(VideoExterno.desdeEnlace('https://vimeo.com/76979871')?.id, '76979871');
  });

  test('código iframe, otros sitios e ids raros se rechazan', () {
    for (final e in [
      '<iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ"></iframe>',
      'https://youtube.com.evil.example/watch?v=dQw4w9WgXcQ',
      'javascript:alert(1)',
      'https://vimeo.com/abc',
    ]) {
      expect(VideoExterno.desdeEnlace(e), isNull, reason: e);
    }
    expect(VideoExterno.fromJson({'proveedor': 'youtube', 'id': '"><script>'}), isNull);
  });

  test('el reproductor usa dominios fijos', () {
    final yt = VideoExterno.desdePartes('youtube', 'dQw4w9WgXcQ')!;
    expect(yt.urlReproductor.toString(), 'https://www.youtube-nocookie.com/embed/dQw4w9WgXcQ?rel=0');
    final vm = VideoExterno.desdePartes('vimeo', '76979871')!;
    expect(vm.urlReproductor.toString(), 'https://player.vimeo.com/video/76979871?dnt=1');
  });
}
