# Backend AURA-Sense Stage 4

FastAPI menyediakan endpoint REST dan WebSocket dari Bab 10.5–10.6 `AURA-Sense.md`. PostgreSQL menyimpan telemetri dan sesi untuk Flutter serta dashboard Streamlit. Collector MQTT berjalan di background selama server aktif, termasuk ketika tidak ada klien yang terhubung. Jalankan satu worker API agar hanya satu collector yang menerima telemetri.

## Menjalankan di komputer pengembang (Windows)

Dari folder project, siapkan Python 3.11 atau lebih baru dan Docker Desktop.

```powershell
py -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r backend/requirements.txt
Copy-Item backend/.env.example backend/.env
```

Edit `backend/.env` dan samakan password `AURA_POSTGRES_PASSWORD` dengan password pada `AURA_DATABASE_URL`. Untuk demo lokal, konfigurasi contoh memakai ID `aura-demo` dan token `aura-local-demo`.

```powershell
docker compose --project-name aura-sense-backend --env-file backend/.env -f backend/compose.yaml up -d --wait
.\.venv\Scripts\python.exe -m uvicorn backend.app:create_app --factory --env-file backend/.env --host 127.0.0.1 --port 8000
```

- Dokumentasi interaktif API tersedia di `http://127.0.0.1:8000/docs`.
- PostgreSQL menggunakan port host 5433 dan volume `aura_postgres` khusus project. Database tidak perlu dibuat secara manual. Tabel otomatis dibuat pada startup.
- Konfigurasi SQLite (`sqlite:///backend/demo.sqlite3`) juga dapat digunakan untuk pengujian lokal terbatas ketika PostgreSQL belum tersedia.

## Menghubungkan Flutter di Chrome tanpa firmware

Jalankan Flutter dengan `flutter run -d chrome --web-port=8080`. Pada Onboarding atau Pengaturan, pilih **Perangkat**, isi URL `http://127.0.0.1:8000`, ID `aura-demo`, serta token `aura-local-demo`. Pilih **Tes koneksi API**, lalu simpan. Sumber telemetri akan tampil sebagai simulasi; sesi mulai, selesai, riwayat, detail dan ekspor memakai API dan data PostgreSQL yang sama. Generator berjalan di server setiap detik, sehingga sesi tidak bergantung pada browser yang tetap terbuka.

`AURA_DEMO_DEVICE` dapat dikosongkan untuk menghentikan generator pada startup berikutnya. Simulasi lokal Flutter tetap tersedia melalui pilihan **Simulasi**.

## Collector MQTT dan firmware

Setelah tim menyepakati broker, topik, ID dan payload firmware, isi `AURA_MQTT_HOST`, `AURA_MQTT_PORT`, kredensial, serta `AURA_MQTT_TOPICS` di konfigurasi server. Contoh pemetaan topik (sesuaikan dengan hasil integrasi firmware):

```dotenv
AURA_DEVICE_TOKENS={"aura-001":"token-perangkat-unik","aura-demo":"aura-local-demo"}
AURA_MQTT_TOPICS={"aura/telemetry":{"device_id":"aura-001","data_source":"hardware","model_status":"demo"}}
```

Collector mengabaikan frame retained, frame MQTT bertanda duplikat, dan payload yang tidak valid. Metadata identitas, sumber, status model dan timestamp UTC ditetapkan oleh backend. `model_status=real` hanya boleh dikonfigurasi setelah model hardware diverifikasi. Aliases `wristband_worn` dan `room_temp` diterima. Data mentah tidak digunakan untuk menjalankan kembali inferensi atau menentukan respons aktuator.

## Penyimpanan, akses, dan asisten

- Setiap ID pada `AURA_DEVICE_TOKENS` memiliki token akses. REST dan Android WebSocket memakai `Authorization: Bearer <token>`. Chrome memakai subprotocol `aura.v1` dan `bearer.<token-base64url-tanpa-padding>` pada handshake WebSocket. Backend hanya mengembalikan subprotocol `aura.v1`.
- Session terikat pada ID dan sumber. Hanya satu sesi aktif per perangkat; pembacaan disimpan sekali oleh collector. Detail sesi berisi pembacaan yang sesuai sumber dan waktu sesi. Hapus sesi selesai juga menghapus pembacaan terkait.
- Pembacaan di luar sesi memiliki retensi default tujuh hari, diatur melalui `AURA_UNASSIGNED_RETENTION_DAYS`. Pembacaan sesi dipertahankan sampai sesi dihapus melalui API.
- Konfigurasi Gemini menggunakan `AURA_GEMINI_API_KEY` dan `AURA_GEMINI_MODEL`. Mobile dapat memilih konteks data live terbaru atau sesi selesai, lalu meminta ringkasan, grounding atau memberikan pertanyaan. Persetujuan diperlukan tiap request; backend mengirim ringkasan agregat, status model, sumber dan pertanyaan opsional. Endpoint mengembalikan 503 apabila kunci belum diatur dan 409 bila data live tertunda atau sesi belum tersedia.
- Untuk penggunaan lintas jaringan, tempatkan backend di belakang HTTPS/WSS, gunakan kredensial unik serta pembatasan origin di `AURA_CORS_ORIGINS`. Port database lokal hanya terikat ke loopback. Jangan commit file `backend/.env` atau mencatat header autentikasi dan subprotocol yang mengandung token.

## Trusted Contact dan Telegram

Fitur menggunakan database, autentikasi bearer per perangkat, dan collector yang sama. Startup menambahkan migrasi aditif hingga versi 2, termasuk preferensi durasi panik per perangkat. Untuk menjalankan migrasi sebelum startup pada database yang sama, gunakan:

```powershell
.\.venv\Scripts\python.exe -m backend.migrate --env-file backend/.env
```

1. Isi `TELEGRAM_BOT_TOKEN` dan pastikan `TELEGRAM_BOT_USERNAME=AURASenseAssistantBot`. Simpan token di `backend/.env` atau secret manager backend. Jalankan satu worker Uvicorn untuk collector, engine, pengirim outbox, dan long polling. Pengiriman jaringan berlangsung di task terpisah dari ingest dan request API. PostgreSQL mengunci polling per database.
2. Untuk polling, hapus webhook yang sebelumnya dipasang pada bot. Untuk webhook, gunakan `TELEGRAM_UPDATE_MODE=webhook`, siapkan secret acak minimal 32 karakter, lalu daftarkan URL HTTPS `/v1/webhooks/telegram` dengan `secret_token` yang sama lewat Bot API. Pilih update `message` dan `callback_query`. Jalankan satu mekanisme update untuk bot yang sama. [Telegram Bot API](https://core.telegram.org/bots/api)
3. Di Flutter, buka **Pengaturan → Kontak terpercaya**, buat undangan, dan bagikan secara privat. Penerima membuka chat pribadi bot dan menyetujui permintaan bantuan serta pesan TEST. Kontak pertama menjadi utama. `/stop` mencabut semua langganan bot untuk chat tersebut. Tombol **Uji Telegram** mengirim pesan berlabel TEST setelah dikonfirmasi. Pengiriman selalu memakai pairing, termasuk untuk chat pengujian.
4. Untuk demo check-in, atur `ESCALATION_FIXTURE=true` dan gunakan ID `AURA_DEMO_DEVICE` dari mode **Perangkat** di Flutter. Aktifkan **Check-in simulasi** dan tunggu fase fixture confirmed. Tanpa persetujuan TEST pada check-in itu, hasil timeout hanya tercatat sebagai simulasi. Aksi **Izinkan TEST Telegram** memberi izin satu pengiriman ke kontak utama yang telah terverifikasi. Ulangi dengan **Batal** untuk memeriksa pembatalan. `ESCALATION_DEMO_MODE=true` memblokir pengiriman produksi termasuk SOS pada instance tersebut.

SOS produksi hanya tersedia untuk ID yang dipetakan eksklusif sebagai hardware di `AURA_MQTT_TOPICS`, termasuk ketika sensor atau broker terputus. ID simulasi, campuran, atau belum dipetakan hanya dapat memakai aksi TEST eksplisit. Setelah konfirmasi, SOS manual dan TEST langsung siap diklaim worker. Pembatalan berlaku selama permintaan masih mengantre. Jika permintaan HTTP kehilangan respons, ulangi dengan kunci yang sama atau periksa riwayat. API Telegram menyatakan penerimaan transport, sedangkan tombol **Saya akan membantu** merekam respons penerima. Timeout yang ambigu diberi status tidak diketahui dan tidak dikirim ulang. Worker memulihkan antrean setelah restart dan memeriksa ulang persetujuan, sumber, deadline, dan kontak sebelum klaim pengiriman.

### Prasyarat otomatisasi hardware

Biarkan `ESCALATION_AUTO_ENABLED=false` untuk firmware yang tersedia. Jalur hardware memerlukan broker privat dengan autentikasi, TLS dan ACL publisher per topik, satu pemetaan topik hardware untuk perangkat, `model_status=real`, serta kontrak `quality_contract=inference-v1` yang telah diperiksa tim. Jangan menambahkan metadata tersebut pada collector untuk menutupi keterbatasan firmware. Payload dari firmware yang kelak memenuhi kontrak harus membawa `signal_valid=true`, `bme_ok=true`, `prediction_age_ms` antara 0 dan 2000, `inference_seq` yang naik, dan `inferred_at` berzona waktu dengan jam perangkat tersinkron. Bukti inference harus lebih baru dari sampel sebelumnya. Jeda di atas tiga detik, data lama, kontak hilang, bukti yang tidak valid atau putus broker menghentikan kelayakan otomatis. Sequence yang reset saat firmware reboot tetap diblokir dalam episode lama sampai handler keluar dari confirmed.

Pengguna juga harus mengaktifkan eskalasi. **Durasi panik untuk eskalasi** menerima 1–30 menit per perangkat. Ketika durasi ditentukan pengguna, check-in muncul sebelum batas agar pengguna sempat merespons. Pengiriman memerlukan sampel qualified yang tetap berlanjut hingga seluruh durasi terpenuhi. Mengubah durasi memulai ulang penghitungan dan membatalkan alert otomatis yang masih mengantre. Jika durasi belum diatur, default demo tetap berupa 30 detik sebelum check-in dan 15 detik untuk respons. Pengiriman saat check-in belum tampil memerlukan persetujuan **Izinkan saat aplikasi tidak terbuka**. Kontak tambahan hanya menerima otomatis bila disetujui di pengaturan. Setiap episode memenuhi maksimal satu permintaan otomatis.

### Lokasi dan retensi

Lokasi perlu dua pilihan aktif, pengaturan berbagi dan checkbox pada permintaan manual/TEST. Android meminta izin foreground dan mencoba mengambil satu snapshot selama maksimal enam detik setelah izin tersedia. Server menerima snapshot berumur sampai dua menit dan menghapus koordinat setelah TTL default 24 jam atau saat pengguna mematikan berbagi lokasi. Riwayat API tidak berisi koordinat atau ID chat. Kontak yang dicabut kehilangan ID Telegram dan nomor telepon pada record aktif. Metadata alert, episode, nama kontak tujuan dan status audit dipertahankan pada database yang sama. Undangan kedaluwarsa dipangkas, begitu pula ID update Telegram setelah tujuh hari. Penghapusan koordinat server tidak menghapus salinan yang telah diterima melalui Telegram.

Chrome tetap dapat memakai pengaturan, pengiriman serta riwayat. Snapshot foreground dan pintasan aplikasi telepon tersedia pada Android. Firmware dan dashboard lama menggunakan kontrak telemetri yang sama.

## Pengujian

```powershell
.\.venv\Scripts\python.exe -m pip install pytest
.\.venv\Scripts\python.exe -m pytest backend/tests -q
flutter test
```

Tes Python menggunakan SQLite sementara secara default. Isi `AURA_TEST_DATABASE_URL` dengan URL database PostgreSQL khusus tes untuk menguji migrasi, pemeriksaan scope, locking, dan outbox. Tes memakai broker dan Telegram mock serta data buatan. Verifikasi lapangan perlu mencakup pairing, TEST teks/lokasi dengan izin, acknowledgment, pembatalan, mode offline Android, dan replay melalui broker tim.

Pada verifikasi implementasi, 25 tes backend lulus pada SQLite dan 25 pada PostgreSQL 18 lokal yang terisolasi. Migrasi versi 2 berhasil pada database lokal dengan kontak yang sudah terverifikasi. Flutter lulus 20 tes dan analisis statis. Build APK debug dan web berhasil dengan Flutter 3.35.6. Build melaporkan peringatan versi NDK dari dependensi Flutter dan aset CupertinoIcons pada web. Plugin Kotlin yang sudah dipatok repository diterapkan pada modul Android untuk memperbaiki kompilasi. Pengujian bot nyata, ESP32/broker produksi, dashboard Streamlit secara end-to-end, dan izin lokasi pada HP fisik masih perlu dilakukan. Notifikasi pemulihan opsional TC-11 belum tersedia.
