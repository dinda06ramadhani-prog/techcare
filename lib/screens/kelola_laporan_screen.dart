import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/offline_sync_service.dart';
import '../services/offline_petugas_service.dart';
import '../widgets/sweet_alert.dart';
import 'kamera_in_app_screen.dart';

class KelolaLaporanScreen extends StatefulWidget {
  const KelolaLaporanScreen({super.key});

  @override
  State<KelolaLaporanScreen> createState() => _KelolaLaporanScreenState();
}

class _KelolaLaporanScreenState extends State<KelolaLaporanScreen> {
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  final GlobalKey _aksiCardKey = GlobalKey();

  bool _isSaving = false;
  bool _isOffline = false;
  String _namaPetugas = 'Petugas';

  String _cachedFotoBase64 = '';
  Uint8List? _cachedImageBytes;

  String _cachedUidPelapor = '';
  Future<DocumentSnapshot>? _pelaporFuture;

  @override
  void initState() {
    super.initState();
    _muatNamaPetugas();
    _cekKoneksi();
  }

  Future<void> _cekKoneksi() async {
    final online = await OfflineSyncService.cekKoneksiInternet();
    if (mounted) {
      setState(() => _isOffline = !online);
    }
  }

  Future<void> _muatNamaPetugas() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // 1. Baca dari cache lokal lebih dulu (aman saat mode pesawat)
    final cachedNama = await OfflineSyncService.ambilCacheNama(user.uid);
    if (cachedNama != null && cachedNama.trim().isNotEmpty && mounted) {
      setState(() => _namaPetugas = 'Petugas (${cachedNama.trim()})');
    }

    // 2. Perbarui dari Firestore jika online
    try {
      final doc = await FirebaseFirestore.instance
          .collection('pengguna')
          .doc(user.uid)
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(const Duration(seconds: 4));
      final data = doc.data() ?? {};
      final nama = (data['nama'] ?? data['namaLengkap'] ?? '').toString().trim();
      if (nama.isNotEmpty && mounted) {
        setState(() => _namaPetugas = 'Petugas ($nama)');
      }
    } catch (_) {}
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'selesai':
        return const Color(0xFF2E7D32);
      case 'diterima':
        return const Color(0xFF0F766E);
      case 'diproses':
      case 'diverifikasi':
      case 'sedang ditinjau':
        return const Color(0xFFD97706);
      case 'ditolak':
        return const Color(0xFFB33A3A);
      default:
        return _sagePrimary;
    }
  }

  IconData _statusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'selesai':
        return Icons.check_circle_rounded;
      case 'diterima':
        return Icons.thumb_up_alt_rounded;
      case 'diproses':
        return Icons.build_rounded;
      case 'diverifikasi':
        return Icons.verified_rounded;
      case 'sedang ditinjau':
        return Icons.manage_search_rounded;
      case 'ditolak':
        return Icons.cancel_rounded;
      default:
        return Icons.send_rounded;
    }
  }

  int _tahapIndex(String status) {
    switch (status.toLowerCase()) {
      case 'selesai':
        return 3;
      case 'diterima':
      case 'diproses':
        return 2;
      case 'sedang ditinjau':
      case 'diverifikasi':
        return 1;
      case 'ditolak':
        return -1;
      default:
        return 0;
    }
  }

  String _catatanDefault(String status) {
    switch (status.toLowerCase()) {
      case 'sedang ditinjau':
        return 'Laporan telah diverifikasi dan sedang ditinjau oleh petugas.';
      case 'diverifikasi':
        return 'Kerusakan telah diverifikasi oleh petugas.';
      case 'diterima':
        return 'Laporan diterima dan dijadwalkan untuk ditindaklanjuti.';
      case 'diproses':
        return 'Perbaikan fasilitas sedang dikerjakan oleh petugas.';
      case 'selesai':
        return 'Perbaikan fasilitas telah selesai dilakukan beserta foto bukti.';
      default:
        return 'Status laporan diperbarui menjadi $status.';
    }
  }

  String _tipeNotifikasi(String status) {
    switch (status.toLowerCase()) {
      case 'selesai':
      case 'diterima':
        return 'success';
      case 'ditolak':
        return 'error';
      case 'diproses':
        return 'warning';
      default:
        return 'info';
    }
  }

  String _judulNotifikasi(String status) {
    switch (status.toLowerCase()) {
      case 'sedang ditinjau':
        return 'Laporan Sedang Ditinjau';
      case 'diverifikasi':
        return 'Laporan Diverifikasi';
      case 'diterima':
        return 'Laporan Diterima';
      case 'diproses':
        return 'Laporan Sedang Diproses';
      case 'selesai':
        return 'Laporan Selesai Diperbaiki';
      case 'ditolak':
        return 'Laporan Ditolak';
      default:
        return 'Status Laporan Diperbarui';
    }
  }

  String _kodeId(String docId) {
    return docId.length >= 6
        ? docId.substring(0, 6).toUpperCase()
        : docId.toUpperCase();
  }

  String _formatTanggal(dynamic timestamp) {
    DateTime? dt;
    if (timestamp is Timestamp) {
      dt = timestamp.toDate();
    } else if (timestamp is String) {
      dt = DateTime.tryParse(timestamp);
    }
    if (dt == null) return '-';
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm/${dt.year} • $hh:$min';
  }

  List<_AlurItem> _parseRiwayat(Map<String, dynamic> data) {
    final List<_AlurItem> hasil = [];
    final raw = data['riwayatStatus'];

    if (raw is List && raw.isNotEmpty) {
      for (final item in raw) {
        if (item is Map) {
          hasil.add(
            _AlurItem(
              status: (item['status'] ?? 'Baru').toString(),
              catatan: (item['catatan'] ?? '').toString(),
              oleh: (item['oleh'] ?? 'Petugas').toString(),
              tanggal: item['tanggal'],
            ),
          );
        }
      }
      hasil.sort((a, b) => a.tanggalMs.compareTo(b.tanggalMs));
      return hasil;
    }

    hasil.add(
      _AlurItem(
        status: 'Baru',
        catatan: 'Laporan dikirim oleh pelapor.',
        oleh: 'Pelapor',
        tanggal: data['tanggalDibuat'],
      ),
    );
    final statusSekarang = (data['status'] ?? 'Baru').toString();
    if (statusSekarang.toLowerCase() != 'baru') {
      final alasan = (data['alasanPenolakan'] ?? '').toString().trim();
      hasil.add(
        _AlurItem(
          status: statusSekarang,
          catatan: alasan.isNotEmpty ? alasan : _catatanDefault(statusSekarang),
          oleh: 'Petugas',
          tanggal: data['tanggalDiperbarui'] ?? data['tanggalDibuat'],
        ),
      );
    }
    return hasil;
  }

  Uint8List? _decodeFoto(String base64Str) {
    if (base64Str.isEmpty) {
      _cachedFotoBase64 = '';
      _cachedImageBytes = null;
      return null;
    }
    if (base64Str != _cachedFotoBase64) {
      _cachedFotoBase64 = base64Str;
      try {
        _cachedImageBytes = base64Decode(base64Str);
      } catch (_) {
        _cachedImageBytes = null;
      }
    }
    return _cachedImageBytes;
  }

  void _bukaFotoFullscreen(BuildContext context, Uint8List imageBytes) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            InteractiveViewer(
              child: Image.memory(
                imageBytes,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'Gagal memuat gambar',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close, color: Colors.white, size: 28),
            ),
          ],
        ),
      ),
    );
  }

  void _scrollKeAksi() {
    final targetContext = _aksiCardKey.currentContext;
    if (targetContext != null) {
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _simpanPerubahanStatus({
    required String docId,
    required Map<String, dynamic> currentData,
    required String statusBaru,
    String alasanPenolakan = '',
    String catatanManual = '',
    File? fotoBuktiSelesai,
    bool hanyaUpdateFotoBukti = false,
  }) async {
    if (_isSaving) return;

    final isDitolak = statusBaru == 'Ditolak';
    final isSelesai = statusBaru == 'Selesai';
    final catatanLog = isDitolak
        ? alasanPenolakan.trim()
        : (catatanManual.trim().isNotEmpty
            ? catatanManual.trim()
            : _catatanDefault(statusBaru));

    final judulLaporan = (currentData['judul'] ?? 'Tanpa Judul').toString();
    final uidPelapor = (currentData['uidPelapor'] ?? '').toString();
    final kode = _kodeId(docId);

    setState(() => _isSaving = true);
    String fotoSelesaiBase64 = '';

    try {
      // Baca & validasi ukuran foto bukti selesai lebih dulu (berlaku online & offline)
      if (fotoBuktiSelesai != null) {
        final bytes = await fotoBuktiSelesai.readAsBytes();
        fotoSelesaiBase64 = base64Encode(bytes);
        if (fotoSelesaiBase64.length > 900000) {
          if (!mounted) return;
          await TechCareAlert.show(
            context,
            type: SweetAlertType.warning,
            title: 'Ukuran Foto Terlalu Besar',
            message:
                'Foto bukti selesai melebihi batas ukuran Firestore. Silakan ambil ulang foto yang lebih ringan.',
          );
          return;
        }
      }

      // Cek koneksi internet (mode pesawat / offline)
      final bool isOnline = await OfflineSyncService.cekKoneksiInternet();
      if (mounted && _isOffline != !isOnline) {
        setState(() => _isOffline = !isOnline);
      }

      if (!isOnline) {
        await OfflinePetugasService.simpanAksiStatusOffline(
          docId: docId,
          statusBaru: statusBaru,
          catatan: catatanLog,
          alasanPenolakan: alasanPenolakan.trim(),
          fotoSelesaiBase64: fotoSelesaiBase64,
          namaPetugas: _namaPetugas,
          judulLaporan: judulLaporan,
          uidPelapor: uidPelapor,
        );

        if (!mounted) return;
        await TechCareAlert.show(
          context,
          type: SweetAlertType.info,
          title: 'Tersimpan Offline',
          message:
              'Perangkat sedang offline / mode pesawat. Perubahan status "$statusBaru" disimpan di antrean lokal dan otomatis dikirim ke server saat internet kembali.',
        );
        return;
      }

      final user = FirebaseAuth.instance.currentUser;
      final firestore = FirebaseFirestore.instance;

      // Simpan foto bukti selesai di koleksi terpisah agar tidak melewati batas 1 MiB Firestore
      if (fotoSelesaiBase64.isNotEmpty) {
        await firestore
            .collection('bukti_selesai')
            .doc(docId)
            .set({
              'docIdLaporan': docId,
              'fotoBase64': fotoSelesaiBase64,
              'catatan': catatanLog,
              'oleh': _namaPetugas,
              if (user != null) 'uidPetugas': user.uid,
              'tanggalSelesai': FieldValue.serverTimestamp(),
            })
            .timeout(const Duration(seconds: 12));
      }

      if (hanyaUpdateFotoBukti) {
        await firestore
            .collection('pengaduan')
            .doc(docId)
            .update({
              'adaFotoSelesai': true,
              'catatanSelesai': catatanLog,
              'tanggalDiperbarui': FieldValue.serverTimestamp(),
            })
            .timeout(const Duration(seconds: 12));

        if (!mounted) return;
        await TechCareAlert.show(
          context,
          type: SweetAlertType.success,
          title: 'Bukti Diperbarui',
          message: 'Foto bukti selesai perbaikan berhasil diperbarui.',
        );
        return;
      }

      final Map<String, dynamic> entryBaru = {
        'status': statusBaru,
        'catatan': catatanLog,
        'tanggal': Timestamp.now(),
        'oleh': _namaPetugas,
      };

      final existingRaw = currentData['riwayatStatus'];
      final bool adaRiwayat = existingRaw is List && existingRaw.isNotEmpty;

      final Map<String, dynamic> updatePayload = {
        'status': statusBaru,
        'alasanPenolakan': isDitolak ? alasanPenolakan.trim() : '',
        'tanggalDiperbarui': FieldValue.serverTimestamp(),
        if (user != null) 'uidPetugas': user.uid,
        if (isSelesai) 'tanggalSelesai': FieldValue.serverTimestamp(),
        if (isSelesai && fotoSelesaiBase64.isNotEmpty) 'adaFotoSelesai': true,
        if (isSelesai) 'catatanSelesai': catatanLog,
      };

      if (adaRiwayat) {
        updatePayload['riwayatStatus'] = FieldValue.arrayUnion([entryBaru]);
      } else {
        final Map<String, dynamic> entryAwal = {
          'status': 'Baru',
          'catatan': 'Laporan dikirim oleh pelapor.',
          'tanggal': currentData['tanggalDibuat'] ?? Timestamp.now(),
          'oleh': 'Pelapor',
        };
        updatePayload['riwayatStatus'] = [entryAwal, entryBaru];
      }

      await firestore
          .collection('pengaduan')
          .doc(docId)
          .update(updatePayload)
          .timeout(const Duration(seconds: 12));

      // Kirim notifikasi ke Pelapor
      bool notifGagal = false;
      if (uidPelapor.isNotEmpty) {
        try {
          await firestore
              .collection('notifikasi')
              .add({
                'uidPenerima': uidPelapor,
                'targetRole': 'Pelapor',
                'docIdLaporan': docId,
                'judulLaporan': judulLaporan,
                'judul': _judulNotifikasi(statusBaru),
                'pesan': 'Laporan "$judulLaporan" (#$kode): $catatanLog',
                'tipe': _tipeNotifikasi(statusBaru),
                'statusLaporan': statusBaru,
                'sudahDibaca': false,
                'tanggalDibuat': FieldValue.serverTimestamp(),
              })
              .timeout(const Duration(seconds: 8));
        } catch (_) {
          notifGagal = true;
        }
      }

      if (!mounted) return;
      String pesanSukses = '';
      if (statusBaru == 'Sedang Ditinjau') {
        pesanSukses = notifGagal
            ? 'Laporan masuk tahap Ditinjau, namun notifikasi belum terkirim.'
            : 'Laporan telah diverifikasi dan masuk halaman Ditinjau. Notifikasi dikirim ke pelapor.';
      } else if (statusBaru == 'Selesai') {
        pesanSukses = notifGagal
            ? 'Laporan ditandai Selesai beserta bukti foto, namun notifikasi belum terkirim.'
            : 'Laporan ditandai Selesai! Foto bukti perbaikan sudah tampil di halaman pelapor.';
      } else if (statusBaru == 'Ditolak') {
        pesanSukses = notifGagal
            ? 'Laporan ditolak dengan alasan tertulis, namun notifikasi belum terkirim.'
            : 'Laporan ditolak dan alasan penolakan telah dikirim ke pelapor.';
      } else {
        pesanSukses = notifGagal
            ? 'Status berubah menjadi "$statusBaru", namun notifikasi belum terkirim.'
            : 'Status berubah menjadi "$statusBaru" dan notifikasi dikirim ke pelapor.';
      }

      await TechCareAlert.show(
        context,
        type: notifGagal ? SweetAlertType.warning : SweetAlertType.success,
        title: statusBaru == 'Sedang Ditinjau'
            ? 'Masuk Tahap Ditinjau'
            : (statusBaru == 'Selesai'
                ? 'Perbaikan Selesai'
                : (statusBaru == 'Ditolak'
                    ? 'Laporan Ditolak'
                    : 'Status Diperbarui')),
        message: pesanSukses,
      );
    } catch (e) {
      // Koneksi putus mendadak saat menyimpan -> otomatis simpan ke antrean offline
      if (OfflineSyncService.errorJaringan(e)) {
        await OfflinePetugasService.simpanAksiStatusOffline(
          docId: docId,
          statusBaru: statusBaru,
          catatan: catatanLog,
          alasanPenolakan: alasanPenolakan.trim(),
          fotoSelesaiBase64: fotoSelesaiBase64,
          namaPetugas: _namaPetugas,
          judulLaporan: judulLaporan,
          uidPelapor: uidPelapor,
        );
        if (!mounted) return;
        await TechCareAlert.show(
          context,
          type: SweetAlertType.info,
          title: 'Tersimpan Offline',
          message:
              'Koneksi internet terputus saat menyimpan. Perubahan status "$statusBaru" otomatis masuk ke antrean offline.',
        );
        return;
      }

      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.error,
        title: 'Gagal Menyimpan',
        message: 'Gagal memperbarui laporan: $e',
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _prosesVerifikasi(
    String docId,
    Map<String, dynamic> data,
  ) async {
    final catatan = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogCatatanAksi(
        judul: 'Verifikasi & Tinjau Laporan',
        deskripsi:
            'Laporan akan langsung masuk ke tahap Ditinjau dan pelapor menerima notifikasi.',
        hint: 'Catatan awal peninjauan (opsional)...',
        labelTombol: 'Verifikasi Sekarang',
        warnaTombol: Color(0xFFD97706),
        wajibIsi: false,
      ),
    );
    if (catatan == null || !mounted) return;

    await _simpanPerubahanStatus(
      docId: docId,
      currentData: data,
      statusBaru: 'Sedang Ditinjau',
      catatanManual: catatan,
    );
  }

  Future<void> _prosesPengerjaan(
    String docId,
    Map<String, dynamic> data,
  ) async {
    final catatan = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogCatatanAksi(
        judul: 'Mulai Proses Perbaikan',
        deskripsi:
            'Tandai bahwa fasilitas sedang dikerjakan atau teknisi sudah dijadwalkan.',
        hint: 'Contoh: Teknisi mengganti kapasitor AC sore ini...',
        labelTombol: 'Mulai Proses',
        warnaTombol: Color(0xFF0F766E),
        wajibIsi: false,
      ),
    );
    if (catatan == null || !mounted) return;

    await _simpanPerubahanStatus(
      docId: docId,
      currentData: data,
      statusBaru: 'Diproses',
      catatanManual: catatan,
    );
  }

  Future<void> _prosesTolak(
    String docId,
    Map<String, dynamic> data,
  ) async {
    final alasan = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogCatatanAksi(
        judul: 'Tolak Laporan',
        deskripsi:
            'Petugas wajib menuliskan alasan deskripsi penolakan agar pelapor memahami penyebabnya.',
        hint:
            'Contoh: Foto kurang jelas, bukan fasilitas lantai 3 FT, atau duplikat...',
        labelTombol: 'Konfirmasi Tolak',
        warnaTombol: Color(0xFFB33A3A),
        wajibIsi: true,
      ),
    );
    if (alasan == null || !mounted) return;

    await _simpanPerubahanStatus(
      docId: docId,
      currentData: data,
      statusBaru: 'Ditolak',
      alasanPenolakan: alasan,
    );
  }

  Future<void> _prosesSelesai(
    String docId,
    Map<String, dynamic> data, {
    bool hanyaUpdateFoto = false,
  }) async {
    final hasil = await showModalBottomSheet<_HasilBuktiSelesai>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SheetBuktiSelesai(
        hanyaUpdateFoto: hanyaUpdateFoto,
      ),
    );
    if (hasil == null || !mounted) return;

    await _simpanPerubahanStatus(
      docId: docId,
      currentData: data,
      statusBaru: 'Selesai',
      catatanManual: hasil.catatan,
      fotoBuktiSelesai: hasil.file,
      hanyaUpdateFotoBukti: hanyaUpdateFoto,
    );
  }

  @override
  Widget build(BuildContext context) {
    final docId = ModalRoute.of(context)?.settings.arguments as String?;

    if (docId == null || docId.isEmpty) {
      return Scaffold(
        backgroundColor: _creamBg,
        appBar: AppBar(
          backgroundColor: _sageDark,
          foregroundColor: _creamBg,
          title: const Text('Kelola Laporan'),
        ),
        body: const Center(
          child: Text('ID laporan tidak ditemukan.'),
        ),
      );
    }

    return Scaffold(
      backgroundColor: _creamBg,
      appBar: AppBar(
        backgroundColor: _sageDark,
        foregroundColor: _creamBg,
        title: const Text(
          'Kelola Laporan',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        elevation: 0,
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: FirebaseFirestore.instance
            .collection('pengaduan')
            .doc(docId)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _sagePrimary),
            );
          }

          if (snapshot.hasError) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Gagal memuat laporan. Pastikan akun memiliki akses Petugas.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          if (!snapshot.hasData || !snapshot.data!.exists) {
            return const Center(
              child: Text('Data laporan tidak ditemukan atau sudah dihapus.'),
            );
          }

          final data = snapshot.data!.data() as Map<String, dynamic>? ?? {};
          final judul = (data['judul'] ?? 'Tanpa Judul').toString();
          final kategori = (data['kategori'] ?? '-').toString();
          final lokasi =
              (data['lokasi'] ?? 'Lantai 3 Fakultas Teknik UNIS').toString();
          final deskripsi = (data['deskripsi'] ?? '-').toString();
          final statusDb = (data['status'] ?? 'Baru').toString();
          final alasanDb = (data['alasanPenolakan'] ?? '').toString();
          final uidPelapor = (data['uidPelapor'] ?? '').toString();
          final fotoBase64 = (data['fotoBase64'] ?? '').toString();
          final adaFotoSelesai = data['adaFotoSelesai'] == true;
          final tanggal = _formatTanggal(data['tanggalDibuat']);
          final tanggalUpdate = _formatTanggal(data['tanggalDiperbarui']);
          final badgeColor = _statusColor(statusDb);
          final riwayatList = _parseRiwayat(data);

          if (uidPelapor.isNotEmpty && uidPelapor != _cachedUidPelapor) {
            _cachedUidPelapor = uidPelapor;
            _pelaporFuture = FirebaseFirestore.instance
                .collection('pengguna')
                .doc(uidPelapor)
                .get(const GetOptions(source: Source.serverAndCache));
          }

          final imageBytes = _decodeFoto(fotoBase64);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isOffline) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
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
                          size: 18,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Mode Offline aktif. Perubahan status & foto bukti akan masuk antrean lokal dan otomatis terkirim saat online.',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF92400E),
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Header ID & Status Saat Ini
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _creamCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _sagePrimary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ID: #${_kodeId(docId)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _textDark.withValues(alpha: 0.6),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tanggal,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _textDark,
                              ),
                            ),
                            if (tanggalUpdate != '-') ...[
                              const SizedBox(height: 2),
                              Text(
                                'Diperbarui: $tanggalUpdate',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _textDark.withValues(alpha: 0.55),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          statusDb,
                          style: TextStyle(
                            color: badgeColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Bar Tahapan (bisa dipencet untuk menuju/menjalankan tahap)
                _buildInteractiveStageBar(docId, data, statusDb),
                const SizedBox(height: 12),

                // Panel Aksi Berbasis Tombol (Tanpa Dropdown)
                Container(
                  key: _aksiCardKey,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _creamCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: badgeColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: _buildPanelTombolAksi(
                    docId: docId,
                    data: data,
                    statusDb: statusDb,
                    alasanDb: alasanDb,
                  ),
                ),
                const SizedBox(height: 12),

                // Foto Bukti Selesai (jika sudah diunggah)
                if (adaFotoSelesai) ...[
                  _buildKartuBuktiSelesai(docId, data),
                  const SizedBox(height: 12),
                ],

                // Foto Bukti Kerusakan Awal
                if (imageBytes != null) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _creamCard,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _sagePrimary.withValues(alpha: 0.2),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Foto Bukti Kerusakan (Awal)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: _sageDark,
                          ),
                        ),
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: () => _bukaFotoFullscreen(context, imageBytes),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                Image.memory(
                                  imageBytes,
                                  height: 210,
                                  width: double.infinity,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(
                                    height: 160,
                                    color: _sageSoft,
                                    alignment: Alignment.center,
                                    child: const Text('Foto gagal dimuat'),
                                  ),
                                ),
                                Container(
                                  margin: const EdgeInsets.all(10),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.zoom_in,
                                        color: Colors.white,
                                        size: 14,
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'Perbesar',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Informasi Laporan & Pelapor
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _creamCard,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _sagePrimary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Informasi Laporan',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _sageDark,
                        ),
                      ),
                      const Divider(color: _sageSoft, height: 20),
                      if (_pelaporFuture != null)
                        FutureBuilder<DocumentSnapshot>(
                          future: _pelaporFuture,
                          builder: (context, pSnap) {
                            String pelaporText = 'Memuat...';
                            if (pSnap.connectionState == ConnectionState.done) {
                              final pData =
                                  pSnap.data?.data() as Map<String, dynamic>?;
                              final nama = (pData?['nama'] ??
                                      pData?['namaLengkap'] ??
                                      '')
                                  .toString()
                                  .trim();
                              final email = (pData?['email'] ?? '')
                                  .toString()
                                  .trim();
                              if (nama.isNotEmpty && email.isNotEmpty) {
                                pelaporText = '$nama ($email)';
                              } else if (nama.isNotEmpty) {
                                pelaporText = nama;
                              } else if (email.isNotEmpty) {
                                pelaporText = email;
                              } else {
                                pelaporText = uidPelapor.length >= 6
                                    ? 'UID: ${uidPelapor.substring(0, 6)}...'
                                    : uidPelapor;
                              }
                            }
                            return _buildInfoItem('Pelapor', pelaporText);
                          },
                        ),
                      _buildInfoItem('Judul Kerusakan', judul),
                      _buildInfoItem('Kategori Fasilitas', kategori),
                      _buildInfoItem('Lokasi Gedung', lokasi),
                      _buildInfoItem(
                        'Ruangan & Deskripsi Kerusakan',
                        deskripsi,
                        isLast: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Alur Pengerjaan (Timeline)
                _buildAlurPengerjaan(riwayatList),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildInteractiveStageBar(
    String docId,
    Map<String, dynamic> data,
    String statusDb,
  ) {
    final tahap = _tahapIndex(statusDb);
    final isDitolak = tahap == -1;

    final List<String> labels = [
      'Baru',
      'Ditinjau',
      'Diproses',
      'Selesai',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDitolak
              ? const Color(0xFFB33A3A).withValues(alpha: 0.35)
              : _sagePrimary.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++) ...[
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _isSaving
                    ? null
                    : () {
                        if (i == 1 && statusDb.toLowerCase() == 'baru') {
                          _prosesVerifikasi(docId, data);
                        } else if (i == 2 && (tahap == 1)) {
                          _prosesPengerjaan(docId, data);
                        } else if (i == 3 && (tahap == 1 || tahap == 2)) {
                          _prosesSelesai(docId, data);
                        } else {
                          _scrollKeAksi();
                        }
                      },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDitolak
                              ? const Color(0xFFB33A3A).withValues(alpha: 0.14)
                              : (i <= tahap ? _sagePrimary : _sageSoft),
                        ),
                        child: Icon(
                          isDitolak
                              ? Icons.close_rounded
                              : (i < tahap
                                  ? Icons.check_rounded
                                  : (i == tahap
                                      ? Icons.circle
                                      : Icons.circle_outlined)),
                          size: i == tahap && !isDitolak ? 10 : 14,
                          color: isDitolak
                              ? const Color(0xFFB33A3A)
                              : (i <= tahap
                                  ? Colors.white
                                  : _sageDark.withValues(alpha: 0.4)),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        labels[i],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              i <= tahap ? FontWeight.w700 : FontWeight.w500,
                          color: isDitolak
                              ? const Color(0xFFB33A3A)
                              : (i <= tahap
                                  ? _sageDark
                                  : _textDark.withValues(alpha: 0.5)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (i < labels.length - 1)
              Container(
                width: 14,
                height: 2,
                margin: const EdgeInsets.only(bottom: 18),
                color: isDitolak
                    ? const Color(0xFFB33A3A).withValues(alpha: 0.25)
                    : (i < tahap ? _sagePrimary : _sageSoft),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildPanelTombolAksi({
    required String docId,
    required Map<String, dynamic> data,
    required String statusDb,
    required String alasanDb,
  }) {
    final lower = statusDb.toLowerCase();

    if (lower == 'baru') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Tindak Lanjut Laporan Baru',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: _sageDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Pilih Verifikasi untuk langsung memindahkan laporan ke tahap Ditinjau, atau Tolak dengan alasan tertulis.',
            style: TextStyle(
              fontSize: 12,
              color: _textDark.withValues(alpha: 0.7),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _isSaving ? null : () => _prosesVerifikasi(docId, data),
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.verified_rounded, size: 19),
              label: const Text(
                'Verifikasi & Masuk Ditinjau',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD97706),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              onPressed: _isSaving ? null : () => _prosesTolak(docId, data),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text(
                'Tolak Laporan (Wajib Alasan)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB33A3A),
                side: const BorderSide(color: Color(0xFFB33A3A)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (lower == 'sedang ditinjau' || lower == 'diverifikasi') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(
                Icons.manage_search_rounded,
                color: Color(0xFFD97706),
                size: 19,
              ),
              SizedBox(width: 6),
              Text(
                'Sedang Ditinjau Petugas',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFB45309),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Pilih langkah berikutnya: mulai proses perbaikan, langsung tandai selesai (wajib foto bukti), atau tolak dengan alasan.',
            style: TextStyle(
              fontSize: 12,
              color: _textDark.withValues(alpha: 0.7),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving
                        ? null
                        : () => _prosesPengerjaan(docId, data),
                    icon: const Icon(Icons.build_rounded, size: 17),
                    label: const Text(
                      'Proses',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed:
                        _isSaving ? null : () => _prosesSelesai(docId, data),
                    icon: const Icon(Icons.check_circle_rounded, size: 17),
                    label: const Text(
                      'Selesai',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              onPressed: _isSaving ? null : () => _prosesTolak(docId, data),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text(
                'Tolak Laporan (Wajib Alasan)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB33A3A),
                side: const BorderSide(color: Color(0xFFB33A3A)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => Navigator.pop(context, 'Ditinjau'),
            icon: const Icon(Icons.list_alt_rounded, size: 16),
            label: const Text(
              'Kembali ke Daftar Ditinjau',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            style: TextButton.styleFrom(foregroundColor: _sageDark),
          ),
        ],
      );
    }

    if (lower == 'diterima' || lower == 'diproses') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.build_rounded, color: Color(0xFF0F766E), size: 19),
              SizedBox(width: 6),
              Text(
                'Sedang Dalam Proses Perbaikan',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F766E),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Setelah selesai diperbaiki, tekan Selesai dan lampirkan foto bukti perbaikan untuk halaman pelapor.',
            style: TextStyle(
              fontSize: 12,
              color: _textDark.withValues(alpha: 0.7),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 46,
            child: ElevatedButton.icon(
              onPressed: _isSaving ? null : () => _prosesSelesai(docId, data),
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text(
                'Tandai Selesai (+ Foto Bukti)',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              onPressed: _isSaving ? null : () => _prosesTolak(docId, data),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text(
                'Tolak Laporan (Wajib Alasan)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFB33A3A),
                side: const BorderSide(color: Color(0xFFB33A3A)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (lower == 'ditolak') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.cancel_rounded, color: Color(0xFFB33A3A), size: 19),
              SizedBox(width: 6),
              Text(
                'Laporan Ditolak',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFB33A3A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFB33A3A).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              alasanDb.isNotEmpty
                  ? 'Alasan penolakan: $alasanDb'
                  : 'Belum ada alasan penolakan tertulis.',
              style: const TextStyle(
                fontSize: 12.5,
                color: _textDark,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _isSaving ? null : () => _prosesVerifikasi(docId, data),
            icon: const Icon(Icons.replay_rounded, size: 18),
            label: const Text('Tinjau Ulang Laporan'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _sageDark,
              side: const BorderSide(color: _sagePrimary),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      );
    }

    // Status Selesai
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Icon(
              Icons.check_circle_rounded,
              color: Color(0xFF2E7D32),
              size: 19,
            ),
            SizedBox(width: 6),
            Text(
              'Perbaikan Telah Selesai',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFF2E7D32),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Laporan sudah ditutup dan tampil di Riwayat Admin serta halaman Pelapor.',
          style: TextStyle(
            fontSize: 12,
            color: _textDark.withValues(alpha: 0.7),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _isSaving
              ? null
              : () => _prosesSelesai(
                    docId,
                    data,
                    hanyaUpdateFoto: data['adaFotoSelesai'] == true,
                  ),
          icon: const Icon(Icons.camera_alt_outlined, size: 18),
          label: Text(
            data['adaFotoSelesai'] == true
                ? 'Perbarui Foto Bukti Selesai'
                : 'Unggah Foto Bukti Selesai',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF2E7D32),
            side: const BorderSide(color: Color(0xFF2E7D32)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildKartuBuktiSelesai(String docId, Map<String, dynamic> data) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('bukti_selesai')
          .doc(docId)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData || !snap.data!.exists) {
          return const SizedBox.shrink();
        }
        final bukti = snap.data!.data() as Map<String, dynamic>? ?? {};
        final fotoBase64 = (bukti['fotoBase64'] ?? '').toString();
        final catatan = (bukti['catatan'] ?? '').toString();
        final tanggal = _formatTanggal(bukti['tanggalSelesai']);
        if (fotoBase64.isEmpty) return const SizedBox.shrink();

        Uint8List? bytes;
        try {
          bytes = base64Decode(fotoBase64);
        } catch (_) {
          bytes = null;
        }
        if (bytes == null) return const SizedBox.shrink();

        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F8F2),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFF2E7D32).withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.verified_rounded,
                    color: Color(0xFF2E7D32),
                    size: 18,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Foto Bukti Selesai Diperbaiki',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                ],
              ),
              if (tanggal != '-') ...[
                const SizedBox(height: 2),
                Text(
                  'Diunggah: $tanggal',
                  style: TextStyle(
                    fontSize: 11,
                    color: _textDark.withValues(alpha: 0.6),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => _bukaFotoFullscreen(context, bytes!),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    bytes,
                    height: 200,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      height: 140,
                      color: _sageSoft,
                      alignment: Alignment.center,
                      child: const Text('Foto bukti gagal dimuat'),
                    ),
                  ),
                ),
              ),
              if (catatan.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  catatan,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: _textDark,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildAlurPengerjaan(List<_AlurItem> list) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _sagePrimary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Alur Pengerjaan',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: _sageDark,
            ),
          ),
          const Divider(color: _sageSoft, height: 20),
          for (int i = 0; i < list.length; i++)
            _buildTimelineRow(
              item: list[i],
              isLast: i == list.length - 1,
            ),
        ],
      ),
    );
  }

  Widget _buildTimelineRow({required _AlurItem item, required bool isLast}) {
    final color = _statusColor(item.status);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isLast ? color : color.withValues(alpha: 0.16),
                  ),
                  child: Icon(
                    _statusIcon(item.status),
                    size: 14,
                    color: isLast ? Colors.white : color,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: _sageSoft,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.status,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: isLast ? color : _textDark,
                          ),
                        ),
                      ),
                      if (isLast) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Terbaru',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_formatTanggal(item.tanggal)} • ${item.oleh}',
                    style: TextStyle(
                      fontSize: 11,
                      color: _textDark.withValues(alpha: 0.55),
                    ),
                  ),
                  if (item.catatan.trim().isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: item.status.toLowerCase() == 'ditolak'
                            ? const Color(0xFFB33A3A).withValues(alpha: 0.08)
                            : _creamBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.catatan,
                        style: TextStyle(
                          fontSize: 12,
                          color: item.status.toLowerCase() == 'ditolak'
                              ? const Color(0xFFB33A3A)
                              : _textDark.withValues(alpha: 0.8),
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem(String label, String value, {bool isLast = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: _textDark.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              color: _textDark,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _DialogCatatanAksi extends StatefulWidget {
  final String judul;
  final String deskripsi;
  final String hint;
  final String labelTombol;
  final Color warnaTombol;
  final bool wajibIsi;

  const _DialogCatatanAksi({
    required this.judul,
    required this.deskripsi,
    required this.hint,
    required this.labelTombol,
    required this.warnaTombol,
    required this.wajibIsi,
  });

  @override
  State<_DialogCatatanAksi> createState() => _DialogCatatanAksiState();
}

class _DialogCatatanAksiState extends State<_DialogCatatanAksi> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFFFDFBF7),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        widget.judul,
        style: const TextStyle(
          fontSize: 16.5,
          fontWeight: FontWeight.bold,
          color: Color(0xFF233029),
        ),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.deskripsi,
              style: TextStyle(
                fontSize: 12.5,
                color: const Color(0xFF233029).withValues(alpha: 0.78),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: widget.hint,
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  color: const Color(0xFF233029).withValues(alpha: 0.35),
                ),
                filled: true,
                fillColor: const Color(0xFFF6F2E9),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: Color(0xFF6B8E78)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: const Color(0xFF6B8E78).withValues(alpha: 0.35),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: widget.warnaTombol, width: 1.5),
                ),
              ),
              validator: (v) {
                if (widget.wajibIsi && (v == null || v.trim().isEmpty)) {
                  return 'Alasan penolakan wajib diisi';
                }
                if (widget.wajibIsi && v!.trim().length < 5) {
                  return 'Tuliskan alasan minimal 5 karakter';
                }
                return null;
                },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(
            'Batal',
            style: TextStyle(color: Color(0xFF233029)),
          ),
        ),
        ElevatedButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.pop(context, _controller.text.trim());
            }
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: widget.warnaTombol,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: Text(widget.labelTombol),
        ),
      ],
    );
  }
}

class _HasilBuktiSelesai {
  final File file;
  final String catatan;

  const _HasilBuktiSelesai({required this.file, required this.catatan});
}

class _SheetBuktiSelesai extends StatefulWidget {
  final bool hanyaUpdateFoto;

  const _SheetBuktiSelesai({required this.hanyaUpdateFoto});

  @override
  State<_SheetBuktiSelesai> createState() => _SheetBuktiSelesaiState();
}

class _SheetBuktiSelesaiState extends State<_SheetBuktiSelesai> {
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  final _catatanController = TextEditingController();
  File? _fotoBukti;

  @override
  void dispose() {
    _catatanController.dispose();
    super.dispose();
  }

  Future<void> _ambilFoto(ImageSource source) async {
    FocusScope.of(context).unfocus();

    if (source == ImageSource.camera) {
      final status = await Permission.camera.request();
      if (!mounted) return;
      if (status.isPermanentlyDenied) {
        await TechCareAlert.show(
          context,
          type: SweetAlertType.warning,
          title: 'Izin Kamera Ditolak',
          message:
              'Aktifkan izin kamera pada Pengaturan aplikasi untuk memotret bukti perbaikan.',
        );
        await openAppSettings();
        return;
      }
      if (status.isDenied) return;

      final String? path = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => const KameraInAppScreen()),
      );
      if (path != null && mounted) {
        setState(() => _fotoBukti = File(path));
      }
      return;
    }

    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        imageQuality: 50,
      );
      if (picked != null && mounted) {
        setState(() => _fotoBukti = File(picked.path));
      }
    } catch (_) {
      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.error,
        title: 'Gagal Membuka Galeri',
        message: 'Silakan coba pilih foto kembali.',
      );
    }
  }

  Future<void> _konfirmasi() async {
    if (_fotoBukti == null) {
      await TechCareAlert.show(
        context,
        type: SweetAlertType.warning,
        title: 'Foto Bukti Wajib',
        message:
            'Lampirkan foto bukti fasilitas yang sudah diperbaiki sebelum menyelesaikan laporan.',
      );
      return;
    }

    Navigator.pop(
      context,
      _HasilBuktiSelesai(
        file: _fotoBukti!,
        catatan: _catatanController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + bottomInset),
      decoration: const BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: _textDark.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.hanyaUpdateFoto
                  ? 'Perbarui Foto Bukti Selesai'
                  : 'Konfirmasi Selesai Perbaikan',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: _sageDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Foto bukti selesai akan langsung tampil pada halaman Detail Laporan pelapor.',
              style: TextStyle(
                fontSize: 12.5,
                color: _textDark.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _creamBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _sagePrimary.withValues(alpha: 0.25),
                ),
              ),
              child: Column(
                children: [
                  if (_fotoBukti != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.file(
                        _fotoBukti!,
                        height: 170,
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
                            Icons.add_a_photo_outlined,
                            size: 38,
                            color: _sagePrimary.withValues(alpha: 0.65),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Belum ada foto bukti selesai (wajib)',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: _textDark.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _ambilFoto(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_rounded, size: 17),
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
                            size: 17,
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
            const SizedBox(height: 12),
            TextField(
              controller: _catatanController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: 'Catatan Perbaikan (Opsional)',
                hintText: 'Contoh: AC sudah dibersihkan dan kembali dingin...',
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  color: _textDark.withValues(alpha: 0.35),
                ),
                filled: true,
                fillColor: _creamBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: _sagePrimary.withValues(alpha: 0.3),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: _sagePrimary.withValues(alpha: 0.3),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _konfirmasi,
                icon: const Icon(Icons.check_circle_rounded, size: 19),
                label: Text(
                  widget.hanyaUpdateFoto
                      ? 'Simpan Foto Bukti'
                      : 'Konfirmasi Selesai',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlurItem {
  final String status;
  final String catatan;
  final String oleh;
  final dynamic tanggal;

  const _AlurItem({
    required this.status,
    required this.catatan,
    required this.oleh,
    required this.tanggal,
  });

  int get tanggalMs {
    if (tanggal is Timestamp) {
      return (tanggal as Timestamp).millisecondsSinceEpoch;
    }
    if (tanggal is String) {
      return DateTime.tryParse(tanggal as String)?.millisecondsSinceEpoch ?? 0;
    }
    return 0;
  }
}