import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class DetailLaporanScreen extends StatelessWidget {
  const DetailLaporanScreen({super.key});

  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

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
        return 'Laporan sedang ditinjau oleh petugas.';
      case 'diverifikasi':
        return 'Kerusakan telah diverifikasi oleh petugas.';
      case 'diterima':
        return 'Laporan diterima dan dijadwalkan untuk ditindaklanjuti.';
      case 'diproses':
        return 'Perbaikan fasilitas sedang dikerjakan.';
      case 'selesai':
        return 'Perbaikan fasilitas telah selesai dilakukan.';
      default:
        return 'Status laporan diperbarui menjadi $status.';
    }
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
        catatan: 'Laporan berhasil dikirim dan menunggu ditinjau petugas.',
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

  @override
  Widget build(BuildContext context) {
    final docId = ModalRoute.of(context)?.settings.arguments as String?;

    if (docId == null || docId.isEmpty) {
      return Scaffold(
        backgroundColor: _creamBg,
        appBar: AppBar(
          backgroundColor: _sageDark,
          foregroundColor: _creamBg,
          title: const Text('Detail Laporan'),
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
          'Detail Laporan',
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
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: _sagePrimary),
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
          final status = (data['status'] ?? 'Baru').toString();
          final alasanPenolakan = (data['alasanPenolakan'] ?? '').toString();
          final fotoBase64 = (data['fotoBase64'] ?? '').toString();
          final adaFotoSelesai = data['adaFotoSelesai'] == true;
          final tanggal = _formatTanggal(data['tanggalDibuat']);
          final badgeColor = _statusColor(status);
          final kodeId = docId.length >= 6
              ? docId.substring(0, 6).toUpperCase()
              : docId.toUpperCase();
          final riwayatList = _parseRiwayat(data);

          Uint8List? imageBytes;
          if (fotoBase64.isNotEmpty) {
            try {
              imageBytes = base64Decode(fotoBase64);
            } catch (_) {
              imageBytes = null;
            }
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Kartu Status & ID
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
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ID: #$kodeId',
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
                        ],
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
                          status,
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

                // Ringkasan Progress Tahapan
                _buildProgressTahapan(status),
                const SizedBox(height: 12),

                // Bukti Foto Selesai Diperbaiki (dari Petugas)
                if (adaFotoSelesai) ...[
                  _buildKartuBuktiSelesai(context, docId),
                  const SizedBox(height: 12),
                ],

                // Kotak Alasan Penolakan (muncul hanya jika Ditolak)
                if (status.toLowerCase() == 'ditolak') ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFB33A3A).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFFB33A3A).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: Color(0xFFB33A3A),
                              size: 18,
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Alasan Penolakan',
                              style: TextStyle(
                                color: Color(0xFFB33A3A),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          alasanPenolakan.isNotEmpty
                              ? alasanPenolakan
                              : 'Tidak ada keterangan tambahan dari petugas.',
                          style: const TextStyle(
                            fontSize: 13,
                            color: _textDark,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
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
                          onTap: () => _bukaFotoFullscreen(context, imageBytes!),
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
                                    height: 180,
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

                // Rincian Laporan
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

                // Timeline Alur Pengerjaan
                _buildAlurPengerjaan(riwayatList),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildKartuBuktiSelesai(BuildContext context, String docId) {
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
        final oleh = (bukti['oleh'] ?? 'Petugas').toString();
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
              color: const Color(0xFF2E7D32).withValues(alpha: 0.4),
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
                    size: 19,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Bukti Selesai Diperbaiki',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '$tanggal • $oleh',
                style: TextStyle(
                  fontSize: 11,
                  color: _textDark.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(height: 10),
              GestureDetector(
                onTap: () => _bukaFotoFullscreen(context, bytes!),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      Image.memory(
                        bytes,
                        height: 210,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          height: 160,
                          color: _sageSoft,
                          alignment: Alignment.center,
                          child: const Text('Foto bukti gagal dimuat'),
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
              if (catatan.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  catatan,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: _textDark,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildProgressTahapan(String status) {
    final tahap = _tahapIndex(status);
    if (tahap == -1) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _creamCard,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFFB33A3A).withValues(alpha: 0.3),
          ),
        ),
        child: const Row(
          children: [
            Icon(Icons.cancel_rounded, color: Color(0xFFB33A3A), size: 22),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Alur pengerjaan dihentikan karena laporan ditolak petugas.',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFB33A3A),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final List<String> labels = [
      'Terkirim',
      'Ditinjau',
      'Diproses',
      'Selesai',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _sagePrimary.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++) ...[
            Expanded(
              child: Column(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i <= tahap ? _sagePrimary : _sageSoft,
                    ),
                    child: Icon(
                      i < tahap
                          ? Icons.check_rounded
                          : (i == tahap ? Icons.circle : Icons.circle_outlined),
                      size: i == tahap ? 10 : 14,
                      color: i <= tahap
                          ? Colors.white
                          : _sageDark.withValues(alpha: 0.35),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight:
                          i <= tahap ? FontWeight.w700 : FontWeight.w500,
                      color: i <= tahap
                          ? _sageDark
                          : _textDark.withValues(alpha: 0.45),
                    ),
                  ),
                ],
              ),
            ),
            if (i < labels.length - 1)
              Container(
                width: 16,
                height: 2,
                margin: const EdgeInsets.only(bottom: 18),
                color: i < tahap ? _sagePrimary : _sageSoft,
              ),
          ],
        ],
      ),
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
          const Row(
            children: [
              Icon(Icons.timeline_rounded, color: _sageDark, size: 18),
              SizedBox(width: 6),
              Text(
                'Alur Pengerjaan',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _sageDark,
                ),
              ),
            ],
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
                            'Status Terkini',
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