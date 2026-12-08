import 'package:flutter/material.dart';
import '../models/trip.dart';
import '../services/database_service.dart';
import '../services/user_session.dart';
import 'trip_dashboard.dart';
import 'create_trip.dart';
import '../theme/app_theme.dart';

class DashboardScreen extends StatefulWidget {
  final String? userName;

  const DashboardScreen({super.key, this.userName});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<Trip> trips = [];
  bool isLoading = true;
  String _displayName = 'Traveler';

  @override
  void initState() {
    super.initState();
    _displayName = UserSession.firstName(widget.userName);
    _loadUserName();
    loadTrips();
  }

  Future<void> _loadUserName() async {
    final stored = await UserSession.getName();
    if (!mounted) return;
    setState(() {
      _displayName = UserSession.firstName(widget.userName ?? stored);
    });
  }

  Future<void> loadTrips() async {
    setState(() => isLoading = true);

    try {
      final fetchedTrips = await DatabaseService().getTrips();
      if (!mounted) return;
      setState(() {
        trips = fetchedTrips;
        isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => isLoading = false);
      debugPrint("Error loading trips: $e");
    }
  }

  Future<void> openCreateTrip() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const CreateTrip()),
    );
    if (result == true) await loadTrips();
  }

  Future<void> openTrip(Trip trip) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => TripDashboard(trip: trip)),
    );
    await loadTrips();
  }

  int? _daysUntil(Trip trip) {
    try {
      final parts = trip.date.split('/');
      final date = DateTime(
        int.parse(parts[2]),
        int.parse(parts[1]),
        int.parse(parts[0]),
      );
      final now = DateTime.now();
      return DateTime(
        date.year,
        date.month,
        date.day,
      ).difference(DateTime(now.year, now.month, now.day)).inDays;
    } catch (_) {
      return null;
    }
  }

  String _coverFor(Trip trip) {
    return trip.coverImage ??
        "https://images.unsplash.com/photo-1501785888041-af3ef285b470?auto=format&fit=crop&w=1200&q=80";
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'morning';
    if (hour < 17) return 'afternoon';
    return 'evening';
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F8FC),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppTheme.coastalBlue,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: const StadiumBorder(),
        icon: const Icon(Icons.add_rounded, size: 22),
        label: const Text(
          "Plan Trip",
          maxLines: 1,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 15,
            letterSpacing: 0.2,
          ),
        ),
        onPressed: openCreateTrip,
      ),
      body: isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.coastalBlue),
            )
          : RefreshIndicator(
              color: AppTheme.coastalBlue,
              onRefresh: loadTrips,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(child: _buildHeader(topPad)),
                  if (trips.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildEmptyState(),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
                      sliver: SliverList.separated(
                        itemCount: trips.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 16),
                        itemBuilder: (context, index) {
                          final trip = trips[index];
                          return _TripCard(
                            trip: trip,
                            cover: _coverFor(trip),
                            daysUntil: _daysUntil(trip),
                            onTap: () => openTrip(trip),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildHeader(double topPad) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
        boxShadow: [
          BoxShadow(
            color: AppTheme.coastalBlue.withValues(alpha: 0.10),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, topPad + 14, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top bar: greeting left, add button right
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Greeting — punchy but not oversized
                      Text(
                        'Good ${_greeting()}, $_displayName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.coastalBlue,
                          letterSpacing: 0.1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      // Heading — prominent navy
                      const Text(
                        'My Trips',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.coastalNavyDark,
                          letterSpacing: -0.6,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Add button
                GestureDetector(
                  onTap: openCreateTrip,
                  child: Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppTheme.coastalBlue,
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.coastalBlue.withValues(alpha: 0.32),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.add_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
              ],
            ),
            // Stat row (only when trips exist)
            if (trips.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _HeaderStat(
                      icon: Icons.flight_takeoff_rounded,
                      value: '${trips.length}',
                      label: trips.length == 1 ? 'Trip' : 'Trips',
                      accentColor: AppTheme.coastalBlue,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeaderStat(
                      icon: Icons.public_rounded,
                      value:
                          '${trips.map((t) => t.location.toLowerCase()).toSet().length}',
                      label: 'Places',
                      accentColor: const Color(0xFF0369A1),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeaderStat(
                      icon: Icons.calendar_today_rounded,
                      value: '${trips.fold<int>(0, (s, t) => s + t.days)}',
                      label: 'Days',
                      accentColor: const Color(0xFF0891B2),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 100),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: const BoxDecoration(
              color: AppTheme.coastalBlueLight,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.flight_takeoff_rounded,
              size: 48,
              color: AppTheme.coastalBlue,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'No trips yet',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Create a trip to plan itineraries, maps, packing lists and budgets.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Color(0xFF475569),
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: openCreateTrip,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(
                'Create Your First Trip',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.coastalBlue,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color accentColor;

  const _HeaderStat({
    required this.icon,
    required this.value,
    required this.label,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        // Solid light-tinted background derived from the accent — no pale sky washes
        color: const Color(0xFFF0F9FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBE8F8), width: 1),
      ),
      child: Row(
        children: [
          // Icon badge
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 15, color: Colors.white),
          ),
          const SizedBox(width: 8),
          // Number + label stacked
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF475569),
                    letterSpacing: 0.1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  final Trip trip;
  final String cover;
  final int? daysUntil;
  final VoidCallback onTap;

  const _TripCard({
    required this.trip,
    required this.cover,
    required this.daysUntil,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          height: 220,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A0284C7),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.network(
                  cover,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const ColoredBox(
                    color: AppTheme.coastalBlue,
                    child: Icon(
                      Icons.landscape_rounded,
                      size: 48,
                      color: Colors.white70,
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x33082F49),
                        Color(0x00000000),
                        Color(0xE6082F49),
                      ],
                      stops: [0, 0.35, 1],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _CardChip(
                            icon: Icons.calendar_today_rounded,
                            label:
                                '${trip.days} ${trip.days == 1 ? 'Day' : 'Days'}',
                          ),
                          const Spacer(),
                          _CardChip(
                            icon: Icons.schedule_rounded,
                            label: _statusLabel(daysUntil, trip.days),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        trip.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.place_rounded,
                            size: 15,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              trip.location,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            trip.date,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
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

class _CardChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _CardChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: Colors.white),
          const SizedBox(width: 5),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

String _statusLabel(int? daysUntil, int duration) {
  if (daysUntil == null) return '$duration days';
  if (daysUntil < 0) return 'Completed';
  if (daysUntil == 0) return 'Departs today';
  if (daysUntil == 1) return 'Tomorrow';
  return 'In $daysUntil days';
}
