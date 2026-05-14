// lib/main.dart
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'screens/splash_screen.dart'; // Import Splash Screen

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
    // Definisi warna utama
    const Color primaryColor = Color(0xFF526CFF);

    return MaterialApp(
      title: 'PresenSee',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor:
            Colors.white, // Latar belakang aplikasi menjadi putih
        colorScheme: ColorScheme.fromSeed(seedColor: primaryColor),
        useMaterial3: true,
        fontFamily:
            'Roboto', // Bisa disesuaikan jika Anda memakai custom font seperti Poppins
      ),
      home: const SplashScreen(), // UBAH BAGIAN INI MENJADI SPLASH SCREEN
    );
  }
}
