// lib/screens/registration_screen.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math'; // WAJIB untuk perhitungan EAR
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:http/http.dart' as http;
import '../main.dart'; 

class RegistrationScreen extends StatefulWidget {
  const RegistrationScreen({super.key});

  @override
  State<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends State<RegistrationScreen> {
  CameraController? _cameraController;
  
  // UPGRADE: Nyalakan Contours untuk mendeteksi kedipan (EAR) saat pendaftaran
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
  String _statusText = "Arahkan wajah ke dalam lingkaran";
  Color _statusColor = Colors.white;
  
  // Variabel Liveness (EAR)
  bool _isBlinking = false;
  int _consecutiveBlinkFrames = 0; 
  final int _blinkThresholdFrames = 2; 

  // GANTI JIKA IP LAPTOP BERUBAH
  final String serverUrl = 'http://192.168.1.128:3000/api/register';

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
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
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
      
      await _checkFaceAndLiveness(inputImage, imageSize);
    } catch (e) {
      debugPrint("Error processing image: $e");
    } finally {
      _isProcessing = false;
    }
  }

  // ==========================================================
  // RUMUS MATEMATIKA EAR
  // ==========================================================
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

  // ==========================================================
  // LOGIKA AUTO-CAPTURE + LIVENESS (MATA KEDIP)
  // ==========================================================
  Future<void> _checkFaceAndLiveness(InputImage inputImage, Size imageSize) async {
    final faces = await _faceDetector.processImage(inputImage);

    if (faces.isEmpty) {
      _updateStatus("Arahkan wajah ke dalam lingkaran", Colors.white);
      return;
    }

    if (faces.length > 1) {
      _updateStatus("Pastikan hanya ada 1 wajah di kamera!", Colors.redAccent);
      return;
    }

    final face = faces.first;
    final Rect boundingBox = face.boundingBox;

    final double centerX = imageSize.height / 2; 
    final double centerY = imageSize.width / 2;  

    final double faceCenterX = boundingBox.center.dx;
    final double faceCenterY = boundingBox.center.dy;

    final double toleranceX = imageSize.height * 0.20;
    final double toleranceY = imageSize.width * 0.20;

    bool isCentered = (faceCenterX - centerX).abs() < toleranceX && 
                      (faceCenterY - centerY).abs() < toleranceY;
    bool isLargeEnough = boundingBox.height > (imageSize.width * 0.35);

    if (!isCentered) {
      _updateStatus("Posisikan wajah tepat di tengah", Colors.orangeAccent);
      _resetBlinkState(); // Batal kedip jika wajah keluar area
    } else if (!isLargeEnough) {
      _updateStatus("Mendekat sedikit ke kamera", Colors.orangeAccent);
      _resetBlinkState();
    } else {
      // WAJAH PAS DI TENGAH & BESARNYA PAS! Sekarang cek Liveness (Kedipan)
      
      final leftEyeContour = face.contours[FaceContourType.leftEye];
      final rightEyeContour = face.contours[FaceContourType.rightEye];

      final leftEAR = _calculateEAR(leftEyeContour);
      final rightEAR = _calculateEAR(rightEyeContour);
      double earValue = (leftEAR + rightEAR) / 2.0;

      final double EAR_CLOSING_THRESHOLD = 0.15; 
      final double EAR_OPENING_THRESHOLD = 0.20; 

      if (earValue > 0.0 && earValue < EAR_CLOSING_THRESHOLD) {
        _consecutiveBlinkFrames++;
        if (_consecutiveBlinkFrames >= _blinkThresholdFrames) {
          _isBlinking = true;
          _updateStatus("Memotret...", Colors.greenAccent);
        }
      } 
      else if (earValue > EAR_OPENING_THRESHOLD && _isBlinking) {
        // KEDIPAN VALID! Langsung Kunci dan Potret
        _isBlinking = false;
        _consecutiveBlinkFrames = 0;
        _isCapturing = true; 
        
        await _cameraController!.stopImageStream();
        await _showNameInputDialog();
      } 
      else {
        if (earValue > EAR_OPENING_THRESHOLD) {
           _consecutiveBlinkFrames = 0;
        }
        if (!_isBlinking) {
           _updateStatus("Posisi Pas! Sekarang BERKEDIP", Colors.greenAccent);
        }
      }
    }
  }

  void _updateStatus(String text, Color color) {
    if (mounted && (_statusText != text || _statusColor != color)) {
      setState(() {
        _statusText = text;
        _statusColor = color;
      });
    }
  }

  void _resetBlinkState() {
    _isBlinking = false;
    _consecutiveBlinkFrames = 0;
  }

  // ==========================================================
  // POP-UP INPUT NAMA & KIRIM KE NODE.JS
  // ==========================================================
  Future<void> _showNameInputDialog() async {
    final TextEditingController nameController = TextEditingController();
    
    final XFile imageFile = await _cameraController!.takePicture();

    if (!mounted) return;

    await showDialog(
      context: context,
      barrierDismissible: false, 
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Wajah Berhasil Ditangkap!', style: TextStyle(color: Colors.green,fontSize: 15, fontWeight: FontWeight.bold)),
        // PENGGUNAAN SingleChildScrollView AGAR TIDAK OVERFLOW (ERROR KUNING)
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(File(imageFile.path), height: 150, fit: BoxFit.cover),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Masukkan Nama Anggota',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.person),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _resetCamera(); 
            },
            child: const Text('Batal Ulangi', style: TextStyle(color: Colors.red)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade700),
            onPressed: () {
              if (nameController.text.trim().isEmpty) {
                 ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nama tidak boleh kosong!')));
                 return;
              }
              Navigator.pop(context);
              _submitRegistration(nameController.text.trim(), imageFile);
            },
            child: const Text('Daftarkan', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _submitRegistration(String name, XFile imageFile) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      var request = http.MultipartRequest('POST', Uri.parse(serverUrl));
      request.fields['name'] = name;
      request.files.add(await http.MultipartFile.fromPath('image', imageFile.path));

      var response = await request.send();
      var responseData = await http.Response.fromStream(response);
      var result = jsonDecode(responseData.body);

      if (!mounted) return;
      Navigator.pop(context); 

      if (response.statusCode == 201) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result['message']), backgroundColor: Colors.green, duration: const Duration(seconds: 3)),
        );
        Navigator.pop(context); 
      } else {
        _showErrorDialog(result['error'] ?? 'Gagal mendaftar!');
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); 
        _showErrorDialog('Terjadi kesalahan jaringan: $e');
      }
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Registrasi Gagal', style: TextStyle(color: Colors.red)),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _resetCamera(); 
            },
            child: const Text('Coba Lagi'),
          )
        ],
      ),
    );
  }

  void _resetCamera() {
    setState(() {
      _isCapturing = false;
      _statusText = "Arahkan wajah ke dalam lingkaran";
      _statusColor = Colors.white;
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
        title: const Text('Pendaftaran Wajah Baru', style: TextStyle(color: Colors.white, fontSize: 18)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      extendBodyBehindAppBar: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          CameraPreview(_cameraController!),
          
          CustomPaint(
            painter: HoleOverlayPainter(),
          ),

          Positioned(
            bottom: 80,
            left: 20,
            right: 20,
            child: Text(
              _statusText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _statusColor, 
                fontSize: 22, 
                fontWeight: FontWeight.bold,
                shadows: const [Shadow(color: Colors.black, blurRadius: 5)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ==========================================================
// KANVAS OVERLAY: Melubangi layar dengan bentuk OVAL
// ==========================================================
class HoleOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final backgroundPaint = Paint()..color = Colors.black87;
    
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2.2), 
      width: size.width * 0.7,  
      height: size.height * 0.45, 
    );

    canvas.saveLayer(Offset.zero & size, Paint());
    canvas.drawRect(Offset.zero & size, backgroundPaint);
    
    final holePaint = Paint()..blendMode = BlendMode.clear;
    canvas.drawOval(rect, holePaint);
    
    final borderPaint = Paint()
      ..color = Colors.white54
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawOval(rect, borderPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}