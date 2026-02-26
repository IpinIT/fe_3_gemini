// lib/screens/attendance_screen.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:http/http.dart' as http;
import '../main.dart'; // Mengambil variabel 'cameras'

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  CameraController? _cameraController;
  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true, // Wajib TRUE untuk mendapatkan probabilitas mata terbuka (EAR)
      enableLandmarks: true,
      enableTracking: true,
      performanceMode: FaceDetectorMode.fast,
    ),
  );

  bool _isProcessing = false;
  bool _isBlinking = false;
  String _statusText = "Tatap layar dan berkedip untuk absen";
  
  // GANTI DENGAN IPV4 LAPTOPMU!
  final String serverUrl = 'http://192.168.1.176:3000/api/recognize';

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
      ResolutionPreset.low, // Resolusi low sangat disarankan untuk analisis frame real-time agar HP tidak panas
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );

    await _cameraController!.initialize();
    if (!mounted) return;
    
    // Mulai membaca frame kamera secara terus-menerus
    _cameraController!.startImageStream((CameraImage image) {
      if (!_isProcessing) {
        _processCameraImage(image);
      }
    });
    
    setState(() {});
  }

  // Fungsi untuk mengubah frame kamera menjadi format yang bisa dibaca ML Kit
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
      
      // Kirim gambar ke detektor wajah
      await _detectFaces(inputImage);
    } catch (e) {
      debugPrint("Error processing image: $e");
    } finally {
      _isProcessing = false;
    }
  }

  // Logika Utama Liveness Detection (EAR)
  Future<void> _detectFaces(InputImage inputImage) async {
    final faces = await _faceDetector.processImage(inputImage);

    if (faces.isEmpty) {
      if (mounted) setState(() => _statusText = "Wajah tidak terdeteksi");
      return;
    }

    // Ambil wajah pertama yang terdeteksi
    final face = faces.first;

    // Mendapatkan probabilitas mata terbuka (mengadopsi konsep EAR)
    final leftEyeOpenProb = face.leftEyeOpenProbability;
    final rightEyeOpenProb = face.rightEyeOpenProbability;

    if (leftEyeOpenProb != null && rightEyeOpenProb != null) {
      // Nilai EAR rata-rata dari kedua mata
      double earValue = (leftEyeOpenProb + rightEyeOpenProb) / 2.0;

      // Logika Deteksi Kedipan:
      // 1. Jika mata tertutup (EAR < 0.2), tandai sedang berkedip
      if (earValue < 0.2) {
        _isBlinking = true;
        if (mounted) setState(() => _statusText = "Kedipan terdeteksi! Memproses...");
      } 
      // 2. Jika mata kembali terbuka (> 0.7) SETELAH tertutup, maka kedipan VALID!
      else if (earValue > 0.7 && _isBlinking) {
        _isBlinking = false;
        
        // Hentikan stream kamera agar tidak ngelag saat memotret
        await _cameraController!.stopImageStream();
        
        // Ambil foto dan kirim ke server
        await _captureAndRecognize(earValue);
      } else {
         if (mounted && !_isBlinking) setState(() => _statusText = "Tatap layar dan berkedip untuk absen");
      }
    }
  }

  // Fungsi menembak API Recognize
  Future<void> _captureAndRecognize(double earValue) async {
    try {
      final XFile imageFile = await _cameraController!.takePicture();

      var request = http.MultipartRequest('POST', Uri.parse(serverUrl));
      // Mengirimkan nilai EAR sesuai skripsi
      request.fields['earValue'] = earValue.toStringAsFixed(2); 
      request.files.add(await http.MultipartFile.fromPath('image', imageFile.path));

      var response = await request.send();
      var responseData = await http.Response.fromStream(response);
      var result = jsonDecode(responseData.body);

      if (!mounted) return;

      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result['message']), backgroundColor: Colors.green, duration: const Duration(seconds: 4)),
        );
        Navigator.pop(context); // Kembali ke menu utama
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
              Navigator.pop(context); // Tutup dialog
              Navigator.pop(context); // Kembali ke menu utama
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
        title: const Text('Liveness Detection', style: TextStyle(color: Colors.white)),
        backgroundColor: Colors.red.shade800,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Preview Kamera Full Screen
          CameraPreview(_cameraController!),
          
          // Overlay UI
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