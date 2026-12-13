import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class AddComplaint extends StatefulWidget {
  final OdooClient client;

  const AddComplaint({Key? key, required this.client}) : super(key: key);

  @override
  _AddComplaintState createState() => _AddComplaintState();
}

class _AddComplaintState extends State<AddComplaint> {
  final _formKey = GlobalKey<FormState>();

  final TextEditingController _studentIdController = TextEditingController();
  final TextEditingController _studentNameController = TextEditingController();
  final TextEditingController _uidController = TextEditingController();
  final TextEditingController _hostelController = TextEditingController();
  final TextEditingController _roomController = TextEditingController();
  final TextEditingController _complaintTitleController = TextEditingController();
  final TextEditingController _complaintDateController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _materialUsedController = TextEditingController();
  final TextEditingController _referenceNoController = TextEditingController();
  final TextEditingController _feedbackController = TextEditingController();
  final TextEditingController _foodQualityController = TextEditingController();
  final TextEditingController _assigneeDetailsController = TextEditingController();

  String? _selectedComplaintType;
  List<Map<String, dynamic>> _complaintTypes = [];
  bool _isLoading = false;
  bool _isProcessingImage = false; // true while the captured photo is being read/encoded
  File? _image; // Variable to store captured image
  String? _base64Image; // Variable to store base64 encoded image

  DateTime? _selectedDate; // Variable to store selected date

  @override
  void initState() {
    super.initState();
    _fetchComplaintTypes();
    _setStudentDetails();
  }

  Future<void> _fetchComplaintTypes() async {
    try {
      final response = await widget.client.callKw({
        'model': 'fields.master',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'fields': ['id', 'name'],
          'domain': [['code', '=', 'Complaint Types']],
        },
      });

      setState(() {
        _complaintTypes = List<Map<String, dynamic>>.from(response);
      });
    } catch (e) {
      print('Error fetching complaint types: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to fetch complaint types')),
      );
    }
  }

  /// Odoo many2one/selection fields come back as `[id, name]`; empty
  /// ones come back as `false`.
  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  /// `hostel.student` has no `student_name`/`hostel_name`/`room_no`
  /// fields of its own — Student Name uses Odoo's built-in
  /// `display_name`, Hostel/Room use the real many2one fields
  /// (`hostel_info_id`/`room_id`). Matches via `student_id = <the
  /// logged-in student's `student.student` id>`, same confirmed-working
  /// approach used by the Leave form.
  Future<void> _setStudentDetails() async {
    final studentID = await SessionHelper.getStudentId();
    if (studentID != null) {
      try {
        final studentResponse = await widget.client.callKw({
          'model': 'hostel.student',
          'method': 'search_read',
          'args': [],
          'kwargs': {
            'domain': [['student_id', '=', studentID]],
            'fields': ['id', 'display_name', 'student_code', 'hostel_info_id', 'room_id'],
            'limit': 1,
          },
        });

        if (studentResponse.isNotEmpty) {
          final student = studentResponse[0];
          setState(() {
            _studentIdController.text = student['id'].toString();
            _studentNameController.text = _val(student['display_name']);
            _uidController.text = _val(student['student_code']);
            _hostelController.text = _val(student['hostel_info_id']);
            _roomController.text = _val(student['room_id']);
          });
        }
      } catch (e) {
        print('Error fetching student details: $e');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error fetching student details: $e')),
        );
      }
    }
  }

  Future<void> _submitComplaint() async {
    if (_formKey.currentState?.validate() ?? false) {
      setState(() {
        _isLoading = true;
      });

      try {
        // Create the complaint first
        final complaintId = await widget.client.callKw({
          'model': 'student.complaint',
          'method': 'create',
          'args': [
            {
              'hostel_user': int.parse(_studentIdController.text),
              'complaint_title': _complaintTitleController.text,
              'complaint_date': _complaintDateController.text,
              'complaint_type': _selectedComplaintType,
              'description': _descriptionController.text,
            }
          ],
          'kwargs': {},
        });

        // If the complaint creation was successful, log the complaint
        if (complaintId != null) {
          await _logComplaintApp(complaintId);

          if (_base64Image != null) {
            final uploaded = await _uploadImage(complaintId);
            if (!uploaded && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Complaint saved, but the photo could not be uploaded.'),
                ),
              );
            }
          }

          if (mounted) {
            await showDialog<void>(
              context: context,
              barrierDismissible: false,
              barrierColor: Colors.black54,
              builder: (_) => const CelebrationDialog(
                title: 'Complaint Added Successfully!',
                message: 'Your complaint has been submitted.',
              ),
            );
          }

          if (mounted) Navigator.of(context).pop(true);
        }
      } catch (e) {
        print('Error adding complaint: $e');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to add complaint')),
        );
      } finally {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _logComplaintApp(int complaintId) async {
    try {
      await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'log_complaint',
        'args': [complaintId],
        'kwargs': {},
      });
      print('Log complaint app called successfully');
    } catch (e) {
      print('Error logging complaint app: $e');
    }
  }

  /// Saves the captured photo against the complaint. Returns whether it
  /// actually got stored — previously every failure was swallowed, so the
  /// student saw "Complaint Added Successfully" while the image silently
  /// never uploaded.
  ///
  /// Hand-creating an `ir.attachment` with `res_field` set is rejected for
  /// normal (non-admin) users, so first write the binary field itself —
  /// exactly what Odoo's own form view does, letting the ORM create the
  /// attachment — and only fall back to a plain attachment on the record
  /// if that field write isn't permitted.
  Future<bool> _uploadImage(int complaintId) async {
    if (_base64Image == null || _base64Image!.isEmpty) return false;

    try {
      await widget.client.callKw({
        'model': 'student.complaint',
        'method': 'write',
        'args': [
          [complaintId],
          {'attachement': _base64Image},
        ],
        'kwargs': {},
      });
      return true;
    } catch (e) {
      print('Error writing complaint image field: $e');
    }

    try {
      await widget.client.callKw({
        'model': 'ir.attachment',
        'method': 'create',
        'args': [
          {
            'name': 'complaint_image.jpg',
            'datas': _base64Image,
            'res_model': 'student.complaint',
            'res_id': complaintId,
            'type': 'binary',
            'mimetype': 'image/jpeg',
          }
        ],
        'kwargs': {},
      });
      return true;
    } catch (e) {
      print('Error uploading image attachment: $e');
      return false;
    }
  }

  Future<void> _captureImage() async {
    final picker = ImagePicker();
    // Without maxWidth/maxHeight/imageQuality, the camera returns a
    // full-resolution photo (often 3000x4000px, several MB) — decoding
    // that directly in Image.file was stalling the render thread (the
    // blank white screen right after capture) and its ambiguous
    // intrinsic sizing was causing the layout overflow. Downscaling here
    // also keeps the base64 upload payload much smaller.
    final pickedFile = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 80,
    );

    if (pickedFile == null) return;

    setState(() => _isProcessingImage = true);
    try {
      final imageFile = File(pickedFile.path);
      final bytes = await imageFile.readAsBytes();
      // base64-encoding even a downscaled photo is CPU-heavy enough to
      // jank/freeze the UI thread if run inline — offloaded to an
      // isolate via compute() so the app stays responsive instead of
      // appearing to hang/blank while it runs.
      final base64String = await compute(base64Encode, bytes);

      setState(() {
        _image = imageFile;
        _base64Image = base64String;
      });
    } finally {
      if (mounted) setState(() => _isProcessingImage = false);
    }
  }

  @override
  void dispose() {
    _studentIdController.dispose();
    _studentNameController.dispose();
    _uidController.dispose();
    _hostelController.dispose();
    _roomController.dispose();
    _complaintTitleController.dispose();
    _complaintDateController.dispose();
    _descriptionController.dispose();
    _materialUsedController.dispose();
    _referenceNoController.dispose();
    _feedbackController.dispose();
    _foodQualityController.dispose();
    _assigneeDetailsController.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context, TextEditingController controller) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        controller.text = picked.toString().split(' ')[0]; // Set only the date part
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Add Complaint'),
      ),
      body: AppScreenBackground(
        child: _isLoading
            ? const LoadingView(label: 'Submitting complaint...')
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const AppSectionBanner(
                        title: 'Complaint Details',
                        icon: Icons.report_problem_outlined,
                        margin: EdgeInsets.only(bottom: 16),
                      ),
                      AppCard(
                        margin: EdgeInsets.zero,
                        child: Column(
                          children: [
                            TextFormField(
                              controller: _studentIdController,
                              decoration: InputDecoration(
                                labelText: 'Students ID',
                                prefixIcon: const Icon(Icons.badge_outlined),
                              ),
                              readOnly: true,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _studentNameController,
                              decoration: InputDecoration(
                                labelText: 'Student Name',
                                prefixIcon: const Icon(Icons.person_outline),
                              ),
                              readOnly: true,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _uidController,
                              decoration: InputDecoration(
                                labelText: 'UID No',
                                prefixIcon: const Icon(Icons.badge_outlined),
                              ),
                              readOnly: true,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _hostelController,
                              decoration: InputDecoration(
                                labelText: 'Hostel',
                                prefixIcon: const Icon(Icons.apartment_outlined),
                              ),
                              readOnly: true,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _roomController,
                              decoration: InputDecoration(
                                labelText: 'Room No',
                                prefixIcon: const Icon(Icons.meeting_room_outlined),
                              ),
                              readOnly: true,
                            ),
                            const SizedBox(height: 14),
                            GestureDetector(
                              onTap: () => _selectDate(context, _complaintDateController),
                              child: AbsorbPointer(
                                child: TextFormField(
                                  controller: _complaintDateController,
                                  decoration: InputDecoration(
                                    labelText: 'Complaint Date',
                                    prefixIcon: const Icon(Icons.calendar_today_outlined),
                                  ),
                                  validator: (value) =>
                                  value?.isEmpty ?? true ? 'Please enter complaint date' : null,
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            DropdownButtonFormField<String>(
                              decoration: InputDecoration(
                                labelText: 'Complaint Type',
                                prefixIcon: const Icon(Icons.category_outlined),
                              ),
                              value: _selectedComplaintType,
                              onChanged: (newValue) {
                                setState(() {
                                  _selectedComplaintType = newValue;
                                });
                              },
                              items: _complaintTypes
                                  .map<DropdownMenuItem<String>>((type) {
                                return DropdownMenuItem<String>(
                                  value: type['id'].toString(),
                                  child: Text(type['name']),
                                );
                              })
                                  .toList(),
                              validator: (value) =>
                              value == null ? 'Please select complaint type' : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _complaintTitleController,
                              decoration: InputDecoration(
                                labelText: 'Complaint Title',
                                prefixIcon: const Icon(Icons.title_outlined),
                              ),
                              validator: (value) =>
                              value?.isEmpty ?? true ? 'Please enter complaint title' : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _descriptionController,
                              decoration: InputDecoration(
                                labelText: 'Description',
                                prefixIcon: const Icon(Icons.edit_note_outlined),
                              ),
                              maxLines: 5,
                              validator: (value) =>
                              value?.isEmpty ?? true ? 'Please enter description' : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (_isProcessingImage)
                        Container(
                          width: double.infinity,
                          height: 180,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircularProgressIndicator(color: AppColors.primary),
                              SizedBox(height: 12),
                              Text('Processing photo...',
                                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                            ],
                          ),
                        )
                      else if (_image != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox(
                              width: double.infinity,
                              height: 180,
                              child: Image.file(_image!, fit: BoxFit.cover),
                            ),
                          ),
                        ),
                      OutlinedButton.icon(
                        onPressed: _isProcessingImage ? null : _captureImage,
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        label: Text(_isProcessingImage ? 'Processing...' : 'Capture Image'),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: _submitComplaint,
                          icon: const Icon(Icons.send_outlined, size: 18),
                          label: Text('Submit'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
