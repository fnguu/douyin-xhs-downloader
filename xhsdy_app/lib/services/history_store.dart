import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/media_item.dart';

class HistoryStore {
  static const _key = 'parse_history_v1';
  static const _max = 200;

  static Future<List<MediaItem>> load() async {
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<MediaItem>> add(MediaItem item) async {
    final all = await load();
    all.removeWhere((e) => e.id == item.id && e.platform == item.platform);
    all.insert(0, item);
    if (all.length > _max) all.removeRange(_max, all.length);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, jsonEncode(all.map((e) => e.toJson()).toList()));
    return all;
  }

  static Future<void> clear() async {
    final sp = await SharedPreferences.getInstance();
    await sp.remove(_key);
  }

  static Future<void> remove(MediaItem item) async {
    final all = await load();
    all.removeWhere((e) => e.id == item.id && e.platform == item.platform);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(_key, jsonEncode(all.map((e) => e.toJson()).toList()));
  }
}
