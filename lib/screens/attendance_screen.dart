// lib/screens/attendance_screen.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math'; 
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:http/http.dart' as http;
import '../main.dart'; 

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  CameraController? _cameraController;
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
  bool _isBlinking = false;
  String _statusText = "Tatap layar dan berkedip untuk absen";
  
  int _consecutiveBlinkFrames = 0; 
  final int _blinkThresholdFrames = 2; 

  // --- VARIABEL BARU UNTUK VISUALISASI ---
  Face? _detectedFace;
  double _currentEar = 0.0;
  Size? _imageSize;
  
  // GANTI DENGAN IP LAPTOP-MU (Jika berubah)
  final String serverUrl = 'http://192.168.1.128:3000/api/recognize';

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
      ResolutionPreset.low,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );

    await _cameraController!.initialize();
    if (!mounted) return;
    
    _cameraController!.startImageStream((CameraImage image) {
      if (!_isProcessing) {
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

      final Size imageSize = Size(image.width.toDouble(), image.height.toDouble());
      final imageRotation = InputImageRotationValue.fromRawValue(
          _cameraController!.description.sensorOrientation) ?? InputImageRotation.rotation270deg;
      final inputImageFormat = InputImageFormatValue.fromRawValue(image.format.raw) ?? InputImageFormat.nv21;

      final inputImageData = InputImageMetadata(
        size: imageSize,
        rotation: imageRotation,
        format: inputImageFormat,
        bytesPerRow: image.planes[0].bytesPerRow,
      );

      final inputImage = InputImage.fromBytes(bytes: bytes, metadata: inputImageData);
      
      // Kirim juga ukuran gambarnya agar Painter tahu cara menyesuaikan skalanya
      await _detectFaces(inputImage, imageSize);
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

    if (horizontal == 0) return 0.0; 
    return (vertical1 + vertical2) / (2.0 * horizontal);
  }

  // --- LOGIKA LIVENESS YANG DIPERBARUI UNTUK UI ---
  Future<void> _detectFaces(InputImage inputImage, Size imageSize) async {
    final faces = await _faceDetector.processImage(inputImage);

    if (faces.isEmpty) {
      if (mounted) setState(() {
        _statusText = "Wajah tidak terdeteksi";
        _detectedFace = null; // Sembunyikan kotak jika tidak ada wajah
      });
      return;
    }

    final face = faces.first;
    final leftEyeContour = face.contours[FaceContourType.leftEye];
    final rightEyeContour = face.contours[FaceContourType.rightEye];

    final leftEAR = _calculateEAR(leftEyeContour);
    final rightEAR = _calculateEAR(rightEyeContour);
    double earValue = (leftEAR + rightEAR) / 2.0;

    // --- UPDATE UI STATE ---
    if (mounted) setState(() {
      _detectedFace = face;
      _currentEar = earValue;
      _imageSize = imageSize;
    });

    final double EAR_CLOSING_THRESHOLD = 0.15; 
    final double EAR_OPENING_THRESHOLD = 0.20; 

    if (earValue > 0.0 && earValue < EAR_CLOSING_THRESHOLD) {
      _consecutiveBlinkFrames++;
      if (_consecutiveBlinkFrames >= _blinkThresholdFrames) {
        _isBlinking = true;
        if (mounted) setState(() => _statusText = "Kedipan terdeteksi! Memproses...");
      }
    } 
    else if (earValue > EAR_OPENING_THRESHOLD && _isBlinking) {
      _isBlinking = false;
      _consecutiveBlinkFrames = 0;
      
      await _cameraController!.stopImageStream();
      if (mounted) setState(() => _detectedFace = null); // Sembunyikan kotak saat memotret
      await _captureAndRecognize(earValue);
    } 
    else {
      if (earValue > EAR_OPENING_THRESHOLD) {
         _consecutiveBlinkFrames = 0; 
      }
      if (mounted && !_isBlinking) setState(() => _statusText = "Tatap layar dan berkedip untuk absen");
    }
  }

  Future<void> _captureAndRecognize(double earValue) async {
    try {
      final XFile imageFile = await _cameraController!.takePicture();

      var request = http.MultipartRequest('POST', Uri.parse(serverUrl));
      request.fields['earValue'] = earValue.toStringAsFixed(3); 
      request.files.add(await http.MultipartFile.fromPath('image', imageFile.path));

      var response = await request.send();
      var responseData = await http.Response.fromStream(response);
      var result = jsonDecode(responseData.body);

      if (!mounted) return;

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result['message']), backgroundColor: Colors.green, duration: const Duration(seconds: 4)),
        );
        Navigator.pop(context); 
      } else {
        _showErrorDialog(result['message'] ?? 'Wajah tidak dikenali!');
      }
    } catch (e) {
      _showErrorDialog('Terjadi kesalahan jaringan: $e');
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Absensi Gagal', style: TextStyle(color: Colors.red)),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.pop(context);
            },
            child: const Text('OK'),
          )
        ],
      ),
    );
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
      appBar: AppBar(
        title: const Text('Scan Kehadiran', style: TextStyle(color: Colors.white)),
        backgroundColor: Colors.red.shade800,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          CameraPreview(_cameraController!),
          
          // --- KOTAK WAJAH DAN ANGKA EAR (CUSTOM PAINTER) ---
          if (_detectedFace != null && _imageSize != null)
            CustomPaint(
              painter: FaceBoundingBoxPainter(
                face: _detectedFace!,
                imageSize: _imageSize!,
                earValue: _currentEar,
              ),
            ),
            
          Positioned(
            bottom: 50,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.7),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Text(
                _statusText,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          )
        ],
      ),
    );
  }
}

// ==========================================================
// CLASS KANVAS UNTUK MENGGAMBAR KOTAK & TEKS
// ==========================================================
class FaceBoundingBoxPainter extends CustomPainter {
  final Face face;
  final Size imageSize;
  final double earValue;

  FaceBoundingBoxPainter({
    required this.face, 
    required this.imageSize, 
    required this.earValue
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Styling untuk garis kotak wajah
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = Colors.greenAccent;

    // Kalkulasi Skala Resolusi Kamera vs Layar HP
    // Pada Android mode Portrait, sensor kamera sebenarnya miring (width dan height tertukar)
    final double scaleX = size.width / imageSize.height;
    final double scaleY = size.height / imageSize.width;

    // Kamera Depan HP menghasilkan efek "Cermin" (Mirrored).
    // Kita harus membalik koordinat X (Kiri-Kanan) agar kotak mengikuti wajah dengan benar.
    final double left = size.width - (face.boundingBox.right * scaleX);
    final double right = size.width - (face.boundingBox.left * scaleX);
    final double top = face.boundingBox.top * scaleY;
    final double bottom = face.boundingBox.bottom * scaleY;

    // Gambar Kotak Hijau
    final Rect rect = Rect.fromLTRB(left, top, right, bottom);
    canvas.drawRect(rect, paint);

    // Styling Teks EAR (Pakai Shadow hitam agar tulisan hijau tetap terbaca walau background terang)
    final textStyle = const TextStyle(
      color: Colors.greenAccent,
      fontSize: 22,
      fontWeight: FontWeight.bold,
      shadows: [Shadow(color: Colors.black, blurRadius: 4)], 
    );
    
    final textSpan = TextSpan(
      text: 'Status: Liveness Check\nEAR: ${earValue.toStringAsFixed(3)}',
      style: textStyle,
    );
    
    final textPainter = TextPainter(
      text: textSpan,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.left,
    );
    
    textPainter.layout();
    
    // Posisikan tulisan tepat menempel di atas kotak wajah
    textPainter.paint(canvas, Offset(left, top - textPainter.height - 8));
  }

  @override
  bool shouldRepaint(FaceBoundingBoxPainter oldDelegate) {
    // Hanya menggambar ulang jika wajah bergerak atau nilai EAR berubah
    return oldDelegate.face != face || oldDelegate.earValue != earValue;
  }
}