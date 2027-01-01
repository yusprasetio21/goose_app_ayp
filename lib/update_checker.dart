/// Update checker: cek release terbaru di GitHub (throttle 1x per 6 jam).
/// Kalau ada versi lebih baru dari versi app, tampilkan MaterialBanner di
/// halaman chat dengan tombol menuju halaman release.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateChecker {
  static const _repo = 'yusprasetio21/goose_app_ayp';
  static const _spKey = 'lastUpdateCheckMs';
  static const _throttle = Duration(hours: 6);

  /// Versi app sekarang — bump manual tiap rilis (selaras pubspec/tag release).
  static const appVersion = '1.2.0';

  /// Panggil sekali di initState (postFrame) halaman chat.
  static Future<void> maybeCheck(BuildContext context) async {
    try {
      final sp = await SharedPreferences.getInstance();
      final last = sp.getInt(_spKey) ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (Duration(milliseconds: now - last) < _throttle) return;
      await sp.setInt(_spKey, now);

      final latest = await _fetchLatestTag();
      if (latest == null || !_isNewer(latest, appVersion)) return;
      if (!context.mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      final releaseUrl = 'https://github.com/$_repo/releases/latest';
      messenger.showMaterialBanner(
        MaterialBanner(
          content: Text(
            'Goose Aye v$latest tersedia (kamu di v$appVersion). '
            'Update untuk fitur & perbaikan terbaru.',
          ),
          leading: const Icon(Icons.system_update_alt_rounded),
          actions: [
            TextButton(
              onPressed: () async {
                messenger.hideCurrentMaterialBanner();
                final ok = await launchUrl(
                  Uri.parse(releaseUrl),
                  mode: LaunchMode.externalApplication,
                );
                if (!ok) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('Buka manual: $releaseUrl')),
                  );
                }
              },
              child: const Text('Lihat rilis'),
            ),
            TextButton(
              onPressed: messenger.hideCurrentMaterialBanner,
              child: const Text('Nanti'),
            ),
          ],
        ),
      );
    } catch (_) {
      // Senyap: cek update tidak boleh mengganggu pemakaian app.
    }
  }

  static Future<String?> _fetchLatestTag() async {
    final r = await http
        .get(
          Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
          headers: const {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'goose-aye-app',
          },
        )
        .timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) return null;
    final body = jsonDecode(r.body);
    if (body is! Map<String, dynamic>) return null;
    final tag = body['tag_name'];
    return tag is String ? tag.trim() : null;
  }

  /// Bandingkan tag release (mis. "v1.3.0") dengan versi app ("1.2.0").
  static bool _isNewer(String tag, String current) {
    List<int> parse(String s) {
      final m = RegExp(r'\d+(?:\.\d+){0,2}').firstMatch(s);
      if (m == null) return const [];
      return m.group(0)!.split('.').map(int.parse).toList();
    }

    final a = parse(tag);
    final b = parse(current);
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }
}
