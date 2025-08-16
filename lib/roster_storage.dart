import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:flutter/foundation.dart';

class RosterStorage {
  static const teamKey = 'roster_templates_team';
  static const opponentKey = 'roster_templates_opponent';

  static Future<void> saveTemplate({
    required String libraryKey,
    required String templateName,
    required List<Map<String, dynamic>> roster,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'roster_template_${libraryKey}_$templateName';
    await prefs.setString(key, jsonEncode(roster));
    
    // Update the list of template names
    final names = await listTemplateNames(libraryKey);
    if (!names.contains(templateName)) {
      names.add(templateName);
      await prefs.setStringList('${libraryKey}_templates', names);
    }
  }

  static Future<List<String>> listTemplateNames(String libraryKey) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('${libraryKey}_templates') ?? [];
  }

  static Future<List<Map<String, dynamic>>?> loadTemplate({
    required String libraryKey,
    required String templateName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'roster_template_${libraryKey}_$templateName';
    final json = prefs.getString(key);
    if (json == null) return null;
    
    try {
      final list = jsonDecode(json) as List;
      return list.cast<Map<String, dynamic>>();
    } catch (e) {
      debugPrint('Error loading template: $e');
      return null;
    }
  }
}
