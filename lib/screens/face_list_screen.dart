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

  // HP real, IP Address Laptopmu
  // final String serverBaseUrl = 'http://10.72.62.78:3000';
  // Menggunakan IP khusus Emulator Android
  final String serverBaseUrl = 'http://10.0.2.2:3000';
  late String apiUrl;

  @override
  void initState() {
    super.initState();
    apiUrl = '$serverBaseUrl/api/faces';
    _fetchFaces();
  }

  // MENGAMBIL DATA (READ)
  Future<void> _fetchFaces() async {
    setState(() => _isLoading = true);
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

  // --- FITUR BARU 1: EDIT NAMA (UPDATE) ---
  Future<void> _editFace(int id, String currentName) async {
    TextEditingController nameController = TextEditingController(text: currentName);

    // Tampilkan Pop-up Input
    bool? save = await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit Nama Anggota'),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            labelText: 'Nama Lengkap Baru',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blue),
            child: const Text('Simpan', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    // Jika admin menekan simpan dan teks tidak kosong
    if (save == true && nameController.text.trim().isNotEmpty) {
      try {
        final response = await http.put(
          Uri.parse('$apiUrl/$id'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'name': nameController.text.trim()}),
        );

        if (response.statusCode == 200) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Nama berhasil diperbarui!'), backgroundColor: Colors.green),
          );
          _fetchFaces(); // Refresh tampilan seketika
        } else {
          throw Exception('Gagal memperbarui data');
        }
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // --- FITUR BARU 2: HAPUS DATA (DELETE) ---
  Future<void> _deleteFace(int id, String name) async {
    // Tampilkan Pop-up Konfirmasi Bahaya
    bool? confirm = await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Anggota?', style: TextStyle(color: Colors.red)),
        content: Text('Apakah Anda yakin ingin menghapus data, riwayat absen, dan foto "$name" secara permanen?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Ya, Hapus', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        final response = await http.delete(Uri.parse('$apiUrl/$id'));
        if (response.statusCode == 200) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Data dan foto berhasil dihapus!'), backgroundColor: Colors.green),
          );
          _fetchFaces(); // Refresh tampilan seketika
        } else {
          throw Exception('Gagal menghapus data');
        }
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  String _getImageUrl(String rawPath) {
    String cleanPath = rawPath.replaceAll(RegExp(r'^src[/\\]'), '');
    cleanPath = cleanPath.replaceAll('\\', '/');
    return '$serverBaseUrl/$cleanPath';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kelola Anggota', style: TextStyle(color: Colors.white)),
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
                    crossAxisCount: 2, 
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.75, // Disesuaikan agar nama dan menu muat
                  ),
                  itemCount: _faces.length,
                  itemBuilder: (context, index) {
                    final face = _faces[index];
                    return Card(
                      elevation: 4,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Foto Anggota
                          Expanded(
                            child: Image.network(
                              _getImageUrl(face['imagePath']),
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => 
                                  const Icon(Icons.broken_image, size: 50, color: Colors.grey),
                            ),
                          ),
                          // Panel Nama dan Menu Titik Tiga
                          Container(
                            color: Colors.black87,
                            padding: const EdgeInsets.only(left: 10, top: 2, bottom: 2, right: 0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    face['name'],
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                    overflow: TextOverflow.ellipsis, // Menyingkat nama panjang dengan ...
                                  ),
                                ),
                                // Menu Popup untuk Edit dan Delete
                                PopupMenuButton<String>(
                                  icon: const Icon(Icons.more_vert, color: Colors.white),
                                  onSelected: (value) {
                                    if (value == 'edit') {
                                      _editFace(face['id'], face['name']);
                                    } else if (value == 'delete') {
                                      _deleteFace(face['id'], face['name']);
                                    }
                                  },
                                  itemBuilder: (context) => [
                                    const PopupMenuItem(
                                      value: 'edit',
                                      child: Row(children: [Icon(Icons.edit, color: Colors.blue, size: 20), SizedBox(width: 10), Text('Edit Nama')]),
                                    ),
                                    const PopupMenuItem(
                                      value: 'delete',
                                      child: Row(children: [Icon(Icons.delete, color: Colors.red, size: 20), SizedBox(width: 10), Text('Hapus', style: TextStyle(color: Colors.red))]),
                                    ),
                                  ],
                                ),
                              ],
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