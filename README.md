# AURA-Sense Mobile

Flutter untuk Android · Made in STM · SIC 8 · PRD Mobile v1.0

[Arsitektur dan diagram alur](docs/ARCHITECTURE.md) · [Kontrak REST dan WebSocket](docs/API.md) · [Entry point](lib/main.dart)

## Development

Buka folder `aura_sense` yang memuat `pubspec.yaml` di VS Code atau Android Studio. Gunakan Flutter 3.50.4 stable dan Dart 3.14.4 untuk mereproduksi environment pengujian. Build Android menggunakan JDK 21, SDK Platform 36 dan 35, NDK 28.2.13676358, CMake 3.22.1 dan Gradle wrapper 9.5.0. Target minimum Android API 24.

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

Untuk pengembangan UI offline, pilih **Simulasi**. Ganti skenario di Monitor. Tidak perlu `.env`. Untuk integrasi, pilih **Pengaturan → Perangkat**. Isi URL dasar FastAPI tanpa `/v1`, ID perangkat, dan token tanpa awalan Bearer. Untuk emulator, debug menerima `http://10.0.2.2:8000` jika server berjalan di port 8000 pada host. Gunakan HTTPS untuk HP fisik.

## Pengujian

| File | Cakupan |
|---|---|
| [domain_test.dart](test/domain_test.dart) | Parser V3, alias, status, data kedaluwarsa, notifikasi, siklus napas, buffer 600, 1.800 sampel buatan, penyimpanan melalui TestVault, CSV |
| [api_test.dart](test/api_test.dart) | Server sementara di loopback, REST, token, CRUD sesi dan reconnect WebSocket |
| [app_test.dart](test/app_test.dart) | Onboarding, navigasi, sesi, Rebalance, tema dan layout 320 × 640 pada skala teks 1,45 |
| [assistant_test.dart](test/assistant_test.dart) | Persetujuan per permintaan, pembatalan dan kegagalan asisten |
| [cache_test.dart](test/cache_test.dart) | Riwayat dan detail offline, isolasi scope, invalidasi setelah penghapusan dan penolakan akses |
| [support_test.dart](test/support_test.dart) | Konfirmasi SOS dan TEST, lokasi opsional, check-in foreground serta status bantuan |

Tes otomatis menggunakan data buatan. Tes 1.800 sampel mempercepat waktu dan tidak mengukur performa perangkat selama 30 menit. Uji integrasi dengan collector, ESP32, PostgreSQL dan dashboard sebenarnya masih diperlukan. Verifikasi juga notifikasi, penyimpanan aman, dan pemilih CSV pada Android fisik. Konfigurasi penandatanganan release masih memakai kunci debug untuk pengujian internal.

Flutter mendukung Android dan preview Chrome (`flutter run -d chrome --web-port=8080`). Backend Stage 4 tersedia di [backend/](backend/README.md), termasuk FastAPI, PostgreSQL, collector MQTT, dan generator simulasi server. Font [Plus Jakarta Sans](assets/fonts/OFL.txt) tersedia lokal. Jangan commit token, keystore atau `local.properties`.

Asisten Gemini dapat dibuka dari app bar atau Insights. Konfigurasi `AURA_GEMINI_API_KEY` berada pada `backend/.env`. Gunakan konteks live atau sesi selesai, lalu pilih ringkasan, grounding atau tuliskan pertanyaan. Aplikasi meminta persetujuan pada setiap pengiriman.

## Kontak terpercaya

Buka **Pengaturan → Kontak terpercaya** untuk mengundang kontak, memilih kontak utama, atau mengirim pesan bertanda TEST. Penerima mengonfirmasi di chat pribadi bot. **Minta bantuan** tersedia di Home dan Rebalance, termasuk ketika sensor sedang offline. Pantau status pesan dan konfirmasi kontak di **Insights → Riwayat bantuan**. Pada Android, nomor kontak utama yang diberikan pengguna dapat tersimpan dalam penyimpanan aman HP selama maksimal 24 jam untuk panggilan manual saat offline. Nomor berasal dari cache sampai aplikasi berhasil menyinkronkan kontak kembali.

Eskalasi hardware nonaktif secara default. Fixture check-in memungkinkan alur simulasi dan hanya mengirim Telegram setelah pengguna mengizinkan TEST pada episode tertentu. Lokasi opsional tersedia sebagai snapshot foreground Android per permintaan manual atau TEST. Konfigurasi PostgreSQL, bot, migrasi, dan langkah uji tersedia di [README backend](backend/README.md).

Atur **Durasi panik untuk eskalasi** dalam rentang 1–30 menit di Kontak terpercaya. Setelah eskalasi diaktifkan, check-in muncul menjelang batas durasi. **Minta bantuan** membuka konfirmasi untuk segera mengirim SOS pada perangkat hardware atau pesan TEST pada simulasi server. Membiarkan lokasi kosong menghindari waktu pengambilan snapshot.
