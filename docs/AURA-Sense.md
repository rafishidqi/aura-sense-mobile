# AURA-Sense – Samsung Innovation Campus Batch 8

**AURA-Sense: SISTEM ASISTENSI DINI GEJALA SERANGAN PANIK BERBASIS EDGE AI DAN IoT DENGAN PANDUAN PERNAPASAN TAKTIL**

![Dokumentasi AURA-Sense image1](assets_md/image1.jpeg)

> Catatan konversi: dokumen ini mempertahankan isi, angka, tabel, daftar pustaka, dan dokumentasi visual dari laporan Stage 3 terbaru. Bagian tambahan Stage 4 mencatat keputusan arsitektur proyek serta penyesuaian yang perlu dilakukan, tanpa mengubah status hasil uji Stage 3.

**PREPARED BY:**  
Made in STM (MIS)

**DAFTAR ANGGOTA:**

| Nama | Peran | Institusi |
|------|-------|-----------|
| Muhammad Rafi Shidqi | Leader | Politeknik Negeri Bandung |
| Muhammad Zufar Rasyid Ibrahim | Member | Politeknik Negeri Bandung |
| Muhammad Aqilla Fikri Putra Setiawan | Member | Politeknik Negeri Bandung |
| Moch Agiel Sufian Tsauri | Member | Politeknik Negeri Bandung |

## Daftar Isi

- [1. Latar Belakang Masalah](#1-latar-belakang-masalah)
- [2. Tujuan Proyek](#2-tujuan-proyek)
  - [2.1 Permasalahan yang Diselesaikan](#21-permasalahan-yang-diselesaikan)
  - [2.2 Data yang Dikumpulkan sebagai Dataset Training](#22-data-yang-dikumpulkan-sebagai-dataset-training)
  - [2.3 Output dan Respons Sistem](#23-output-dan-respons-sistem)
  - [2.4 Komponen Input dan Output](#24-komponen-input-dan-output)
  - [2.5 Kelas Prediksi dan Indikator Keberhasilan](#25-kelas-prediksi-dan-indikator-keberhasilan)
- [3. Komponen yang Digunakan](#3-komponen-yang-digunakan)
  - [3.1 Perangkat Keras (Hardware)](#31-perangkat-keras-hardware)
  - [3.2 Perangkat Lunak (Software)](#32-perangkat-lunak-software)
- [4. Dataset & Labeling](#4-dataset--labeling)
  - [4.1 Metode Pengumpulan Data](#41-metode-pengumpulan-data)
  - [4.2 Contoh Struktur Dataset](#42-contoh-struktur-dataset)
  - [4.3 Pembersihan dan Pembagian Data](#43-pembersihan-dan-pembagian-data)
- [5. Skema Rangkaian](#5-skema-rangkaian)
- [6. Alur Sistem](#6-alur-sistem)
- [7. Penjelasan Logika Program & Arsitektur Edge Impulse](#7-penjelasan-logika-program--arsitektur-edge-impulse)
  - [7.1 Desain Impulse (Edge Impulse Studio)](#71-desain-impulse-edge-impulse-studio)
  - [7.2 Ekstraksi Fitur dan Sliding Window](#72-ekstraksi-fitur-dan-sliding-window)
  - [7.3 Mekanisme Handler Temporal 10 Detik](#73-mekanisme-handler-temporal-10-detik)
  - [7.4 Kontrol Aktuator dan Telemetri](#74-kontrol-aktuator-dan-telemetri)
- [8. Hasil Training Model (Edge Impulse Studio)](#8-hasil-training-model-edge-impulse-studio)
  - [8.1 Ringkasan Metrik Evaluasi & Efisiensi Edge](#81-ringkasan-metrik-evaluasi--efisiensi-edge)
  - [8.2 Confusion Matrix & Insight Model](#82-confusion-matrix--insight-model)
  - [8.3 Hasil Pengujian Model (Testing Set)](#83-hasil-pengujian-model-testing-set)
- [9. Hasil Pengujian](#9-hasil-pengujian)
  - [9.1 Bukti Dokumentasi](#91-bukti-dokumentasi)
- [10. Integrasi IoT + AI](#10-integrasi-iot--ai)
  - [10.1 Arsitektur Hybrid Edge–Cloud](#101-arsitektur-hybrid-edgecloud)
  - [10.2 Dashboard Streamlit](#102-dashboard-streamlit)
  - [10.3 Asisten LLM](#103-asisten-llm)
  - [10.4 Konfigurasi Jaringan dan WiFi Provisioning](#104-konfigurasi-jaringan-dan-wifi-provisioning)
  - [10.5 Arsitektur Target Stage 4 (Web, Mobile, dan Backend Bersama)](#105-arsitektur-target-stage-4-web-mobile-dan-backend-bersama)
  - [10.6 Kontrak Integrasi Mobile dan Web](#106-kontrak-integrasi-mobile-dan-web)
  - [10.7 Penyesuaian Penting terhadap PRD dan Source Mobile](#107-penyesuaian-penting-terhadap-prd-dan-source-mobile)
- [11. Pembagian Peran Anggota Tim](#11-pembagian-peran-anggota-tim)
- [12. Kendala & Solusi](#12-kendala--solusi)
  - [12.1 Batasan Penggunaan](#121-batasan-penggunaan)
- [13. Pengembangan Lanjutan](#13-pengembangan-lanjutan)
  - [13.1 Smart Sleep Environment Guard](#131-smart-sleep-environment-guard)
  - [13.2 Otomasi AC dan Kipas Berbasis Data Sleep](#132-otomasi-ac-dan-kipas-berbasis-data-sleep)
  - [13.3 Peningkatan Validitas dan Ergonomi](#133-peningkatan-validitas-dan-ergonomi)
- [14. Kesimpulan](#14-kesimpulan)
- [DAFTAR PUSTAKA](#daftar-pustaka)
- [LAMPIRAN](#lampiran)
  - [LAMPIRAN A – Implementasi Hardware](#lampiran-a--implementasi-hardware)
  - [LAMPIRAN B – Mode Normal](#lampiran-b--mode-normal)
  - [LAMPIRAN C – Mode Panic (LED hijau adalah indikator motor sedang bergetar)](#lampiran-c--mode-panic-led-hijau-adalah-indikator-motor-sedang-bergetar)
  - [LAMPIRAN D – Mode Recovery](#lampiran-d--mode-recovery)
  - [LAMPIRAN E – Dashboard Normal](#lampiran-e--dashboard-normal)
  - [LAMPIRAN F – Dashboard Panic](#lampiran-f--dashboard-panic)
  - [LAMPIRAN G – Dashboard Recovery](#lampiran-g--dashboard-recovery)
  - [LAMPIRAN H – Interaksi LLM](#lampiran-h--interaksi-llm)
  - [LAMPIRAN I – Serial Monitor Normal](#lampiran-i--serial-monitor-normal)
  - [LAMPIRAN J – Serial Monitor Panic](#lampiran-j--serial-monitor-panic)
  - [LAMPIRAN K – Serial Monitor Recovery](#lampiran-k--serial-monitor-recovery)
  - [LAMPIRAN L – Pengujian ESP32 Offline](#lampiran-l--pengujian-esp32-offline)
  - [LAMPIRAN M – Pengujian ESP32 & Laptop Offline](#lampiran-m--pengujian-esp32--laptop-offline)
  - [LAMPIRAN N – Konfigurasi WiFi ESP32 (Website)](#lampiran-n--konfigurasi-wifi-esp32-website)
  - [LAMPIRAN O – Konfigurasi WiFi ESP32 (Mobile)](#lampiran-o--konfigurasi-wifi-esp32-mobile)
  - [LAMPIRAN P – Serial Monitor: NO_CONTACT dan AI PAUSED](#lampiran-p--serial-monitor-no_contact-dan-ai-paused)


## 1. Latar Belakang Masalah

Kesehatan mental merupakan salah satu aspek fundamental dalam menunjang kualitas hidup, produktivitas, dan kemampuan individu menjalankan aktivitas sehari-hari. Salah satu fenomena psikologis yang dapat mengganggu aspek tersebut adalah serangan panik (*panic attack*), yaitu episode munculnya rasa takut atau ketidaknyamanan intens secara mendadak yang disertai berbagai respons fisik, seperti peningkatan denyut jantung, kesulitan bernapas, gemetar, keringat berlebih, pusing, hingga perasaan kehilangan kendali. Serangan panik dapat terjadi tanpa adanya ancaman nyata maupun pemicu yang dapat dikenali secara langsung. Meskipun serangan panik tidak selalu menunjukkan adanya gangguan panik (*panic disorder*), episode yang terjadi secara berulang dapat menimbulkan kecemasan antisipatif, perubahan perilaku, serta menghambat aktivitas akademik, pekerjaan, dan interaksi sosial (National Institute of Mental Health \[NIMH\], n.d.).

Fenomena serangan panik bukan merupakan permasalahan yang hanya dialami oleh sebagian kecil masyarakat. Penelitian *World Mental Health Surveys* oleh de Jonge et al. (2016), yang melibatkan 142.949 responden dari 25 negara, menunjukkan bahwa prevalensi serangan panik sepanjang hidup mencapai 13,2%. Angka tersebut menunjukkan bahwa sekitar satu dari delapan responden pernah mengalami serangan panik dalam hidupnya. Dalam konteks Indonesia, hasil *Indonesia National Adolescent Mental Health Survey* (I-NAMHS) tahun 2022 menunjukkan bahwa satu dari tiga remaja berusia 10–17 tahun mengalami masalah kesehatan mental dalam 12 bulan terakhir. Gangguan kecemasan berupa fobia sosial dan gangguan kecemasan menyeluruh menjadi kategori gangguan mental dengan prevalensi tertinggi dalam survei tersebut, yaitu sebesar 3,7% (Universitas Gadjah Mada, 2022). Meskipun angka tersebut bukan prevalensi spesifik serangan panik, temuan ini memperlihatkan relevansi pengembangan teknologi pendamping kesehatan mental di Indonesia.

Secara fisiologis, serangan panik dapat dijelaskan melalui mekanisme respons *fight-or-flight*, yaitu mekanisme pertahanan alami tubuh ketika menghadapi ancaman. Aktivasi sistem saraf simpatik mempersiapkan tubuh untuk merespons bahaya melalui peningkatan denyut jantung, perubahan pola pernapasan, dan peningkatan kewaspadaan. Pada serangan panik, respons tersebut dapat muncul meskipun tidak terdapat ancaman eksternal yang nyata, sehingga tubuh seolah-olah berada dalam keadaan darurat. Kondisi ini dapat memunculkan sensasi fisik yang semakin memperkuat rasa takut individu terhadap keadaan yang sedang dialaminya (NIMH, n.d.).

Dari perspektif psikologis, Clark (1986) melalui *Cognitive Model of Panic* menjelaskan bahwa serangan panik dapat berkembang akibat interpretasi katastrofik (*catastrophic misinterpretation*) terhadap sensasi tubuh. Sebagai contoh, individu yang merasakan jantung berdebar dapat menginterpretasikan kondisi tersebut sebagai tanda serangan jantung atau ancaman terhadap keselamatan dirinya. Interpretasi tersebut meningkatkan rasa takut, yang kemudian memperkuat respons fisiologis tubuh dan menghasilkan suatu siklus kepanikan (*panic cycle*). Mekanisme ini menunjukkan pentingnya menyediakan bantuan yang sederhana, mudah diikuti, dan tidak menambah beban kognitif ketika seseorang mengalami gejala panik.

Keterkaitan antara perubahan fisiologis dan serangan panik juga diperkuat oleh penelitian Meuret et al. (2011). Melalui pemantauan fisiologis terhadap pasien dengan gangguan panik, penelitian tersebut menemukan adanya ketidakstabilan sejumlah parameter otonom dan pernapasan sebelum beberapa episode serangan panik spontan. Peningkatan denyut jantung, perubahan volume pernapasan, dan penurunan tekanan parsial karbon dioksida ditemukan berkaitan dengan awal terjadinya serangan. Temuan tersebut memberikan landasan ilmiah bagi eksplorasi pemanfaatan data fisiologis berbasis deret waktu (*time-series*) sebagai indikator pendukung pengenalan pola yang menyerupai gejala panik. Namun, perubahan tersebut tidak bersifat eksklusif terhadap serangan panik karena aktivitas fisik, kondisi kesehatan tertentu, dan faktor lingkungan juga dapat menghasilkan respons fisiologis serupa.

Salah satu pendekatan nonfarmakologis yang dapat digunakan untuk membantu regulasi respons fisiologis adalah latihan pernapasan terkontrol (*controlled breathing*). Zaccaro et al. (2018), melalui kajian sistematis mengenai teknik pernapasan lambat, menemukan adanya hubungan antara pengaturan ritme pernapasan dengan aktivitas sistem saraf parasimpatik, variabilitas denyut jantung (*heart rate variability*), serta regulasi kondisi psikologis pada individu sehat. Selain itu, penelitian Haynes et al. (2022) menunjukkan potensi teknologi berbasis stimulasi taktil sebagai media pendamping untuk mengurangi kecemasan situasional. Penelitian tersebut menggunakan perangkat taktil yang menirukan ritme pernapasan dan menemukan penurunan kecemasan sebelum menghadapi ujian dibandingkan kelompok tanpa intervensi. Kedua penelitian tersebut memberikan dasar bagi pengembangan panduan pernapasan yang menggabungkan stimulus visual dan taktil, meskipun efektivitasnya terhadap serangan panik akut masih memerlukan pengujian lebih lanjut.

Di sisi lain, penggunaan teknologi sebagai pendamping ketika gejala panik muncul memiliki tantangan tersendiri. Aplikasi berbasis ponsel yang mengandalkan navigasi antarmuka, pembacaan instruksi, maupun interaksi teks berpotensi kurang praktis ketika pengguna sedang mengalami ketidaknyamanan fisik dan emosional. Penggunaan sistem peringatan berbasis suara juga belum tentu sesuai dengan preferensi setiap pengguna. Oleh karena itu, terdapat peluang untuk mengembangkan perangkat asistif dengan interaksi minimal, umpan balik taktil yang senyap, serta kemampuan memproses data secara lokal tanpa bergantung pada koneksi internet. Perangkat tersebut diharapkan dapat memberikan panduan pernapasan yang mudah diikuti sekaligus membantu pengguna memahami perubahan kondisi fisiologisnya.

Berdasarkan permasalahan tersebut, tim Made in STM (MIS) mengembangkan **AURA-Sense (Acute Stress & Respiratory Assistant)**, sebuah prototipe perangkat asistif berbasis *Edge Artificial Intelligence* (Edge AI) dan *Internet of Things* (IoT) yang dirancang untuk mengenali pola fisiologis menyerupai gejala serangan panik serta memberikan panduan pernapasan secara taktil dan visual. Pada Stage 3, perangkat dikembangkan sebagai prototipe fungsional berbasis ESP32 tanpa casing dan gelang, dengan mekanisme kontak langsung ujung jari pada sensor MAX30102 untuk memperoleh estimasi denyut jantung (BPM) dan saturasi oksigen (SpO₂). Sensor BME280 digunakan untuk memperoleh variasi kelembapan udara di sekitar embusan napas sebagai indikator pendukung perubahan pola pernapasan.

Untuk mengatasi keterbatasan pendekatan berbasis ambang batas tunggal, AURA-Sense menerapkan metode *sensor fusion* dan klasifikasi Machine Learning dengan mempertimbangkan perubahan denyut jantung dalam rentang 30 detik (*bpm_delta*) serta fluktuasi kelembapan embusan napas dalam rentang 5 detik (*breath_hum_delta*). Model dirancang untuk membedakan tiga kategori, yaitu *Normal_Active*, *Acute_Panic*, dan *Recovery*. Sistem juga dilengkapi mekanisme *Temporal Validation Handler* selama 10 detik untuk mengevaluasi konsistensi prediksi dan tren denyut jantung sebelum mengaktifkan bantuan pernapasan otomatis. Pendekatan ini ditujukan untuk mengurangi potensi kesalahan klasifikasi akibat kemiripan respons fisiologis antara aktivitas fisik normal dan gejala serangan panik.

Melalui implementasi inferensi lokal menggunakan Edge Impulse, aktuator berupa motor getar, indikator LED, serta integrasi dashboard Streamlit dan asisten berbasis Large Language Model (LLM), AURA-Sense diharapkan menjadi solusi pendamping yang responsif, mudah digunakan, dan berorientasi pada kebutuhan pengguna. Inovasi ini tidak hanya berfokus pada pemantauan parameter fisiologis, tetapi juga menghubungkan proses pengenalan pola dengan pemberian bantuan secara langsung, membentuk suatu pendekatan asistensi berbasis *closed-loop*. AURA-Sense dikembangkan sebagai prototipe pendamping regulasi pernapasan, bukan sebagai alat diagnosis medis maupun pengganti penanganan oleh tenaga kesehatan profesional. Kemampuan klasifikasi dan efektivitas bantuan yang diberikan tetap memerlukan pengujian teknis dan validasi lebih lanjut.

## 2. Tujuan Proyek

### 2.1 Permasalahan yang Diselesaikan

Menyediakan pendamping pernapasan yang senyap, mudah diikuti, dan mampu merespons pola gejala panik secara lokal, sekaligus menekan aktivasi keliru pada aktivitas fisik biasa.

### 2.2 Data yang Dikumpulkan sebagai Dataset Training

BPM, estimasi SpO₂, perubahan BPM dalam 30 detik (bpm_delta), dan rentang kelembapan embusan napas dalam 5 detik (breath_hum_delta), dengan timestamp, identitas sesi anonim dan label skenario.

### 2.3 Output dan Respons Sistem

Hasil prediksi model memicu respons LED RGB dan motor getar sebagai pemandu pernapasan taktil. Handler temporal selama 10 detik memvalidasi kandidat Acute_Panic sebelum mengaktifkan panduan pernapasan berpola 4-6. Dashboard menampilkan data fisiologis dan status sistem secara real-time.

### 2.4 Komponen Input dan Output

Input: MAX30102 dan BME280. Output: motor getar, LED RGB, serta dashboard Streamlit dengan asisten Gemini yang telah terintegrasi.

### 2.5 Kelas Prediksi dan Indikator Keberhasilan

Sistem dirancang untuk mengklasifikasikan tiga kondisi fisiologis, yaitu Normal_Active, Acute_Panic, dan Recovery. Indikator keberhasilan proyek mencakup akurasi model minimal 85%, evaluasi precision, recall, F1-score, dan confusion matrix, keberhasilan inferensi lokal pada ESP32, ketepatan respons aktuator berdasarkan hasil klasifikasi dan validasi temporal, serta kemampuan sistem menjalankan fungsi inti tanpa koneksi internet.

## 3. Komponen yang Digunakan

### 3.1 Perangkat Keras (Hardware)

| **No** | **Komponen** | **Qty** | **Keterangan fungsi** |
|--------|-------------------------------------------|---------|----------------------------------------------------------------------------------------|
| 1 | ESP32 DevKit | 1 | Pusat akuisisi, ekstraksi fitur, inferensi Edge AI, handler dan MQTT. |
| 2 | MAX30102 | 1 | Estimasi BPM dan SpO₂ melalui kontak ujung jari; kualitas kontak perlu diperiksa. |
| 3 | BME280 | 1 | Mengukur kelembapan udara dekat embusan napas; bukan alat ukur frekuensi napas klinis. |
| 4 | Vibration Motor Module 3 V | 1 | Aktuator getar taktil untuk panduan pernapasan. |
| 5 | 2N2222, resistor basis dan dioda proteksi | 1 set | Driver PWM motor; dioda flyback melindungi rangkaian dari lonjakan induktif. |
| 6 | LED RGB dan resistor | 1 set | Indikator status: hijau, merah, biru; kuning untuk validasi/data belum siap. |
| 7 | Breadboard, jumper, kabel serabut lentur | 1 set | Perakitan rangkaian sensor dan aktuator. |
| 8 | Sumber daya USB/powerbank | 1 | Catu daya ESP32 dan rangkaian sesuai kebutuhan arus. |

### 3.2 Perangkat Lunak (Software)

| **Perangkat lunak** | **Fungsi** |
|--------------------------------|----------------------------------------------------------------------------------------------------------------------------------------|
| Edge Impulse Studio | Akuisisi, desain impulse, training, model testing dan ekspor Arduino Library. |
| Arduino IDE / PlatformIO (C++) | Firmware, integrasi library, handler temporal dan kontrol aktuator. |
| Python, Pandas, scikit-learn | Pembersihan, prepare_dataset.py, split per sesi, evaluasi dan analisis. |
| MQTT (HiveMQ / Mosquitto) | Pertukaran telemetri JSON antara ESP32 dan dashboard. |
| Streamlit, Plotly / Matplotlib | Monitoring sensor, prediksi dan grafik historis. |
| Google Gemini API | AI Assistant terintegrasi pada Streamlit untuk penjelasan kontekstual dan rekomendasi berbasis data aktual, bukan pengambil keputusan. |

#### Stack software lanjutan (Stage 4)

| Teknologi | Peran | Status |
|---|---|---|
| Flutter / Dart | Aplikasi Android | Source v1.0 tersedia dan diuji secara lokal. |
| FastAPI | API REST dan WebSocket bersama | Implementasi lokal tersedia di `backend/`. |
| PostgreSQL | Database bersama untuk pembacaan dan sesi | Schema dan konfigurasi lokal tersedia. |
| Collector MQTT | Menyimpan telemetri secara independen | Implementasi tersedia; integrasi broker dan firmware aktual masih perlu diuji. |

## 4. Dataset & Labeling

### 4.1 Metode Pengumpulan Data

Data riil direkam dari perangkat melalui Serial ke CSV per sesi dengan persetujuan peserta. Setiap sesi memiliki timestamp, session_id dan label berdasarkan aktivitas yang dicatat secara independen, bukan dari ambang BPM atau hasil prediksi model. Dataset AURA-Sense terdiri atas 4.860 baris data setelah tahap preprocessing yang terbagi ke dalam tiga kelas, yaitu Normal_Active, Acute_Panic, dan Recovery. Dataset disusun dalam 18 file CSV dengan distribusi kelas yang seimbang. Setiap kelas memiliki 1.620 baris data yang terbagi ke dalam enam file CSV.

| **Label** | **Skenario pengumpulan data** | **Jumlah baris** |
|---------------|-------------------------------------------------------------------------------------|------------------|
| Normal_Active | Duduk tenang, berdiri, berjalan dan aktivitas fisik ringan. | 1.620 |
| Acute_Panic | Skenario terkontrol yang merepresentasikan pola fisiologis menyerupai gejala panik. | 1.620 |
| Recovery | Fase pemulihan setelah skenario terkontrol. | 1.620 |

Pengambilan data dilakukan dengan menjaga konsistensi posisi kontak ujung jari pada sensor MAX30102 dan jarak sensor BME280 terhadap embusan napas pada setiap kelas. Data dengan kontak sensor terputus, kualitas sinyal tidak valid, atau label yang tidak dapat dipastikan dikeluarkan dari dataset. Seluruh proses pengambilan data mengutamakan keamanan dan kenyamanan peserta tanpa menginduksi hiperventilasi, memaksakan penahanan napas, maupun menargetkan nilai BPM tertentu.

Pengambilan data melibatkan dua peserta yang merupakan teman anggota tim. Identitas peserta tidak dicantumkan untuk menjaga kerahasiaan data. Dataset hasil preprocessing terdiri atas 18 file, masing-masing 270 baris pada interval 1 detik, setara dengan 4 menit 30 detik data per file atau 81 menit data secara keseluruhan. Durasi tersebut merupakan durasi data hasil preprocessing, bukan durasi aktual seluruh kegiatan perekaman.

### 4.2 Contoh Struktur Dataset

CSV hasil preprocessing memuat timestamp, bpm, spo2, bpm_delta, dan breath_hum_delta. Empat fitur terakhir menjadi masukan model. Label kelas ditentukan berdasarkan direktori dan nama file. Nilai fitur pada tabel berada dalam skala hasil preprocessing, bukan satuan fisiologis asli.

| **bpm** | **spo2** | **bpm_delta** | **breath_hum_delta** | **label** |
|---------|----------|---------------|----------------------|---------------|
| 0.435 | 0.99 | -0.64 | 0.069 | Normal_Active |
| 0.5425 | 1.0 | 0.63 | 0.18667 | Acute_Panic |
| 0.5775 | 1.0 | 0.07 | 0.16367 | Recovery |
| 0.4225 | 1.0 | 0.18 | 0.05867 | Normal_Active |

*Cuplikan dataset AURA-Sense setelah tahap preprocessing.*

### 4.3 Pembersihan dan Pembagian Data

Dataset hasil preprocessing dibagi berdasarkan file CSV. Training set terdiri atas 15 file dengan 4.050 baris (83,33%), sedangkan testing set terdiri atas tiga file dengan 810 baris (16,67%). Setiap subset mencakup ketiga kelas secara seimbang. Independensi peserta dan sesi asal antar-subset belum diverifikasi sehingga hasil testing belum dapat membuktikan kemampuan generalisasi model terhadap peserta baru.

## 5. Skema Rangkaian

Prototipe AURA-Sense pada Stage 3 dirakit menggunakan breadboard tanpa casing dan gelang, dengan ESP32 sebagai pusat akuisisi data, pemrosesan Edge AI, dan pengendalian aktuator. Sensor MAX30102 dan BME280 terhubung melalui antarmuka komunikasi I2C, sedangkan vibration motor dan LED RGB dikendalikan melalui pin GPIO ESP32. Konfigurasi koneksi antar komponen ditunjukkan pada tabel dan skema rangkaian berikut.

| Komponen | Konfigurasi Koneksi Antar Komponen |
| --- | --- |
| MAX30102, BME280 | Bus I2C bersama: SDA GPIO21, SCL GPIO22; GND bersama; VCC sesuai spesifikasi breakout. |
| Motor getar 3 V | GPIO25 PWM → driver transistor 2N2222 + resistor basis; dioda flyback dan catu sesuai rating motor. (Atau menggunakan Module Coin Motor Vibration) |
| LED RGB | GPIO26 untuk pin R, GPIO27 untuk pin G, GPIO14 untuk pin B melalui resistor pembatas arus; sesuaikan common anode/cathode. |
| Penempatan sensor dan motor | MAX30102 dapat disentuh ujung jari; BME280 mengarah ke embusan napas; motor dipisah secara mekanis dari sensor optik. |

![Dokumentasi AURA-Sense image2](assets_md/image2.jpeg)

*Gambar 1. Skema Rangkaian Elektronik AURA-Sense Menggunakan Proteus.*

Perakitan rangkaian memperhatikan kesesuaian tegangan catu daya, penggunaan ground bersama, kestabilan koneksi antar komponen, serta keamanan sambungan kabel. Penempatan sensor dan aktuator juga mempertimbangkan potensi gangguan mekanis akibat getaran motor terhadap pembacaan sensor MAX30102. Aspek tersebut bertujuan untuk menjaga kestabilan akuisisi data fisiologis dan keandalan sistem selama pengoperasian prototipe.

![Dokumentasi AURA-Sense image3](assets_md/image3.jpeg)

*Gambar 2. Implementasi Rangkaian dan Prototipe AURA-Sense.*

Skema rangkaian digital menggambarkan konfigurasi koneksi antara ESP32, sensor MAX30102, BME280, vibration motor, dan LED RGB. Implementasi fisik rangkaian direalisasikan menggunakan breadboard sebagai prototipe fungsional AURA-Sense pada Stage 3 untuk mendukung pengujian akuisisi data, inferensi Edge AI, dan respons aktuator.

## 6. Alur Sistem

![Dokumentasi AURA-Sense image4](assets_md/image4.png)

*Gambar 3. Pipeline pelatihan dan inferensi lokal; dashboard tidak mengendalikan keputusan inti.*

## 7. Penjelasan Logika Program & Arsitektur Edge Impulse

### 7.1 Desain Impulse (Edge Impulse Studio)

Model AURA-Sense dikembangkan menggunakan Edge Impulse Studio dengan empat fitur masukan time-series, yaitu bpm, spo2, bpm_delta, dan breath_hum_delta. Blok Raw Data meneruskan fitur ke model klasifikasi neural network. Model Quantized (INT8) diekspor sebagai Arduino Library untuk inferensi lokal pada ESP32.

Konfigurasi impulse yang digunakan ditampilkan pada tabel berikut.

| Parameter | Konfigurasi |
|-------------------------------|----------------------------------------|
| Input | bpm, spo2, bpm_delta, breath_hum_delta |
| Window size | 20.000 ms |
| Window increase (stride) | 1.000 ms |
| Sampling frequency / interval | 1 Hz / 1.000 ms |
| Sampel per window / input | 20 / 80 nilai |
| Zero-pad data | Aktif |
| Train on data subset | 100% |
| Processing / learning block | Raw Data / Classification |
| Output | Acute_Panic, Normal_Active, Recovery |
| Target / deployment | ESP32 DevKit V1 / Arduino Library |
| Optimasi | Quantized INT8 / EON Compiler |

![Dokumentasi AURA-Sense image5](assets_md/image5.png)

*Gambar 4. Konfigurasi desain impulse pada Edge Impulse Studio.*

### 7.2 Ekstraksi Fitur dan Sliding Window

| **Fitur** | **Definisi dan fungsi** |
|------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------|
| bpm | Estimasi BPM terbaru dari MAX30102 yang lolos pemeriksaan kualitas. |
| spo2 | Estimasi saturasi oksigen dari MAX30102; bukan pembeda panik yang pasti. |
| bpm_delta | BPM(t) − BPM(t−30 detik). Positif = naik, negatif = turun. Membantu model melihat tren lebih panjang daripada jendela 20 detik. |
| breath_hum_delta | Maksimum breath_hum − minimum breath_hum pada 5 detik terakhir, satuan poin persentase RH. Menggambarkan rentang fluktuasi, bukan frekuensi napas langsung. |

Contoh: BPM 30 detik lalu 110 dan sekarang 95 menghasilkan bpm_delta = −15. BPM 95 dapat terjadi saat aktivitas normal maupun fase pemulihan, sehingga arah tren memberi konteks tambahan. Nilai negatif tidak secara otomatis menetapkan kelas Recovery. Fluktuasi kelembapan juga dipengaruhi jarak sensor, arah embusan dan respons BME280.

Firmware menyimpan riwayat minimal 30 detik BPM dan 5 detik kelembapan. Selama 30 detik pertama setelah kontak jari stabil, bpm_delta = 0 sebagai placeholder, tetapi data tersebut ditandai belum siap; jendela inferensi otomatis baru digunakan setelah 20 sampel fitur valid terkumpul (sekitar 49–50 detik sejak kontak stabil). Saat kontak jari terputus, delta direset menjadi 0, buffer dibersihkan, prediksi ditangguhkan dan motor mati. Tidak ada data valid tidak diperlakukan sebagai Normal_Active atau kelas lain.

Konsistensi ekstraksi fitur antara tahap preprocessing dataset dan inferensi pada ESP32 merupakan aspek penting dalam implementasi AURA-Sense. Kesamaan definisi fitur, interval pengambilan data, satuan, dan urutan masukan model diperlukan untuk meminimalkan risiko training-serving skew yang dapat memengaruhi hasil klasifikasi.

Normalisasi menggunakan faktor skala tetap agar masukan firmware konsisten dengan dataset. Setiap window memuat 20 sampel × 4 fitur (80 nilai), diperbarui setiap 1 detik.

| Fitur | Formula normalisasi |
|------------------|---------------------|
| bpm | BPM / 200 |
| spo2 | SpO₂ / 100 |
| bpm_delta | ΔBPM / 50 |
| breath_hum_delta | ΔRH / 30 |

### 7.3 Mekanisme Handler Temporal 10 Detik

Handler merupakan lapisan validasi output, bukan model klasifikasi berbasis aturan. Prediksi Acute_Panic dengan confidence minimal 60% dan data valid memulai status Pending_Panic selama 10 detik.

![Dokumentasi AURA-Sense image6](assets_md/image6.png)

*Gambar 5. Handler validasi kandidat baru; data tidak valid membatalkan proses otomatis.*

Selama validasi, handler menghitung proporsi prediksi Acute_Panic dan kemiringan tren BPM. Kandidat dikonfirmasi apabila konsistensi mencapai minimal 60% dan slope BPM minimal +0,10 BPM/detik. Jika konsistensi tidak terpenuhi, sistem kembali ke monitoring; jika tren tidak memenuhi syarat, kandidat menjadi Doubtful_Panic. Satu perubahan prediksi tidak otomatis membatalkan kandidat. Data tidak valid membatalkan kandidat pending. Panduan yang telah aktif dihentikan setelah tiga prediksi Normal_Active atau Recovery berturut-turut, atau kontak jari terputus.

| Parameter handler | Nilai |
|--------------------------------|-----------------|
| Durasi validasi | 10 detik |
| Confidence minimum | 60% |
| Konsistensi minimum | 60% |
| Slope BPM minimum | +0,10 BPM/detik |
| Prediksi tenang berturut-turut | 3 |

Aktivitas fisik juga dapat menghasilkan tren BPM meningkat sehingga handler tidak menjamin pemisahan pola panik dan olahraga. Kondisi BPM yang mencapai plateau berpotensi menyebabkan kandidat Acute_Panic tidak terkonfirmasi. Efektivitas handler dalam menekan false positive masih memerlukan evaluasi kuantitatif.

### 7.4 Kontrol Aktuator dan Telemetri

Aktuator dikendalikan berdasarkan status handler dan prediksi model. Pada Confirmed_Panic, motor memberikan panduan taktil 4 detik inhalasi dan 6 detik ekshalasi tanpa fase menahan napas. PWM meningkat dari 65 menuju 210 selama inhalasi dan menurun selama ekshalasi. Nilai PWM merupakan perintah digital, bukan pengukuran intensitas getaran fisik.

| Status | LED RGB | Motor getar |
|-----------------|---------------------------|------------------------------------|
| No Contact | Mati / cyan saat AP Setup | Mati |
| Warming Up | Kuning | Mati |
| Normal_Active | Hijau | Mati |
| Pending_Panic | Kuning | Mati |
| Doubtful_Panic | Kuning | Mati |
| Confirmed_Panic | Merah berkedip | Panduan 4–6 |
| Recovery | Biru berdenyut | Mati setelah kembali ke monitoring |

Firmware menggunakan state machine non-blocking agar motor, LED RGB, akuisisi sensor, inferensi dan MQTT tetap berjalan bersamaan. Pengiriman data sekitar setiap 1 detik membawa bpm, spo2, breath_hum asli, label model, confidence dan status handler; kedua delta dihitung secara lokal dan tidak perlu dikirim ke dashboard.

## 8. Hasil Training Model (Edge Impulse Studio)

Pelatihan model klasifikasi tiga kelas dilakukan menggunakan Edge Impulse Studio. Evaluasi model Quantized (INT8) mencakup accuracy, precision, recall, F1-score, AUC-ROC, loss, dan confusion matrix pada validation set. Efisiensi model dianalisis melalui on-device profiling menggunakan EON Compiler.

### 8.1 Ringkasan Metrik Evaluasi & Efisiensi Edge

| **Metrik** | **Hasil aktual** | **Keterangan** |
|------------------------------|-------------------|---------------------------------------------------------------------------------------------------------------|
| Jumlah data train/test | 4.050 / 810 baris | Pembagian dataset 83,33% : 16,67%. |
| Accuracy (validation) | 93,4% | Persentase ketepatan klasifikasi pada data validasi. |
| Precision (weighted) | 0,93 | Rata-rata tertimbang ketepatan prediksi positif pada tiga kelas. |
| Recall (weighted) | 0,93 | Rata-rata tertimbang kemampuan model mengenali kelas aktual. |
| F1-score (weighted) | 0,93 | Rata-rata tertimbang keseimbangan precision dan recall. |
| Recall Acute_Panic | 99,6% | Kemampuan model mengenali pola Acute_Panic pada data validasi. |
| False positive Normal_Active | 0% | Proporsi sampel Normal_Active yang diprediksi sebagai Acute_Panic pada validation set (angka ditampilkan 0%). |
| AUC-ROC | 0,99 | Kemampuan model dalam membedakan kelas. |
| Loss | 0,14 | Nilai loss model pada data validasi. |
| Inference time (profiling) | 1 ms | Waktu inferensi berdasarkan built-in profiling Edge Impulse menggunakan EON Compiler. |
| Peak RAM / Flash | 1,4 KB / 15,4 KB | Estimasi kebutuhan memori model berdasarkan on-device profiling. |

![Dokumentasi AURA-Sense image7](assets_md/image7.png)

*Gambar 6. Hasil On-device Profiling Menggunakan EON Compiler*

### 8.2 Confusion Matrix & Insight Model

| **Aktual / Prediksi** | **Normal_Active** | **Acute_Panic** | **Recovery** |
|-----------------------|-------------------|-----------------|--------------|
| Normal_Active | 90,3% | 0% | 9,7% |
| Acute_Panic | 0% | 99,6% | 0,4% |
| Recovery | 9,2% | 0% | 90,8% |

![Dokumentasi AURA-Sense image8](assets_md/image8.png)

*Gambar 7. Confusion Matrix Model Quantized (INT8).*

Berdasarkan hasil evaluasi pada validation set menggunakan model Quantized (INT8), AURA-Sense memperoleh accuracy sebesar 93,4%, weighted precision sebesar 0,93, weighted recall sebesar 0,93, weighted F1-score sebesar 0,93, AUC-ROC sebesar 0,99, serta loss sebesar 0,14.

Hasil confusion matrix menunjukkan bahwa kelas Acute_Panic memiliki performa klasifikasi tertinggi, yaitu 99,6%, diikuti oleh Recovery sebesar 90,8% dan Normal_Active sebesar 90,3%. Confusion matrix menampilkan 0% kesalahan klasifikasi Normal_Active maupun Recovery sebagai Acute_Panic pada validation set. Hasil tersebut menunjukkan kemampuan model yang baik dalam membedakan pola fisiologis Acute_Panic dari kedua kelas lainnya pada data validasi.

![Dokumentasi AURA-Sense image7](assets_md/image7.png)

*Gambar 8. Visualisasi Distribusi Fitur dan Hasil Klasifikasi Model pada Data Explorer.*

Kesalahan klasifikasi terutama terjadi antara Normal_Active dan Recovery, masing-masing sebesar 9,7% dan 9,2%. Visualisasi Data Explorer juga memperlihatkan adanya tumpang tindih distribusi fitur pada kedua kelas tersebut. Hal ini mengindikasikan bahwa pemisahan karakteristik fisiologis antara aktivitas normal dan fase pemulihan masih menjadi tantangan dalam pengembangan model.

Berdasarkan hasil on-device profiling menggunakan EON Compiler, model memiliki waktu inferensi sebesar 1 ms, penggunaan RAM puncak sebesar 1,4 KB, dan penggunaan flash sebesar 15,4 KB. Hasil tersebut menunjukkan bahwa model memiliki kebutuhan sumber daya yang relatif rendah dan mendukung implementasi Edge AI pada perangkat ESP32.

Untuk meningkatkan keandalan respons sistem, AURA-Sense menerapkan mekanisme temporal confirmation selama sekitar 10 detik sebelum mengaktifkan intervensi fisik. Mekanisme ini berfungsi sebagai lapisan validasi tambahan terhadap hasil prediksi model. Meskipun demikian, efektivitas mekanisme tersebut perlu dibuktikan melalui pengujian sistem secara langsung. Hasil evaluasi model ini tidak dapat diartikan sebagai tingkat akurasi diagnosis klinis serangan panik.

### 8.3 Hasil Pengujian Model (Testing Set)

Pengujian model Quantized INT8 dilakukan melalui Model Testing terhadap tiga file berdurasi 4 menit 30 detik per file (810 baris). Dengan window 20 detik dan stride 1 detik, terbentuk 753 window pengujian, masing-masing 251 window per kelas.

| Metrik | Validation set | Testing set |
|--------------------|----------------|-------------|
| Accuracy | 93,4% | 82,74% |
| Weighted precision | 0,93 | 0,84 |
| Weighted recall | 0,93 | 0,84 |
| Weighted F1-score | 0,93 | 0,84 |
| AUC-ROC | 0,99 | 0,95 |

| Aktual / Prediksi | Acute_Panic | Normal_Active | Recovery | Uncertain |
|-------------------|-------------|---------------|----------|-----------|
| Acute_Panic | 100% | 0% | 0% | 0% |
| Normal_Active | 0% | 71,7% | 25,1% | 3,2% |
| Recovery | 0% | 19,5% | 76,5% | 4,0% |
| F1-score | 1,00 | 0,75 | 0,76 | — |

![Dokumentasi AURA-Sense image9](assets_md/image9.png)

*Gambar 9. Hasil Model Testing pada tiga file pengujian.*

![Dokumentasi AURA-Sense image10](assets_md/image10.png)

*Gambar 10. Metrik, confusion matrix dan Feature Explorer testing set.*

Akurasi testing turun 10,66 poin persentase dibandingkan validation set dan belum mencapai target 85%. Seluruh 251 window Acute_Panic terklasifikasi benar pada subset ini, sedangkan kesalahan utama terjadi antara Normal_Active dan Recovery. Kategori Uncertain menunjukkan keluaran yang tidak memenuhi ambang klasifikasi platform. Window saling bertumpang tindih dan hanya berasal dari tiga file, sehingga hasil ini tidak membuktikan sensitivitas klinis atau generalisasi terhadap peserta baru.

## 9. Hasil Pengujian

Pengujian end-to-end mengevaluasi akuisisi sensor, inferensi Edge AI, validasi temporal, respons aktuator, serta integrasi dashboard dan AI Assistant. Hasil setiap skenario dinilai berdasarkan kesesuaian respons sistem terhadap respons yang diharapkan.

| **Skenario** | **Input / kondisi** | **Respons yang diharapkan** | **Hasil** |
|--------------------------------|-----------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------|-----------------------------------------------------|
| Normal tenang | Jari menempel pada MAX30102, duduk santai; sinyal valid. | Normal_Active, LED hijau, motor mati; grafik tampil. | PASS - Sesuai respons yang diharapkan |
| Aktivitas fisik normal | Setelah aktivitas ringan yang aman, jari ditempelkan; BPM dapat meningkat. | Normal_Active atau kandidat batal; motor tidak aktif otomatis. | PASS - Sesuai respons yang diharapkan |
| Simulasi pola panik | Rekaman sensor riil berlabel skenario terkontrol, bukan serangan panik klinis. | Acute_Panic → Pending_Panic → konfirmasi setelah kriteria validasi terpenuhi; LED merah menyala dan motor getar memberikan panduan pernapasan berpola 4-6. | PASS - Sesuai respons yang diharapkan |
| Kandidat sementara | Prediksi Acute_Panic dengan konsistensi kurang dari 60% selama periode validasi atau data sensor menjadi tidak valid. | Handler membatalkan kandidat dan motor tidak aktif otomatis. | PASS - Sesuai respons yang diharapkan |
| Recovery | Sesi setelah pola panik, beristirahat dan kembali bernapas nyaman. | Recovery; LED biru dan panduan berhenti atau berkurang. | PASS - Sesuai respons yang diharapkan |
| Kontak jari terputus / warm-up | Jari diangkat lalu ditempelkan kembali. | Buffer direset; tidak ada prediksi valid sampai siap; motor mati. | PASS - Sesuai respons yang diharapkan |
| Kestabilan pembacaan BPM | Pemantauan denyut jantung menggunakan MAX30102 | Pembacaan BPM stabil tanpa lonjakan yang tidak wajar | FAIL - Masih terdapat spiking pada kondisi tertentu |
| Gangguan motor | Bandingkan sinyal sebelum dan selama getaran motor. | Gangguan terdeteksi/difilter; data invalid tidak memicu kelas. | PASS - Sesuai respons yang diharapkan |
| Edge offline | Matikan WiFi/MQTT; jalankan skenario terkontrol. | Inferensi dan aktuasi tetap lokal; dashboard menandai offline. | PASS - Sesuai respons yang diharapkan |
| Dashboard / LLM | Telemetri live, replay, koneksi kembali, pertanyaan pengguna kepada Gemini, dan simulasi kegagalan API. | Grafik dan status sesuai data; jawaban Gemini sesuai konteks aktual, tanpa mengarang nilai; kegagalan API tidak menghambat fungsi inti. | PASS - Sesuai respons yang diharapkan |

### 9.1 Bukti Dokumentasi

Dokumentasi pengujian AURA-Sense mencakup bukti respons aktuator, hasil inferensi Edge AI, mekanisme validasi temporal, integrasi dashboard Streamlit, interaksi AI Assistant berbasis Gemini, serta pengujian sistem tanpa koneksi internet. Seluruh bukti dokumentasi pengujian disajikan pada bagian Lampiran.

Pengujian replay digunakan untuk mengevaluasi logika dan respons sistem tanpa menambah jumlah data sensor riil. Waktu inferensi berdasarkan on-device profiling dibedakan dari durasi validasi temporal dan waktu respons aktuator.

## 10. Integrasi IoT + AI

### 10.1 Arsitektur Hybrid Edge–Cloud

ESP32 menjalankan akuisisi, ekstraksi fitur, inferensi Edge Impulse, validasi temporal, dan kontrol aktuator lokal. MQTT mengirim telemetri berformat JSON ke dashboard sehingga fungsi inti tidak bergantung pada broker, Streamlit, atau Gemini. Telemetri mencakup data sensor, prediksi, confidence, dan status handler.

### 10.2 Dashboard Streamlit

Dashboard menampilkan BPM, estimasi SpO₂, kelembapan embusan napas, label prediksi, status handler, confidence model, status koneksi, dan grafik historis. Informasi koneksi dan waktu data terakhir membantu membedakan data terkini dari data historis. Mode replay CSV mendukung demonstrasi tanpa MQTT.

### 10.3 Asisten LLM

AURA-Sense mengintegrasikan Large Language Model (LLM) yang dikembangkan oleh Google melalui Gemini API dengan model gemini-3.5-flash-lite. Model tersebut diintegrasikan pada dashboard Streamlit sebagai asisten wellness, bukan sebagai pengendali aktuator maupun pengambil keputusan klasifikasi fisiologis. Pengguna dapat memilih konteks data pemantauan secara real-time (live) atau riwayat harian, serta mengakses fitur Grounding Coach dan Ringkasan Sesi. Dashboard menyediakan konteks data sensor dan pertanyaan pengguna kepada layanan Gemini untuk menghasilkan penjelasan tekstual yang relevan dengan kondisi pemantauan.

Pengujian interaksi menunjukkan bahwa asisten mampu menolak permintaan pemrograman di luar lingkup wellness dan menginformasikan ketidaktersediaan data sensor ketika konteks pemantauan kosong. Pada pertanyaan mengenai kepanikan, asisten memberikan panduan inhalasi selama 4 detik dan ekshalasi selama 6 detik, disertai peringatan untuk mencari bantuan medis apabila pengguna mengalami gejala berat. Panduan tersebut konsisten dengan pola stimulasi taktil yang diterapkan pada aktuator AURA-Sense, tetapi tidak dimaksudkan sebagai diagnosis maupun bukti efektivitas klinis.

Integrasi LLM bersifat komplementer terhadap arsitektur Edge AI. Proses akuisisi data sensor, inferensi model Machine Learning, validasi temporal, dan pengendalian aktuator tetap dijalankan secara lokal pada ESP32. Dengan demikian, kegagalan koneksi internet maupun layanan Gemini API tidak menghentikan fungsi inti perangkat.

Mengingat LLM memiliki keterbatasan dan berpotensi menghasilkan informasi yang tidak akurat, respons asisten dibatasi pada edukasi wellness, interpretasi kontekstual data pemantauan, dan panduan relaksasi nonmedis. Perlindungan privasi pengguna juga menjadi perhatian dalam integrasi ini, sehingga data pribadi sensitif dan kredensial API tidak boleh disertakan dalam prompt maupun dokumentasi publik.

### 10.4 Konfigurasi Jaringan dan WiFi Provisioning

Firmware menyediakan portal konfigurasi WiFi berbasis web melalui mode Access Point ketika konfigurasi jaringan belum tersedia atau koneksi gagal. Pengguna dapat mengatur jaringan melalui komputer maupun perangkat seluler tanpa kompilasi ulang firmware. Konfigurasi ini mendukung konektivitas MQTT dan dashboard, sementara inferensi serta aktuasi lokal tidak bergantung pada internet. Antarmuka ditunjukkan pada Lampiran N dan O.

### 10.5 Arsitektur Target Stage 4 (Web, Mobile, dan Backend Bersama)

Bagian ini merupakan penyesuaian terhadap project AURA-Sense berdasarkan PRD Mobile v1.0 dan keputusan penggunaan FastAPI serta PostgreSQL. Referensi pengembangan: [repository dashboard](https://github.com/Vonhautten/Aura_sense_dashboard), AURA-Sense-Mobile-PRD.md, serta AURA-Sense-Flutter-Source.zip (khususnya docs/ARCHITECTURE.md dan docs/API.md). Seluruh bagian Stage 3 sebelumnya tetap menjadi dokumentasi hasil prototipe dan tidak menyatakan bahwa backend baru telah selesai.

#### Alur arsitektur

```mermaid
flowchart TD
    Sensors["MAX30102 dan BME280"] --> ESP["ESP32: ekstraksi fitur, Edge AI, handler 10 detik"]
    ESP --> Actuator["Motor getar 4–6 detik dan LED RGB"]
    ESP -->|JSON MQTT| Broker["MQTT broker"]
    Broker --> Collector["MQTT collector (rencana Stage 4)"]
    Collector --> DB[("PostgreSQL")]
    Collector -->|telemetri live| API["FastAPI"]
    DB <--> API
    API <-->|REST dan WebSocket| Flutter["Flutter Android"]
    API <-->|REST dan stream| Web["Dashboard Streamlit"]
    API -.->|ringkasan dengan persetujuan| Gemini["Gemini API"]
```

- **Firmware:** inferensi, validasi temporal, dan pengendalian aktuator tetap lokal. Jika HP, internet, broker, backend, atau Gemini tidak tersedia, fungsi inti ESP32 dapat tetap berjalan sesuai rancangan.
- **Web Stage 3:** MQTT langsung, buffer memori, serta riwayat dan replay melalui file CSV (`logs_v3/`). Dashboard yang ada belum menggunakan database PostgreSQL.
- **Target backend:** collector berlangganan MQTT secara independen, memvalidasi payload, memberi timestamp UTC dan menyimpan pembacaan serta sesi ke PostgreSQL. FastAPI menjadi satu pintu akses web dan mobile. Tidak ada pencatatan telemetri ganda dari kedua klien.
- **Target web:** pertahankan antarmuka Streamlit; adaptasi sumber telemetri dan riwayat agar menggunakan FastAPI dan data PostgreSQL yang sama.
- **Mobile:** Flutter Android, Riverpod, GoRouter, Dio, WebSocket, fl_chart dan Flutter Secure Storage. Modul lokal meliputi Home, Monitor, Rebalance, Insights, Settings/Onboarding, mode simulasi, ekspor CSV dan asisten dengan persetujuan pengguna.

#### Status implementasi saat penyesuaian

| Komponen | Status |
|---|---|
| ESP32, Edge AI, handler, aktuator, MQTT, dashboard Stage 3 | Hasil implementasi dan pengujian tercatat pada Bab 7–10 dan lampiran. |
| Source mobile Flutter | Build Android v1.0 sebelumnya berhasil. Revisi terbaru mencakup pola Rebalance 4–6, cache offline, asisten Gemini, dan preview Chrome. Sebanyak 16 tes otomatis Flutter lulus. Pengujian ESP32 fisik dan server produksi masih diperlukan. |
| FastAPI + collector MQTT + PostgreSQL | Backend lokal tersedia, termasuk telemetri simulasi server dan riwayat sesi. Integrasi broker dan perangkat fisik masih perlu dilakukan. |
| Adaptasi dashboard web ke API bersama | Direncanakan; belum dinyatakan selesai. |
| Sinkronisasi history lintas platform | Target setelah backend dan adaptasi web terintegrasi. |
| Gemini melalui backend | Mobile menyediakan konteks live dan sesi selesai, grounding, ringkasan, pertanyaan pengguna serta persetujuan per permintaan. Penggunaan layanan nyata membutuhkan konfigurasi API key server dan pengujian. |

### 10.6 Kontrak Integrasi Mobile dan Web

Kontrak berikut mengikuti source Flutter yang telah dibuat dan masih perlu disepakati dengan implementasi backend. JSON firmware menggunakan nilai sensor asli, bukan fitur yang telah dinormalisasi untuk training.

| Field telemetri | Tipe / aturan |
|---|---|
| `bpm` | Angka BPM, 0 berarti sinyal belum valid. |
| `spo2` | Angka estimasi SpO₂, persen; 0 berarti sinyal belum valid. |
| `breath_hum` | Angka kelembapan embusan napas, persen RH; bukan respiratory rate. |
| `finger_contact` | Boolean; klien menerima alias lama `wristband_worn`. Kontak ujung jari tetap diperlukan. |
| `handler_status` | Status firmware seperti `NO_CONTACT`, `WARMING_UP`, `NORMAL`, `PENDING_PANIC`, `CONFIRMED_PANIC`, `DOUBTFUL_PANIC`. |
| `ai_prediction` | `Normal_Active`, `Acute_Panic`, `Recovery` atau null. |
| `ai_confidence` | Angka 0–1 atau null jika belum tersedia. |
| `bme_temp` | Angka opsional; alias lama `room_temp`. |
| `device_id`, `data_source` | Identitas perangkat dan sumber `hardware` atau `simulation`. |
| `received_at` | Timestamp UTC penerimaan backend; wajib untuk snapshot, stream WebSocket dan riwayat. |
| `model_status` | Metadata backend: `demo` atau `real` bila versi model perangkat telah diverifikasi. |

| Metode | Endpoint target | Fungsi |
|---|---|---|
| GET | `/v1/telemetry/latest` | Pembacaan terbaru berdasarkan device_id. |
| WebSocket | `/v1/telemetry/live` | Telemetri dan status koneksi MQTT. |
| GET | `/v1/sessions` | Daftar sesi, termasuk sesi aktif. |
| POST | `/v1/sessions` | Mulai sesi. |
| GET | `/v1/sessions/{id}` | Ambil detail pembacaan sesi dan data untuk CSV. |
| PATCH | `/v1/sessions/{id}` | Akhiri sesi. |
| DELETE | `/v1/sessions/{id}` | Hapus riwayat dengan konfirmasi. |
| POST | `/v1/assistant` | Ringkasan, grounding dan pertanyaan pengguna dengan konteks live atau sesi selesai setelah persetujuan. |

Simpan data sesi, pembacaan dan status berdasarkan ID perangkat serta sumber di PostgreSQL. Gunakan autentikasi akses per perangkat, HTTPS/WSS, dan aturan retensi data. Rahasia database dan kunci Gemini hanya berada di server. Data simulasi lokal disimpan terpisah melalui Flutter Secure Storage. Mobile menyediakan cache offline terbatas untuk sesi server yang telah berhasil dimuat, dengan pemisahan URL, ID perangkat dan token akses.

Aplikasi membatasi buffer live pada 600 sampel, menandai data lama setelah lebih dari 10 detik, mengosongkan biometrik tidak valid, mengabaikan duplikat dan melakukan reconnect dengan backoff. Status prediksi dan handler firmware harus dibedakan; aplikasi tidak mengambil keputusan klinis atau mengirim perintah aktuator fisik.

### 10.7 Penyesuaian Penting terhadap PRD dan Source Mobile

Dokumen Stage 3 terbaru menetapkan pola aktuator **4 detik inhalasi + 6 detik ekshalasi, tanpa fase tahan napas**, sebagaimana Bab 7.4 dan 10.3. Source Flutter dan PRD Mobile kini menggunakan pola **4–6 (siklus 10 detik)**. Verifikasi integrasi firmware tetap diperlukan.

- Fungsi `breathPhase()` pada `lib/data/models.dart`, durasi siklus, label dan penghitungan jumlah siklus pada `lib/features/rebalance.dart` mengikuti 4–6 detik.
- Tes fase pada `test/domain_test.dart`, teks panduan dan PRD Mobile mengikuti siklus 10 detik.
- Rebalance di HP tetap opsional. Kesamaan pola durasi belum berarti fase motor dan HP tersinkronisasi. Untuk sinkronisasi diperlukan data fase dan timestamp dari firmware.
- Dokumen terbaru mencatat akurasi validasi 93,4% dan akurasi testing 82,74%, di bawah target 85%. Tidak boleh mengganti hasil testing dengan metrik validasi atau mengklaim ketepatan diagnosis.
- Sebelum demo end-to-end Stage 4, uji kesesuaian payload perangkat, akurasi tampilan web/mobile dari data yang sama, penyimpanan sesi server, reconnect, kondisi tanpa kontak, serta kendala spiking sensor yang tercatat FAIL di Bab 9.

## 11. Pembagian Peran Anggota Tim

| **Nama anggota** | **Peran utama** | **Tanggung jawab spesifik** |
|--------------------------------------|--------------------------------------|----------------------------------------------------------------------------------------------------------------------------|
| Muhammad Rafi Shidqi | Edge AI / Machine Learning Engineer | Pengumpulan dan labeling data, prepare_dataset.py, training tiga kelas, split per sesi, evaluasi serta deployment library. |
| Muhammad Aqilla Fikri Putra Setiawan | Embedded Engineer & System Architect | Firmware, buffer 30/5/20 detik, inferensi lokal, handler 10 detik, state machine aktuator dan MQTT; validasi parity fitur. |
| Muhammad Zufar Rasyid Ibrahim | Frontend Dashboard & LLM Developer | Streamlit, MQTT, grafik, status raw/handler, replay, integrasi Gemini dan keamanan kredensial. |
| Moch Agiel Sufian Tsauri | Wiring & Hardware | Perakitan rangkaian dan driver motor, penataan kabel, kualitas kontak ujung jari serta dokumentasi fisik. |

Seluruh anggota berkolaborasi dalam pengambilan data, pengujian end-to-end, dokumentasi hasil, dan video demonstrasi.

## 12. Kendala & Solusi

Tabel berikut merangkum kendala teknis, pendekatan mitigasi, serta aspek yang masih memerlukan evaluasi pada prototipe AURA-Sense.

| **Kendala / risiko** | **Mitigasi dan status evaluasi** |
|--------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------|
| False positive saat olahraga | Handler 10 detik memantau konsistensi prediksi dan tren BPM; perbandingan false positive sebelum dan sesudah handler belum dilaporkan. |
| Recovery tertukar dengan Normal_Active | Fitur bpm_delta memberikan konteks tren denyut jantung; confusion matrix masih menunjukkan tumpang tindih kedua kelas. |
| Panik tanpa kenaikan BPM berkelanjutan | Kasus plateau menjadi batasan handler. Bantuan manual merupakan opsi pengembangan lanjutan. |
| BME280 dipengaruhi posisi dan kelembapan sekitar | Konsistensi posisi sensor diperlukan; rentang RH bukan ukuran langsung laju napas. |
| MAX30102 terganggu gerak atau getaran motor | Pemisahan mekanis motor dan sensor serta kualitas kontak optik merupakan pendekatan mitigasi artefak. |
| Koneksi kabel rangkaian tidak stabil | Penataan kabel, penguatan koneksi, dan isolasi sambungan merupakan pendekatan mitigasi. |
| Perbedaan fitur training dan firmware | Kesamaan formula, interval, skala, dan urutan fitur diperlukan untuk mengurangi training-serving skew. |
| Keterbatasan data dan leakage | Dataset dibagi berdasarkan file; independensi peserta dan sesi belum dibuktikan. |
| Internet atau layanan LLM gagal | Inferensi dan aktuasi lokal tidak bergantung pada layanan LLM. |

### 12.1 Batasan Penggunaan

AURA-Sense merupakan prototipe edukasi dan pendamping, bukan alat diagnosis serangan panik atau pengganti tenaga kesehatan. Detak jantung cepat dan napas cepat tidak spesifik terhadap panik. Estimasi SpO₂ optik dapat dipengaruhi kontak, perfusi, gerakan dan karakteristik kulit (FDA, Pulse Oximeter Basics; NHLBI, Updating pulse oximeters). Jika pengguna mengalami nyeri dada, sesak berat, pingsan atau gejala baru/memburuk, hentikan penggunaan dan cari bantuan medis segera. Jangan menunggu konfirmasi perangkat.

## 13. Pengembangan Lanjutan

### 13.1 Smart Sleep Environment Guard

Setelah sistem asistensi panik tervalidasi, AURA-Sense dapat diperluas menjadi pemantau kenyamanan lingkungan tidur. Pada malam hari, perangkat ditempatkan di lokasi aman tanpa kontak fisik dengan pengguna. DHT22 mengukur suhu dan kelembapan kamar, sedangkan LDR membaca intensitas cahaya relatif. Aktivasi mode tidur direncanakan melalui jadwal atau pilihan pengguna; tidak adanya kontak jari atau kamar gelap saja tidak membuktikan bahwa seseorang sedang tidur.

Dataset tidur dikembangkan secara terpisah dari model panik dengan label yang direncanakan Sleep_Optimal dan Sleep_Risk_Env atau kelas kenyamanan lebih rinci sesuai data. Model lingkungan mempelajari kondisi kamar, bukan kualitas tidur fisiologis, kadar CO₂, oksigen ruangan atau sleep apnea. Dashboard menyimpan tren suhu, kelembapan dan cahaya untuk memberi saran kontekstual, misalnya menggunakan selimut ketika terlalu dingin.

### 13.2 Otomasi AC dan Kipas Berbasis Data Sleep

Pengembangan berikutnya menambahkan kontrol AC melalui IR blaster atau antarmuka resmi perangkat dan kontrol kipas melalui smart plug/relay ber-rating sesuai beban. Hasil klasifikasi lingkungan, preferensi suhu pengguna dan tren sensor digunakan untuk mengatur suhu target AC atau status kipas. Hysteresis, batas waktu minimum antar perubahan, batas suhu dan override manual mencegah switching berulang atau respons yang tidak nyaman. Pemasangan peralatan listrik tegangan tinggi harus dilakukan dengan modul tersertifikasi dan pengawasan yang kompeten.

| **Kondisi lingkungan (contoh)** | **Respons otomasi yang direncanakan** |
|---------------------------------|-----------------------------------------------------------------------|
| Terlalu panas | Nyalakan kipas atau sesuaikan setpoint AC secara bertahap. |
| Terlalu dingin | Kurangi pendinginan, matikan kipas bila sesuai; sarankan selimut. |
| Nyaman | Pertahankan pengaturan; hindari perubahan berulang. |
| Sensor gagal / data tidak valid | Tahan pengaturan aman, tampilkan peringatan, gunakan override manual. |

### 13.3 Peningkatan Validitas dan Ergonomi

Pengembangan AURA-Sense selanjutnya mencakup perluasan variasi peserta dan skenario pengujian, peningkatan validitas data fisiologis melalui perbandingan dengan perangkat rujukan, serta eksplorasi penggunaan Inertial Measurement Unit (IMU) sebagai fitur tambahan untuk memberikan konteks aktivitas fisik pengguna. Pengembangan desain fisik mencakup casing yang ringkas dan ergonomis serta perpanjangan kabel vibration motor module menuju gelang. Gelang hanya memuat modul motor getar untuk panduan pernapasan taktil di pergelangan tangan; MAX30102, BME280, ESP32 dan komponen lainnya tetap berada pada perangkat utama. Kontak ujung jari tetap diperlukan untuk pengukuran. Kabel ekstensi dan sambungan perlu diamankan, serta gelang tidak digunakan saat tidur. Validasi klinis membutuhkan desain penelitian dan pengawasan tenaga profesional.

Pengembangan asisten LLM diarahkan pada pengujian respons di luar lingkup, konsistensi panduan 4–6, penanganan data kosong dan kegagalan API, serta perlindungan data fisiologis. Integrasi dan contoh interaksi dijelaskan pada subbab 10.3.

## 14. Kesimpulan

Pengembangan AURA-Sense (Acute Stress & Respiratory Assistant) pada Samsung Innovation Campus Batch 8 Stage 3 menghasilkan sebuah prototipe perangkat asistif yang mengintegrasikan teknologi Internet of Things (IoT), Edge Artificial Intelligence (Edge AI), dan Machine Learning untuk mengenali pola fisiologis yang menyerupai gejala serangan panik serta memberikan panduan regulasi pernapasan secara taktil dan visual.

Pemanfaatan sensor MAX30102 dan BME280 melalui pendekatan sensor fusion memungkinkan sistem mempertimbangkan beberapa parameter fisiologis secara simultan. Model klasifikasi yang dikembangkan menggunakan Edge Impulse mampu membedakan tiga kategori kondisi, yaitu Normal_Active, Acute_Panic, dan Recovery, dengan akurasi validasi sebesar 93,4% dan akurasi testing sebesar 82,74%. Weighted average precision, recall, dan F1-score masing-masing mencapai 0,93 pada validation set dan 0,84 pada testing set. Meskipun akurasi testing belum mencapai target 85%, model berhasil mengklasifikasikan seluruh window Acute_Panic pada subset pengujian dengan benar. Hasil tersebut menunjukkan potensi penerapan Edge AI dalam mengenali pola fisiologis pada skenario terkontrol, dengan tetap mempertimbangkan keterbatasan dataset dan kebutuhan validasi lebih lanjut.

Penerapan Temporal Validation Handler selama 10 detik menjadi nilai tambah AURA-Sense karena keputusan aktivasi bantuan pernapasan tidak hanya bergantung pada satu hasil prediksi model, tetapi juga mempertimbangkan konsistensi prediksi dan tren perubahan denyut jantung. Mekanisme tersebut dirancang untuk meningkatkan keandalan pengambilan keputusan serta mengurangi risiko aktivasi bantuan yang tidak diperlukan.

Integrasi ESP32, aktuator fisik, protokol MQTT, dashboard Streamlit, dan Google Gemini API membentuk arsitektur hybrid Edge-Cloud yang menggabungkan kemampuan pemrosesan lokal, pemantauan kondisi secara real-time, serta penyajian informasi kontekstual kepada pengguna. Arsitektur ini memungkinkan fungsi utama perangkat tetap berjalan tanpa ketergantungan terhadap koneksi internet maupun layanan LLM.

Secara keseluruhan, AURA-Sense menawarkan pendekatan asistensi berbasis closed-loop yang tidak hanya berfokus pada pemantauan dan klasifikasi kondisi fisiologis, tetapi juga memberikan respons fisik secara langsung kepada pengguna. Meskipun demikian, prototipe ini masih memerlukan perluasan dataset, pengujian terhadap karakteristik pengguna yang lebih beragam, peningkatan kualitas pembacaan sensor, penyempurnaan desain ergonomis, serta validasi lebih lanjut bersama tenaga profesional. AURA-Sense diharapkan dapat menjadi fondasi pengembangan teknologi pendamping kesehatan mental yang adaptif, responsif, mudah diakses, dan berorientasi pada kebutuhan manusia, tanpa menggantikan fungsi diagnosis maupun penanganan medis profesional.

## DAFTAR PUSTAKA

Clark, D. M. (1986). A cognitive approach to panic. *Behaviour Research and Therapy, 24*(4), 461–470. <https://doi.org/10.1016/0005-7967(86)90011-2>

de Jonge, P., Roest, A. M., Lim, C. C. W., Florescu, S. E., Bromet, E. J., Stein, D. J., Harris, M., Nakov, V., Caldas-de-Almeida, J. M., Levinson, D., Al-Hamzawi, A. O., Haro, J. M., Viana, M. C., Borges, G., O’Neill, S., de Girolamo, G., Demyttenaere, K., Gureje, O., Iwata, N., ... Scott, K. M. (2016). Cross-national epidemiology of panic disorder and panic attacks in the World Mental Health Surveys. *Depression and Anxiety, 33*(12), 1155–1177. <https://doi.org/10.1002/da.22572>

Haynes, A. C., Lywood, A., Crowe, E. M., Fielding, J. L., Rossiter, J. M., & Kent, C. (2022). A calming hug: Design and validation of a tactile aid to ease anxiety. *PLOS ONE, 17*(3), e0259838. <https://doi.org/10.1371/journal.pone.0259838>

Meuret, A. E., Rosenfield, D., Wilhelm, F. H., Zhou, E., Conrad, A., Ritz, T., & Roth, W. T. (2011). Do unexpected panic attacks occur spontaneously? *Biological Psychiatry, 70*(10), 985–991. <https://doi.org/10.1016/j.biopsych.2011.05.027>

National Institute of Mental Health. (n.d.). *Panic disorder: What you need to know*. U.S. Department of Health and Human Services. <https://www.nimh.nih.gov/health/publications/panic-disorder-when-fear-overwhelms>

Universitas Gadjah Mada. (2022, October 24). *Hasil survei I-NAMHS: Satu dari tiga remaja Indonesia memiliki masalah kesehatan mental*. <https://ugm.ac.id/id/berita/23086-hasil-survei-i-namhs-satu-dari-tiga-remaja-indonesia-memiliki-masalah-kesehatan-mental/>

Zaccaro, A., Piarulli, A., Laurino, M., Garbella, E., Menicucci, D., Neri, B., & Gemignani, A. (2018). How breath-control can change your life: A systematic review on psycho-physiological correlates of slow breathing. *Frontiers in Human Neuroscience, 12*, Article 353. <https://doi.org/10.3389/fnhum.2018.00353>

Analog Devices. (n.d.). *MAX30102: High-sensitivity pulse oximeter and heart-rate sensor for wearable health*. <https://www.analog.com/en/products/max30102.html>

Bosch Sensortec. (n.d.). *BME280: Humidity and pressure sensor*. <https://www.bosch-sensortec.com/products/environmental-sensors/humidity-sensors-bme280/>

Edge Impulse. (n.d.). *Edge Impulse documentation*. <https://docs.edgeimpulse.com/>

Espressif Systems. (n.d.). *Arduino ESP32 documentation*. <https://docs.espressif.com/projects/arduino-esp32/en/latest/>

Google. (n.d.). *Gemini API documentation*. <https://ai.google.dev/gemini-api/docs>

National Heart, Lung, and Blood Institute. (2023, July 7). *Updating pulse oximeters*. <https://www.nhlbi.nih.gov/news/2023/updating-pulse-oximeters>

OASIS. (2014). *MQTT version 3.1.1*. <https://docs.oasis-open.org/mqtt/mqtt/v3.1.1/os/mqtt-v3.1.1-os.html>

Streamlit. (n.d.). *Streamlit documentation*. <https://docs.streamlit.io/>

U.S. Food and Drug Administration. (n.d.). *Pulse oximeter basics*. <https://www.fda.gov/consumers/consumer-updates/pulse-oximeter-basics>

## LAMPIRAN

### LAMPIRAN A – Implementasi Hardware

![A circuit board with wires Description automatically generated](assets_md/image11.jpeg)

### LAMPIRAN B – Mode Normal

![A person holding a circuit board Description automatically generated](assets_md/image12.jpeg)

### LAMPIRAN C – Mode Panic (LED hijau adalah indikator motor sedang bergetar)

![A person holding a circuit board with wires Description automatically generated](assets_md/image13.jpeg)

### LAMPIRAN D – Mode Recovery

![A person holding a circuit board with wires Description automatically generated](assets_md/image14.jpeg)

### LAMPIRAN E – Dashboard Normal

![A screenshot of a computer Description automatically generated](assets_md/image15.jpeg)

### LAMPIRAN F – Dashboard Panic

![A screenshot of a computer Description automatically generated](assets_md/image16.jpeg)

### LAMPIRAN G – Dashboard Recovery

![A screenshot of a computer Description automatically generated](assets_md/image17.jpeg)

### LAMPIRAN H – Interaksi LLM

![Dokumentasi AURA-Sense image18](assets_md/image18.png)

![Dokumentasi AURA-Sense image19](assets_md/image19.png)

### LAMPIRAN I – Serial Monitor Normal

![A screenshot of a computer Description automatically generated](assets_md/image20.jpeg)

### LAMPIRAN J – Serial Monitor Panic

![A screenshot of a computer Description automatically generated](assets_md/image21.jpeg)

### LAMPIRAN K – Serial Monitor Recovery

![A screenshot of a computer Description automatically generated](assets_md/image22.jpeg)

### LAMPIRAN L – Pengujian ESP32 Offline

![A screenshot of a computer Description automatically generated](assets_md/image23.jpeg)

### LAMPIRAN M – Pengujian ESP32 & Laptop Offline

![A screenshot of a computer Description automatically generated](assets_md/image24.jpeg)

### LAMPIRAN N – Konfigurasi WiFi ESP32 (Website)

![A screenshot of a login screen Description automatically generated](assets_md/image25.jpeg)

### LAMPIRAN O – Konfigurasi WiFi ESP32 (Mobile)

![A screenshot of a phone Description automatically generated](assets_md/image26.jpeg)

### LAMPIRAN P – Serial Monitor: NO_CONTACT dan AI PAUSED

![A screen shot of a computer Description automatically generated](assets_md/image27.png)
