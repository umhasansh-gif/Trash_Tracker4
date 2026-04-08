import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import '../app_logo.dart';

const String baseUrl = 'https://gogreen.shboul.de/api/v1';
const String sitePassword = r'One234Five$$';
const Duration loginTimeout = Duration(seconds: 30);
const Duration uploadTimeout = Duration(seconds: 90);

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  File? selectedImage;
  Position? currentPosition;

  final ImagePicker picker = ImagePicker();
  final TextEditingController commentController = TextEditingController();

  final String deviceId = '550e8400-e29b-41d4-a716-446655440000';

  String? accessToken;
  bool isSubmitting = false;
  bool isLoadingToken = true;
  String resultMessage = 'جاهز لإرسال البلاغ';

  @override
  void initState() {
    super.initState();
    loadToken();
  }

  @override
  void dispose() {
    commentController.dispose();
    super.dispose();
  }

  Future<void> saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', token);
  }

  Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
  }

  Future<void> loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    accessToken = prefs.getString('access_token');

    if (mounted) {
      setState(() {
        isLoadingToken = false;
      });
    }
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
            body: jsonEncode({'password': sitePassword}),
          )
          .timeout(loginTimeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        accessToken = data['access_token'];

        if (accessToken != null) {
          await saveToken(accessToken!);
        }

        if (mounted) {
          setState(() {
            resultMessage = 'تم تسجيل الدخول بنجاح ✅';
          });
        }
        return true;
      } else if (response.statusCode == 429) {
        if (mounted) {
          setState(() {
            resultMessage = 'تم تجاوز الحد المسموح من الطلبات ❌\n\n'
                'يرجى الانتظار قليلًا ثم المحاولة مرة أخرى.\n\n'
                'Status Code: ${response.statusCode}\n\n'
                'Response:\n${response.body}';
          });
        }
        return false;
      } else {
        if (mounted) {
          setState(() {
            resultMessage = 'فشل تسجيل الدخول ❌\n\n'
                'Status Code: ${response.statusCode}\n\n'
                'Response:\n${response.body}';
          });
        }
        return false;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          resultMessage = 'خطأ أثناء تسجيل الدخول ❌\n\n$e';
        });
      }
      return false;
    }
  }

  Future<bool> ensureLoggedIn() async {
    if (accessToken != null && accessToken!.isNotEmpty) {
      return true;
    }
    return await login();
  }

  Future<void> getCurrentLocation() async {
    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تشغيل خدمة الموقع أولاً')),
      );
      return;
    }

    permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();

      if (permission == LocationPermission.denied) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم رفض صلاحية الموقع')),
        );
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('صلاحية الموقع مرفوضة نهائيًا من الإعدادات'),
        ),
      );
      return;
    }

    final position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );

    if (mounted) {
      setState(() {
        currentPosition = position;
        resultMessage = 'تم تحديد الموقع بنجاح ✅';
      });
    }
  }

  Future<void> pickImageFromGallery() async {
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
      maxWidth: 1600,
    );

    if (image != null && mounted) {
      setState(() {
        selectedImage = File(image.path);
        resultMessage = 'تم اختيار الصورة بنجاح ✅';
      });
    }
  }

  bool isSupportedImageType(String filePath) {
    final lowerPath = filePath.toLowerCase();
    return lowerPath.endsWith('.jpg') ||
        lowerPath.endsWith('.jpeg') ||
        lowerPath.endsWith('.png');
  }

  Future<void> uploadReportToServer() async {
    final loggedIn = await ensureLoggedIn();
    if (!loggedIn) return;

    final uri = Uri.parse('$baseUrl/complaints');
    final request = http.MultipartRequest('POST', uri);

    request.headers['Authorization'] = 'Bearer $accessToken';
    request.headers['Accept'] = 'application/json';

    request.fields['latitude'] = currentPosition!.latitude.toString();
    request.fields['longitude'] = currentPosition!.longitude.toString();
    request.fields['device_id'] = deviceId;
    request.fields['reported_at'] = DateTime.now().toUtc().toIso8601String();

    if (commentController.text.trim().isNotEmpty) {
      request.fields['comment'] = commentController.text.trim();
    }

    final filePath = selectedImage!.path;
    final extension = path.extension(filePath).toLowerCase();

    MediaType mediaType;
    if (extension == '.png') {
      mediaType = MediaType('image', 'png');
    } else if (extension == '.jpg' || extension == '.jpeg') {
      mediaType = MediaType('image', 'jpeg');
    } else {
      if (mounted) {
        setState(() {
          resultMessage = 'نوع الصورة غير مدعوم: $extension';
        });
      }
      return;
    }

    request.files.add(
      await http.MultipartFile.fromPath(
        'image',
        filePath,
        filename: path.basename(filePath),
        contentType: mediaType,
      ),
    );

    try {
      final streamedResponse = await request.send().timeout(uploadTimeout);
      final response = await http.Response.fromStream(
        streamedResponse,
      ).timeout(uploadTimeout);
      final responseBody = response.body;

      if (response.statusCode == 201) {
        if (mounted) {
          setState(() {
            resultMessage = 'تم رفع البلاغ بنجاح ✅';
            selectedImage = null;
            currentPosition = null;
            commentController.clear();
          });
        }

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم رفع البلاغ بنجاح')),
        );
      } else if (response.statusCode == 401) {
        accessToken = null;
        await clearToken();

        final reloginSuccess = await login();
        if (!reloginSuccess) return;

        if (mounted) {
          setState(() {
            resultMessage =
                'انتهت صلاحية الجلسة وتمت إعادة تسجيل الدخول، أعيدي المحاولة.';
          });
        }
      } else if (response.statusCode == 429) {
        if (mounted) {
          setState(() {
            resultMessage = 'تم تجاوز الحد المسموح من الطلبات ❌\n\n'
                'يرجى الانتظار قبل إرسال بلاغ جديد.\n\n'
                'Status Code: ${response.statusCode}\n\n'
                'Response:\n$responseBody';
          });
        }
      } else {
        if (mounted) {
          setState(() {
            resultMessage = 'فشل رفع البلاغ ❌\n\n'
                'Status Code: ${response.statusCode}\n\n'
                'Response:\n$responseBody';
          });
        }
      }
    } on TimeoutException {
      if (mounted) {
        setState(() {
          resultMessage =
              'تأخر رفع البلاغ أكثر من المتوقع.\n\nتحققي من سرعة الإنترنت ثم حاولي مرة أخرى. إذا كانت الصورة كبيرة، اختاري صورة أصغر أو أعيدي المحاولة على شبكة أسرع.';
        });
      }
    } on SocketException {
      if (mounted) {
        setState(() {
          resultMessage =
              'تعذر الاتصال بالسيرفر.\n\nتحققي من الإنترنت على الهاتف ثم أعيدي المحاولة.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          resultMessage = 'خطأ أثناء رفع البلاغ ❌\n\n$e';
        });
      }
    }
  }

  Future<void> submitReport() async {
    if (isSubmitting) return;

    if (isLoadingToken) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى الانتظار قليلًا')),
      );
      return;
    }

    if (currentPosition == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى تحديد الموقع أولًا')),
      );
      return;
    }

    if (selectedImage == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يرجى اختيار صورة أولًا')),
      );
      return;
    }

    if (!isSupportedImageType(selectedImage!.path)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('نوع الصورة غير مدعوم. يرجى اختيار صورة PNG أو JPG'),
        ),
      );
      return;
    }

    if (commentController.text.length > 300) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('التعليق يجب ألا يزيد عن 300 حرف')),
      );
      return;
    }

    setState(() {
      isSubmitting = true;
      resultMessage = 'جاري إرسال البلاغ...';
    });

    await uploadReportToServer();

    if (mounted) {
      setState(() {
        isSubmitting = false;
      });
    }
  }

  Widget buildInfoBox(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xFFB0BEC5)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 15),
        textAlign: TextAlign.center,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تسجيل بلاغ'),
        backgroundColor: const Color(0xFF1565C0),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 20),
            const Center(child: AppLogo(size: 90)),
            const SizedBox(height: 20),
            const Text(
              'تسجيل بلاغ جديد',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1565C0),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'يرجى تحديد الموقع وإرفاق صورة قبل إرسال البلاغ',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: Colors.black87),
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: isSubmitting ? null : getCurrentLocation,
                icon: const Icon(Icons.location_on),
                label: const Text('تحديد الموقع الحالي'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1565C0),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            if (currentPosition != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  'الموقع المحدد:\n'
                  'Latitude: ${currentPosition!.latitude}\n'
                  'Longitude: ${currentPosition!.longitude}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15),
                ),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: isSubmitting ? null : pickImageFromGallery,
                icon: const Icon(Icons.image),
                label: const Text('اختيار صورة من المعرض'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            if (selectedImage != null) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.file(
                  selectedImage!,
                  height: 180,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
            ],
            const SizedBox(height: 20),
            TextField(
              controller: commentController,
              maxLength: 300,
              maxLines: 3,
              enabled: !isSubmitting,
              decoration: InputDecoration(
                labelText: 'تعليق اختياري',
                hintText: 'اكتب ملاحظة عن البلاغ',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFFB0BEC5)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: Color(0xFF1565C0)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F8E9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF2E7D32)),
              ),
              child: const Text(
                'سيتم إرسال الموقع والصورة إلى السيرفر',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              ),
            ),
            const SizedBox(height: 30),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: isSubmitting ? null : submitReport,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  disabledBackgroundColor: Colors.grey.shade400,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: Text(
                  isSubmitting ? 'جاري الإرسال...' : 'إرسال البلاغ',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 30),
            buildInfoBox(resultMessage),
          ],
        ),
      ),
    );
  }
}
