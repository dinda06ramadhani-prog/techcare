import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../widgets/sweet_alert.dart';

/// Tombol lonceng dengan badge angka notifikasi belum dibaca untuk AppBar.
class NotifikasiBellButton extends StatelessWidget {
  final bool isPetugas;
  final Color iconColor;
  final int badgeFallbackCount;
  final ValueChanged<String>? onReturnAction;

  const NotifikasiBellButton({
    super.key,
    this.isPetugas = false,
    this.iconColor = const Color(0xFFF6F2E9),
    this.badgeFallbackCount = 0,
    this.onReturnAction,
  });

  Future<void> _bukaHalaman(BuildContext context) async {
    final result = await Navigator.pushNamed(
      context,
      isPetugas ? '/notifikasi-admin' : '/notifikasi',
    );
    if (result is String && result.isNotEmpty && onReturnAction != null) {
      onReturnAction!(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final targetId = isPetugas ? 'petugas' : uid;

    if (targetId.isEmpty) {
      return IconButton(
        tooltip: 'Notifikasi',
        onPressed: () => _bukaHalaman(context),
        icon: Icon(Icons.notifications_outlined, color: iconColor),
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('notifikasi')
          .where('uidPenerima', isEqualTo: targetId)
          .snapshots(),
      builder: (context, snapshot) {
        int belumDibaca = 0;
        final docs = snapshot.data?.docs ?? [];
        for (final doc in docs) {
          final data = (doc.data() as Map<String, dynamic>?) ?? {};
          if (data['sudahDibaca'] != true) {
            belumDibaca++;
          }
        }

        final int tampilAngka =
            belumDibaca > 0 ? belumDibaca : (isPetugas ? badgeFallbackCount : 0);
        final bool pakaiWarnaFallback =
            belumDibaca == 0 && isPetugas && badgeFallbackCount > 0;

        return IconButton(
          tooltip: isPetugas && tampilAngka > 0
              ? '$tampilAngka laporan perlu ditindaklanjuti'
              : 'Notifikasi',
          onPressed: () => _bukaHalaman(context),
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              Icon(
                tampilAngka > 0
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_outlined,
                color: iconColor,
              ),
              if (tampilAngka > 0)
                Positioned(
                  right: -5,
                  top: -5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: pakaiWarnaFallback
                          ? const Color(0xFFD97706)
                          : const Color(0xFFB33A3A),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFF334B3E),
                        width: 1.2,
                      ),
                    ),
                    constraints: const BoxConstraints(minWidth: 17),
                    child: Text(
                      tampilAngka > 9 ? '9+' : '$tampilAngka',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class NotifikasiScreen extends StatefulWidget {
  final bool isPetugas;

  const NotifikasiScreen({super.key, this.isPetugas = false});

  @override
  State<NotifikasiScreen> createState() => _NotifikasiScreenState();
}

class _NotifikasiScreenState extends State<NotifikasiScreen> {
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _sagePrimary = Color(0xFF6B8E78);
  static const Color _sageSoft = Color(0xFFE4ECE6);
  static const Color _creamBg = Color(0xFFF6F2E9);
  static const Color _creamCard = Color(0xFFFDFBF7);
  static const Color _textDark = Color(0xFF233029);

  String _filterBaca = 'Semua';
  bool _isUpdatingAll = false;

  SweetAlertType _mapAlertType(String tipe) {
    switch (tipe.toLowerCase()) {
      case 'success':
        return SweetAlertType.success;
      case 'error':
        return SweetAlertType.error;
      case 'warning':
        return SweetAlertType.warning;
      default:
        return SweetAlertType.info;
    }
  }

  Color _tipeColor(String tipe) {
    switch (tipe.toLowerCase()) {
      case 'success':
        return const Color(0xFF2E7D32);
      case 'error':
        return const Color(0xFFB33A3A);
      case 'warning':
        return const Color(0xFFD97706);
      default:
        return _sagePrimary;
    }
  }

  IconData _tipeIcon(String tipe) {
    switch (tipe.toLowerCase()) {
      case 'success':
        return Icons.check_circle_outline_rounded;
      case 'error':
        return Icons.cancel_outlined;
      case 'warning':
        return Icons.engineering_outlined;
      default:
        return Icons.notifications_none_rounded;
    }
  }

  String _formatTanggal(dynamic value) {
    if (value is Timestamp) {
      final dt = value.toDate();
      final dd = dt.day.toString().padLeft(2, '0');
      final mm = dt.month.toString().padLeft(2, '0');
      final hh = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      return '$dd/$mm/${dt.year} • $hh:$min';
    }
    return '-';
  }

  Future<void> _tandaiSatuDibaca(String notifId) async {
    try {
      await FirebaseFirestore.instance
          .collection('notifikasi')
          .doc(notifId)
          .update({'sudahDibaca': true});
    } catch (_) {}
  }

  Future<void> _tandaiSemuaDibaca(List<_NotifItem> daftarBelum) async {
    if (daftarBelum.isEmpty || _isUpdatingAll) return;

    setState(() => _isUpdatingAll = true);
    try {
      final batch = FirebaseFirestore.instance.batch();
      for (final item in daftarBelum) {
        final ref =
            FirebaseFirestore.instance.collection('notifikasi').doc(item.id);
        batch.update(ref, {'sudahDibaca': true});
      }
      await batch.commit();

      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.success,
        title: 'Semua Dibaca',
        message:
            '${daftarBelum.length} notifikasi berhasil ditandai sudah dibaca.',
      );
    } catch (e) {
      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.error,
        title: 'Gagal Memperbarui',
        message: 'Tidak dapat menandai notifikasi: $e',
      );
    } finally {
      if (mounted) setState(() => _isUpdatingAll = false);
    }
  }

  Future<void> _hapusNotifikasi(_NotifItem item) async {
    final konfirmasi = await TechCareAlert.show(
      context,
      type: SweetAlertType.warning,
      title: 'Hapus Notifikasi?',
      message: 'Pesan "${item.judul}" akan dihapus dari daftar notifikasi.',
      confirmText: 'Hapus',
      cancelText: 'Batal',
    );
    if (konfirmasi != true) return;

    try {
      await FirebaseFirestore.instance
          .collection('notifikasi')
          .doc(item.id)
          .delete();
    } catch (e) {
      if (!mounted) return;
      await TechCareAlert.show(
        context,
        type: SweetAlertType.error,
        title: 'Gagal Menghapus',
        message: 'Tidak dapat menghapus notifikasi: $e',
      );
    }
  }

  Future<void> _bukaLaporanLangsung(_NotifItem item) async {
    if (!item.sudahDibaca) {
      await _tandaiSatuDibaca(item.id);
    }
    if (!mounted || item.docIdLaporan.isEmpty) return;
    Navigator.pushNamed(
      context,
      widget.isPetugas ? '/kelola-laporan' : '/detail-laporan',
      arguments: item.docIdLaporan,
    );
  }

  Future<void> _bukaNotifikasi(_NotifItem item) async {
    if (!item.sudahDibaca) {
      _tandaiSatuDibaca(item.id);
    }

    final hasLaporan = item.docIdLaporan.isNotEmpty;
    final statusInfo = item.statusLaporan.isNotEmpty
        ? '\n\nStatus terkini: ${item.statusLaporan}'
        : '';

    final lihatDetail = await TechCareAlert.show(
      context,
      type: _mapAlertType(item.tipe),
      title: item.judul,
      message: '${item.pesan}$statusInfo',
      confirmText: hasLaporan
          ? (widget.isPetugas ? 'Tindak Lanjut' : 'Lihat Laporan')
          : 'OK',
      cancelText: hasLaporan ? 'Tutup' : null,
    );

    if (lihatDetail == true && hasLaporan && mounted) {
      Navigator.pushNamed(
        context,
        widget.isPetugas ? '/kelola-laporan' : '/detail-laporan',
        arguments: item.docIdLaporan,
      );
    }
  }

  Widget _buildBannerBelumVerifikasi() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('pengaduan')
          .where('status', isEqualTo: 'Baru')
          .snapshots(),
      builder: (context, snapshot) {
        final jumlahBaru = snapshot.data?.docs.length ?? 0;
        if (jumlahBaru == 0) return const SizedBox.shrink();

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFD97706).withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFFD97706).withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFD97706).withValues(alpha: 0.18),
                ),
                child: const Icon(
                  Icons.assignment_late_outlined,
                  color: Color(0xFFB45309),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$jumlahBaru laporan belum diverifikasi',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Segera periksa laporan masuk untuk ditindaklanjuti.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _textDark.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, 'Baru'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD97706),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text(
                  'Tindak Lanjut',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final targetId = widget.isPetugas ? 'petugas' : uid;

    return Scaffold(
      backgroundColor: _creamBg,
      appBar: AppBar(
        backgroundColor: _sageDark,
        foregroundColor: _creamBg,
        elevation: 0,
        title: Text(
          widget.isPetugas ? 'Notifikasi Petugas' : 'Notifikasi',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ),
      body: targetId.isEmpty
          ? const Center(child: Text('Silakan login terlebih dahulu.'))
          : Column(
              children: [
                if (widget.isPetugas) _buildBannerBelumVerifikasi(),
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('notifikasi')
                        .where('uidPenerima', isEqualTo: targetId)
                        .snapshots(),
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
                                  'Gagal memuat notifikasi',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: _textDark,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Periksa koneksi internet atau Firestore Rules koleksi notifikasi.',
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

                      final semua = <_NotifItem>[];
                      for (final doc in snapshot.data?.docs ?? []) {
                        final data =
                            (doc.data() as Map<String, dynamic>?) ?? {};
                        semua.add(
                          _NotifItem(
                            id: doc.id,
                            judul: (data['judul'] ?? 'Notifikasi').toString(),
                            pesan: (data['pesan'] ?? '').toString(),
                            tipe: (data['tipe'] ?? 'info').toString(),
                            docIdLaporan:
                                (data['docIdLaporan'] ?? '').toString(),
                            statusLaporan:
                                (data['statusLaporan'] ?? '').toString(),
                            sudahDibaca: data['sudahDibaca'] == true,
                            tanggal: data['tanggalDibuat'],
                          ),
                        );
                      }

                      semua.sort((a, b) => b.tanggalMs.compareTo(a.tanggalMs));

                      final belumList =
                          semua.where((item) => !item.sudahDibaca).toList();
                      final sudahList =
                          semua.where((item) => item.sudahDibaca).toList();

                      final tampilList = _filterBaca == 'Belum Dibaca'
                          ? belumList
                          : _filterBaca == 'Sudah Dibaca'
                              ? sudahList
                              : semua;

                      return Column(
                        children: [
                          // Panel Filter & Tombol Tandai Semua Dibaca
                          Container(
                            width: double.infinity,
                            margin: EdgeInsets.only(
                              top: widget.isPetugas ? 12 : 0,
                            ),
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            decoration: const BoxDecoration(
                              color: _creamCard,
                              border: Border(
                                top: BorderSide(color: _sageSoft),
                                bottom: BorderSide(color: _sageSoft),
                              ),
                            ),
                            child: Column(
                              children: [
                                SizedBox(
                                  height: 36,
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    children: [
                                      _buildFilterChip(
                                        value: 'Semua',
                                        label: 'Semua (${semua.length})',
                                      ),
                                      const SizedBox(width: 8),
                                      _buildFilterChip(
                                        value: 'Belum Dibaca',
                                        label:
                                            'Belum Dibaca (${belumList.length})',
                                      ),
                                      const SizedBox(width: 8),
                                      _buildFilterChip(
                                        value: 'Sudah Dibaca',
                                        label:
                                            'Sudah Dibaca (${sudahList.length})',
                                      ),
                                    ],
                                  ),
                                ),
                                if (belumList.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton.icon(
                                      onPressed: _isUpdatingAll
                                          ? null
                                          : () => _tandaiSemuaDibaca(belumList),
                                      icon: _isUpdatingAll
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: _sageDark,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.done_all_rounded,
                                              size: 18,
                                            ),
                                      label: const Text(
                                        'Tandai semua dibaca',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: _sageDark,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),

                          // Daftar Notifikasi
                          Expanded(
                            child: tampilList.isEmpty
                                ? Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.notifications_off_outlined,
                                            size: 48,
                                            color: _sagePrimary.withValues(
                                              alpha: 0.5,
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            _filterBaca == 'Belum Dibaca'
                                                ? 'Semua pesan sudah dibaca'
                                                : 'Belum ada notifikasi',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              color: _textDark,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            widget.isPetugas
                                                ? 'Notifikasi laporan baru dari pelapor akan muncul di sini.'
                                                : 'Pembaruan status laporan dari petugas akan muncul di sini.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: _textDark.withValues(
                                                alpha: 0.6,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    padding: const EdgeInsets.all(16),
                                    itemCount: tampilList.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 10),
                                    itemBuilder: (context, index) {
                                      return _buildNotifCard(tampilList[index]);
                                    },
                                  ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildFilterChip({required String value, required String label}) {
    final isActive = _filterBaca == value;
    return ChoiceChip(
      label: Text(label),
      selected: isActive,
      onSelected: (_) => setState(() => _filterBaca = value),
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
  }

  Widget _buildNotifCard(_NotifItem item) {
    final color = _tipeColor(item.tipe);
    final belum = !item.sudahDibaca;
    final hasLaporan = item.docIdLaporan.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: belum ? const Color(0xFFF0F5F1) : _creamCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: belum
              ? color.withValues(alpha: 0.4)
              : _sagePrimary.withValues(alpha: 0.16),
          width: belum ? 1.2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _bukaNotifikasi(item),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: belum ? 0.18 : 0.1),
                ),
                child: Icon(_tipeIcon(item.tipe), color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (belum)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: color,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            item.judul,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight:
                                  belum ? FontWeight.w700 : FontWeight.w600,
                              color: _textDark,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: belum
                                ? color.withValues(alpha: 0.14)
                                : _sageSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            belum ? 'Baru' : 'Dibaca',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: belum ? color : _sageDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.pesan,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: _textDark.withValues(alpha: belum ? 0.85 : 0.65),
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          _formatTanggal(item.tanggal),
                          style: TextStyle(
                            fontSize: 11,
                            color: _textDark.withValues(alpha: 0.5),
                          ),
                        ),
                        const Spacer(),
                        if (hasLaporan)
                          TextButton(
                            onPressed: () => _bukaLaporanLangsung(item),
                            style: TextButton.styleFrom(
                              foregroundColor: _sageDark,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              widget.isPetugas
                                  ? 'Tindak Lanjut'
                                  : 'Lihat Detail',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Hapus notifikasi',
                          onPressed: () => _hapusNotifikasi(item),
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: _textDark.withValues(alpha: 0.45),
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
}

class _NotifItem {
  final String id;
  final String judul;
  final String pesan;
  final String tipe;
  final String docIdLaporan;
  final String statusLaporan;
  final bool sudahDibaca;
  final dynamic tanggal;

  const _NotifItem({
    required this.id,
    required this.judul,
    required this.pesan,
    required this.tipe,
    required this.docIdLaporan,
    required this.statusLaporan,
    required this.sudahDibaca,
    required this.tanggal,
  });

  int get tanggalMs {
    if (tanggal is Timestamp) {
      return (tanggal as Timestamp).millisecondsSinceEpoch;
    }
    return 0;
  }
}