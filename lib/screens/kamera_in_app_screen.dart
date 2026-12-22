import 'package:flutter/material.dart';
import 'package:camera/camera.dart';

class KameraInAppScreen extends StatefulWidget {
  const KameraInAppScreen({super.key});

  @override
  State<KameraInAppScreen> createState() => _KameraInAppScreenState();
}

class _KameraInAppScreenState extends State<KameraInAppScreen> {
  static const Color _sageDark = Color(0xFF334B3E);
  static const Color _creamBg = Color(0xFFF6F2E9);

  CameraController? _controller;
  bool _isInitializing = true;
  bool _isTakingPicture = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initKamera();
  }

  Future<void> _initKamera() async {
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _errorMessage = 'Kamera tidak ditemukan pada perangkat ini.';
          _isInitializing = false;
        });
        return;
      }

      // Prioritaskan kamera belakang
      CameraDescription kameraDipilih = cameras.first;
      for (final cam in cameras) {
        if (cam.lensDirection == CameraLensDirection.back) {
          kameraDipilih = cam;
          break;
        }
      }

      controller = CameraController(
        kameraDipilih,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _isInitializing = false;
      });
    } catch (e) {
      await controller?.dispose();
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Gagal membuka kamera: $e';
        _isInitializing = false;
      });
    }
  }

  Future<void> _jepretFoto() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isTakingPicture) {
      return;
    }

    setState(() => _isTakingPicture = true);
    try {
      final XFile file = await controller.takePicture();
      if (!mounted) return;
      Navigator.pop(context, file.path);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isTakingPicture = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengambil foto: $e')),
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: _sageDark,
        foregroundColor: _creamBg,
        title: const Text(
          'Ambil Foto Bukti',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        elevation: 0,
      ),
      body: _isInitializing
          ? const Center(
              child: CircularProgressIndicator(color: _creamBg),
            )
          : (_errorMessage != null ||
                  controller == null ||
                  !controller.value.isInitialized)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _errorMessage ?? 'Kamera belum siap digunakan.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: CameraPreview(controller),
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      color: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: InkWell(
                          onTap: _isTakingPicture ? null : _jepretFoto,
                          borderRadius: BorderRadius.circular(40),
                          child: Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _isTakingPicture
                                  ? Colors.grey
                                  : Colors.white,
                              border: Border.all(
                                color: _sageDark,
                                width: 4,
                              ),
                            ),
                            child: _isTakingPicture
                                ? const Padding(
                                    padding: EdgeInsets.all(20),
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 3,
                                    ),
                                  )
                                : const Icon(
                                    Icons.camera_alt_rounded,
                                    color: _sageDark,
                                    size: 32,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}