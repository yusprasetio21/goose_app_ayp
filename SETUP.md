# Ringkasan Setup — goose_app_ayp

> Status: **Selesai** — repo sudah di-clone dan environment mesin sudah dikonfigurasi sesuai skrip `lib/default_config.dart`.

---

## 1. Clone

| Item | Nilai |
|---|---|
| Repo | https://github.com/yusprasetio21/goose_app_ayp |
| Folder | `C:\Users\Admin\goose_app_ayp` |
| Commit terakhir | `10ae5ed` — *Keyboard auto-hide, judul header -> Goose Aye* |
| Nama proyek | `goose_mobile` (app "Goose Aye") — Flutter client untuk goose |

Struktur utama:
- `lib/main.dart`, `lib/acp_client.dart` — koneksi ke server goose via **ACP over HTTP/WebSocket**
- `lib/default_config.dart` — **skrip konfigurasi utama** (nilai di-bake sebelum build)
- `lib/settings_screen.dart`, `lib/settings_store.dart` — pengaturan yang bisa diubah user (menimpa default)
- `android/`, `ios/`, `web/` — target build
- `generate_icons.py` — generator icon app

---

## 2. Konfigurasi Sesuai Skrip (`lib/default_config.dart`)

Skrip menentukan 3 nilai yang harus disiapkan **sebelum build**:

| Variabel | Nilai di skrip | Status di mesin ini |
|---|---|---|
| `DefaultConfig.serverUrl` | `https://warriors-retirement-healing-slide.trycloudflare.com` | ⚠️ URL tunnel berasal dari mesin pembuat repo — quick tunnelCloudflare **acak tiap run** (lihat catatan §4) |
| `DefaultConfig.token` | `Admin12345xK9mQ2` | ✅ Sudah diset sebagai env var persisten `GOOSE_SERVER__SECRET_KEY` (HKCU\Environment) |
| `DefaultConfig.cwd` | `C:\Users\Admin` | ✅ Sudah sesuai — folder kerja default di mesin goose (mesin ini) |

### Yang sudah dipasang di mesin ini (via winget)

| Komponen | Versi | Kegunaan |
|---|---|---|
| goose CLI (`AgenticAIFoundation.gooseCLI`) | 1.64.0 | `goose serve` — menjalankan ACP server |
| cloudflared (`Cloudflare.cloudflared`) | 2026.12.2 | Tunnel publik ke `goose serve` |

> Catatan: PATH baru dari winget berlaku setelah shell/terminal di-restart.

---

## 3. Cara Menjalankan (urutan sesuai skrip)

```bat
:: 1) Jalankan server goose (default 127.0.0.1:3284, auth otomatis pakai GOOSE_SERVER__SECRET_KEY)
goose serve

:: 2) Buka tunnel publik (di terminal terpisah)
cloudflared tunnel --url http://localhost:3284

:: 3) Catat URL https://xxxx.trycloudflare.com yang muncul
:: 4) Di aplikasi HP: layar "Pengaturan Server" -> isi URL tersebut + token
```

Alternatif di jaringan yang sama (LAN): isi `http://<IP-komputer>:3284` di aplikasi.

---

## 4. Catatan Penting

1. **URL tunnel tidak permanen.** Quick tunnel `trycloudflare.com` menghasilkan URL acak setiap kali dijalankan. URL yang di-bake di `default_config.dart` hanya berlaku untuk sesi tunnel pembuat repo. Opsinya:
   - Isi URL baru tiap kali lewat layar **Pengaturan Server** di aplikasi (disimpan otomatis di HP), **atau**
   - Pakai **Cloudflare named tunnel** (domain tetap), **atau**
   - Edit `serverUrl` di `lib/default_config.dart` + build ulang APK.
2. **Secret key.** Nilai `Admin12345xK9mQ2` sudah diset permanen di mesin ini, jadi `goose serve` otomatis memakainya — sama dengan token yang di-bake di aplikasi.
3. **Keamanan.** Seperti diingatkan komentar skrip: secret yang di-bake ke APK bisa dibaca siapa pun yang punya file build → hanya untuk distribusi terbatas/pribadi.

---

## 5. Belum Dilakukan (langkah lanjutan)

| Langkah | Alasan |
|---|---|
| Install **Flutter SDK** + `flutter pub get` | Belum terpasang di mesin ini & tidak tersedia via winget; unduh dari https://docs.flutter.dev/get-started/install/windows lalu jalankan `flutter pub get` di folder proyek |
| Build APK/IPA | Butuh Flutter + Android SDK (dan Xcode utk iOS); repo juga punya CI build Android+IPA (lihat commit `6a2df86`) |
| Konfigurasi provider LLM goose | `goose configure` (interaktif — butuh API key provider pilihan Anda); tanpa ini server jalan tapi sesi tidak bisa menjawab |
| Menjalankan `goose serve` + tunnel | Dijalankan saat dibutuhkan (perintah ada di §3) |

---
*Dibuat otomatis oleh goose — 2026-12-23 10:15 WIB.*
