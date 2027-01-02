/// ===========================================================================
/// CONFIG DEFAULT (di-bake ke dalam aplikasi saat `flutter build`)
/// ===========================================================================
/// Isi nilai di bawah ini SEBELUM build, supaya pengguna tinggal pakai —
/// tidak perlu isi layar Pengaturan saat pertama kali buka app.
///
/// Aturan:
/// - Nilai di sini hanya dipakai jika user BELUM PERNAH menyimpan pengaturan
///   di HP-nya (first install).
/// - Kalau user mengubah nilai di layar "Pengaturan Server", perubahan itu
///   disimpan otomatis di HP dan MENIMPA default di sini.
/// - Jadi kalau nanti server berubah, kamu cukup update file ini + build lagi,
///   tapi user lama yang sudah pernah simpan tetap pakai nilai simpanannya.
class DefaultConfig {
  /// Base URL server goose, contoh:
  ///   'https://xyz.trycloudflare.com'  (tunnel cloudflare)
  ///   'http://192.168.1.10:3284'       (LAN)
  /// Kosongkan ('') jika ingin user wajib isi sendiri.
  static const String serverUrl =
      'https://warriors-retirement-healing-slide.trycloudflare.com';

  /// GOOSE_SERVER__SECRET_KEY dari mesin yang menjalankan `goose serve`.
  /// Kosongkan ('') jika goose serve dijalankan tanpa secret
  /// (--dangerously-unauthenticated).
  ///
  /// Catatan: secret yang di-bake ke APK/IPA bisa dibaca siapa pun yang
  /// punya file build-nya. Hanya untuk distribusi terbatas / pribadi.
  static const String token = 'Admin12345xK9mQ2';

  /// Folder kerja default DI MESIN GOOSE (bukan di HP).
  static const String cwd = r'C:\Users\Admin';

  /// Tidak perlu diisi — hanya cache sesi terakhir.
  static const String lastSessionId = '';

  /// URL term-bridge (terminal + SFTP ala MobaXterm) â€” Node server di VM
  /// yang di-expose lewat Cloudflare Tunnel. Kosong = fitur dinonaktifkan.
  static const String termBridgeUrl =
      'https://eat-gene-techrepublic-images.trycloudflare.com';

  /// Token term-bridge (TERM_BRIDGE_TOKEN di VM).
  static const String termBridgeToken = 'GOOSE_TERM_2027';
}
