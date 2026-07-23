import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:csv/csv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

// Layar Laporan Presensi (khusus admin):
// - Ringkasan harian per karyawan (jam masuk, jam pulang, status)
// - Riwayat log mentah (dengan hapus)
// - Entri presensi manual untuk kasus pengecualian (selalu ditandai MANUAL)
// - Filter rentang tanggal + ekspor CSV
class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  List<dynamic> _logs = [];
  Map<String, dynamic> _summary = {};
  String _workStart = '08:00';
  String _workEnd = '17:00';
  bool _isLoading = true;
  int _viewIndex = 0; // 0 = Ringkasan Harian, 1 = Riwayat Log

  DateTime _startDate = DateTime.now();
  DateTime _endDate = DateTime.now();

  final Color primaryColor = const Color(0xFF526CFF);
  final Color bgColor = const Color(0xFFF8F9FA);

  // Pastikan menggunakan IP yang sama
  final String serverBaseUrl = 'http://192.168.1.23:3000';

  @override
  void initState() {
    super.initState();
    _fetchLogs();
  }

  // ---------- FORMAT HELPERS ----------

  String _formatDateForApi(DateTime date) =>
      "${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";

  String _formatDisplayDate(DateTime date) =>
      "${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}";

  String _formatTime(String? timestamp) {
    if (timestamp == null) return '--:--';
    DateTime dt = DateTime.parse(timestamp).toLocal();
    return "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";
  }

  int _parseHHMM(String s) {
    final parts = s.split(':');
    return int.parse(parts[0]) * 60 + (parts.length > 1 ? int.parse(parts[1]) : 0);
  }

  String _initials(String name) {
    final words = name.trim().split(RegExp(r'\s+'));
    if (words.length == 1) {
      return words[0].isEmpty ? '?' : words[0][0].toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  // ---------- API ----------

  Future<void> _fetchLogs() async {
    setState(() => _isLoading = true);
    try {
      String url =
          '$serverBaseUrl/api/logs?startDate=${_formatDateForApi(_startDate)}&endDate=${_formatDateForApi(_endDate)}';
      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        setState(() {
          _summary = result['summary'] ?? {};
          _logs = result['data'] ?? [];
          _workStart = result['workHours']?['start'] ?? '08:00';
          _workEnd = result['workHours']?['end'] ?? '17:00';
          _isLoading = false;
        });
      } else {
        throw Exception('Failed to fetch report data');
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Error: $e', Colors.redAccent);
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
        _showSnack('Attendance log deleted.', Colors.green.shade600);
        _fetchLogs();
      }
    } catch (e) {
      _showSnack('Error: $e', Colors.redAccent);
    }
  }

  void _showSnack(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------- EXPORT CSV (fitur wajib dipertahankan) ----------

  Future<void> _exportToCSV() async {
    if (_logs.isEmpty) {
      _showSnack('No data available for export!', Colors.orange.shade600);
      return;
    }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) =>
          Center(child: CircularProgressIndicator(color: primaryColor)),
    );
    try {
      final startMin = _parseHHMM(_workStart);
      final endMin = _parseHHMM(_workEnd);

      List<List<dynamic>> rows = [
        ["ID", "Name", "Date", "Time", "Type", "Status", "Source", "Note"],
      ];
      for (var log in _logs) {
        DateTime dt = DateTime.parse(log['timestamp']).toLocal();
        final minute = dt.hour * 60 + dt.minute;
        final bool isCheckOut = log['type'] == 'CHECK_OUT';
        final String status = isCheckOut
            ? (minute < endMin ? 'Early Leave' : 'On Time')
            : (minute >= startMin ? 'Late' : 'On Time');
        rows.add([
          log['id'],
          log['name'],
          _formatDisplayDate(dt),
          _formatTime(log['timestamp']),
          isCheckOut ? 'Check Out' : 'Check In',
          status,
          log['source'] == 'MANUAL' ? 'Manual (Admin)' : 'Face Scan',
          log['note'] ?? '',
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
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(filePath)],
          text: 'Attendance Report ${_formatDisplayDate(_startDate)}',
        ),
      );
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        _showSnack('Failed to export: $e', Colors.redAccent);
      }
    }
  }

  // ---------- DATE RANGE (fitur wajib dipertahankan) ----------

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
              primary: primaryColor,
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

  // ---------- ENTRI MANUAL (admin) ----------

  Future<void> _openManualEntrySheet() async {
    // Ambil daftar karyawan dulu agar dropdown siap
    List<dynamic> faces = [];
    try {
      final response = await http.get(Uri.parse('$serverBaseUrl/api/faces'));
      if (response.statusCode == 200) {
        faces = jsonDecode(response.body)['data'] ?? [];
      }
    } catch (_) {}

    if (!mounted) return;
    if (faces.isEmpty) {
      _showSnack('No registered members found.', Colors.orange.shade600);
      return;
    }

    final bool? saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ManualEntrySheet(
        faces: faces,
        primaryColor: primaryColor,
        serverBaseUrl: serverBaseUrl,
        initialDate: _startDate,
      ),
    );

    if (saved == true) {
      _showSnack('Manual attendance recorded.', Colors.green.shade600);
      _fetchLogs();
    }
  }

  // ---------- BUILD ----------

  @override
  Widget build(BuildContext context) {
    String displayRange = _startDate.isAtSameMomentAs(_endDate)
        ? _formatDisplayDate(_startDate)
        : "${_formatDisplayDate(_startDate)} - ${_formatDisplayDate(_endDate)}";

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text(
          'Attendance Report',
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
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openManualEntrySheet,
        backgroundColor: primaryColor,
        icon: const Icon(Icons.edit_calendar_rounded, color: Colors.white),
        label: const Text(
          'Manual Entry',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
      body: Column(
        children: [
          _buildHeader(displayRange),
          const SizedBox(height: 12),
          _buildViewSwitcher(),
          const SizedBox(height: 8),
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: primaryColor))
                : (_viewIndex == 0 ? _buildDailySummary() : _buildActivityLog()),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(String displayRange) {
    final details = _summary['details'] ?? {};
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Pemilih rentang tanggal (fitur wajib dipertahankan)
          InkWell(
            onTap: _selectDateRange,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: primaryColor.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.event_note_rounded, size: 18, color: primaryColor),
                  const SizedBox(width: 8),
                  Text(
                    displayRange,
                    style: TextStyle(
                      color: primaryColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.expand_more_rounded, size: 18, color: primaryColor),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildStatPill(
                  'Present',
                  '${_summary['totalPresent'] ?? 0}/${_summary['totalRegistered'] ?? 0}',
                  Colors.teal.shade600,
                  Icons.how_to_reg_rounded,
                ),
                _buildStatPill(
                  'Late',
                  '${_summary['totalLate'] ?? 0}',
                  Colors.orange.shade600,
                  Icons.timer_off_rounded,
                ),
                _buildStatPill(
                  'Early Out',
                  '${_summary['totalEarlyLeave'] ?? 0}',
                  Colors.purple.shade400,
                  Icons.directions_run_rounded,
                ),
                _buildStatPill(
                  'Absent',
                  '${(details['absent'] as List?)?.length ?? _summary['totalAbsent'] ?? 0}',
                  Colors.red.shade400,
                  Icons.person_off_rounded,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatPill(String label, String value, Color color, IconData icon) {
    return Container(
      margin: const EdgeInsets.only(right: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildViewSwitcher() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: SegmentedButton<int>(
        segments: const [
          ButtonSegment(
            value: 0,
            label: Text('Daily Summary'),
            icon: Icon(Icons.people_alt_rounded, size: 18),
          ),
          ButtonSegment(
            value: 1,
            label: Text('Activity Log'),
            icon: Icon(Icons.history_rounded, size: 18),
          ),
        ],
        selected: {_viewIndex},
        onSelectionChanged: (s) => setState(() => _viewIndex = s.first),
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? primaryColor.withValues(alpha: 0.12)
                : Colors.white,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? primaryColor
                : Colors.grey.shade600,
          ),
          side: WidgetStateProperty.all(
            BorderSide(color: Colors.grey.shade200),
          ),
        ),
      ),
    );
  }

  // ---------- VIEW 1: RINGKASAN HARIAN PER KARYAWAN ----------

  Widget _buildDailySummary() {
    final details = _summary['details'] ?? {};
    final List<dynamic> present = details['present'] ?? [];
    final List<dynamic> absent = details['absent'] ?? [];

    if (present.isEmpty && absent.isEmpty) {
      return _buildEmptyState('No attendance data\nfor this period.');
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 90),
      children: [
        ...present.map((p) => _buildPersonCard(p, isAbsent: false)),
        ...absent.map((p) => _buildPersonCard(p, isAbsent: true)),
      ],
    );
  }

  Widget _buildPersonCard(dynamic person, {required bool isAbsent}) {
    final bool late = person['late'] == true;
    final bool earlyLeave = person['earlyLeave'] == true;
    final Color avatarColor = isAbsent
        ? Colors.red.shade400
        : (late ? Colors.orange.shade600 : Colors.teal.shade600);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: avatarColor.withValues(alpha: 0.12),
            child: Text(
              _initials(person['name'] ?? '?'),
              style: TextStyle(
                color: avatarColor,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person['name'] ?? '-',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: Colors.black87,
                  ),
                ),
                const SizedBox(height: 6),
                if (isAbsent)
                  _buildChip('Absent', Colors.red.shade400)
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _buildTimeChip(
                        Icons.login_rounded,
                        'In ${_formatTime(person['time'])}',
                        Colors.teal.shade600,
                      ),
                      _buildTimeChip(
                        Icons.logout_rounded,
                        'Out ${_formatTime(person['checkOut'])}',
                        person['checkOut'] != null
                            ? Colors.indigo.shade400
                            : Colors.grey.shade400,
                      ),
                      if (late) _buildChip('Late', Colors.orange.shade600),
                      if (earlyLeave)
                        _buildChip('Early Out', Colors.purple.shade400),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimeChip(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  // ---------- VIEW 2: RIWAYAT LOG MENTAH ----------

  Widget _buildActivityLog() {
    if (_logs.isEmpty) {
      return _buildEmptyState('No attendance history\nfor this period.');
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 90),
      itemCount: _logs.length,
      itemBuilder: (context, index) {
        final log = _logs[index];
        final bool isCheckOut = log['type'] == 'CHECK_OUT';
        final bool isManual = log['source'] == 'MANUAL';
        final DateTime logTime = DateTime.parse(log['timestamp']).toLocal();
        final Color typeColor =
            isCheckOut ? Colors.indigo.shade400 : Colors.teal.shade600;

        return Dismissible(
          key: Key(log['id'].toString()),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 24),
            decoration: BoxDecoration(
              color: Colors.red.shade500,
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.delete_sweep_rounded,
              color: Colors.white,
              size: 28,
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
                    Icon(Icons.warning_rounded, color: Colors.red.shade600),
                    const SizedBox(width: 8),
                    const Text(
                      'Delete Log?',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                content: Text(
                  'Delete ${log['name']}\'s ${isCheckOut ? 'check-out' : 'check-in'} '
                  'at ${_formatTime(log['timestamp'])}? This cannot be undone.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(
                      'Cancel',
                      style: TextStyle(color: Colors.grey.shade600),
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
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: typeColor.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isCheckOut ? Icons.logout_rounded : Icons.login_rounded,
                    color: typeColor,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              log['name'] ?? '-',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                          if (isManual) _buildChip('MANUAL', Colors.amber.shade800),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${isCheckOut ? 'Check Out' : 'Check In'} · ${_formatDisplayDate(logTime)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                        ),
                      ),
                      if (isManual && (log['note'] ?? '').toString().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Reason: ${log['note']}',
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _formatTime(log['timestamp']),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: typeColor,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(String message) {
    return Center(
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
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade500, fontSize: 16),
          ),
        ],
      ),
    );
  }
}

// ---------- FORM ENTRI MANUAL ----------
// Presensi manual untuk kasus pengecualian (mis. tidak bisa berkedip karena
// sakit mata). Alasan wajib diisi; entri selalu tercatat sebagai MANUAL di
// server dan tidak pernah menyamar sebagai verifikasi wajah.
class _ManualEntrySheet extends StatefulWidget {
  final List<dynamic> faces;
  final Color primaryColor;
  final String serverBaseUrl;
  final DateTime initialDate;

  const _ManualEntrySheet({
    required this.faces,
    required this.primaryColor,
    required this.serverBaseUrl,
    required this.initialDate,
  });

  @override
  State<_ManualEntrySheet> createState() => _ManualEntrySheetState();
}

class _ManualEntrySheetState extends State<_ManualEntrySheet> {
  int? _selectedFaceId;
  String? _selectedFaceName;
  String _type = 'CHECK_IN';
  late DateTime _date;
  TimeOfDay _time = TimeOfDay.now();
  final TextEditingController _noteController = TextEditingController();
  bool _isSubmitting = false;

  // Error ditampilkan INLINE di dalam sheet - SnackBar tidak terlihat karena
  // tertutup oleh modal bottom sheet itu sendiri
  String? _memberError;
  String? _noteError;
  String? _formError;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    // Jangan default ke tanggal masa depan
    _date = widget.initialDate.isAfter(now) ? now : widget.initialDate;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  // Buka dialog pencarian anggota berdasarkan nama
  Future<void> _pickMember() async {
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _MemberSearchDialog(
        faces: widget.faces,
        primaryColor: widget.primaryColor,
      ),
    );
    if (selected != null) {
      setState(() {
        _selectedFaceId = selected['id'];
        _selectedFaceName = selected['name'];
        _memberError = null;
      });
    }
  }

  Future<void> _submit() async {
    // Validasi inline: pesan muncul langsung di bawah field terkait
    setState(() {
      _memberError = _selectedFaceId == null ? 'Please select a member.' : null;
      _noteError = _noteController.text.trim().isEmpty
          ? 'Reason is required for manual entries.'
          : null;
      _formError = null;
    });
    if (_memberError != null || _noteError != null) return;

    setState(() => _isSubmitting = true);
    try {
      final timestamp = DateTime(
        _date.year,
        _date.month,
        _date.day,
        _time.hour,
        _time.minute,
      );
      final response = await http.post(
        Uri.parse('${widget.serverBaseUrl}/api/logs/manual'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'faceId': _selectedFaceId,
          'type': _type,
          'timestamp': timestamp.toIso8601String(),
          'note': _noteController.text.trim(),
        }),
      );

      if (!mounted) return;
      if (response.statusCode == 201) {
        Navigator.pop(context, true);
      } else {
        final result = jsonDecode(response.body);
        setState(() {
          _formError = result['error'] ?? 'Failed to record manual attendance.';
          _isSubmitting = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _formError = 'Network error: unable to reach the server.';
          _isSubmitting = false;
        });
      }
    }
  }

  String _formatDate(DateTime d) =>
      "${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}";

  @override
  Widget build(BuildContext context) {
    final primaryColor = widget.primaryColor;

    return Padding(
      // Naikkan sheet di atas keyboard saat mengetik alasan
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Icon(Icons.edit_calendar_rounded, color: primaryColor),
                  const SizedBox(width: 10),
                  const Text(
                    'Manual Attendance Entry',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'For exceptions only (e.g. member cannot blink due to eye '
                'condition). The entry is permanently marked as MANUAL.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 20),

              // PILIH KARYAWAN (tap untuk mencari berdasarkan nama)
              InkWell(
                onTap: _pickMember,
                borderRadius: BorderRadius.circular(14),
                child: InputDecorator(
                  decoration:
                      _fieldDecoration('Member', Icons.person_outline).copyWith(
                    errorText: _memberError,
                    suffixIcon: Icon(
                      Icons.search_rounded,
                      color: Colors.grey.shade500,
                      size: 20,
                    ),
                  ),
                  child: Text(
                    _selectedFaceName ?? 'Tap to search member...',
                    style: TextStyle(
                      color: _selectedFaceName != null
                          ? Colors.black87
                          : Colors.grey.shade500,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // JENIS PRESENSI
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'CHECK_IN',
                    label: Text('Check In'),
                    icon: Icon(Icons.login_rounded, size: 18),
                  ),
                  ButtonSegment(
                    value: 'CHECK_OUT',
                    label: Text('Check Out'),
                    icon: Icon(Icons.logout_rounded, size: 18),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? primaryColor.withValues(alpha: 0.12)
                        : Colors.white,
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.selected)
                        ? primaryColor
                        : Colors.grey.shade600,
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // TANGGAL & JAM
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2023),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null) setState(() => _date = picked);
                      },
                      child: InputDecorator(
                        decoration: _fieldDecoration(
                          'Date',
                          Icons.calendar_today_rounded,
                        ),
                        child: Text(_formatDate(_date)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _time,
                        );
                        if (picked != null) setState(() => _time = picked);
                      },
                      child: InputDecorator(
                        decoration: _fieldDecoration(
                          'Time',
                          Icons.access_time_rounded,
                        ),
                        child: Text(_time.format(context)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ALASAN (WAJIB)
              TextField(
                controller: _noteController,
                maxLines: 2,
                onChanged: (_) {
                  if (_noteError != null) setState(() => _noteError = null);
                },
                decoration: _fieldDecoration(
                  'Reason (required)',
                  Icons.notes_rounded,
                ).copyWith(errorText: _noteError),
              ),
              const SizedBox(height: 16),

              // ERROR SERVER/JARINGAN (banner inline, bukan SnackBar)
              if (_formError != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: Colors.red.shade600,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _formError!,
                          style: TextStyle(
                            color: Colors.red.shade700,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Save Entry',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Colors.grey.shade600, fontSize: 14),
      prefixIcon: Icon(icon, color: widget.primaryColor, size: 20),
      filled: true,
      fillColor: Colors.grey.shade50,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: widget.primaryColor, width: 1.5),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
  }
}

// ---------- DIALOG PENCARIAN ANGGOTA ----------
// Ketik nama untuk memfilter daftar - untuk perusahaan dengan banyak anggota
class _MemberSearchDialog extends StatefulWidget {
  final List<dynamic> faces;
  final Color primaryColor;

  const _MemberSearchDialog({required this.faces, required this.primaryColor});

  @override
  State<_MemberSearchDialog> createState() => _MemberSearchDialogState();
}

class _MemberSearchDialogState extends State<_MemberSearchDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.faces
        .where(
          (f) => (f['name'] ?? '')
              .toString()
              .toLowerCase()
              .contains(_query.toLowerCase()),
        )
        .toList();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 60),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search member name...',
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: widget.primaryColor,
                ),
                filled: true,
                fillColor: Colors.grey.shade50,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.grey.shade200),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: widget.primaryColor, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No member found for "$_query"',
                        style: TextStyle(color: Colors.grey.shade500),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final f = filtered[index];
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                widget.primaryColor.withValues(alpha: 0.1),
                            child: Icon(
                              Icons.person_outline_rounded,
                              color: widget.primaryColor,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            f['name'] ?? '-',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () => Navigator.pop(
                            context,
                            {'id': f['id'], 'name': f['name']},
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
