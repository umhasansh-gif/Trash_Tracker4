import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const String baseUrl = 'https://gogreen.shboul.de/api/v1';
const String sitePassword = r'One234Five$$';

class ReportsListScreen extends StatefulWidget {
  final String title;
  final String status;

  const ReportsListScreen({
    super.key,
    required this.title,
    required this.status,
  });

  @override
  State<ReportsListScreen> createState() => _ReportsListScreenState();
}

class _ReportsListScreenState extends State<ReportsListScreen> {
  String? accessToken;
  late Future<List<dynamic>> reportsFuture;

  @override
  void initState() {
    super.initState();
    reportsFuture = fetchReports();
  }

  Future<bool> login() async {
    final uri = Uri.parse('$baseUrl/auth/login');

    try {
      final response = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({
              'password': sitePassword,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        accessToken = data['access_token'];
        return true;
      }

      return false;
    } catch (_) {
      return false;
    }
  }

  Future<List<dynamic>> fetchReports() async {
    if (accessToken == null) {
      final loggedIn = await login();
      if (!loggedIn) {
        throw Exception('فشل تسجيل الدخول');
      }
    }

    final uri = Uri.parse(
      '$baseUrl/complaints?status=${widget.status}&limit=50&offset=0',
    );

    final response = await http.get(
      uri,
      headers: {
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      final body = response.body;
      throw Exception('فشل تحميل البلاغات: ${response.statusCode}\n$body');
    }

    final data = jsonDecode(response.body);

    if (data is List) {
      return data;
    }

    if (data is Map<String, dynamic>) {
      if (data['data'] is List) {
        return data['data'];
      }
      if (data['complaints'] is List) {
        return data['complaints'];
      }
      if (data['items'] is List) {
        return data['items'];
      }
    }

    return [];
  }

  String valueOf(dynamic report, List<String> keys) {
    for (final key in keys) {
      final value = report[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        return value.toString();
      }
    }
    return '';
  }

  String formatDate(String rawDate) {
    if (rawDate.isEmpty) return '';
    try {
      final date = DateTime.parse(rawDate).toLocal();
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} '
          '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return rawDate;
    }
  }

  String statusText(String status) {
    switch (status) {
      case 'open':
        return 'مفتوح';
      case 'handled':
        return 'تم الحل';
      default:
        return status;
    }
  }

  Color statusColor(String status) {
    switch (status) {
      case 'open':
        return Colors.orange;
      case 'handled':
        return Colors.green;
      default:
        return Colors.blueGrey;
    }
  }

  String buildImageUrl(dynamic report) {
    final id = report['id'];
    if (id == null) return '';
    return '$baseUrl/complaints/$id/image';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        centerTitle: true,
        backgroundColor: const Color(0xFF1E88E5),
      ),
      body: FutureBuilder<List<dynamic>>(
        future: reportsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'حدث خطأ:\n${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            );
          }

          final reports = snapshot.data ?? [];

          if (reports.isEmpty) {
            return const Center(
              child: Text(
                'لا توجد بلاغات',
                style: TextStyle(fontSize: 18),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              setState(() {
                reportsFuture = fetchReports();
              });
              await reportsFuture;
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: reports.length,
              itemBuilder: (context, index) {
                final report = reports[index];

                final comment = valueOf(report, ['comment', 'description']);
                final status = valueOf(report, ['status']);
                final createdAt =
                    valueOf(report, ['created_at', 'reported_at']);
                final latitude = valueOf(report, ['latitude']);
                final longitude = valueOf(report, ['longitude']);
                final imageUrl = buildImageUrl(report);

                return Card(
                  elevation: 3,
                  margin: const EdgeInsets.only(bottom: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                comment.isEmpty ? 'بلاغ بدون تعليق' : comment,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor(status).withOpacity(0.15),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                statusText(status),
                                style: TextStyle(
                                  color: statusColor(status),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (createdAt.isNotEmpty)
                          Text(
                            'التاريخ: ${formatDate(createdAt)}',
                            style: const TextStyle(fontSize: 14),
                          ),
                        if (latitude.isNotEmpty && longitude.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'الموقع: $latitude , $longitude',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ],
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            imageUrl,
                            height: 190,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            headers: {
                              'Authorization': 'Bearer $accessToken',
                              'Accept': 'image/*',
                            },
                            errorBuilder: (context, error, stackTrace) {
                              return Container(
                                height: 120,
                                width: double.infinity,
                                color: Colors.grey.shade200,
                                alignment: Alignment.center,
                                child: const Text('تعذر تحميل صورة البلاغ'),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
