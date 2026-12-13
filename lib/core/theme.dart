import 'package:material_ui/material_ui.dart';

/// Colores corporativos (Figura 3 de la memoria).
class AppColors {
  AppColors._();

  static const verdeCampus = Color(0xFF1B7F5A);
  static const azulTinta = Color(0xFF1F3A5F);
  static const ambarAviso = Color(0xFFF2A900);
  static const rojoOcupado = Color(0xFFC8423B);
  static const grisPizarra = Color(0xFF4A5563);
  static const grisPapel = Color(0xFFF4F5F6);
  static const blanco = Color(0xFFFFFFFF);

  /// Variante oscura del ámbar para textos sobre fondo claro (contraste AA).
  static const ambarTexto = Color(0xFF8A6100);

  static Color suave(Color c) => c.withAlpha(30);
}

ThemeData construirTema() {
  final esquema = ColorScheme.fromSeed(
    seedColor: AppColors.verdeCampus,
    primary: AppColors.verdeCampus,
    secondary: AppColors.azulTinta,
    error: AppColors.rojoOcupado,
    surface: AppColors.blanco,
  );
  final redondeado = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

  return ThemeData(
    useMaterial3: true,
    colorScheme: esquema,
    scaffoldBackgroundColor: AppColors.grisPapel,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.azulTinta,
      foregroundColor: AppColors.blanco,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: AppColors.blanco,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFFE3E6EA)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: redondeado,
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        shape: redondeado,
        foregroundColor: AppColors.azulTinta,
        side: const BorderSide(color: AppColors.azulTinta),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.blanco,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
