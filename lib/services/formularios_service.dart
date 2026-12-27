import 'package:flutter/material.dart';
import '../config/nexus_theme.dart';

/// Validadores e Construtores Reutilizáveis de Formulários em Dark Mode Neon Ciano (#00FFCC)
class NexusFormulariosService {
  NexusFormulariosService._();

  static String? requiredField(String? value, {String label = 'Campo'}) {
    if (value == null || value.trim().isEmpty) {
      return '$label é obrigatório.';
    }
    return null;
  }

  static bool isValidCpf(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 11 || RegExp(r'^(\d)\1{10}$').hasMatch(digits)) {
      return false;
    }
    for (int t = 9; t < 11; t++) {
      int sum = 0;
      for (int c = 0; c < t; c++) {
        sum += int.parse(digits[c]) * ((t + 1) - c);
      }
      final d = ((10 * sum) % 11) % 10;
      if (int.parse(digits[t]) != d) return false;
    }
    return true;
  }

  static bool isValidCnpj(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 14 || RegExp(r'^(\d)\1{13}$').hasMatch(digits)) {
      return false;
    }
    const w1 = [5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    const w2 = [6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2];
    int sum1 = 0;
    for (int i = 0; i < 12; i++) {
      sum1 += int.parse(digits[i]) * w1[i];
    }
    final d1 = sum1 % 11 < 2 ? 0 : 11 - (sum1 % 11);
    if (int.parse(digits[12]) != d1) return false;
    int sum2 = 0;
    for (int i = 0; i < 13; i++) {
      sum2 += int.parse(digits[i]) * w2[i];
    }
    final d2 = sum2 % 11 < 2 ? 0 : 11 - (sum2 % 11);
    return int.parse(digits[13]) == d2;
  }

  static String? cpfOrCnpjValidator(String? raw) {
    final digits = (raw ?? '').replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return 'Informe um CPF ou CNPJ.';
    if (digits.length == 11) {
      return isValidCpf(digits) ? null : 'CPF inválido.';
    }
    if (digits.length == 14) {
      return isValidCnpj(digits) ? null : 'CNPJ inválido.';
    }
    return 'Informe 11 dígitos (CPF) ou 14 dígitos (CNPJ).';
  }

  static Widget buildNeonTextField({
    required TextEditingController controller,
    required String label,
    String? hint,
    IconData? icon,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
    int maxLines = 1,
    bool obscureText = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        validator: validator,
        maxLines: obscureText ? 1 : maxLines,
        obscureText: obscureText,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          labelStyle:
              const TextStyle(color: NexusTheme.neonCyan, fontSize: 12),
          hintStyle:
              const TextStyle(color: NexusTheme.slate500, fontSize: 12),
          prefixIcon:
              icon != null ? Icon(icon, color: NexusTheme.neonCyan, size: 18) : null,
          filled: true,
          fillColor: NexusTheme.slate950,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: NexusTheme.slate700),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide:
                const BorderSide(color: NexusTheme.neonCyan, width: 1.5),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: NexusTheme.neonRose),
          ),
        ),
      ),
    );
  }
}
