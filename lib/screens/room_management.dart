import 'dart:async';
import 'package:flutter/material.dart';
import 'package:odoo_rpc/odoo_rpc.dart';
import 'package:untitled/screens/management_record_list.dart';
import 'package:untitled/screens/management_widgets.dart';
import 'package:untitled/services/odoo_format.dart';
import 'package:untitled/theme/app_colors.dart';
import 'package:untitled/widgets/app_widgets.dart';

/// One `hostel.room` row plus the students currently allotted to it.
class _Room {
  final int id;
  final String hostel;
  final String floor;
  final String roomNo;
  final int availability;
  final List<_Occupant> occupants = [];

  _Room({
    required this.id,
    required this.hostel,
    required this.floor,
    required this.roomNo,
    required this.availability,
  });

  bool get isFull => availability <= 0;
}

/// One `hostel.student` allotment — what gets dragged between rooms.
class _Occupant {
  final int recordId;
  final String name;
  final String code;
  final int roomId;

  const _Occupant({
    required this.recordId,
    required this.name,
    required this.code,
    required this.roomId,
  });
}

/// Management "Room Report & Room Management":
///  * Floor Report — hostel-wise, floor-wise room / student / vacancy
///    figures; every figure and floor is tappable.
///  * Floor Layout — the rooms of one floor laid out as cards with the
///    students inside them. Long-press a student and drag the chip onto
///    another room to move them (tap a student for a "Move to…" list as an
///    alternative to dragging).
///
/// A move writes the student's allotment (`hostel.student.room_id`) after an
/// explicit confirmation. Moves are limited to rooms in the same hostel
/// that still have a vacant seat.
class RoomManagementScreen extends StatefulWidget {
  final OdooClient client;

  const RoomManagementScreen({Key? key, required this.client}) : super(key: key);

  @override
  State<RoomManagementScreen> createState() => _RoomManagementScreenState();
}

class _RoomManagementScreenState extends State<RoomManagementScreen>
    with SingleTickerProviderStateMixin {
  static const List<dynamic> _roomDomain = [
    ['room_no', 'not in', ['Temp', 'Temp01', 'Temp1']],
    ['name', '!=', 'RVG EDUCATIONAL FOUNDATION - J B NAGAR'],
  ];

  late final TabController _tabs;
  final ScrollController _layoutScroll = ScrollController();

  bool _loading = true;
  Object? _error;
  bool _moving = false;

  Map<int, _Room> _rooms = {};
  List<String> _hostels = [];
  String? _hostel;
  String? _floor;

  // Auto-scroll while a student chip is being dragged near the screen edge.
  Timer? _autoScrollTimer;
  double _dragY = 0;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _tabs.dispose();
    _layoutScroll.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // DATA
  // ---------------------------------------------------------------------

  Future<void> _loadData() async {
    try {
      final roomRows = await widget.client.callKw({
        'model': 'hostel.room',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': _roomDomain,
          'fields': ['room_no', 'availability', 'name', 'floor_no'],
          'order': 'name, floor_no, room_no',
          'limit': 3000,
        },
      });

      final rooms = <int, _Room>{};
      for (final r in roomRows as List) {
        final id = r['id'] as int;
        rooms[id] = _Room(
          id: id,
          hostel: odooText(r['name'], fallback: 'Unspecified Hostel'),
          floor: odooText(r['floor_no'], fallback: 'Unspecified Floor'),
          roomNo: odooText(r['room_no'], fallback: '#$id'),
          availability: ((r['availability'] ?? 0) as num).toInt(),
        );
      }

      final studentRows = await widget.client.callKw({
        'model': 'hostel.student',
        'method': 'search_read',
        'args': [],
        'kwargs': {
          'domain': [
            ['room_id', '!=', false]
          ],
          'fields': ['display_name', 'student_code', 'room_id'],
          'limit': 6000,
        },
      });

      for (final s in studentRows as List) {
        final roomId = odooId(s['room_id']);
        final room = roomId == null ? null : rooms[roomId];
        if (room == null) continue;
        room.occupants.add(_Occupant(
          recordId: s['id'] as int,
          name: odooText(s['display_name'], fallback: 'Student #${s['id']}'),
          code: odooText(s['student_code']),
          roomId: roomId!,
        ));
      }

      final hostels = rooms.values.map((r) => r.hostel).toSet().toList()..sort();
      if (!mounted) return;
      setState(() {
        _rooms = rooms;
        _hostels = hostels;
        if (_hostel == null || !hostels.contains(_hostel)) {
          _hostel = hostels.isEmpty ? null : hostels.first;
          _floor = null;
        }
        _floor = _floorsOf(_hostel).contains(_floor) ? _floor : null;
        _floor ??= _floorsOf(_hostel).isEmpty ? null : _floorsOf(_hostel).first;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      print('Error loading room management data: $e');
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  // ---------------------------------------------------------------------
  // HELPERS
  // ---------------------------------------------------------------------

  int _numberIn(String s) {
    final m = RegExp(r'\d+').firstMatch(s);
    return m == null ? 100000 : int.parse(m.group(0)!);
  }

  int _floorRank(String floor) {
    final l = floor.toLowerCase();
    if (l.contains('ground') || l == 'g') return 0;
    final m = RegExp(r'\d+').firstMatch(l);
    return m == null ? 100000 : int.parse(m.group(0)!);
  }

  List<_Room> _roomsOf(String? hostel) =>
      _rooms.values.where((r) => r.hostel == hostel).toList();

  List<String> _floorsOf(String? hostel) {
    final floors = _roomsOf(hostel).map((r) => r.floor).toSet().toList();
    floors.sort((a, b) {
      final c = _floorRank(a).compareTo(_floorRank(b));
      return c != 0 ? c : a.compareTo(b);
    });
    return floors;
  }

  List<_Room> _roomsOnFloor(String? hostel, String? floor) {
    final list = _roomsOf(hostel).where((r) => r.floor == floor).toList();
    list.sort((a, b) {
      final c = _numberIn(a.roomNo).compareTo(_numberIn(b.roomNo));
      return c != 0 ? c : a.roomNo.compareTo(b.roomNo);
    });
    return list;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // ---------------------------------------------------------------------
  // MOVING A STUDENT
  // ---------------------------------------------------------------------

  /// Returns why [occ] can't be moved into [target], or null when it can.
  String? _moveProblem(_Occupant occ, _Room target) {
    final from = _rooms[occ.roomId];
    if (target.id == occ.roomId) return 'Already in Room ${target.roomNo}.';
    if (from != null && from.hostel != target.hostel) {
      return 'Students can only be moved within the same hostel.';
    }
    if (target.isFull) return 'Room ${target.roomNo} is full — no vacant seat.';
    return null;
  }

  Future<void> _confirmAndMove(_Occupant occ, _Room target) async {
    if (_moving) return;
    final problem = _moveProblem(occ, target);
    if (problem != null) {
      _snack(problem);
      return;
    }

    final from = _rooms[occ.roomId];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Move student?', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          '${occ.name}${occ.code.isEmpty ? '' : ' (${occ.code})'}\n\n'
          'From: Room ${from?.roomNo ?? '-'}${from == null ? '' : ' · ${from.floor}'}\n'
          'To:   Room ${target.roomNo} · ${target.floor}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Move')),
        ],
      ),
    );
    if (ok != true) return;

    setState(() => _moving = true);
    try {
      await widget.client.callKw({
        'model': 'hostel.student',
        'method': 'write',
        'args': [
          [occ.recordId],
          {'room_id': target.id},
        ],
        'kwargs': {},
      });
      await _loadData();
      _snack('${occ.name} moved to Room ${target.roomNo}.');
    } catch (e) {
      _snack('Could not move student: ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  void _showOccupantSheet(_Occupant occ) {
    final from = _rooms[occ.roomId];
    final targets = _roomsOf(from?.hostel).where((r) => !r.isFull && r.id != occ.roomId).toList()
      ..sort((a, b) {
        final c = _floorRank(a.floor).compareTo(_floorRank(b.floor));
        if (c != 0) return c;
        return _numberIn(a.roomNo).compareTo(_numberIn(b.roomNo));
      });

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (_, controller) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(occ.name,
                      style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(
                    '${occ.code.isEmpty ? '' : '${occ.code} · '}Room ${from?.roomNo ?? '-'}'
                    '${from == null ? '' : ' · ${from.floor}'}',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  const Text('Move to a vacant room',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary)),
                ],
              ),
            ),
            Expanded(
              child: targets.isEmpty
                  ? const EmptyState(
                      message: 'No vacant rooms in this hostel', icon: Icons.bed_outlined)
                  : ListView.builder(
                      controller: controller,
                      itemCount: targets.length,
                      itemBuilder: (_, i) {
                        final t = targets[i];
                        return ListTile(
                          leading: const Icon(Icons.meeting_room_outlined,
                              color: AppColors.primaryDark),
                          title: Text('Room ${t.roomNo}',
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${t.floor} · ${t.availability} vacant'),
                          onTap: () {
                            Navigator.pop(ctx);
                            _confirmAndMove(occ, t);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // DRAG AUTO-SCROLL
  // ---------------------------------------------------------------------

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!_layoutScroll.hasClients) return;
      final height = MediaQuery.of(context).size.height;
      final pos = _layoutScroll.position;
      double delta = 0;
      if (_dragY < 230) {
        delta = -12;
      } else if (_dragY > height - 110) {
        delta = 12;
      }
      if (delta == 0) return;
      final target = (pos.pixels + delta).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if (target != pos.pixels) _layoutScroll.jumpTo(target);
    });
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  // ---------------------------------------------------------------------
  // DRILL-DOWN LISTS
  // ---------------------------------------------------------------------

  void _openRoomList(String title, List<dynamic> extra) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManagementRecordList(
          client: widget.client,
          title: title,
          model: 'hostel.room',
          domain: [..._roomDomain, ['name', '=', _hostel], ...extra],
          fields: const ['room_no', 'name', 'floor_no', 'availability'],
          order: 'floor_no, room_no',
          titleOf: (r) => 'Room ${odooText(r['room_no'])}',
          rowsOf: (r) => [
            RecordRow(Icons.apartment_outlined, 'Hostel', odooText(r['name'])),
            RecordRow(Icons.layers_outlined, 'Floor', odooText(r['floor_no'])),
            RecordRow(Icons.event_seat_outlined, 'Vacant Seats', '${r['availability'] ?? 0}'),
          ],
        ),
      ),
    );
  }

  void _openStudentList(String title, List<dynamic> extra) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ManagementRecordList(
          client: widget.client,
          title: title,
          model: 'hostel.student',
          domain: [
            ['room_id.name', '=', _hostel],
            ...extra,
          ],
          fields: const ['display_name', 'student_code', 'room_id', 'hostel_info_id'],
          order: 'room_id, id',
          titleOf: (r) => odooText(r['display_name']),
          rowsOf: (r) => [
            RecordRow(Icons.badge_outlined, 'Code', odooText(r['student_code'])),
            RecordRow(Icons.apartment_outlined, 'Hostel', odooText(r['hostel_info_id'])),
            RecordRow(Icons.meeting_room_outlined, 'Room', odooText(r['room_id'])),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Room Management'),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'Floor Report'),
            Tab(text: 'Floor Layout'),
          ],
        ),
      ),
      body: AppScreenBackground(
        child: _loading
            ? const LoadingView(label: 'Loading rooms...')
            : _error != null
                ? ErrorView(message: 'Error: ${friendlyError(_error)}')
                : _hostels.isEmpty
                    ? const EmptyState(message: 'No rooms found', icon: Icons.meeting_room_outlined)
                    : Column(
                        children: [
                          _buildHostelChips(),
                          if (_moving) const LinearProgressIndicator(minHeight: 3),
                          Expanded(
                            child: TabBarView(
                              controller: _tabs,
                              // Dragging must not be hijacked by tab swiping.
                              physics: const NeverScrollableScrollPhysics(),
                              children: [_buildReportTab(), _buildLayoutTab()],
                            ),
                          ),
                        ],
                      ),
      ),
    );
  }

  Widget _buildHostelChips() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final h in _hostels)
              AppFilterChip(
                label: h,
                selected: h == _hostel,
                color: AppColors.primary,
                onTap: () => setState(() {
                  _hostel = h;
                  final floors = _floorsOf(h);
                  _floor = floors.isEmpty ? null : floors.first;
                }),
              ),
          ],
        ),
      ),
    );
  }

  // ---- Floor Report -----------------------------------------------------

  Widget _buildReportTab() {
    final rooms = _roomsOf(_hostel);
    final students = rooms.fold<int>(0, (s, r) => s + r.occupants.length);
    final vacant = rooms.fold<int>(0, (s, r) => s + (r.availability > 0 ? r.availability : 0));
    final fullRooms = rooms.where((r) => r.isFull).length;
    final floors = _floorsOf(_hostel);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        DashGrid(
          children: [
            DashTile(
              title: 'Rooms',
              value: '${rooms.length}',
              icon: Icons.meeting_room_outlined,
              color: const Color(0xFF3B82F6),
              onTap: () => _openRoomList('Rooms · $_hostel', const []),
            ),
            DashTile(
              title: 'Students',
              value: '$students',
              icon: Icons.people_outline,
              color: const Color(0xFFF59E0B),
              onTap: () => _openStudentList('Students · $_hostel', const []),
            ),
            DashTile(
              title: 'Vacant Seats',
              value: '$vacant',
              icon: Icons.event_seat_outlined,
              color: const Color(0xFF10B981),
              onTap: () => _openRoomList('Rooms with Vacancy · $_hostel', const [
                ['availability', '>', 0]
              ]),
            ),
            DashTile(
              title: 'Full Rooms',
              value: '$fullRooms',
              icon: Icons.block_outlined,
              color: const Color(0xFFEF4444),
              onTap: () => _openRoomList('Full Rooms · $_hostel', const [
                ['availability', '<=', 0]
              ]),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const Text('Floor-wise Report',
            style: TextStyle(
                fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
        const SizedBox(height: 4),
        const Text('Tap a floor to see its room layout',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const SizedBox(height: 6),
        for (final floor in floors) _buildFloorRow(floor),
      ],
    );
  }

  Widget _buildFloorRow(String floor) {
    final rooms = _roomsOnFloor(_hostel, floor);
    final students = rooms.fold<int>(0, (s, r) => s + r.occupants.length);
    final vacant = rooms.fold<int>(0, (s, r) => s + (r.availability > 0 ? r.availability : 0));
    final full = rooms.where((r) => r.isFull).length;

    return AppCard(
      margin: const EdgeInsets.only(top: 10),
      onTap: () {
        setState(() => _floor = floor);
        _tabs.animateTo(1);
      },
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.layers_outlined, color: AppColors.primaryDark, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(floor,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                const SizedBox(height: 6),
                Wrap(
                  children: [
                    AppTag(
                        label: '${rooms.length} rooms',
                        icon: Icons.meeting_room_outlined,
                        color: AppColors.info),
                    AppTag(
                        label: '$students students',
                        icon: Icons.people_outline,
                        color: AppColors.warning),
                    AppTag(
                        label: '$vacant vacant',
                        icon: Icons.event_seat_outlined,
                        color: AppColors.success),
                    if (full > 0)
                      AppTag(label: '$full full', icon: Icons.block_outlined, color: AppColors.danger),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
    );
  }

  // ---- Floor Layout -----------------------------------------------------

  Widget _buildLayoutTab() {
    final floors = _floorsOf(_hostel);
    final rooms = _roomsOnFloor(_hostel, _floor);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final f in floors)
                  AppFilterChip(
                    label: f,
                    selected: f == _floor,
                    color: AppColors.primaryDark,
                    onTap: () => setState(() => _floor = f),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
          child: Row(
            children: [
              const Icon(Icons.touch_app_outlined, size: 14, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Long-press a student and drag to another room, or tap a student for a list.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary.withOpacity(0.9)),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: rooms.isEmpty
              ? const EmptyState(message: 'No rooms on this floor', icon: Icons.meeting_room_outlined)
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    final columns = w >= 900 ? 4 : (w >= 600 ? 3 : 2);
                    const spacing = 12.0;
                    final cardWidth = (w - 32 - spacing * (columns - 1)) / columns;

                    return SingleChildScrollView(
                      controller: _layoutScroll,
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 40),
                      child: Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: [
                          for (final room in rooms)
                            SizedBox(width: cardWidth, child: _buildRoomCard(room)),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildRoomCard(_Room room) {
    return DragTarget<_Occupant>(
      onWillAcceptWithDetails: (details) => details.data.roomId != room.id,
      onAcceptWithDetails: (details) => _confirmAndMove(details.data, room),
      builder: (context, candidate, rejected) {
        Color border = Colors.transparent;
        Color fill = Colors.white;
        if (candidate.isNotEmpty) {
          final ok = _moveProblem(candidate.first!, room) == null;
          border = ok ? AppColors.success : AppColors.danger;
          fill = ok ? AppColors.successLight : AppColors.dangerLight;
        }

        return Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: 2),
            boxShadow: [
              BoxShadow(
                  color: AppColors.primary.withOpacity(0.10),
                  blurRadius: 10,
                  offset: const Offset(0, 4)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.meeting_room_outlined, size: 16, color: AppColors.primaryDark),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('Room ${room.roomNo}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: (room.isFull ? AppColors.danger : AppColors.success).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  room.isFull ? 'Full' : '${room.availability} vacant',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: room.isFull ? AppColors.danger : AppColors.success,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (room.occupants.isEmpty)
                const Text('Empty',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
              else
                for (final occ in room.occupants) _buildOccupantChip(occ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOccupantChip(_Occupant occ) {
    Widget chip({bool lifted = false}) => Container(
          width: lifted ? 190 : double.infinity,
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: lifted ? Colors.white : AppColors.surfaceMuted,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.primary.withOpacity(lifted ? 0.8 : 0.25)),
          ),
          child: Row(
            children: [
              const Icon(Icons.person_outline, size: 15, color: AppColors.primaryDark),
              const SizedBox(width: 5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(occ.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                            decoration: TextDecoration.none)),
                    if (occ.code.isNotEmpty)
                      Text(occ.code,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSecondary,
                              decoration: TextDecoration.none)),
                  ],
                ),
              ),
              if (!lifted)
                const Icon(Icons.drag_indicator, size: 14, color: AppColors.textSecondary),
            ],
          ),
        );

    return LongPressDraggable<_Occupant>(
      data: occ,
      onDragStarted: _startAutoScroll,
      onDragUpdate: (d) => _dragY = d.globalPosition.dy,
      onDragEnd: (_) => _stopAutoScroll(),
      onDraggableCanceled: (_, __) => _stopAutoScroll(),
      feedback: Material(
        color: Colors.transparent,
        elevation: 8,
        borderRadius: BorderRadius.circular(10),
        child: chip(lifted: true),
      ),
      childWhenDragging: Opacity(opacity: 0.3, child: chip()),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showOccupantSheet(occ),
        child: chip(),
      ),
    );
  }
}
