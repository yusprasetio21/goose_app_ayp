import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'default_config.dart';

/// Konfigurasi model. Hanya nama model — tidak perlu provider/model-id
/// terpisah, karena bridge goose serve di VM sudah punya config yang sama
/// dengan goose desktop (mis. provider custom LiteLLM dengan beberapa model).
class ModelConfig {
  ModelConfig({
    required this.id,
    required this.name,
    this.description = '',
    this.fromBridge = false,
  });

  /// Nilai model persis seperti yang dipakai goose (mode as: `glm-5.3-flash`).
  final String id;
  final String name;
  final String description;

  /// True kalau model ditemukan otomatis dari bridge (inventory provider).
  final bool fromBridge;

  factory ModelConfig.fromBridge(
    String id, {
    String? name,
    String description = '',
  }) => ModelConfig(
    id: id,
    name: (name == null || name.trim().isEmpty) ? id : name.trim(),
    description: description,
    fromBridge: true,
  );

  factory ModelConfig.fromJson(Map<String, dynamic> json) => ModelConfig(
    id: json['id'] ?? '',
    name: json['name'] ?? '',
    description: json['description'] ?? '',
    fromBridge: json['fromBridge'] == true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'fromBridge': fromBridge,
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
    this.selectedModel = '',
    this.autoDiscoveryAll = false,
  }) : models = models ?? [];

  String serverUrl;
  String token;
  String cwd;
  String lastSessionId;

  /// Daftar model yang diketahui (auto dari bridge + tambah manual).
  List<ModelConfig> models;

  /// Nama model yang dipilih (kosong = default goose server).
  String selectedModel;

  /// Kalau true, seluruh model dari provider bridgeOffer dipakai (bukan hanya
  /// yang sudah pernah kelihatan di inventaris session/create).
  bool autoDiscoveryAll;

  ModelConfig? get selectedModelConfig {
    for (final m in models) {
      if (m.id == selectedModel) return m;
    }
    return null;
  }

  static Future<Settings> load() async {
    final p = await SharedPreferences.getInstance();
    List<ModelConfig> models = [];
    final raw = p.getString('models');
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          models = list
              .whereType<Map<String, dynamic>>()
              .map(ModelConfig.fromJson)
              .toList();
        }
      } catch (_) {}
    }
    return Settings(
      serverUrl: p.getString('serverUrl') ?? DefaultConfig.serverUrl,
      token: p.getString('token') ?? DefaultConfig.token,
      cwd: p.getString('cwd') ?? DefaultConfig.cwd,
      lastSessionId:
          p.getString('lastSessionId') ?? DefaultConfig.lastSessionId,
      models: models,
      selectedModel: p.getString('selectedModel') ?? '',
      autoDiscoveryAll: p.getBool('autoDiscoveryAll') ?? false,
    );
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('serverUrl', serverUrl);
    await p.setString('token', token);
    await p.setString('cwd', cwd);
    await p.setString('lastSessionId', lastSessionId);
    await p.setString(
      'models',
      jsonEncode(models.map((m) => m.toJson()).toList()),
    );
    await p.setString('selectedModel', selectedModel);
    await p.setBool('autoDiscoveryAll', autoDiscoveryAll);
  }

  /// Simpan perubahan quick (dipanggil dari SettingsScreen).
  Future<void> update({String? serverUrl, String? token, String? cwd}) async {
    if (serverUrl != null) this.serverUrl = serverUrl;
    if (token != null) this.token = token;
    if (cwd != null) this.cwd = cwd;
    await save();
  }

  static const _maxModels = 100;

  /// Tambah/replacement satu model ke daftar. Mengembalikan true jika ada
  /// perubahan (agar layar bisa rebuild).
  bool upsertModel(ModelConfig m) {
    if (m.id.trim().isEmpty) return false;
    final existing = models.indexWhere((e) => e.id == m.id);
    if (existing >= 0) {
      // Update deskripsi/nama, tapi jangan turunkan status "from bridge".
      final old = models[existing];
      models[existing] = ModelConfig(
        id: m.id,
        name: m.name.trim().isEmpty ? old.name : m.name.trim(),
        description: m.description.trim().isEmpty
            ? old.description
            : m.description,
        fromBridge: old.fromBridge || m.fromBridge,
      );
      return true;
    }
    models.add(
      ModelConfig(
        id: m.id,
        name: m.name.trim().isEmpty ? m.id : m.name.trim(),
        description: m.description,
        fromBridge: m.fromBridge,
      ),
    );
    if (models.length > _maxModels) models.removeAt(0);
    return true;
  }

  bool removeModel(String id) {
    final before = models.length;
    models.removeWhere((m) => m.id == id);
    if (selectedModel == id) selectedModel = '';
    return models.length != before;
  }

  /// Pilih model (null = kembali ke default goose).
  void selectModel(String? id) {
    selectedModel = id ?? '';
  }

  /// Gabungkan hasil discovery model (bridge/session configOptions) ke
  /// daftar tersimpan tanpa duplikat, supaya tampil walau offline.
  Future<void> mergeBridgeModels(List<ModelConfig> found) async {
    var changed = false;
    for (final m in found) {
      if (models.any((x) => x.id == m.id)) continue;
      models.add(m);
      changed = true;
    }
    if (changed) await save();
  }
}
