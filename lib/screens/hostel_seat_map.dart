import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// One `hostel.room` record rendered as a big decorative seat/bed icon.
/// Binary colour, bus-booking style: green = vacant, red = occupied/full.
class _RoomSeat {
  final String roomNo;
  final int availability;

  const _RoomSeat({required this.roomNo, required this.availability});

  bool get isVacant => availability > 0;

  Color get color => isVacant ? AppColors.success : AppColors.danger;

  List<Color> get gradient => isVacant
      ? const [Color(0xFF39C777), Color(0xFF1F9A5A)]
      : const [Color(0xFFF06B57), Color(0xFFD0432F)];
}

/// Standalone "Hostel Seat Map" report — a bus-booking-style visual grid
/// of every room, grouped hostel-wise then floor-wise, with big
/// green/red glossy icons for vacant vs occupied seats.
class HostelSeatMapScreen extends StatefulWidget {
  final OdooClient client;

  const HostelSeatMapScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<HostelSeatMapScreen> createState() => _HostelSeatMapScreenState();
}

class _HostelSeatMapScreenState extends State<HostelSeatMapScreen> {
  late Future<Map<String, Map<String, List<_RoomSeat>>>> _seatMap;

  // Which hostel cards are expanded — collapsed by default so a long
  // list of hostels doesn't turn into an endless scroll.
  final Set<String> _expandedHostels = {};

  @override
  void initState() {
    super.initState();
    _seatMap = _fetchSeatMap();
  }

  void _toggleHostel(String hostel) {
    setState(() {
      if (_expandedHostels.contains(hostel)) {
        _expandedHostels.remove(hostel);
      } else {
        _expandedHostels.add(hostel);
      }
    });
  }

  String _val(dynamic v) {
    if (v == null || v == false) return '';
    if (v is List && v.length > 1) return v[1].toString();
    return v.toString();
  }

  /// Groups `hostel.room` rows into hostel -> floor -> seats. `name` is
  /// the hostel identifier and `floor_no` is the floor, per the confirmed
  /// tree view.
  Future<Map<String, Map<String, List<_RoomSeat>>>> _fetchSeatMap() async {
    try {
      final rows = await widget.client.callKw({
        'model': 'hostel.room',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['room_no', 'not in', ['Temp', 'Temp01', 'Temp1']],
            ['name', '!=', 'RVG EDUCATIONAL FOUNDATION - J B NAGAR'],
          ],
          'fields': ['room_no', 'availability', 'name', 'floor_no'],
          'order': 'name, floor_no, room_no',
          'limit': 2000,
        },
      });

      final grouped = <String, Map<String, List<_RoomSeat>>>{};
      for (final r in rows) {
        final hostel = _val(r['name']).isEmpty ? 'Unspecified Hostel' : _val(r['name']);
        final floor = _val(r['floor_no']).isEmpty ? 'Unspecified Floor' : _val(r['floor_no']);
        final seat = _RoomSeat(
          roomNo: _val(r['room_no']),
          availability: ((r['availability'] ?? 0) as num).toInt(),
        );
        final hostelFloors = grouped.putIfAbsent(hostel, () => {});
        hostelFloors.putIfAbsent(floor, () => []).add(seat);
      }
      return grouped;
    } catch (e) {
      print('Error fetching room seat map: $e');
      rethrow;
    }
  }

  Widget _legendChip(List<Color> gradient, IconData icon, String label, int count) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(color: gradient.first.withOpacity(0.25), blurRadius: 8, offset: const Offset(0, 3)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: gradient, begin: Alignment.topLeft, end: Alignment.bottomRight),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 12, color: Colors.white),
          ),
          const SizedBox(width: 8),
          Text('$label ($count)',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        ],
      ),
    );
  }

  Widget _buildSeatIcon(_RoomSeat seat) {
    return Tooltip(
      message: '${seat.roomNo} — ${seat.isVacant ? '${seat.availability} vacant' : 'Occupied'}',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: seat.gradient,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: seat.color.withOpacity(0.40), blurRadius: 8, offset: const Offset(0, 4)),
              ],
              border: Border.all(color: Colors.white, width: 2),
            ),
            alignment: Alignment.center,
            child: Icon(
              seat.isVacant ? Icons.event_seat : Icons.event_seat,
              size: 26,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            seat.roomNo,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildFloorGroup(String floor, List<_RoomSeat> seats) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.layers_outlined, size: 13, color: AppColors.primaryDark),
                    const SizedBox(width: 5),
                    Text(floor,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [for (final seat in seats) _buildSeatIcon(seat)],
          ),
        ],
      ),
    );
  }

  Widget _buildHostelSection(String hostel, Map<String, List<_RoomSeat>> floors) {
    final allSeats = floors.values.expand((s) => s).toList();
    final vacant = allSeats.where((s) => s.isVacant).length;
    final occupied = allSeats.where((s) => !s.isVacant).length;
    final floorNames = floors.keys.toList()..sort();
    final expanded = _expandedHostels.contains(hostel);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(color: AppColors.primary.withOpacity(0.12), blurRadius: 16, offset: const Offset(0, 8)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _toggleHostel(hostel),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              decoration: const BoxDecoration(gradient: AppColors.headerGradient),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.22),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.apartment, size: 20, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      hostel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white, height: 1.2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 24),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _legendChip(const [Color(0xFF39C777), Color(0xFF1F9A5A)], Icons.check, 'Vacant', vacant),
                _legendChip(const [Color(0xFFF06B57), Color(0xFFD0432F)], Icons.close, 'Occupied', occupied),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final floor in floorNames) _buildFloorGroup(floor, floors[floor]!)],
                    ),
                  )
                : const SizedBox(width: double.infinity, height: 12),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Hostel Seat Map')),
      body: AppScreenBackground(
        child: FutureBuilder<Map<String, Map<String, List<_RoomSeat>>>>(
          future: _seatMap,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const LoadingView();
            } else if (snapshot.hasError) {
              return ErrorView(message: 'Error loading seat map: ${snapshot.error}');
            }

            final data = snapshot.data!;
            if (data.isEmpty) {
              return const EmptyState(message: 'No rooms found', icon: Icons.event_seat_outlined);
            }

            final hostels = data.keys.toList()..sort();
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final hostel in hostels) _buildHostelSection(hostel, data[hostel]!)],
              ),
            );
          },
        ),
      ),
    );
  }
}
