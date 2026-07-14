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

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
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

  // DETEKSI KEDIP ADAPTIF: sama dengan attendance_screen - baseline EAR mata
  // terbuka dikalibrasi per pengguna, kedip = penurunan relatif dari baseline
  double _earBaseline = 0.0;
  int _baselineFrames = 0;
  static const int _minBaselineFrames = 5;
  static const double _blinkDropRatio = 0.65;
  static const double _reopenRatio = 0.85;

  final String serverUrl = 'http://10.54.216.78:3000/api/register';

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
      // Reset status kedip + baseline saat wajah hilang dari frame
      _resetBlinkState();
      _updateStatus("Turn your face into the circle");
      return;
    }

    if (faces.length > 1) {
      _updateStatus("Make sure there is only one face!");
      return;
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

      // FASE KALIBRASI: baseline EAR mata terbuka pengguna ini (max dari
      // beberapa frame awal agar tidak terkontaminasi kedipan)
      if (_baselineFrames < _minBaselineFrames) {
        _earBaseline = max(_earBaseline, earValue);
        _baselineFrames++;
        _updateStatus("Position is good! Now BLINK to capture");
        return;
      }

      final double blinkThreshold = _earBaseline * _blinkDropRatio;
      final double reopenThreshold = _earBaseline * _reopenRatio;

      if (earValue < blinkThreshold) {
        _consecutiveBlinkFrames++;
        if (_consecutiveBlinkFrames >= _blinkThresholdFrames) {
          _isBlinking = true;
          _updateStatus("Taking picture...");
        }
      } else if (earValue > reopenThreshold && _isBlinking) {
        _isBlinking = false;
        _consecutiveBlinkFrames = 0;
        _isCapturing = true;
        await _cameraController!.stopImageStream();
        await _showNameInputDialog();
      } else {
        if (earValue > reopenThreshold) {
          _consecutiveBlinkFrames = 0;
          // Perbarui baseline perlahan (EMA) dari frame mata terbuka
          _earBaseline = _earBaseline * 0.95 + earValue * 0.05;
        }
        if (!_isBlinking) {
          _updateStatus("Position is good! Now BLINK to capture");
        }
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
  }

  Future<void> _showNameInputDialog() async {
    final TextEditingController nameController = TextEditingController();
    final XFile imageFile = await _cameraController!.takePicture();

    if (!mounted) return;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Text(
          'Face Successfully Captured!',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Image.file(
                  File(imageFile.path),
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(height: 24),
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: 'Full Name',
                  labelStyle: TextStyle(color: Colors.grey.shade600),
                  prefixIcon: Icon(Icons.person_outline, color: primaryColor),
                  filled: true,
                  fillColor: Colors.grey.shade50,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: Colors.grey.shade200),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: primaryColor, width: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _resetCamera();
            },
            child: Text(
              'Cancel',
              style: TextStyle(
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            onPressed: () {
              if (nameController.text.trim().isNotEmpty) {
                Navigator.pop(context);
                _submitRegistration(nameController.text.trim(), imageFile);
              }
            },
            child: const Text(
              'Register',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submitRegistration(String name, XFile imageFile) async {
    // Tampilkan Indikator Loading
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      var request = http.MultipartRequest('POST', Uri.parse(serverUrl));
      request.fields['name'] = name;
      request.files.add(
        await http.MultipartFile.fromPath('image', imageFile.path),
      );

      var response = await request.send();
      var responseData = await http.Response.fromStream(response);
      var result = jsonDecode(responseData.body);

      if (!mounted) return;
      Navigator.pop(context); // Tutup indikator loading

      if (response.statusCode == 201) {
        // Tampilkan Pop-up Sukses
        _showSuccessDialog(result['message'] ?? 'Registration successful!');
      } else {
        // Tampilkan Pop-up Error
        _showErrorDialog(result['error'] ?? 'Failed to register!');
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Tutup indikator loading
        _showErrorDialog('Network error occurred: $e');
      }
    }
  }

  // FUNGSI POP-UP SUKSES
  void _showSuccessDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.check_circle_outline_rounded,
                color: Colors.green.shade600,
                size: 28,
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'Success',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
            ),
          ],
        ),
        content: Text(
          message,
          style: TextStyle(
            color: Colors.grey.shade700,
            height: 1.5,
            fontSize: 15,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                Navigator.pop(context); // Tutup dialog sukses
                Navigator.pop(context); // Kembali ke Home Screen
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text(
                'Done',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // FUNGSI POP-UP ERROR
  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline_rounded,
                color: Colors.red.shade600,
                size: 28,
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'Error',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
            ),
          ],
        ),
        content: Text(
          message,
          style: TextStyle(
            color: Colors.grey.shade700,
            height: 1.5,
            fontSize: 15,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                Navigator.pop(context); // Tutup dialog error
                _resetCamera(); // Reset kamera untuk mengulang
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text(
                'Try Again',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _resetCamera() {
    setState(() {
      _isCapturing = false;
      _statusText = "Turn your face into the circle";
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
          'Face Enrollment',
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
        overlayOpacity: 0.6,
        strokeOpacity: 0.5,
        children: [
          Positioned(
            bottom: 80,
            left: 30,
            right: 30,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _statusText,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: primaryColor,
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
