
import 'dart:io' show File, Platform;
import 'package:flutter/foundation.dart';

class AppConfig {
  // Optional backend URL override.
  // Example:
  // flutter run --dart-define=BACKEND_URL=http://192.168.1.34:3000
  static const String _definedBackendUrl = String.fromEnvironment(
    'BACKEND_URL',
  );

  // Optional emulator override.
  // --dart-define=USE_EMULATOR=true
  // --dart-define=USE_EMULATOR=false
  static const String _definedEmulator = String.fromEnvironment(
    'USE_EMULATOR',
  );

  // Replace this with your computer's actual Wi-Fi IPv4 address.
  // Find it using: ipconfig
  static const String _physicalDeviceHost = '192.168.1.34';

  // Detect Android emulator.
  static bool get isAndroidEmulator {
    if (kIsWeb) return false;

    try {
      if (!Platform.isAndroid) return false;
    } catch (_) {
      return false;
    }

    if (_definedEmulator.toLowerCase() == 'true') return true;
    if (_definedEmulator.toLowerCase() == 'false') return false;

    try {
      if (File('/dev/qemu_pipe').existsSync() ||
          File('/dev/socket/qemud').existsSync() ||
          File('/system/bin/qemu-props').existsSync()) {
        return true;
      }
    } catch (_) {}

    return false;
  }

  // Centralized backend host URL.
  static String get backendUrl {
    // 1. Explicit URL override.
    if (_definedBackendUrl.isNotEmpty) {
      final trimmed = _definedBackendUrl.trim();

      return trimmed.endsWith('/')
          ? trimmed.substring(0, trimmed.length - 1)
          : trimmed;
    }

    // 2. Android emulator.
    if (!kIsWeb && Platform.isAndroid && isAndroidEmulator) {
      return 'http://10.0.2.2:3000';
    }

    // 3. Physical Android device.
    if (!kIsWeb && Platform.isAndroid) {
      return 'http://$_physicalDeviceHost:3000';
    }

    // 4. Desktop or web.
    return 'http://127.0.0.1:3000';
  }

  // Base API URL.
  static String get apiBaseUrl => '$backendUrl/api';

  // Backend health-check endpoint.
  static String get healthUrl => '$backendUrl/api/health';

  // Itinerary generation endpoint.
  static String get itineraryGenerateUrl =>
      '$apiBaseUrl/itinerary/generate';

  // Routing optimization endpoint.
  static String get routingOptimizeUrl =>
      '$apiBaseUrl/routing/optimize';
}
