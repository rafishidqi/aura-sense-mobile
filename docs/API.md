# Kontrak integrasi mobile v1

Dokumen ini menjelaskan kontrak aplikasi Flutter dan backend Stage 4. Implementasi FastAPI terdapat di `backend/`; petunjuk menjalankannya tersedia pada [README backend](../backend/README.md). Integrasi dengan firmware dan broker tim perlu diuji setelah konfigurasi perangkat disepakati.

## Transport dan kepemilikan

- Berikan URL dasar server, misalnya `https://api.contoh.id`. Klien menambahkan `/v1`. Gunakan HTTPS dan WSS dengan sertifikat valid. Hanya debug mengizinkan HTTP/WS pada `localhost`, `127.0.0.1`, dan `10.0.2.2`. Untuk emulator Android, alamat terakhir mengarah ke komputer pengembang.
- Token perangkat diperlukan. Header `Authorization: Bearer <token>` dipakai di REST dan saat membuka WebSocket Android. Chrome menawarkan subprotocol `aura.v1` dan `bearer.<token-base64url-tanpa-padding>`; server mengembalikan `aura.v1`. REST tidak mengikuti pengalihan pada Android. Server memeriksa hak akses perangkat untuk setiap operasi dan sesi. URL dasar tidak boleh berisi kredensial, query atau fragmen.
- Collector berlangganan ke broker, mengabaikan pesan retained, memberi waktu UTC pada penerimaan, memisahkan sumber dan merekam data ke PostgreSQL. HP hanya memulai atau mengakhiri sesi logis. Pengambilan sampel dan kendali aktuator tetap milik firmware. Jangan menambahkan subscriber mobile untuk menulis ulang data.
- Perangkat dan sesi menggunakan ID sepanjang 1–96 karakter yang cocok dengan `^[A-Za-z0-9_][A-Za-z0-9_.-]{0,95}$`. Waktu yang dikirim server harus memiliki zona eksplisit. Aplikasi menampilkan waktu lokal dan mengekspor UTC.

## Operasi yang dipanggil

| Metode | URL dan isi | Hasil sukses |
|---|---|---|
| GET | `/v1/telemetry/latest?device_id=aura-001` | Satu objek V3 atau 204 ketika belum ada sampel |
| WS | `/v1/telemetry/live?device_id=aura-001` | Satu objek JSON per pesan teks, termasuk status koneksi opsional |
| GET | `/v1/sessions?device_id=aura-001` | Array sesi atau `{"items":[...]}`, termasuk sesi aktif |
| POST | `/v1/sessions` dengan `{"device_id":"aura-001","source":"hardware"}` | Satu sesi dengan `ended_at` null |
| PATCH | `/v1/sessions/rec-01` dengan `{"device_id":"aura-001","status":"ended"}` | 200 atau 204, kemudian daftar dimuat ulang |
| GET | `/v1/sessions/rec-01?device_id=aura-001` | Satu sesi dengan seluruh pembacaan dalam `readings` |
| DELETE | `/v1/sessions/rec-01?device_id=aura-001` | 200 atau 204 setelah konfirmasi pengguna |
| POST | `/v1/assistant` dengan `{"device_id":"aura-001","session_id":"rec-01","intent":"summary","consent":true}` atau konteks live | `{"answer":"…"}`, teks tidak kosong |

Server perlu membatasi satu sesi aktif per perangkat, mengembalikan 409 untuk konflik, dan mencegah pencampuran sumber selama satu sesi. Klien mengenali 401/403 untuk masalah token dan 404 untuk sumber yang tidak ditemukan. Belum ada paginasi. Detail diambil lengkap untuk ekspor CSV. Asisten juga menerima `grounding`. Tampilkan label simulasi dan status model dalam ringkasan server. Jangan kirim token perangkat, identitas pribadi atau deret mentah ke model bahasa. Persetujuan berlaku untuk satu permintaan.

Asisten menerima `context: "session"` (default, membutuhkan `session_id` dari sesi selesai) atau `context: "live"` (tanpa `session_id`, maksimum 60 pembacaan terakhir dalam 60 detik dan pembacaan terbaru tidak lebih dari 10 detik). `intent` berupa `summary`, `grounding` atau `question`; intent `question` memerlukan teks `question` maksimum 500 karakter. Semua permintaan membutuhkan `consent: true`. Backend menyusun ringkasan agregat dan memberi 503 jika Gemini belum dikonfigurasi.

## Contoh sesi lengkap

Contoh fiktif ini menunjukkan bentuk pesan. Gunakan waktu baru yang disinkronkan saat menguji stream. Objek pertama di `readings` juga merupakan contoh respons `latest` dan pesan WebSocket.

```json
{
  "session_id": "rec-01",
  "device_id": "aura-001",
  "source": "hardware",
  "model_status": "demo",
  "started_at": "2026-12-23T02:10:00Z",
  "ended_at": "2026-12-23T02:10:02Z",
  "reading_count": 1,
  "readings": [
    {
      "device_id": "aura-001",
      "data_source": "hardware",
      "model_status": "demo",
      "received_at": "2026-12-23T02:10:01Z",
      "finger_contact": true,
      "bpm": 78,
      "spo2": 98,
      "breath_hum": 65.2,
      "bme_temp": 30.5,
      "handler_status": "NORMAL",
      "ai_prediction": "Normal_Active",
      "ai_confidence": null,
      "broker_connected": true
    }
  ]
}
```

## Rincian V3

- Wajib ada `bpm`, `spo2`, `breath_hum` berupa angka dan `finger_contact` berupa boolean. Alias lama `wristband_worn` dan `room_temp` tetap diterima; flag kontak yang berlawanan ditolak. BPM harus nonnegatif. SpO₂ dan kelembapan harus dalam 0–100. Kelembapan napas menunjukkan persentase kelembapan, bukan laju napas. Nilai nol kelembapan bersama suhu nol/kosong ditampilkan sebagai data BME yang belum dapat dipastikan pada sumber hardware.
- Jika kontak hilang atau biometrik bernilai nol, aplikasi mengosongkan nilai terkait dan memutus tren. CSV mempertahankan angka mentah dan flag kontak. Confidence yang valid berada di 0–1. Prediksi yang dikenali adalah `Normal_Active`, `Acute_Panic` dan `Recovery`.
- Handler yang dikenali adalah `NO_CONTACT`, `WARMING_UP`, `NORMAL`, `PENDING_PANIC`, `CONFIRMED_PANIC` dan `DOUBTFUL_PANIC`. Nilai lain dipetakan ke `UNKNOWN`. Tawaran panduan terkait deteksi memerlukan handler terkonfirmasi dan data valid yang masih baru.
- Kirim `data_source` bernilai `hardware` atau `simulation`. Sumber lain berlabel tidak dikenal dan tidak dapat memulai sesi. Kirim `model_status` bernilai `real` hanya bila tim telah memverifikasi model hardware. Default adalah `demo`.
- `received_at` UTC dari backend wajib untuk snapshot REST, stream WebSocket dan riwayat. Identitas perangkat harus cocok dengan konfigurasi. Pesan lama, duplikat, retained, perangkat lain, atau waktu lebih dari 5 detik di masa depan tidak ditambahkan ke grafik.
- Status broker dapat dikirim terpisah sebagai `{"type":"connection","broker_connected":false}`. Setelah lebih dari 10 detik tanpa pembacaan, UI menandai data tertunda. Saat koneksi jaringan terputus, klien mencoba ulang dengan jeda 1, 2, 4, 8, 16, lalu maksimal 30 detik. Buffer menampung 600 pembacaan. Stream disambungkan setelah GET latest berhasil, termasuk respons 204.

Contoh yang dapat dieksekusi tersedia dalam [test/api_test.dart](../test/api_test.dart). Untuk mengubah bentuk request atau respons, edit [gateway.dart](../lib/data/gateway.dart) dan [models.dart](../lib/data/models.dart) serta sesuaikan tesnya.

## Kontak terpercaya dan bantuan

Route berikut memakai bearer yang sama. Kirim `device_id` pada query GET/DELETE atau pada body POST/PATCH. Respons history dan detail menyertakan status tiap bagian dan waktu konfirmasi, tanpa ID chat atau koordinat. Scope pemilik pada MVP mengikuti kredensial perangkat yang ada.

| Metode | Route | Operasi |
|---|---|---|
| GET | `/v1/trusted-contacts` | Daftar kontak dalam `items` |
| POST | `/v1/trusted-contacts/invitations` | Buat undangan dengan `display_name`, `inviter_name`, dan `phone` opsional |
| POST | `/v1/trusted-contacts/{id}/invitation` | Ganti tautan pending |
| PATCH / DELETE | `/v1/trusted-contacts/{id}` | Edit nama/telepon, tetapkan `is_primary: true`, atau cabut |
| POST | `/v1/trusted-contacts/{id}/test` | Minta TEST eksplisit, 202 |
| GET / PATCH | `/v1/escalation/settings` | Preferensi `auto_enabled`, `location_enabled`, `allow_unanswered`, `include_secondary`, `panic_duration_minutes`; respons menyertakan kemampuan dan waktu efektif |
| GET | `/v1/episodes/active` | `{"episode": null}` atau episode aktif dan deadline UTC dari backend |
| POST | `/v1/episodes/{id}/check-in` | `decision` berupa `presented`, `feeling_better`, `canceled`, `help_requested` atau `arm_test` |
| WS | `/v1/events/live` | Event `{"type":"episode","episode":...}` pada perubahan. Auth sama seperti WebSocket telemetri |
| POST | `/v1/alerts` | SOS manual, 202, `contact_ids` opsional atau kontak utama |
| POST | `/v1/alerts/{id}/cancel` | Batalkan bagian yang masih mengantre dan kembalikan status aktual |
| GET | `/v1/alerts` | `items` dan `next_offset`. Default `limit=20`, maksimal 50 |
| GET | `/v1/alerts/{id}` | Detail percobaan pesan dan lokasi, termasuk waktu acknowledgment |
| POST | `/v1/webhooks/telegram` | Update Telegram hanya pada mode webhook dengan header secret, 204 |

POST SOS/TEST memerlukan `confirmed: true` serta `idempotency_key` sepanjang 8–64 karakter alfanumerik, tanda hubung, atau garis bawah. Pakai kembali kunci yang sama untuk percobaan ulang permintaan. Permintaan menerima `include_location: true` dan `location` opsional berisi `latitude`, `longitude`, `accuracy_m`, `captured_at` dan `source: "phone"`. Snapshot tidak valid atau lama dilewati. `help_requested` membawa body SOS di dalam `alert` dan pilihan penerima opsional pada `contact_ids` di luar objek tersebut. `arm_test` memerlukan `test_confirmed: true` pada check-in fixture aktif. Untuk perangkat simulasi biasa, gunakan endpoint TEST kontak. Status delivery yang dapat dikembalikan adalah `queued`, `dispatching`, `api_accepted`, `failed`, `uncertain`, `canceled`, `acknowledged`, dan `simulated`. Pembacaan MQTT pada `/v1/telemetry/live` tetap memakai bentuk V3.

`panic_duration_minutes` menerima bilangan bulat 1–30 atau `null` untuk kembali ke konfigurasi server. `threshold_s` adalah waktu check-in mulai muncul, `checkin_timeout_s` adalah jendela respons, dan `alert_after_s` adalah waktu efektif sampai pengiriman otomatis dapat dimulai. Permintaan manual atau TEST yang telah dikonfirmasi langsung siap diklaim worker.
