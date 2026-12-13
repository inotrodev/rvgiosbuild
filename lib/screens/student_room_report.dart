import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/hostel_seat_map.dart';
import 'package:untitled/screens/management_record_list.dart';
import 'package:untitled/screens/room_management.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// "Students Room Report" — mirrors the Odoo `is.dashboard` view of the
/// same name under Reports: room allocation, vacancy and movement stats.
///
/// Field schemas for `hostel.room` and `hostel.student` aren't fully known
/// here, so each tile's domain is exactly what was read off the Odoo tile
/// configs, and tapping through uses [GenericRecordList] (id +
/// display_name only) rather than guessing list columns.
class StudentRoomReportScreen extends StatefulWidget {
  final OdooClient client;

  const StudentRoomReportScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<StudentRoomReportScreen> createState() => _StudentRoomReportScreenState();
}

class _Tile {
  final String title;
  final String model;
  final List<dynamic> domain;
  final IconData icon;
  final Color color;

  const _Tile({
    required this.title,
    required this.model,
    required this.domain,
    required this.icon,
    required this.color,
  });
}

class _StudentRoomReportScreenState extends State<StudentRoomReportScreen> {
  // Room Alloted — hostel.student, no filter, per your confirmation.
  static const List<dynamic> _roomAllotedDomain = [];

  // Vacant Seats — hostel.room, excluding placeholder/temp room rows.
  // `name` is the hostel identifier on hostel.room (confirmed).
  static const List<dynamic> _vacantSeatsDomain = [
    ['availability', '>', 0],
    ['room_no', 'not in', ['Temp', 'Temp01', 'Temp1']],
    ['name', '!=', 'RVG EDUCATIONAL FOUNDATION - J B NAGAR'],
  ];

  // Moving Student — model is actually `student.student` (confirmed),
  // not `hostel.student` — that mismatch is what threw the earlier
  // "Invalid field 'state'" error, since `state` genuinely doesn't exist
  // on hostel.student but does on student.student.
  static const List<dynamic> _movingStudentDomain = [
    ['state', '=', 'done'],
    ['student_sub_admission_type', '=', 1810],
  ];

  static const List<_Tile> _tiles = [
    _Tile(
      title: 'Room Alloted',
      model: 'hostel.student',
      domain: _roomAllotedDomain,
      icon: Icons.meeting_room_outlined,
      color: Color(0xFFF5A623),
    ),
    _Tile(
      title: 'Vacant Seats',
      model: 'hostel.room',
      domain: _vacantSeatsDomain,
      icon: Icons.event_seat_outlined,
      color: Color(0xFF8BC34A),
    ),
    _Tile(
      title: 'Moving Student',
      model: 'student.student',
      domain: _movingStudentDomain,
      icon: Icons.directions_walk_outlined,
      color: Color(0xFF2196F3),
    ),
  ];

  late Future<List<int>> _counts;

  @override
  void initState() {
    super.initState();
    _counts = _fetchAllCounts();
  }

  Future<int> _fetchCount(String model, List<dynamic> domain) async {
    final result = await widget.client.callKw({
      'model': model,
      'method': 'search_count',
      'args': [domain],
      'kwargs': {},
    });
    return result as int;
  }

  Future<List<int>> _fetchAllCounts() async {
    try {
      return await Future.wait(_tiles.map((t) => _fetchCount(t.model, t.domain)));
    } catch (e) {
      print('Error fetching student room report counts: $e');
      rethrow;
    }
  }

  /// Opens the tile's records as a searchable list showing real columns
  /// (name, code, hostel, room, ...) instead of a bare display name.
  void _openList(_Tile tile) {
    Widget screen;
    switch (tile.model) {
      case 'hostel.room':
        screen = ManagementRecordList(
          client: widget.client,
          title: tile.title,
          model: tile.model,
          domain: tile.domain,
          fields: const ['room_no', 'name', 'floor_no', 'availability'],
          order: 'name, floor_no, room_no',
          titleOf: (r) => 'Room ${odooText(r['room_no'])}',
          rowsOf: (r) => [
            RecordRow(Icons.apartment_outlined, 'Hostel', odooText(r['name'])),
            RecordRow(Icons.layers_outlined, 'Floor', odooText(r['floor_no'])),
            RecordRow(Icons.event_seat_outlined, 'Vacant Seats', '${r['availability'] ?? 0}'),
          ],
        );
        break;
      case 'student.student':
        screen = ManagementRecordList(
          client: widget.client,
          title: tile.title,
          model: tile.model,
          domain: tile.domain,
          fields: const [
            'student_name',
            'student_code',
            'hostel_name',
            'room_no',
            'student_mobile_no'
          ],
          titleOf: (r) => odooText(r['student_name']),
          rowsOf: (r) => [
            RecordRow(Icons.badge_outlined, 'Code', odooText(r['student_code'])),
            RecordRow(Icons.apartment_outlined, 'Hostel', odooText(r['hostel_name'])),
            RecordRow(Icons.meeting_room_outlined, 'Room', odooText(r['room_no'])),
            RecordRow(Icons.phone_outlined, 'Mobile', odooText(r['student_mobile_no'])),
          ],
        );
        break;
      default: // hostel.student
        screen = ManagementRecordList(
          client: widget.client,
          title: tile.title,
          model: tile.model,
          domain: tile.domain,
          fields: const ['display_name', 'student_code', 'hostel_info_id', 'room_id'],
          titleOf: (r) => odooText(r['display_name']),
          rowsOf: (r) => [
            RecordRow(Icons.badge_outlined, 'Code', odooText(r['student_code'])),
            RecordRow(Icons.apartment_outlined, 'Hostel', odooText(r['hostel_info_id'])),
            RecordRow(Icons.meeting_room_outlined, 'Room', odooText(r['room_id'])),
          ],
        );
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Widget _buildTile(_Tile tile, int count) {
    return InkWell(
      onTap: () => _openList(tile),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [tile.color, tile.color.withOpacity(0.78)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(color: tile.color.withOpacity(0.32), blurRadius: 10, offset: const Offset(0, 6)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.22), shape: BoxShape.circle),
              child: Icon(tile.icon, color: Colors.white, size: 16),
            ),
            const SizedBox(height: 10),
            Text(
              tile.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, height: 1.15),
            ),
            const SizedBox(height: 8),
            Text('$count',
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
          ],
        ),
      ),
    );
  }

  /// Donut chart of Room Alloted vs Vacant Seats — "how full is the
  /// hostel" at a glance, with the occupancy % overlaid in the center.
  Widget _buildOccupancyCard(int alloted, int vacant) {
    final total = alloted + vacant;
    final occupancyPct = total == 0 ? 0.0 : (alloted / total * 100);
    const allotedColor = Color(0xFFF5A623);
    const vacantColor = Color(0xFF8BC34A);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: AppColors.primary.withOpacity(0.10), blurRadius: 12, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.donut_large_outlined, size: 18, color: AppColors.primaryDark),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Hostel Occupancy',
                  style: TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (total == 0)
            const EmptyState(
                message: 'No room data available yet', icon: Icons.meeting_room_outlined)
          else
            Row(
              children: [
                SizedBox(
                  width: 130,
                  height: 130,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      PieChart(
                        PieChartData(
                          sectionsSpace: 2,
                          centerSpaceRadius: 42,
                          sections: [
                            PieChartSectionData(
                              value: alloted.toDouble(),
                              color: allotedColor,
                              radius: 22,
                              showTitle: false,
                            ),
                            PieChartSectionData(
                              value: vacant.toDouble(),
                              color: vacantColor,
                              radius: 22,
                              showTitle: false,
                            ),
                          ],
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('${occupancyPct.round()}%',
                              style: const TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                          const Text('Full',
                              style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _occupancyLegendRow(allotedColor, 'Filled (Room Alloted)', alloted),
                      const SizedBox(height: 10),
                      _occupancyLegendRow(vacantColor, 'Vacant Seats', vacant),
                      const SizedBox(height: 10),
                      _occupancyLegendRow(AppColors.textSecondary, 'Total Capacity', total),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _occupancyLegendRow(Color color, String label, int count) {
    return Row(
      children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ),
        Text('$count',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
      ],
    );
  }

  /// Decorative link card that opens the standalone [HostelSeatMapScreen]
  /// report (big green/red seat icons, hostel-wise), instead of embedding
  /// the full seat map inline on this dashboard.
  Widget _buildSeatMapLinkCard() {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => HostelSeatMapScreen(client: widget.client)),
        );
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: AppColors.headerGradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: AppColors.primary.withOpacity(0.30), blurRadius: 14, offset: const Offset(0, 8)),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.22),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.event_seat, size: 26, color: Colors.white),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hostel Seat Map',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white)),
                  SizedBox(height: 4),
                  Text('Vacant vs occupied seats, hostel-wise, floor-wise',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white70)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.white, size: 26),
          ],
        ),
      ),
    );
  }

  /// Link to the floor-wise report / layout / drag-and-drop room mover.
  Widget _buildRoomManagementLinkCard() {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => RoomManagementScreen(client: widget.client)),
        );
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF3E5A78), Color(0xFF14304D)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: AppColors.navy.withOpacity(0.30), blurRadius: 14, offset: const Offset(0, 8)),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.22),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.swap_horiz_rounded, size: 26, color: Colors.white),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Room Management',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white)),
                  SizedBox(height: 4),
                  Text('Floor-wise report & layout, drag students between rooms',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white70)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: Colors.white, size: 26),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Students Room Report')),
      body: AppScreenBackground(
        child: FutureBuilder<List<int>>(
          future: _counts,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error: ${snapshot.error}');
            }

            final counts = snapshot.data!;
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: const BoxDecoration(
                          gradient: AppColors.adminGradient,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.meeting_room_outlined, size: 14, color: Colors.white),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Students Room Report',
                          style: TextStyle(
                              fontSize: 16.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    childAspectRatio: 1.02,
                    children: List.generate(
                      _tiles.length,
                      (i) => _buildTile(_tiles[i], counts[i]),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildOccupancyCard(counts[0], counts[1]),
                  const SizedBox(height: 20),
                  _buildSeatMapLinkCard(),
                  const SizedBox(height: 14),
                  _buildRoomManagementLinkCard(),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
