import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../services/offline_sync_service.dart';
import '../widgets/sweet_alert.dart';

class RiwayatScreen extends StatefulWidget {
  const RiwayatScreen({super.key});

  @override
  State<RiwayatScreen> createState() => _RiwayatScreenState();
}

class _RiwayatScreenState extends State<RiwayatScreen> {
  // Palet warna Hijau Sage & Cream
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  String _selectedStatus = 'Semua';
  String _selectedKategori = 'Semua';
  List<DrafMap> _drafOffline = [];
  bool _isOffline = false;
  bool _isSyncing = false;

  final Map<String, Uint8List?> _drafImageCache = {};
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  Stream<QuerySnapshot>? _pengaduanStream;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  final List<String> _statusOptions = const [
    'Semua',
    'Offline',
    'Baru',
    'Ditinjau',
    'Diproses',
    'Selesai',
    'Ditolak',
  ];

  final List<String> _kategoriOptions = const [
    'Semua',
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
    final uid = _currentUser?.uid ?? '';
    if (uid.isNotEmpty) {
      _pengaduanStream = FirebaseFirestore.instance
          .collection('pengaduan')
          .where('uidPelapor', isEqualTo: uid)
          .snapshots();
    }
    _initData();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    super.dispose();
  }

  Future<void> _initData() async {
    await _muatDrafOffline();
    await _cekStatusKoneksi();

    _connSub = Connectivity().onConnectivityChanged.listen((_) async {
      await _cekStatusKoneksi(autoSync: true);
    });
  }

  Future<void> _cekStatusKoneksi({bool autoSync = false}) async {
    final online = await OfflineSyncService.cekKoneksiInternet();
    if (!mounted) return;
    setState(() => _isOffline = !online);

    if (autoSync && online && _drafOffline.isNotEmpty && !_isSyncing) {
      await _sinkronkanDraf(otomatis: true);
    }
  }

  Future<void> _muatDrafOffline() async {
    final uid = _currentUser?.uid;
    final hasil = await OfflineSyncService.ambilDaftarDraf(uidPelapor: uid);
    if (!mounted) return;

    final validIds = hasil.map(OfflineSyncService.idDariDraf).toSet();
    _drafImageCache.removeWhere((key, _) => !validIds.contains(key));

    setState(() => _drafOffline = hasil);
  }

  Future<void> _sinkronkanDraf({bool otomatis = false}) async {
    if (_isSyncing) return;

    setState(() => _isSyncing = true);
    try {
      final hasil = await OfflineSyncService.sinkronkanSemuaDraf(
        uidPelapor: _currentUser?.uid,
      );
      await _muatDrafOffline();
      final online = await OfflineSyncService.cekKoneksiInternet();
      if (!mounted) return;
      setState(() => _isOffline = !online);

      if (hasil.sedangBerjalan) return;

      if (hasil.offline && hasil.sukses == 0) {
        if (!otomatis) {
          await TechCareAlert.show(
            context,
            type: SweetAlertType.warning,
            title: 'Masih Offline',
            message:
                'Matikan mode pesawat atau hubungkan internet terlebih dahulu untuk menyinkronkan laporan.',
          );
        }
        return;
      }

      if (otomatis && hasil.sukses == 0) return;

      if (hasil.sukses == 0 && hasil.gagal == 0 && hasil.terlaluBesar == 0) {
        return;
      }

      final pesanBagian = <String>['Berhasil: ${hasil.sukses}'];
      if (hasil.gagal > 0) pesanBagian.add('Gagal: ${hasil.gagal}');
      if (hasil.terlaluBesar > 0) {
        pesanBagian.add('Foto terlalu besar: ${hasil.terlaluBesar}');
      }

      await TechCareAlert.show(
        context,
        type: (hasil.gagal > 0 || hasil.terlaluBesar > 0)
            ? SweetAlertType.warning
            : SweetAlertType.success,
        title: otomatis ? 'Sinkronisasi Otomatis' : 'Sinkronisasi Selesai',
        message: hasil.terlaluBesar > 0
            ? '${pesanBagian.join(' • ')}.\nHapus draf dengan foto terlalu besar lalu buat ulang dengan foto lebih kecil.'
            : pesanBagian.join(' • '),
      );
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _konfirmasiHapusDraf(DrafMap draf) async {
    final judul = (draf['judul'] ?? 'Tanpa Judul').toString();
    final idDraf = OfflineSyncService.idDariDraf(draf);

    final hapus = await TechCareAlert.show(
      context,
      type: SweetAlertType.warning,
      title: 'Hapus Draf Offline?',
      message:
          'Laporan "$judul" yang belum terkirim akan dihapus permanen dari perangkat ini.',
      confirmText: 'Hapus',
      cancelText: 'Batal',
    );

    if (hapus == true) {
      await OfflineSyncService.hapusDraf(idDraf);
      await _muatDrafOffline();
    }
  }

  Uint8List? _decodeFotoDraf(String idDraf, DrafMap draf) {
    if (_drafImageCache.containsKey(idDraf)) {
      return _drafImageCache[idDraf];
    }
    final b64 = (draf['fotoBase64'] ?? '').toString();
    if (b64.isEmpty) {
      _drafImageCache[idDraf] = null;
      return null;
    }
    try {
      final bytes = base64Decode(b64);
      _drafImageCache[idDraf] = bytes;
      return bytes;
    } catch (_) {
      _drafImageCache[idDraf] = null;
      return null;
    }
  }

  Widget _buildPreviewFotoDraf(DrafMap draf, {double size = 58}) {
    final idDraf = OfflineSyncService.idDariDraf(draf);
    final bytes = _decodeFotoDraf(idDraf, draf);

    if (bytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _buildFallbackThumb(size),
        ),
      );
    }

    final localPath = (draf['localFotoPath'] ?? '').toString();
    if (localPath.isNotEmpty) {
      final file = File(localPath);
      if (file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(
            file,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _buildFallbackThumb(size),
          ),
        );
      }
    }

    return _buildFallbackThumb(size);
  }

  Widget _buildFallbackThumb(double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: _sageSoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(
        Icons.image_not_supported_outlined,
        size: size * 0.4,
        color: _sageDark.withValues(alpha: 0.55),
      ),
    );
  }

  Future<void> _bukaDetailDraf(DrafMap draf) async {
    final idDraf = OfflineSyncService.idDariDraf(draf);
    final judul = (draf['judul'] ?? 'Tanpa Judul').toString();
    final kategori = (draf['kategori'] ?? '-').toString();
    final lokasi =
        (draf['lokasi'] ?? 'Lantai 3 Fakultas Teknik UNIS').toString();
    final deskripsi = (draf['deskripsi'] ?? '-').toString();
    final tanggal = _formatTanggal(draf['tanggalDibuat']);
    final bytes = _decodeFotoDraf(idDraf, draf);
    final localPath = (draf['localFotoPath'] ?? '').toString();
    final adaLocalFile = localPath.isNotEmpty && File(localPath).existsSync();

    final aksi = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: _creamCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Detail Draf Offline',
          style: TextStyle(
            fontSize: 16.5,
            fontWeight: FontWeight.bold,
            color: _sageDark,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (bytes != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    bytes,
                    height: 160,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 12),
              ] else if (adaLocalFile) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(localPath),
                    height: 160,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _buildDialogInfo('Judul', judul),
              _buildDialogInfo('Kategori', kategori),
              _buildDialogInfo('Lokasi', lokasi),
              _buildDialogInfo('Waktu Simpan', tanggal),
              _buildDialogInfo('Deskripsi', deskripsi, isLast: true),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'hapus'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFB33A3A),
            ),
            child: const Text('Hapus'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            style: TextButton.styleFrom(foregroundColor: _textDark),
            child: const Text('Tutup'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(dialogContext, 'sync'),
            icon: const Icon(Icons.cloud_upload_outlined, size: 16),
            label: const Text('Sinkronkan'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _sagePrimary,
              foregroundColor: _creamCard,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );

    if (!mounted || aksi == null) return;
    if (aksi == 'hapus') {
      await _konfirmasiHapusDraf(draf);
    } else if (aksi == 'sync') {
      await _sinkronkanDraf();
    }
  }

  Widget _buildDialogInfo(String label, String value, {bool isLast = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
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
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              color: _textDark,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  bool _cocokStatusFilter(String statusDb) {
    final st = statusDb.toLowerCase();
    switch (_selectedStatus) {
      case 'Semua':
        return true;
      case 'Offline':
        return false;
      case 'Baru':
        return st == 'baru';
      case 'Ditinjau':
        return st == 'sedang ditinjau' || st == 'diverifikasi';
      case 'Diproses':
        return st == 'diproses' || st == 'diterima';
      case 'Selesai':
        return st == 'selesai';
      case 'Ditolak':
        return st == 'ditolak';
      default:
        return st == _selectedStatus.toLowerCase();
    }
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'selesai':
        return const Color(0xFF2E7D32);
      case 'diterima':
        return const Color(0xFF0F766E);
      case 'sedang ditinjau':
      case 'diproses':
      case 'diverifikasi':
        return const Color(0xFFD97706);
      case 'ditolak':
        return const Color(0xFFB33A3A);
      case 'menunggu sinkronisasi':
        return const Color(0xFF64748B);
      default:
        return _sagePrimary;
    }
  }

  String _formatTanggal(dynamic value) {
    DateTime? dt;
    if (value is Timestamp) {
      dt = value.toDate();
    } else if (value is String) {
      dt = DateTime.tryParse(value);
    }
    if (dt == null) return '-';
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm/${dt.year} • $hh:$min';
  }

  String _kodeId(String docId) {
    return docId.length >= 6
        ? docId.substring(0, 6).toUpperCase()
        : docId.toUpperCase();
  }

  Future<void> _onRefresh() async {
    await _muatDrafOffline();
    await _cekStatusKoneksi(autoSync: true);
  }

  @override
  Widget build(BuildContext context) {
    final uid = _currentUser?.uid ?? '';

    return Scaffold(
      backgroundColor: _creamBg,
      appBar: AppBar(
        backgroundColor: _sageDark,
        foregroundColor: _creamBg,
        title: const Text(
          'Riwayat Laporan',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        elevation: 0,
        actions: [
          if (_drafOffline.isNotEmpty)
            IconButton(
              tooltip: 'Sinkronkan Draf Offline',
              onPressed: _isSyncing ? null : () => _sinkronkanDraf(),
              icon: _isSyncing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: _creamBg,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.cloud_upload_outlined),
            ),
        ],
      ),
      body: uid.isEmpty
          ? const Center(child: Text('Silakan login terlebih dahulu.'))
          : Column(
              children: [
                // Panel Filter Status & Kategori
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  decoration: const BoxDecoration(
                    color: _creamCard,
                    border: Border(
                      bottom: BorderSide(color: _sageSoft),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Chip Filter Status
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _statusOptions.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final status = _statusOptions[index];
                            final isActive = _selectedStatus == status;
                            final label =
                                status == 'Offline' && _drafOffline.isNotEmpty
                                    ? 'Offline (${_drafOffline.length})'
                                    : status;
                            return ChoiceChip(
                              label: Text(label),
                              selected: isActive,
                              onSelected: (_) {
                                setState(() => _selectedStatus = status);
                              },
                              selectedColor: _sagePrimary,
                              backgroundColor: _sageSoft,
                              labelStyle: TextStyle(
                                color: isActive ? _creamCard : _sageDark,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                                side: BorderSide.none,
                              ),
                              showCheckmark: false,
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Dropdown Filter Kategori
                      DropdownButtonFormField<String>(
                        initialValue: _selectedKategori,
                        isExpanded: true,
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(
                            Icons.filter_list_rounded,
                            color: _sagePrimary,
                            size: 18,
                          ),
                          filled: true,
                          fillColor: _creamBg,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: _sagePrimary.withValues(alpha: 0.25),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(
                              color: _sagePrimary.withValues(alpha: 0.25),
                            ),
                          ),
                        ),
                        items: _kategoriOptions
                            .map(
                              (k) => DropdownMenuItem<String>(
                                value: k,
                                child: Text(
                                  k == 'Semua' ? 'Semua Kategori' : k,
                                  style: const TextStyle(fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _selectedKategori = v);
                          }
                        },
                      ),
                    ],
                  ),
                ),

                // Daftar Laporan
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: _pengaduanStream,
                    builder: (context, snapshot) {
                      final filteredDraf = _drafOffline.where((draf) {
                        final kategori = (draf['kategori'] ?? '').toString();
                        return _selectedKategori == 'Semua' ||
                            kategori == _selectedKategori;
                      }).toList();

                      final showOffline = (_selectedStatus == 'Semua' ||
                              _selectedStatus == 'Offline') &&
                          filteredDraf.isNotEmpty;

                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData &&
                          !showOffline &&
                          _selectedStatus != 'Offline') {
                        return const Center(
                          child: CircularProgressIndicator(color: _sagePrimary),
                        );
                      }

                      final semuaDocs = List<QueryDocumentSnapshot>.from(
                        snapshot.data?.docs ?? [],
                      );

                      // Urutkan terbaru di atas tanpa perlu composite index
                      semuaDocs.sort((a, b) {
                        final dataA = (a.data() as DrafMap?) ?? {};
                        final dataB = (b.data() as DrafMap?) ?? {};
                        final tA = dataA['tanggalDibuat'];
                        final tB = dataB['tanggalDibuat'];
                        final msA =
                            tA is Timestamp ? tA.millisecondsSinceEpoch : 0;
                        final msB =
                            tB is Timestamp ? tB.millisecondsSinceEpoch : 0;
                        return msB.compareTo(msA);
                      });

                      final docs = _selectedStatus == 'Offline'
                          ? <QueryDocumentSnapshot>[]
                          : semuaDocs.where((doc) {
                              final data = (doc.data() as DrafMap?) ?? {};
                              final status =
                                  (data['status'] ?? 'Baru').toString();
                              final kategori =
                                  (data['kategori'] ?? '').toString();

                              final matchStatus = _cocokStatusFilter(status);
                              final matchKategori =
                                  _selectedKategori == 'Semua' ||
                                      kategori == _selectedKategori;
                              return matchStatus && matchKategori;
                            }).toList();

                      return RefreshIndicator(
                        color: _sagePrimary,
                        onRefresh: _onRefresh,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          children: [
                            // Banner Mode Offline
                            if (_isOffline) ...[
                              Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFD97706)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFD97706)
                                        .withValues(alpha: 0.45),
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
                                        'Mode Offline aktif. Draf offline tetap aman dan otomatis disinkronkan saat internet kembali.',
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

                            // Bagian Draf Offline (Menunggu Sinkronisasi)
                            if (showOffline) ...[
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Menunggu Sinkronisasi (${filteredDraf.length})',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                  TextButton.icon(
                                    onPressed: _isSyncing
                                        ? null
                                        : () => _sinkronkanDraf(),
                                    icon: _isSyncing
                                        ? const SizedBox(
                                            width: 13,
                                            height: 13,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: _sageDark,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.cloud_upload_outlined,
                                            size: 16,
                                          ),
                                    label: const Text(
                                      'Sinkronkan',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: _sageDark,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ...filteredDraf.map(_buildDrafCard),
                              if (docs.isNotEmpty) const SizedBox(height: 12),
                            ],

                            // Empty state
                            if (docs.isEmpty && !showOffline) ...[
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 64),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      _selectedStatus == 'Offline'
                                          ? Icons.cloud_done_outlined
                                          : (_isOffline
                                              ? Icons.cloud_off_outlined
                                              : Icons.inbox_outlined),
                                      size: 48,
                                      color:
                                          _sagePrimary.withValues(alpha: 0.5),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      _selectedStatus == 'Offline'
                                          ? 'Tidak ada draf offline'
                                          : (snapshot.hasError
                                              ? 'Gagal memuat riwayat online'
                                              : 'Tidak ada laporan yang cocok'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _textDark,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _selectedStatus == 'Offline'
                                          ? 'Semua laporan offline sudah tersinkron ke server.'
                                          : (snapshot.hasError
                                              ? 'Periksa koneksi internet atau tarik layar ke bawah untuk memuat ulang.'
                                              : 'Coba ubah filter status atau kategori.'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            _textDark.withValues(alpha: 0.6),
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // Bagian Laporan dari Cloud Firestore
                            ...docs.map((doc) {
                              final data = (doc.data() as DrafMap?) ?? {};
                              return _buildLaporanCard(
                                kodeId: _kodeId(doc.id),
                                tanggal: _formatTanggal(data['tanggalDibuat']),
                                judul: (data['judul'] ?? 'Tanpa Judul')
                                    .toString(),
                                deskripsi: (data['deskripsi'] ?? '').toString(),
                                kategori: (data['kategori'] ?? '-').toString(),
                                lokasi: (data['lokasi'] ??
                                        'Lantai 3 Fakultas Teknik UNIS')
                                    .toString(),
                                status: (data['status'] ?? 'Baru').toString(),
                                adaFoto: (data['fotoBase64'] ?? '')
                                    .toString()
                                    .isNotEmpty,
                                adaFotoSelesai: data['adaFotoSelesai'] == true,
                                onTap: () {
                                  Navigator.pushNamed(
                                    context,
                                    '/detail-laporan',
                                    arguments: doc.id,
                                  );
                                },
                              );
                            }),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildDrafCard(DrafMap draf) {
    final judul = (draf['judul'] ?? 'Tanpa Judul').toString();
    final kategori = (draf['kategori'] ?? '-').toString();
    final lokasi =
        (draf['lokasi'] ?? 'Lantai 3 Fakultas Teknik UNIS').toString();
    final tanggal = _formatTanggal(draf['tanggalDibuat']);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF64748B).withValues(alpha: 0.35),
        ),
      ),
      child: InkWell(
        onTap: () => _bukaDetailDraf(draf),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildPreviewFotoDraf(draf),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            judul,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: _textDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color:
                                const Color(0xFF64748B).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Text(
                            'Offline',
                            style: TextStyle(
                              color: Color(0xFF475569),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$kategori • $tanggal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _textDark.withValues(alpha: 0.65),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 13.5,
                          color: _sagePrimary,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            lokasi,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: _textDark.withValues(alpha: 0.68),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Hapus draf',
                          onPressed: () => _konfirmasiHapusDraf(draf),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: Color(0xFFB33A3A),
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLaporanCard({
    required String kodeId,
    required String tanggal,
    required String judul,
    required String deskripsi,
    required String kategori,
    required String lokasi,
    required String status,
    required bool adaFoto,
    required bool adaFotoSelesai,
    required VoidCallback onTap,
  }) {
    final badgeColor = _statusColor(status);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _sagePrimary.withValues(alpha: 0.18),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '#$kodeId • $tanggal',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _textDark.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        color: badgeColor,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                judul,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _textDark,
                ),
              ),
              if (deskripsi.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  deskripsi,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: _textDark.withValues(alpha: 0.7),
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.category_outlined,
                    size: 14,
                    color: _sagePrimary,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      kategori,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: _textDark.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                  if (adaFoto) ...[
                    Icon(
                      Icons.image_outlined,
                      size: 14,
                      color: _sageDark.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      'Awal',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _sageDark.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                  if (adaFotoSelesai) ...[
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.verified_outlined,
                      size: 14,
                      color: Color(0xFF2E7D32),
                    ),
                    const SizedBox(width: 3),
                    const Text(
                      'Bukti selesai',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF2E7D32),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    size: 14,
                    color: _sagePrimary,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      lokasi,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: _textDark.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}