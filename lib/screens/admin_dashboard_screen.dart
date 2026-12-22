import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notifikasi_screen.dart';
import '../services/offline_sync_service.dart';
import '../services/offline_petugas_service.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  // Filter aktif dikontrol langsung dari bar atas
  String _selectedBar = 'Semua'; // Semua, Baru, Ditinjau, Proses, Selesai, Ditolak
  String _selectedKategori = 'Semua';
  String _namaPetugas = 'Petugas';
  String _activeUid = '';
  bool _isOffline = false;
  bool _isSyncing = false;

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Stream<QuerySnapshot>? _pengaduanStream;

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
    _initSessionAndData();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    super.dispose();
  }

  Future<String> _ambilUid() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && user.uid.isNotEmpty) {
      return user.uid;
    }
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('cached_uid') ?? '';
  }

  void _pasangStreamPengaduan() {
    _pengaduanStream =
        FirebaseFirestore.instance.collection('pengaduan').snapshots();
  }

  Future<void> _initSessionAndData() async {
    _activeUid = await _ambilUid();
    _pasangStreamPengaduan();

    await _muatProfilPetugas();
    await _segarkanStatusOffline(autoSync: true);

    _connSub = Connectivity().onConnectivityChanged.listen((_) {
      _segarkanStatusOffline(autoSync: true);
    });
  }

  Future<void> _muatProfilPetugas() async {
    final uid = _activeUid.isNotEmpty ? _activeUid : await _ambilUid();
    if (uid.isEmpty) return;

    // 1. Baca nama dari cache lokal lebih dulu (aman saat mode pesawat)
    final cachedNama = await OfflineSyncService.ambilCacheNama(uid);
    if (cachedNama != null && cachedNama.trim().isNotEmpty && mounted) {
      setState(() => _namaPetugas = cachedNama.trim());
    }

    // 2. Perbarui dari Firestore jika online
    final online = await OfflineSyncService.cekKoneksiInternet();
    if (!online) return;

    if (FirebaseAuth.instance.currentUser == null) {
      await OfflineSyncService.reLoginOtomatisDariCache(uidTarget: uid);
    }

    try {
      final doc = await FirebaseFirestore.instance
          .collection('pengguna')
          .doc(uid)
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(const Duration(seconds: 5));
      if (!mounted) return;
      final data = doc.data();
      if (data != null) {
        final nama = (data['nama'] ?? data['namaLengkap'] ?? '').toString().trim();
        if (nama.isNotEmpty) {
          final roleDb = (data['role'] ?? 'petugas').toString().trim().toLowerCase();
          await OfflineSyncService.simpanCachePengguna(
            uid: uid,
            role: roleDb,
            nama: nama,
          );
          setState(() => _namaPetugas = nama);
        }
      }
    } catch (_) {}
  }

  Future<void> _segarkanStatusOffline({bool autoSync = false}) async {
    String uid = _activeUid.isNotEmpty ? _activeUid : await _ambilUid();
    final online = await OfflineSyncService.cekKoneksiInternet();
    final bool baruOnline = _isOffline && online;

    if (online && FirebaseAuth.instance.currentUser == null) {
      await OfflineSyncService.reLoginOtomatisDariCache(uidTarget: uid);
      uid = FirebaseAuth.instance.currentUser?.uid ?? uid;
    }

    if (online && (_pengaduanStream == null || baruOnline)) {
      _pasangStreamPengaduan();
    }

    if (!mounted) return;
    setState(() {
      _isOffline = !online;
      if (uid.isNotEmpty) _activeUid = uid;
    });

    if (autoSync && online && !_isSyncing) {
      _isSyncing = true;
      try {
        await OfflineSyncService.sinkronkanSemuaDraf();
        await OfflinePetugasService.sinkronkanAntreanAksi();
      } catch (_) {
      } finally {
        _isSyncing = false;
      }
    }
  }

  Future<void> _handleRefresh() async {
    final uid = _activeUid.isNotEmpty ? _activeUid : await _ambilUid();

    // Tunggu sebentar jika WiFi / data seluler baru saja menyala
    bool online = await OfflineSyncService.cekKoneksiInternet();
    if (!online) {
      await Future.delayed(const Duration(milliseconds: 600));
      online = await OfflineSyncService.cekKoneksiInternet();
    }

    // Login ulang diam-diam ke Firebase Auth jika tadi masuk lewat mode offline
    if (online && FirebaseAuth.instance.currentUser == null) {
      await OfflineSyncService.reLoginOtomatisDariCache(uidTarget: uid);
    }

    final activeUid = FirebaseAuth.instance.currentUser?.uid ?? uid;

    if (!mounted) return;
    setState(() {
      _isOffline = !online;
      if (activeUid.isNotEmpty) _activeUid = activeUid;
      if (online) {
        _pasangStreamPengaduan();
      }
    });

    if (online) {
      await _segarkanStatusOffline(autoSync: true);
      await _muatProfilPetugas();
    }
  }

  Future<void> _konfirmasiLogout() async {
    final keluar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: _creamCard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Keluar Akun',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          'Yakin ingin keluar dari akun Petugas?',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal', style: TextStyle(color: _textDark)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFB33A3A),
              foregroundColor: _creamCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (keluar == true) {
      await OfflineSyncService.hapusCachePengguna();
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/login', (_) => false);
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
      default:
        return _sagePrimary;
    }
  }

  bool _cocokBar(String statusLower, String bar) {
    switch (bar) {
      case 'Baru':
        return statusLower == 'baru';
      case 'Ditinjau':
        return statusLower == 'sedang ditinjau' ||
            statusLower == 'diverifikasi';
      case 'Proses':
        return statusLower == 'diterima' || statusLower == 'diproses';
      case 'Selesai':
        return statusLower == 'selesai';
      case 'Ditolak':
        return statusLower == 'ditolak';
      default:
        return true;
    }
  }

  String _formatTanggal(dynamic timestamp) {
    if (timestamp is Timestamp) {
      final dt = timestamp.toDate();
      final dd = dt.day.toString().padLeft(2, '0');
      final mm = dt.month.toString().padLeft(2, '0');
      final hh = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      return '$dd/$mm/${dt.year} • $hh:$min';
    }
    return '-';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: _pengaduanStream,
      builder: (context, snapshot) {
        final semuaDocs = List<QueryDocumentSnapshot>.from(
          snapshot.data?.docs ?? [],
        );

        // Urutkan laporan terbaru di atas tanpa perlu composite index
        semuaDocs.sort((a, b) {
          final dataA = (a.data() as Map<String, dynamic>?) ?? {};
          final dataB = (b.data() as Map<String, dynamic>?) ?? {};
          final tA = dataA['tanggalDibuat'];
          final tB = dataB['tanggalDibuat'];
          final msA = tA is Timestamp ? tA.millisecondsSinceEpoch : 0;
          final msB = tB is Timestamp ? tB.millisecondsSinceEpoch : 0;
          return msB.compareTo(msA);
        });

        int countBaru = 0;
        int countDitinjau = 0;
        int countProses = 0;
        int countSelesai = 0;
        int countDitolak = 0;

        for (final doc in semuaDocs) {
          final data = (doc.data() as Map<String, dynamic>?) ?? {};
          final st = (data['status'] ?? 'Baru').toString().toLowerCase();
          if (st == 'baru') {
            countBaru++;
          } else if (st == 'sedang ditinjau' || st == 'diverifikasi') {
            countDitinjau++;
          } else if (st == 'diterima' || st == 'diproses') {
            countProses++;
          } else if (st == 'selesai') {
            countSelesai++;
          } else if (st == 'ditolak') {
            countDitolak++;
          }
        }

        final filteredDocs = semuaDocs.where((doc) {
          final data = (doc.data() as Map<String, dynamic>?) ?? {};
          final statusLower =
              (data['status'] ?? 'Baru').toString().toLowerCase();
          final kategori = (data['kategori'] ?? '').toString();

          final matchBar = _cocokBar(statusLower, _selectedBar);
          final matchKategori = _selectedKategori == 'Semua' ||
              kategori == _selectedKategori;

          return matchBar && matchKategori;
        }).toList();

        return Scaffold(
          backgroundColor: _creamBg,
          appBar: AppBar(
            backgroundColor: _sageDark,
            foregroundColor: _creamBg,
            elevation: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Dashboard Petugas',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Halo, $_namaPetugas',
                  style: TextStyle(
                    fontSize: 12,
                    color: _creamBg.withValues(alpha: 0.8),
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Riwayat & Ringkasan Tanggal',
                onPressed: () {
                  Navigator.pushNamed(context, '/riwayat-admin');
                },
                icon: const Icon(Icons.history_rounded),
              ),
              NotifikasiBellButton(
                isPetugas: true,
                iconColor: _creamBg,
                badgeFallbackCount: countBaru,
                onReturnAction: (targetBar) {
                  if (mounted) {
                    setState(() => _selectedBar = targetBar);
                  }
                },
              ),
              IconButton(
                tooltip: 'Keluar',
                onPressed: _konfirmasiLogout,
                icon: const Icon(Icons.logout_rounded),
              ),
            ],
          ),
          body: _buildBody(
            snapshot: snapshot,
            totalCount: semuaDocs.length,
            countBaru: countBaru,
            countDitinjau: countDitinjau,
            countProses: countProses,
            countSelesai: countSelesai,
            countDitolak: countDitolak,
            filteredDocs: filteredDocs,
          ),
        );
      },
    );
  }

  Widget _buildBody({
    required AsyncSnapshot<QuerySnapshot> snapshot,
    required int totalCount,
    required int countBaru,
    required int countDitinjau,
    required int countProses,
    required int countSelesai,
    required int countDitolak,
    required List<QueryDocumentSnapshot> filteredDocs,
  }) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return const Center(
        child: CircularProgressIndicator(color: _sagePrimary),
      );
    }

    if (snapshot.hasError && !snapshot.hasData) {
      return RefreshIndicator(
        onRefresh: _handleRefresh,
        color: _sagePrimary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: SizedBox(
            height: 420,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _isOffline
                          ? Icons.wifi_off_rounded
                          : Icons.lock_outline_rounded,
                      size: 46,
                      color: const Color(0xFFB33A3A),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _isOffline
                          ? 'Mode Offline aktif'
                          : 'Gagal memuat laporan',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _textDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isOffline
                          ? 'Tarik layar ke bawah setelah internet menyala untuk memuat ulang.'
                          : 'Pastikan akun ini memiliki role Petugas di Firestore.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: _textDark.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final barItems = <_BarItemData>[
      _BarItemData('Semua', 'Semua', totalCount, _sageDark),
      _BarItemData('Baru', 'Baru', countBaru, _sagePrimary),
      _BarItemData(
          'Ditinjau', 'Ditinjau', countDitinjau, const Color(0xFFD97706)),
      _BarItemData('Proses', 'Proses', countProses, const Color(0xFF0F766E)),
      _BarItemData('Selesai', 'Selesai', countSelesai, const Color(0xFF2E7D32)),
      _BarItemData('Ditolak', 'Ditolak', countDitolak, const Color(0xFFB33A3A)),
    ];

    return Column(
      children: [
        // Bar Atas Aktif (bisa dipencet untuk memfilter status, ukuran proporsional)
        Container(
          width: double.infinity,
          color: _sageDark,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool layarLebar = constraints.maxWidth >= 520;
              if (layarLebar) {
                return Row(
                  children: [
                    for (int i = 0; i < barItems.length; i++) ...[
                      Expanded(child: _buildStatBarButton(barItems[i])),
                      if (i < barItems.length - 1) const SizedBox(width: 8),
                    ],
                  ],
                );
              }

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (int i = 0; i < barItems.length; i++) ...[
                      SizedBox(
                        width: 84,
                        child: _buildStatBarButton(barItems[i]),
                      ),
                      if (i < barItems.length - 1) const SizedBox(width: 8),
                    ],
                  ],
                ),
              );
            },
          ),
        ),

        // Banner Mode Offline untuk Petugas
        if (_isOffline)
          Container(
            width: double.infinity,
            color: const Color(0xFFD97706).withValues(alpha: 0.14),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: const Row(
              children: [
                Icon(
                  Icons.airplanemode_active_rounded,
                  color: Color(0xFFB45309),
                  size: 18,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mode Offline aktif • Menampilkan data tersimpan. Tarik ke bawah saat online.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Bar Kategori Ringkas + Label Aktif (tanpa bar filter status bawah)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const BoxDecoration(
            color: _creamCard,
            border: Border(bottom: BorderSide(color: _sageSoft)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _selectedBar == 'Semua'
                      ? 'Menampilkan Semua (${filteredDocs.length})'
                      : 'Status: $_selectedBar (${filteredDocs.length})',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _sageDark,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: DropdownButtonFormField<String>(
                  initialValue: _selectedKategori,
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(
                      Icons.filter_list_rounded,
                      color: _sagePrimary,
                      size: 16,
                    ),
                    filled: true,
                    fillColor: _creamBg,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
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
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedKategori = v);
                  },
                ),
              ),
            ],
          ),
        ),

        // Daftar Laporan (dengan Pull-to-Refresh)
        Expanded(
          child: RefreshIndicator(
            onRefresh: _handleRefresh,
            color: _sagePrimary,
            child: filteredDocs.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: 300,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.inbox_outlined,
                                  size: 48,
                                  color: _sagePrimary.withValues(alpha: 0.5),
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Belum ada laporan "$_selectedBar"',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: _textDark,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Ketuk bar status lain di atas atau ubah filter kategori.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: _textDark.withValues(alpha: 0.6),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: filteredDocs.length,
                    itemBuilder: (context, index) {
                      final doc = filteredDocs[index];
                      final data = (doc.data() as Map<String, dynamic>?) ?? {};
                      return _buildLaporanCard(doc.id, data);
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatBarButton(_BarItemData item) {
    final bool isActive = _selectedBar == item.key;

    return Material(
      color: isActive ? _creamCard : _creamBg.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          setState(() => _selectedBar = item.key);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? item.color : _creamBg.withValues(alpha: 0.25),
              width: isActive ? 2 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.count.toString(),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: isActive ? item.color : _creamBg,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  color: isActive ? _textDark : _creamBg.withValues(alpha: 0.9),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLaporanCard(String docId, Map<String, dynamic> data) {
    final judul = (data['judul'] ?? 'Tanpa Judul').toString();
    final kategori = (data['kategori'] ?? '-').toString();
    final deskripsi = (data['deskripsi'] ?? '-').toString();
    final status = (data['status'] ?? 'Baru').toString();
    final tanggal = _formatTanggal(data['tanggalDibuat']);
    final adaFoto = (data['fotoBase64'] ?? '').toString().isNotEmpty;
    final adaFotoSelesai = data['adaFotoSelesai'] == true;
    final badgeColor = _statusColor(status);
    final kodeId = docId.length >= 6
        ? docId.substring(0, 6).toUpperCase()
        : docId.toUpperCase();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: status.toLowerCase() == 'baru'
              ? _sagePrimary.withValues(alpha: 0.45)
              : _sagePrimary.withValues(alpha: 0.18),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () async {
          final targetTab = await Navigator.pushNamed(
            context,
            '/kelola-laporan',
            arguments: docId,
          );
          if (targetTab is String && mounted) {
            setState(() => _selectedBar = targetTab);
          }
          await _segarkanStatusOffline(autoSync: true);
        },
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
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _textDark.withValues(alpha: 0.55),
                      ),
                      overflow: TextOverflow.ellipsis,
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
              const SizedBox(height: 4),
              Text(
                deskripsi,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: _textDark.withValues(alpha: 0.72),
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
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
                      style: TextStyle(
                        fontSize: 12,
                        color: _textDark.withValues(alpha: 0.7),
                      ),
                      overflow: TextOverflow.ellipsis,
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
                      'Foto awal',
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
            ],
          ),
        ),
      ),
    );
  }
}

class _BarItemData {
  final String key;
  final String label;
  final int count;
  final Color color;

  const _BarItemData(this.key, this.label, this.count, this.color);
}