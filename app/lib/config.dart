/// Configuración que llega al COMPILAR, con --dart-define:
///   flutter build web --dart-define=API_URL=https://xxxx.lambda-url.us-east-2.on.aws
///                     --dart-define=INSTITUCION=cartec
/// No hay secretos aquí: la app solo conoce la URL pública de la API.
class Config {
  static const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://127.0.0.1:8080');
  static const institucion = String.fromEnvironment('INSTITUCION', defaultValue: 'cartec');

  /// Versión de esta compilación (el commit). El despliegue escribe la
  /// misma en /version-app.txt; si el sitio tiene otra, la app se recarga.
  static const version = String.fromEnvironment('VERSION_APP');
}
