// lib/main.dart
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'screens/login_screen.dart';

// Variabel global untuk menyimpan daftar kamera yang ada di HP
List<CameraDescription> cameras = [];

Future<void> main() async {
  // Wajib ditambahkan agar Flutter siap sebelum mengakses hardware
  WidgetsFlutterBinding.ensureInitialized(); 
  try {
    cameras = await availableCameras();
  } catch (e) {
    debugPrint('Error deteksi kamera: $e');
  }
  
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Absensi Barongsai',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.red),
        useMaterial3: true,
      ),
      home: const LoginScreen(), // UBAH BAGIAN INI MENJADI LOGIN SCREEN
    );
  }
}