import 'package:shared_preferences/shared_preferences.dart';

class UserSession {
  static const _nameKey = 'user_display_name';

  static Future<void> saveName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey, trimmed);
  }

  static Future<void> saveNameFromEmail(String email) async {
    final existing = await getName();
    if (existing != null && existing.isNotEmpty) return;

    final local = email.split('@').first.trim();
    if (local.isEmpty) return;

    final words = local
        .replaceAll(RegExp(r'[._-]+'), ' ')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + (w.length > 1 ? w.substring(1) : ''))
        .join(' ');
    if (words.isNotEmpty) {
      await saveName(words);
    }
  }

  static Future<String?> getName() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_nameKey)?.trim();
    if (name == null || name.isEmpty) return null;
    return name;
  }

  static String firstName(String? fullName) {
    if (fullName == null || fullName.trim().isEmpty) return 'Traveler';
    return fullName.trim().split(RegExp(r'\s+')).first;
  }
}
