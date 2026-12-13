import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/widgets/app_widgets.dart';

class NoticeScreen extends StatelessWidget {

  final OdooClient client;
  // const ProfileScreen({Key? key}) : super(key: key);
  const NoticeScreen({Key? key, required this.client}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Notice Board'),
      ),
      body: const AppScreenBackground(
        child: Center(
          child: Text('Hello from Notice Screen'),
        ),
      ),
    );
  }
}
