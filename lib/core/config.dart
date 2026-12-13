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
  // Si alguna versión de supabase_flutter no aceptara la clave publicable, se
  // puede usar la clave anon (Project Settings → API Keys → Legacy).

  /// Dominio de los correos institucionales admitidos (RF-01).
  static const String dominioInstitucional = 'uco.es';

  /// Host de GitHub Pages donde viven la página pública y los App Links
  /// (apartado 1.4.3). Cambiar por el usuario u organización real del grupo.
  static const String hostEtiquetas = 'puestouco.github.io';

  /// Ruta que se graba en las etiquetas: https://<host>/r/?t=<token>
  static const String rutaEtiquetas = '/r/';

  static String urlEtiqueta(String token) =>
      'https://$hostEtiquetas$rutaEtiquetas?t=$token';

  static String urlInvitacion(String reservaId) =>
      'https://$hostEtiquetas/inv/?r=$reservaId';

  static bool esCorreoInstitucional(String correo) {
    final c = correo.trim().toLowerCase();
    return c.endsWith('@$dominioInstitucional') && c.indexOf('@') > 0;
  }
}
