import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:http/http.dart' as http;
import '../main.dart';
import '../widgets/camera_capture_view.dart';

class AttendanceScreen extends StatefulWidget {
  // Jenis presensi: 'CHECK_IN' (masuk) atau 'CHECK_OUT' (pulang)
  final String attendanceType;
  const AttendanceScreen({super.key, this.attendanceType = 'CHECK_IN'});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  CameraController? _cameraController;
  final Color primaryColor = const Color(0xFF526CFF);

  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableContours: true,
      enableClassification: false,
      enableLandmarks: true,
      enableTracking: true,
      performanceMode: FaceDetectorMode.fast,
    ),
  );

  bool _isProcessing = false;
  bool _isCapturing = false;
  String _statusText = "Turn your face into the circle";

  bool _isBlinking = false;
  int _consecutiveBlinkFrames = 0;
  final int _blinkThresholdFrames = 2;

  // DETEKSI KEDIP ADAPTIF: threshold EAR absolut gagal untuk pengguna dengan
  // bukaan mata sempit (EAR mata-terbuka tiap orang berbeda; lih. Soukupova &
  // Cech 2016). Baseline mata terbuka dikalibrasi per pengguna dari beberapa
  // frame awal, lalu kedip dideteksi sebagai PENURUNAN RELATIF dari baseline.
  double _earBaseline = 0.0;
  int _baselineFrames = 0;
  static const int _minBaselineFrames = 5;
  static const double _blinkDropRatio = 0.65; // kedip: EAR < 65% baseline
  static const double _reopenRatio = 0.85; // terbuka lagi: EAR > 85% baseline

  // PENCATAT WAKTU LIVENESS STARTS
  Stopwatch? _livenessTimer;

  final String serverUrl = 'http://192.168.1.23:3000/api/recognize';

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    final frontCamera = cameras.firstWhere(
      (camera) => camera.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );

    _cameraController = CameraController(
      frontCamera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid
          ? ImageFormatGroup.nv21
          : ImageFormatGroup.bgra8888,
    );

    await _cameraController!.initialize();
    if (!mounted) return;

    _cameraController!.startImageStream((CameraImage image) {
      if (!_isProcessing && !_isCapturing) {
        _processCameraImage(image);
      }
    });

    setState(() {});
  }

  Future<void> _processCameraImage(CameraImage image) async {
    _isProcessing = true;
    try {
      final WriteBuffer allBytes = WriteBuffer();
      for (final Plane plane in image.planes) {
        allBytes.putUint8List(plane.bytes);
      }
      final bytes = allBytes.done().buffer.asUint8List();

      final Size imageSize = Size(
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final imageRotation =
          InputImageRotationValue.fromRawValue(
            _cameraController!.description.sensorOrientation,
          ) ??
          InputImageRotation.rotation270deg;
      final inputImageFormat =
          InputImageFormatValue.fromRawValue(image.format.raw) ??
          InputImageFormat.nv21;

      final inputImageData = InputImageMetadata(
        size: imageSize,
        rotation: imageRotation,
        format: inputImageFormat,
        bytesPerRow: image.planes[0].bytesPerRow,
      );

      final inputImage = InputImage.fromBytes(
        bytes: bytes,
        metadata: inputImageData,
      );
      await _checkFaceAndLiveness(inputImage, imageSize);
    } catch (e) {
      debugPrint("Error processing image: $e");
    } finally {
      _isProcessing = false;
    }
  }

  double _euclideanDistance(Point<int> p1, Point<int> p2) {
    return sqrt(pow(p1.x - p2.x, 2) + pow(p1.y - p2.y, 2));
  }

  double _calculateEAR(FaceContour? eyeContour) {
    if (eyeContour == null || eyeContour.points.isEmpty) return 0.0;
    List<Point<int>> pts = eyeContour.points;
    if (pts.length < 16) return 0.0;

    Point<int> p1 = pts[0];
    Point<int> p2 = pts[4];
    Point<int> p3 = pts[3];
    Point<int> p4 = pts[8];
    Point<int> p5 = pts[13];
    Point<int> p6 = pts[12];

    double vertical1 = _euclideanDistance(p2, p6);
    double vertical2 = _euclideanDistance(p3, p5);
    double horizontal = _euclideanDistance(p1, p4);

    return horizontal == 0 ? 0.0 : (vertical1 + vertical2) / (2.0 * horizontal);
  }

  Future<void> _checkFaceAndLiveness(
    InputImage inputImage,
    Size imageSize,
  ) async {
    final faces = await _faceDetector.processImage(inputImage);

    if (faces.isEmpty) {
      // Wajah hilang (mis. orang berikutnya di antrean kios) - reset timer,
      // status kedip, DAN baseline agar terkalibrasi ulang untuk orang baru
      _resetBlinkState();
      _updateStatus("Turn your face into the circle");
      return;
    }

    if (faces.length > 1) {
      _updateStatus("Make sure there is only 1 face!");
      return;
    }
    // MULAI TIMER SAAT WAJAH TERDETEKSI
    if (_livenessTimer == null) {
      _livenessTimer = Stopwatch()..start();
    }

    final face = faces.first;
    final Rect boundingBox = face.boundingBox;
    final double centerX = imageSize.width / 2;
    final double centerY = imageSize.height / 2;

    final double faceCenterX = boundingBox.center.dx;
    final double faceCenterY = boundingBox.center.dy;

    final double toleranceX = imageSize.width * 0.20;
    final double toleranceY = imageSize.height * 0.20;

    bool isCentered =
        (faceCenterX - centerX).abs() < toleranceX &&
        (faceCenterY - centerY).abs() < toleranceY;
    bool isLargeEnough = boundingBox.height > (imageSize.height * 0.35);

    if (!isCentered) {
      _updateStatus("Position your face in the center");
      _resetBlinkState();
    } else if (!isLargeEnough) {
      _updateStatus("Move a bit closer to the camera");
      _resetBlinkState();
    } else {
      final leftEAR = _calculateEAR(face.contours[FaceContourType.leftEye]);
      final rightEAR = _calculateEAR(face.contours[FaceContourType.rightEye]);
      double earValue = (leftEAR + rightEAR) / 2.0;

      if (earValue <= 0.0) return; // kontur mata tidak terbaca di frame ini

      // FASE KALIBRASI: ambil baseline EAR mata terbuka pengguna INI.
      // Memakai nilai maksimum beberapa frame awal agar baseline tidak
      // terkontaminasi bila pengguna kebetulan sedang berkedip.
      if (_baselineFrames < _minBaselineFrames) {
        _earBaseline = max(_earBaseline, earValue);
        _baselineFrames++;
        _updateStatus("Position is good! Please blink");
        return;
      }

      final double blinkThreshold = _earBaseline * _blinkDropRatio;
      final double reopenThreshold = _earBaseline * _reopenRatio;

      if (earValue < blinkThreshold) {
        _consecutiveBlinkFrames++;
        if (_consecutiveBlinkFrames >= _blinkThresholdFrames) {
          _isBlinking = true;
          _updateStatus("Verifying...");
        }
      } else if (earValue > reopenThreshold && _isBlinking) {
        // HENTIKAN TIMER DAN CETAK BUKTI LATENSI LIVENESS
        _livenessTimer?.stop();
        final elapsedMs = _livenessTimer?.elapsedMilliseconds ?? 0;
        final elapsedSec = elapsedMs / 1000.0;
        debugPrint(
          "⏱️ [SKRIPSI] Waktu Latensi Liveness: $elapsedSec detik ($elapsedMs ms)",
        );

        _livenessTimer = null; // Reset untuk absen berikutnya

        _isBlinking = false;
        _consecutiveBlinkFrames = 0;
        _isCapturing = true;

        await _cameraController!.stopImageStream();
        final XFile imageFile = await _cameraController!.takePicture();
        await _submitAttendance(imageFile, earValue);
      } else {
        if (earValue > reopenThreshold) {
          _consecutiveBlinkFrames = 0;
          // Perbarui baseline perlahan (EMA) dari frame mata terbuka -
          // mengikuti perubahan jarak/pencahayaan selama sesi berjalan
          _earBaseline = _earBaseline * 0.95 + earValue * 0.05;
        }
        if (!_isBlinking) _updateStatus("Position is good! Please blink");
      }
    }
  }

  void _updateStatus(String text) {
    if (mounted && _statusText != text) {
      setState(() => _statusText = text);
    }
  }

  void _resetBlinkState() {
    _isBlinking = false;
    _consecutiveBlinkFrames = 0;
    // Baseline ikut direset - orang/posisi baru butuh kalibrasi ulang
    _earBaseline = 0.0;
    _baselineFrames = 0;
    // RESET TIMER JIKA WAJAH TIDAK TERDETEKSI ATAU TIDAK BERPOSISI DENGAN BENAR
    _livenessTimer?.stop();
    _livenessTimer = null;
  }

  Future<void> _submitAttendance(XFile imageFile, double earValue) async {
    // Tampilkan loading modern
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Row(
          children: [
            CircularProgressIndicator(color: primaryColor),
            const SizedBox(width: 20),
            const Text(
              "Recognizing faces...",
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );

    try {
      var request = http.MultipartRequest('POST', Uri.parse(serverUrl));
      request.files.add(
        await http.MultipartFile.fromPath('image', imageFile.path),
      );
      request.fields['earValue'] = earValue.toString();
      request.fields['type'] = widget.attendanceType;

      var response = await request.send();
      var responseData = await http.Response.fromStream(response);
      var result = jsonDecode(responseData.body);

      if (!mounted) return;
      Navigator.pop(context); // Tutup loading

      if (response.statusCode == 200 && result['success'] == true) {
        final bool isDuplicate = result['duplicate'] == true;
        final bool isCheckOut = widget.attendanceType == 'CHECK_OUT';
        _showResultDialog(
          title: isDuplicate
              ? 'Already Recorded'
              : (isCheckOut ? 'Check-Out Successful!' : 'Check-In Successful!'),
          message: isDuplicate
              ? (result['message'] ?? 'Your attendance is already recorded.')
              : 'Hello, ${result['data']['name']}.',
          color: isDuplicate ? Colors.blue.shade600 : Colors.green.shade600,
          icon: isDuplicate
              ? Icons.info_outline_rounded
              : Icons.check_circle_outline_rounded,
        );
      } else {
        _showResultDialog(
          title: 'Face Not Recognized',
          message:
              result['message'] ??
              'Please make sure your face is registered in the system.',
          color: Colors.red.shade600,
          icon: Icons.error_outline_rounded,
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Tutup loading
        _showResultDialog(
          title: 'Server Issue',
          message:
              'Unable to connect to the server. Please check your network connection.',
          color: Colors.orange.shade600,
          icon: Icons.wifi_off_rounded,
        );
      }
    }
  }

  // Notifikasi hasil mode kios: tampil 2 detik, tutup otomatis tanpa tombol,
  // lalu kamera langsung memindai lagi (untuk antrean presensi di perangkat kantor)
  void _showResultDialog({
    required String title,
    required String message,
    required Color color,
    required IconData icon,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        Future.delayed(const Duration(seconds: 2), () {
          if (dialogContext.mounted) {
            Navigator.of(dialogContext).pop();
          }
        });
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          contentPadding: const EdgeInsets.all(24),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 80, color: color),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey.shade700),
              ),
            ],
          ),
        );
      },
    ).then((_) {
      // Setelah notifikasi tertutup, lanjutkan pemindaian untuk orang berikutnya
      if (mounted) _resetCamera();
    });
  }

  void _resetCamera() {
    setState(() {
      _isCapturing = false;
      _statusText = "Position your face in the center";
      _resetBlinkState();
    });
    _cameraController!.startImageStream((image) {
      if (!_isProcessing && !_isCapturing) _processCameraImage(image);
    });
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    _faceDetector.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(
          widget.attendanceType == 'CHECK_OUT' ? 'Check Out' : 'Check In',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      extendBodyBehindAppBar: true,
      body: CameraCaptureView(
        controller: _cameraController!,
        primaryColor: primaryColor,
        overlayOpacity: 0.65,
        strokeOpacity: 0.8,
        children: [
          Positioned(
            bottom: 80,
            left: 30,
            right: 30,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.95),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _statusText.contains("Blink")
                        ? Icons.remove_red_eye_rounded
                        : Icons.face_rounded,
                    color: _statusText.contains("Blink")
                        ? Colors.green.shade600
                        : primaryColor,
                    size: 32,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _statusText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _statusText.contains("Blink")
                          ? Colors.green.shade700
                          : primaryColor,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
