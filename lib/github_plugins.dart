import 'dart:convert';
import 'dart:io';

/// Satu repo plugin dari pencarian GitHub.
class GhRepo {
  const GhRepo({
    required this.fullName,
    required this.htmlUrl,
    required this.description,
    required this.stars,
    this.language = '',
    this.pushedAt = '',
  });

  final String fullName;
  final String htmlUrl;
  final String description;
  final int stars;
  final String language;
  final String pushedAt;

  static GhRepo fromJson(Map<String, dynamic> j) => GhRepo(
    fullName: (j['full_name'] ?? '').toString(),
    htmlUrl: (j['html_url'] ?? '').toString(),
    description: (j['description'] ?? '').toString(),
    stars: (j['stargazers_count'] as num?)?.toInt() ?? 0,
    language: (j['language'] ?? '').toString(),
    pushedAt: (j['pushed_at'] ?? '').toString(),
  );

  String get starsLabel => stars >= 1000
      ? '${(stars / 1000).toStringAsFixed(stars >= 10000 ? 0 : 1)}rb'
      : '$stars';
}

/// Ambil plugin (MCP server) terpopuler di GitHub urut bintang.
/// Tanpa dependency http: pakai dart:io HttpClient.
/// Tanpa token: rate limit pencarian ~10 permintaan/menit (cukup untuk browsing).
class GithubPlugins {
  static final _http = HttpClient()
    ..userAgent = 'goose-aye-mobile'
    ..connectionTimeout = const Duration(seconds: 15);

  /// Halaman hasil. throw kalau gagal (offline / rate limit).
  static Future<List<GhRepo>> fetchTopMcp({
    int page = 1,
    int perPage = 20,
  }) async {
    final q = Uri.encodeQueryComponent('topic:mcp-server stars:>100');
    final uri = Uri.parse(
      'https://api.github.com/search/repositories'
      '?q=$q&sort=stars&order=desc&per_page=$perPage&page=$page',
    );
    final req = await _http.getUrl(uri);
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException(
        'GitHub API ${res.statusCode}: '
        '${body.length > 160 ? body.substring(0, 160) : body}',
      );
    }
    final json = jsonDecode(body) as Map<String, dynamic>;
    final items = (json['items'] as List?) ?? const [];
    return items
        .map((e) => GhRepo.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  /// Info detail repo (untuk viewer native).
  static Future<GhRepoInfo> fetchRepoInfo(String owner, String repo) async {
    final uri = Uri.parse('https://api.github.com/repos/$owner/$repo');
    final req = await _http.getUrl(uri);
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw HttpException('GitHub API ${res.statusCode}');
    }
    final j = jsonDecode(body) as Map<String, dynamic>;
    return GhRepoInfo.fromJson(j);
  }

  /// README raw (markdown). Return '' kalau repo tidak punya README.
  static Future<String> fetchReadme(String owner, String repo) async {
    final uri = Uri.parse('https://api.github.com/repos/$owner/$repo/readme');
    final req = await _http.getUrl(uri);
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github.raw');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) return '';
    if (res.statusCode != 200) {
      throw HttpException('GitHub API ${res.statusCode}');
    }
    return body;
  }
}

/// Info lengkap satu repo (untuk viewer native yang enak dibaca).
class GhRepoInfo {
  const GhRepoInfo({
    required this.fullName,
    required this.htmlUrl,
    required this.description,
    required this.stars,
    required this.forks,
    required this.language,
    required this.updatedAt,
    this.license = '',
  });

  final String fullName;
  final String htmlUrl;
  final String description;
  final int stars;
  final int forks;
  final String language;
  final String updatedAt;
  final String license;

  String get starsLabel => stars >= 1000
      ? '${(stars / 1000).toStringAsFixed(stars >= 10000 ? 0 : 1)}rb'
      : '$stars';

  String get updatedLabel {
    if (updatedAt.isEmpty) return '';
    try {
      final d = DateTime.parse(updatedAt);
      final diff = DateTime.now().difference(d);
      if (diff.inDays < 1) return 'update hari ini';
      if (diff.inDays < 30) return 'update ${diff.inDays} hari lalu';
      if (diff.inDays < 365) {
        return 'update ${(diff.inDays / 30).floor()} bulan lalu';
      }
      return 'update ${(diff.inDays / 365).floor()} tahun lalu';
    } catch (_) {
      return '';
    }
  }

  static GhRepoInfo fromJson(Map<String, dynamic> j) => GhRepoInfo(
    fullName: (j['full_name'] ?? '').toString(),
    htmlUrl: (j['html_url'] ?? '').toString(),
    description: (j['description'] ?? '').toString(),
    stars: (j['stargazers_count'] as num?)?.toInt() ?? 0,
    forks: (j['forks_count'] as num?)?.toInt() ?? 0,
    language: (j['language'] ?? '').toString(),
    updatedAt: (j['pushed_at'] ?? '').toString(),
    license: j['license'] is Map
        ? (j['license']['spdx_id'] ?? '').toString()
        : '',
  );
}
