import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/nexus_contracts.dart';
import '../config/nexus_theme.dart';
import 'backends_service.dart';

class NexusCountryProfile {
  final String countryCode;
  final String countryName;
  final String flagEmoji;
  final String languageCode;
  final String currencyCode;
  final String currencySymbol;
  final String phoneDialCode;
  final String taxIdLabel;
  final String complianceStandard;
  final String eSignatureStandard;

  const NexusCountryProfile({
    required this.countryCode,
    required this.countryName,
    required this.flagEmoji,
    required this.languageCode,
    required this.currencyCode,
    required this.currencySymbol,
    required this.phoneDialCode,
    required this.taxIdLabel,
    required this.complianceStandard,
    required this.eSignatureStandard,
  });
}

/// Serviço Completo de Internacionalização (i18n), Regra de Isenção Brasil,
/// Câmbio Real-Time, Geolocalização por IP gratuita e Tradução Remota via PHP.
class NexusI18nService extends ChangeNotifier {
  NexusI18nService._();
  static final NexusI18nService instance = NexusI18nService._();

  static const String _prefCountryKey = 'nexus_i18n_country_v1';
  static const String _prefLangKey = 'nexus_i18n_lang_v1';

  static const List<NexusCountryProfile> supportedCountries = [
    NexusCountryProfile(
      countryCode: 'BR',
      countryName: 'Brasil',
      flagEmoji: '🇧🇷',
      languageCode: 'pt-BR',
      currencyCode: 'BRL',
      currencySymbol: 'R\$',
      phoneDialCode: '+55',
      taxIdLabel: 'CPF / CNPJ',
      complianceStandard: 'LGPD',
      eSignatureStandard: 'ICP_BRASIL',
    ),
    NexusCountryProfile(
      countryCode: 'US',
      countryName: 'Estados Unidos',
      flagEmoji: '🇺🇸',
      languageCode: 'en-US',
      currencyCode: 'USD',
      currencySymbol: '\$',
      phoneDialCode: '+1',
      taxIdLabel: 'EIN / SSN',
      complianceStandard: 'CCPA',
      eSignatureStandard: 'ESIGN_UETA',
    ),
    NexusCountryProfile(
      countryCode: 'PT',
      countryName: 'Portugal',
      flagEmoji: '🇵🇹',
      languageCode: 'pt-PT',
      currencyCode: 'EUR',
      currencySymbol: '€',
      phoneDialCode: '+351',
      taxIdLabel: 'NIF / NIPC',
      complianceStandard: 'GDPR',
      eSignatureStandard: 'EIDAS',
    ),
    NexusCountryProfile(
      countryCode: 'ES',
      countryName: 'Espanha',
      flagEmoji: '🇪🇸',
      languageCode: 'es-ES',
      currencyCode: 'EUR',
      currencySymbol: '€',
      phoneDialCode: '+34',
      taxIdLabel: 'NIF / CIF',
      complianceStandard: 'GDPR',
      eSignatureStandard: 'EIDAS',
    ),
    NexusCountryProfile(
      countryCode: 'AR',
      countryName: 'Argentina',
      flagEmoji: '🇦🇷',
      languageCode: 'es-AR',
      currencyCode: 'ARS',
      currencySymbol: '\$',
      phoneDialCode: '+54',
      taxIdLabel: 'CUIT / CUIL',
      complianceStandard: 'LPDP',
      eSignatureStandard: 'FIRMA_DIGITAL_AR',
    ),
    NexusCountryProfile(
      countryCode: 'GB',
      countryName: 'Reino Unido',
      flagEmoji: '🇬🇧',
      languageCode: 'en-GB',
      currencyCode: 'GBP',
      currencySymbol: '£',
      phoneDialCode: '+44',
      taxIdLabel: 'UTR / VAT',
      complianceStandard: 'UK_GDPR',
      eSignatureStandard: 'EIDAS_UK',
    ),
  ];

  NexusCountryProfile _activeCountry = supportedCountries.first;
  double _brlRateToTarget = 1.0;
  bool _initialized = false;

  NexusCountryProfile get activeCountry => _activeCountry;
  double get brlRateToTarget => _brlRateToTarget;
  bool get isBrazil => _activeCountry.countryCode == 'BR';

  Future<void> init({bool autoDetectIp = false}) async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedCode = prefs.getString(_prefCountryKey);
      if (savedCode != null && savedCode.isNotEmpty) {
        await selectCountry(savedCode, persist: false, fetchFx: false);
      } else if (autoDetectIp) {
        await detectCountryFromIp();
      }
      if (!isBrazil) {
        await refreshLiveExchangeRate();
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> selectCountry(
    String countryCode, {
    bool persist = true,
    bool fetchFx = true,
  }) async {
    final found = supportedCountries.firstWhere(
      (c) => c.countryCode == countryCode.toUpperCase(),
      orElse: () => supportedCountries.first,
    );
    _activeCountry = found;
    if (found.countryCode == 'BR') {
      // Regra estrita de isenção Brasil: mantém pt-BR e BRL 1:1
      _brlRateToTarget = 1.0;
    } else if (fetchFx) {
      await refreshLiveExchangeRate();
    }

    if (persist) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefCountryKey, _activeCountry.countryCode);
      await prefs.setString(_prefLangKey, _activeCountry.languageCode);
    }
    notifyListeners();
  }

  Future<void> detectCountryFromIp() async {
    try {
      final resp = await http
          .get(Uri.parse('https://ipwho.is/'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final json = jsonDecode(resp.body);
        if (json is Map && json['country_code'] != null) {
          final code = json['country_code'].toString().toUpperCase();
          await selectCountry(code, persist: true, fetchFx: true);
        }
      }
    } catch (_) {}
  }

  Future<void> refreshLiveExchangeRate() async {
    if (isBrazil) {
      _brlRateToTarget = 1.0;
      return;
    }
    try {
      final resp = await http
          .get(Uri.parse('https://open.er-api.com/v6/latest/BRL'))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        final rate = data['rates']?[_activeCountry.currencyCode];
        if (rate is num && rate > 0) {
          _brlRateToTarget = rate.toDouble();
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  String formatMoneyFromBrl(double brlAmount) {
    final converted = brlAmount * _brlRateToTarget;
    final fmt = NumberFormat.currency(
      locale: _activeCountry.languageCode.replaceAll('-', '_'),
      symbol: '${_activeCountry.currencySymbol} ',
      decimalDigits: 2,
    );
    return fmt.format(converted);
  }

  Future<String> translateTextRemotely(String text) async {
    if (isBrazil || text.trim().isEmpty) return text;
    final res = await NexusBackendsService.instance.executar(
      targetMethod: NexusBackendMethods.traduzirTexto,
      arguments: {
        'texto': text,
        'target': _activeCountry.languageCode.split('-').first,
      },
    );
    final translated = (res['texto_traduzido'] ?? '').toString();
    return translated.isNotEmpty ? translated : text;
  }

  Widget buildCountryFlagDropdown() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: NexusTheme.slate950,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NexusTheme.slate700),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _activeCountry.countryCode,
          dropdownColor: NexusTheme.bgCard,
          iconEnabledColor: NexusTheme.neonCyan,
          items: supportedCountries
              .map(
                (c) => DropdownMenuItem(
                  value: c.countryCode,
                  child: Text(
                    '${c.flagEmoji} ${c.countryCode} · ${c.currencyCode}',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) selectCountry(val);
          },
        ),
      ),
    );
  }
}
