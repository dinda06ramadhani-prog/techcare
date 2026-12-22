import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'offline_sync_service.dart';

class OfflinePetugasService {
  static const String _keyAntreanAksi = 'antrean_aksi_petugas_offline';
  static bool _sedangSync = false;

  static Future<void> simpanAksiStatusOffline({
    required String docId,
    required String statusBaru,
    required String catatan,
    String alasanPenolakan = '',
    String fotoSelesaiBase64 = '',
    String namaPetugas = 'Petugas',
    String judulLaporan = '',
    String uidPelapor = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList = prefs.getStringList(_keyAntreanAksi) ?? [];

    final String idAksi = DateTime.now().millisecondsSinceEpoch.toString();
    final DrafMap payload = {
      'idAksi': idAksi,
      'docId': docId,
      'statusBaru': statusBaru,
      'catatan': catatan,
      'alasanPenolakan': alasanPenolakan,
      'fotoSelesaiBase64': fotoSelesaiBase64,
      'namaPetugas': namaPetugas,
      'judulLaporan': judulLaporan,
      'uidPelapor': uidPelapor,
      'waktuLokal': DateTime.now().toIso8601String(),
    };

    rawList.add(jsonEncode(payload));
    await prefs.setStringList(_keyAntreanAksi, rawList);
  }

  static Future<List<DrafMap>> ambilAntreanAksi() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList = prefs.getStringList(_keyAntreanAksi) ?? [];
    final List<DrafMap> hasil = [];

    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          hasil.add(DrafMap.from(decoded));
        }
      } catch (_) {}
    }

    return hasil;
  }

  static Future<int> sinkronkanAntreanAksi() async {
    if (_sedangSync) return 0;

    final online = await OfflineSyncService.cekKoneksiInternet();
    if (!online) return 0;

    _sedangSync = true;
    int sukses = 0;

    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> rawList = prefs.getStringList(_keyAntreanAksi) ?? [];
      if (rawList.isEmpty) return 0;

      final firestore = FirebaseFirestore.instance;
      final List<String> sisa = [];

      for (final raw in rawList) {
        DrafMap? aksi;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            aksi = DrafMap.from(decoded);
          }
        } catch (_) {
          continue;
        }
        if (aksi == null) continue;

        final docId = (aksi['docId'] ?? '').toString();
        final statusBaru = (aksi['statusBaru'] ?? '').toString();
        final catatan = (aksi['catatan'] ?? '').toString();
        final alasanPenolakan = (aksi['alasanPenolakan'] ?? '').toString();
        final fotoSelesaiBase64 = (aksi['fotoSelesaiBase64'] ?? '').toString();
        final namaPetugas = (aksi['namaPetugas'] ?? 'Petugas').toString();
        final judulLaporan = (aksi['judulLaporan'] ?? 'Laporan').toString();
        final uidPelapor = (aksi['uidPelapor'] ?? '').toString();

        if (docId.isEmpty || statusBaru.isEmpty) continue;

        try {
          final DrafMap logBaru = {
            'status': statusBaru,
            'catatan': '$catatan (disinkronkan dari offline)',
            'tanggal': Timestamp.now(),
            'oleh': namaPetugas,
          };

          final DrafMap updateData = {
            'status': statusBaru,
            'riwayatStatus': FieldValue.arrayUnion([logBaru]),
            'tanggalDiperbarui': FieldValue.serverTimestamp(),
          };

          if (statusBaru.toLowerCase() == 'ditolak') {
            updateData['alasanPenolakan'] = alasanPenolakan;
          }

          if (fotoSelesaiBase64.isNotEmpty) {
            updateData['adaFotoSelesai'] = true;
            await firestore
                .collection('bukti_selesai')
                .doc(docId)
                .set({
                  'docIdLaporan': docId,
                  'fotoBase64': fotoSelesaiBase64,
                  'catatan': catatan,
                  'oleh': namaPetugas,
                  'tanggalSelesai': FieldValue.serverTimestamp(),
                })
                .timeout(const Duration(seconds: 15));
          }

          await firestore
              .collection('pengaduan')
              .doc(docId)
              .update(updateData)
              .timeout(const Duration(seconds: 15));

          if (uidPelapor.isNotEmpty) {
            try {
              await firestore
                  .collection('notifikasi')
                  .add({
                    'uidPenerima': uidPelapor,
                    'targetRole': 'Pelapor',
                    'docIdLaporan': docId,
                    'judulLaporan': judulLaporan,
                    'judul': 'Status Laporan Diperbarui',
                    'pesan':
                        'Status laporan "$judulLaporan" kini menjadi $statusBaru.',
                    'tipe': statusBaru.toLowerCase() == 'ditolak'
                        ? 'error'
                        : 'info',
                    'statusLaporan': statusBaru,
                    'sudahDibaca': false,
                    'tanggalDibuat': FieldValue.serverTimestamp(),
                  })
                  .timeout(const Duration(seconds: 8));
            } catch (_) {}
          }

          sukses++;
        } catch (_) {
          sisa.add(raw);
        }
      }

      await prefs.setStringList(_keyAntreanAksi, sisa);
      return sukses;
    } finally {
      _sedangSync = false;
    }
  }
}