import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:untitled/services/app_config.dart';
import 'package:http/http.dart' as http;
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:untitled/widgets/app_widgets.dart';

class DownloadAttachmentPdf extends StatefulWidget {
  final OdooClient client;
  final int attachmentId;

  const DownloadAttachmentPdf({Key? key, required this.client, required this.attachmentId}) : super(key: key);

  @override
  _DownloadAttachmentPdfState createState() => _DownloadAttachmentPdfState();
}

class _DownloadAttachmentPdfState extends State<DownloadAttachmentPdf> {
  bool isDownloading = false;

  @override
  void initState() {
    super.initState();
    downloadAttachment(widget.attachmentId);
  }

  Future<void> downloadAttachment(int attachmentId) async {
    setState(() {
      isDownloading = true; // Start showing loader
    });

    try {
      final sessionId = await _getSessionId();
      if (sessionId == null) {
        throw Exception('Failed to retrieve session ID');
      }

      final url = '${AppConfig.baseUrl}/web/content/$attachmentId?download=true';
      print(url); // Print the URL for debugging purposes
      final headers = {
        'Cookie': 'session_id=$sessionId',
      };
      final response = await http.get(Uri.parse(url), headers: headers);

      print(response); // Print the response for debugging purposes

      // Print headers for debugging
      response.headers.forEach((key, value) {
        print('Header: $key, Value: $value');
      });

      if (response.statusCode == 200) {
        final fileName = _getFileNameFromHeaders(response.headers) ?? 'attachment_$attachmentId';
        final fileExtension = '.pdf'; // Force file extension to .pdf
        print('File name: $fileName');
        print('File extension: $fileExtension');
        await _saveFile(response.bodyBytes, '$fileName$fileExtension');
      } else {
        print('Failed to download attachment. Status code: ${response.statusCode}');
        if (response.statusCode == 404) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Attachment not found. Please check the ID.')),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to download attachment. Status code: ${response.statusCode}')),
          );
        }
      }
    } catch (e) {
      print('Error downloading attachment: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error downloading attachment: $e')),
      );
    } finally {
      setState(() {
        isDownloading = false; // Stop showing loader
      });
    }
  }

  String? _getFileNameFromHeaders(Map<String, String> headers) {
    final contentDisposition = headers['content-disposition'];
    print('Content-Disposition header: $contentDisposition'); // Add this line
    if (contentDisposition != null) {
      final regex = RegExp(r'filename="(.+)"');
      final match = regex.firstMatch(contentDisposition);
      if (match != null) {
        return match.group(1);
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
      if (directory == null) {
        throw Exception('Failed to get external storage directory');
      }
      final file = File('${directory.path}/$fileName');
      await file.writeAsBytes(bytes);

      print('File saved successfully: ${file.path}');

      // Open the file using platform file opening methods
      final result = await OpenFile.open(file.path);
      print('OpenFile result: $result');
    } catch (e) {
      print('Error saving file: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error saving file: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Download Attachment'),
      ),
      body: AppScreenBackground(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isDownloading) // Show the loader if isDownloading is true
                const LoadingView(label: 'Downloading attachment...'),
            ],
          ),
        ),
      ),
    );
  }
}
