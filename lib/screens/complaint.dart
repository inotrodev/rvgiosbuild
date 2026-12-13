import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/widgets/app_widgets.dart';

class ComplaintScreen extends StatelessWidget {
  //const ComplaintScreen({Key? key}) : super(key: key);
  final OdooClient client; // Accept OdooClient as a parameter

  const ComplaintScreen({Key? key, required this.client}) : super(key: key);
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Complaint'),
      ),
      body: const AppScreenBackground(
        child: Center(
          child: Text('Hello from Complaint Screen'),
        ),
      ),
    );
  }
}
