import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Tipe plugin goose.
enum PluginType { builtin, mcpStdio, mcpHttp }

/// Metadata satu plugin/extension goose.
class PluginMeta {
  const PluginMeta({
    required this.id,
    required this.name,
    required this.description,
    this.version = '1.0.0',
    this.author = '',
    this.type = PluginType.mcpStdio,
    this.command = '',
    this.args = const [],
    this.url = '',
    this.env = const {},
    this.source = '',
    this.official = false,
    this.category = 'Lainnya',
    this.custom = false,
  });

  final String id;
  final String name;
  final String description;
  final String version;
  final String author;
  final PluginType type;
  final String command; // utk mcp-stdio / builtin (mis. builtin:developer)
  final List<String> args;
  final String url; // utk mcp-http
  final Map<String, String> env; // env var yang dibutuhkan (API key, dll)
  final String source; // link GitHub / dokumentasi
  final bool official;
  final String category;
  final bool custom; // true = ditambah sendiri oleh user

  String get typeLabel => switch (type) {
    PluginType.builtin => 'Bawaan goose',
    PluginType.mcpStdio => 'MCP (proses lokal)',
    PluginType.mcpHttp => 'MCP (HTTP remote)',
  };

  String get runLabel => switch (type) {
    PluginType.mcpStdio => [
      command,
      ...args,
    ].where((s) => s.isNotEmpty).join(' '),
    PluginType.mcpHttp => url,
    PluginType.builtin => command,
  };

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'version': version,
    'author': author,
    'type': type.index,
    'command': command,
    'args': args,
    'url': url,
    'env': env,
    'source': source,
    'official': official,
    'category': category,
    'custom': custom,
  };

  static PluginMeta fromJson(Map<String, dynamic> j) => PluginMeta(
    id: (j['id'] ?? '').toString(),
    name: (j['name'] ?? '').toString(),
    description: (j['description'] ?? '').toString(),
    version: (j['version'] ?? '1.0.0').toString(),
    author: (j['author'] ?? '').toString(),
    type: PluginType.values[(j['type'] as num?)?.toInt() ?? 1],
    command: (j['command'] ?? '').toString(),
    args: ((j['args'] as List?) ?? const []).map((e) => e.toString()).toList(),
    url: (j['url'] ?? '').toString(),
    env: ((j['env'] as Map?) ?? const {}).map(
      (k, v) => MapEntry(k.toString(), v.toString()),
    ),
    source: (j['source'] ?? '').toString(),
    official: j['official'] == true,
    category: (j['category'] ?? 'Lainnya').toString(),
    custom: j['custom'] == true,
  );

  PluginMeta copyWith({
    String? id,
    String? name,
    String? description,
    String? version,
    String? author,
    PluginType? type,
    String? command,
    List<String>? args,
    String? url,
    Map<String, String>? env,
    String? source,
    bool? official,
    String? category,
    bool? custom,
  }) => PluginMeta(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    version: version ?? this.version,
    author: author ?? this.author,
    type: type ?? this.type,
    command: command ?? this.command,
    args: args ?? this.args,
    url: url ?? this.url,
    env: env ?? this.env,
    source: source ?? this.source,
    official: official ?? this.official,
    category: category ?? this.category,
    custom: custom ?? this.custom,
  );
}

/// Katalog plugin kurasi resmi (goose builtin) + komunitas populer (MCP).
/// Fase 1: embedded offline. Nanti bisa diambil dari registry.json online.
const List<PluginMeta> kOfficialRegistry = [
  PluginMeta(
    id: 'builtin:developer',
    name: 'Developer',
    description:
        'Extension bawaan goose: edit file, jalankan shell, tulis & eksekusi kode.',
    author: 'Block (goose)',
    type: PluginType.builtin,
    command: 'builtin:developer',
    source: 'https://github.com/block/goose',
    official: true,
    category: 'Bawaan',
  ),
  PluginMeta(
    id: 'builtin:computer-controller',
    name: 'Computer Controller',
    description:
        'Kontrol komputer: screenshot, klik, clipboard, buka aplikasi & file.',
    author: 'Block (goose)',
    type: PluginType.builtin,
    command: 'builtin:computer-controller',
    source: 'https://github.com/block/goose',
    official: true,
    category: 'Bawaan',
  ),
  PluginMeta(
    id: 'builtin:memory',
    name: 'Memory',
    description:
        'Catatan jangka panjang: goose mengingat preferensi & konteks antar sesi.',
    author: 'Block (goose)',
    type: PluginType.builtin,
    command: 'builtin:memory',
    source: 'https://github.com/block/goose',
    official: true,
    category: 'Bawaan',
  ),
  PluginMeta(
    id: 'fetch',
    name: 'Fetch (Web Reader)',
    description:
        'Ambil & baca halaman web, ubah HTML jadi markdown. Butuh uv/uvx di VM.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'uvx',
    args: ['mcp-server-fetch'],
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/fetch',
    official: false,
    category: 'Web & Pencarian',
  ),
  PluginMeta(
    id: 'brave-search',
    name: 'Brave Search',
    description: 'Pencarian web via Brave API. Butuh BRAVE_API_KEY.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@modelcontextprotocol/server-brave-search'],
    env: {'BRAVE_API_KEY': ''},
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/brave-search',
    official: false,
    category: 'Web & Pencarian',
  ),
  PluginMeta(
    id: 'filesystem',
    name: 'Filesystem',
    description:
        'Akses aman folder tertentu di VM: baca/tulis/cari/daftar file.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@modelcontextprotocol/server-filesystem', '<DIR>'],
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/filesystem',
    official: false,
    category: 'Dev Tools',
  ),
  PluginMeta(
    id: 'github',
    name: 'GitHub',
    description:
        'Kelola repo GitHub: issue, PR, file, dll. Butuh GITHUB_PERSONAL_ACCESS_TOKEN.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@modelcontextprotocol/server-github'],
    env: {'GITHUB_PERSONAL_ACCESS_TOKEN': ''},
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/github',
    official: false,
    category: 'Dev Tools',
  ),
  PluginMeta(
    id: 'git',
    name: 'Git',
    description:
        'Operasi repo git lokal VM: status, diff, log, commit, branch.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'uvx',
    args: ['mcp-server-git', '--repository', '<PATH>'],
    source: 'https://github.com/modelcontextprotocol/servers/tree/main/src/git',
    official: false,
    category: 'Dev Tools',
  ),
  PluginMeta(
    id: 'sqlite',
    name: 'SQLite',
    description:
        'Query & modifikasi database SQLite di VM. Contoh: riwayat data.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'uvx',
    args: ['mcp-server-sqlite', '--db-path', '<FILE.db>'],
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/sqlite',
    official: false,
    category: 'Data',
  ),
  PluginMeta(
    id: 'postgres',
    name: 'PostgreSQL',
    description:
        'Query database PostgreSQL (read-only). Butuh connection string.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@modelcontextprotocol/server-postgres', '<CONNECTION>'],
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/postgres',
    official: false,
    category: 'Data',
  ),
  PluginMeta(
    id: 'puppeteer',
    name: 'Puppeteer (Browser)',
    description:
        'Browser otomatis di VM: navigasi, screenshot, klik elemen, isi form.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@modelcontextprotocol/server-puppeteer'],
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/puppeteer',
    official: false,
    category: 'Web & Pencarian',
  ),
  PluginMeta(
    id: 'sequential-thinking',
    name: 'Sequential Thinking',
    description:
        'Pensil perencanaan langkah demi langkah untuk masalah kompleks.',
    author: 'modelcontextprotocol',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@modelcontextprotocol/server-sequential-thinking'],
    source:
        'https://github.com/modelcontextprotocol/servers/tree/main/src/sequentialthinking',
    official: false,
    category: 'Produktivitas',
  ),
];

/// Simpan plugin custom + status terpasang di perangkat (SharedPreferences).
class PluginStore {
  static const _kCustom = 'plugins.custom.v1';
  static const _kInstalled = 'plugins.installed.v1';

  static Future<List<PluginMeta>> loadCustom() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kCustom);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => PluginMeta.fromJson((e as Map).cast<String, dynamic>()))
          .toList();
      return list;
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveCustom(List<PluginMeta> plugins) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _kCustom,
      jsonEncode(plugins.map((e) => e.toJson()).toList()),
    );
  }

  static Future<Set<String>> loadInstalled() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_kInstalled) ?? const []).toSet();
  }

  static Future<void> saveInstalled(Set<String> ids) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kInstalled, ids.toList());
  }
}
