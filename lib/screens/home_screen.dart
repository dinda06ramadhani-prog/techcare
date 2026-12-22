import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/offline_sync_service.dart';
import '../widgets/sweet_alert.dart';
import 'notifikasi_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  String _namaUser = 'Pelapor';
  String _activeUid = '';
  bool _isOffline = false;
  bool _isSyncing = false;
  List<DrafMap> _drafOffline = [];

  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Stream<QuerySnapshot>? _pengaduanStream;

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

  void _pasangStreamPengaduan(String uid) {
    if (uid.isEmpty) return;
    _activeUid = uid;
    _pengaduanStream = FirebaseFirestore.instance
        .collection('pengaduan')
        .where('uidPelapor', isEqualTo: uid)
        .snapshots();
  }

  Future<void> _initSessionAndData() async {
    final uid = await _ambilUid();

    if (uid.isNotEmpty) {
      _pasangStreamPengaduan(uid);
      final cachedNama = await OfflineSyncService.ambilCacheNama(uid);
      if (cachedNama != null && cachedNama.trim().isNotEmpty && mounted) {
        setState(() => _namaUser = cachedNama.trim());
      }
    }

    await _loadProfilUser();
    await _segarkanStatusOffline(autoSync: true);

    _connSub = Connectivity().onConnectivityChanged.listen((_) {
      _segarkanStatusOffline(autoSync: true);
    });
  }

  Future<void> _loadProfilUser() async {
    final uid = _activeUid.isNotEmpty ? _activeUid : await _ambilUid();
    if (uid.isEmpty) return;

    final cachedNama = await OfflineSyncService.ambilCacheNama(uid);
    if (cachedNama != null && cachedNama.trim().isNotEmpty && mounted) {
      setState(() => _namaUser = cachedNama.trim());
    }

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
          .timeout(const Duration(seconds: 6));
      if (!doc.exists) return;
      final data = doc.data() ?? {};
      final nama =
          (data['nama'] ?? data['namaLengkap'] ?? 'Pelapor').toString().trim();
      final roleDb = (data['role'] ?? '').toString().trim().toLowerCase();
      final cachedRole = await OfflineSyncService.ambilCacheRole(uid);
      final roleSimpan = roleDb.isNotEmpty ? roleDb : (cachedRole ?? 'pelapor');

      await OfflineSyncService.simpanCachePengguna(
        uid: uid,
        role: roleSimpan,
        nama: nama,
      );
      if (mounted && nama.isNotEmpty) {
        setState(() => _namaUser = nama);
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

    if (online && uid.isNotEmpty && (_pengaduanStream == null || baruOnline)) {
      _pasangStreamPengaduan(uid);
    }

    final draf = await OfflineSyncService.ambilDaftarDraf(
      uidPelapor: uid.isNotEmpty ? uid : null,
    );

    if (!mounted) return;
    setState(() {
      _isOffline = !online;
      _drafOffline = draf;
      if (uid.isNotEmpty) {
        _activeUid = uid;
      }
    });

    if (autoSync && online && draf.isNotEmpty && !_isSyncing) {
      _isSyncing = true;
      try {
        final hasil = await OfflineSyncService.sinkronkanSemuaDraf(
          uidPelapor: uid.isNotEmpty ? uid : null,
        );
        final sisa = await OfflineSyncService.ambilDaftarDraf(
          uidPelapor: uid.isNotEmpty ? uid : null,
        );
        if (!mounted) return;
        setState(() {
          _drafOffline = sisa;
          if (uid.isNotEmpty && hasil.sukses > 0) {
            _pasangStreamPengaduan(uid);
          }
        });
        if (hasil.sukses > 0) {
          await TechCareAlert.show(
            context,
            type: SweetAlertType.success,
            title: 'Sinkronisasi Otomatis',
            message:
                '${hasil.sukses} laporan offline berhasil dikirim ke server.',
          );
        }
      } finally {
        _isSyncing = false;
      }
    }
  }

  Future<void> _handleRefresh() async {
    final uid = _activeUid.isNotEmpty ? _activeUid : await _ambilUid();

    // Tunggu sebentar jika sinyal WiFi / data seluler baru saja menyala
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
      if (activeUid.isNotEmpty) {
        _activeUid = activeUid;
        if (online) {
          _pasangStreamPengaduan(activeUid);
        }
      }
    });

    if (online && activeUid.isNotEmpty) {
      await _segarkanStatusOffline(autoSync: true);
      await _loadProfilUser();
    } else {
      final draf = await OfflineSyncService.ambilDaftarDraf(
        uidPelapor: activeUid.isNotEmpty ? activeUid : null,
      );
      if (mounted) {
        setState(() => _drafOffline = draf);
      }
    }
  }

  Future<void> _handleLogout() async {
    final uid = _activeUid.isNotEmpty ? _activeUid : await _ambilUid();
    final draf = await OfflineSyncService.ambilDaftarDraf(
      uidPelapor: uid.isNotEmpty ? uid : null,
    );
    if (!mounted) return;

    final String pesan = draf.isNotEmpty
        ? 'Masih ada ${draf.length} laporan offline yang belum disinkronkan. Data draf tetap tersimpan di perangkat ini. Yakin ingin keluar dari akun Pelapor?'
        : 'Apakah kamu yakin ingin keluar dari akun Pelapor?';

    final keluar = await TechCareAlert.show(
      context,
      type: SweetAlertType.warning,
      title: 'Keluar Akun?',
      message: pesan,
      confirmText: 'Keluar',
      cancelText: 'Batal',
    );

    if (keluar == true) {
      await OfflineSyncService.hapusCachePengguna();
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
    }
  }

  Future<void> _bukaHalamanDanSegarkan(String routeName) async {
    await Navigator.pushNamed(context, routeName);
    if (!mounted) return;
    await _segarkanStatusOffline(autoSync: true);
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

  Uint8List? _decodeFotoDraf(DrafMap draf) {
    final b64 = (draf['fotoBase64'] ?? '').toString();
    if (b64.isEmpty) return null;
    try {
      return base64Decode(b64);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final int jumlahDraf = _drafOffline.length;

    return Scaffold(
      backgroundColor: _creamBg,
      body: SafeArea(
        child: StreamBuilder<QuerySnapshot>(
          stream: _pengaduanStream,
          builder: (context, snapshot) {
            final docs = List<QueryDocumentSnapshot>.from(
              snapshot.data?.docs ?? [],
            );

            docs.sort((a, b) {
              final dataA = (a.data() as DrafMap?) ?? {};
              final dataB = (b.data() as DrafMap?) ?? {};
              final tA = dataA['tanggalDibuat'];
              final tB = dataB['tanggalDibuat'];
              final msA = tA is Timestamp ? tA.millisecondsSinceEpoch : 0;
              final msB = tB is Timestamp ? tB.millisecondsSinceEpoch : 0;
              return msB.compareTo(msA);
            });

            int total = docs.length + jumlahDraf;
            int diproses = 0;
            int selesai = 0;

            for (final doc in docs) {
              final data = (doc.data() as DrafMap?) ?? {};
              final status =
                  (data['status'] ?? 'Baru').toString().toLowerCase();
              if (status == 'sedang ditinjau' ||
                  status == 'diverifikasi' ||
                  status == 'diterima' ||
                  status == 'diproses') {
                diproses++;
              } else if (status == 'selesai') {
                selesai++;
              }
            }

            final recentDocs = docs.take(3).toList();

            return RefreshIndicator(
              onRefresh: _handleRefresh,
              color: _sagePrimary,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                      decoration: const BoxDecoration(
                        color: _sageDark,
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(28),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: _creamBg.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(
                                      Icons.handyman_rounded,
                                      color: _creamBg,
                                      size: 18,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  const Text(
                                    'TechCare',
                                    style: TextStyle(
                                      color: _creamBg,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  const NotifikasiBellButton(
                                    isPetugas: false,
                                    iconColor: _creamBg,
                                  ),
                                  IconButton(
                                    onPressed: _handleLogout,
                                    tooltip: 'Keluar',
                                    icon: const Icon(
                                      Icons.logout_rounded,
                                      color: _creamBg,
                                      size: 22,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Halo, $_namaUser',
                            style: const TextStyle(
                              color: _creamBg,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Pantau kondisi fasilitas Fakultas Teknik atau buat laporan baru.',
                            style: TextStyle(
                              color: _creamBg.withValues(alpha: 0.78),
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child:
                                    _buildStatCard('Total', total.toString()),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _buildStatCard(
                                  'Diproses',
                                  diproses.toString(),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _buildStatCard(
                                  'Selesai',
                                  selesai.toString(),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        if (_isOffline || jumlahDraf > 0) ...[
                          Material(
                            color: const Color(0xFFD97706)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: jumlahDraf > 0
                                  ? () => _bukaHalamanDanSegarkan('/riwayat')
                                  : null,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFFD97706)
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _isOffline
                                          ? Icons.airplanemode_active_rounded
                                          : Icons.cloud_upload_outlined,
                                      color: const Color(0xFFB45309),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _isOffline
                                            ? (jumlahDraf > 0
                                                ? 'Mode Offline aktif • $jumlahDraf draf menunggu disinkronkan.'
                                                : 'Mode Offline aktif • Laporan baru tetap bisa disimpan lokal.')
                                            : '$jumlahDraf laporan offline siap disinkronkan di Riwayat.',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF92400E),
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                    if (jumlahDraf > 0)
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: Color(0xFFB45309),
                                        size: 20,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        const Text(
                          'Menu Utama',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _textDark,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _buildActionButton(
                                icon: Icons.add_circle_outline_rounded,
                                label: 'Buat Laporan',
                                bgColor: _sagePrimary,
                                fgColor: _creamCard,
                                onTap: () =>
                                    _bukaHalamanDanSegarkan('/buat-laporan'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildActionButton(
                                icon: Icons.history_rounded,
                                label: 'Riwayat',
                                bgColor: _sageSoft,
                                fgColor: _sageDark,
                                onTap: () =>
                                    _bukaHalamanDanSegarkan('/riwayat'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // Tampilkan Laporan Offline Lokal di Beranda
                        if (_drafOffline.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Offline Tersimpan (${_drafOffline.length})',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF475569),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    _bukaHalamanDanSegarkan('/riwayat'),
                                child: const Text(
                                  'Kelola',
                                  style: TextStyle(
                                    color: Color(0xFFB45309),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ..._drafOffline.take(2).map((draf) {
                            final bytes = _decodeFotoDraf(draf);
                            final localPath =
                                (draf['localFotoPath'] ?? '').toString();
                            final judul =
                                (draf['judul'] ?? 'Tanpa Judul').toString();
                            final lokasi = (draf['lokasi'] ?? '-').toString();

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: _creamCard,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFF64748B)
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                leading: bytes != null
                                    ? ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: Image.memory(
                                          bytes,
                                          width: 46,
                                          height: 46,
                                          fit: BoxFit.cover,
                                        ),
                                      )
                                    : (localPath.isNotEmpty &&
                                            File(localPath).existsSync()
                                        ? ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: Image.file(
                                              File(localPath),
                                              width: 46,
                                              height: 46,
                                              fit: BoxFit.cover,
                                            ),
                                          )
                                        : Container(
                                            width: 46,
                                            height: 46,
                                            decoration: BoxDecoration(
                                              color: _sageSoft,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const Icon(
                                              Icons.offline_pin_outlined,
                                              color: Color(0xFF475569),
                                            ),
                                          )),
                                title: Text(
                                  judul,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: _textDark,
                                    fontSize: 14,
                                  ),
                                ),
                                subtitle: Text(
                                  lokasi,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _textDark.withValues(alpha: 0.65),
                                    fontSize: 12,
                                  ),
                                ),
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF64748B)
                                        .withValues(alpha: 0.14),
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
                                onTap: () => _bukaHalamanDanSegarkan('/riwayat'),
                              ),
                            );
                          }),
                          const SizedBox(height: 16),
                        ],

                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Laporan Terbaru',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: _textDark,
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  _bukaHalamanDanSegarkan('/riwayat'),
                              child: const Text(
                                'Lihat Semua',
                                style: TextStyle(
                                  color: _sagePrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        if (snapshot.connectionState ==
                                ConnectionState.waiting &&
                            !snapshot.hasData &&
                            _drafOffline.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 32),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: _sagePrimary,
                              ),
                            ),
                          )
                        else if (recentDocs.isEmpty && _drafOffline.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: _creamCard,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _sagePrimary.withValues(alpha: 0.15),
                              ),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  _isOffline
                                      ? Icons.cloud_off_outlined
                                      : Icons.inbox_outlined,
                                  size: 40,
                                  color: _sagePrimary.withValues(alpha: 0.5),
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'Belum ada laporan',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: _textDark,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Laporan kerusakan yang kamu kirim akan muncul di sini.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: _textDark.withValues(alpha: 0.6),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          ...recentDocs.map((doc) {
                            final data = (doc.data() as DrafMap?) ?? {};
                            final judul =
                                (data['judul'] ?? 'Tanpa Judul').toString();
                            final lokasi = (data['lokasi'] ?? '-').toString();
                            final status =
                                (data['status'] ?? 'Baru').toString();

                            return Container(
                              margin: const EdgeInsets.only(bottom: 12),
                              decoration: BoxDecoration(
                                color: _creamCard,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _sagePrimary.withValues(alpha: 0.18),
                                ),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                title: Text(
                                  judul,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: _textDark,
                                    fontSize: 14,
                                  ),
                                ),
                                subtitle: Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    lokasi,
                                    style: TextStyle(
                                      color: _textDark.withValues(alpha: 0.65),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                trailing: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _statusColor(status)
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    status,
                                    style: TextStyle(
                                      color: _statusColor(status),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                onTap: () {
                                  Navigator.pushNamed(
                                    context,
                                    '/detail-laporan',
                                    arguments: doc.id,
                                  );
                                },
                              ),
                            );
                          }),
                      ]),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildStatCard(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
        color: _creamBg.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _creamBg.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: _creamBg,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: _creamBg.withValues(alpha: 0.8),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required Color bgColor,
    required Color fgColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
          child: Column(
            children: [
              Icon(icon, color: fgColor, size: 28),
              const SizedBox(height: 8),
              Text(
                label,
                style: TextStyle(
                  color: fgColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}