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
  const AttendanceScreen({super.key});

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

  // PENCATAT WAKTU LIVENESS STARTS
  Stopwatch? _livenessTimer;

  // Variabel baru untuk menampilkan EAR Real-time
  double _currentEAR = 0.0;

  final String serverUrl = 'http://192.168.1.143:3000/api/recognize';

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
      // HENTIKAN TIMER JIKA WAJAH TIDAK TERDETEKSI
      _livenessTimer?.stop();
      _livenessTimer = null;

      _updateStatus("Turn your face into the circle");
      if (mounted) setState(() => _currentEAR = 0.0);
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

      // Update EAR ke UI Realtime
      if (mounted) {
        setState(() {
          _currentEAR = earValue;
        });
      }

      if (earValue > 0.0 && earValue < 0.15) {
        _consecutiveBlinkFrames++;
        if (_consecutiveBlinkFrames >= _blinkThresholdFrames) {
          _isBlinking = true;
          _updateStatus("Verifying...");
        }
      } else if (earValue > 0.20 && _isBlinking) {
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
        if (earValue > 0.20) _consecutiveBlinkFrames = 0;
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
    // RESET TIMER JIKA WAJAH TIDAK TERDETEKSI ATAU TIDAK BERPOSISI DENGAN BENAR
    _livenessTimer?.stop();
    _livenessTimer = null;

    if (mounted) setState(() => _currentEAR = 0.0);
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

      var response = await request.send();
      var responseData = await http.Response.fromStream(response);
      var result = jsonDecode(responseData.body);

      if (!mounted) return;
      Navigator.pop(context); // Tutup loading

      if (response.statusCode == 200 && result['success'] == true) {
        // Ambil distance dari dalam object 'data' untuk kasus Sukses
        double? dist =
            result['data'] != null && result['data']['distance'] != null
            ? double.tryParse(result['data']['distance'].toString())
            : null;

        String distText = dist != null
            ? '\n\nEuclidean Distance: ${dist.toStringAsFixed(3)}\n(Threshold < 0.4)'
            : '';

        _showResultDialog(
          isSuccess: true,
          title: 'Attendance Successful!',
          message: 'Hello, ${result['data']['name']}.$distText',
          color: Colors.green.shade600,
          icon: Icons.check_circle_outline_rounded,
        );
      } else {
        // Ambil distance dari luar (root level) untuk kasus Gagal/Wajah Asing
        double? dist = result['distance'] != null
            ? double.tryParse(result['distance'].toString())
            : null;

        String distText = dist != null
            ? '\n\nEuclidean Distance: ${dist.toStringAsFixed(3)}\n(Threshold < 0.4)'
            : '';

        _showResultDialog(
          isSuccess: false,
          title: 'Face Not Recognized',
          message:
              '${result['message'] ?? 'Please make sure your face is registered in the system.'}$distText',
          color: Colors.red.shade600,
          icon: Icons.error_outline_rounded,
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Tutup loading
        _showResultDialog(
          isSuccess: false,
          title: 'Server Issue',
          message:
              'Unable to connect to the server. Please check your network connection.',
          color: Colors.orange.shade600,
          icon: Icons.wifi_off_rounded,
        );
      }
    }
  }

  void _showResultDialog({
    required bool isSuccess,
    required String title,
    required String message,
    required Color color,
    required IconData icon,
  }) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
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
        actionsAlignment: MainAxisAlignment.center,
        actionsPadding: const EdgeInsets.only(bottom: 20),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isSuccess ? primaryColor : Colors.grey.shade200,
              foregroundColor: isSuccess ? Colors.white : Colors.grey.shade800,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              Navigator.pop(context);
              if (isSuccess) {
                Navigator.pop(context);
              } else {
                _resetCamera();
              }
            },
            child: Text(
              isSuccess ? 'Done' : 'Try Again',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ],
      ),
    );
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
        title: const Text(
          'Record Attendance',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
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
                  const SizedBox(height: 8),
                  // MENAMPILKAN NILAI EAR REALTIME
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Real-time EAR: ${_currentEAR.toStringAsFixed(3)}',
                      style: TextStyle(
                        color: Colors.grey.shade800,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFamily:
                            'monospace', // Font ala coding biar makin ilmiah
                      ),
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
