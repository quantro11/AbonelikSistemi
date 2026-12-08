import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Parmak izi / Yüz tanıma ile kilit açma yardımcısı (`local_auth`).
class BiometricAuthService {
  BiometricAuthService._();

  static const String _prefBiometricEnabled = 'biometric_lock_enabled';
  static final LocalAuthentication _auth = LocalAuthentication();

  @visibleForTesting
  static Future<bool> Function()? overrideIsSupported;

  @visibleForTesting
  static Future<bool> Function(String reason)? overrideAuthenticate;

  static Future<bool> isSupported() async {
    if (overrideIsSupported != null) {
      return overrideIsSupported!();
    }
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      if (!supported && !canCheck) return false;
      final enrolled = await _auth.getAvailableBiometrics();
      return enrolled.isNotEmpty || supported;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefBiometricEnabled) ?? false;
  }

  static Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefBiometricEnabled, enabled);
  }

  static Future<bool> isEnabledAndAvailable() async {
    if (!(await isEnabled())) return false;
    return isSupported();
  }

  static Future<bool> authenticate({
    String reason = 'Abonelik Yöneticisi kilidini açmak için doğrulayın',
  }) async {
    if (overrideAuthenticate != null) {
      return overrideAuthenticate!(reason);
    }
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
