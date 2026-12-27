import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paleta Neon Luxuoso & High Contrast — Nexus Gestão Tributária Automática
class NexusTheme {
  NexusTheme._();

  static const Color bgDark = Color(0xFF080A0F);
  static const Color bgCard = Color(0xFF0F141C);
  static const Color bgCardElevated = Color(0xFF141B26);
  static const Color slate950 = Color(0xFF05080D);
  static const Color slate900 = Color(0xFF0D131D);
  static const Color slate800 = Color(0xFF1B2433);
  static const Color slate700 = Color(0xFF2B384E);
  static const Color slate500 = Color(0xFF6B7D96);
  static const Color slate400 = Color(0xFF8E9FB7);
  static const Color slate300 = Color(0xFFBAC7D9);

  static const Color neonCyan = Color(0xFF00FFCC);
  static const Color neonEmerald = Color(0xFF00FF88);
  static const Color amber400 = Color(0xFFFFB020);
  static const Color neonRose = Color(0xFFFF3868);
  static const Color neonViolet = Color(0xFF8B5CF6);

  static Color alpha(Color color, double opacity) {
    final a = (opacity.clamp(0.0, 1.0) * 255).round();
    return color.withAlpha(a);
  }

  static TextStyle monoStyle({
    double fontSize = 12,
    Color color = neonCyan,
    FontWeight fontWeight = FontWeight.w600,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
    );
  }

  static BoxDecoration neonCardDecoration({
    bool active = false,
    Color accent = neonCyan,
    double radius = 16,
  }) {
    return BoxDecoration(
      color: bgCard,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: active ? alpha(accent, 0.72) : slate800,
        width: active ? 1.4 : 1.0,
      ),
      boxShadow: [
        if (active)
          BoxShadow(
            color: alpha(accent, 0.14),
            blurRadius: 20,
            spreadRadius: 1,
          ),
        BoxShadow(
          color: alpha(Colors.black, 0.45),
          blurRadius: 16,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  static BoxDecoration neonButtonDecoration({
    Color primary = neonCyan,
    double radius = 12,
  }) {
    return BoxDecoration(
      gradient: LinearGradient(
        colors: [primary, alpha(primary, 0.82)],
      ),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: alpha(primary, 0.30),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  static ThemeData darkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bgDark,
      primaryColor: neonCyan,
      colorScheme: const ColorScheme.dark(
        primary: neonCyan,
        secondary: neonEmerald,
        surface: bgCard,
        error: neonRose,
        onPrimary: Color(0xFF05080F),
        onSecondary: Color(0xFF05080F),
        onSurface: Colors.white,
      ),
      textTheme: GoogleFonts.interTextTheme(base.textTheme).apply(
        bodyColor: Colors.white,
        displayColor: Colors.white,
      ),
      cardColor: bgCard,
      dividerColor: slate800,
      appBarTheme: const AppBarTheme(
        backgroundColor: bgDark,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: neonCyan,
          foregroundColor: const Color(0xFF05080F),
          textStyle: const TextStyle(fontWeight: FontWeight.w900),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: slate950,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: slate700),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: slate700),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: neonCyan, width: 1.4),
        ),
      ),
    );
  }
}

class NexusPillBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const NexusPillBadge({
    super.key,
    required this.text,
    this.color = NexusTheme.neonCyan,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: NexusTheme.alpha(color, 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: NexusTheme.alpha(color, 0.48)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
