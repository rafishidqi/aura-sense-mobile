# Arsitektur AURA-Sense Mobile

Aplikasi menggunakan Flutter, Riverpod 2 dan GoRouter. Widget dibagi per fitur. Satu `AuraController` di tingkat aplikasi mengelola koneksi dan sesi selama pengguna berpindah tab. `Api` menangani transport, `Vault` menangani penyimpanan dan fungsi native, sedangkan `Reading` dan `Session` membawa data yang sudah divalidasi.

## Batas sistem

```mermaid
flowchart LR
  subgraph ext["Layanan dan perangkat di luar project mobile"]
    ESP[ESP32 dan Edge AI] -->|MQTT| Broker[Broker]
    Broker --> Collector[Collector]
    Collector --> PG[(PostgreSQL)]
    Collector -->|Stream| API[FastAPI]
    PG <--> API
    API <--> Web[Dashboard Streamlit]
    API -.->|Dengan persetujuan| LLM[Gemini]
  end
  subgraph app["Flutter Android"]
    Gateway[Api] -->|REST dan WebSocket| C[AuraController]
    Demo[Demo lokal] -->|Reading| C
    C <--> Vault[Vault]
    C <-->|Riverpod dan aksi| Views[Home / Monitor / Rebalance / Insights]
    Vault <--> Storage[FlutterSecureStorage]
    Vault -->|MethodChannel| Native[Android CSV dan notifikasi]
  end
  API <-->|HTTPS dan WSS| Gateway
```

FastAPI, collector dan skema PostgreSQL tersedia pada folder `backend/`. Aplikasi bekerja tanpa layanan tersebut dalam simulasi lokal; generator simulasi backend juga tersedia untuk menguji sesi server sebelum firmware terintegrasi. Untuk data asli, firmware menangani inferensi dan aktuator. Collector memiliki tanggung jawab tunggal mencatat telemetri ke PostgreSQL. Web dan mobile dapat membaca sesi yang sama melalui kontrak layanan. Flutter tidak membutuhkan kredensial database, topik MQTT, atau kunci Gemini.

## Peta kode

| Komponen | Lokasi | Tanggung jawab |
|---|---|---|
| `AuraApp` dan `Shell` | [main.dart](../lib/main.dart) | `ProviderScope`, startup, tema, navigasi dan indikator koneksi |
| `auraProvider` | [core/controller.dart](../lib/core/controller.dart) | `ChangeNotifierProvider`, satu controller untuk seluruh aplikasi |
| `AuraController` | [core/controller.dart](../lib/core/controller.dart) | Koneksi, retry, validasi urutan, buffer live, sesi dan riwayat |
| `Reading`, `Session`, `Demo`, `Settings` | [data/models.dart](../lib/data/models.dart) | Parsing V3, pemetaan status, simulasi, CSV, fase napas |
| `Api` | [data/gateway.dart](../lib/data/gateway.dart) | Dio untuk REST dan WebSocket lintas Android/Chrome |
| `Vault` | [data/gateway.dart](../lib/data/gateway.dart) | Konfigurasi, sesi simulasi, cache riwayat server, ekspor CSV dan izin notifikasi |
| `MainActivity` | [MainActivity.kt](../android/app/src/main/kotlin/id/madeinstm/aura_sense/MainActivity.kt) | Menghubungkan Flutter ke pemilih berkas dan notifikasi Android |
| Komponen UI | [core/design.dart](../lib/core/design.dart) | Tema, komponen bersama, aksesibilitas gerak dan Orb dengan CustomPainter |

| Rute | Widget | State lokal |
|---|---|---|
| `/` | [Home](../lib/features/home.dart) | Ringkasan `mood`, `fresh` dan `last` dari controller |
| `/monitor` | [Monitor](../lib/features/monitor.dart) | Jendela waktu 1/5/10 menit, grafik fl_chart, kontrol sesi |
| `/rebalance` | [Rebalance](../lib/features/rebalance.dart) | Stopwatch, timer dan pause saat app masuk latar belakang |
| `/insights` | [Insights](../lib/features/insights.dart) | Filter tanggal. Detail memakai `Navigator.push` dan mengambil sesi saat dibuka |
| Asisten Gemini | [GeminiAssistant](../lib/features/assistant.dart) | Ringkasan, grounding dan pertanyaan; konteks live atau sesi selesai dengan persetujuan |
| Onboarding atau halaman pengaturan | [Setup](../lib/features/settings.dart) | Form lokal, uji URL dan simpan konfigurasi melalui controller |

## Jalur telemetri

```mermaid
sequenceDiagram
  participant UI as Shell / Monitor
  participant C as AuraController
  participant V as Vault
  participant A as Api
  participant F as FastAPI eksternal
  UI->>C: init atau configure
  C->>V: Baca atau simpan Settings
  alt Simulasi
    C->>V: demos()
    loop 1 detik
      C->>C: Demo.next lalu accept
      C-->>UI: notifyListeners
    end
  else Perangkat
    par Restore sesi
      C->>A: history()
      A->>F: GET /v1/sessions
      F-->>C: Daftar termasuk sesi aktif
    and Pembacaan
      C->>A: latest()
      A->>F: GET /v1/telemetry/latest
      F-->>C: Snapshot UTC atau 204
      A->>F: WS /v1/telemetry/live
      loop Pesan masuk
        F-->>C: JSON V3
        C->>C: ingest, Reading.parse, accept
        C-->>UI: notifyListeners
      end
    end
  end
```

- `_generation` membatalkan efek dari konfigurasi lama. `_attempt` memastikan callback socket yang sudah diganti diabaikan. `_historyEpoch` melindungi daftar sesi dari respons lama. `_reset` menutup koneksi dan timer saat sumber berubah.
- `link` menyatakan koneksi klien, `broker` menyatakan status MQTT yang dilaporkan server, dan `stale` menunjukkan umur data di atas 10 detik. Data baru bisa tampil sebagai nilai terkini hanya jika ketiganya mengizinkan.
- Buffer live FIFO memuat 600 sampel. Timestamp sama atau lebih lama diabaikan. Perubahan sumber mengosongkan buffer agar grafik tidak mencampur simulasi dan hardware. Nilai hilang memakai `FlSpot.nullSpot`.
- `Mood` menerjemahkan hasil firmware, dengan kualitas PPG, ketidakpastian BME, handler dan kesegaran data ditampilkan terpisah. Rebalance memakai siklus inhalasi 4 detik dan ekshalasi 6 detik lokal. Perpindahan halaman mengakhiri panduan lokal tanpa menghentikan perekaman sesi.

## Kepemilikan sesi

| Operasi | Simulasi lokal | Perangkat atau simulasi server |
|---|---|---|
| Mulai | `Session` di RAM | `POST /v1/sessions` |
| Telemetri | Append ke sesi aktif dan buffer | Buffer saja. Collector menyimpan pembacaan |
| Selesai | Tulis 12 sesi terakhir ke Vault | `PATCH` kemudian muat ulang riwayat |
| Buka ulang | Baca sesi selesai dari HP | `GET` daftar dan detail server |
| Hapus | Tulis ulang daftar lokal | `DELETE` sesudah konfirmasi |
| Ekspor | `Session.csv()` | Ambil detail lalu `Session.csv()` |

Simulasi berakhir otomatis pada 3.600 sampel. Sesi lokal yang belum selesai tidak bertahan bila proses dihentikan. Riwayat server menyimpan hingga 50 ringkasan sesi selesai dan detail terbaru yang muat dalam anggaran penyimpanan lokal sekitar 1 MiB melalui Flutter Secure Storage. Enam detail terbaru diprioritaskan untuk sinkronisasi otomatis. Cache terisolasi menurut URL, ID perangkat dan token; akses offline berlabel dan penghapusan server menghapus cache terkait. Detail menurunkan perubahan status dari urutan pembacaan. CSV memuat seluruh pembacaan sesi ketika detail lengkap tersedia.

## Titik integrasi

- Jika bentuk API berubah, sesuaikan `Api` dan `Session.fromJson` berdasarkan [kontrak](API.md). Uji ulang [api_test.dart](../test/api_test.dart).
- Jika firmware menambahkan sensor, ubah `Reading.parse`, `value`, `toJson`, kolom CSV, generator `Demo` dan kartu/grafik terkait. Tambahkan uji untuk data kosong dan payload lama.
- Jika menambah fitur yang hanya menyimpan pilihan tampilan, gunakan state lokal widget. Tempatkan state yang harus bertahan lintas tab pada provider.
- `Vault` memakai channel `id.madeinstm.aura_sense/device` dengan metode `save`, `permission` dan `notify`. Ekspor menggunakan `ACTION_CREATE_DOCUMENT`. Notifikasi memakai kanal Android berprioritas rendah dan memerlukan opt-in.
- Asisten Gemini dapat diakses melalui app bar, Insights dan detail sesi. Konteksnya data live server terbaru atau sesi selesai. Setelah persetujuan, klien mengirim ID perangkat, ID sesi untuk konteks sesi, intent dan pertanyaan opsional. Backend menyusun ringkasan agregat yang disampaikan ke Gemini.

## Jalur Trusted Contact

Collector merekam sampel dan memperbarui episode untuk ID perangkat dan sumber yang sama dalam satu transaksi. Loop engine memeriksa deadline dan menulis pekerjaan ke outbox PostgreSQL. Worker Telegram mengklaim pekerjaan terpisah dari ingest serta request API. Callback Telegram memverifikasi chat privat penerima untuk pairing, pencabutan langganan dan acknowledgment. Data perangkat, sesi dan alert berada pada database yang sama.

Flutter mempertahankan stream telemetri V3. Check-in memakai WebSocket `/v1/events/live` dengan fallback REST ketika upgrade WebSocket tidak tersedia. Kartu yang tampil saat aplikasi foreground mengirim receipt ke server. SOS manual, pengaturan kontak, lokasi sekali ambil di Android, dan riwayat memakai REST. Token bot hanya dibaca dari environment backend. [Kontrak API](API.md)
