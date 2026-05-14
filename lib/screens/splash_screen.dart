// lib/screens/splash_screen.dart
import 'package:flutter/material.dart';
import 'dart:async';
import 'login_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    // Durasi splash screen 3 detik sebelum pindah ke Login
    Timer(const Duration(seconds: 3), () {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const LoginScreen()),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Warna biru utama aplikasi yang menyatu dengan logo transparan
    const Color brandColor = Color(0xFF526CFF); 

    return Scaffold(
      backgroundColor: brandColor,
      body: Center(
        child: Hero(
          tag: 'logo', // Animasi transisi halus jika diperlukan
          child: Image.asset(
            'assets/logo.png',
            // Ukuran diatur agar cukup besar sehingga teks di dalam logo terbaca jelas
            width: MediaQuery.of(context).size.width * 0.75, 
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }
}