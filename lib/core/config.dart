/// Configuración estática de la aplicación.
class AppConfig {
  AppConfig._();

  static const String nombreApp = 'PuestoUCO';

  /// true: base de datos real en Supabase. false: backend simulado en memoria
  /// (útil sin conexión o para los tests).
  static const bool usarSupabase = bool.fromEnvironment('SUPABASE', defaultValue: true);

  /// Proyecto PuestoUCO (Frankfurt). La clave publicable no es secreta: va en
  /// la app y la seguridad la ponen las políticas RLS y las funciones RPC.
  static const String supabaseUrl = 'https://kjygieusijqflbfmzjai.supabase.co';
  static const String supabaseClave = 'sb_publishable_TVcnSjNzaRfNkE4wE3OylQ_poIYlIkF';

  /// Dominio de los correos institucionales admitidos (RF-01).
  static const String dominioInstitucional = 'uco.es';

  /// GitHub Pages del repositorio del grupo (carpeta docs/): página pública de
  /// las etiquetas y de las invitaciones (apartado 1.4.3).
  static const String hostEtiquetas = 'trujmedj.github.io';

  /// Las páginas de un repositorio cuelgan de `/<nombre del repositorio>`.
  static const String prefijoPages = '/PuestoUCO';

  /// Ruta que se graba en las etiquetas: `https://<host>/r/?t=<token>`
  static const String rutaEtiquetas = '$prefijoPages/r/';

  static String urlEtiqueta(String token) =>
      'https://$hostEtiquetas$rutaEtiquetas?t=$token';

  static String urlInvitacion(String reservaId) =>
      'https://$hostEtiquetas$prefijoPages/inv/?r=$reservaId';

  /// Página de retorno para verificación de correo y recuperación de contraseña
  /// (configurar también en Supabase Auth → URL Configuration → Redirect URLs).
  static String get urlAuth => 'https://$hostEtiquetas$prefijoPages/auth/';

  static bool esCorreoInstitucional(String correo) {
    final c = correo.trim().toLowerCase();
    return c.endsWith('@$dominioInstitucional') && c.indexOf('@') > 0;
  }
}
