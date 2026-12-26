import 'package:shared_preferences/shared_preferences.dart';

import 'default_config.dart';

/// Model configuration for different LLM providers.
class ModelConfig {
  ModelConfig({
    required this.id,
    required this.name,
    required this.provider,
    required this.modelId,
    this.description = '',
  });

  final String id;
  final String name;
  final String provider;
  final String modelId;
  final String description;

  factory ModelConfig.fromJson(Map<String, dynamic> json) => ModelConfig(
        id: json['id'] ?? '',
        name: json['name'] ?? '',
        provider: json['provider'] ?? '',
        modelId: json['modelId'] ?? '',
        description: json['description'] ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'provider': provider,
        'modelId': modelId,
        'description': description,
      };
}

/// App settings persisted on the phone.
class Settings {
  Settings({
    this.serverUrl = DefaultConfig.serverUrl,
    this.token = DefaultConfig.token,
    this.cwd = DefaultConfig.cwd,
    this.lastSessionId = DefaultConfig.lastSessionId,
    List<ModelConfig>? models,
    int? selectedModelIndex,
  })  : models = models ?? [],
        selectedModelIndex = selectedModelIndex ?? 0;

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

  /// Available models from the bridge config.
  List<ModelConfig> models;

  /// Index of currently selected model.
  int selectedModelIndex;

  static Future<Settings> load() async {
    final p = await SharedPreferences.getInstance();
    
    // Load models if available (simplified for now - basic structure)
    List<ModelConfig> models = [];
    
    return Settings(
      serverUrl: p.getString('serverUrl') ?? DefaultConfig.serverUrl,
      token: p.getString('token') ?? DefaultConfig.token,
      cwd: p.getString('cwd') ?? DefaultConfig.cwd,
      lastSessionId:
          p.getString('lastSessionId') ?? DefaultConfig.lastSessionId,
      models: models,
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
