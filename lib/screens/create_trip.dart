import 'package:flutter/material.dart';

import '../models/trip.dart';
import '../services/database_service.dart';
import '../services/image_service.dart';
import '../services/geocoding_service.dart';
import '../theme/app_theme.dart';

class CreateTrip extends StatefulWidget {
  final Trip? trip;

  const CreateTrip({
    super.key,
    this.trip,
  });

  @override
  State<CreateTrip> createState() => _CreateTripState();
}

class _CreateTripState extends State<CreateTrip> {
  final TextEditingController titleController = TextEditingController();
  final TextEditingController locationController = TextEditingController();
  final TextEditingController dateController = TextEditingController();
  final TextEditingController daysController = TextEditingController();

  final GeocodingService geocodingService = GeocodingService();

  List<Map<String, dynamic>> locationSuggestions = [];
  bool isSearchingLocation = false;
  int currentStep = 0;
  Map<String, dynamic>? selectedLocation;
  bool isSaving = false;

  // Popular destination presets for fast selection
  static const List<String> _popularDestinations = [
    'Goa',
    'Manali',
    'Paris',
    'Tokyo',
    'Bali',
    'Dubai',
    'Rome',
    'Jaipur',
  ];

  @override
  void initState() {
    super.initState();

    if (widget.trip != null) {
      titleController.text = widget.trip!.title;
      locationController.text = widget.trip!.location;
      dateController.text = widget.trip!.date;
      daysController.text = widget.trip!.days.toString();

      // When editing, skip directly to details.
      currentStep = 1;
    } else {
      daysController.text = "1";
    }
  }

  @override
  void dispose() {
    titleController.dispose();
    locationController.dispose();
    dateController.dispose();
    daysController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------
  // LOCATION SEARCH
  // ------------------------------------------------------------

  Future<void> searchLocations(String query) async {
    if (query.trim().length < 2) {
      setState(() {
        locationSuggestions = [];
        isSearchingLocation = false;
      });
      return;
    }

    setState(() {
      isSearchingLocation = true;
    });

    try {
      final results = await geocodingService.searchPlaces(query);

      if (!mounted) return;

      setState(() {
        locationSuggestions = results;
        isSearchingLocation = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        locationSuggestions = [];
        isSearchingLocation = false;
      });

      debugPrint("LOCATION SEARCH ERROR: $e");
    }
  }

  // ------------------------------------------------------------
  // SELECT LOCATION
  // ------------------------------------------------------------

  void selectLocation(Map<String, dynamic> place) {
    setState(() {
      selectedLocation = place;
      locationController.text = place["name"]?.toString() ?? "";
      if (titleController.text.trim().isEmpty) {
        titleController.text = "Trip to ${place["name"]}";
      }
      locationSuggestions = [];
    });
  }

  void _selectQuickDestination(String destination) {
    setState(() {
      selectedLocation = {"name": destination};
      locationController.text = destination;
      if (titleController.text.trim().isEmpty) {
        titleController.text = "Trip to $destination";
      }
      locationSuggestions = [];
    });
  }

  // ------------------------------------------------------------
  // DATE PICKER
  // ------------------------------------------------------------

  Future<void> pickDate() async {
    DateTime initial = DateTime.now();
    if (dateController.text.isNotEmpty) {
      try {
        final parts = dateController.text.split('/');
        if (parts.length == 3) {
          final day = int.parse(parts[0]);
          final month = int.parse(parts[1]);
          final year = int.parse(parts[2]);
          initial = DateTime(year, month, day);
        }
      } catch (_) {}
    }

    DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime(2035),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppTheme.coastalBlue,
              onPrimary: Colors.white,
              onSurface: AppTheme.coastalNavyDark,
            ),
          ),
          child: child!,
        );
      },
    );

    if (pickedDate != null) {
      setState(() {
        dateController.text =
            "${pickedDate.day}/${pickedDate.month}/${pickedDate.year}";
      });
    }
  }

  // ------------------------------------------------------------
  // NAVIGATION BETWEEN STEPS
  // ------------------------------------------------------------

  void goToDetails() {
    if (locationController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Please enter or select a destination first."),
          backgroundColor: AppTheme.coastalNavyDark,
        ),
      );
      return;
    }

    if (titleController.text.trim().isEmpty) {
      titleController.text = "Trip to ${locationController.text.trim()}";
    }

    setState(() {
      currentStep = 1;
    });
  }

  void goBackToLocation() {
    setState(() {
      currentStep = 0;
    });
  }

  // ------------------------------------------------------------
  // SAVE TRIP
  // ------------------------------------------------------------

  Future<void> saveTrip() async {
    if (titleController.text.trim().isEmpty ||
        locationController.text.trim().isEmpty ||
        dateController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Please fill in all trip details."),
          backgroundColor: AppTheme.coastalNavyDark,
        ),
      );
      return;
    }

    int days = int.tryParse(daysController.text) ?? 1;
    if (days < 1) days = 1;

    setState(() {
      isSaving = true;
    });

    String? imageUrl;
    try {
      imageUrl = await ImageService().getCoverImage(
        locationController.text.trim(),
      );
    } catch (e) {
      debugPrint("IMAGE ERROR: $e");
    }

    final trip = Trip(
      id: widget.trip?.id,
      title: titleController.text.trim(),
      location: locationController.text.trim(),
      date: dateController.text.trim(),
      days: days,
      coverImage: imageUrl ?? widget.trip?.coverImage,
    );

    try {
      if (widget.trip == null) {
        await DatabaseService().insertTrip(trip);
      } else {
        await DatabaseService().updateTrip(trip);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      debugPrint("SAVE TRIP ERROR: $e");
      if (!mounted) return;

      setState(() {
        isSaving = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Could not save trip. Please try again."),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  // ------------------------------------------------------------
  // BUILD
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.trip != null;

    return Scaffold(
      backgroundColor: AppTheme.surfaceBlueGrey,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: AppTheme.coastalNavyDark,
        foregroundColor: Colors.white,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (currentStep == 1 && !isEditing) {
              goBackToLocation();
            } else {
              Navigator.pop(context);
            }
          },
        ),
        title: Column(
          children: [
            Text(
              isEditing
                  ? "Edit Trip"
                  : currentStep == 0
                      ? "Plan New Trip"
                      : "Trip Details",
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: -0.3,
              ),
            ),
            if (!isEditing)
              Text(
                currentStep == 0 ? "Step 1 of 2: Destination" : "Step 2 of 2: Details",
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.white.withValues(alpha: 0.75),
                  fontWeight: FontWeight.w400,
                ),
              ),
          ],
        ),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: currentStep == 0
            ? _buildLocationStep()
            : _buildDetailsStep(),
      ),
    );
  }

  // ============================================================
  // STEP 1 — DESTINATION SEARCH
  // ============================================================

  Widget _buildLocationStep() {
    return SingleChildScrollView(
      key: const ValueKey("location"),
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // HERO ICON & PROMPT
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppTheme.coastalBlueLight,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTheme.coastalBlue.withValues(alpha: 0.2),
                  width: 1.5,
                ),
              ),
              child: const Icon(
                Icons.travel_explore_rounded,
                size: 36,
                color: AppTheme.coastalBlue,
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Center(
            child: Text(
              "Where are you going?",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: AppTheme.coastalNavyDark,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 6),
          const Center(
            child: Text(
              "Search any city, region, or iconic travel spot",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.textCoastalSecondary,
              ),
            ),
          ),
          const SizedBox(height: 28),

          // SEARCH INPUT BOX
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selectedLocation != null
                    ? AppTheme.coastalBlue
                    : AppTheme.borderBlueGrey,
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: TextField(
              controller: locationController,
              onChanged: (value) {
                if (selectedLocation != null) {
                  setState(() {
                    selectedLocation = null;
                  });
                }
                searchLocations(value);
              },
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: AppTheme.coastalNavyDark,
              ),
              decoration: InputDecoration(
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: AppTheme.coastalBlue,
                  size: 24,
                ),
                suffixIcon: isSearchingLocation
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.coastalBlue,
                          ),
                        ),
                      )
                    : locationController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppTheme.textCoastalMuted,
                              size: 20,
                            ),
                            onPressed: () {
                              setState(() {
                                locationController.clear();
                                locationSuggestions = [];
                                selectedLocation = null;
                              });
                            },
                          )
                        : null,
                hintText: "Enter destination (e.g. Paris, Goa, Tokyo)",
                hintStyle: const TextStyle(
                  color: AppTheme.textCoastalMuted,
                  fontSize: 14,
                  fontWeight: FontWeight.normal,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 18,
                  horizontal: 16,
                ),
              ),
            ),
          ),

          // SEARCH SUGGESTIONS LIST
          if (locationSuggestions.isNotEmpty) _buildSearchResults(),

          // SELECTED LOCATION CARD
          if (selectedLocation != null) ...[
            const SizedBox(height: 20),
            _buildSelectedLocation(),
          ],

          // POPULAR DESTINATIONS SHORTCUTS
          if (locationSuggestions.isEmpty && selectedLocation == null) ...[
            const SizedBox(height: 32),
            const Text(
              "POPULAR DESTINATIONS",
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: AppTheme.textCoastalMuted,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _popularDestinations.map((city) {
                return ActionChip(
                  label: Text(city),
                  avatar: const Icon(
                    Icons.location_on_outlined,
                    size: 14,
                    color: AppTheme.coastalBlue,
                  ),
                  backgroundColor: Colors.white,
                  surfaceTintColor: Colors.transparent,
                  side: const BorderSide(
                    color: AppTheme.borderBlueGrey,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  labelStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.coastalNavyDark,
                  ),
                  onPressed: () => _selectQuickDestination(city),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 36),

          // CONTINUE BUTTON
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: locationController.text.trim().isEmpty ? null : goToDetails,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.coastalBlue,
                disabledBackgroundColor: AppTheme.borderBlueGrey,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    "Continue to Details",
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(width: 8),
                  Icon(Icons.arrow_forward_rounded, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SEARCH RESULTS
  // ============================================================

  Widget _buildSearchResults() {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderBlueGrey),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: locationSuggestions.length,
        separatorBuilder: (context, index) => const Divider(
          height: 1,
          color: AppTheme.borderBlueGreyLight,
          indent: 54,
        ),
        itemBuilder: (context, index) {
          final place = locationSuggestions[index];
          final name = place["name"]?.toString() ?? "";

          return ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppTheme.coastalBlueLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.place_rounded,
                color: AppTheme.coastalBlue,
                size: 20,
              ),
            ),
            title: Text(
              name,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: AppTheme.coastalNavyDark,
              ),
            ),
            trailing: const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppTheme.textCoastalMuted,
            ),
            onTap: () => selectLocation(place),
          );
        },
      ),
    );
  }

  // ============================================================
  // SELECTED LOCATION
  // ============================================================

  Widget _buildSelectedLocation() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.coastalBlueLight.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.coastalBlue.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppTheme.coastalBlue,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.check_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  "Selected Destination",
                  style: TextStyle(
                    color: AppTheme.coastalBlueDark,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  locationController.text,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.coastalNavyDark,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {
              setState(() {
                locationController.clear();
                selectedLocation = null;
              });
            },
            icon: const Icon(
              Icons.edit_outlined,
              color: AppTheme.coastalBlue,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // STEP 2 — TRIP DETAILS
  // ============================================================

  Widget _buildDetailsStep() {
    return SingleChildScrollView(
      key: const ValueKey("details"),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // DESTINATION SUMMARY PILL
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.borderBlueGrey),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.coastalBlueLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.flight_takeoff_rounded,
                    color: AppTheme.coastalBlue,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "DESTINATION",
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textCoastalMuted,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        locationController.text,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.coastalNavyDark,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.trip == null)
                  TextButton.icon(
                    onPressed: goBackToLocation,
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text(
                      "Change",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.coastalBlue,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 24),
          const Text(
            "Trip Information",
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.coastalNavyDark,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            "Give your adventure a name, set your departure, and duration.",
            style: TextStyle(
              color: AppTheme.textCoastalSecondary,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 24),

          // TRIP NAME FIELD
          _buildField(
            controller: titleController,
            label: "Trip Name",
            hint: "e.g., Summer in Tokyo, Goa Weekend",
            icon: Icons.title_rounded,
          ),

          const SizedBox(height: 18),

          // DEPARTURE DATE PICKER
          GestureDetector(
            onTap: pickDate,
            child: AbsorbPointer(
              child: _buildField(
                controller: dateController,
                label: "Departure Date",
                hint: "Select starting date",
                icon: Icons.calendar_today_rounded,
                suffixIcon: Icons.edit_calendar_outlined,
              ),
            ),
          ),

          const SizedBox(height: 18),

          // TRIP DURATION (DAYS)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildField(
                  controller: daysController,
                  label: "Duration (Days)",
                  hint: "e.g. 3",
                  icon: Icons.schedule_rounded,
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 12),
              // Stepper buttons for convenience
              Container(
                height: 62,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.borderBlueGrey),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove, color: AppTheme.coastalBlue),
                      onPressed: () {
                        int cur = int.tryParse(daysController.text) ?? 1;
                        if (cur > 1) {
                          setState(() {
                            daysController.text = (cur - 1).toString();
                          });
                        }
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.add, color: AppTheme.coastalBlue),
                      onPressed: () {
                        int cur = int.tryParse(daysController.text) ?? 1;
                        setState(() {
                          daysController.text = (cur + 1).toString();
                        });
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // SMART IMAGE NOTE
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppTheme.coastalBlueLight.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.coastalBlue.withValues(alpha: 0.2)),
            ),
            child: const Row(
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 18,
                  color: AppTheme.coastalBlue,
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "Scenic cover photography will be curated automatically for this destination.",
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.coastalBlueDark,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 32),

          // SAVE / UPDATE BUTTON
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: isSaving ? null : saveTrip,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.coastalBlue,
                disabledBackgroundColor: AppTheme.coastalBlue.withValues(alpha: 0.6),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: isSaving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          widget.trip == null
                              ? Icons.flight_takeoff_rounded
                              : Icons.check_circle_outline_rounded,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.trip == null ? "Create Adventure" : "Update Trip Details",
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // COMMON INPUT FIELD
  // ============================================================

  Widget _buildField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    IconData? suffixIcon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderBlueGrey),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.coastalNavyDark,
        ),
        decoration: InputDecoration(
          prefixIcon: Icon(
            icon,
            color: AppTheme.coastalBlue,
            size: 22,
          ),
          suffixIcon: suffixIcon != null
              ? Icon(
                  suffixIcon,
                  color: AppTheme.textCoastalMuted,
                  size: 20,
                )
              : null,
          labelText: label,
          labelStyle: const TextStyle(
            color: AppTheme.textCoastalSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          hintText: hint,
          hintStyle: const TextStyle(
            color: AppTheme.textCoastalMuted,
            fontSize: 13,
            fontWeight: FontWeight.normal,
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }
}
