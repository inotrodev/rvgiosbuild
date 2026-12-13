import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/session_helper.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

class LeaveFormScreen extends StatefulWidget {
  final OdooClient client; // Accept OdooClient as a parameter

  const LeaveFormScreen({Key? key, required this.client}) : super(key: key);

  @override
  _LeaveFormScreenState createState() => _LeaveFormScreenState();
}

class _LeaveFormScreenState extends State<LeaveFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _studentIdController = TextEditingController();
  final TextEditingController _studentNameController = TextEditingController();
  final TextEditingController _uidController = TextEditingController();
  final TextEditingController _hostelController = TextEditingController();
  final TextEditingController _roomController = TextEditingController();
  final TextEditingController _currentDateController = TextEditingController();
  final TextEditingController _emergencyContactController = TextEditingController();
  final TextEditingController _fromDateController = TextEditingController();
  final TextEditingController _toDateController = TextEditingController();
  final TextEditingController _purposeController = TextEditingController();
  final TextEditingController _locationDetailsController = TextEditingController();

  String? _selectedLeaveTypeId; // Track selected leave type ID
  bool _isLoading = false; // Loading state variable

  // Define static leave types
  final List<Map<String, dynamic>> leaveTypes = [
    {'id': '1798', 'name': 'Family Leave'},
    {'id': '1799', 'name': 'Study Leave'},
    {'id': '1801', 'name': 'Audit Leave'},
    {'id': '1816', 'name': 'Exam Leave'},
    {'id': '1819', 'name': 'Medical Leave'},
    {'id': '1820', 'name': 'Personal Leave'},
  ];

  @override
  void initState() {
    super.initState();
    _currentDateController.text = DateTime.now().toString().split(' ')[0]; // Set current date
    _setStudentDetails(); // Call the method to set student details
  }

  /// Odoo many2one/selection fields come back as `[id, name]`; empty
  /// ones come back as `false`.
  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  /// Matches `hostel.student` via `student_id = <student.student id>`,
  /// where the `student.student` id is [SessionHelper.getStudentId] —
  /// resolved at login (`student.student` where `user_id = <res.users
  /// id>`) and confirmed working end-to-end. (`self.env.uid` in the
  /// backend's own `_employee_get_id` default turned out not to
  /// translate directly here — matching on the raw logged-in user id
  /// found nothing.) `hostel.student` has no `student_name`/
  /// `hostel_name`/`room_no` fields of its own — Student Name uses
  /// Odoo's built-in `display_name`, Hostel/Room use the real many2one
  /// fields (`hostel_info_id`/`room_id`).
  Future<void> _setStudentDetails() async {
    try {
      final studentID = await SessionHelper.getStudentId();
      if (studentID == null) return;

      final response = await widget.client.callKw({
        'model': 'hostel.student',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['student_id', '=', studentID]
          ],
          'fields': ['id', 'display_name', 'student_code', 'hostel_info_id', 'room_id'],
          'limit': 1,
        },
      });

      if (response.isNotEmpty) {
        final student = response[0];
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error fetching student details: $e')),
        );
      }
    }
  }

  Future<void> _submitForm() async {
    if (_formKey.currentState?.validate() ?? false) {
      setState(() {
        _isLoading = true; // Start showing loader
      });

      try {
        // Prepare data for creating a new record
        Map<String, dynamic> data = {
          'hostel_user': _studentIdController.text,
          'current_date': _currentDateController.text,
          'contact_no': _emergencyContactController.text,
          'leave_type': _selectedLeaveTypeId,
          'from_date': _fromDateController.text,
          'to_date': _toDateController.text,
          'description': _purposeController.text,
          'state': 'Approved'
        };

        // Make the RPC call to create a new leave request
        final response = await widget.client.callKw({
          'model': 'student.leave',
          'method': 'create',
          'args': [data],
          'kwargs': {},
        });

        // Extract the ID of the created record from response
        int recordId = response;

        // Now call apply_leave method with the record ID
        final applyLeaveResponse = await widget.client.callKw({
          'model': 'student.leave',
          'method': 'apply_leave_app',
          'args': [[], recordId], // Pass the record ID as a list
          'kwargs': {},
        });

        if (mounted) {
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            barrierColor: Colors.black54,
            builder: (_) => const CelebrationDialog(
              title: 'Leave Added Successfully!',
              message: 'Your leave request has been submitted.',
            ),
          );
        }

        if (mounted) Navigator.pop(context, true);
      } catch (e) {
        print('Error creating leave request: $e');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error creating leave request: $e')),
        );
      } finally {
        setState(() {
          _isLoading = false; // Stop showing loader
        });
      }
    }
  }

  @override
  void dispose() {
    _studentIdController.dispose();
    _studentNameController.dispose();
    _uidController.dispose();
    _hostelController.dispose();
    _roomController.dispose();
    _currentDateController.dispose();
    _emergencyContactController.dispose();
    _fromDateController.dispose();
    _toDateController.dispose();
    _purposeController.dispose();
    _locationDetailsController.dispose();
    super.dispose();
  }

  /// [firstSelectableDate] restricts how far back the picker allows —
  /// used to keep "From Date" from ever being today or earlier (leave
  /// must be planned ahead, not applied for same-day).
  Future<void> _selectDate(
    BuildContext context,
    TextEditingController controller, {
    DateTime? firstSelectableDate,
  }) async {
    final first = firstSelectableDate ?? DateTime(2000);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: first,
      firstDate: first,
      lastDate: DateTime(2101),
    );
    if (picked != null) {
      setState(() {
        controller.text = picked.toString().split(' ')[0];
      });
    }
  }

  /// The earliest date selectable as "From Date" — tomorrow, so today
  /// itself is never a valid choice.
  DateTime get _earliestFromDate {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
  }

  /// "To Date" can't be before whatever "From Date" is currently set to
  /// (falling back to the same earliest-tomorrow rule if none picked yet).
  DateTime get _earliestToDate {
    final from = DateTime.tryParse(_fromDateController.text);
    return from ?? _earliestFromDate;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Add Leave Request'),
      ),
      body: AppScreenBackground(
        child: _isLoading
            ? const LoadingView(label: 'Submitting request...')
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppSectionBanner(
                        title: 'Leave Request Details',
                        icon: Icons.assignment_outlined,
                        margin: EdgeInsets.only(bottom: 16),
                      ),
                      AppCard(
                        margin: EdgeInsets.zero,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextFormField(
                              controller: _studentIdController,
                              decoration: InputDecoration(
                                labelText: 'Student ID',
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
                              controller: _currentDateController,
                              decoration: InputDecoration(
                                labelText: 'Current Date',
                                prefixIcon: const Icon(Icons.today_outlined),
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
                            TextFormField(
                              controller: _emergencyContactController,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                labelText: 'Emergency Contact No. *',
                                prefixIcon: const Icon(Icons.phone_outlined),
                              ),
                              validator: (value) =>
                              (value == null || value.trim().isEmpty) ? 'Please enter emergency contact number' : null,
                            ),
                            const SizedBox(height: 14),
                            DropdownButtonFormField<String>(
                              value: _selectedLeaveTypeId,
                              items: leaveTypes.map((leaveType) {
                                return DropdownMenuItem<String>(
                                  value: leaveType['id'],
                                  child: Text(leaveType['name']),
                                );
                              }).toList(),
                              onChanged: (value) {
                                setState(() {
                                  _selectedLeaveTypeId = value;
                                });
                              },
                              decoration: InputDecoration(
                                labelText: 'Leave Type *',
                                prefixIcon: const Icon(Icons.category_outlined),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Please select leave type';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _fromDateController,
                              decoration: InputDecoration(
                                labelText: 'From Date *',
                                helperText: 'Must be a future date, not today',
                                prefixIcon: const Icon(Icons.calendar_today_outlined),
                              ),
                              readOnly: true,
                              onTap: () => _selectDate(
                                context,
                                _fromDateController,
                                firstSelectableDate: _earliestFromDate,
                              ),
                              validator: (value) =>
                                  (value == null || value.isEmpty) ? 'Please select from date' : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _toDateController,
                              decoration: InputDecoration(
                                labelText: 'To Date *',
                                prefixIcon: const Icon(Icons.event_outlined),
                              ),
                              readOnly: true,
                              onTap: () => _selectDate(
                                context,
                                _toDateController,
                                firstSelectableDate: _earliestToDate,
                              ),
                              validator: (value) =>
                                  (value == null || value.isEmpty) ? 'Please select to date' : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _purposeController,
                              decoration: InputDecoration(
                                labelText: 'Purpose',
                                prefixIcon: const Icon(Icons.edit_note_outlined),
                              ),
                              validator: (value) =>
                              value!.isEmpty ? 'Please enter purpose' : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _locationDetailsController,
                              decoration: InputDecoration(
                                labelText: 'Location Details',
                                prefixIcon: const Icon(Icons.location_on_outlined),
                              ),
                              validator: (value) =>
                              value!.isEmpty ? 'Please enter location details' : null,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: _submitForm,
                          icon: const Icon(Icons.send_outlined, size: 18),
                          label: const Text('Submit Leave Request'),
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
