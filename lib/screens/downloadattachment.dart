import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:untitled/services/app_config.dart';
import 'package:http/http.dart' as http;
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class AttachmentDownloadScreen extends StatefulWidget {
  final OdooClient client; // keep for compatibility
  final int attachmentId;

  const AttachmentDownloadScreen({
    Key? key,
    required this.client,
    required this.attachmentId,
  }) : super(key: key);

  @override
  _AttachmentDownloadScreenState createState() =>
      _AttachmentDownloadScreenState();
}

class _AttachmentDownloadScreenState extends State<AttachmentDownloadScreen> {
  bool isDownloading = false;

  @override
  void initState() {
    super.initState();
    downloadAttachment(widget.attachmentId);
  }

  Future<void> downloadAttachment(int attachmentId) async {
    setState(() => isDownloading = true);

    try {
      final sessionId = await _getSessionId();
      if (sessionId == null) throw Exception('No session found');

      final url =
          '${AppConfig.baseUrl}/web/content/$attachmentId?download=true&model=ir.attachment&field=datas';
      print('Downloading from URL: $url');

      final response = await http.get(
        Uri.parse(url),
        headers: {'Cookie': 'session_id=$sessionId'},
      );

      print('HTTP status: ${response.statusCode}');
      if (response.statusCode == 200) {
        final fileName =
            _getFileNameFromHeaders(response.headers) ?? 'attachment_$attachmentId';
        await _saveFile(response.bodyBytes, fileName);
      } else {
        throw Exception(
            'HTTP download failed: ${response.statusCode} ${response.reasonPhrase}');
      }
    } catch (e) {
      print('Error downloading attachment: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e')),
        );
      }
    } finally {
      setState(() => isDownloading = false);
    }
  }

  String? _getFileNameFromHeaders(Map<String, String> headers) {
    final cd = headers['content-disposition'];
    if (cd != null) {

      final match = RegExp(r"filename\*?=(?:UTF-8'')?([^;]+)").firstMatch(cd);
      if (match != null) {
        var name = match.group(1) ?? 'unknown';
        name = name.replaceAll('"', '');
        return Uri.decodeFull(name);
      }
    }
    return null;
  }

  Future<String?> _getSessionId() async {
    final prefs = await SharedPreferences.getInstance();
    final sessionString = prefs.getString('odoo_session');
    if (sessionString != null) {
      final session = OdooSession.fromJson(jsonDecode(sessionString));
      return session.id;
    }
    return null;
  }

  Future<void> _saveFile(List<int> bytes, String fileName) async {
    try {
      final directory = await getExternalStorageDirectory();
      if (directory == null) throw Exception('No storage directory found');
      final file = File('${directory.path}/$fileName');
      await file.writeAsBytes(bytes);

      print('File saved: ${file.path}');
      await OpenFile.open(file.path);
    } catch (e) {
      print('Error saving file: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error saving file: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Download Attachment')),
      body: AppScreenBackground(
        child: Center(
          child: isDownloading
              ? const LoadingView(label: 'Downloading attachment...')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.check_circle_outline,
                        color: AppColors.success, size: 40),
                    SizedBox(height: 10),
                    Text('Download complete or idle',
                        style: TextStyle(color: AppColors.textSecondary)),
                  ],
                ),
        ),
      ),
    );
  }
}
