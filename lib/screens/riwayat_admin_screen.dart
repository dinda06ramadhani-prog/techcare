import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class RiwayatAdminScreen extends StatefulWidget {
  const RiwayatAdminScreen({super.key});

  @override
  State<RiwayatAdminScreen> createState() => _RiwayatAdminScreenState();
}

class _RiwayatAdminScreenState extends State<RiwayatAdminScreen> {
  final _searchController = TextEditingController();

  // Palet warna Hijau Sage & Cream
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  String _selectedStatus = 'Semua';
  String _selectedKategori = 'Semua';
  String _searchQuery = '';

  final List<String> _statusOptions = const [
    'Semua',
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
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'selesai':
        return const Color(0xFF2E7D32);
      case 'ditolak':
        return const Color(0xFFB33A3A);
      default:
        return _sagePrimary;
    }
  }

  String _kodeId(String docId) {
    return docId.length >= 6
        ? docId.substring(0, 6).toUpperCase()
        : docId.toUpperCase();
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
              'Riwayat Laporan',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            Text(
              'Arsip laporan selesai & ditolak',
              style: TextStyle(
                fontSize: 12,
                color: _creamBg.withValues(alpha: 0.8),
                fontWeight: FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance.collection('pengaduan').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: _sagePrimary),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 46,
                      color: Color(0xFFB33A3A),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Gagal memuat riwayat laporan',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _textDark,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Pastikan akun ini memiliki role Petugas di Firestore.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: _textDark.withValues(alpha: 0.65),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final semuaDocs = List<QueryDocumentSnapshot>.from(
            snapshot.data?.docs ?? [],
          );

          // Ambil khusus laporan yang sudah selesai atau ditolak
          final riwayatDocs = semuaDocs.where((doc) {
            final data = (doc.data() as Map<String, dynamic>?) ?? {};
            final st = (data['status'] ?? '').toString().toLowerCase();
            return st == 'selesai' || st == 'ditolak';
          }).toList();

          // Urutkan berdasarkan waktu diperbarui (fallback ke tanggal dibuat)
          riwayatDocs.sort((a, b) {
            final dataA = (a.data() as Map<String, dynamic>?) ?? {};
            final dataB = (b.data() as Map<String, dynamic>?) ?? {};
            final tA = dataA['tanggalDiperbarui'] ?? dataA['tanggalDibuat'];
            final tB = dataB['tanggalDiperbarui'] ?? dataB['tanggalDibuat'];
            final msA = tA is Timestamp ? tA.millisecondsSinceEpoch : 0;
            final msB = tB is Timestamp ? tB.millisecondsSinceEpoch : 0;
            return msB.compareTo(msA);
          });

          int countSelesai = 0;
          int countDitolak = 0;
          for (final doc in riwayatDocs) {
            final data = (doc.data() as Map<String, dynamic>?) ?? {};
            final st = (data['status'] ?? '').toString().toLowerCase();
            if (st == 'selesai') {
              countSelesai++;
            } else if (st == 'ditolak') {
              countDitolak++;
            }
          }

          final query = _searchQuery.trim().toLowerCase();
          final filteredDocs = riwayatDocs.where((doc) {
            final data = (doc.data() as Map<String, dynamic>?) ?? {};
            final status = (data['status'] ?? '').toString();
            final kategori = (data['kategori'] ?? '').toString();
            final judul = (data['judul'] ?? '').toString().toLowerCase();
            final deskripsi =
                (data['deskripsi'] ?? '').toString().toLowerCase();
            final lokasi = (data['lokasi'] ?? '').toString().toLowerCase();
            final kode = _kodeId(doc.id).toLowerCase();

            final matchStatus = _selectedStatus == 'Semua' ||
                status.toLowerCase() == _selectedStatus.toLowerCase();
            final matchKategori = _selectedKategori == 'Semua' ||
                kategori == _selectedKategori;
            final matchQuery = query.isEmpty ||
                judul.contains(query) ||
                deskripsi.contains(query) ||
                lokasi.contains(query) ||
                kode.contains(query);

            return matchStatus && matchKategori && matchQuery;
          }).toList();

          return Column(
            children: [
              // Ringkasan Statistik Riwayat
              Container(
                width: double.infinity,
                color: _sageDark,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildStatCard(
                        label: 'Total Riwayat',
                        count: riwayatDocs.length,
                        color: _sageDark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStatCard(
                        label: 'Selesai',
                        count: countSelesai,
                        color: const Color(0xFF2E7D32),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStatCard(
                        label: 'Ditolak',
                        count: countDitolak,
                        color: const Color(0xFFB33A3A),
                      ),
                    ),
                  ],
                ),
              ),

              // Panel Pencarian & Filter
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                decoration: const BoxDecoration(
                  color: _creamCard,
                  border: Border(bottom: BorderSide(color: _sageSoft)),
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchController,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Cari judul, ruangan, atau kode ID...',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: _textDark.withValues(alpha: 0.4),
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: _sagePrimary,
                          size: 20,
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Hapus pencarian',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              )
                            : null,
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
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: _sagePrimary,
                            width: 1.4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _statusOptions.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final status = _statusOptions[index];
                          final isActive = _selectedStatus == status;
                          return ChoiceChip(
                            label: Text(status),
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
                        if (v != null) setState(() => _selectedKategori = v);
                      },
                    ),
                  ],
                ),
              ),

              // Daftar Arsip Riwayat Laporan
              Expanded(
                child: filteredDocs.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.history_rounded,
                                size: 48,
                                color: _sagePrimary.withValues(alpha: 0.5),
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'Belum ada riwayat yang cocok',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _textDark,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Laporan berstatus Selesai atau Ditolak akan muncul di sini.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _textDark.withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: filteredDocs.length,
                        itemBuilder: (context, index) {
                          final doc = filteredDocs[index];
                          final data =
                              (doc.data() as Map<String, dynamic>?) ?? {};
                          return _buildRiwayatCard(doc.id, data);
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStatCard({
    required String label,
    required int count,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            count.toString(),
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: _textDark.withValues(alpha: 0.7),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildRiwayatCard(String docId, Map<String, dynamic> data) {
    final judul = (data['judul'] ?? 'Tanpa Judul').toString();
    final kategori = (data['kategori'] ?? '-').toString();
    final lokasi =
        (data['lokasi'] ?? 'Lantai 3 Fakultas Teknik UNIS').toString();
    final deskripsi = (data['deskripsi'] ?? '-').toString();
    final status = (data['status'] ?? 'Selesai').toString();
    final alasanPenolakan = (data['alasanPenolakan'] ?? '').toString().trim();
    final adaFoto = (data['fotoBase64'] ?? '').toString().isNotEmpty;
    final isDitolak = status.toLowerCase() == 'ditolak';
    final badgeColor = _statusColor(status);
    final kodeId = _kodeId(docId);

    final labelWaktu = data['tanggalDiperbarui'] is Timestamp
        ? 'Diperbarui: ${_formatTanggal(data['tanggalDiperbarui'])}'
        : _formatTanggal(data['tanggalDibuat']);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDitolak
              ? const Color(0xFFB33A3A).withValues(alpha: 0.25)
              : _sagePrimary.withValues(alpha: 0.2),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.pushNamed(
            context,
            '/kelola-laporan',
            arguments: docId,
          );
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
                      '#$kodeId • $labelWaktu',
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
              if (isDitolak) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB33A3A).withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    alasanPenolakan.isNotEmpty
                        ? 'Alasan: $alasanPenolakan'
                        : 'Alasan penolakan belum diisi.',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFB33A3A),
                      height: 1.3,
                    ),
                  ),
                ),
              ],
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
                        color: _textDark.withValues(alpha: 0.72),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (adaFoto)
                    Row(
                      children: [
                        Icon(
                          Icons.image_outlined,
                          size: 14,
                          color: _sageDark.withValues(alpha: 0.7),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Ada foto',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _sageDark.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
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
                      style: TextStyle(
                        fontSize: 12,
                        color: _textDark.withValues(alpha: 0.72),
                      ),
                      overflow: TextOverflow.ellipsis,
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