/// Riwayat hasil UI Replication (disimpan lokal via shared_preferences).
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class UiReplHistoryItem {
  UiReplHistoryItem({
    required this.name,
    required this.html,
    required this.createdAt,
  });

  final String name;
  final String html;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'name': name,
        'html': html,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  static UiReplHistoryItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = (raw['name'] ?? '').toString();
    final html = (raw['html'] ?? '').toString();
    if (html.isEmpty) return null;
    final ms = raw['createdAt'];
    final dt = ms is int
        ? DateTime.fromMillisecondsSinceEpoch(ms)
        : DateTime.tryParse('${ms ?? ''}') ?? DateTime.now();
    return UiReplHistoryItem(name: name, html: html, createdAt: dt);
  }
}

class UiReplStore {
  UiReplStore._();
  static const _key = 'ui_repl_history_v1';
  static const _max = 30;

  static Future<List<UiReplHistoryItem>> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_key);
      if (raw == null || raw.isEmpty) return const [];
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list
          .map(UiReplHistoryItem.fromJson)
          .whereType<UiReplHistoryItem>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(List<UiReplHistoryItem> items) async {
    try {
      final sp = await SharedPreferences.getInstance();
      final clipped = items.take(_max).toList();
      await sp.setString(
        _key,
        jsonEncode(clipped.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  static Future<List<UiReplHistoryItem>> add(UiReplHistoryItem item) async {
    final cur = await load();
    cur.removeWhere(
      (e) => e.name == item.name && e.html == item.html,
    );
    cur.insert(0, item);
    await save(cur);
    return cur;
  }

  static Future<List<UiReplHistoryItem>> remove(String name, String html) async {
    final cur = await load();
    cur.removeWhere((e) => e.name == name && e.html == html);
    await save(cur);
    return cur;
  }
}
