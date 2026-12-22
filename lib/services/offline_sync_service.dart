import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef DrafMap = Map<String, dynamic>;

class SyncResult {
  final bool offline;
  final bool sedangBerjalan;
  final int sukses;
  final int gagal;
  final int terlaluBesar;

  const SyncResult({
    this.offline = false,
    this.sedangBerjalan = false,
    this.sukses = 0,
    this.gagal = 0,
    this.terlaluBesar = 0,
  });
}

class OfflineSyncService {
  static const String _keyDraf = 'draf_pengaduan';
  static const String _keyUid = 'cached_uid';
  static const String _keyRole = 'cached_role';
  static const String _keyNama = 'cached_nama';
  static const String _keyAkunOffline = 'akun_offline_cache';

  static bool _sedangSinkron = false;

  static Future<void> simpanCachePengguna({
    required String uid,
    required String role,
    String nama = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUid, uid);
    await prefs.setString(_keyRole, role.trim().toLowerCase());
    if (nama.trim().isNotEmpty) {
      await prefs.setString(_keyNama, nama.trim());
    }
  }

  static Future<String?> ambilCacheRole(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_keyUid) != uid) return null;
    final role = prefs.getString(_keyRole);
    return (role == null || role.isEmpty) ? null : role;
  }

  static Future<String?> ambilCacheNama(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_keyUid) != uid) return null;
    return prefs.getString(_keyNama);
  }

  /// Menghapus cache sesi saat logout TANPA menghapus draf laporan offline maupun akun offline.
  static Future<void> hapusCachePengguna() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyUid);
    await prefs.remove(_keyRole);
    await prefs.remove(_keyNama);
  }

  /// Simpan akun yang berhasil login online agar bisa login ulang saat mode offline/pesawat.
  static Future<void> simpanAkunOffline({
    required String email,
    required String password,
    required String uid,
    required String role,
    String nama = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList = prefs.getStringList(_keyAkunOffline) ?? [];
    final normalizedEmail = email.trim().toLowerCase();
    final encodedPass = base64Encode(utf8.encode(password));

    final List<String> baru = [];
    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final map = DrafMap.from(decoded);
          if ((map['email'] ?? '').toString().toLowerCase() ==
              normalizedEmail) {
            continue;
          }
          baru.add(raw);
        }
      } catch (_) {}
    }

    baru.add(
      jsonEncode({
        'email': normalizedEmail,
        'pass': encodedPass,
        'uid': uid,
        'role': role.trim().toLowerCase(),
        'nama': nama.trim(),
      }),
    );
    await prefs.setStringList(_keyAkunOffline, baru);
    debugPrint(
        'CACHE OFFLINE TERSIMPAN: $normalizedEmail (${baru.length} akun)');
  }

  /// Verifikasi login saat mode offline/pesawat dari cache lokal.
  static Future<DrafMap?> verifikasiLoginOffline({
    required String email,
    required String password,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList = prefs.getStringList(_keyAkunOffline) ?? [];
    final normalizedEmail = email.trim().toLowerCase();
    final encodedPass = base64Encode(utf8.encode(password));

    debugPrint(
        'CEK OFFLINE: $normalizedEmail | JUMLAH TERSIMPAN: ${rawList.length}');

    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final map = DrafMap.from(decoded);
          if ((map['email'] ?? '').toString().toLowerCase() ==
                  normalizedEmail &&
              (map['pass'] ?? '').toString() == encodedPass) {
            return map;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  /// Login ulang diam-diam ke Firebase Auth saat beralih dari offline ke online.
  static Future<bool> reLoginOtomatisDariCache({String? uidTarget}) async {
    if (FirebaseAuth.instance.currentUser != null) return true;

    final bool online = await cekKoneksiInternet();
    if (!online) return false;

    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList = prefs.getStringList(_keyAkunOffline) ?? [];
    final String uidDicari = (uidTarget != null && uidTarget.isNotEmpty)
        ? uidTarget
        : (prefs.getString(_keyUid) ?? '');

    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final map = DrafMap.from(decoded);
          final uidAkun = (map['uid'] ?? '').toString();
          if (uidDicari.isNotEmpty && uidAkun != uidDicari) continue;

          final email = (map['email'] ?? '').toString().trim();
          final passB64 = (map['pass'] ?? '').toString();
          if (email.isEmpty || passB64.isEmpty) continue;

          final password = utf8.decode(base64Decode(passB64));
          await FirebaseAuth.instance
              .signInWithEmailAndPassword(email: email, password: password)
              .timeout(const Duration(seconds: 10));
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  /// Mengecek apakah benar-benar ada akses internet (aman untuk mode pesawat).
  static Future<bool> cekKoneksiInternet() async {
    try {
      final result = await Connectivity().checkConnectivity();
      if (result.isEmpty ||
          result.every((r) => r == ConnectivityResult.none)) {
        return false;
      }

      final lookup = await InternetAddress.lookup('firestore.googleapis.com')
          .timeout(const Duration(seconds: 3));
      return lookup.isNotEmpty && lookup.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static bool errorJaringan(Object error) {
    if (error is TimeoutException || error is SocketException) return true;
    if (error is FirebaseException) {
      return error.code == 'unavailable' ||
          error.code == 'deadline-exceeded' ||
          error.code == 'network-request-failed';
    }
    return false;
  }

  static String idDariDraf(DrafMap draf) {
    final id = (draf['idDraf'] ?? '').toString();
    if (id.isNotEmpty) return id;
    return '${draf['tanggalDibuat'] ?? ''}_${draf['judul'] ?? ''}';
  }

  static Future<void> simpanDrafOffline({
    required String uidPelapor,
    required String judul,
    required String kategori,
    required String lokasi,
    required String deskripsi,
    required String localFotoPath,
    required String fotoBase64,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> draf = prefs.getStringList(_keyDraf) ?? [];
    final String idDraf = DateTime.now().millisecondsSinceEpoch.toString();

    final DrafMap payload = {
      'idDraf': idDraf,
      'uidPelapor': uidPelapor,
      'judul': judul,
      'kategori': kategori,
      'lokasi': lokasi,
      'deskripsi': deskripsi,
      'localFotoPath': localFotoPath,
      'fotoBase64': fotoBase64,
      'status': 'Menunggu Sinkronisasi',
      'tanggalDibuat': DateTime.now().toIso8601String(),
    };

    draf.add(jsonEncode(payload));
    await prefs.setStringList(_keyDraf, draf);
  }

  static Future<List<DrafMap>> ambilDaftarDraf({
    String? uidPelapor,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList = prefs.getStringList(_keyDraf) ?? [];
    final List<DrafMap> hasil = [];

    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final map = DrafMap.from(decoded);
          final uid = (map['uidPelapor'] ?? '').toString();
          if (uidPelapor != null && uid.isNotEmpty && uid != uidPelapor) {
            continue;
          }
          map['idDraf'] = idDariDraf(map);
          hasil.add(map);
        }
      } catch (_) {}
    }

    hasil.sort((a, b) {
      final tA = (a['tanggalDibuat'] ?? '').toString();
      final tB = (b['tanggalDibuat'] ?? '').toString();
      return tB.compareTo(tA);
    });
    return hasil;
  }

  static Future<void> hapusDraf(String idDraf) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList = prefs.getStringList(_keyDraf) ?? [];
    final List<String> sisa = [];

    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final map = DrafMap.from(decoded);
          if (idDariDraf(map) == idDraf) {
            continue;
          }
          sisa.add(raw);
        }
      } catch (_) {}
    }

    await prefs.setStringList(_keyDraf, sisa);
  }

  static Future<SyncResult> sinkronkanSemuaDraf({String? uidPelapor}) async {
    if (_sedangSinkron) {
      return const SyncResult(sedangBerjalan: true);
    }

    final user = FirebaseAuth.instance.currentUser;
    final cachedUid =
        (await SharedPreferences.getInstance()).getString(_keyUid);
    final String? effectiveUid = uidPelapor ?? user?.uid ?? cachedUid;
    if (effectiveUid == null || effectiveUid.isEmpty) {
      return const SyncResult(offline: true);
    }

    final bool online = await cekKoneksiInternet();
    if (!online) {
      return const SyncResult(offline: true);
    }

    if (FirebaseAuth.instance.currentUser == null) {
      await reLoginOtomatisDariCache(uidTarget: effectiveUid);
    }

    _sedangSinkron = true;
    int sukses = 0;
    int gagal = 0;
    int terlaluBesar = 0;
    bool berhentiKarenaOffline = false;

    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> rawList = prefs.getStringList(_keyDraf) ?? [];
      if (rawList.isEmpty) {
        return const SyncResult();
      }

      final firestore = FirebaseFirestore.instance;
      final List<String> sisaList = [];

      for (final raw in rawList) {
        DrafMap? draf;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            draf = DrafMap.from(decoded);
          }
        } catch (_) {
          continue;
        }
        if (draf == null) continue;

        final uidDraf = (draf['uidPelapor'] ?? '').toString();
        if (uidDraf.isNotEmpty && uidDraf != effectiveUid) {
          sisaList.add(raw);
          continue;
        }

        if (berhentiKarenaOffline) {
          sisaList.add(raw);
          gagal++;
          continue;
        }

        String fotoBase64 = (draf['fotoBase64'] ?? '').toString();
        if (fotoBase64.isEmpty) {
          final localPath = (draf['localFotoPath'] ?? '').toString();
          if (localPath.isNotEmpty) {
            try {
              final file = File(localPath);
              if (await file.exists()) {
                final bytes = await file.readAsBytes();
                fotoBase64 = base64Encode(bytes);
              }
            } catch (_) {}
          }
        }

        if (fotoBase64.isEmpty) {
          sisaList.add(raw);
          gagal++;
          continue;
        }

        if (fotoBase64.length > 900000) {
          sisaList.add(raw);
          terlaluBesar++;
          continue;
        }

        final judul = (draf['judul'] ?? 'Tanpa Judul').toString();
        final kategori = (draf['kategori'] ?? 'Lainnya').toString();
        final lokasi =
            (draf['lokasi'] ?? 'Lantai 3 Fakultas Teknik UNIS').toString();
        final deskripsi = (draf['deskripsi'] ?? '-').toString();
        final tanggalLokal = (draf['tanggalDibuat'] ?? '').toString();
        final String ownerUid =
            FirebaseAuth.instance.currentUser?.uid ??
                (uidDraf.isNotEmpty ? uidDraf : effectiveUid);

        try {
          final logAwal = <String, dynamic>{
            'status': 'Baru',
            'catatan':
                'Laporan dibuat saat offline dan berhasil disinkronkan ke server.',
            'tanggal': Timestamp.now(),
            'oleh': 'Pelapor',
          };

          final docRef = await firestore
              .collection('pengaduan')
              .add({
                'uidPelapor': ownerUid,
                'judul': judul,
                'kategori': kategori,
                'lokasi': lokasi,
                'deskripsi': deskripsi,
                'fotoBase64': fotoBase64,
                'status': 'Baru',
                'alasanPenolakan': '',
                'riwayatStatus': [logAwal],
                'disinkronDariOffline': true,
                'tanggalDibuatLokal': tanggalLokal,
                'tanggalDibuat': FieldValue.serverTimestamp(),
              })
              .timeout(const Duration(seconds: 15));

          final kodeId = docRef.id.length >= 6
              ? docRef.id.substring(0, 6).toUpperCase()
              : docRef.id.toUpperCase();

          try {
            await firestore
                .collection('notifikasi')
                .add({
                  'uidPenerima': ownerUid,
                  'targetRole': 'Pelapor',
                  'docIdLaporan': docRef.id,
                  'judulLaporan': judul,
                  'judul': 'Laporan Offline Tersinkron',
                  'pesan':
                      'Laporan "$judul" (#$kodeId) yang dibuat offline telah masuk ke server.',
                  'tipe': 'success',
                  'statusLaporan': 'Baru',
                  'sudahDibaca': false,
                  'tanggalDibuat': FieldValue.serverTimestamp(),
                })
                .timeout(const Duration(seconds: 8));

            await firestore
                .collection('notifikasi')
                .add({
                  'uidPenerima': 'petugas',
                  'targetRole': 'Petugas',
                  'docIdLaporan': docRef.id,
                  'judulLaporan': judul,
                  'judul': 'Laporan Baru Masuk',
                  'pesan':
                      'Ada laporan baru "$judul" (#$kodeId) kategori $kategori di $lokasi.',
                  'tipe': 'info',
                  'statusLaporan': 'Baru',
                  'sudahDibaca': false,
                  'tanggalDibuat': FieldValue.serverTimestamp(),
                })
                .timeout(const Duration(seconds: 8));
          } catch (_) {}

          sukses++;
        } catch (e) {
          sisaList.add(raw);
          gagal++;
          if (errorJaringan(e)) {
            berhentiKarenaOffline = true;
          }
        }
      }

      await prefs.setStringList(_keyDraf, sisaList);
      return SyncResult(
        offline: berhentiKarenaOffline,
        sukses: sukses,
        gagal: gagal,
        terlaluBesar: terlaluBesar,
      );
    } finally {
      _sedangSinkron = false;
    }
  }

  static const String _keyCacheLaporanPetugas = 'cache_laporan_petugas';

  /// Simpan daftar laporan terakhir untuk Petugas agar tetap bisa dilihat saat offline.
  static Future<void> simpanCacheLaporanPetugas(
    List<QueryDocumentSnapshot> docs,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> serialized = [];

    for (final doc in docs) {
      final data = Map<String, dynamic>.from(
        (doc.data() as Map<String, dynamic>?) ?? {},
      );
      final Map<String, dynamic> amanJson = {
        'docId': doc.id,
        'judul': (data['judul'] ?? 'Tanpa Judul').toString(),
        'kategori': (data['kategori'] ?? 'Lainnya').toString(),
        'lokasi': (data['lokasi'] ?? '-').toString(),
        'deskripsi': (data['deskripsi'] ?? '-').toString(),
        'status': (data['status'] ?? 'Baru').toString(),
        'uidPelapor': (data['uidPelapor'] ?? '').toString(),
        'fotoBase64': (data['fotoBase64'] ?? '').toString(),
      };
      serialized.add(jsonEncode(amanJson));
    }

    await prefs.setStringList(_keyCacheLaporanPetugas, serialized);
  }

  /// Ambil cache laporan Petugas saat mode offline.
  static Future<List<DrafMap>> ambilCacheLaporanPetugas() async {
    final prefs = await SharedPreferences.getInstance();
    final List<String> rawList =
        prefs.getStringList(_keyCacheLaporanPetugas) ?? [];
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
}