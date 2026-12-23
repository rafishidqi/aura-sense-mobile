# AURA-Sense — Firmware Context & Integration Contract

**Project:** AURA-Sense · Made in STM (MIS) · Samsung Innovation Campus Batch 8  
**Platform:** ESP32 / Arduino C++ / Edge Impulse  
**Tujuan dokumen:** konteks teknis untuk coding agent yang mengembangkan Flutter, FastAPI, PostgreSQL, collector MQTT, dan dashboard Streamlit.  
**Tanggal:** 23 Desember 2026  
**Sumber utama:** `AURA_Sense_Final(2).rar`, diperiksa langsung dari source code.

> Status: dokumentasi berdasarkan pemeriksaan statis source firmware. Firmware tidak diubah, dikompilasi, di-flash, atau diuji pada ESP32 dalam pekerjaan ini. Contoh MQTT di bawah adalah fixture buatan sesuai format yang diproduksi source, bukan rekaman sensor nyata.

## 1. Instruksi utama untuk coding agent

- Jadikan kontrak MQTT dan perilaku aktual pada dokumen ini sebagai acuan integrasi firmware yang terlampir. Gunakan `AURA-Sense.md` untuk konteks produk, hasil training dan pengujian, serta PRD dan source Flutter untuk kebutuhan antarmuka.
- Firmware memiliki tanggung jawab atas akuisisi sensor, inferensi, temporal handler dan kontrol motor/LED. Backend dan aplikasi menjadi lapisan pemantauan, history, visualisasi dan asisten.
- Pertahankan kompatibilitas dengan nama field asli, terutama `wristband_worn` dan `room_temp`, serta pembedaan prediksi mentah dengan status handler.
- Gunakan siklus Rebalance **4 detik inhalasi + 6 detik ekshalasi**, total 10 detik, tanpa fase menahan napas. Ini memperbarui ketentuan 4/4/6 pada PRD dan source mobile sebelumnya.
- Model yang disertakan bernama `URA-Sense_DEMO_inferencing`. Nama tersebut perlu diperhatikan saat menentukan status model. Tidak ada field versi atau status model pada payload firmware. Verifikasi artefak yang benar-benar di-flash sebelum mengaitkannya dengan hasil evaluasi Stage 3.
- Implementasi FastAPI, collector dan PostgreSQL tersedia dalam `backend/`. Konfigurasi broker aktual, integrasi ESP32, dan migrasi Streamlit masih perlu diuji. Firmware menyediakan publisher MQTT dan portal WiFi lokal.
- AURA-Sense merupakan prototipe pendamping. Status klasifikasi dan confidence tidak boleh diartikan sebagai diagnosis klinis atau jaminan keselamatan pengguna.

## 2. Referensi file dan identitas versi

Struktur penting setelah ekstraksi archive:

```text
AURA_Sense_Final/
├── AURA_Sense_Final.ino
├── AuraConfig.h
├── AuraWebPortal.h
└── URA-Sense_DEMO_inferencing/
    ├── library.properties
    └── src/
        ├── URA-Sense_DEMO_inferencing.h
        ├── model-parameters/
        │   ├── model_metadata.h
        │   └── model_variables.h
        ├── tflite-model/
        │   ├── tflite_learn_1187503_3_compiled.h
        │   └── tflite_learn_1187503_3_compiled.cpp
        └── edge-impulse-sdk/
```

| File / bagian | Fungsi |
|---|---|
| `AURA_Sense_Final.ino:92–113` | Reset buffer dan inferensi ketika kontak hilang. |
| `AURA_Sense_Final.ino:116–210` | Akuisisi PPG, validasi sinyal, BME280 dan delta kelembapan. |
| `AURA_Sense_Final.ino:213–374` | Slope BPM, temporal handler, ekstraksi fitur dan inferensi model. |
| `AURA_Sense_Final.ino:380–423` | LED dan motor getar. |
| `AURA_Sense_Final.ino:430–492` | Mapping status dan publish MQTT. |
| `AURA_Sense_Final.ino:497–579` | Serial command, setup, loop dan WiFi. |
| `AuraConfig.h` | Pin, timing, parameter sensor, konfigurasi jaringan persisten dan PWM. |
| `AuraWebPortal.h:248–345` | SoftAP captive portal, API konfigurasi WiFi, reboot. |
| `model_metadata.h:88–139` | Metadata model, input shape, interval, kuantisasi. |
| `model_variables.h:50–91` | Label model, konfigurasi raw data, model EON yang dikompilasi. |

Identitas source untuk pencocokan versi:

| Artefak | SHA-256 |
|---|---|
| Archive RAR yang diterima | `c915c86bc92f8a53abd83ee688c1491611168e7f901d3cf61e618c0f3a328f51` |
| Sketch utama | `81fe56a8bc28f66945653c6a411164a173a058534fd588041923c2befadde0d0` |
| AuraConfig.h | `aee7fcb63211f133eed4b4ca99ebfe15a15efc8c471c59adb9d4dc8ea1f228c2` |
| AuraWebPortal.h | `a6dc330a2c7fc417bb39dbf6bea6a4b1e2cdd6d7fd71ffad6ca6759fdcc65e5c` |

## 3. Hardware dan runtime

| Komponen | Implementasi aktual |
|---|---|
| ESP32 | Arduino core. Kode PWM memiliki cabang Arduino-ESP32 major version >= 3 dan versi sebelumnya. Versi core yang dipakai di perangkat belum diketahui. |
| MAX30102 | Library `MAX30105.h` + `spo2_algorithm.h`. I2C SDA GPIO21, SCL GPIO22. |
| BME280 | `Adafruit_BME280.h`. Bus I2C sama; mencoba alamat 0x76 lalu 0x77. |
| Motor getar | GPIO25, PWM 2 kHz, 8-bit (0–255), driver motor sesuai rangkaian. |
| RGB LED | Red GPIO26, Green GPIO27, Blue GPIO14, PWM 5 kHz, 8-bit; common cathode karena `RGB_COMMON_ANODE=false`. |
| OLED | Ada komentar dan konstanta `OLED_REFRESH_MS=150` di konfigurasi, tetapi sketch ini tidak menginisialisasi OLED atau memperbarui layarnya. Portal dipanggil dengan `oledOk=false`; tidak ada field OLED pada status API. |
| Serial | 115200 baud. `W/w` menghapus kredensial WiFi dan reboot; `H/h` menampilkan bantuan. |

Library yang digunakan secara langsung adalah Arduino Wire, WiFi, Preferences, WebServer, DNSServer, PubSubClient, MAX30105 dan algoritma SpO₂ SparkFun, Adafruit BME280, serta library Edge Impulse yang disertakan. Siapkan dependensi sesuai source saat membangun firmware; tidak ditemukan manifest versi yang lengkap untuk library eksternal.

### 3.1 Timing

| Aktivitas | Interval / parameter |
|---|---|
| MAX30102 | Setup `ppg.setup(31, 4, 2, 100, 411, 4096)` (brightness, averaging, LED mode, sample rate setting, pulse width, ADC range). |
| Ring buffer PPG | 100 sampel red + IR; hitung ulang BPM/SpO₂ setelah 25 sampel baru saat buffer penuh. |
| BME280 | Poll setiap 100 ms (target 10 Hz). |
| Feature + inference | Setiap 1.000 ms (target 1 Hz). |
| MQTT | Publish setiap 1.000 ms jika terkoneksi. |
| MQTT reconnect | Percobaan setiap minimal 5.000 ms ketika WiFi tersambung. |
| WiFi startup | Menunggu koneksi maksimal 12.000 ms sebelum SoftAP. |
| Loop | Serial → portal → PPG → BME jika waktunya → PPG → feature/inference jika waktunya → aktuator → MQTT → delay 2 ms. |

Interval merupakan target penjadwalan dengan `millis()`, bukan jaminan tepat waktu. Koneksi jaringan dan scan WiFi sinkron dapat menahan loop. Firmware tidak menyimpan antrean sampel MQTT untuk replay ketika offline.

## 4. Akuisisi data dan validitas

### 4.1 Kontak ujung jari dan PPG

- IR < 50.000 berarti tidak ada kontak yang terdeteksi. Kontak baru mengubah status menjadi `WARMING_UP`.
- Jika tidak ada sampel PPG baru selama lebih dari 1.200 ms, kontak aktif juga dianggap hilang.
- `isSignalValid()` mensyaratkan sensor berhasil diinisialisasi, kontak aktif, buffer penuh, sampel PPG tidak lebih tua dari 1.200 ms, hasil kalkulasi tidak lebih tua dari 2.500 ms, flag valid BPM dan SpO₂ aktif, BPM > 25 dan < 230, serta SpO₂ > 50 dan <= 100.
- Jika kontak hilang, ring buffer PPG, histori BPM, window model, prediksi dan hit/pending handler direset; motor berhenti dan handler menjadi `NO_CONTACT`. Buffer kelembapan BME280 tidak direset oleh fungsi reset inferensi.
- Kontak dapat bernilai true saat hasil PPG belum valid. Jangan menganggap `wristband_worn=true` sebagai jaminan BPM/SpO₂ valid.

Batas angka tersebut adalah syarat internal firmware untuk menolak sinyal. Jangan menggunakan batas tersebut sebagai rentang kesehatan klinis.

### 4.2 BME280

Read kelembapan dan suhu bersamaan. `bmeOK=true` jika kelembapan finite pada 0–100 dan suhu finite. Kelembapan disimpan dalam ring buffer 50 sampel. Jika pembacaan gagal, flag `bmeOK=false`; kode mempertahankan nilai terakhir dalam variabel tetapi mengirim angka 0 untuk humidity dan temperature pada payload MQTT.

`breath_hum` adalah kelembapan relatif udara sekitar embusan napas. Firmware tidak menghitung frekuensi napas (breaths/min), CO₂, atau volume napas.

## 5. Model Edge AI dan feature extraction

Metadata library aktual:

| Parameter | Nilai pada source |
|---|---|
| Library name | `URA-Sense_DEMO_inferencing` |
| Library version | 1.0.1 |
| Project name / ID / deployment version | URA-Sense DEMO / 1187503 / 1 |
| Learning block | TFLite compiled/EON, INT8 input dan output, quantization enabled. |
| Input | 20 sampel × 4 channel = 80 nilai, interval 1.000 ms, 1 Hz. |
| Labels (urutan model) | `Acute_Panic`, `Normal_Active`, `Recovery`. |
| Threshold metadata | 0,6. |
| Normalisasi | Scaling dilakukan oleh firmware sebelum memanggil classifier; konfigurasi DSP Raw Data scale 1.0. |

Urutan channel setiap frame wajib mengikuti source berikut:

| Channel | Nilai | Skala normalisasi |
|---|---|---|
| 0 | BPM terkini | `BPM / 200.0` |
| 1 | SpO₂ terkini | `SpO2 / 100.0` |
| 2 | BPM(t) − BPM(t−30 detik) | `bpmDelta / 50.0` |
| 3 | max − min kelembapan selama sekitar 5 detik | `breathDelta / 30.0` |

BPM history memakai 31 posisi untuk selisih 30 langkah fitur. Humidity history memakai hingga 50 pembacaan BME valid. Window EI digeser satu frame setiap langkah. Jika kontak, PPG, atau BME tidak valid, fungsi feature kembali lebih awal dan tidak menambahkan sampel. Karena itu pada kondisi pembacaan terputus, selisih histori merupakan 30 langkah yang diterima dan tidak selalu tepat 30 detik waktu nyata.

### 5.1 Warm-up dan keluaran prediksi

1. Firmware mengumpulkan 31 pembacaan BPM valid (1 Hz) agar dapat menghitung delta. Selama 30 pembacaan pertama, `WARMING_UP`.
2. Window 20 sampel fitur kemudian diisi. Implementasi menaikkan `eiSamples` dan langsung return ketika window sebelumnya belum penuh.
3. Inferensi pertama dijalankan pada langkah fitur valid berikutnya setelah terisi 20 frame, sekitar 51 langkah fitur valid sejak langkah pertama (sekitar 50 detik elapsed). Akuisisi PPG awal dan gap dapat menambah waktu. Jangan menampilkan countdown warm-up sebagai waktu yang dijamin.
4. `run_classifier()` menghasilkan probabilitas kelas. Firmware memilih argmax, menyimpan label dan nilai confidence, lalu menjalankan temporal handler. Nilai 60% dipakai handler saat memulai atau menghitung hit kandidat Acute_Panic; prediksi argmax yang confidence-nya di bawah 60% tetap dapat muncul di telemetri.
5. Jika classifier error, fungsi mencetak error dan kembali tanpa menghapus prediksi terakhir. Tidak ada flag error inferensi dalam payload.

Model yang terpasang tidak otomatis terbukti sama dengan model yang dievaluasi dalam laporan. Laporan Stage 3 menyatakan akurasi validasi 93,4% dan testing 82,74%; angka tersebut merupakan hasil yang dilaporkan, bukan pengukuran baru terhadap binary atau library archive ini.

## 6. Temporal handler dan state machine

Handler memiliki enam state internal dan memublikasikan string uppercase dalam MQTT.

| State internal | handler_status MQTT | Arti / respons |
|---|---|---|
| STATE_NO_CONTACT | `NO_CONTACT` | Tidak ada kontak. Motor 0; LED mati, atau biru/cyan bila portal aktif. |
| STATE_WARMING_UP | `WARMING_UP` | Menunggu data valid dan window model. Motor 0, LED kuning. |
| STATE_MONITORING | `NORMAL` | Monitoring. Motor 0; LED biru berdenyut jika argmax Recovery, selain itu hijau. |
| STATE_PENDING_PANIC | `PENDING_PANIC` | Kandidat sedang divalidasi 10 detik. Motor 0; LED kuning. |
| STATE_CONFIRMED_PANIC | `CONFIRMED_PANIC` | Handler mengonfirmasi pola; motor panduan 4–6, LED merah intensitas tinggi/rendah setiap 500 ms. |
| STATE_DOUBTFUL_PANIC | `DOUBTFUL_PANIC` | Konsistensi cukup, slope tidak memenuhi. Motor 0; LED kuning. |

Nilai fallback `UNKNOWN` tersedia dari mapping. Recovery hanya label prediksi, sehingga biasanya `handler_status=NORMAL` dan `ai_prediction=Recovery`. Tidak ada state handler khusus `RECOVERY`.

```mermaid
stateDiagram-v2
    [*] --> NO_CONTACT
    NO_CONTACT --> WARMING_UP: Kontak IR
    WARMING_UP --> NORMAL: Historis dan window siap
    NORMAL --> PENDING_PANIC: Acute_Panic dan confidence >= 0.60
    PENDING_PANIC --> CONFIRMED_PANIC: 10 s; konsistensi >= 0.60; slope >= 0.10
    PENDING_PANIC --> DOUBTFUL_PANIC: konsistensi cukup; slope kurang
    PENDING_PANIC --> NORMAL: konsistensi kurang atau sinyal tidak valid
    DOUBTFUL_PANIC --> NORMAL: Prediksi bukan Acute_Panic
    CONFIRMED_PANIC --> NORMAL: 3 prediksi Normal_Active atau Recovery berurutan
    WARMING_UP --> NO_CONTACT: Kontak hilang
    NORMAL --> NO_CONTACT: Kontak hilang
    PENDING_PANIC --> NO_CONTACT: Kontak hilang
    DOUBTFUL_PANIC --> NO_CONTACT: Kontak hilang
    CONFIRMED_PANIC --> NO_CONTACT: Kontak hilang
```

### 6.1 Validasi kandidat

- Mulai pending pada prediksi Acute_Panic dengan confidence >= 0,60. Sampel pemicu dimasukkan sebagai hit pertama pada t=0.
- Simpan maksimum 15 pasangan waktu relatif (detik) dan BPM selama pending. Hit bertambah hanya jika label Acute_Panic dengan confidence >= 0,60.
- Setelah elapsed >= 10.000 ms, hitung konsistensi `pendingPanicHits / pendingSamples` serta slope regresi linear dari BPM terhadap detik.
- Bila konsistensi >= 0,60 **dan** slope >= +0,10 BPM/detik, masuk confirmed dan simpan waktu mulai panduan.
- Bila konsistensi >= 0,60 tetapi slope kurang, masuk doubtful. Jika konsistensi kurang, kembali monitoring. Tidak ada pembatalan otomatis karena satu prediksi berbeda.
- Doubtful bertahan selama label argmax tetap Acute_Panic, bahkan ketika confidence turun. Jika label lain muncul, kembali monitoring.
- Confirmed berakhir setelah tiga hasil inferensi berurutan dengan label Normal_Active atau Recovery. Tidak ada syarat confidence minimum untuk tiga label keluar tersebut. Kontak hilang juga langsung mereset status.

### 6.2 Perilaku saat kualitas data turun

Pembedaan ini penting untuk tampilan dan evaluasi integrasi.

- Brief invalid PPG atau BME saat pending membatalkan pending menjadi monitoring tanpa menghapus seluruh riwayat.
- Saat confirmed, fungsi feature kembali lebih awal bila input tidak valid. Jika kontak fisik masih true, kode **tidak langsung membatalkan confirmed**. Motor tetap mengikuti state terakhir sampai kondisi keluar terpenuhi atau kontak terdeteksi hilang. Ini merupakan temuan audit source yang perlu ditinjau oleh tim firmware.
- Saat classifier error atau BME tidak valid, prediksi sebelumnya tidak otomatis dihapus. MQTT menguji validitas PPG dan `hasPrediction` serta status warm-up, tetapi tidak menguji `bmeOK` saat menentukan apakah label/confidence dikirim. Karena itu label yang masih terlihat dapat merupakan hasil inferensi sebelumnya.
- Aplikasi perlu memperlakukan ketersediaan data dan status handler sebagai dua hal terpisah. Jangan mengubah state firmware di client atau menyimpulkan pemantauan valid hanya dari `NORMAL`.

## 7. Aktuator dan revisi Rebalance

Saat `STATE_CONFIRMED_PANIC`, `updateActuators()` menggunakan

```cpp
uint32_t breathPhase = (now - panicGuideStartMs) % 10000;
if (breathPhase < 4000) {
  duty = map(breathPhase, 0, 4000, 65, 210);
} else {
  duty = map(breathPhase, 4000, 10000, 210, 0);
}
```

| Fase | Waktu dalam siklus | PWM target |
|---|---|---|
| Tarik napas / Inhale | 0–3.999 ms | Naik dari 65 menuju 210 |
| Embuskan / Exhale | 4.000–9.999 ms | Turun dari 210 menuju 0 |

Tidak ada fase tahan napas. Nilai PWM merupakan perintah digital, bukan intensitas getaran terukur. Di luar state confirmed motor diset 0.

Untuk Flutter, gunakan elapsed monotonic modulo 10.000 ms. Pada fase inhale progress visual naik dari 0 hingga 1 selama 4 detik; pada exhale turun dari 1 hingga 0 selama 6 detik. Sesuaikan hitung siklus, countdown, label dan tes. Panduan lokal dapat dimulai, dijeda, atau dihentikan pengguna; aksi tersebut tidak mengubah motor fisik. Firmware tidak mengirim `panicGuideStartMs`, fase, elapsed, atau perintah motor. Jadi aplikasi tidak dapat mengetahui sinkronisasi fase yang presisi berdasarkan MQTT saat ini.

## 8. Kontrak MQTT asli — prioritas integrasi tertinggi

### 8.1 Transport

| Parameter | Firmware saat ini |
|---|---|
| Broker default | `broker.hivemq.com` |
| Port default | 1883 |
| Topic default | `aura-sense/ganti-nama-unik/data` |
| ID perangkat default | `aura-001` |
| MQTT Client ID | deviceId + "-" + 32-bit bagian ESP eFuse MAC dalam heksadesimal. |
| Transport | PubSubClient melalui WiFiClient TCP; tidak TLS dan tidak mengirim username/password. |
| Publish | `mqtt.publish(netCfg.mqttTopic.c_str(), payload, false)` (QoS 0, retain false). |
| Buffer | MQTT 512 byte saat startup berhasil terhubung WiFi; JSON dibangun dengan buffer char 384 byte. |
| Subscription / command | Tidak tersedia. Firmware hanya publisher telemetri. |

Nilai default berasal dari `loadNetConfig()`. Gunakan broker/topic yang benar-benar tersimpan pada perangkat saat integrasi. Broker publik dan topic contoh hanya layak untuk data demo. Untuk real data, pengembangan berikutnya harus mengamankan MQTT dengan broker privat, TLS dan kontrol akses. Jangan mengirim kredensial, SSID, atau data pribadi dalam telemetri.

### 8.2 Exact payload dari firmware

Berikut fixture sintetis dengan **seluruh 14 key yang benar-benar diformat** oleh `snprintf()` pada `stepMqtt()`.

```json
{
  "device_id": "aura-001",
  "mode": "active",
  "data_source": "hardware",
  "bpm": 78.0,
  "spo2": 98.0,
  "breath_hum": 65.20,
  "room_temp": 30.50,
  "room_hum": 65.20,
  "distance_cm": 0.0,
  "distance_status": "CONTACT",
  "wristband_worn": true,
  "ai_prediction": "Normal_Active",
  "ai_confidence": 0.93,
  "handler_status": "NORMAL"
}
```

| Field asli | Tipe JSON | Semantik aktual / aturan consumer |
|---|---|---|
| `device_id` | string | ID yang tersimpan di Preferences, default aura-001. Tidak otomatis unik antarperangkat. |
| `mode` | string | Selalu active. Tidak ada mode sleep di sketch ini. |
| `data_source` | string | Selalu hardware. Ini menyatakan asal telemetry ESP32, tidak memvalidasi model. |
| `bpm` | number | BPM asli dengan satu desimal. 0 jika PPG invalid atau tidak ada kontak. |
| `spo2` | number | Estimasi SpO₂ (%) satu desimal. 0 jika PPG invalid atau tidak ada kontak. |
| `breath_hum` | number | RH BME280, dua desimal. 0 jika bmeOK false; nol juga mungkin secara matematis sehingga kualitas tidak sepenuhnya dapat diketahui dari angka saja. |
| `room_temp` | number | Suhu BME280 dalam °C, dua desimal; 0 saat BME invalid. |
| `room_hum` | number | Duplikat nilai breath_hum dari BME280 yang sama. Jangan perlakukan sebagai sensor ruangan independen. |
| `distance_cm` | number | Selalu 0.0 sebagai placeholder kompatibilitas. Tidak ada sensor jarak aktif. |
| `distance_status` | string | CONTACT atau NO_CONTACT, berasal dari flag contact PPG. |
| `wristband_worn` | boolean | Alias historis untuk kontak ujung jari. Tidak membuktikan gelang dipakai. |
| `ai_prediction` | string atau null | Salah satu dari tiga label model; null jika PPG invalid, belum ada hasil atau warm-up. |
| `ai_confidence` | number atau null | Nilai argmax 0–1, diformat dua desimal; null dalam kondisi yang sama dengan prediction. Jangan menganggap sebagai probabilitas diagnosis. |
| `handler_status` | string | Status handler sesuai Bab 6. |

Field berikut **tidak dikirim** oleh firmware: `finger_contact`, `bme_temp`, `received_at`, `timestamp`, `session_id`, `sequence_id`, `model_status`, `bpm_delta`, `breath_hum_delta`, `signal_valid`, `bme_ok`, `motor_pwm`, `breath_phase`, atau `broker_connected`. Delta hanya dipakai dan dicetak secara lokal pada ESP32.

### 8.3 Contoh tanpa kontak

```json
{
  "device_id": "aura-001",
  "mode": "active",
  "data_source": "hardware",
  "bpm": 0.0,
  "spo2": 0.0,
  "breath_hum": 63.10,
  "room_temp": 29.80,
  "room_hum": 63.10,
  "distance_cm": 0.0,
  "distance_status": "NO_CONTACT",
  "wristband_worn": false,
  "ai_prediction": null,
  "ai_confidence": null,
  "handler_status": "NO_CONTACT"
}
```

Catatan: kelembapan dapat tetap terukur ketika jari diangkat. Saat warm-up, kontak bisa true dan BPM/SpO₂ sudah nonzero, tetapi prediction dan confidence masih null. Saat invalid dengan kontak terdeteksi, BPM/SpO₂ tetap 0 dan handler dapat berstatus NORMAL, WARMING_UP, CONFIRMED_PANIC, atau DOUBTFUL_PANIC sesuai state terakhir. Jangan memaksakan seluruh payload invalid menjadi NO_CONTACT.

## 9. WiFi provisioning bawaan ESP32

Konfigurasi persisten menggunakan Preferences/NVS namespace `aurasense`.

| NVS key | Isi |
|---|---|
| ssid, pass | Konfigurasi WiFi, default kosong. |
| mhost, mport, mtopic, devid | Broker, port, topic dan device ID. Default seperti Bab 8.1. |

Saat startup, firmware mencoba WiFi STA menggunakan konfigurasi tersimpan. Jika gagal dalam 12 detik atau tidak ada SSID, `portal.begin()` mengaktifkan WIFI_AP_STA, SSID `AURA-Sense-Setup`, password dari konstanta `AP_PASSWORD` di `AuraConfig.h`, DNS captive portal port 53 dan HTTP server port 80. IP portal didapat melalui `WiFi.softAPIP()` (jangan hardcode IP jika tidak diperlukan). Password default sengaja tidak disalin sebagai kredensial baru ke dokumen agent; gunakan source lokal dan rotasi untuk penggunaan setelah demo.

| Endpoint lokal | Request | Response |
|---|---|---|
| GET / | Buka browser | HTML konfigurasi WiFi. |
| GET /api/status | Tanpa parameter | JSON `{"ssid":"...","max":true,"bme":true}`. max/bme menunjukkan hasil init sensor saat portal dibuat, bukan live data. |
| GET /api/scan | Tanpa parameter | Array `[{"ssid":"...","rssi":-50,"enc":true}]`. |
| POST /api/save | Form urlencoded `ssid`, `pass` | 400 JSON jika SSID kosong; 200 `{"ok":true,"ssid":"..."}` jika disimpan. Reboot dijadwalkan 1.200 ms berikutnya. |
| Path lainnya | — | Redirect HTTP 302 ke URL SoftAP. |

Portal saat ini hanya menyediakan pengaturan SSID/password. Meskipun struktur NVS menyimpan broker, port, topic dan device ID, endpoint save tidak menerima atau mengubah nilai tersebut. Serial W/w juga hanya menghapus SSID/password, bukan konfigurasi MQTT.

Flutter dapat menampilkan petunjuk untuk menyambung ke AP dan membuka captive portal melalui browser sebagai opsi setup. Provisioning native otomatis merupakan fitur tambahan bila diperlukan. Jangan menggunakan endpoint portal sebagai alamat FastAPI. Tidak tersedia akses REST untuk sensor live pada portal.

## 10. Arsitektur target web/mobile dan backend

```mermaid
flowchart LR
  S["MAX30102 + BME280"] --> E["ESP32 / Edge Impulse / Handler"]
  E --> M["Motor + LED lokal"]
  E -->|MQTT JSON asli| B["MQTT broker"]
  B --> C["Collector MQTT"]
  C -->|validasi + metadata UTC| P[("PostgreSQL")]
  C --> F["FastAPI"]
  P <--> F
  F <-->|REST + WebSocket| A["Flutter Android"]
  F <-->|API bersama| W["Streamlit Web"]
  F -.->|persetujuan per permintaan| G["Gemini"]
```

ESP32 dan broker adalah sumber data aktual. Collector, FastAPI dan database tersedia pada backend lokal. Dashboard Stage 3 membaca MQTT dan menggunakan file CSV, sedangkan Flutter menggunakan kontrak FastAPI/WebSocket dan cache lokal. Kedua klien akan memakai history PostgreSQL yang sama setelah adaptasi dashboard dan integrasi firmware selesai.

### 10.1 Normalisasi di collector

Pertahankan payload mentah bila perlu untuk troubleshooting terbatas dan sesuai kebijakan data. Bentuk DTO API kanonik yang kompatibel dengan Flutter.

| Field pada API | Sumber / perilaku |
|---|---|
| finger_contact | bool dari `wristband_worn`. Alias diterima oleh Flutter. Jika keduanya tersedia tetapi bertentangan, tandai payload tidak konsisten. |
| bme_temp | optional number dari `room_temp`. |
| bpm, spo2, breath_hum | Nilai asli, bukan hasil normalisasi model. Gunakan sentinel 0 untuk invalid PPG sehingga kompatibel dengan parser mobile sekarang. Tampilkan invalid BPM/SpO₂ sebagai —, bukan 0 fisiologis. |
| handler_status, ai_prediction, ai_confidence | Pertahankan string, nilai numerik dan null dari firmware. |
| device_id, data_source, mode | Pertahankan identitas sumber. Validasi terhadap provisioning dan konfigurasi server. |
| received_at | Timestamp penerimaan server dalam ISO 8601 UTC. Firmware tidak memiliki timestamp. Ini adalah waktu penerimaan, bukan waktu akuisisi presisi. |
| model_status | Metadata deployment yang terverifikasi, default demo jika belum ada verifikasi. Library bernama DEMO tidak menjadi bukti status klinis maupun validitas model. |
| broker_connected | Status koneksi collector, opsional. Koneksi broker tidak menjamin device tertentu hidup. |

```json
{
  "device_id": "aura-001",
  "data_source": "hardware",
  "received_at": "2026-12-23T15:00:00Z",
  "finger_contact": true,
  "bpm": 78.0,
  "spo2": 98.0,
  "breath_hum": 65.2,
  "bme_temp": 30.5,
  "ai_prediction": "Normal_Active",
  "ai_confidence": 0.93,
  "handler_status": "NORMAL",
  "model_status": "demo",
  "broker_connected": true
}
```

Contoh DTO backend di atas merupakan kontrak usulan berdasarkan source Flutter dan metadata yang harus ditambahkan server. Timestamp hanya untuk fixture; gunakan nilai UTC aktual saat menguji live.

### 10.2 Kontrak client FastAPI yang sudah dirancang

Gunakan `docs/API.md` dari `AURA-Sense-Flutter-Source.zip` sebagai referensi bentuk respons lengkap. Endpoint di bawah ini milik backend baru, terpisah dari captive portal firmware.

| Method | Endpoint | Fungsi |
|---|---|---|
| GET | /v1/telemetry/latest?device_id=aura-001 | Snapshot terakhir atau 204 jika belum ada. |
| WebSocket | /v1/telemetry/live?device_id=aura-001 | JSON per pesan serta status koneksi opsional `{"type":"connection","broker_connected":false}`. |
| GET | /v1/sessions?device_id=aura-001 | History, termasuk sesi aktif. |
| POST | /v1/sessions | Mulai sesi logis melalui backend. |
| PATCH | /v1/sessions/{id} | Akhiri sesi. |
| GET | /v1/sessions/{id}?device_id=aura-001 | Detail sesi beserta readings untuk grafik dan CSV. |
| DELETE | /v1/sessions/{id}?device_id=aura-001 | Hapus sesi dengan konfirmasi dan otorisasi. |
| POST | /v1/assistant | Ringkasan, grounding dan pertanyaan pengguna dengan konteks live atau sesi selesai; consent per permintaan dan API key hanya di server. |

Gunakan HTTPS/WSS, autentikasi per perangkat, filter device_id dan isolasi data pengguna. Server menyimpan telemetri walaupun UI ditutup. Nomor sequence dan timestamp sensor belum tersedia, sehingga deduplikasi sempurna serta rekonstruksi sampel yang hilang tidak dapat dijamin. Jangan deduplikasi hanya berdasarkan kesamaan angka sensor karena dua pembacaan sah pada waktu berbeda bisa identik.

## 11. Checklist penyesuaian coding agent

### Flutter

- [ ] Pastikan `Reading.parse()` di `lib/data/models.dart` menerima `wristband_worn` dan `room_temp` serta DTO kanonik backend.
- [x] Ubah `breathPhase()` dari 4/4/6 ke 4/6, durasi pada `lib/features/rebalance.dart`, jumlah siklus, teks panduan, dan tes boundary.
- [ ] Pisahkan indikator source hardware/simulation, status model demo/terverifikasi, status kontak, kualitas data dan status handler.
- [ ] Pertahankan status unknown/offline/stale, maksimal 600 sampel, dan stale setelah >10 detik tanpa pesan; jangan tampilkan nilai lama sebagai terkini.
- [ ] Null prediction/confidence tetap null. `NORMAL` tanpa prediksi valid tidak otomatis menjadi Normal_Active.
- [ ] Home dan Monitor menawarkan panduan berdasarkan CONFIRMED_PANIC yang masih fresh dan punya biometrik valid. Beri penanda jelas ketika handler terakhir confirmed tetapi data sensor tidak valid/tertunda.
- [ ] Render history dan CSV dari sesi yang sama di server. Mode simulasi lokal terpisah; jangan kirim data buatan sebagai hardware.
- [ ] Jangan menampilkan jarak, mode sleep, laju napas, OLED aktif, kontrol motor atau sinkronisasi fase yang tidak didukung source.

### Backend dan web

- [ ] Collector berlangganan topic aktual, mengabaikan retained message, memvalidasi tipe serta angka finite, menangani JSON rusak, dan memisahkan device berdasarkan akses yang sah.
- [ ] Simpan session/readings dengan UTC; tangani kegagalan DB dan koneksi. Web/mobile memakai API bersama serta tidak melakukan pencatatan ulang sendiri.
- [ ] Pertahankan replay CSV/fake ESP32 dengan label simulation; jangan mengubah hasil model hardware berdasarkan heuristik client.
- [ ] Jangan menganggap `data_source=hardware` sebagai autentikasi: field dapat ditulis oleh publisher. Gunakan identitas dan ACL broker yang tervalidasi.
- [ ] Ganti default broker publik untuk data fisiologis asli. Jaga token, password WiFi dan Gemini key di luar source public.

## 12. Test fixtures / acceptance untuk integrasi

Gunakan contoh JSON Bab 8 sebagai baseline. Buat variasi sintetis dengan perubahan berikut; jangan menginduksi episode panik untuk pengujian.

| ID | Variasi | Hasil yang diharapkan pada aplikasi/backend |
|---|---|---|
| FW-01 | Payload asli lengkap, 14 field | Parser menerima; kontak true, suhu alias diterima, source hardware. |
| FW-02 | NO_CONTACT; kontak false, BPM/SpO₂ 0, prediction/confidence null | Label kontak hilang, nilai invalid ditampilkan —, tidak ada klaim normal. |
| FW-03 | WARMING_UP; kontak true; nilai PPG valid, prediction null | Kalibrasi/menunggu model, tanpa prediksi palsu. |
| FW-04 | NORMAL + Normal_Active | Tampilkan status monitoring. |
| FW-05 | PENDING_PANIC + Acute_Panic | Tampilkan validasi; tidak menganggap motor sudah aktif. |
| FW-06 | CONFIRMED_PANIC dengan sinyal valid | Tawaran panduan 4–6, tanpa mengirim command ke ESP32. |
| FW-07 | DOUBTFUL_PANIC + Acute_Panic | Hasil belum meyakinkan, tidak menyamakan dengan confirmed. |
| FW-08 | NORMAL + Recovery | Tampilkan pemulihan berdasarkan label model. |
| FW-09 | CONFIRMED_PANIC, kontak true, BPM/SpO₂ 0, prediction null | Tandai sinyal invalid; tetap tampilkan handler yang dilaporkan. Jangan mengklaim aktuator mati. |
| FW-10 | breath_hum/room_hum/room_temp 0, PPG valid | Tunjukkan kualitas BME belum dapat dipastikan; jangan menafsirkan kelembapan 0 sebagai pasti terukur. |
| FW-11 | JSON rusak, field wajib hilang, tipe salah, retained | Tolak dan catat metrik error tanpa crash. |
| FW-12 | Pesan lama, duplikat timestamp API, koneksi putus >10 detik | UI stale dan reconnect; histori tidak ditampilkan sebagai data live. |
| FW-13 | Dua sumber/device berbeda | Histori dan stream terisolasi; tidak tercampur antara simulation dan hardware. |
| FW-14 | Rebalance elapsed 0, 3.999, 4.000, 9.999, 10.000 ms | Inhale, inhale, exhale, exhale, inhale. Satu siklus = 10 detik. |
| FW-15 | Start/stop sesi dari mobile, baca web | ID dan data tersimpan sama di PostgreSQL; perangkat tetap menerbitkan MQTT terlepas dari sesi UI. |
| FW-16 | Reset WiFi W, portal scan, save, reboot | Perangkat kembali terhubung setelah kredensial valid; tidak mengubah broker lewat portal kecuali firmware dikembangkan untuk itu. |

Seluruh daftar di atas merupakan rencana acceptance test. Pemeriksaan source tidak membuktikan bahwa setiap kasus telah berjalan pada hardware. Uji nyata dengan ESP32 dan catat status lulus/gagal beserta bukti.

## 13. Temuan teknis dan backlog firmware terpisah

Temuan berikut berasal dari source. Perubahan firmware membutuhkan pengujian regresi sensor, model dan aktuator. Coding agent mobile/backend tidak perlu mengubahnya tanpa tugas khusus.

| Temuan | Dampak / tindak lanjut |
|---|---|
| Tidak ada signal_valid, bme_ok, umur inferensi, timestamp atau sequence dalam MQTT | Tambahkan metadata versi payload dan flag kualitas pada revisi firmware. Pertahankan kompatibilitas field lama. |
| Confirmed dapat bertahan ketika data invalid tetapi kontak belum hilang | Review kebijakan fail-safe motor pada firmware; uji kehilangan kualitas sinyal dan classifier error. |
| Prediksi lama masih mungkin dipublikasikan saat BME / inferensi gagal | Tambah freshness prediction atau reset/invalidasi eksplisit. |
| QoS 0, retain false, tidak ada buffer offline atau hasil publish yang diperiksa | Sampel dapat hilang. Tambah sequence dan mekanisme pengiriman terukur bila dibutuhkan. |
| JSON dibentuk dengan snprintf tanpa escaping deviceId atau pengecekan truncation | Batasi format ID, gunakan serializer JSON dan cek hasil publish untuk revisi. |
| WiFi fallback AP ditentukan saat setup; loop tidak memiliki logika reconnect WiFi eksplisit atau fallback AP ulang | Perilaku reconnect library perlu diuji, jangan mengklaim auto-fallback saat jaringan terputus di tengah sesi. |
| Portal scan dan operasi jaringan dapat memblokir loop | Uji latensi aktual sensor, inferensi dan aktuator pada WiFi/MQTT bermasalah. |
| Portal HTTP, password AP statis, MQTT tanpa autentikasi/TLS, NVS menyimpan WiFi credentials | Hardening dan konfigurasi aman sebelum menangani data riil. |
| OLED hanya tersisa sebagai deklarasi/komentar | Jika OLED dibutuhkan, integrasikan dan uji pada firmware baru. |
| Nama/default model DEMO, laporan memiliki metrik training terpisah | Catat checksum versi library yang di-flash dan kaitkan dengan evaluasi model yang benar. |

## 14. Referensi proyek

- Source utama: attachment `AURA_Sense_Final(2).rar`.
- Dokumen produk: `AURA-Sense.md`, terutama Bab 7–10.
- PRD mobile: `AURA-Sense-Mobile-PRD.md` (pola Rebalance 4–6).
- Source mobile: `AURA-Sense-Flutter-Source.zip`, `docs/ARCHITECTURE.md` dan `docs/API.md`.
- Dashboard: https://github.com/Vonhautten/Aura_sense_dashboard

**Kesimpulan integrasi:** prioritaskan kompatibilitas MQTT yang aktual, status dan validitas sensor yang jujur, pemisahan hardware/simulation, lalu history yang terpusat. Firmware tetap menjalankan Edge AI dan kontrol fisik secara lokal. Aplikasi memantau dan memberi opsi panduan visual 4–6, sedangkan server bertanggung jawab atas penyimpanan serta distribusi data web/mobile.
