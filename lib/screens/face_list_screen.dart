// lib/screens/face_list_screen.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class FaceListScreen extends StatefulWidget {
  const FaceListScreen({super.key});

  @override
  State<FaceListScreen> createState() => _FaceListScreenState();
}

class _FaceListScreenState extends State<FaceListScreen> {
  List<dynamic> _faces = [];
  bool _isLoading = true;

  // GANTI DENGAN IPV4 LAPTOPMU!
  final String serverBaseUrl = 'http://192.168.1.176:3000';
  late String apiUrl;

  @override
  void initState() {
    super.initState();
    apiUrl = '$serverBaseUrl/api/faces';
    _fetchFaces();
  }

  Future<void> _fetchFaces() async {
    try {
      final response = await http.get(Uri.parse(apiUrl));
      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        setState(() {
          _faces = result['data'];
          _isLoading = false;
        });
      } else {
        throw Exception('Gagal mengambil daftar wajah');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
        setState(() => _isLoading = false);
      }
    }
  }

  // Fungsi untuk merapikan path gambar dari database (misal: "src/uploads/image.jpg" menjadi URL utuh)
  String _getImageUrl(String rawPath) {
    // Menghapus tulisan 'src/' atau 'src\' yang menempel dari database
    String cleanPath = rawPath.replaceAll(RegExp(r'^src[/\\]'), '');
    // Memperbaiki backslash Windows (\) menjadi slash URL biasa (/)
    cleanPath = cleanPath.replaceAll('\\', '/');
    return '$serverBaseUrl/$cleanPath';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daftar Anggota', style: TextStyle(color: Colors.white)),
        backgroundColor: Colors.purple.shade700,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _faces.isEmpty
              ? const Center(child: Text('Belum ada anggota yang terdaftar.'))
              : GridView.builder(
                  padding: const EdgeInsets.all(10),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2, // 2 Kolom menyamping
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.8,
                  ),
                  itemCount: _faces.length,
                  itemBuilder: (context, index) {
                    final face = _faces[index];
                    return Card(
                      elevation: 3,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Image.network(
                              _getImageUrl(face['imagePath']),
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => 
                                  const Icon(Icons.broken_image, size: 50, color: Colors.grey),
                            ),
                          ),
                          Container(
                            color: Colors.black87,
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              face['name'],
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            ),
                          )
                        ],
                      ),
                    );
                  },
                ),
    );
  }
}