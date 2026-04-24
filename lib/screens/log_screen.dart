// lib/screens/log_screen.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  List<dynamic> _logs = [];
  Map<String, dynamic> _summary = {
    'totalRegistered': 0,
    'totalPresent': 0,
    'totalAbsent': 0,
    'totalLate': 0,
    'details': {'registered': [], 'present': [], 'late': [], 'absent': []},
  };
  bool _isLoading = true;

  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();

  // final String serverBaseUrl = 'http://10.72.62.78:3000'; // PASTIKAN IP BENAR
  // Menggunakan IP khusus Emulator Android
  final String serverBaseUrl = 'http://10.0.2.2:3000';

  @override
  void initState() {
    super.initState();
    _fetchLogs();
  }

  String _formatDateForApi(DateTime date) =>
      "${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";
  String _formatDisplayDate(DateTime date) =>
      "${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}";
  String _formatTime(String timestamp) {
    DateTime dt = DateTime.parse(timestamp).toLocal();
    return "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
  }

  Future<void> _fetchLogs() async {
    setState(() => _isLoading = true);
    try {
      String url =
          '$serverBaseUrl/api/logs?startDate=${_formatDateForApi(_startDate)}&endDate=${_formatDateForApi(_endDate)}';
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        setState(() {
          _summary = result['summary'];
          _logs = result['data'];
          _isLoading = false;
        });
      } else {
        throw Exception('Gagal mengambil data');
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

  Future<void> _deleteLog(int id) async {
    try {
      final response = await http.delete(
        Uri.parse('$serverBaseUrl/api/logs/$id'),
      );
      if (response.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Log dihapus!'),
            backgroundColor: Colors.green,
          ),
        );
        _fetchLogs();
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  // --- KODE EXPORT CSV TETAP SAMA ---
  Future<void> _exportToCSV() async {
    if (_logs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak ada data!'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );
    try {
      List<List<dynamic>> rows = [
        [
          "ID Log",
          "Nama Anggota",
          "Tanggal Absen",
          "Jam",
          "Status",
          "Similarity",
          "EAR",
        ],
      ];
      for (var log in _logs) {
        DateTime dt = DateTime.parse(log['timestamp']).toLocal();
        bool isLate = dt.hour >= 8;
        rows.add([
          log['id'],
          log['name'],
          _formatDisplayDate(dt),
          _formatTime(log['timestamp']),
          isLate ? "Terlambat" : "Tepat Waktu",
          double.parse(log['similarityScore'].toString()).toStringAsFixed(3),
          double.parse(log['earValue'].toString()).toStringAsFixed(3),
        ]);
      }
      String csvData = const ListToCsvConverter().convert(rows);
      final directory = await getTemporaryDirectory();
      String filePath =
          '${directory.path}/Absensi_Barongsai_${DateTime.now().millisecondsSinceEpoch}.csv';
      File file = File(filePath);
      await file.writeAsString(csvData);
      if (!mounted) return;
      Navigator.pop(context);
      await Share.shareXFiles([
        XFile(filePath),
      ], text: 'Laporan Absensi ${_formatDisplayDate(_startDate)}');
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal mengekspor: $e')));
      }
    }
  }

  Future<void> _selectDateRange() async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
    );
    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
      });
      _fetchLogs();
    }
  }

  // ==========================================================
  // FITUR BARU: TAMPILKAN DAFTAR NAMA SAAT KARTU DIKLIK
  // ==========================================================
  void _showDetailBottomSheet(
    String title,
    List<dynamic> dataList,
    Color color,
    IconData icon,
    String detailKey,
  ) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible:
          true, // MEMASTIKAN BISA DITUTUP JIKA DIKLIK DI LUAR KOTAK PUTIH
      enableDrag: true, // MEMASTIKAN BISA DITUTUP DENGAN DITARIK KE BAWAH
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          builder: (_, controller) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                children: [
                  // HEADER POP-UP
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.1),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(20),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(icon, color: color, size: 30),
                        const SizedBox(width: 15),
                        Text(
                          "Daftar $title",
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Text(
                            "${dataList.length} Orang",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // ISI DAFTAR NAMA
                  Expanded(
                    child: dataList.isEmpty
                        ? Center(
                            child: Text(
                              "Tidak ada data $title",
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 16,
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: controller,
                            itemCount: dataList.length,
                            itemBuilder: (context, index) {
                              final person = dataList[index];
                              bool hasTime = person['time'] != null;
                              String timeStr = hasTime
                                  ? _formatTime(person['time'])
                                  : "-";

                              // LOGIKA PERBAIKAN TEKS KANAN (TRAILING)
                              Widget trailingWidget;
                              if (detailKey == 'registered') {
                                // Jika ini menu 'Terdaftar', tulis Aktif
                                trailingWidget = Text(
                                  "Aktif",
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.bold,
                                  ),
                                );
                              } else if (detailKey == 'absent') {
                                // Jika ini menu 'Absen', tulis Membolos
                                trailingWidget = const Text(
                                  "MEMBOLOS",
                                  style: TextStyle(
                                    color: Colors.red,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                );
                              } else {
                                // Jika ini menu 'Hadir' atau 'Terlambat', tampilkan Jam Absennya
                                trailingWidget = Text(
                                  timeStr,
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                );
                              }

                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: color.withOpacity(0.2),
                                  child: Icon(Icons.person, color: color),
                                ),
                                title: Text(
                                  person['name'],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                trailing: trailingWidget,
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // MODIFIKASI: KARTU SEKARANG BISA DIKLIK (INKWELL)
  Widget _buildSummaryCard(
    String title,
    int count,
    Color color,
    IconData icon,
    String detailKey,
  ) {
    return Expanded(
      child: Card(
        elevation: 4,
        shadowColor: color.withOpacity(0.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        child: InkWell(
          onTap: () {
            List<dynamic> detailData = _summary['details']?[detailKey] ?? [];
            // Kirimkan juga detailKey ke fungsi BottomSheet
            _showDetailBottomSheet(title, detailData, color, icon, detailKey);
          },
          borderRadius: BorderRadius.circular(15),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 8),
            child: Column(
              children: [
                Icon(icon, color: color, size: 28),
                const SizedBox(height: 8),
                Text(
                  count.toString(),
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String displayRange = _startDate.isAtSameMomentAs(_endDate)
        ? _formatDisplayDate(_startDate)
        : "${_formatDisplayDate(_startDate)} - ${_formatDisplayDate(_endDate)}";

    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: const Text(
          'Dashboard Kehadiran',
          style: TextStyle(color: Colors.white, fontSize: 18),
        ),
        backgroundColor: Colors.red.shade800,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.download_rounded),
            tooltip: 'Export',
            onPressed: _exportToCSV,
          ),
          IconButton(
            icon: const Icon(Icons.date_range_rounded),
            tooltip: 'Filter',
            onPressed: _selectDateRange,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(25),
                bottomRight: Radius.circular(25),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black12,
                  blurRadius: 5,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.calendar_today,
                      size: 14,
                      color: Colors.grey,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      "Menampilkan data: $displayRange",
                      style: const TextStyle(
                        color: Colors.grey,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 15),
                // KARTU BISA DIKLIK, Lempar 'detailKey' sesuai JSON Node.js
                Row(
                  children: [
                    _buildSummaryCard(
                      'Terdaftar',
                      _summary['totalRegistered'] ?? 0,
                      Colors.blue.shade700,
                      Icons.groups,
                      'registered',
                    ),
                    const SizedBox(width: 10),
                    _buildSummaryCard(
                      'Hadir',
                      _summary['totalPresent'] ?? 0,
                      Colors.green.shade700,
                      Icons.how_to_reg,
                      'present',
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _buildSummaryCard(
                      'Terlambat',
                      _summary['totalLate'] ?? 0,
                      Colors.orange.shade700,
                      Icons.timer_off,
                      'late',
                    ),
                    const SizedBox(width: 10),
                    _buildSummaryCard(
                      'Absen',
                      _summary['totalAbsent'] ?? 0,
                      Colors.red.shade700,
                      Icons.person_off,
                      'absent',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _logs.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.history_toggle_off,
                          size: 80,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Tidak ada data absensi\npada tanggal $displayRange',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    itemCount: _logs.length,
                    itemBuilder: (context, index) {
                      final log = _logs[index];
                      DateTime logTime = DateTime.parse(
                        log['timestamp'],
                      ).toLocal();
                      bool isLate = logTime.hour >= 8;

                      return Dismissible(
                        key: Key(log['id'].toString()),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          decoration: BoxDecoration(
                            color: Colors.red,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.delete_forever,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                        confirmDismiss: (direction) async {
                          return await showDialog(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text(
                                'Hapus Log?',
                                style: TextStyle(color: Colors.red),
                              ),
                              content: Text(
                                'Yakin ingin menghapus riwayat absen ${log['name']} pada ${_formatTime(log['timestamp'])}?',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Batal'),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.red,
                                  ),
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text(
                                    'Hapus',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                        onDismissed: (direction) => _deleteLog(log['id']),
                        child: Card(
                          elevation: 2,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: isLate
                                  ? Colors.orange.shade100
                                  : Colors.green.shade100,
                              child: Icon(
                                Icons.person,
                                color: isLate
                                    ? Colors.orange.shade800
                                    : Colors.green.shade800,
                              ),
                            ),
                            title: Text(
                              log['name'],
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              "Tanggal: ${_formatDisplayDate(logTime)}\nSimilarity: ${double.parse(log['similarityScore'].toString()).toStringAsFixed(2)} | EAR: ${double.parse(log['earValue'].toString()).toStringAsFixed(2)}",
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey.shade700,
                              ),
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: isLate
                                    ? Colors.orange.shade100
                                    : Colors.green.shade100,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _formatTime(log['timestamp']),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isLate
                                          ? Colors.orange.shade800
                                          : Colors.green.shade800,
                                    ),
                                  ),
                                  if (isLate)
                                    Text(
                                      'Terlambat',
                                      style: TextStyle(
                                        fontSize: 9,
                                        color: Colors.orange.shade800,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
