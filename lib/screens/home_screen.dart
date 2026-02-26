// lib/screens/home_screen.dart
import 'package:fe_3_gemini/screens/face_list_screen.dart';
import 'package:fe_3_gemini/screens/log_screen.dart';
import 'package:flutter/material.dart';
import 'attendance_screen.dart';
import 'registration_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Absensi Barongsai',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.red.shade800,
        centerTitle: true,
        elevation: 4,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Pilih Menu Utama',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 30),

            // Tombol 1: Registrasi
            _buildMenuButton(
              context,
              title: 'Registrasi Wajah',
              icon: Icons.person_add_alt_1_rounded,
              color: Colors.blue.shade700,
              onTap: () {
                // UBAH BAGIAN INI
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const RegistrationScreen(),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),

            // Tombol 2: Pengenalan Wajah (Absensi)
            _buildMenuButton(
              context,
              title: 'Absensi (Pengenalan Wajah)',
              icon: Icons.face_retouching_natural_rounded,
              color: Colors.green.shade700,
              onTap: () {
                // UBAH BAGIAN INI UNTUK MEMANGGIL LAYAR ABSENSI
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const AttendanceScreen()),
                );
              },
            ),
            const SizedBox(height: 16),

            // Tombol 3: Log Absensi
            _buildMenuButton(
              context,
              title: 'Log Kehadiran',
              icon: Icons.history_rounded,
              color: Colors.orange.shade700,
              onTap: () {
                // UBAH BAGIAN INI
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const LogScreen()),
                );
              },
            ),
            const SizedBox(height: 16),

            // Tombol 4: Daftar Wajah
            _buildMenuButton(
              context,
              title: 'Daftar Anggota',
              icon: Icons.groups_rounded,
              color: Colors.purple.shade700,
              onTap: () {
                // UBAH BAGIAN INI
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => const FaceListScreen()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // Fungsi bantuan (Widget) untuk mencetak desain tombol agar kode lebih rapi
  Widget _buildMenuButton(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ElevatedButton.icon(
      icon: Icon(icon, size: 28, color: Colors.white),
      label: Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        padding: const EdgeInsets.symmetric(vertical: 18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            15,
          ), // Membuat sudut tombol membulat
        ),
        elevation: 3,
      ),
      onPressed: onTap,
    );
  }
}
