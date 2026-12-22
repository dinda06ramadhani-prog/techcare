import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/offline_sync_service.dart';
import '../widgets/sweet_alert.dart';
import 'kamera_in_app_screen.dart';

class BuatLaporanScreen extends StatefulWidget {
  const BuatLaporanScreen({super.key});

  @override
  State<BuatLaporanScreen> createState() => _BuatLaporanScreenState();
}

class _BuatLaporanScreenState extends State<BuatLaporanScreen> {
  final _formKey = GlobalKey<FormState>();
  final _judulController = TextEditingController();
  final _deskripsiController = TextEditingController();

  // Palet warna Hijau Sage & Cream
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  // Lokasi dikunci di Lantai 3
  static const String _lokasiTetap = 'Lantai 3 Fakultas Teknik UNIS';

  String? _selectedKategori;
  File? _fotoKerusakan;
  bool _isLoading = false;
  bool _isOffline = false;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  final List<String> _kategoriList = [
    'AC / Pendingin Ruangan',
    'Proyektor / LCD',
    'Meja & Kursi',
    'Lampu / Kelistrikan',
    'Komputer Lab / Jaringan',
    'Pintu / Jendela',
    'Lainnya',
  ];

  @override
  void initState() {
    super.initState();
    _pantauKoneksi();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _judulController.dispose();
    _deskripsiController.dispose();
    super.dispose();
  }

  Future<void> _pantauKoneksi() async {
    final onlineAwal = await OfflineSyncService.cekKoneksiInternet();
    if (mounted) {
      setState(() => _isOffline = !onlineAwal);
    }

    _connSub = Connectivity().onConnectivityChanged.listen((_) async {
      final online = await OfflineSyncService.cekKoneksiInternet();
      if (mounted && _isOffline != !online) {
        setState(() => _isOffline = !online);
      }
    });
  }

  Future<void> _ambilFoto(ImageSource source) async {
    FocusScope.of(context).unfocus();

    if (source == ImageSource.camera) {
      final status = await Permission.camera.request();
      if (!mounted) return;

      if (status.isPermanentlyDenied) {
        await _tampilkanDialogIzinKamera(permanen: true);
        return;
      }

      if (status.isDenied) {
        await _tampilkanDialogIzinKamera(permanen: false);
        return;
      }

      final String? fotoPath = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (context) => const KameraInAppScreen(),
        ),
      );
      if (fotoPath != null && mounted) {
        setState(() {
          _fotoKerusakan = File(fotoPath);
        });
      }
      return;
    }

    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(
        source: source,
        maxWidth: 800,
        imageQuality: 50,
      );
      if (pickedFile != null && mounted) {
        setState(() {
          _fotoKerusakan = File(pickedFile.path);
        });
      }
    } catch (e) {
      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.error,
        title: 'Gagal Membuka Media',
        message: 'Gagal membuka kamera atau galeri. Silakan coba lagi.',
      );
    }
  }

  Future<void> _tampilkanDialogIzinKamera({required bool permanen}) async {
    final aksi = await TechCareAlert.show(
      context,
      type: SweetAlertType.warning,
      title: 'Izin Kamera Ditolak',
      message: permanen
          ? 'Akses kamera diblokir secara permanen. Buka Pengaturan aplikasi lalu aktifkan izin Kamera agar dapat memotret bukti kerusakan.'
          : 'Aplikasi membutuhkan izin kamera untuk mengambil foto bukti kerusakan fasilitas. Izinkan kamera atau pilih foto dari Galeri.',
      confirmText: permanen ? 'Buka Pengaturan' : 'Izinkan Lagi',
      cancelText: 'Tutup',
    );

    if (aksi == true) {
      if (permanen) {
        await openAppSettings();
      } else {
        if (!mounted) return;
        await _ambilFoto(ImageSource.camera);
      }
    }
  }

  Future<void> _simpanDrafDenganNotif({
    required String uidPelapor,
    required String judul,
    required String kategori,
    required String deskripsi,
    required String fotoBase64,
    required String pesan,
  }) async {
    await OfflineSyncService.simpanDrafOffline(
      uidPelapor: uidPelapor,
      judul: judul,
      kategori: kategori,
      lokasi: _lokasiTetap,
      deskripsi: deskripsi,
      localFotoPath: _fotoKerusakan!.path,
      fotoBase64: fotoBase64,
    );

    if (!mounted) return;
    await TechCareAlert.show(
      context,
      type: SweetAlertType.info,
      title: 'Disimpan sebagai Draft',
      message: pesan,
    );
    if (!mounted) return;
    Navigator.pop(context, 'offline_saved');
  }

  Future<void> _kirimLaporan() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    if (_fotoKerusakan == null) {
      await TechCareAlert.show(
        context,
        type: SweetAlertType.warning,
        title: 'Foto Belum Diambil',
        message:
            'Foto bukti kerusakan wajib dilampirkan sebelum mengirim laporan.',
      );
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final String uidPelapor =
        FirebaseAuth.instance.currentUser?.uid ??
        prefs.getString('cached_uid') ??
        '';

    if (uidPelapor.isEmpty) {
      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.error,
        title: 'Sesi Tidak Ditemukan',
        message: 'Silakan login kembali sebelum membuat laporan.',
      );
      return;
    }

    final judul = _judulController.text.trim();
    final deskripsi = _deskripsiController.text.trim();
    final kategori = _selectedKategori ?? 'Lainnya';

    setState(() => _isLoading = true);
    String fotoBase64 = '';

    try {
      // Baca & validasi ukuran foto lebih dulu (berlaku untuk online & offline)
      final bytes = await _fotoKerusakan!.readAsBytes();
      fotoBase64 = base64Encode(bytes);

      if (fotoBase64.length > 900000) {
        if (!mounted) return;
        await TechCareAlert.show(
          context,
          type: SweetAlertType.warning,
          title: 'Ukuran Foto Terlalu Besar',
          message:
              'Silakan ambil ulang foto atau pilih gambar lain yang berukuran lebih kecil.',
        );
        return;
      }

      final bool isOnline = await OfflineSyncService.cekKoneksiInternet();
      if (mounted && _isOffline != !isOnline) {
        setState(() => _isOffline = !isOnline);
      }

      if (!isOnline) {
        await _simpanDrafDenganNotif(
          uidPelapor: uidPelapor,
          judul: judul,
          kategori: kategori,
          deskripsi: deskripsi,
          fotoBase64: fotoBase64,
          pesan:
              'Laporan Anda "$judul" disimpan sebagai draft dan akan dikirim saat kembali online.',
        );
        return;
      }

      final firestore = FirebaseFirestore.instance;
      final Map<String, dynamic> logAwal = {
        'status': 'Baru',
        'catatan': 'Laporan berhasil dikirim dan menunggu ditinjau petugas.',
        'tanggal': Timestamp.now(),
        'oleh': 'Pelapor',
      };

      // Simpan data laporan ke Cloud Firestore dengan batas waktu agar tidak macet
      final docRef = await firestore
          .collection('pengaduan')
          .add({
            'uidPelapor': uidPelapor,
            'judul': judul,
            'kategori': kategori,
            'lokasi': _lokasiTetap,
            'deskripsi': deskripsi,
            'fotoBase64': fotoBase64,
            'status': 'Baru',
            'alasanPenolakan': '',
            'riwayatStatus': [logAwal],
            'tanggalDibuat': FieldValue.serverTimestamp(),
          })
          .timeout(const Duration(seconds: 12));

      final kodeId = docRef.id.length >= 6
          ? docRef.id.substring(0, 6).toUpperCase()
          : docRef.id.toUpperCase();

      // Kirim notifikasi ke Pelapor & Petugas
      bool notifGagal = false;
      try {
        await firestore.collection('notifikasi').add({
          'uidPenerima': uidPelapor,
          'targetRole': 'Pelapor',
          'docIdLaporan': docRef.id,
          'judulLaporan': judul,
          'judul': 'Laporan Terkirim',
          'pesan':
              'Laporan "$judul" (#$kodeId) telah terkirim dan diteruskan ke petugas untuk ditinjau.',
          'tipe': 'success',
          'statusLaporan': 'Baru',
          'sudahDibaca': false,
          'tanggalDibuat': FieldValue.serverTimestamp(),
        }).timeout(const Duration(seconds: 8));

        await firestore.collection('notifikasi').add({
          'uidPenerima': 'petugas',
          'targetRole': 'Petugas',
          'docIdLaporan': docRef.id,
          'judulLaporan': judul,
          'judul': 'Laporan Baru Masuk',
          'pesan':
              'Ada laporan baru "$judul" (#$kodeId) kategori $kategori di $_lokasiTetap.',
          'tipe': 'info',
          'statusLaporan': 'Baru',
          'sudahDibaca': false,
          'tanggalDibuat': FieldValue.serverTimestamp(),
        }).timeout(const Duration(seconds: 8));
      } catch (_) {
        notifGagal = true;
      }

      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.success,
        title: 'Laporan Terkirim!',
        message: notifGagal
            ? 'Laporan "$judul" (#$kodeId) berhasil masuk ke database, tetapi notifikasi belum tersimpan (periksa Firestore Rules koleksi notifikasi).'
            : 'Laporan "$judul" (#$kodeId) berhasil dikirim dan telah terhubung ke petugas untuk ditinjau.',
      );
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      // Koneksi putus mendadak saat mengirim -> otomatis simpan ke draft offline
      if (fotoBase64.isNotEmpty && OfflineSyncService.errorJaringan(e)) {
        await _simpanDrafDenganNotif(
          uidPelapor: uidPelapor,
          judul: judul,
          kategori: kategori,
          deskripsi: deskripsi,
          fotoBase64: fotoBase64,
          pesan:
              'Koneksi internet terputus saat mengirim. Laporan Anda "$judul" disimpan sebagai draft dan bisa disinkronkan di menu Riwayat saat kembali online.',
        );
        return;
      }

      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.error,
        title: 'Gagal Mengirim',
        message: 'Terjadi kesalahan saat mengirim laporan: $e',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _creamBg,
      appBar: AppBar(
        backgroundColor: _sageDark,
        foregroundColor: _creamBg,
        title: const Text(
          'Buat Laporan',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_isOffline) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFFD97706).withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.airplanemode_active_rounded,
                        color: Color(0xFFB45309),
                        size: 20,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Mode Offline aktif. Laporan & foto akan disimpan sebagai draft dan dikirim saat internet kembali.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Judul Laporan
              _buildLabel('Judul Kerusakan'),
              TextFormField(
                controller: _judulController,
                decoration: _inputDecoration('Contoh: AC tidak dingin'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Judul wajib diisi' : null,
              ),
              const SizedBox(height: 16),

              // Kategori
              _buildLabel('Kategori Fasilitas'),
              DropdownButtonFormField<String>(
                initialValue: _selectedKategori,
                decoration: _inputDecoration('Pilih kategori kerusakan'),
                items: _kategoriList
                    .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                    .toList(),
                onChanged: (v) => setState(() => _selectedKategori = v),
                validator: (v) => v == null ? 'Pilih kategori fasilitas' : null,
              ),
              const SizedBox(height: 16),

              // Lokasi Tetap (Lantai 3)
              _buildLabel('Lokasi Gedung'),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: _sagePrimary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _sagePrimary.withValues(alpha: 0.25),
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      color: _sagePrimary,
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Text(
                      _lokasiTetap,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: _textDark,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Ruangan & Deskripsi Kerusakan
              _buildLabel('Ruangan & Deskripsi Kerusakan'),
              TextFormField(
                controller: _deskripsiController,
                maxLines: 3,
                decoration: _inputDecoration(
                  'Contoh: Ruang FT-302 barisan belakang, AC bocor dan tidak dingin...',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Deskripsi wajib diisi'
                    : null,
              ),
              const SizedBox(height: 16),

              // Foto Kerusakan
              _buildLabel('Foto Bukti Kerusakan'),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _creamCard,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _sagePrimary.withValues(alpha: 0.25),
                  ),
                ),
                child: Column(
                  children: [
                    if (_fotoKerusakan != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          _fotoKerusakan!,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Column(
                          children: [
                            Icon(
                              Icons.camera_alt_outlined,
                              size: 40,
                              color: _sagePrimary.withValues(alpha: 0.6),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Belum ada foto kerusakan',
                              style: TextStyle(
                                color: _textDark.withValues(alpha: 0.6),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _ambilFoto(ImageSource.camera),
                            icon:
                                const Icon(Icons.camera_alt_rounded, size: 18),
                            label: const Text('Kamera'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _sageDark,
                              side: const BorderSide(color: _sagePrimary),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _ambilFoto(ImageSource.gallery),
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 18,
                            ),
                            label: const Text('Galeri'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _sageDark,
                              side: const BorderSide(color: _sagePrimary),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Tombol Kirim / Simpan Draft Offline
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _kirimLaporan,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _isOffline
                        ? const Color(0xFFD97706)
                        : _sagePrimary,
                    foregroundColor: _creamCard,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: _creamCard,
                            strokeWidth: 2.5,
                          ),
                        )
                      : Text(
                          _isOffline
                              ? 'Simpan sebagai Draft'
                              : 'Kirim Laporan',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: _textDark,
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: _textDark.withValues(alpha: 0.35),
        fontSize: 14,
      ),
      filled: true,
      fillColor: _creamCard,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: _sagePrimary.withValues(alpha: 0.25)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _sagePrimary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFB33A3A)),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFB33A3A), width: 1.5),
      ),
    );
  }
}