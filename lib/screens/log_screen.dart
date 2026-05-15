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

  // TEMA WARNA MODERN
  final Color primaryColor = const Color(0xFF526CFF);
  final Color bgColor = const Color(0xFFF8F9FA);

  // Pastikan menggunakan IP Emulator atau HP sesuai kebutuhanmu
  final String serverBaseUrl = 'http://192.168.1.143:3000';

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

  // ==========================================================
  // API FETCH LOGS
  // ==========================================================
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
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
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
          SnackBar(
            content: const Text('Attendance log deleted!'),
            backgroundColor: Colors.green.shade600,
            behavior: SnackBarBehavior.floating,
          ),
        );
        _fetchLogs();
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ==========================================================
  // EXPORT CSV
  // ==========================================================
  Future<void> _exportToCSV() async {
    if (_logs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('No data available for export!'),
          backgroundColor: Colors.orange.shade600,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          Center(child: CircularProgressIndicator(color: primaryColor)),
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
          '${directory.path}/Attendance_Report_${DateTime.now().millisecondsSinceEpoch}.csv';
      File file = File(filePath);
      await file.writeAsString(csvData);
      if (!mounted) return;
      Navigator.pop(context);
      await Share.shareXFiles([
        XFile(filePath),
      ], text: 'Attendance Report ${_formatDisplayDate(_startDate)}');
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to export: $e')));
      }
    }
  }

  Future<void> _selectDateRange() async {
    final DateTimeRange? picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(
              primary:
                  primaryColor, // Menggunakan warna biru tema untuk kalender
              onPrimary: Colors.white,
              onSurface: Colors.black,
            ),
          ),
          child: child!,
        );
      },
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
  // BOTTOM SHEET TAMPILAN DETAIL NAMA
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
      isDismissible: true,
      enableDrag: true,
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.5,
          minChildSize: 0.3,
          maxChildSize: 0.9,
          builder: (_, controller) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                children: [
                  // HEADER POP-UP
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.08),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.2),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(icon, color: color, size: 24),
                        ),
                        const SizedBox(width: 16),
                        Text(
                          "Member List",
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            "${dataList.length} Members",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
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
                              "No Data Available",
                              style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 16,
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: controller,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            itemCount: dataList.length,
                            itemBuilder: (context, index) {
                              final person = dataList[index];
                              bool hasTime = person['time'] != null;
                              String timeStr = hasTime
                                  ? _formatTime(person['time'])
                                  : "-";

                              Widget trailingWidget;
                              if (detailKey == 'registered') {
                                trailingWidget = Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    "Active",
                                    style: TextStyle(
                                      color: color,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                );
                              } else if (detailKey == 'absent') {
                                trailingWidget = Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.red.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Text(
                                    "Absent",
                                    style: TextStyle(
                                      color: Colors.red,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                );
                              } else {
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
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 4,
                                ),
                                leading: CircleAvatar(
                                  backgroundColor: color.withOpacity(0.1),
                                  child: Icon(
                                    Icons.person_outline_rounded,
                                    color: color,
                                  ),
                                ),
                                title: Text(
                                  person['name'],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black87,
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

  // ==========================================================
  // WIDGET KARTU STATISTIK (UI MODERN)
  // ==========================================================
  Widget _buildSummaryCard(
    String title,
    int count,
    Color color,
    IconData icon,
    String detailKey,
  ) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 15,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () {
              List<dynamic> detailData = _summary['details']?[detailKey] ?? [];
              _showDetailBottomSheet(title, detailData, color, icon, detailKey);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 26),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    count.toString(),
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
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
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          'Attendance Logs',
          style: TextStyle(
            color: Colors.black,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: Colors.white,
        centerTitle: false,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.black),
        actions: [
          IconButton(
            icon: Icon(Icons.download_rounded, color: Colors.grey.shade700),
            tooltip: 'Export to CSV',
            onPressed: _exportToCSV,
          ),
          IconButton(
            icon: Icon(Icons.date_range_rounded, color: primaryColor),
            tooltip: 'Filter Date Range',
            onPressed: _selectDateRange,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // PANEL STATISTIK ATAS
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(32),
                bottomRight: Radius.circular(32),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.event_note_rounded,
                      size: 16,
                      color: primaryColor,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      displayRange,
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    _buildSummaryCard(
                      'Registered',
                      _summary['totalRegistered'] ?? 0,
                      primaryColor,
                      Icons.groups_rounded,
                      'registered',
                    ),
                    _buildSummaryCard(
                      'Present',
                      _summary['totalPresent'] ?? 0,
                      Colors.teal.shade500,
                      Icons.how_to_reg_rounded,
                      'present',
                    ),
                  ],
                ),
                Row(
                  children: [
                    _buildSummaryCard(
                      'Late',
                      _summary['totalLate'] ?? 0,
                      Colors.orange.shade500,
                      Icons.timer_off_rounded,
                      'late',
                    ),
                    _buildSummaryCard(
                      'Absent',
                      _summary['totalAbsent'] ?? 0,
                      Colors.redAccent,
                      Icons.person_off_rounded,
                      'absent',
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          // DAFTAR RIWAYAT ABSENSI
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: primaryColor))
                : _logs.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.history_toggle_off_rounded,
                          size: 80,
                          color: Colors.grey.shade300,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'No attendance history available\nfor this date.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.grey.shade500,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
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
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          decoration: BoxDecoration(
                            color: Colors.red.shade500,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Icon(
                            Icons.delete_sweep_rounded,
                            color: Colors.white,
                            size: 32,
                          ),
                        ),
                        confirmDismiss: (direction) async {
                          return await showDialog(
                            context: context,
                            builder: (context) => AlertDialog(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                              title: Row(
                                children: [
                                  Icon(
                                    Icons.warning_rounded,
                                    color: Colors.red.shade600,
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Delete Log?',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              content: Text(
                                'Are you sure you want to delete ${log['name']} absence on ${_formatTime(log['timestamp'])}?',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: Text(
                                    'Cancel',
                                    style: TextStyle(
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.red.shade600,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text(
                                    'Delete',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                        onDismissed: (direction) => _deleteLog(log['id']),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.03),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            leading: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: isLate
                                    ? Colors.orange.shade50
                                    : Colors.teal.shade50,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.person_rounded,
                                color: isLate
                                    ? Colors.orange.shade600
                                    : Colors.teal.shade600,
                              ),
                            ),
                            title: Text(
                              log['name'],
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.black87,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4.0),
                              child: Text(
                                "Date: ${_formatDisplayDate(logTime)}\nSimilarity: ${double.parse(log['similarityScore'].toString()).toStringAsFixed(2)}",
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade600,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  _formatTime(log['timestamp']),
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: isLate
                                        ? Colors.orange.shade700
                                        : Colors.teal.shade700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isLate
                                        ? Colors.orange.shade100
                                        : Colors.teal.shade100,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    isLate ? 'Late' : 'On Time',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isLate
                                          ? Colors.orange.shade800
                                          : Colors.teal.shade800,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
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
