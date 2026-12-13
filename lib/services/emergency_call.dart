import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Hostel warden / emergency contact number. Update here if the contact
/// ever changes — every "Emergency Alert" entry point in the app calls
/// through this one place.
const String emergencyContactNumber = '+919820385489';

/// Emergency contact numbers listed in the Management module.
const List<String> managementEmergencyNumbers = [
  '8655752551',
  '8655752552',
  '8655752553',
];

/// Opens the phone dialer pre-filled with [number] (does not auto-dial —
/// the user still has to tap call). Shows a snackbar if the device can't
/// launch a dialer at all.
Future<void> dialNumber(BuildContext context, String number) async {
  final uri = Uri(scheme: 'tel', path: number);
  final launched = await launchUrl(uri);
  if (!launched && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open the dialer. Call $number directly.')),
    );
  }
}

/// Dials the single hostel warden number ([emergencyContactNumber]).
Future<void> callEmergencyNumber(BuildContext context) =>
    dialNumber(context, emergencyContactNumber);
