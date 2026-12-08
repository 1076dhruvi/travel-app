import 'dart:convert';
import 'package:flutter/material.dart';
import '../models/trip.dart';
import '../services/database_service.dart';
import '../services/geocoding_service.dart';
import '../theme/app_theme.dart';
import 'budget_screen.dart';
import 'create_trip.dart';
import 'documents_vault.dart';
import 'emergency.dart';
import 'itinerary_screen.dart';
import 'map_screen.dart';
import 'notes_screen.dart';
import 'packing_checklist.dart';

class TripDashboard extends StatelessWidget {
  final Trip trip;

  const TripDashboard({super.key, required this.trip});

  @override
  Widget build(BuildContext context) {
    // ✅ Days Left Logic (Preserved)
    int daysLeft = 0;
    bool isPast = false;

    try {
      List<String> parts = trip.date.split('/'); // DD/MM/YYYY
      DateTime tripDate = DateTime(
        int.parse(parts[2]), // year
        int.parse(parts[1]), // month
        int.parse(parts[0]), // day
      );
      final diff = tripDate.difference(DateTime.now()).inDays;
      daysLeft = diff;
      isPast = diff < 0;
    } catch (e) {
      daysLeft = 0;
    }

    final String cover =
        trip.coverImage ??
        "https://images.unsplash.com/photo-1501785888041-af3ef285b470?auto=format&fit=crop&w=1000&q=80";

    return Scaffold(
      backgroundColor: AppTheme.surfaceBlueGrey,
      body: CustomScrollView(
        slivers: [
          // Scenic Destination Hero Header
          SliverAppBar(
            expandedHeight: 240,
            pinned: true,
            elevation: 0,
            backgroundColor: AppTheme.coastalBlue,
            leading: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: const Icon(
                      Icons.edit_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                    tooltip: "Edit Trip",
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => CreateTrip(trip: trip),
                        ),
                      ).then((value) {
                        if (value == true && context.mounted) {
                          Navigator.pop(context, true);
                        }
                      });
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.redAccent,
                      size: 20,
                    ),
                    tooltip: "Delete Trip",
                    onPressed: () => _confirmDelete(context),
                  ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  Image.network(
                    cover,
                    fit: BoxFit.cover,
                    errorBuilder: (ctx, err, stack) => Container(
                      color: AppTheme.coastalBlue,
                      child: const Center(
                        child: Icon(
                          Icons.landscape_rounded,
                          size: 60,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          const Color(0x660284C7),
                          Colors.transparent,
                          const Color(0xCC0369A1),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          trip.title,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.4,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(
                              Icons.place_rounded,
                              size: 14,
                              color: AppTheme.coastalSand,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                trip.location,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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

          // Trip Dashboard Body
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Countdown & Date Banner
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppTheme.borderBlueGrey),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x080F172A),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isPast
                                ? Colors.grey.shade100
                                : AppTheme.coastalBlueLight,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isPast
                                ? Icons.history_rounded
                                : Icons.flight_takeoff_rounded,
                            color: isPast ? Colors.grey : AppTheme.coastalBlue,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isPast
                                    ? "Trip Completed"
                                    : (daysLeft == 0
                                          ? "Departs Today!"
                                          : "$daysLeft Days to Departure"),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.textSlatePrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                "${trip.date} • ${trip.days} Days Duration",
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSlateSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  const Text(
                    "Smart Travel Tools",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textSlatePrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 1. Featured Itinerary Planner
                  GestureDetector(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => ItineraryScreen(trip: trip),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF38BDF8), AppTheme.coastalBlue],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x280284C7),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.explore_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 16),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "AI Travel Itinerary",
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  "Optimized daily routes, places & transit",
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_ios_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 14),

                  // 2-Column Grid for Feature Cards
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.35,
                    children: [
                      // Offline Map
                      _buildFeatureGridCard(
                        title: "Offline Map",
                        subtitle: "Routes & landmarks",
                        icon: Icons.map_rounded,
                        color: const Color(0xFF0284C7),
                        bgColor: const Color(0xFFE0F2FE),
                        onTap: () => _openOfflineMap(context),
                      ),

                      // Documents Vault
                      _buildFeatureGridCard(
                        title: "Documents",
                        subtitle: "Encrypted vault",
                        icon: Icons.folder_shared_rounded,
                        color: const Color(0xFF0F766E),
                        bgColor: const Color(0xFFCCFBF1),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => DocumentsVault(
                                tripId: trip.id!,
                                tripTitle: trip.title,
                              ),
                            ),
                          );
                        },
                      ),

                      // Packing Checklist
                      _buildFeatureGridCard(
                        title: "Packing List",
                        subtitle: "Smart checklist",
                        icon: Icons.checklist_rounded,
                        color: const Color(0xFF2563EB),
                        bgColor: const Color(0xFFDBEAFE),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => PackingChecklist(
                                tripId: trip.id!,
                                location: trip.location,
                                date: trip.date,
                              ),
                            ),
                          );
                        },
                      ),

                      // Budget & Expenses
                      _buildFeatureGridCard(
                        title: "Budget",
                        subtitle: "Track expenses",
                        icon: Icons.account_balance_wallet_rounded,
                        color: const Color(0xFF059669),
                        bgColor: const Color(0xFFD1FAE5),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  BudgetScreen(tripId: trip.id!),
                            ),
                          );
                        },
                      ),

                      // Emergency Directory
                      _buildFeatureGridCard(
                        title: "Emergency",
                        subtitle: "Police & hospitals",
                        icon: Icons.health_and_safety_rounded,
                        color: const Color(0xFFDC2626),
                        bgColor: const Color(0xFFFEE2E2),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => EmergencyDirectory(
                                location: trip.location.split(",")[0],
                              ),
                            ),
                          );
                        },
                      ),

                      // Notes & Reminders
                      _buildFeatureGridCard(
                        title: "Trip Notes",
                        subtitle: "Reminders & logs",
                        icon: Icons.edit_note_rounded,
                        color: const Color(0xFFD97706),
                        bgColor: const Color(0xFFFEF3C7),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  NotesScreen(tripId: trip.id!),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeatureGridCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.borderBlueGrey),
          boxShadow: const [
            BoxShadow(
              color: Color(0x060F172A),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSlatePrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSlateSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openOfflineMap(BuildContext context) async {
    if (trip.id == null) return;

    final dbService = DatabaseService();
    final savedJson = await dbService.getItinerary(trip.id!);

    List<ItineraryPlace> mapPlaces = [];
    List<ItineraryLeg> mapLegs = [];
    StartPoint? mapStartPoint;

    if (savedJson != null) {
      try {
        final Map<String, dynamic> parsed = jsonDecode(savedJson);
        if (parsed["mapPlaces"] != null) {
          for (var p in parsed["mapPlaces"]) {
            mapPlaces.add(
              ItineraryPlace(
                name: p["name"] ?? "",
                latitude: (p["latitude"] as num).toDouble(),
                longitude: (p["longitude"] as num).toDouble(),
                day: p["day"] ?? "Day 1",
                dayNumber: p["dayNumber"] ?? 1,
              ),
            );
          }
        }
        if (parsed["legs"] != null) {
          for (var l in parsed["legs"]) {
            mapLegs.add(ItineraryLeg.fromMap(l));
          }
        }
        if (parsed["startPoint"] != null) {
          mapStartPoint = StartPoint.fromMap(parsed["startPoint"]);
        }
      } catch (e) {
        debugPrint("Error parsing offline map data: $e");
      }
    }

    if (mapPlaces.isEmpty) {
      final coordinates = await GeocodingService().getCoordinates(
        trip.location,
      );
      if (coordinates != null) {
        mapPlaces.add(
          ItineraryPlace(
            name: trip.location,
            latitude: coordinates["lat"]!,
            longitude: coordinates["lon"]!,
            day: "Day 1",
            dayNumber: 1,
          ),
        );
      }
    }

    if (mapPlaces.isNotEmpty && context.mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MapScreen(
            title: "${trip.location} Offline Map",
            places: mapPlaces,
            legs: mapLegs.isNotEmpty ? mapLegs : null,
            startPoint: mapStartPoint,
          ),
        ),
      );
    } else {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Unable to load destination map.")),
        );
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete Trip"),
        content: Text(
          "Are you sure you want to delete '${trip.title}'? This action cannot be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Delete", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm == true && trip.id != null) {
      await DatabaseService().deleteTrip(trip.id!);
      if (context.mounted) {
        Navigator.pop(context, true);
      }
    }
  }
}
