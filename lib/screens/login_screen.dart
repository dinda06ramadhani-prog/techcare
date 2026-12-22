import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/offline_sync_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  // 0 = Pelapor, 1 = Petugas
  int _selectedTab = 0;

  bool _isLoading = false;
  bool _obscurePassword = true;
  String? _errorMessage;

  // Palet warna Hijau Sage & Cream
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _masukDariCacheOffline({
    required String email,
    required String password,
    required String pesanGagal,
  }) async {
    final akun = await OfflineSyncService.verifikasiLoginOffline(
      email: email,
      password: password,
    );

    if (akun == null) {
      if (!mounted) return;
      setState(() => _errorMessage = pesanGagal);
      return;
    }

    final role = (akun['role'] ?? 'Pelapor').toString().trim();
    final uid = (akun['uid'] ?? '').toString();
    final nama = (akun['nama'] ?? '').toString();

    await OfflineSyncService.simpanCachePengguna(
      uid: uid,
      role: role,
      nama: nama,
    );

    if (!mounted) return;
    if (role.toLowerCase() == 'petugas' || role.toLowerCase() == 'admin') {
      Navigator.pushReplacementNamed(context, '/admin-dashboard');
    } else {
      Navigator.pushReplacementNamed(context, '/home');
    }
  }

  Future<void> _handleLogin() async {
    FocusScope.of(context).unfocus();
    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) return;

    final email = _emailController.text.trim();
    final password = _passwordController.text;

    setState(() => _isLoading = true);

    try {
      final bool online = await OfflineSyncService.cekKoneksiInternet();

      // 1. Jika langsung terdeteksi Offline / Mode Pesawat
      if (!online) {
        await _masukDariCacheOffline(
          email: email,
          password: password,
          pesanGagal:
              'Akun ini belum pernah login saat online di perangkat ini. Hubungkan internet minimal sekali terlebih dahulu.',
        );
        return;
      }

      // 2. Coba login Online (timeout 8 detik agar tidak stuck loading)
      final credential = await FirebaseAuth.instance
          .signInWithEmailAndPassword(
            email: email,
            password: password,
          )
          .timeout(const Duration(seconds: 8));

      final user = credential.user!;
      final uid = user.uid;

      String role = 'Pelapor';
      String nama = user.displayName ?? '';

      try {
        final doc = await FirebaseFirestore.instance
            .collection('pengguna')
            .doc(uid)
            .get(const GetOptions(source: Source.serverAndCache))
            .timeout(const Duration(seconds: 6));

        if (!doc.exists) {
          await FirebaseAuth.instance.signOut();
          setState(() {
            _errorMessage = 'Data akun belum terdaftar di database.';
          });
          return;
        }

        final data = doc.data()!;
        role = (data['role'] ?? 'Pelapor').toString().trim();
        final rawNama =
            (data['nama'] ?? data['namaLengkap'] ?? '').toString().trim();
        if (rawNama.isNotEmpty) {
          nama = rawNama;
        }
      } catch (_) {
        final cachedRole = await OfflineSyncService.ambilCacheRole(uid);
        if (cachedRole != null && cachedRole.isNotEmpty) {
          role = cachedRole;
        }
      }

      // Simpan akun & role agar bisa login saat mode pesawat nanti
      await OfflineSyncService.simpanAkunOffline(
        email: email,
        password: password,
        uid: uid,
        role: role,
        nama: nama,
      );
      await OfflineSyncService.simpanCachePengguna(
        uid: uid,
        role: role,
        nama: nama,
      );

      // Sinkronkan draf laporan yang tertunda jika ada
      await OfflineSyncService.sinkronkanSemuaDraf(uidPelapor: uid);

      if (!mounted) return;

      if (role.toLowerCase() == 'petugas' || role.toLowerCase() == 'admin') {
        Navigator.pushReplacementNamed(context, '/admin-dashboard');
      } else {
        Navigator.pushReplacementNamed(context, '/home');
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'network-request-failed' ||
          OfflineSyncService.errorJaringan(e)) {
        await _masukDariCacheOffline(
          email: email,
          password: password,
          pesanGagal:
              'Koneksi internet terputus dan akun ini belum tersimpan untuk login offline.',
        );
        return;
      }

      String pesan;
      switch (e.code) {
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          pesan = 'Email atau password salah.';
          break;
        case 'invalid-email':
          pesan = 'Format email tidak valid.';
          break;
        default:
          pesan = 'Email atau password salah.';
      }
      setState(() => _errorMessage = pesan);
    } catch (e) {
      if (OfflineSyncService.errorJaringan(e)) {
        await _masukDariCacheOffline(
          email: email,
          password: password,
          pesanGagal:
              'Koneksi internet terputus dan akun ini belum tersimpan di perangkat.',
        );
        return;
      }

      setState(() {
        _errorMessage = 'Error: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isPelapor = _selectedTab == 0;

    return Scaffold(
      backgroundColor: _sageDark,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header atas
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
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
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'TechCare',
                            style: TextStyle(
                              color: _creamBg,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.3,
                            ),
                          ),
                          Text(
                            'FAKULTAS TEKNIK UNIS',
                            style: TextStyle(
                              color: _creamBg.withValues(alpha: 0.72),
                              fontSize: 10,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: _creamBg.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: _creamBg.withValues(alpha: 0.18),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_outlined,
                          size: 14,
                          color: Color(0xFFE7D3A3),
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Layanan Pengaduan Fasilitas Kampus',
                          style: TextStyle(
                            color: _creamBg,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Fasilitas terawat,\nkuliah jadi nyaman.',
                    style: TextStyle(
                      color: _creamBg,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Laporkan kerusakan AC, proyektor, meja, atau ruang kelas di Fakultas Teknik dan pantau status perbaikannya langsung dari aplikasi.',
                    style: TextStyle(
                      color: _creamBg.withValues(alpha: 0.8),
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),

            // Kartu bawah (Cream)
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: _creamBg,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Tab Switcher Pelapor / Petugas
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: _sageSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildRoleTab(
                                  index: 0,
                                  label: 'Pelapor',
                                  icon: Icons.person_outline_rounded,
                                ),
                              ),
                              Expanded(
                                child: _buildRoleTab(
                                  index: 1,
                                  label: 'Petugas',
                                  icon: Icons.badge_outlined,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),

                        Text(
                          isPelapor ? 'MASUK PELAPOR' : 'MASUK PETUGAS',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _sagePrimary,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isPelapor
                              ? 'Masuk dengan akun kampusmu'
                              : 'Kelola laporan kerusakan',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: _textDark,
                          ),
                        ),
                        const SizedBox(height: 20),

                        if (_errorMessage != null) ...[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFDF2F2),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE5B4B4),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline_rounded,
                                  color: Color(0xFFB33A3A),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: const TextStyle(
                                      color: Color(0xFF8C2D2D),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        const Text(
                          'Email',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _textDark,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration: _inputDecoration(
                            hint: isPelapor
                                ? 'nama@unis.ac.id'
                                : 'petugas@unis.ac.id',
                            icon: Icons.email_outlined,
                          ),
                          validator: (value) {
                            if (value == null || value.trim().isEmpty) {
                              return 'Email jangan dikosongkan';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 16),

                        const Text(
                          'Password',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _textDark,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _handleLogin(),
                          decoration: _inputDecoration(
                            hint: 'Masukkan password',
                            icon: Icons.lock_outline_rounded,
                            suffix: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color: _sagePrimary,
                                size: 20,
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscurePassword = !_obscurePassword;
                                });
                              },
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Password jangan dikosongkan';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 24),

                        SizedBox(
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _isLoading ? null : _handleLogin,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _sagePrimary,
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
                                : const Text(
                                    'Masuk',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        Text(
                          'Mahasiswa dan dosen masuk melalui tab Pelapor. Hak akses otomatis menyesuaikan data akun.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: _textDark.withValues(alpha: 0.6),
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoleTab({
    required int index,
    required String label,
    required IconData icon,
  }) {
    final bool isActive = _selectedTab == index;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedTab = index;
          _errorMessage = null;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          color: isActive ? _creamCard : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: _sageDark.withValues(alpha: 0.08),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 17,
              color: isActive ? _sageDark : _sagePrimary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? _sageDark : _sagePrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
    Widget? suffix,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: _textDark.withValues(alpha: 0.35),
        fontSize: 14,
      ),
      filled: true,
      fillColor: _creamCard,
      prefixIcon: Icon(icon, color: _sagePrimary, size: 20),
      suffixIcon: suffix,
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