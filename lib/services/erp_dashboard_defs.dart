import 'package:flutter/material.dart';
import 'package:untitled/services/dashboard_engine.dart';

/// The ERP report dashboards, transcribed from the Odoo `is.dashboard` tile
/// configurations (screenshots supplied by RVG). Conditions use the labels
/// Odoo shows; the engine resolves them to real fields and selection keys.
class ErpDashboards {
  ErpDashboards._();

  // ---- shared conditions --------------------------------------------------

  static const Cond _stateDone = C('state', '=', 'Done');
  static const Cond _stateEligible = C('state', '=', 'Eligible To Apply');
  static const Cond _notLeft = C('state', '!=', 'Left');
  static const Cond _notDraft = C('state', '!=', 'Draft');
  static const Cond _isLeft = C('state', '=', 'Left');

  /// "Live student": Status = Done OR Eligible To Apply.
  static const Cond _live = AnyOf([_stateDone, _stateEligible]);

  static const C _termOct = C('current_term', '=', 'October-2026 To March');
  static const C _termJan = C('current_term', '=', 'January-2027 To March');
  static const C _termSep = C('current_term', '=', 'SEPTEMBER-2026 TO MA');
  static const C _termMay = C('current_term', '=', 'May-2026 To August-2026');
  static const Cond _octOrJan = AnyOf([_termOct, _termJan]);

  static const C _typeNew = C('hostel_admission_type', '=', 'New');
  static const C _typeRenewal = C('hostel_admission_type', '=', 'Renewal');
  static const C _typeExam = C('hostel_admission_type', '=', 'Exam');
  static const C _typeExtension = C('hostel_admission_type', '=', 'Extension');
  static const C _sep26Year = C('Academic Year', '=', 'SEPTEMBER-26 to MARCH');

  // ---- Student Report -----------------------------------------------------

  static final DashSpec studentsReport = DashSpec(
    id: 'students',
    title: 'Student Report',
    subtitle: 'New admission, renewal, exam basis, extension & live students',
    icon: Icons.school_outlined,
    gradient: const [Color(0xFF6366F1), Color(0xFF4338CA)],
    model: 'student.student',
    baseCond: _live,
    headlineLabel: 'Live Students',
    headlineTile: 'Live Student',
    ringTile: 'Live Student',
    ringOfTile: 'All Student',
    ringLabel: 'of all students',
    standardStudentCharts: true,
    tiles: const [
      TileSpec.count('New Admission', Color(0xFFFF4500),
          cond: AllOf([_typeNew, _stateDone]), icon: Icons.person_add_alt_1_outlined),
      TileSpec.count('Renewal', Color(0xFFFFBF00),
          cond: AllOf([_typeRenewal, _stateEligible]), icon: Icons.autorenew_outlined),
      TileSpec.count('Exam Basis', Color(0xFF7FFF00),
          cond: _typeExam, icon: Icons.edit_note_outlined),
      TileSpec.count('Extension', Color(0xFF00BFFF),
          cond: AllOf([_typeExtension, _stateEligible]), icon: Icons.update_outlined),
      TileSpec.count('Live Student', Color(0xFFFF00FF),
          cond: _live, icon: Icons.groups_outlined),
      TileSpec.count('All Student', Color(0xFFFF0040), icon: Icons.people_alt_outlined),
    ],
    trackers: const [
      TrackerSpec('Live students out of all', 'Live Student', 'All Student', Color(0xFF6366F1)),
    ],
  );

  // ---- Current List of Students ------------------------------------------

  static final DashSpec currentList = DashSpec(
    id: 'current',
    title: 'Current List of Students',
    subtitle: 'Live vs left students, OCT 2026 to MAR 2027',
    icon: Icons.list_alt_outlined,
    gradient: const [Color(0xFF14B8A6), Color(0xFF0F766E)],
    model: 'student.student',
    baseCond: AllOf([_notLeft, _notDraft]),
    headlineLabel: 'Live Students',
    headlineTile: 'Live Student',
    ringTile: 'Live Student',
    ringOfTile: 'Total Student',
    ringLabel: 'of students on roll',
    standardStudentCharts: true,
    matrix: true,
    tiles: const [
      // Row 1 — live students
      TileSpec.count('New Admission', Color(0xFF1DE9B6),
          cond: AllOf([_sep26Year, _stateDone, _typeNew]), icon: Icons.person_add_alt_1_outlined),
      TileSpec.count('Renewal Student', Color(0xFF1DE9B6),
          cond: AllOf([_notLeft, _typeRenewal, _notDraft, _octOrJan]),
          icon: Icons.autorenew_outlined),
      TileSpec.count('Extension', Color(0xFF1DE9B6),
          cond: AllOf([_notLeft, _typeExtension]), icon: Icons.update_outlined),
      TileSpec.count('Exam Basis', Color(0xFF1DE9B6),
          cond: AllOf([_typeExam, C('Left Date', 'notset'), _notLeft]),
          icon: Icons.edit_note_outlined),
      TileSpec.combine('Live Student', Color(0xFF1DE9B6),
          ['New Admission', 'Renewal Student', 'Extension', 'Exam Basis']),
      // Row 2 — left students
      TileSpec.count('New Left', Color(0xFFFFAB00),
          cond: AllOf([_isLeft, _typeNew, _termSep]), icon: Icons.logout_outlined),
      TileSpec.count('Renew Left', Color(0xFFFFAB00),
          cond: AllOf([_isLeft, _typeRenewal, _octOrJan]), icon: Icons.logout_outlined),
      TileSpec.count('Extension Left', Color(0xFFFFAB00),
          cond: AllOf([_isLeft, _typeExtension, _termMay]), icon: Icons.logout_outlined),
      TileSpec.count('Exam Basis Left', Color(0xFFFFAB00),
          cond: AllOf([_isLeft, _typeExam, _octOrJan]), icon: Icons.logout_outlined),
      TileSpec.count('Total Left Student', Color(0xFFFFAB00),
          cond: AllOf([_isLeft, AnyOf([_termJan, _termOct, _termSep])]),
          icon: Icons.logout_outlined),
      // Row 3 — totals
      TileSpec.count('Total New Admissions', Color(0xFF10C98F),
          cond: _sep26Year, icon: Icons.person_add_alt_1_outlined),
      TileSpec.count('Total Renewals', Color(0xFF10C98F),
          cond: AllOf([_typeRenewal, _octOrJan]), icon: Icons.autorenew_outlined),
      TileSpec.count('Total Extension', Color(0xFF10C98F),
          cond: AllOf([_typeExtension, _termMay]), icon: Icons.update_outlined),
      TileSpec.count('Total Exam Basis', Color(0xFF10C98F),
          cond: _typeExam, icon: Icons.edit_note_outlined),
      TileSpec.count('Total Student', Color(0xFF10C98F),
          cond: AnyOf([
            _termOct,
            _termJan,
            _termSep,
            AllOf([_notDraft, _typeExtension, _termMay]),
          ]),
          icon: Icons.people_alt_outlined),
    ],
    trackers: const [
      TrackerSpec('Live students out of total on roll', 'Live Student', 'Total Student',
          Color(0xFF14B8A6)),
    ],
  );

  // ---- PCSDC Course -------------------------------------------------------

  static final DashSpec pcsdc = DashSpec(
    id: 'pcsdc',
    title: 'PCSDC Report',
    subtitle: 'PCSDC course completion and certificates',
    icon: Icons.menu_book_outlined,
    gradient: const [Color(0xFF10B981), Color(0xFF047857)],
    model: 'student.student',
    baseCond: _live,
    headlineLabel: 'Live Students',
    headlineTile: 'Total',
    ringTile: 'PCSDC Done',
    ringLabel: 'completed',
    patterns: const ['pcsdc', 'psdc'],
    tiles: const [
      TileSpec.count('PCSDC Done', Color(0xFF66FF00),
          cond: AllOf([C.lit('psdc_completed', '=', 'YES'), _notLeft]),
          icon: Icons.verified_outlined),
      TileSpec.count('PCSDC Update Pending', Color(0xFFD13438),
          cond: AllOf([
            _notLeft,
            AnyOf([
              C.lit('psdc_completed', '=', 'NO'),
              C('psdc_completed', 'notset'),
              C.lit('psdc_completed', '=', 'No'),
            ]),
          ]),
          icon: Icons.hourglass_bottom_outlined),
      TileSpec.count('Total', Color(0xFF00FFFF), cond: _live, icon: Icons.groups_outlined),
    ],
    trackers: const [
      TrackerSpec('PCSDC completion', 'PCSDC Done', 'Total', Color(0xFF10B981)),
    ],
  );

  // ---- LG Video KYC -------------------------------------------------------

  static final DashSpec lgKyc = DashSpec(
    id: 'kyc',
    title: 'LG Video KYC Report',
    subtitle: 'Video KYC done and pending',
    icon: Icons.videocam_outlined,
    gradient: const [Color(0xFFEF4444), Color(0xFFB91C1C)],
    model: 'student.student',
    baseCond: _live,
    headlineLabel: 'Applications for Video KYC',
    headlineTile: 'Total Application For Video KYC',
    ringTile: 'LG KYC Done',
    ringLabel: 'KYC done',
    tiles: const [
      TileSpec.count('LG KYC Done', Color(0xFF7FFF00),
          cond: AllOf([
            C.lit('application_form_no.x_kyc_attachment_id', '!=', false),
            _live,
          ]),
          icon: Icons.verified_user_outlined),
      TileSpec.count('LG KYC PENDING', Color(0xFFFFD700),
          cond: AllOf([
            C.lit('application_form_no.x_kyc_attachment_id', '=', false),
            _live,
          ]),
          icon: Icons.hourglass_bottom_outlined),
      TileSpec.combine('Total Application For Video KYC', Color(0xFF00F0FF),
          ['LG KYC Done', 'LG KYC PENDING'],
          icon: Icons.videocam_outlined),
    ],
    trackers: const [
      TrackerSpec('Video KYC completion', 'LG KYC Done', 'Total Application For Video KYC',
          Color(0xFFEF4444)),
    ],
  );

  // ---- Donor Report -------------------------------------------------------

  static final DashSpec donor = DashSpec(
    id: 'donor',
    title: 'Donor Report',
    subtitle: 'Donor seats, occupancy, categories and gender split',
    icon: Icons.volunteer_activism_outlined,
    gradient: const [Color(0xFFF59E0B), Color(0xFFB45309)],
    model: 'trust.master',
    headlineLabel: 'Total Seats',
    headlineTile: 'Total Seats',
    ringTile: 'Occupied Seats',
    ringLabel: 'occupied',
    tiles: const [
      TileSpec.sum('Total Seats', Color(0xFFFF0000), 'Total Trust Seat',
          model: 'Donor List', icon: Icons.event_seat_outlined),
      TileSpec.count('Occupied Seats', Color(0xFF2BFF00),
          model: 'Donor Allotment Student List', icon: Icons.airline_seat_individual_suite_outlined),
      TileSpec.sum('Vacant Seats', Color(0xFF0066FF), 'Vacant',
          model: 'Donor List', icon: Icons.event_available_outlined),
      TileSpec.sum('Total Donors', Color(0xFFFF0066), 'Total Trust Seats',
          model: 'trust.master', icon: Icons.volunteer_activism_outlined),
    ],
    charts: const [
      ChartSpec('Male / Female Seats', 'Gender',
          model: 'trust.master', measure: 'Total Trust Seats'),
      ChartSpec('Donor Categories', 'Active',
          model: 'trust.master',
          measure: 'Total Trust Seats',
          groupByFallbacks: ['Category', 'Donor Category', 'Donor Type', 'Type']),
    ],
    trackers: const [
      TrackerSpec('Seat occupancy', 'Occupied Seats', 'Total Seats', Color(0xFFF59E0B)),
    ],
  );

  // ---- RVG Membership -----------------------------------------------------

  static const C _isMember = C('x_membership_type', '=', 'Member');
  static const C _isNominee = C('x_membership_type', '=', 'Nominee');
  static const C _isAajeevan = C('category', '=', 'Aajeevan');
  static const Cond _nomineeGroup = AnyOf([_isNominee, _isAajeevan]);

  static final DashSpec membership = DashSpec(
    id: 'membership',
    title: 'RVG Membership Dashboard',
    subtitle: 'Members, nominees and their status',
    icon: Icons.card_membership_outlined,
    gradient: const [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
    model: 'rvg.master',
    modelHints: const ['RVG MASTER', 'rvg.master'],
    headlineLabel: 'Total Members',
    headlineTile: 'Total Member',
    ringTile: 'Total Active Membership',
    ringLabel: 'active',
    tiles: const [
      TileSpec.count('Total Member', Color(0xFFBEF542),
          cond: _isMember, icon: Icons.card_membership_outlined),
      TileSpec.count('Sanrakshak', Color(0xFF5BD6F5),
          cond: AllOf([C('category', '=', 'Sanrakshak'), _isMember]),
          icon: Icons.shield_outlined),
      TileSpec.count('Ashraydata', Color(0xFFD266F5),
          cond: AllOf([C('category', '=', 'Ashraydata'), _isMember]),
          icon: Icons.home_work_outlined),
      TileSpec.count('Sahayak', Color(0xFF40F0E8),
          cond: AllOf([C('category', '=', 'Sahayak'), _isMember]),
          icon: Icons.volunteer_activism_outlined),
      TileSpec.count('Aajeevan', Color(0xFFF56B0A),
          cond: AllOf([_isAajeevan, _isMember]), icon: Icons.all_inclusive_outlined),
      TileSpec.count('Total Active Membership', Color(0xFF64748B),
          cond: AllOf([_isMember, C('x_member_status', '=', 'Active')]),
          icon: Icons.verified_outlined),
      TileSpec.count('Total Nominees', Color(0xFFBEF542),
          cond: _nomineeGroup, icon: Icons.group_add_outlined),
      TileSpec.count('Total Active Nominees', Color(0xFF5BD6F5),
          cond: AllOf([C('x_member_status', '=', 'Active'), _nomineeGroup]),
          icon: Icons.verified_outlined),
      TileSpec.count('Inactive Nominees', Color(0xFFD266F5),
          cond: AllOf([C('x_member_status', '=', 'Inactive'), _nomineeGroup]),
          icon: Icons.person_off_outlined),
      TileSpec.count('Dormant', Color(0xFF40F0E8),
          cond: AllOf([C('x_member_status', '=', 'Dormant'), _nomineeGroup]),
          icon: Icons.bedtime_outlined),
      TileSpec.count('Unknown (Nominees)', Color(0xFFF56B0A),
          cond: AllOf([C('x_member_status', '=', 'Unknown'), _nomineeGroup]),
          icon: Icons.help_outline),
      TileSpec.count('Unknown Membership', Color(0xFF94A3B8),
          cond: AllOf([C('x_member_status', '=', 'Unknown'), _isMember]),
          icon: Icons.help_outline),
    ],
    charts: const [
      ChartSpec('Nominees by Status Sub Type', 'Status Sub Type', cond: _isNominee),
      ChartSpec('Member Info (Category)', 'category', cond: _isMember),
      ChartSpec('Member Status', 'x_member_status', cond: _isMember),
      ChartSpec('Nominee Status', 'x_member_status', cond: _nomineeGroup),
    ],
    trackers: const [
      TrackerSpec('Active members', 'Total Active Membership', 'Total Member', Color(0xFF8B5CF6)),
      TrackerSpec('Active nominees', 'Total Active Nominees', 'Total Nominees', Color(0xFF06B6D4)),
    ],
  );

  // ---- No tile configuration supplied: discovered automatically ---------------

  static final DashSpec blazer = DashSpec(
    id: 'blazer',
    title: 'Blazer Allotment Report',
    subtitle: 'Measurement, issue and alteration progress',
    icon: Icons.checkroom_outlined,
    gradient: const [Color(0xFFEC4899), Color(0xFFBE185D)],
    model: 'student.student',
    headlineLabel: 'Students',
    patterns: const ['blazer'],
  );

  static final DashSpec alumni = DashSpec(
    id: 'alumni',
    title: 'Alumni Membership Report',
    subtitle: 'Alumni and membership status of students',
    icon: Icons.workspace_premium_outlined,
    gradient: const [Color(0xFF0EA5E9), Color(0xFF0369A1)],
    model: 'student.student',
    headlineLabel: 'Students',
    patterns: const ['alumni', 'member'],
  );
}
