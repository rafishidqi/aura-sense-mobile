# AURA-Sense | Trusted Contact & Automatic Escalation

**Project:** AURA-Sense — Made in STM (MIS) — Samsung Innovation Campus Batch 8  
**Versi:** 1.0 (addendum PRD dan spesifikasi implementasi)  
**Tanggal:** 24 Desember 2026  
**Prioritas:** P1 Stage 4, setelah fungsi inti P0 stabil  
**Target:** Flutter Android + FastAPI + PostgreSQL + Telegram Bot API

## 1. Tujuan dan keputusan produk

Tambahkan mekanisme bantuan sosial saat pengguna membutuhkan pendampingan. AURA-Sense mengenali pola fisiologis, memberikan opsi Rebalance, dan dapat menghubungi kontak terpercaya dengan persetujuan pengguna.

Keputusan yang telah disepakati:

- Gunakan Telegram Bot sebagai satu-satunya kanal pengiriman otomatis pada scope ini. WhatsApp Business Cloud API, SMS, dan panggilan otomatis berada di luar scope.
- Lokasi berasal dari sistem lokasi smartphone melalui Flutter. Tidak perlu modul GPS tambahan pada ESP32. Lokasi opsional dan hanya dibagikan dengan izin eksplisit.
- Backend FastAPI yang sama mengelola kontak, episode, pengingat, pengiriman, serta audit. PostgreSQL yang sama menjadi sumber data web dan mobile.
- Firmware tetap bertanggung jawab atas Edge AI, handler 10 detik, LED dan motor. Panduan Rebalance yang sesuai firmware adalah 4 detik tarik dan 6 detik embus, tanpa fase tahan.
- Pengiriman otomatis merupakan fitur opt-in, dapat dibatalkan, dan tidak menggantikan bantuan profesional atau layanan darurat. Tombol permintaan bantuan manual dapat digunakan tanpa menunggu model atau durasi episode.
- Bot telah dibuat dan diuji oleh pengguna. Username `@AURASenseAssistantBot`. Token valid; pengiriman teks dan lokasi ke chat pengujian telah berhasil. Belum ada bukti integrasi end-to-end dengan FastAPI, Flutter, PostgreSQL atau ESP32 produksi.

Dokumen ini menetapkan scope pengembangan tambahan. Nama route, tabel, DTO dan nilai default demo di bawah merupakan usulan implementasi yang harus diselaraskan dengan kode aktual di repository. Jangan menyatakan fitur sudah selesai sebelum pengujian.

### Dokumen acuan dan prioritas

1. `AURA-Sense-Firmware-Context.md`: perilaku aktual firmware, field MQTT dan batasan validitas.
2. `AURA-Sense-Stage-3-Project.md`: konteks produk, hasil training, evaluasi, dan arsitektur target.
3. `AURA-Sense-Mobile-PRD.md`: kebutuhan mobile P0/P1 dan rancangan UX. Ketentuan 4/4/6 lama harus dikoreksi menjadi 4/6 menurut firmware.
4. Source mobile dan backend yang tersedia di repository saat implementasi. Periksa `docs/API.md` dan `docs/ARCHITECTURE.md` dari proyek Flutter jika masih relevan.
5. Addendum ini: kontrak fitur Trusted Contact. Untuk konflik terkait payload atau mekanisme handler, gunakan source firmware yang aktual; untuk konflik endpoint, pertahankan kompatibilitas klien dan dokumentasikan perubahan.

## 2. Functional requirements

| ID | Prioritas | Kriteria penerimaan |
|---|---|---|
| TC-01 | P1 | Pengguna menambahkan, memberi nama, memilih kontak utama, dan menghapus kontak terpercaya. Status pending, verified, revoked terlihat. |
| TC-02 | P1 | Kontak melakukan pairing dengan invitation link Telegram sekali pakai, mengonfirmasi persetujuan menerima permintaan bantuan, dan dapat berhenti menerima pesan. |
| TC-03 | P1 | Pengguna dapat mengirim pesan uji kepada kontak verified. Pesan diberi label TEST. |
| TC-04 | P1 | Tombol bantuan manual tersedia di Home dan Rebalance, termasuk saat model tidak memiliki prediksi. Tampilkan konfirmasi singkat dan status pengiriman. |
| TC-05 | P1 | Lokasi dibagikan hanya bila pengguna memilihnya dan data lokasi tersedia. Bila tidak, alert tetap berjalan. Waktu dan akurasi lokasi tercatat. |
| TC-06 | P1 | Backend mengidentifikasi episode terkonfirmasi dari telemetri valid, melakukan check-in, dan menawarkan eskalasi sesuai pengaturan. |
| TC-07 | P1 | Pengiriman otomatis hanya berdasarkan opt-in, kontak verified, telemetri segar dengan kualitas terbukti, dan kondisi check-in yang disepakati. Satu eskalasi otomatis per episode. |
| TC-08 | P1 | Pengguna dapat membatalkan alert yang masih menunggu. Kontak dapat menekan tombol konfirmasi bantuan. Status acknowledgment tampil pada mobile. |
| TC-09 | P1 | Alert dan percobaan pengiriman tercatat. Kegagalan dan status tidak diketahui terlihat jelas. |
| TC-10 | P1 | Skenario simulasi memiliki label TEST/SIMULASI dan tidak mengirim pesan ke kontak nyata secara default. Pengiriman test yang nyata memerlukan konfirmasi pada aksi test yang jelas. |
| TC-11 | P2 | Pengiriman status pemulihan setelah alert sebelumnya, jika pengguna mengaktifkan pilihan tersebut. Tidak mengklaim kondisi aman secara medis. |

## 3. Arsitektur dan tanggung jawab

```mermaid
flowchart TD
    ESP["ESP32: sensor, Edge AI, handler, aktuator"] -->|MQTT hardware| Broker["MQTT Broker"]
    Broker --> Collector["Collector: validasi + received_at UTC"]
    Collector --> DB[("PostgreSQL")]
    Collector --> Episode["Episode / Escalation Service"]
    Episode <--> DB
    Flutter["Flutter Android"] <-->|REST / WebSocket / check-in| API["FastAPI"]
    Flutter -->|lokasi opsional dengan consent| API
    API <--> DB
    API -->|manual / test / cancel| Episode
    Episode -->|outbox durable| Worker["Telegram Notification Worker"]
    Worker --> Bot["Telegram Bot API"]
    Bot --> Contact["Trusted Contact"]
    Contact -->|/start, consent, acknowledge, /stop| Bot
    Bot -->|updates / callback| API
    API --> Flutter
    API <--> Web["Streamlit: akses sesuai otorisasi"]
```

- Collector ingest satu kali per pesan, tidak mengandalkan Flutter berjalan untuk pencatatan.
- Backend bertanggung jawab atas durasi episode, jadwal check-in, alert outbox dan audit. Waktu perangkat saat menerima data tidak boleh dianggap sebagai waktu akuisisi presisi karena firmware tidak mengirim timestamp.
- Flutter mengelola persetujuan, pilihan kontak, check-in, tombol bantuan, lokasi dari OS, dan tampilan status. Manual alert meminta backend mengirim, tidak menyimpan atau menggunakan token bot.
- Telegram hanya menjadi transport dan kanal respons. Tidak ada keputusan model atau perintah kendali aktuator yang berasal dari Telegram.
- PostgreSQL dipakai bersama. Tambahkan migrasi ke database yang sudah ada; tidak membuat database khusus Telegram.
- Seluruh logika episode dan worker berjalan terpisah dari request HTTP yang memerlukan respons cepat. Gunakan loop worker/queue yang dapat dipulihkan setelah restart. Untuk MVP, PostgreSQL transactional outbox dan worker terpisah sudah memadai; Redis/Celery opsional jika repository membutuhkannya.
- Jangan menggunakan Telegram sebagai satu-satunya mekanisme bantuan. Saat backend atau internet tidak tersedia, tampilkan kondisi offline dan opsi menghubungi kontak melalui sistem telepon secara manual bila kontak punya nomor dan pengguna memberikannya secara sukarela.

## 4. Setup Telegram yang sudah berhasil

Bot username: `AURASenseAssistantBot`  
Bot URL: https://t.me/AURASenseAssistantBot

Konfigurasi server (`.env.example`, tanpa nilai rahasia):

```dotenv
TELEGRAM_BOT_TOKEN=
TELEGRAM_BOT_USERNAME=AURASenseAssistantBot
TELEGRAM_TEST_CHAT_ID=
TELEGRAM_UPDATE_MODE=polling
TELEGRAM_WEBHOOK_SECRET=
ESCALATION_DEMO_MODE=false
ESCALATION_AUTO_ENABLED=false
```

Isi token dan chat ID pengujian aktual di `.env` lokal atau secret manager backend. Nilainya telah diperoleh oleh pemilik bot. Jangan meminta token melalui chat, mencatat token di log, memasukkan token ke APK/repository, atau membagikan chat ID pengguna kepada pihak ketiga. Tambahkan `.env` ke `.gitignore`. Jangan tampilkan full URL Bot API yang mengandung token pada exception/log. Jika token bocor, rotasi melalui BotFather.

### 4.1 Bot API

Gunakan `python-telegram-bot` (versi kompatibel setelah mengecek dependensi proyek) atau async HTTP client yang sudah dipakai FastAPI. Pisahkan interface transport untuk memudahkan mocking.

| Metode | Fungsi |
|---|---|
| getMe | Pemeriksaan identitas bot saat setup. |
| sendMessage | Pesan permintaan bantuan atau test. |
| sendLocation | Koordinat GPS opsional (lat/lon) dari snapshot yang dipilih. |
| answerCallbackQuery | Respons ketika kontak menekan tombol. |
| getUpdates | Long polling update untuk development. |
| setWebhook | Alternatif production dengan endpoint HTTPS dan secret verifikasi. |

Gunakan satu mekanisme incoming updates per bot. Untuk development mulai dari long polling satu worker. Jangan berjalan bersamaan dengan webhook atau beberapa worker polling. Jika migrasi ke webhook, verifikasi header `X-Telegram-Bot-Api-Secret-Token`, validasi bentuk payload, dan deduplikasi `update_id`. Gunakan timeout jaringan yang terbatas, retry terkontrol dan hormati `retry_after` ketika limit tercapai.

Telegram API mengembalikan status penerimaan/hasil request. Keberhasilan sendMessage **tidak membuktikan penerima telah membaca pesan**. Tombol konfirmasi bantuan adalah sinyal eksplisit dari penerima.

## 5. Registrasi dan persetujuan kontak (pairing)

```mermaid
sequenceDiagram
    participant U as Pengguna Flutter
    participant A as FastAPI
    participant D as PostgreSQL
    participant B as Telegram Bot
    participant C as Kontak terpercaya
    U->>A: Buat invitation (nama kontak, device/account)
    A->>D: Simpan hash token random, expiry, status pending
    A-->>U: Deep link t.me/bot?start=token
    U->>C: Bagikan link
    C->>B: /start token
    B->>A: Chat ID + token
    A->>A: Verifikasi token, private chat, expiry
    B-->>C: Penjelasan jenis alert dan opsi persetujuan
    C->>B: Saya setuju menerima pesan
    B->>A: Callback consent
    A->>D: Consume token atomik, status verified
    A-->>U: Kontak verified
```

- Invitation token random, opaque, sekali pakai dan memiliki expiry. Default desain 15 menit dan dapat diterbitkan ulang. Gunakan token URL-safe yang sesuai batas deep link Telegram; misalnya 32 byte random menjadi 43 karakter base64url. Simpan hash token, bukan token plaintext, setelah pembuatan.
- Verifikasi autentikasi pengguna dan device sebelum membuat link; callback datang dari private chat yang terkait dengan proses pairing. Identitas penerima dikonfirmasi melalui chat ID aktual dari Telegram, bukan username yang diketik pengguna.
- Saat penerima menekan persetujuan, konsumsi token dan buat kontak verified dalam satu transaksi. Cegah replay, konflik token, invite kedaluwarsa, duplikasi untuk account/device yang sama, dan pemakaian chat ID yang tidak berhak.
- Penerima diberi tahu siapa yang mengundangnya menggunakan nama yang disetujui pengguna, mengapa akan menerima alert, dan bahwa lokasi mungkin disertakan jika pengguna mengizinkan. Penerima dapat menolak atau memakai `/stop` untuk revoke. Jika satu kontak terhubung ke beberapa pengguna, jelaskan pilihan revoke atau putus seluruh langganan.
- Jangan menambahkan chat ID sembarang sebagai kontak produksi. `TELEGRAM_TEST_CHAT_ID` hanya untuk development/test dengan persetujuan pemilik chat.
- Pengguna dapat revoke kontak kapan saja. Cek status verified dan consent aktif kembali saat mengirim, termasuk job yang sudah berada di antrean. Penghapusan kontak tidak mengubah data episode medis/sensor.
- MVP dapat memiliki batas 3 kontak verified per akun/device sebagai default produk opsional. Satu kontak dipilih sebagai primary; pengguna menentukan apakah kontak tambahan menerima alert pada episode yang sama. Jangan mengirim ke semua kontak tanpa preferensi yang jelas.

## 6. Deteksi episode dan eskalasi otomatis

### 6.1 Fakta firmware yang memengaruhi fitur

- Stream sekitar 1 Hz; raw field kontak bernama `wristband_worn`, backend dapat menambahkan alias kanonik `finger_contact`.
- Gunakan `handler_status=CONFIRMED_PANIC` sebagai status konfirmasi pola firmware. `ai_prediction=Acute_Panic` saja belum cukup.
- `PENDING_PANIC` berada pada proses validasi firmware sekitar 10 detik. `NORMAL` dengan `ai_prediction=Recovery` mencerminkan prediksi recovery, tanpa klaim kondisi medis aman.
- BPM/SpO₂ 0 berarti PPG tidak valid. `finger_contact=true` saja tidak menjamin kualitas sensor. Firmware dapat mempertahankan confirmed saat sinyal tidak valid, bahkan prediksi lama bisa dipublikasikan saat BME atau inferensi gagal.
- Firmware saat ini tidak memiliki `signal_valid`, `bme_ok`, umur inference, timestamp sensor, atau sequence. `received_at` dari collector menunjukkan kesegaran pesan, tetapi tidak membuktikan kesegaran inferensi.
- Karena itu, automatic escalation **hardware nyata dinonaktifkan secara default sampai tim memverifikasi kualitas inferensi** dan mekanisme safety. Buat rule berbasis metadata validitas yang dapat diuji; metadata tidak diketahui tetap unknown. Rekomendasi revisi firmware adalah menambahkan `signal_valid`, `bme_ok`, `prediction_age_ms` (atau flag inference fresh) dan sequence/version. Jangan membuat collector mengarang nilai tersebut.
- Untuk Stage 4, demonstrasikan auto alert dalam simulation/test dengan fixture yang secara eksplisit menyediakan kualitas valid. Manual alert dengan persetujuan tetap berfungsi untuk hardware saat ini. Tidak mengubah firmware tanpa scope dan pengujian sendiri.

### 6.2 State machine usulan backend

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> MONITORING_EPISODE: fresh dan confirmed
    MONITORING_EPISODE --> CHECK_IN: durasi valid terpenuhi
    CHECK_IN --> RESOLVED: pengguna pilih sudah membaik
    CHECK_IN --> ALERT_QUEUED: pengguna minta bantuan
    CHECK_IN --> ALERT_QUEUED: timeout + semua guard terpenuhi
    MONITORING_EPISODE --> SUSPENDED: kualitas unknown/stale
    CHECK_IN --> SUSPENDED: kualitas unknown/stale
    SUSPENDED --> MONITORING_EPISODE: data qualified kembali
    MONITORING_EPISODE --> RESOLVED: NO_CONTACT atau keluar confirmed
    SUSPENDED --> RESOLVED: NO_CONTACT atau keluar confirmed
    CHECK_IN --> RESOLVED: NO_CONTACT atau keluar confirmed
    ALERT_QUEUED --> CANCELED: dibatalkan sebelum pengiriman
    ALERT_QUEUED --> ALERT_SENT: diterima Bot API
    ALERT_QUEUED --> DELIVERY_FAILED: gagal
    ALERT_SENT --> ACKNOWLEDGED: kontak konfirmasi
    ALERT_SENT --> RESOLVED: episode berakhir
    ACKNOWLEDGED --> RESOLVED: episode berakhir
    DELIVERY_FAILED --> RESOLVED: episode berakhir
```

Diagram menyederhanakan UI. Pisahkan status episode fisiologis, status check-in dan status delivery dalam database. Pengguna tetap dapat meminta bantuan manual meskipun episode berakhir, sensor hilang atau lokasi gagal. `RESOLVED` menandakan pelacakan episode/check-in selesai, bukan kepastian kondisi pengguna.

### 6.3 Parameter untuk development, bukan ambang medis

| Parameter | Default demo |
|---|---|
| Durasi confirmed dengan kualitas valid sebelum check-in | 30 detik, configurable |
| Waktu respons check-in sebelum eskalasi | 15 detik, configurable |
| Telemetri stale | > 10 detik tanpa pesan valid yang baru |
| Batas gap antar pembacaan qualified | Contoh 3 detik untuk stream nominal 1 Hz; gap lebih panjang memutus perhitungan durasi kontinu |
| Cooldown | Satu alert otomatis per episode; batas laju per kontak/device tambahan |
| Automatic hardware alert | Off hingga validasi kualitas firmware dan kesiapan penggunaan nyata selesai |

30/15 detik dipilih untuk demo supaya alur dapat diperlihatkan dengan singkat. Tim perlu menentukan dan mengevaluasi pengaturan untuk penggunaan nyata bersama pihak yang kompeten. Jangan menyimpulkan bahwa durasi tersebut menetapkan tingkat kondisi kesehatan.

### 6.4 Algoritma

1. Collector menolak payload yang rusak dan retained, melakukan validasi identitas/sumber, dan memberi timestamp UTC.
2. Episode dibuat berdasarkan pasangan pemilik + perangkat + sumber, bukan dari UI. Jangan gabungkan hardware dan simulation. Gunakan satu episode aktif per pasangan yang dilindungi constraint/locking transaksi.
3. Hitung durasi kontinu hanya dari sampel qualified: confirmed, contact true, biometrik valid, kualitas inferensi terverifikasi, data segar, sumber diizinkan dan auto consent. Durasi tambahan dihitung dari selisih waktu penerimaan qualified dengan gap terbatas; jangan menambah waktu saat stream berhenti.
4. Setelah threshold terpenuhi, simpan check-in dan deadline di database. Kirim state via WebSocket ke Flutter, tampilkan notifikasi user jika sistem mendukungnya. Jika app tidak aktif, server tidak boleh menganggap check-in telah ditampilkan. Dalam APK yang baru, push notification background perlu infrastruktur dan permission terpisah; jangan mengklaim tersedia otomatis dari WebSocket.
5. Pengguna boleh memilih sudah membaik, minta bantuan sekarang, atau batal. Untuk MVP, jika check-in tidak dapat disampaikan, jangan otomatis mengirim kecuali terdapat pengaturan opt-in yang eksplisit untuk kondisi pengguna tidak dapat merespons/tidak membuka aplikasi serta semua guard hardware terverifikasi. Simulation/test memerlukan konfirmasi test khusus.
6. Saat deadline, re-check consent, kontak, validitas dan kesegaran stream, episode belum berakhir, tidak dibatalkan, dan belum ada alert otomatis pada episode. Buat outbox record atomik dengan idempotency key.
7. Saat data stale atau kualitas unknown sebelum dispatch, suspend check-in/alert otomatis dan reset kontinuitas ketika kembali valid. Jangan mengartikan disconnect atau loss of contact sebagai episode baru yang perlu alert. Jika pengguna sudah meminta bantuan manual, tetap kirim sesuai permintaan, tanpa menegaskan data terkini yang tidak tersedia.
8. Ketika handler keluar confirmed atau contact hilang, hentikan deadline jika belum dikirim. Jika permintaan sudah dikirim, status delivery tetap tercatat. Alert yang sudah disampaikan tidak dapat dijamin ditarik kembali.
9. Restart server harus memulihkan deadline/outbox dari DB. Jangan dispatch auto alert lama ketika bukti kondisi terkini tidak tersedia. Jika timestamp/clock tidak masuk akal, hentikan otomatis dan catat error.

## 7. Lokasi smartphone dan privasi

Gunakan plugin lokasi Flutter yang kompatibel dengan proyek (contoh `geolocator`). Izin foreground diminta secara kontekstual ketika pengguna mengaktifkan berbagi lokasi. Jangan meminta background location untuk MVP. Lokasi background yang kontinu atau tracking live berada di luar scope.

Model snapshot usulan:

```json
{
  "latitude": -6.9000,
  "longitude": 107.6000,
  "accuracy_m": 25.0,
  "captured_at": "2026-12-24T02:00:00Z",
  "source": "phone"
}
```

Koordinat di atas merupakan fixture sintetis. Jangan menggunakan sebagai lokasi pengguna.

- Pisahkan consent kirim alert dari consent berbagi lokasi. Default lokasi off.
- Pada permintaan manual atau check-in yang terlihat di Flutter, coba ambil lokasi saat itu dengan timeout pendek (contoh 5–8 detik). Tidak menahan alert bila layanan lokasi tidak tersedia. Pengguna bisa menolak atau mencabut izin kapan saja.
- Jika automatic alert ditangani backend ketika app tertutup, gunakan snapshot terakhir hanya apabila pengguna pernah mengizinkan penyimpanan/penggunaan tersebut dan snapshot masih memenuhi kebijakan freshness yang disetujui.
- Default desain demo: lokasi lebih tua dari 2 menit tidak dibagikan kecuali pengguna mengizinkan lokasi terakhir secara eksplisit untuk kasus tersebut; jika dibagikan, tampilkan waktu dan ketidakpastian secara jelas. Tolak timestamp tidak wajar, latitude di luar -90..90, longitude di luar -180..180, dan akurasi nonfinite/negatif. Jangan menampilkan lokasi lama sebagai lokasi live.
- Batasi penyimpanan snapshot sesuai kebutuhan alert. Untuk MVP, simpan snapshot terkait alert dengan TTL yang dapat dikonfigurasi (misalnya default demo 24 jam), hapus data koordinat saat expiry/revoke sesuai kebijakan, dan jangan menyimpan riwayat perjalanan kontinu. Catat waktu dan outcome pengiriman tanpa koordinat mentah bila tidak lagi dibutuhkan.
- Jika lokasi tidak tersedia atau izin ditolak, pesan tetap dikirim dengan penjelasan 'Lokasi tidak tersedia'. Jangan menebak lokasi dari IP, kota, SSID atau perangkat.
- Pesan Telegram dapat disalin, diteruskan atau tetap tersimpan di perangkat penerima. Jelaskan keterbatasan penghapusan sebelum consent. Jangan mengirim series BPM/SpO₂, confidence model, rekam medis, atau lokasi tanpa izin.

## 8. UX mobile

### Settings > Trusted Contacts

- Daftar kontak, status Pending/Verified/Revoked, primary, tombol Tambah/Hapus, kirim undangan, resend invitation dan uji koneksi.
- Pilihan automatic escalation dengan penjelasan syarat serta keterbatasan, active/off, mode demo/test, dan pengaturan durasi check-in jika diizinkan.
- Berbagi lokasi off by default, izin OS, status lokasi terakhir, dan opsi revoke.
- Jika backend atau fitur belum siap, tampilkan status yang jujur dan pilihan manual. Jangan menunjukkan toggle aktif bila server menolaknya.

### Home / Rebalance

- Tombol **Minta bantuan** selalu dapat ditemukan. Konfirmasi: penerima dan apakah menyertakan lokasi.
- Check-in: 'Pola yang dipantau masih berlangsung. Apakah kamu ingin menghubungi orang terpercaya?' Aksi: 'Saya sudah lebih baik', 'Hubungi sekarang', 'Batal'. Jangan memakai diagnosis atau copy alarm yang mengagetkan.
- Tampilkan countdown hanya untuk check-in yang benar-benar aktif dengan deadline server, bukan estimasi model. Gunakan state server saat reconnect.
- Setelah user meminta pengiriman, tampilkan queued, API berhasil menerima, gagal/tidak diketahui, atau kontak telah mengonfirmasi. Jangan tampilkan delivered/read dari Telegram bila tidak memiliki bukti.
- Empty state: jika belum ada kontak verified, arahkan ke Trusted Contacts; bila offline, tawarkan panggilan manual jika tersedia.
- Rebalance tetap lokal dengan pola 4–6 detik. SOS tidak mengirim perintah ke ESP32 atau mengubah handler.

### Insights / Alert History

Tampilkan waktu episode, source (hardware/simulation), waktu permintaan bantuan, mode manual/otomatis/test, kontak tujuan dengan masking bila perlu, status dan acknowledgment. Redaksi koordinat sesuai otorisasi dan TTL.

## 9. Format Telegram

Contoh pesan produksi, dengan template teks dan data pilihan pengguna:

> AURA-Sense — Permintaan pendampingan  
> {{display_name}} mungkin membutuhkan dukungan. Mohon hubungi untuk menanyakan kondisinya.  
> Waktu permintaan: {{local_time}}  
> {{location_status}}

Inline button:

- `Saya akan membantu` — callback opaque yang mengacu pada alert tertentu; validasi bahwa chat ID pemanggil merupakan penerima alert yang berhak. Idempotent bila ditekan ulang.
- Link lokasi (opsional, dengan snapshot consent) atau message `sendLocation` terpisah. Jika lokasi dikirim terpisah, catat outcome per bagian agar kegagalan lokasi tidak mengulang pesan teks.

Pada simulation atau test, header wajib `[TEST / SIMULASI]` dengan nama fixture, bukan klaim kejadian nyata. Pengiriman uji hanya ke kontak yang menyetujui test. Jangan memasukkan teks sensitif atau HTML yang berasal dari pengguna tanpa escaping. Jika menggunakan parse_mode, escape sesuai format; plain text lebih sederhana.

## 10. Database migration (usulan)

Tambahkan tabel berikut melalui mekanisme migrasi yang telah digunakan backend. Nama pemilik/device/session merujuk ke tabel existing bila tersedia. Gunakan UUID untuk ID internal, PostgreSQL `BIGINT` untuk Telegram chat ID, dan `timestamptz` untuk waktu UTC.

| Tabel | Field utama |
|---|---|
| trusted_contacts | id, owner_id, device_id bila scope per device, display_name, telegram_chat_id BIGINT nullable saat pending, status, consented_at, revoked_at, is_primary, created_at |
| contact_invitations | id, owner_id, contact_id, token_hash UNIQUE, expires_at, claimed_chat_id, consumed_at, revoked_at, created_at |
| escalation_preferences | owner_id/device_id, auto_enabled (default false), location_enabled (default false), allow_unanswered, threshold_s, checkin_timeout_s, source_mode, updated_at |
| panic_episodes | id, owner_id, device_id, source, opened_at, last_qualified_at, qualified_duration_ms, closed_at, episode_status, checkin_state, checkin_deadline, session_id optional |
| alert_requests | id, owner_id, episode_id optional, device_id, reason (manual/auto/test), state, created_at, canceled_at, requested_by, location_snapshot_id nullable, idempotency_key UNIQUE |
| location_snapshots | id, owner_id, device_id, latitude, longitude, accuracy_m, captured_at, consented_at, expires_at, created_at |
| alert_deliveries (outbox + log) | id, alert_id, contact_id, part (message/location), state, provider_message_id, attempt_count, next_attempt_at, last_error_code, accepted_at, acknowledged_at, created_at, UNIQUE(alert_id, contact_id, part) |
| telegram_updates | update_id BIGINT UNIQUE, processed_at; simpan minimum untuk dedup |

Constraint tambahan:

- Unik kontak aktif per owner/device/chat_id; satu primary per scope. Invites pending tanpa chat ID diizinkan.
- Unique partial index satu episode aktif per owner/device/source.
- Satu alert otomatis per episode, bahkan ketika server restart atau request bersamaan.
- Foreign key, index untuk state outbox dan deadline, row locking ketika claim job. Implementasikan retensi dan hapus/redaksi data berdasarkan aturan pemilik.
- Jika backend belum memiliki skema akun/autentikasi, definisikan otorisasi pemilik berdasar credential device yang sudah ada untuk prototipe. Jangan menyediakan akses anonim atau global default. Pertahankan identitas tenant saat mengembangkan akun penuh.

## 11. API contract usulan FastAPI

Seluruh route berada di `/v1`, gunakan autentikasi dan device/account scoping mengikuti kontrak backend existing. Body JSON, timestamp ISO 8601 UTC; ganti nama field bila diperlukan secara terkoordinasi.

| Method | Endpoint | Fungsi |
|---|---|---|
| GET | /v1/trusted-contacts?device_id=... | Daftar kontak + status minimal. |
| POST | /v1/trusted-contacts/invitations | Buat pending contact + invitation URL & expiry. |
| DELETE | /v1/trusted-contacts/{id} | Revoke kontak dan hentikan antrean tertunda. |
| POST | /v1/trusted-contacts/{id}/test | Kirim pesan TEST setelah konfirmasi, rate-limited. |
| GET | /v1/escalation/settings?device_id=... | Preferensi dan kemampuan yang tersedia. |
| PATCH | /v1/escalation/settings | Set auto/location/allow_unanswered dan preferensi, server validasi capability. |
| GET | /v1/episodes/active?device_id=... | Episode/check-in yang sedang aktif atau null. |
| POST | /v1/episodes/{id}/check-in | Pilihan feeling_better/request_help/cancel. |
| POST | /v1/alerts | Permintaan bantuan manual dengan idempotency key, lokasi opsional. |
| POST | /v1/alerts/{id}/cancel | Batalkan jika belum dispatch; jika sudah, kembalikan status aktual. |
| GET | /v1/alerts?device_id=... | Riwayat permintaan dan pengiriman, paginasi. |
| GET | /v1/alerts/{id} | Detail termasuk acknowledgment dan status delivery. |
| POST | /v1/location/snapshots | Opsional, snapshot dengan persetujuan untuk kasus otomatis. |
| POST | /v1/webhooks/telegram | Incoming update webhook bila mode webhook, verifikasi secret; abaikan jika polling. |

Contoh body manual:

```json
{
  "device_id": "aura-001",
  "episode_id": null,
  "contact_ids": ["example-contact-uuid"],
  "include_location": false,
  "location_snapshot_id": null,
  "idempotency_key": "example-request-uuid"
}
```

`reason` production ditentukan server dari route yang diotorisasi. Jangan mempercayai source atau auto override yang diklaim client. Respons POST normal mengembalikan 202 + alert ID/state queued, tidak mengklaim telah terkirim. Jika tidak ada kontak verified, respons konflik yang mudah dipahami. Contoh respons:

```json
{
  "alert_id": "example-alert-uuid",
  "state": "queued",
  "deliveries": [
    {"contact_id": "example-contact-uuid", "state": "queued"}
  ]
}
```

Integrasi WebSocket: pertahankan `/v1/telemetry/live` existing. Pesan episode/alert dapat memakai stream terpisah `/v1/events/live` atau routing envelope type yang dipahami parser. Jangan mengirim event bentuk baru sebagai reading ke parser lama. Bila menambah route, dokumentasikan dan uji kompatibilitas.

## 12. Delivery strategy dan error handling

- Claim job outbox secara atomik; cek consent, kontak, mode demo/test dan cancellation sebelum dispatch. Gunakan timeout terbatas dan retry backoff untuk kegagalan yang diketahui dapat dicoba ulang. Jangan blocking ingestion MQTT.
- Pada kegagalan permanen seperti kontak memblokir bot atau chat tidak accessible, simpan failed dan beri arahan kepada user untuk memverifikasi ulang kontak. Pada rate limit, ikuti retry_after.
- Timeout setelah request dikirim dapat berarti pesan diterima tetapi respons hilang. Telegram API tidak menyediakan idempotency key custom untuk sendMessage. Catat status uncertain; pilih kebijakan retry konservatif, hindari spam. Idempotency lokal mencegah duplikasi job akibat trigger ganda, tetapi tidak menjamin exactly-once delivery eksternal.
- Pisahkan status queued, dispatching, api_accepted, failed, uncertain, canceled, acknowledged. Hanya callback yang benar-benar diterima dari kontak terotorisasi mengubah acknowledged. Jangan menyebut api_accepted sebagai read/delivered.
- Kalau koneksi putus, backend/Flutter memberi status yang terlihat. Tidak dapat menjamin pesan sampai, kontak aktif atau respons cepat. Jangan menjanjikan layanan emergency monitoring 24/7.

## 13. Acceptance tests

Tes otomatis memakai mock Telegram transport dan database test. Jangan mengirim pesan yang tidak diminta ke kontak nyata.

| ID | Skenario | Expected |
|---|---|---|
| TC-AT01 | Invitation baru, private chat /start, consent | Kontak menjadi verified tanpa input chat ID manual. |
| TC-AT02 | Token expired/replay, group chat atau callback dari chat salah | Ditolak; data kontak tidak terubah. |
| TC-AT03 | Revoke/stop consent | Job yang belum dikirim dibatalkan; contact tidak dapat dipakai kembali tanpa pairing. |
| TC-AT04 | Manual alert saat NO_CONTACT/offline sensor | Bila backend tersedia dan user telah konfirmasi, alert dikirim tanpa klaim live. |
| TC-AT05 | Izin lokasi ditolak / timeout | Teks tetap terkirim; lokasi tidak tersedia. |
| TC-AT06 | Lokasi valid dengan izin | Lokasi aktual snapshot dan waktu/akurasi sesuai; tidak ada data berlebihan. |
| TC-AT07 | Lokasi lama/invalid/future | Dihapus dari delivery atau ditandai jelas jika aturan dan consent mengizinkan snapshot lama. |
| TC-AT08 | PENDING_PANIC / Acute_Panic raw | Tidak ada auto escalation. |
| TC-AT09 | Confirmed fixture berkelanjutan, check-in, consent valid | Countdown demo selesai, satu alert TEST dibuat setelah izin aksi test. |
| TC-AT10 | User pilih sudah membaik/batal | Timer dibatalkan, tidak ada auto send. |
| TC-AT11 | PPG 0, contact hilang, BME unknown, inference stale, retained, gap > batas | Tidak menambah durasi qualified; no auto send. |
| TC-AT12 | Payload hardware firmware sekarang tanpa metadata kualitas inference | Auto tetap off; manual berjalan. |
| TC-AT13 | Duplikat event, race trigger, restart worker | Constraint/outbox menjaga satu alert otomatis per episode; status uncertain pada timeout eksternal. |
| TC-AT14 | Mock 429 / 403 / timeout | Retry terkontrol atau failed/uncertain; tidak crash, token tidak bocor. |
| TC-AT15 | Kontak menekan acknowledge | Status acknowledgment tersimpan dan muncul di Flutter; replay callback idempotent. |
| TC-AT16 | Mode simulation tanpa aksi test eksplisit | Tidak ada pengiriman nyata. |
| TC-AT17 | App ditutup, lokasi tidak tersedia | Tidak mengklaim tracking background. Automatic hardware tetap mengikuti guard dan opt-in no-response yang eksplisit. |
| TC-AT18 | User A akses contact/episode/alert User B | Ditolak. Revoke consent dan expiry snapshot efektif. |

Uji integrasi manual setelah menggunakan bot token lokal:

1. Pair satu kontak test yang setuju, cek verified.
2. Kirim manual TEST tanpa lokasi; cek pesan diterima.
3. Kirim TEST dengan lokasi yang disetujui atau fixture yang jelas ditandai; cek map dan waktu.
4. Tekan acknowledgment; cek status mobile.
5. Replay episode simulation dengan waktu dipercepat. Uji cancel sebelum deadline dan test escalation yang disetujui.
6. Putus network, revoke kontak dan matikan layanan lokasi; periksa error states.
7. Catat hasil, versi kode, serta bukti tanpa token, chat ID pribadi atau lokasi pribadi dalam screenshot publik.

## 14. Urutan implementasi

1. Periksa repository, kontrak autentikasi, telemetry collector, data model dan UI. Jangan menimpa source existing yang sudah berjalan.
2. Tambah migration contacts/invites/preferences/alert/outbox dan mock transport Telegram. Selesaikan pairing serta manual TEST.
3. Tambah UI Trusted Contacts dan permintaan bantuan manual. Hubungkan status queued, accepted, failed dan acknowledgment.
4. Tambah lokasi foreground dengan consent terpisah, dukungan tanpa lokasi, freshness dan TTL.
5. Tambah episode/check-in/escalation server melalui fixture dengan kualitas valid. Auto hardware tetap disabled sesuai batasan firmware.
6. Uji sistem end-to-end, revisi dokumentasi PRD/README/API, dan jalankan seluruh analisis serta test yang tersedia.
7. Jadwalkan pengujian hardware nyata dan review kualitas/fail-safe sebelum mengaktifkan otomatis untuk penggunaan sebenarnya.

### Definition of Done

Source mobile/backend lengkap terintegrasi dengan proyek yang tersedia, migration dapat dijalankan, secret contoh tanpa nilai sebenarnya, pairing bisa dipakai, pesan lokasi opsional dan acknowledgment bekerja pada test yang disetujui, semua tes yang dapat dijalankan memiliki bukti, no regression fungsi P0, seluruh status dan keterbatasan dicatat. UI tidak mengklaim fitur live/auto yang diblokir. Jika repository hanya mobile atau backend belum tersedia, dokumentasikan contract dan gunakan mock/test adapter secara eksplisit; jangan mengklaim integrasi backend produksi selesai.

## 15. Prompt siap pakai untuk coding agent

> Baca seluruh Markdown konteks AURA-Sense dan repository yang tersedia terlebih dahulu, terutama AURA-Sense-Stage-3-Project.md, AURA-Sense-Firmware-Context.md, AURA-Sense-Mobile-PRD.md, dan AURA-Sense-Trusted-Contact-Spec.md. Implementasikan fitur Trusted Contact & Automatic Escalation melalui Telegram Bot pada stack Flutter, FastAPI dan PostgreSQL yang sudah digunakan proyek. Bot @AURASenseAssistantBot sudah dibuat dan pengiriman pesan serta lokasi dasar sudah diuji; akses token dari env backend saja, tanpa hardcoded credentials atau chat ID. Periksa arsitektur existing dan gunakan service/database/API bersama.
>
> Implementasikan migration, pairing invitation sekali pakai dengan persetujuan penerima, Telegram notification worker/outbox, manual help dan test notification, check-in serta auto escalation berbasis episode dan metadata kualitas sensor, konfirmasi bantuan melalui callback, alert history, lokasi foreground opsional dengan consent terpisah, dan error/offline states. Pastikan simulation tidak mengirim ke kontak nyata tanpa aksi test eksplisit. Firmware saat ini belum menjamin freshness inferensi; auto hardware harus default off. Gunakan pattern Rebalance 4/6 detik, jangan mengubah logika Edge AI atau aktuator firmware. Pertahankan kompatibilitas payload MQTT aktual dan route existing. Jangan menambah WhatsApp, GPS fisik, live tracking atau database baru.
>
> Lakukan inspeksi kode, susun rencana perubahan singkat, kemudian kerjakan implementasinya secara bertahap sampai fungsi yang tersedia teruji. Gunakan struktur dan acceptance criteria dokumen, sesuaikan detail route/migration dengan repository, jangan overwrite kode lain. Tulis test unit dan integration dengan mock Telegram terlebih dahulu; pengiriman nyata hanya melalui aksi test yang disetujui. Tambahkan .env.example, README setup, kontrak API, dan laporan perubahan/tes. Jangan klaim pengiriman terbaca, background location, atau integrasi nyata yang belum dibuktikan. Jika backend belum ada atau tidak tersedia, jelaskan batasnya dan buat kontrak serta mock secara eksplisit sesuai scope repository.
