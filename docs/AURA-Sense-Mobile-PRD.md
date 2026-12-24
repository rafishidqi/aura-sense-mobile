# AURA-Sense Mobile — Product Requirements Document

**Versi:** 1.1 (Penyesuaian integrasi Stage 4)  
**Tim:** Made in STM (MIS) — Samsung Innovation Campus Batch 8  
**Tanggal:** 23 Desember 2026  
**Platform:** Flutter, Android-first dengan preview Chrome  
**Tagline:** Breathe. Pause. Rebalance.

## 1. Ringkasan produk
AURA-Sense Mobile adalah personal wellness companion untuk perangkat AURA-Sense berbasis ESP32, Edge AI dan IoT. Aplikasi menggabungkan antarmuka wellness yang tenang dengan pemantauan teknis yang dapat digunakan saat demonstrasi dan pengujian. Aplikasi menerima telemetri perangkat, menjelaskan status pemantauan dan menampilkan pendamping visual dalam fase rebalance. Streamlit tetap tersedia sebagai dashboard analisis.

Produk mengikuti arah hybrid: Home berfokus pada status dan tindakan sederhana, sementara Monitor menyediakan data lengkap. Aplikasi bukan perangkat diagnosis atau layanan darurat. Seluruh keputusan model, validasi temporal dan aktivasi aktuator tetap menjadi tanggung jawab firmware, termasuk ketika aplikasi atau jaringan tidak tersedia.

## 2. Tujuan dan batasan
- Mengintegrasikan sensor → Edge AI → handler → aktuator + aplikasi mobile untuk demo end-to-end Stage 4.
- Memudahkan pengguna mengetahui koneksi, kualitas sinyal, status pengukuran, dan hasil model tanpa harus membaca dashboard teknis.
- Menyediakan pendamping visual dan riwayat pengukuran yang jujur terhadap keterbatasan prototipe.
- Mempertahankan kompatibilitas dengan payload web versi V3 dan menyediakan mode simulasi.
- Di luar MVP: diagnosis, layanan darurat otomatis, kendali aktuator dari HP, monitoring tanpa kontak jari, mode tidur, akun multiuser, smartwatch dan BLE.

Pengguna utama: pemilik prototipe yang menjalankan sesi pengukuran dengan kontak jari. Pengguna sekunder: tim pengembang/penguji dan juri SIC 8 yang menggunakan mode demo untuk memeriksa integrasi.

## 3. Scope dan prioritas
P0 = wajib untuk MVP Stage 4; P1 = sebelum perluasan penggunaan; P2 = pengembangan lanjutan.

| ID | Prioritas | Fitur / kriteria penerimaan |
|---|---|---|
| FR-01 | P0 | Pengaturan URL FastAPI, ID perangkat dan token akses; status connecting, connected, disconnected. Host, port, topic dan kredensial MQTT dikonfigurasi pada collector backend. |
| FR-02 | P0 | Home: AURA Orb, status terbaru dan ringkasan sensor. Sumber, waktu pembaruan, dan status model demo terlihat. |
| FR-03 | P0 | Monitor: grafik BPM, estimasi SpO₂ dan kelembapan napas terpisah/berunit; prediksi, confidence dan handler sesuai payload. |
| FR-04 | P0 | Mode simulasi lokal dengan Normal_Active, Acute_Panic, Recovery dan skenario tanpa sinyal; label SIMULASI selalu tampak; tidak bercampur dengan hardware. |
| FR-05 | P0 | Rebalance: panduan visual opsional yang dapat dimulai/dihentikan pengguna; tawaran tampil saat CONFIRMED_PANIC; tidak mengirim perintah ke aktuator. |
| FR-06 | P0 | State handling: tanpa kontak, kalibrasi, validasi, status model, pemulihan, status asing dan data stale ditampilkan berbeda. Nilai tidak valid bukan nol fisiologis. |
| FR-07 | P0 | Insights: riwayat dari PostgreSQL, cache lokal terenkripsi untuk akses offline, detail sesi, grafik, ekspor CSV dan hapus sesi. Simulasi lokal dipisahkan dari sesi server. |
| FR-08 | P1 | Gemini Assistant: grounding, ringkasan dan pertanyaan pengguna dengan konteks pemantauan terbaru atau sesi selesai; persetujuan per permintaan; jawaban berbasis konteks wellness. |
| FR-09 | P1 | Notifikasi lokal opt-in untuk status perangkat/episode yang baru diterima; anti-duplikasi; tidak menjanjikan background monitoring. |
| FR-10 | P0 | Backend bersama: collector MQTT, FastAPI, PostgreSQL, history terpusat untuk web/mobile, autentikasi akses, penghapusan dan retensi data. |
| FR-11 | P2 | Pairing QR, notifikasi server, mode multi-perangkat, iOS dan haptik HP opsional. |

## 4. Information architecture & UX
Bottom navigation: Home, Monitor, Rebalance, Insights. Settings/device connection melalui ikon kanan atas; pengaturan memuat URL backend, perangkat, mode sumber, tema serta informasi prototipe. Gemini dapat diakses dari ikon app bar, Insights dan detail sesi sebagai asisten wellness.

| Halaman | Konten wajib dan tindakan utama |
|---|---|
| Onboarding / Devices | Jelaskan kontak jari dan batasan; pilih Perangkat atau Simulasi lokal; isi URL FastAPI, ID perangkat, token akses dan tes koneksi. Broker MQTT dikonfigurasi pada server. |
| Home | AURA Orb, indikator sumber/koneksi, status terakhir, 3 kartu metrik, timestamp, tombol Monitor/Rebalance. |
| Monitor | Grafik live per metrik dengan satuan dan rentang waktu, status finger_contact, model/handler, confidence bila tersedia, mulai/akhiri sesi, ekspor sesi. |
| Rebalance | Orb mengembang/mengecil, label fase, kontrol mulai/jeda/berhenti, pilihan keluar; tidak ada suara mendadak. |
| Insights | Daftar sesi berdasarkan tanggal, durasi, jumlah pembacaan, status/tren dan detail; cache offline berlabel, ekspor CSV, hapus sesi dan akses Asisten Gemini. |
| Settings | URL FastAPI, ID perangkat, token, sumber data, notifikasi (P1), tema, privasi, hapus cache lokal dan versi aplikasi. |

Alur utama: buka aplikasi → pilih hardware → hubungkan backend → mulai sesi dan tempelkan jari → tunggu kalibrasi → tampilkan prediksi/status → bila status perangkat menunjukkan respons aktif, tawarkan Rebalance → akhiri sesi → lihat riwayat. Jika perangkat terputus, tandai pembacaan terakhir sebagai tidak live; firmware tetap bekerja. Mode simulasi dapat dijalankan tanpa hardware.

### Design system
- Visual: minimalis, personal, wellness technology; gunakan Plus Jakarta Sans atau Manrope, ikon garis, sudut membulat dan animasi lembut.
- Palet: #101923 midnight navy, #1E2D3D slate, #477FA1 ocean blue, #9AD6E8 cyan, #B7C3E7 lavender, #EFF5F8 cloud white. Light/dark mode dirancang dengan kontras yang terbaca.
- AURA Orb mengikuti status; warna tidak menjadi satu-satunya indikator. Sertakan label, ikon dan deskripsi teks.
- Hindari alarm yang mengagetkan, efek neon berlebihan, jargon medis yang tidak tervalidasi, dan animasi flashing. Hormati reduced motion serta ukuran teks sistem.
- Rebalance memakai pola visual 4 detik inhalasi dan 6 detik ekshalasi (siklus 10 detik), tanpa fase menahan napas, dapat dihentikan kapan saja. Sinkronisasi fase persis dengan motor memerlukan telemetri fase dan timestamp tambahan.

## 5. Integrasi IoT dan arsitektur teknis
Arsitektur MVP: ESP32 (sensor → ekstraksi fitur → Edge AI → handler → motor getar dan LED RGB) menerbitkan JSON MQTT → broker → collector backend → PostgreSQL. FastAPI menyediakan API history dan WebSocket kepada Flutter serta Streamlit. Flutter memakai URL FastAPI, ID perangkat dan token akses. Collector adalah satu-satunya pencatat telemetri. Streamlit diadaptasi pada lapisan sumber data dan riwayat. Data MQTT dikirim kira-kira tiap detik; koneksi mobile untuk observasi.

Broker web saat ini menggunakan konfigurasi contoh broker.hivemq.com:1883 dan topic aura-sense/ganti-nama-unik/data. Nilai tersebut hanyalah konfigurasi demo; gunakan konfigurasi yang sama dengan ESP32 saat integrasi. Pada data pengguna asli, gunakan broker privat dengan TLS, autentikasi dan ACL topic per perangkat; jangan mengandalkan kerahasiaan nama topic publik.

### Kontrak telemetri V3
| Field | Tipe dan perilaku mobile |
|---|---|
| bpm | Number, wajib. BPM; 0 berarti tidak ada sinyal valid. |
| spo2 | Number, wajib. Estimasi SpO₂ (%); 0 berarti tidak ada sinyal valid. |
| breath_hum | Number, wajib. Kelembapan napas (%); bukan respiratory rate. |
| finger_contact | Boolean, wajib; terima alias wristband_worn untuk kompatibilitas. |
| handler_status | String opsional: NO_CONTACT, WARMING_UP, NORMAL, PENDING_PANIC, CONFIRMED_PANIC, DOUBTFUL_PANIC; lainnya UNKNOWN. |
| ai_prediction | String/null: Normal_Active, Acute_Panic, Recovery. Tampilkan “—” jika kosong/asing. |
| ai_confidence | Number/null; asumsi skala 0–1 sesuai web; tampilkan persen bila valid, bukan probabilitas diagnosis. |
| device_id, data_source | Identitas pada DTO API; device_id wajib sesuai konfigurasi dan data_source hardware/simulation. Sumber asing tidak boleh memulai sesi. |
| bme_temp | Number/null; terima alias room_temp. Opsional, bukan metrik utama. |
| received_at | Timestamp penerimaan backend dalam ISO 8601 UTC, wajib pada snapshot, stream dan detail riwayat. Firmware asli belum mengirim timestamp. |
| model_status | Metadata backend `demo` atau `real` jika model hardware terverifikasi. Nilai default demo. |
| broker_connected | Boolean/null opsional, status collector; tampil terpisah dari kesegaran sensor. |

Contoh payload simulasi (bukan pembacaan nyata):
```json
{
  "device_id": "sim-001",
  "data_source": "simulation",
  "received_at": "2026-12-23T02:10:00Z",
  "model_status": "demo",
  "finger_contact": true,
  "bpm": 78,
  "spo2": 98,
  "breath_hum": 65.2,
  "handler_status": "NORMAL",
  "ai_prediction": "Normal_Active",
  "ai_confidence": null
}
```

### Aturan pengolahan data
- Collector subscribe topik MQTT, abaikan retained message, validasi payload dan tambahkan metadata UTC. Flutter berlangganan WebSocket FastAPI dan menolak identitas perangkat yang tidak sesuai, timestamp tidak sah, serta duplikat.
- Update UI berdasarkan pesan terbaru; jika tidak ada pesan selama lebih dari 10 detik, tampilkan stale + waktu terakhir dan hentikan indikator live. Status koneksi broker berbeda dari status kesegaran sensor.
- Jika kontak jari hilang atau BPM/SpO₂ bernilai 0, kosongkan biometrik terkait dan putuskan tren. Nilai nol kelembapan bersama suhu nol/kosong dapat menunjukkan pembacaan BME280 tidak valid. Handler CONFIRMED_PANIC dapat bertahan saat data tidak valid; tampilkan handler terakhir beserta kualitas dan kesegaran data, serta status motor yang belum dapat dipastikan. Tawaran Rebalance memerlukan sinyal valid dan data fresh.
- Gunakan buffer live maksimal 600 pembacaan. History utama tersimpan di PostgreSQL. Cache lokal melalui Flutter Secure Storage menyimpan salinan sesi selesai dengan batas ukuran, dipisahkan berdasarkan URL server, ID perangkat dan token. Data cache ditandai offline.
- WebSocket reconnect otomatis dengan backoff. Collector mengatur koneksi dan subscription MQTT; Flutter hanya menerima stream dan mengirim operasi sesi logis melalui API.

### Pemetaan status
| Status firmware | Tampilan aplikasi |
|---|---|
| NO_CONTACT | Belum ada kontak jari; instruksi pengukuran. |
| WARMING_UP | Kalibrasi; estimasi sekitar 50 detik sejak kontak stabil, bukan progress terjamin. |
| NORMAL + Normal_Active | Pemantauan aktif; tampilkan hasil model, bukan klaim sehat. |
| PENDING_PANIC | Pola sedang divalidasi firmware (rancangan sekitar 10 detik). |
| CONFIRMED_PANIC | Pola terdeteksi oleh prototipe; tawarkan Rebalance, bukan diagnosis. |
| DOUBTFUL_PANIC | Hasil belum meyakinkan; tetap tampilkan status pemantauan. |
| NORMAL + Recovery | Model menunjukkan fase pemulihan. |
| UNKNOWN / stale / offline | Status belum tersedia atau tidak terkini; nilai lama diberi timestamp. |

## 6. Teknologi dan desain data
- Flutter/Dart; Riverpod, GoRouter, WebSocket, fl_chart, Dio, Flutter Secure Storage untuk konfigurasi dan cache, serta notifikasi lokal Android melalui MethodChannel. Versi paket dipilih setelah uji kompatibilitas SDK.
- Struktur feature-first: core (theme, errors, config), data (MQTT, simulator, DTO, repository, database), features (devices, home, monitor, rebalance, insights, settings). UI mengamati stream repository; simulator dan MQTT memakai kontrak data sama.
- Session: session_id, device_id, source, started_at, ended_at, model_status. Reading: session_id, received_at, field telemetri. Event: session_id, received_at, previous_status, next_status. Pemisahan source wajib.
- Mode model demo merupakan konfigurasi eksplisit dari pengguna/tim; jangan menyebut model real tanpa bukti pelatihan/validasi. Inferensi tetap berada di ESP32.

FastAPI, PostgreSQL dan collector tersedia di folder `backend/`. Endpoint: GET /v1/sessions, POST /v1/sessions, PATCH /v1/sessions/{id}, GET /v1/sessions/{id}, DELETE /v1/sessions/{id}, GET /v1/telemetry/latest, WebSocket /v1/telemetry/live, POST /v1/assistant. Collector menyimpan data secara independen ketika UI ditutup. Backend menyediakan autentikasi akses per perangkat, timestamp UTC, retensi dan sumber data terpisah. API dan skema respons dirinci pada [`docs/API.md`](docs/API.md). Gemini memakai API key server dan ringkasan agregat dari konteks live atau sesi selesai; persetujuan setiap permintaan diperlukan. Riwayat server yang berhasil dimuat dapat diakses offline dari cache. Adaptasi Streamlit dan uji perangkat fisik masih perlu diselesaikan.

## 7. Non-functional requirements
Target berikut merupakan target pengujian MVP, bukan performa yang telah dibuktikan.
- Latensi: setelah payload diterima app, update status/UI ≤2 detik pada jaringan uji stabil; ukur terpisah dari waktu inference dan validasi firmware.
- Stabilitas: 30 menit monitoring sekitar 1 pesan/detik tanpa crash, grafik terkendali dan sesi tersimpan. Catat RAM/CPU, waktu reconnect dan payload yang ditolak.
- Responsivitas: navigasi dan scroll lancar pada Android target; uji perangkat fisik dan ukuran teks yang diperbesar.
- Ketahanan: firmware/aktuator tetap dapat beroperasi tanpa aplikasi, broker atau internet. Mode simulasi dan history yang sudah di-cache tetap tersedia offline; MQTT live dan query baru tidak tersedia tanpa jalur backend/broker.
- Privasi: gunakan data contoh untuk broker publik; persetujuan eksplisit sebelum pengiriman data ke AI, opsi ekspor/hapus sesi, jangan log data pribadi atau kredensial ke console. Penggunaan data nyata mensyaratkan kanal aman dan aturan retensi yang disetujui tim.
- Aksesibilitas: status memiliki teks/ikon, tombol cukup besar, kontras dapat dibaca dan animasi dapat dikurangi. AI tidak memberi diagnosis, tidak mengendalikan hardware, dan tidak menggantikan bantuan medis.
- Batas background: MVP diuji saat aplikasi aktif; pemantauan saat layar mati/OS menghentikan proses bukan jaminan, direncanakan terpisah.

## 8. Acceptance test dan Definition of Done
| ID | Uji | Kriteria lulus |
|---|---|---|
| AT-01 | Simulasi lokal | Semua skenario yang disepakati dapat dipilih; label sumber terlihat dan data tidak tercampur. |
| AT-02 | Publisher fake_esp.py | Collector terhubung ke broker yang sama; Flutter menerima payload dari backend, web dan mobile memperlihatkan status yang konsisten dari pesan yang sama. |
| AT-03 | Hardware ESP32 | Real-time data dari perangkat fisik; status kontak dan nilai cocok dengan payload aktual. Tidak cukup hanya memakai simulasi. |
| AT-04 | Kalibrasi | WARMING_UP terlihat; prediksi kosong selama belum tersedia dan hasil baru muncul sesuai firmware. |
| AT-05 | Handler | Replay status Pending → Confirmed/ Doubtful → Recovery; UI sesuai setiap state, tawaran Rebalance hanya pada status yang sesuai. Jangan menginduksi panik untuk pengujian. |
| AT-06 | Tanpa sinyal/error | Kontak lepas, BPM/SpO₂ 0, field hilang, JSON rusak dan status asing tidak membuat app crash; indikator benar. |
| AT-07 | Koneksi | Putus broker/jaringan; data stale ditandai setelah >10 detik, reconnect pulih tanpa subscriber ganda, perangkat inti tetap bekerja. |
| AT-08 | Riwayat | Sesi selesai dapat dibuka kembali setelah restart; cache offline berlabel dan detail lengkap dapat diekspor; penghapusan server menghapus cache terkait. Data web dan mobile identik untuk sesi yang sama. |
| AT-09 | Rebalance | Siklus 4–6 detik; visual dapat dimulai/jeda/berhenti; aksi panduan hanya mengatur visual aplikasi; sinkronisasi fase motor belum tersedia. |
| AT-10 | Soak test | Monitoring 30 menit; catat latency, error, reconnect dan bukti penyimpanan. |
| AT-11 (P1) | AI dan privasi | Ringkasan, grounding dan pertanyaan dengan konteks live/sesi. Kegagalan API ditangani, label demo terlihat, persetujuan per permintaan, key server. |

MVP dinyatakan selesai bila semua P0 memiliki bukti acceptance test, APK debug/release yang dapat dipasang, README konfigurasi, log bug, dan rekaman demo perangkat nyata serta simulasi yang ditandai. Hasil uji dicatat sebagai Pass/Fail/Blocked dengan bukti, bukan diasumsikan lulus.

## 9. Rencana pengerjaan
- M1 — Foundation: buat project Flutter, theme, routing, model telemetri, simulator dan wireframe empat menu.
- M2 — IoT: collector MQTT, PostgreSQL dan FastAPI, parser, live stream, handler/reconnect, integrasi fake_esp.py kemudian uji ESP32 asli dan adaptasi Streamlit.
- M3 — Experience: Home/Monitor polish, Rebalance, penyimpanan sesi dan CSV, empty/error states.
- M4 — Readiness: uji end-to-end, optimasi, APK dan dokumentasi Stage 4. Tambahkan P1 hanya setelah fungsi wajib stabil.

Dependensi dan keputusan terbuka: broker/port/topic aktual serta kredensial demo; konfirmasi payload pada firmware terbaru; perangkat Android target; kebutuhan sinkronisasi fase motor; kebijakan retensi data; apakah Gemini diperlukan untuk deadline Stage 4. Pemilik tugas dan jadwal spesifik ditetapkan tim.

## 10. Sumber dan status dokumen
- Repository web: https://github.com/Vonhautten/Aura_sense_dashboard (branch main; app.py, data_source.py, llm.py, README.md, .env.example dalam aura_dashboard).
- SIC8_Stage_3_Made in STM (MIS)_AURA-Sense.docx: rancangan kontak jari, Edge AI, handler, integrasi MQTT dan batasan prototipe.
- Study Case Guideline Stage 4 - SIC 8.pdf: integrasi end-to-end, pengujian/optimasi, dokumentasi, readiness, dan LLM opsional.

PRD ini diperbarui mengikuti kontrak firmware dan implementasi Flutter serta backend lokal. Pengujian end-to-end ESP32, adaptasi Streamlit dan Gemini nyata menjadi bagian readiness Stage 4.
