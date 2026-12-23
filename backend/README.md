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

## Pengujian

```powershell
.\.venv\Scripts\python.exe -m pip install pytest
.\.venv\Scripts\python.exe -m pytest backend/tests -q
flutter test
```

Tes Python menggunakan database sementara SQLite secara default. Isi `AURA_TEST_DATABASE_URL` dengan URL database PostgreSQL khusus tes untuk menguji implementasi yang sama di PostgreSQL. Tes memakai data buatan dan tidak menghubungi Gemini atau broker nyata.
