import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Tipe plugin goose.
enum PluginType { builtin, mcpStdio, mcpHttp, promptPack }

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
    PluginType.promptPack => 'Skill / paket instruksi',
  };

  String get runLabel => switch (type) {
    PluginType.mcpStdio => [
      command,
      ...args,
    ].where((s) => s.isNotEmpty).join(' '),
    PluginType.mcpHttp => url,
    PluginType.builtin => command,
    PluginType.promptPack => source,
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
    name: 'Brave Search (resmi)',
    description:
        'Pencarian web via server RESMI Brave (aktif). Butuh BRAVE_API_KEY.',
    author: 'Brave (resmi)',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@brave/brave-search-mcp-server'],
    env: {'BRAVE_API_KEY': ''},
    source: 'https://github.com/brave/brave-search-mcp-server',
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
    name: 'GitHub (resmi)',
    description:
        'Kelola repo GitHub: issue, PR, file, dll. Server resmi GitHub '
        '(Go) - butuh Docker di VM + GITHUB_PERSONAL_ACCESS_TOKEN.',
    author: 'GitHub (resmi)',
    type: PluginType.mcpStdio,
    command: 'docker',
    args: [
      'run',
      '-i',
      '--rm',
      '-e',
      'GITHUB_PERSONAL_ACCESS_TOKEN',
      'ghcr.io/github/github-mcp-server',
    ],
    env: {'GITHUB_PERSONAL_ACCESS_TOKEN': ''},
    source: 'https://github.com/github/github-mcp-server',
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
    name: 'PostgreSQL (Pro)',
    description:
        'Postgres MCP Pro: query, analisis, tuning. Pengganti server lama '
        'yang diarsipkan. Butuh DATABASE_URI.',
    author: 'crystaldba',
    type: PluginType.mcpStdio,
    command: 'uvx',
    args: ['postgres-mcp'],
    env: {'DATABASE_URI': 'postgresql://user:pass@host:5432/db'},
    source: 'https://github.com/crystaldba/postgres-mcp',
    official: false,
    category: 'Data',
  ),
  PluginMeta(
    id: 'playwright',
    name: 'Playwright (Browser)',
    description:
        'Browser otomatis resmi Microsoft: navigasi, screenshot, klik, '
        'isi form. Pengganti server-puppeteer yang diarsipkan.',
    author: 'Microsoft (resmi)',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@playwright/mcp@latest'],
    source: 'https://github.com/microsoft/playwright-mcp',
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

/// Kurasi skill populer dari ekosistem Claude Code (awesome-claude-plugins).
/// Mayoritas berupa paket instruksi: goose meng-clone repo lalu mengikuti
/// SKILL.md/README saat relevan. PromptPack - bukan MCP.
const List<PluginMeta> kClaudeSkillsRegistry = [
  PluginMeta(
    id: 'claude:superpowers',
    name: 'Superpowers',
    description:
        'Framework skill agentic + metodologi software development. '
        'Salah satu skill pack terpopuler.',
    author: 'obra',
    type: PluginType.promptPack,
    source: 'https://github.com/obra/superpowers',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:agent-skills-official',
    name: 'Agent Skills (resmi)',
    description:
        'Kumpulan skill resmi dari Anthropic: dokumen, slide, pdf, xlsx, dll.',
    author: 'anthropics',
    type: PluginType.promptPack,
    source: 'https://github.com/anthropics/skills',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:karpathy-skills',
    name: 'Andrej Karpathy Skills',
    description:
        'Satu file panduan perilaku coding dari observasi pitfall LLM '
        'ala Andrej Karpathy.',
    author: 'multica-ai',
    type: PluginType.promptPack,
    source: 'https://github.com/multica-ai/andrej-karpathy-skills',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:mattpocock-skills',
    name: 'Skills for Real Engineers',
    description: 'Skill engineering (TypeScript/dll) dari Matt Pocock.',
    author: 'mattpocock',
    type: PluginType.promptPack,
    source: 'https://github.com/mattpocock/skills',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:rea',
    name: 'REA - Reverse Engineer Anything',
    description: 'Reverse engineering dari perilaku app sampai native binary.',
    author: 'morluto',
    type: PluginType.promptPack,
    source: 'https://github.com/morluto/rea',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:ecc',
    name: 'ECC - Agent Harness',
    description:
        'Optimasi performa agent: skills, instincts, memory, security, '
        'research-first development.',
    author: 'affaan-m',
    type: PluginType.promptPack,
    source: 'https://github.com/affaan-m/ECC',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:ui-ux-pro-max',
    name: 'UI/UX Pro Max Skill',
    description: 'Design intelligence untuk UI/UX profesional lintas platform.',
    author: 'nextlevelbuilder',
    type: PluginType.promptPack,
    source: 'https://github.com/nextlevelbuilder/ui-ux-pro-max-skill',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:graphify',
    name: 'Graphify',
    description:
        'Ubah codebase (docs, SQL schema, config, PDF) jadi knowledge '
        'graph yang bisa di-query. Tanpa vector store.',
    author: 'Graphify-Labs',
    type: PluginType.promptPack,
    source: 'https://github.com/Graphify-Labs/graphify',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:impeccable',
    name: 'Impeccable',
    description:
        'Kosakata desain untuk coding agent: polish, bolder, critique.',
    author: 'pbakaus',
    type: PluginType.promptPack,
    source: 'https://github.com/pbakaus/impeccable',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:last30days',
    name: 'Last 30 Days',
    description:
        'Skill riset topik terbaru (30 hari) dari Reddit, X, YouTube, '
        'berita - ala search engine agentic.',
    author: 'mvanhorn',
    type: PluginType.promptPack,
    source: 'https://github.com/mvanhorn/last30days-skill',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:humanizer',
    name: 'Humanizer',
    description:
        'Menghapus ciri-ciri tulisan AI-generated dari teks hasil agent.',
    author: 'blader',
    type: PluginType.promptPack,
    source: 'https://github.com/blader/humanizer',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:caveman',
    name: 'Caveman (Hemat Token)',
    description:
        'Skill + proxy lokal: jawaban agent lebih pendek & hemat token. '
        'Cocok untuk hemat kuota.',
    author: 'JuliusBrussee',
    type: PluginType.promptPack,
    source: 'https://github.com/JuliusBrussee/caveman',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:agent-reach',
    name: 'Agent Reach',
    description:
        'Beri agent "mata" ke internet: baca & cari di Twitter, Reddit, '
        'YouTube, GitHub, dll.',
    author: 'Panniantong',
    type: PluginType.promptPack,
    source: 'https://github.com/Panniantong/Agent-Reach',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'claude:prompts-chat',
    name: 'Prompts.chat',
    description:
        'Koleksi prompt populer (fka Awesome ChatGPT Prompts) sebagai '
        'referensi instruksi.',
    author: 'f',
    type: PluginType.promptPack,
    source: 'https://github.com/f/prompts.chat',
    official: false,
    category: 'Claude Skill',
  ),
  PluginMeta(
    id: 'context7',
    name: 'Context7 (MCP)',
    description:
        'Dokumentasi library selalu up-to-date langsung di context agent. '
        'MCP server - jalan native di goose.',
    author: 'upstash',
    type: PluginType.mcpStdio,
    command: 'npx',
    args: ['-y', '@upstash/context7-mcp'],
    source: 'https://github.com/upstash/context7',
    official: false,
    category: 'Dev Tools',
  ),
];

/// Fase 3: preset plugin siap-pakai per jenis proyek.
class ProjectPreset {
  const ProjectPreset({
    required this.id,
    required this.emoji,
    required this.name,
    required this.description,
    required this.pluginIds,
  });
  final String id;
  final String emoji;
  final String name;
  final String description;
  final List<String> pluginIds;
}

const kProjectPresets = <ProjectPreset>[
  ProjectPreset(
    id: 'web',
    emoji: '\u{1F310}',
    name: 'Web & Aplikasi',
    description:
        'Bangun website/aplikasi: baca file, tes via browser, dokumentasi library, UI/UX.',
    pluginIds: ['filesystem', 'playwright', 'context7', 'claude:ui-ux-pro-max'],
  ),
  ProjectPreset(
    id: 'data',
    emoji: '\u{1F5C4}',
    name: 'Data & Database',
    description: 'Analisa data, query SQL, penalaran bertahap.',
    pluginIds: ['filesystem', 'sqlite', 'sequential-thinking', 'postgres'],
  ),
  ProjectPreset(
    id: 'riset',
    emoji: '\u{1F50E}',
    name: 'Riset & Laporan',
    description: 'Cari info terkini, data 30 hari terakhir, tulisan bersih.',
    pluginIds: [
      'fetch',
      'brave-search',
      'claude:last30days',
      'claude:humanizer',
    ],
  ),
  ProjectPreset(
    id: 'coding',
    emoji: '\u{1F4BB}',
    name: 'Coding Umum',
    description: 'Workflow coding harian: file, git, skill superpowers.',
    pluginIds: ['filesystem', 'git', 'github', 'claude:superpowers'],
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
