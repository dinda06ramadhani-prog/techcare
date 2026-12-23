# TechCare — Sistem Pengaduan Fasilitas Fakultas Teknik UNIS

Aplikasi mobile berbasis **Flutter + Firebase (Cloud Firestore & Auth)** untuk pelaporan dan tindak lanjut kerusakan fasilitas di **Lantai 3 Fakultas Teknik UNIS**, mendukung peran **Pelapor** dan **Petugas** serta fitur **Mode Offline & Sinkronisasi Otomatis**.

## Fitur Utama
- **Multi-Role Login:** Satu halaman login otomatis mengarahkan ke Beranda Pelapor atau Dashboard Petugas.
- **Laporan & Bukti Foto:** Pelapor dapat membuat laporan kerusakan dilengkapi foto dari kamera atau galeri (disimpan dalam format Base64).
- **Mode Offline & Sinkronisasi:** Pelapor tetap dapat login dan menyimpan draf laporan saat tanpa koneksi internet (`SharedPreferences`), serta sinkronisasi otomatis saat kembali online (`reLoginOtomatisDariCache`).
- **Dashboard & Tindak Lanjut Petugas:** Filter laporan berdasarkan status & kategori, ubah status laporan, catatan/alasan penolakan, dan unggah foto bukti selesai.

## Cara Menjalankan Aplikasi
1. Pastikan **Flutter SDK** sudah terinstal di perangkat.
2. Clone repositori ini:
   ```bash
   git clone [https://github.com/dinda06ramadhani-prog/techcare.git](https://github.com/dinda06ramadhani-prog/techcare.git)
   cd techcare
   ```
3. Unduh seluruh dependensi:
   ```bash
   flutter pub get
   ```
4. Hubungkan perangkat Android atau jalankan emulator, lalu jalankan aplikasi:
   ```bash
   flutter run
   ```

## Akun Demo untuk Pengujian
> *Gunakan akun demo di bawah ini untuk mencoba aplikasi:*

| Peran | Email | Password |
| :--- | :--- | :--- |
| **Pelapor** | `pelapor.demo@unis.ac.id` | `demo123456` |
| **Petugas** | `petugas.demo@unis.ac.id` | `demo123` |

## Anggota Kelompok
- Julia Nurmawati (2404060001) 
- Neyna Carissa Iskandar (2404060013)
- Firda Nur Sopiarahma (2404060017)
- Dinda Rahmi Ramadhani (2404060019)
