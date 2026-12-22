import 'package:shared_preferences/shared_preferences.dart';

/// App settings persisted on the phone.
class Settings {
  Settings({
    this.serverUrl = '',
    this.token = '',
    this.cwd = r'C:\Users\ayp',
    this.lastSessionId = '',
  });

  /// Base URL of the goose serve endpoint, e.g.
  /// `https://xyz.trycloudflare.com` or `http://192.168.1.10:3284`.
  /// Can be changed anytime (tunnel domain berubah -> tinggal ganti di sini).
  String serverUrl;

  /// GOOSE_SERVER__SECRET_KEY of the goose serve instance.
  String token;

  /// Absolute working directory ON THE GOOSE MACHINE (VM).
  String cwd;

  /// Last used session, so the app can offer "lanjutkan sesi terakhir".
  String lastSessionId;

  static Future<Settings> load() async {
    final p = await SharedPreferences.getInstance();
    return Settings(
      serverUrl: p.getString('serverUrl') ?? '',
      token: p.getString('token') ?? '',
      cwd: p.getString('cwd') ?? r'C:\Users\ayp',
      lastSessionId: p.getString('lastSessionId') ?? '',
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('serverUrl', serverUrl);
    await p.setString('token', token);
    await p.setString('cwd', cwd);
    await p.setString('lastSessionId', lastSessionId);
  }
}
