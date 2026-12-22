import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';
import 'services/offline_sync_service.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/buat_laporan_screen.dart';
import 'screens/detail_laporan_screen.dart';
import 'screens/riwayat_screen.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/kelola_laporan_screen.dart';
import 'screens/riwayat_admin_screen.dart';
import 'screens/notifikasi_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );
  runApp(const TechCareApp());
}

class TechCareApp extends StatelessWidget {
  const TechCareApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TechCare',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B6E4F)),
        useMaterial3: true,
      ),
      home: const _AuthGate(),
      routes: {
        '/login': (context) => const LoginScreen(),
        '/home': (context) => const HomeScreen(),
        '/buat-laporan': (context) => const BuatLaporanScreen(),
        '/detail-laporan': (context) => const DetailLaporanScreen(),
        '/riwayat': (context) => const RiwayatScreen(),
        '/admin-dashboard': (context) => const AdminDashboardScreen(),
        '/kelola-laporan': (context) => const KelolaLaporanScreen(),
        '/riwayat-admin': (context) => const RiwayatAdminScreen(),
        '/notifikasi': (context) => const NotifikasiScreen(isPetugas: false),
        '/notifikasi-admin': (context) => const NotifikasiScreen(isPetugas: true),
      },
    );
  }
}

class _AuthGate extends StatefulWidget {
  const _AuthGate();

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  String? _role;
  bool _selesaiCek = false;

  @override
  void initState() {
    super.initState();
    _muatRole();
  }

  Future<void> _muatRole() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _selesaiCek = true);
      return;
    }

    // 1. Cek cache lokal dulu agar instan saat mode pesawat
    final cachedRole = await OfflineSyncService.ambilCacheRole(user.uid);
    if (cachedRole != null && mounted) {
      setState(() {
        _role = cachedRole;
        _selesaiCek = true;
      });
      _refreshRoleDiLatar(user.uid);
      return;
    }

    // 2. Belum ada cache lokal: coba serverAndCache dengan batas waktu singkat
    String resolvedRole = 'pelapor';
    try {
      final doc = await FirebaseFirestore.instance
          .collection('pengguna')
          .doc(user.uid)
          .get(const GetOptions(source: Source.serverAndCache))
          .timeout(const Duration(seconds: 4));
      final data = doc.data() ?? {};
      final role = (data['role'] ?? '').toString().trim().toLowerCase();
      final nama = (data['nama'] ?? data['namaLengkap'] ?? '').toString();
      if (role.isNotEmpty) {
        resolvedRole = role;
        await OfflineSyncService.simpanCachePengguna(
          uid: user.uid,
          role: resolvedRole,
          nama: nama,
        );
      }
    } catch (_) {
      try {
        final cacheDoc = await FirebaseFirestore.instance
            .collection('pengguna')
            .doc(user.uid)
            .get(const GetOptions(source: Source.cache));
        final data = cacheDoc.data() ?? {};
        final role = (data['role'] ?? '').toString().trim().toLowerCase();
        final nama = (data['nama'] ?? data['namaLengkap'] ?? '').toString();
        if (role.isNotEmpty) {
          resolvedRole = role;
          await OfflineSyncService.simpanCachePengguna(
            uid: user.uid,
            role: resolvedRole,
            nama: nama,
          );
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _role = resolvedRole;
      _selesaiCek = true;
    });
  }

  Future<void> _refreshRoleDiLatar(String uid) async {
    final online = await OfflineSyncService.cekKoneksiInternet();
    if (!online) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('pengguna')
          .doc(uid)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 5));
      if (!doc.exists) return;
      final data = doc.data() ?? {};
      final role = (data['role'] ?? '').toString().trim().toLowerCase();
      final nama = (data['nama'] ?? data['namaLengkap'] ?? '').toString();
      if (role.isEmpty) return;

      await OfflineSyncService.simpanCachePengguna(
        uid: uid,
        role: role,
        nama: nama,
      );
      if (mounted && role != _role) {
        setState(() => _role = role);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      return const LoginScreen();
    }

    if (!_selesaiCek) {
      return const Scaffold(
        backgroundColor: Color(0xFFF6F2E9),
        body: Center(
          child: CircularProgressIndicator(
            color: Color(0xFF6B8E78),
          ),
        ),
      );
    }

    if (_role == 'petugas') {
      return const AdminDashboardScreen();
    }
    return const HomeScreen();
  }
}