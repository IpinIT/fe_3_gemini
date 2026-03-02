// lib/screens/home_screen.dart
import 'package:flutter/material.dart';
import 'registration_screen.dart';
import 'attendance_screen.dart';
import 'log_screen.dart';
import 'face_list_screen.dart';
import 'login_screen.dart'; // Untuk fitur Logout

class HomeScreen extends StatelessWidget {
  final String role; // Menerima data role dari layar Login

  const HomeScreen({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    // Menentukan teks sapaan berdasarkan role
    String greeting = role == 'admin' ? 'Dashboard Admin' : 'Dashboard Anggota';

    return Scaffold(
      appBar: AppBar(
        title: Text(greeting, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.red.shade800,
        centerTitle: true,
        elevation: 4,
        actions: [
          // Tombol Logout di pojok kanan atas
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.white),
            onPressed: () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => const LoginScreen()),
              );
            },
          )
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Selamat datang!\nSilakan pilih menu di bawah.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 30),
            
            // TOMBOL KHUSUS ADMIN
            if (role == 'admin') ...[
              _buildMenuButton(
                context,
                title: 'Registrasi Wajah',
                icon: Icons.person_add_alt_1_rounded,
                color: Colors.blue.shade700,
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (context) => const RegistrationScreen()));
                },
              ),
              const SizedBox(height: 16),
            ],

            // TOMBOL UNTUK SEMUA ORANG (Admin & User)
            _buildMenuButton(
              context,
              title: 'Absensi (Scan Wajah)',
              icon: Icons.face_retouching_natural_rounded,
              color: Colors.green.shade700,
              onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (context) => const AttendanceScreen()));
              },
            ),
            const SizedBox(height: 16),

            // TOMBOL KHUSUS ADMIN
            if (role == 'admin') ...[
              _buildMenuButton(
                context,
                title: 'Log Kehadiran',
                icon: Icons.history_rounded,
                color: Colors.orange.shade700,
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (context) => const LogScreen()));
                },
              ),
              const SizedBox(height: 16),

              _buildMenuButton(
                context,
                title: 'Daftar Anggota',
                icon: Icons.groups_rounded,
                color: Colors.purple.shade700,
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (context) => const FaceListScreen()));
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  // Fungsi bantuan pembuat tombol
  Widget _buildMenuButton(BuildContext context, {
    required String title, 
    required IconData icon, 
    required Color color, 
    required VoidCallback onTap
  }) {
    return ElevatedButton.icon(
      icon: Icon(icon, size: 28, color: Colors.white),
      label: Text(
        title, 
        style: const TextStyle(fontSize: 18, color: Colors.white, fontWeight: FontWeight.w600),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        padding: const EdgeInsets.symmetric(vertical: 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(15),
        ),
        elevation: 3,
      ),
      onPressed: onTap,
    );
  }
}