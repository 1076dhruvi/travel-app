import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../config/fare_config.dart';
import '../models/trip.dart';
import '../services/database_service.dart';
import '../services/geocoding_service.dart';
import '../services/google_places_service.dart';
import '../services/itinerary_service.dart';
import '../services/routing_service.dart';
import '../theme/app_theme.dart';
import '../widgets/mumbai_darshan_view.dart';
import 'map_screen.dart';

class ItineraryScreen extends StatefulWidget {
  final Trip trip;

  const ItineraryScreen({super.key, required this.trip});

  @override
  State<ItineraryScreen> createState() => _ItineraryScreenState();
}

class _ItineraryScreenState extends State<ItineraryScreen>
    with SingleTickerProviderStateMixin {
  final Set<String> selectedInterests = {};
  final Set<String> expandedStopNames = {};
  final Set<String> expandedLegIndices = {};

  final ItineraryService itineraryService = ItineraryService();
  final RoutingService routingService = RoutingService();
  final GeocodingService geocodingService = GeocodingService();
  final GooglePlacesService googlePlacesService = GooglePlacesService();
  final DatabaseService databaseService = DatabaseService();

  Map<String, dynamic>? routingData;
  Map<String, dynamic>? itineraryData;
  List<ItineraryPlace> itineraryMapPlaces = [];
  List<ItineraryLeg> itineraryLegs = [];
  StartPoint? itineraryStartPoint;

  bool isLoading = false;
  bool isPreferencesExpanded = false;
  bool isEditingItinerary = false;
  bool hasUnsavedItineraryEdits = false;
  bool isSavingItineraryEdits = false;
  Map<String, dynamic>? _itineraryEditSnapshot;
  List<ItineraryPlace>? _mapPlacesEditSnapshot;
  List<ItineraryLeg>? _itineraryLegsEditSnapshot;
  int _selectedDayEditSnapshot = 0;

  // Top Mode Tab for Mumbai: 0 = Custom itinerary, 1 = Mumbai Darshan
  int _selectedTopTab = 0;

  // Start Point Detection & Places Autocomplete
  // Stored as one unified object {name, lat, lng, source: gps|search}
  StartPoint? currentStart;
  bool _hasRunInitialGps = false;

  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocusNode = FocusNode();
  Timer? _debounceTimer;
  String? _placesSessionToken;
  List<PlacePrediction> autocompleteSuggestions = [];
  bool isSearchingPlaces = false;
  bool hasResolvedStartCoords = false;

  String startPointName = "Detecting start location...";
  bool isDetectingLocation = false;
  String? locationStatusMessage;

  // Shimmer skeleton animation
  late AnimationController _shimmerController;
  late Animation<double> _shimmerAnimation;

  // Selected Day Filter: 0 = All Days, 1 = Day 1, etc.
  int selectedDayTab = 0;

  final List<String> interests = [
    "Beaches",
    "History",
    "Food",
    "Nature",
    "Adventure",
    "Shopping",
    "Culture",
    "Relaxation",
    "Architecture",
    "Photography",
  ];

  List<Color> get dayColors => AppTheme.dayColors;

  Color _getDayColor(int dayNum) {
    return AppTheme.getDayColor(dayNum);
  }

  IconData _getTransportIcon(String? mode) {
    final m = (mode ?? '').toLowerCase();
    if (m.contains('walk')) return Icons.directions_walk;
    if (m.contains('metro') || m.contains('subway') || m.contains('tube')) {
      return Icons.subway;
    }
    if (m.contains('bus')) return Icons.directions_bus;
    if (m.contains('train') || m.contains('rail')) return Icons.train;
    if (m.contains('boat') || m.contains('ferry')) return Icons.directions_boat;
    if (m.contains('auto') ||
        m.contains('rickshaw') ||
        m.contains('taxi') ||
        m.contains('cab')) {
      return Icons.local_taxi;
    }
    if (m.contains('car') || m.contains('drive')) return Icons.directions_car;
    return Icons.alt_route;
  }

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _shimmerAnimation = Tween<double>(begin: -1.0, end: 2.0).animate(
      CurvedAnimation(parent: _shimmerController, curve: Curves.easeInOutSine),
    );

    _initScreenData();
  }

  Future<void> _initScreenData() async {
    await _loadSavedItinerary();
    // GPS runs only once when no start is set
    if (currentStart == null && !_hasRunInitialGps) {
      await _detectUserLocation(isExplicitGpsTap: false);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    searchController.dispose();
    searchFocusNode.dispose();
    _shimmerController.dispose();
    super.dispose();
  }

  void _showPlacesApiError(int status, String userMessage, String bodySnippet) {
    if (!mounted) return;
    debugPrint("[PLACES API ERROR] Status: $status, Snippet: $bodySnippet");
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(userMessage),
        backgroundColor: Colors.red.shade800,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  // ── Start Point & Autocomplete Handling (Places API New REST) ──

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    if (query.trim().isEmpty) {
      setState(() {
        autocompleteSuggestions = [];
        isSearchingPlaces = false;
        hasResolvedStartCoords = false;
      });
      return;
    }

    // Invalidate previous resolved coordinates when user changes text
    hasResolvedStartCoords = false;

    _debounceTimer = Timer(const Duration(milliseconds: 300), () async {
      if (!mounted) return;
      setState(() {
        isSearchingPlaces = true;
      });

      _placesSessionToken ??= DateTime.now().millisecondsSinceEpoch.toString();

      final results = await googlePlacesService.getAutocomplete(
        query,
        sessionToken: _placesSessionToken,
        onError: _showPlacesApiError,
      );

      if (mounted) {
        setState(() {
          autocompleteSuggestions = results;
          isSearchingPlaces = false;
        });
      }
    });
  }

  Future<void> _onSelectPrediction(PlacePrediction prediction) async {
    // Close the keyboard
    searchFocusNode.unfocus();
    setState(() {
      autocompleteSuggestions = [];
      isDetectingLocation = true;
      locationStatusMessage = null;
      startPointName = prediction.primaryText;
      searchController.text = prediction.primaryText;
    });

    try {
      double? lat = prediction.lat;
      double? lon = prediction.lon;
      String resolvedName = prediction.primaryText;

      if (lat == null || lon == null) {
        final details = await googlePlacesService.getPlaceDetails(
          prediction.placeId,
          fallbackQuery: prediction.fullText,
          onError: _showPlacesApiError,
        );
        if (details != null &&
            details['lat'] != null &&
            details['lon'] != null) {
          lat = (details['lat'] as num).toDouble();
          lon = (details['lon'] as num).toDouble();
          resolvedName = details['name']?.toString() ?? prediction.primaryText;
        }
      }

      _placesSessionToken = null;

      if (lat != null && lon != null) {
        if (mounted) {
          final newStart = StartPoint(
            name: resolvedName,
            latitude: lat,
            longitude: lon,
            source: 'search',
          );

          setState(() {
            currentStart = newStart;
            itineraryStartPoint = newStart;
            startPointName = resolvedName;
            searchController.text = resolvedName;
            hasResolvedStartCoords = true;
            isDetectingLocation = false;
            // Clear cached legs so itinerary recalculates from new start
            itineraryLegs = [];
          });

          // Immediately regenerate itinerary with new coordinates
          await _generateItinerary();
        }
      } else {
        if (mounted) {
          setState(() {
            isDetectingLocation = false;
            locationStatusMessage =
                "Could not get coordinates for selected place. Please try another.";
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          isDetectingLocation = false;
          locationStatusMessage = "Error selecting place: $e";
        });
        _showPlacesApiError(500, "Error selecting place: $e", e.toString());
      }
    }
  }

  Future<void> _detectUserLocation({bool isExplicitGpsTap = false}) async {
    // GPS runs only once when no start is set, and when user taps GPS icon.
    // Never overwrite source=search.
    if (!isExplicitGpsTap) {
      if (currentStart != null || _hasRunInitialGps) return;
      _hasRunInitialGps = true;
    }

    if (currentStart != null &&
        currentStart!.source == 'search' &&
        !isExplicitGpsTap) {
      return;
    }

    setState(() {
      isDetectingLocation = true;
      locationStatusMessage = null;
      autocompleteSuggestions = [];
    });

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          setState(() {
            isDetectingLocation = false;
            if (!hasResolvedStartCoords && currentStart == null) {
              startPointName = "${widget.trip.location} City Center";
              searchController.text = startPointName;
            }
            locationStatusMessage =
                "Location services disabled on device. Search your starting hotel or address.";
          });
        }
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            isDetectingLocation = false;
            if (!hasResolvedStartCoords && currentStart == null) {
              startPointName = "${widget.trip.location} City Center";
              searchController.text = startPointName;
            }
            locationStatusMessage =
                "Location permission denied. Search your hotel name above.";
          });
        }
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      // Reverse geocode GPS coordinates to a friendly name
      final friendlyName = await googlePlacesService.reverseGeocode(
        position.latitude,
        position.longitude,
      );

      final finalName = friendlyName ?? "Current Location";

      if (mounted) {
        // Never overwrite if user picked search in the meantime
        if (currentStart != null &&
            currentStart!.source == 'search' &&
            !isExplicitGpsTap) {
          return;
        }

        final gpsStart = StartPoint(
          name: finalName,
          latitude: position.latitude,
          longitude: position.longitude,
          source: 'gps',
        );

        setState(() {
          currentStart = gpsStart;
          itineraryStartPoint = gpsStart;
          startPointName = finalName;
          searchController.text = finalName;
          hasResolvedStartCoords = true;
          locationStatusMessage = null;
          isDetectingLocation = false;
          itineraryLegs = [];
        });

        // Regenerate itinerary with current GPS location
        if (itineraryData != null) {
          await _generateItinerary();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          isDetectingLocation = false;
          if (!hasResolvedStartCoords && currentStart == null) {
            startPointName = "${widget.trip.location} City Center";
            searchController.text = startPointName;
          }
          locationStatusMessage =
              "Could not retrieve GPS location. Search your starting address.";
        });
      }
    }
  }

  // ── Database Persistence ──────────────────────────────────

  Future<void> _loadSavedItinerary() async {
    try {
      if (widget.trip.id == null) return;
      final savedJson = await databaseService.getItinerary(widget.trip.id!);
      if (savedJson != null) {
        final Map<String, dynamic> parsed = jsonDecode(savedJson);

        List<ItineraryPlace> loadedPlaces = [];
        if (parsed["mapPlaces"] != null) {
          for (var p in parsed["mapPlaces"]) {
            loadedPlaces.add(
              ItineraryPlace.fromMap(Map<String, dynamic>.from(p)),
            );
          }
        }

        List<ItineraryLeg> loadedLegs = [];
        if (parsed["legs"] != null) {
          for (var l in parsed["legs"]) {
            loadedLegs.add(ItineraryLeg.fromMap(Map<String, dynamic>.from(l)));
          }
        }

        StartPoint? loadedStart;
        if (parsed["startPoint"] != null) {
          loadedStart = StartPoint.fromMap(
            Map<String, dynamic>.from(parsed["startPoint"]),
          );
        }

        setState(() {
          itineraryData = parsed["itineraryData"];
          routingData = parsed["routingData"];
          itineraryMapPlaces = loadedPlaces;
          itineraryLegs = loadedLegs;
          if (loadedStart != null) {
            currentStart = loadedStart;
            itineraryStartPoint = loadedStart;
            startPointName = loadedStart.name;
            searchController.text = loadedStart.name;
            hasResolvedStartCoords = true;
          }
          isPreferencesExpanded = false;
        });
      } else {
        setState(() {
          isPreferencesExpanded = true;
        });
      }
    } catch (e) {
      debugPrint("Error loading saved itinerary: $e");
    }
  }

  Future<void> _saveCurrentItinerary() async {
    if (widget.trip.id == null) return;

    final dataToSave = {
      "itineraryData": itineraryData,
      "routingData": routingData,
      "mapPlaces": itineraryMapPlaces.map((p) => p.toMap()).toList(),
      "legs": itineraryLegs.map((l) => l.toMap()).toList(),
      "startPoint": (currentStart ?? itineraryStartPoint)?.toMap(),
    };

    await databaseService.saveItinerary(
      widget.trip.id!,
      jsonEncode(dataToSave),
    );
  }

  List<dynamic> _itineraryDays() {
    final days = itineraryData?["itinerary"];
    return days is List ? days : [];
  }

  int _getDayNumber(dynamic day, int fallback) {
    final value = day is Map ? day["day"] : null;
    return value is int
        ? value
        : int.tryParse(value?.toString() ?? "") ?? fallback;
  }

  void _startEditingItinerary() {
    if (itineraryData == null) return;
    final days = _itineraryDays();
    if (days.isEmpty) return;

    _itineraryEditSnapshot = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(itineraryData)) as Map,
    );
    _mapPlacesEditSnapshot = List<ItineraryPlace>.from(itineraryMapPlaces);
    _itineraryLegsEditSnapshot = List<ItineraryLeg>.from(itineraryLegs);
    _selectedDayEditSnapshot = selectedDayTab;

    setState(() {
      itineraryData = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(itineraryData)) as Map,
      );
      selectedDayTab = _getDayNumber(days.first, 1);
      isEditingItinerary = true;
      hasUnsavedItineraryEdits = false;
      isPreferencesExpanded = false;
    });
  }

  Future<bool> _confirmDiscardItineraryEdits() async {
    if (!hasUnsavedItineraryEdits) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Discard your edits?"),
        content: const Text("Your itinerary changes have not been saved."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("Keep editing"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text("Discard"),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _cancelItineraryEditing() async {
    if (isSavingItineraryEdits || !await _confirmDiscardItineraryEdits()) {
      return;
    }

    if (hasUnsavedItineraryEdits) {
      itineraryData = _itineraryEditSnapshot;
      itineraryMapPlaces = _mapPlacesEditSnapshot ?? itineraryMapPlaces;
      itineraryLegs = _itineraryLegsEditSnapshot ?? itineraryLegs;
    }

    if (!mounted) return;
    setState(() {
      isEditingItinerary = false;
      hasUnsavedItineraryEdits = false;
      _itineraryEditSnapshot = null;
      _mapPlacesEditSnapshot = null;
      _itineraryLegsEditSnapshot = null;
      selectedDayTab = _selectedDayEditSnapshot;
      _selectedDayEditSnapshot = 0;
    });
  }

  Future<void> _handleBackDuringEditing() async {
    if (!isEditingItinerary || isSavingItineraryEdits) return;
    if (!await _confirmDiscardItineraryEdits()) return;

    if (hasUnsavedItineraryEdits) {
      itineraryData = _itineraryEditSnapshot;
      itineraryMapPlaces = _mapPlacesEditSnapshot ?? itineraryMapPlaces;
      itineraryLegs = _itineraryLegsEditSnapshot ?? itineraryLegs;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _saveItineraryEdits() async {
    if (isSavingItineraryEdits) return;
    if (widget.trip.id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("This trip cannot be saved yet.")),
      );
      return;
    }
    setState(() => isSavingItineraryEdits = true);
    try {
      await _saveCurrentItinerary();
      if (!mounted) return;
      setState(() {
        isEditingItinerary = false;
        hasUnsavedItineraryEdits = false;
        isSavingItineraryEdits = false;
        _itineraryEditSnapshot = null;
        _mapPlacesEditSnapshot = null;
        _itineraryLegsEditSnapshot = null;
        _selectedDayEditSnapshot = 0;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Itinerary changes saved")));
    } catch (e) {
      if (!mounted) return;
      setState(() => isSavingItineraryEdits = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Could not save itinerary: $e"),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  void _clearStaleItineraryRoutes() {
    itineraryLegs = [];
    for (final day in _itineraryDays()) {
      if (day is Map) day["legs"] = <dynamic>[];
    }
  }

  String _mapPlaceKey(int dayNumber, String name) =>
      "$dayNumber|${name.trim().toLowerCase()}";

  int _mapPlaceIndexForActivity(int dayNumber, int activityIndex, String name) {
    final day = _findDay(dayNumber);
    final attractions = day?["attractions"] as List? ?? const [];
    final normalizedName = name.trim().toLowerCase();
    var occurrence = 0;
    for (
      var index = 0;
      index < activityIndex && index < attractions.length;
      index++
    ) {
      final earlierName = attractions[index] is Map
          ? attractions[index]["name"]?.toString().trim().toLowerCase()
          : null;
      if (earlierName == normalizedName) occurrence++;
    }

    for (var index = 0; index < itineraryMapPlaces.length; index++) {
      final place = itineraryMapPlaces[index];
      if (place.dayNumber == dayNumber &&
          place.name.trim().toLowerCase() == normalizedName) {
        if (occurrence == 0) return index;
        occurrence--;
      }
    }
    return -1;
  }

  void _syncMapPlacesToItinerary() {
    final placesByName = <String, List<ItineraryPlace>>{};
    for (final place in itineraryMapPlaces) {
      if (place.latitude == 0 && place.longitude == 0) continue;
      placesByName
          .putIfAbsent(
            _mapPlaceKey(place.dayNumber, place.name),
            () => <ItineraryPlace>[],
          )
          .add(place);
    }

    final synchronized = <ItineraryPlace>[];
    final days = _itineraryDays();
    for (var index = 0; index < days.length; index++) {
      final day = days[index];
      if (day is! Map) continue;
      final dayNumber = _getDayNumber(day, index + 1);
      final attractions = day["attractions"];
      if (attractions is! List) continue;
      for (var stopIndex = 0; stopIndex < attractions.length; stopIndex++) {
        final attraction = attractions[stopIndex];
        if (attraction is! Map) continue;
        final key = _mapPlaceKey(
          dayNumber,
          attraction["name"]?.toString() ?? "",
        );
        final matches = placesByName[key];
        if (matches == null || matches.isEmpty) continue;
        final place = matches.removeAt(0);
        synchronized.add(
          ItineraryPlace(
            name: attraction["name"]?.toString() ?? place.name,
            latitude: place.latitude,
            longitude: place.longitude,
            day: "Day $dayNumber",
            dayNumber: dayNumber,
            stopNumber: stopIndex + 1,
            time:
                attraction["arrivalTime"]?.toString() ??
                attraction["time"]?.toString(),
            arrivalTime:
                attraction["arrivalTime"]?.toString() ??
                attraction["time"]?.toString(),
            leaveTime: attraction["leaveTime"]?.toString(),
            duration: attraction["duration"]?.toString(),
            description: attraction["description"]?.toString(),
          ),
        );
      }
    }
    itineraryMapPlaces = synchronized;
  }

  Future<Map<String, dynamic>?> _showActivityEditor({
    Map<String, dynamic>? activity,
    required int initialDay,
  }) async {
    final nameController = TextEditingController(
      text: activity?["name"]?.toString() ?? "",
    );
    final timeController = TextEditingController(
      text:
          activity?["arrivalTime"]?.toString() ??
          activity?["time"]?.toString() ??
          "09:00 AM",
    );
    final durationController = TextEditingController(
      text: activity?["duration"]?.toString() ?? "60 min",
    );
    final descriptionController = TextEditingController(
      text: activity?["description"]?.toString() ?? "",
    );
    final days = _itineraryDays();
    final dayNumbers = <int>[
      for (var index = 0; index < days.length; index++)
        _getDayNumber(days[index], index + 1),
    ];
    var selectedDay = dayNumbers.contains(initialDay)
        ? initialDay
        : (dayNumbers.isEmpty ? 1 : dayNumbers.first);
    var selectedLatitude = (activity?["latitude"] as num?)?.toDouble();
    var selectedLongitude = (activity?["longitude"] as num?)?.toDouble();
    var suggestions = <PlacePrediction>[];
    var searching = false;
    var dialogIsClosing = false;
    var searchSequence = 0;
    Timer? searchTimer;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _ActivityEditorDialogLifecycle(
        controllers: [
          nameController,
          timeController,
          durationController,
          descriptionController,
        ],
        onClosing: () {
          dialogIsClosing = true;
          searchTimer?.cancel();
        },
        child: StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(activity == null ? "Add a place" : "Edit activity"),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: nameController,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: "Place name",
                        hintText: "Search or enter a place",
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: searching
                            ? const Padding(
                                padding: EdgeInsets.all(14),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : null,
                      ),
                      onChanged: (query) {
                        searchTimer?.cancel();
                        final sequence = ++searchSequence;
                        if (query.trim().isEmpty) {
                          setDialogState(() {
                            suggestions = [];
                            searching = false;
                          });
                          return;
                        }
                        searchTimer = Timer(
                          const Duration(milliseconds: 350),
                          () async {
                            if (!context.mounted ||
                                dialogIsClosing ||
                                sequence != searchSequence) {
                              return;
                            }
                            setDialogState(() => searching = true);
                            final results = await googlePlacesService
                                .getAutocomplete(
                                  query,
                                  onError: _showPlacesApiError,
                                );
                            if (context.mounted &&
                                !dialogIsClosing &&
                                sequence == searchSequence &&
                                query.trim() == nameController.text.trim()) {
                              setDialogState(() {
                                suggestions = results;
                                searching = false;
                              });
                            }
                          },
                        );
                      },
                    ),
                    if (suggestions.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        constraints: const BoxConstraints(maxHeight: 150),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: AppTheme.borderBlueGrey),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: suggestions.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final prediction = suggestions[index];
                            return ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.location_on_outlined,
                                color: AppTheme.coastalBlue,
                              ),
                              title: Text(
                                prediction.primaryText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                prediction.secondaryText.isNotEmpty
                                    ? prediction.secondaryText
                                    : prediction.fullText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () async {
                                searchTimer?.cancel();
                                searchSequence++;
                                nameController.text = prediction.fullText;
                                selectedLatitude = prediction.lat;
                                selectedLongitude = prediction.lon;
                                setDialogState(() => suggestions = []);
                                if (selectedLatitude == null ||
                                    selectedLongitude == null) {
                                  final details = await googlePlacesService
                                      .getPlaceDetails(
                                        prediction.placeId,
                                        fallbackQuery: prediction.fullText,
                                        onError: _showPlacesApiError,
                                      );
                                  if (!context.mounted || dialogIsClosing) {
                                    return;
                                  }
                                  if (details != null) {
                                    selectedLatitude = (details["lat"] as num?)
                                        ?.toDouble();
                                    selectedLongitude = (details["lon"] as num?)
                                        ?.toDouble();
                                  }
                                }
                                if (context.mounted && !dialogIsClosing) {
                                  setDialogState(() => searching = false);
                                }
                              },
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      initialValue: selectedDay,
                      decoration: const InputDecoration(
                        labelText: "Add to day",
                        prefixIcon: Icon(Icons.calendar_today_rounded),
                      ),
                      items: dayNumbers
                          .map(
                            (dayNumber) => DropdownMenuItem(
                              value: dayNumber,
                              child: Text("Day $dayNumber"),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => selectedDay = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: timeController,
                      decoration: InputDecoration(
                        labelText: "Visit time",
                        prefixIcon: const Icon(Icons.schedule_rounded),
                        suffixIcon: IconButton(
                          tooltip: "Choose time",
                          icon: const Icon(Icons.access_time_rounded),
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: _parseTimeOfDay(timeController.text),
                            );
                            if (picked != null &&
                                context.mounted &&
                                !dialogIsClosing) {
                              timeController.text = picked.format(context);
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: durationController,
                      decoration: const InputDecoration(
                        labelText: "Duration",
                        hintText: "e.g. 90 min or 2 hours",
                        prefixIcon: Icon(Icons.hourglass_bottom_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: descriptionController,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: "Description or notes",
                        alignLabelWithHint: true,
                        prefixIcon: Icon(Icons.notes_rounded),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  if (dialogIsClosing) return;
                  dialogIsClosing = true;
                  searchTimer?.cancel();
                  Navigator.of(context).pop();
                },
                child: const Text("Cancel"),
              ),
              ElevatedButton(
                onPressed: () {
                  if (dialogIsClosing) return;
                  final name = nameController.text.trim();
                  if (name.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text("Enter a place name")),
                    );
                    return;
                  }
                  if (durationController.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text("Enter an activity duration"),
                      ),
                    );
                    return;
                  }
                  dialogIsClosing = true;
                  searchTimer?.cancel();
                  Navigator.of(context).pop({
                    "name": name,
                    "dayNumber": selectedDay,
                    "time": timeController.text.trim(),
                    "duration": durationController.text.trim(),
                    "description": descriptionController.text.trim(),
                    "latitude": selectedLatitude,
                    "longitude": selectedLongitude,
                  });
                },
                child: Text(activity == null ? "Add place" : "Save activity"),
              ),
            ],
          ),
        ),
      ),
    );
    searchTimer?.cancel();
    return result;
  }

  TimeOfDay _parseTimeOfDay(String value) {
    final match = RegExp(
      r'^\s*(\d{1,2}):(\d{2})\s*(AM|PM)?\s*$',
      caseSensitive: false,
    ).firstMatch(value);
    if (match == null) return const TimeOfDay(hour: 9, minute: 0);

    var hour = int.tryParse(match.group(1)!) ?? 9;
    final minute = int.tryParse(match.group(2)!) ?? 0;
    final period = match.group(3)?.toUpperCase();
    if (period == "PM" && hour < 12) hour += 12;
    if (period == "AM" && hour == 12) hour = 0;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return const TimeOfDay(hour: 9, minute: 0);
    }
    return TimeOfDay(hour: hour, minute: minute);
  }

  String? _calculateLeaveTime(String time, String duration) {
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(duration);
    if (match == null) return null;
    final amount = double.tryParse(match.group(1)!);
    if (amount == null) return null;
    final durationText = duration.toLowerCase();
    final minutes =
        (durationText.contains("hour") ||
            durationText.contains("hr") ||
            RegExp(r'\b\d+(?:\.\d+)?\s*h\b').hasMatch(durationText))
        ? (amount * 60).round()
        : amount.round();
    final start = _parseTimeOfDay(time);
    final endMinutes = (start.hour * 60 + start.minute + minutes) % (24 * 60);
    final end = TimeOfDay(hour: endMinutes ~/ 60, minute: endMinutes % 60);
    return end.format(context);
  }

  Map<String, dynamic> _activityValues(
    Map<String, dynamic> values,
    int dayNumber,
  ) {
    final time = values["time"]?.toString() ?? "";
    final duration = values["duration"]?.toString() ?? "";
    return {
      "name": values["name"]?.toString() ?? "",
      "day": "Day $dayNumber",
      "dayNumber": dayNumber,
      "time": time,
      "arrivalTime": time,
      "leaveTime": _calculateLeaveTime(time, duration),
      "duration": duration,
      "description": values["description"]?.toString() ?? "",
      "latitude": values["latitude"] ?? 0.0,
      "longitude": values["longitude"] ?? 0.0,
    };
  }

  Map<String, dynamic>? _findDay(int dayNumber) {
    final days = _itineraryDays();
    for (var index = 0; index < days.length; index++) {
      final day = days[index];
      if (day is Map && _getDayNumber(day, index + 1) == dayNumber) {
        return day.cast<String, dynamic>();
      }
    }
    return null;
  }

  Future<void> _addItineraryActivity(int dayNumber) async {
    final values = await _showActivityEditor(initialDay: dayNumber);
    if (values == null || !mounted) return;
    final targetDay = _findDay(values["dayNumber"] as int);
    if (targetDay == null) return;

    final activity = _activityValues(values, values["dayNumber"] as int);
    setState(() {
      final attractions = targetDay["attractions"] as List? ?? <dynamic>[];
      targetDay["attractions"] = attractions;
      attractions.add(activity);
      if (activity["latitude"] != 0 || activity["longitude"] != 0) {
        itineraryMapPlaces.add(
          ItineraryPlace(
            name: activity["name"],
            latitude: (activity["latitude"] as num).toDouble(),
            longitude: (activity["longitude"] as num).toDouble(),
            day: activity["day"],
            dayNumber: activity["dayNumber"],
            stopNumber: attractions.length,
            time: activity["time"],
            arrivalTime: activity["arrivalTime"],
            leaveTime: activity["leaveTime"],
            duration: activity["duration"],
            description: activity["description"],
          ),
        );
      }
      _clearStaleItineraryRoutes();
      _syncMapPlacesToItinerary();
      hasUnsavedItineraryEdits = true;
    });
  }

  Future<void> _editItineraryActivity(
    int sourceDayNumber,
    int index,
    Map<String, dynamic> existing,
  ) async {
    final values = await _showActivityEditor(
      activity: existing,
      initialDay: sourceDayNumber,
    );
    if (values == null || !mounted) return;
    final sourceDay = _findDay(sourceDayNumber);
    final targetDay = _findDay(values["dayNumber"] as int);
    if (sourceDay == null || targetDay == null) return;
    final sourceAttractions = sourceDay["attractions"] as List? ?? [];
    if (index >= sourceAttractions.length) return;

    final oldName = existing["name"]?.toString() ?? "";
    final oldMapIndex = _mapPlaceIndexForActivity(
      sourceDayNumber,
      index,
      oldName,
    );
    final updated = Map<String, dynamic>.from(existing)
      ..addAll(_activityValues(values, values["dayNumber"] as int));
    setState(() {
      if ((values["dayNumber"] as int) == sourceDayNumber) {
        sourceAttractions[index] = updated;
      } else {
        sourceAttractions.removeAt(index);
        final targetAttractions =
            targetDay["attractions"] as List? ?? <dynamic>[];
        targetDay["attractions"] = targetAttractions;
        targetAttractions.add(updated);
      }

      if (oldMapIndex >= 0) {
        final old = itineraryMapPlaces[oldMapIndex];
        final selectedLatitude =
            (values["latitude"] as num?)?.toDouble() ?? old.latitude;
        final selectedLongitude =
            (values["longitude"] as num?)?.toDouble() ?? old.longitude;
        itineraryMapPlaces[oldMapIndex] = ItineraryPlace(
          name: updated["name"],
          latitude: selectedLatitude == 0 ? old.latitude : selectedLatitude,
          longitude: selectedLongitude == 0 ? old.longitude : selectedLongitude,
          day: updated["day"],
          dayNumber: updated["dayNumber"],
          time: updated["time"],
          arrivalTime: updated["arrivalTime"],
          leaveTime: updated["leaveTime"],
          duration: updated["duration"],
          description: updated["description"],
        );
      } else if (updated["latitude"] != 0 || updated["longitude"] != 0) {
        itineraryMapPlaces.add(
          ItineraryPlace(
            name: updated["name"],
            latitude: (updated["latitude"] as num).toDouble(),
            longitude: (updated["longitude"] as num).toDouble(),
            day: updated["day"],
            dayNumber: updated["dayNumber"],
            time: updated["time"],
            arrivalTime: updated["arrivalTime"],
            leaveTime: updated["leaveTime"],
            duration: updated["duration"],
            description: updated["description"],
          ),
        );
      }
      _clearStaleItineraryRoutes();
      _syncMapPlacesToItinerary();
      hasUnsavedItineraryEdits = true;
    });
  }

  Future<void> _removeItineraryActivity(
    int dayNumber,
    int index,
    Map<String, dynamic> activity,
  ) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text("Remove this place?"),
        content: Text(
          '"${activity["name"] ?? "This place"}" will be removed from Day $dayNumber.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("Keep place"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text("Remove"),
          ),
        ],
      ),
    );
    if (remove != true || !mounted) return;
    final day = _findDay(dayNumber);
    final attractions = day?["attractions"] as List?;
    if (day == null || attractions == null || index >= attractions.length) {
      return;
    }

    setState(() {
      attractions.removeAt(index);
      day["attractions"] = attractions;
      final mapPlaceIndex = _mapPlaceIndexForActivity(
        dayNumber,
        index,
        activity["name"]?.toString() ?? "",
      );
      if (mapPlaceIndex >= 0) itineraryMapPlaces.removeAt(mapPlaceIndex);
      _clearStaleItineraryRoutes();
      _syncMapPlacesToItinerary();
      hasUnsavedItineraryEdits = true;
    });
  }

  Future<void> _moveItineraryActivity(
    int sourceDayNumber,
    int index,
    Map<String, dynamic> activity,
  ) async {
    final days = _itineraryDays();
    final dayNumbers = <int>[
      for (var dayIndex = 0; dayIndex < days.length; dayIndex++)
        _getDayNumber(days[dayIndex], dayIndex + 1),
    ]..remove(sourceDayNumber);
    if (dayNumbers.isEmpty) return;

    final targetDayNumber = await showDialog<int>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text("Move to day"),
        children: dayNumbers
            .map(
              (dayNumber) => SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, dayNumber),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text("Day $dayNumber"),
                ),
              ),
            )
            .toList(),
      ),
    );
    if (targetDayNumber == null || !mounted) return;
    final sourceDay = _findDay(sourceDayNumber);
    final targetDay = _findDay(targetDayNumber);
    final sourceAttractions = sourceDay?["attractions"] as List?;
    if (sourceDay == null ||
        targetDay == null ||
        sourceAttractions == null ||
        index >= sourceAttractions.length) {
      return;
    }
    final mapIndex = _mapPlaceIndexForActivity(
      sourceDayNumber,
      index,
      activity["name"]?.toString() ?? "",
    );

    setState(() {
      final moved = Map<String, dynamic>.from(
        sourceAttractions.removeAt(index),
      );
      moved["day"] = "Day $targetDayNumber";
      moved["dayNumber"] = targetDayNumber;
      final targetAttractions =
          targetDay["attractions"] as List? ?? <dynamic>[];
      targetDay["attractions"] = targetAttractions;
      targetAttractions.add(moved);
      if (mapIndex >= 0) {
        final old = itineraryMapPlaces[mapIndex];
        itineraryMapPlaces[mapIndex] = ItineraryPlace(
          name: old.name,
          latitude: old.latitude,
          longitude: old.longitude,
          day: "Day $targetDayNumber",
          dayNumber: targetDayNumber,
          time: old.time,
          arrivalTime: old.arrivalTime,
          leaveTime: old.leaveTime,
          duration: old.duration,
          description: old.description,
        );
      }
      _clearStaleItineraryRoutes();
      _syncMapPlacesToItinerary();
      hasUnsavedItineraryEdits = true;
    });
  }

  void _reorderItineraryActivities(int dayNumber, int oldIndex, int newIndex) {
    final day = _findDay(dayNumber);
    final attractions = day?["attractions"] as List?;
    if (day == null ||
        attractions == null ||
        oldIndex >= attractions.length ||
        newIndex > attractions.length) {
      return;
    }
    setState(() {
      final activity = attractions.removeAt(oldIndex);
      attractions.insert(newIndex.clamp(0, attractions.length), activity);
      day["attractions"] = attractions;
      _clearStaleItineraryRoutes();
      _syncMapPlacesToItinerary();
      hasUnsavedItineraryEdits = true;
    });
  }

  // ── Itinerary Generation Pipeline ──────────────────────────

  Future<void> _generateItinerary() async {
    // Sanity check: Never regenerate with stale coordinates
    if (!hasResolvedStartCoords && currentStart == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Please select a starting place from the search suggestions or tap GPS to fix coordinates.",
          ),
          backgroundColor: Colors.deepOrange,
        ),
      );
      return;
    }

    setState(() {
      isLoading = true;
      autocompleteSuggestions = [];
    });
    _shimmerController.repeat();

    try {
      debugPrint("Generating refined itinerary for ${widget.trip.location}...");

      Map<String, dynamic>? startPointPayload;
      if (currentStart != null) {
        startPointPayload = {
          "name": currentStart!.name,
          "lat": currentStart!.lat,
          "lon": currentStart!.lng,
          "source": currentStart!.source,
        };
      }

      final result = await itineraryService.generateItinerary(
        destination: widget.trip.location,
        days: widget.trip.days,
        interests: selectedInterests.toList(),
        startPoint: startPointPayload,
      );

      List<ItineraryPlace> allPlaces = [];
      List<ItineraryLeg> allLegs = [];
      StartPoint? resolvedStart;

      if (result != null && result["startPoint"] != null) {
        resolvedStart = StartPoint.fromMap(
          Map<String, dynamic>.from(result["startPoint"]),
        );
      }

      if (result != null && result["itinerary"] != null) {
        for (var dayData in result["itinerary"]) {
          int dayNum = dayData["day"] is int
              ? dayData["day"]
              : int.tryParse(dayData["day"].toString()) ?? 1;

          String dayTitle = "Day $dayNum";

          // Attractions
          if (dayData["attractions"] != null) {
            for (var place in dayData["attractions"]) {
              final mapped = Map<String, dynamic>.from(place);
              mapped["day"] = dayTitle;
              mapped["dayNumber"] = dayNum;
              allPlaces.add(ItineraryPlace.fromMap(mapped));
            }
          }

          // Legs
          if (dayData["legs"] != null) {
            for (var leg in dayData["legs"]) {
              allLegs.add(ItineraryLeg.fromMap(Map<String, dynamic>.from(leg)));
            }
          }
        }
      }

      if (!mounted) return;

      setState(() {
        itineraryData = result;
        itineraryMapPlaces = allPlaces;
        itineraryLegs = allLegs;
        // Only update startPoint from backend if the user hasn't chosen a search place
        if (resolvedStart != null &&
            (currentStart == null || currentStart!.source != 'search')) {
          currentStart = resolvedStart;
          itineraryStartPoint = resolvedStart;
          startPointName = resolvedStart.name;
          searchController.text = resolvedStart.name;
          hasResolvedStartCoords = true;
        } else if (currentStart != null) {
          itineraryStartPoint = currentStart;
        }
        isPreferencesExpanded = false;
        selectedDayTab = 0;
      });

      await _saveCurrentItinerary();
    } catch (e) {
      debugPrint("ERROR DETAILS: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text(
              "Failed: ${e.toString().replaceAll('Exception: ', '')}",
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          isLoading = false;
        });
        _shimmerController.stop();
      }
    }
  }

  void _openMap({int initialDay = 0}) {
    if (itineraryMapPlaces.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("No map coordinates available yet")),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MapScreen(
          title: "${widget.trip.location} Route Map",
          places: itineraryMapPlaces,
          legs: itineraryLegs,
          startPoint: currentStart ?? itineraryStartPoint,
          initialDay: initialDay,
        ),
      ),
    );
  }

  // ── Dynamic Transport Options & Fare Fallbacks ───────────

  List<TransportOption> _ensureCompleteOptions(ItineraryLeg leg) {
    List<TransportOption> opts = List.from(leg.options);

    if (opts.isEmpty) {
      opts.add(
        TransportOption(
          mode: leg.mode,
          title: leg.transitLine ?? leg.mode.toUpperCase(),
          duration: leg.duration,
          durationMinutes: leg.durationMinutes,
          durationSeconds: leg.durationSeconds,
          distance: leg.distance,
          distanceMeters: leg.distanceMeters,
          cost: leg.cost ?? (leg.mode == 'walk' ? 'Free' : 'check locally'),
          transitLine: leg.transitLine,
          boardingStop: leg.boardingStop,
          alightingStop: leg.alightingStop,
          stopCount: leg.stopCount,
          departureTime: leg.departureTime,
          polyline: leg.polyline,
          steps: leg.steps,
        ),
      );
    }

    final double distKm = leg.distanceMeters > 0
        ? (leg.distanceMeters / 1000.0)
        : (double.tryParse(leg.distance.replaceAll(RegExp(r'[^0-9.]'), '')) ??
              1.0);
    final int baseDriveMins = math.max(2, (distKm / 20.0 * 60).round());
    final int driveSec = baseDriveMins * 60;
    final int walkMins = math.max(2, (distKm / 4.5 * 60).round());
    final int walkSec = walkMins * 60;

    final hasWalk = opts.any((o) => o.mode == 'walk');
    final hasTransit = opts.any(
      (o) => o.mode == 'bus' || o.mode == 'train' || o.mode == 'metro',
    );
    final hasAuto = opts.any((o) => o.mode == 'auto');
    final hasCab = opts.any((o) => o.mode == 'cab');

    // 1. Walk option: time and distance
    if (!hasWalk) {
      opts.add(
        TransportOption(
          mode: 'walk',
          title: 'Walk',
          duration: '$walkMins min',
          durationMinutes: walkMins,
          durationSeconds: walkSec,
          distance: '${distKm.toStringAsFixed(1)} km',
          distanceMeters: (distKm * 1000).round(),
          cost: 'Free',
          steps: [
            TransitStep(
              type: 'walk',
              instruction:
                  'Walk to ${leg.to} (${distKm.toStringAsFixed(1)} km)',
              duration: '$walkMins min',
              distance: '${distKm.toStringAsFixed(1)} km',
            ),
          ],
        ),
      );
    }

    // 2. Transit option: if no data from API, show "check locally" instead of hiding it
    if (!hasTransit) {
      final transitMins = math.max(8, (distKm * 3.5 + 5).round());
      opts.add(
        TransportOption(
          mode: 'bus',
          title: 'Transit',
          duration: '$transitMins min',
          durationMinutes: transitMins,
          durationSeconds: transitMins * 60,
          distance: '${distKm.toStringAsFixed(1)} km',
          distanceMeters: (distKm * 1000).round(),
          cost: 'check locally',
          transitLine: 'check locally',
          steps: [
            TransitStep(
              type: 'transit',
              instruction: 'Local bus/transit to ${leg.to} (check locally)',
              lineName: 'check locally',
            ),
          ],
        ),
      );
    }

    // 3. Auto option: Mumbai RTO fare card rates
    if (!hasAuto) {
      final autoFare = MumbaiFareRates.calculateAutoFare(distKm, baseDriveMins);
      opts.add(
        TransportOption(
          mode: 'auto',
          title: 'Auto',
          duration: '$baseDriveMins min',
          durationMinutes: baseDriveMins,
          durationSeconds: driveSec,
          distance: '${distKm.toStringAsFixed(1)} km',
          distanceMeters: (distKm * 1000).round(),
          cost: autoFare.label,
          steps: [
            TransitStep(
              type: 'drive',
              instruction:
                  'Auto-rickshaw ride to ${leg.to} (${distKm.toStringAsFixed(1)} km)',
              duration: '$baseDriveMins min',
              distance: '${distKm.toStringAsFixed(1)} km',
            ),
          ],
        ),
      );
    }

    // 4. Cab option: Mumbai RTO fare card rates
    if (!hasCab) {
      final cabFare = MumbaiFareRates.calculateCabFare(distKm, baseDriveMins);
      opts.add(
        TransportOption(
          mode: 'cab',
          title: 'Cab',
          duration: '$baseDriveMins min',
          durationMinutes: baseDriveMins,
          durationSeconds: driveSec,
          distance: '${distKm.toStringAsFixed(1)} km',
          distanceMeters: (distKm * 1000).round(),
          cost: cabFare.label,
          steps: [
            TransitStep(
              type: 'drive',
              instruction:
                  'Cab / Taxi ride to ${leg.to} (${distKm.toStringAsFixed(1)} km)',
              duration: '$baseDriveMins min',
              distance: '${distKm.toStringAsFixed(1)} km',
            ),
          ],
        ),
      );
    }

    return opts;
  }

  /// Default selection: walk if under 1 km (< 1000 m), otherwise the fastest
  /// NON-walk option (any leg over 1 km must not default to Walk).
  int _determineDefaultOptionIndex(
    List<TransportOption> options,
    int distanceMeters,
  ) {
    if (options.isEmpty) return 0;
    if (distanceMeters < 1000) {
      final walkIdx = options.indexWhere((o) => o.mode == 'walk');
      if (walkIdx != -1) return walkIdx;
    }
    // For >= 1 km: find fastest non-walk option
    int fastestIdx = -1;
    int minSec = 9999999;
    for (int i = 0; i < options.length; i++) {
      if (options[i].mode == 'walk') continue;
      final sec = options[i].durationSeconds > 0
          ? options[i].durationSeconds
          : options[i].durationMinutes * 60;
      if (sec > 0 && sec < minSec) {
        minSec = sec;
        fastestIdx = i;
      }
    }
    // Fallback: if only walk is available, select it
    if (fastestIdx == -1) {
      return options
          .indexWhere((o) => o.mode == 'walk')
          .clamp(0, options.length - 1);
    }
    return fastestIdx;
  }

  /// Computes day summary dynamically from the currently selected options of each leg.
  Map<String, dynamic> _computeDaySummary(List daysList, int targetDay) {
    int totalStops = 0;
    double totalKm = 0.0;
    int totalMinutes = 0;
    int minCost = 0;
    int maxCost = 0;
    bool hasLocalCheck = false;

    for (int d = 0; d < daysList.length; d++) {
      final day = daysList[d];
      final dayNum = day["day"] is int
          ? day["day"]
          : int.tryParse(day["day"].toString()) ?? (d + 1);

      if (targetDay != 0 && dayNum != targetDay) continue;

      final attractions = (day["attractions"] as List?) ?? [];
      totalStops += attractions.length;

      int legOffset = 0;
      for (int prev = 0; prev < d; prev++) {
        final prevLegs = (daysList[prev]["legs"] as List?) ?? [];
        legOffset += prevLegs.length;
      }

      for (int i = 0; i < attractions.length; i++) {
        final globalLegIdx = legOffset + i;
        if (globalLegIdx < itineraryLegs.length) {
          final leg = itineraryLegs[globalLegIdx];
          final opts = _ensureCompleteOptions(leg);
          final optIdx = leg.selectedOptionIndex.clamp(0, opts.length - 1);
          final activeOpt = opts[optIdx];

          // KM
          final meters = activeOpt.distanceMeters > 0
              ? activeOpt.distanceMeters
              : leg.distanceMeters;
          if (meters > 0) {
            totalKm += meters / 1000.0;
          } else {
            final match = RegExp(r'([\d.]+)').firstMatch(activeOpt.distance);
            if (match != null) {
              totalKm += double.tryParse(match.group(1) ?? '0') ?? 0.0;
            }
          }

          // Duration
          final mins = activeOpt.durationMinutes > 0
              ? activeOpt.durationMinutes
              : (activeOpt.durationSeconds / 60).round();
          if (mins > 0) {
            totalMinutes += mins;
          } else {
            final match = RegExp(r'(\d+)').firstMatch(activeOpt.duration);
            if (match != null) {
              totalMinutes += int.tryParse(match.group(1) ?? '0') ?? 0;
            }
          }

          // Cost
          final costStr = activeOpt.cost;
          if (costStr.toLowerCase().contains('check locally')) {
            hasLocalCheck = true;
          } else {
            final (cLow, cHigh) = MumbaiFareRates.parseCostToRange(costStr);
            minCost += cLow;
            maxCost += cHigh;
          }
        }
      }
    }

    String costText;
    if (minCost == 0 && maxCost == 0) {
      costText = hasLocalCheck ? "check locally" : "Free";
    } else if (minCost == maxCost) {
      costText = "₹$minCost est.";
    } else {
      costText = "est. ₹$minCost - ₹$maxCost";
    }
    if (hasLocalCheck && (minCost > 0 || maxCost > 0)) {
      costText = "$costText + transit";
    }

    String timeText;
    if (totalMinutes >= 60) {
      final h = totalMinutes ~/ 60;
      final m = totalMinutes % 60;
      timeText = m > 0 ? "${h}h ${m}m" : "${h}h";
    } else {
      timeText = "$totalMinutes min";
    }

    return {
      "stops": "$totalStops stops",
      "km": "${totalKm.toStringAsFixed(1)} km",
      "time": timeText,
      "cost": costText,
    };
  }

  IconData _getInterestIcon(String interest) {
    switch (interest.toLowerCase()) {
      case 'beaches':
        return Icons.beach_access_rounded;
      case 'history':
        return Icons.account_balance_rounded;
      case 'food':
        return Icons.restaurant_rounded;
      case 'nature':
        return Icons.forest_rounded;
      case 'adventure':
        return Icons.hiking_rounded;
      case 'shopping':
        return Icons.shopping_bag_outlined;
      case 'culture':
        return Icons.theater_comedy_rounded;
      case 'relaxation':
        return Icons.spa_rounded;
      case 'architecture':
        return Icons.apartment_rounded;
      case 'photography':
        return Icons.photo_camera_rounded;
      default:
        return Icons.explore_rounded;
    }
  }

  Widget _buildTopModeToggle() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFE2E8F0),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _selectedTopTab = 0;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _selectedTopTab == 0
                      ? Colors.white
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _selectedTopTab == 0
                      ? const [
                          BoxShadow(
                            color: Color(0x140F172A),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.route_rounded,
                        size: 15,
                        color: _selectedTopTab == 0
                            ? AppTheme.coastalBlue
                            : AppTheme.textSlateSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        "Custom Itinerary",
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: _selectedTopTab == 0
                              ? AppTheme.coastalBlue
                              : AppTheme.textSlateSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _selectedTopTab = 1;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _selectedTopTab == 1
                      ? const Color(0xFFF57220)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _selectedTopTab == 1
                      ? const [
                          BoxShadow(
                            color: Color(0x33F57220),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.tour_outlined,
                        size: 15,
                        color: _selectedTopTab == 1
                            ? Colors.white
                            : AppTheme.textSlateSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        "Mumbai Darshan",
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: _selectedTopTab == 1
                              ? Colors.white
                              : AppTheme.textSlateSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final daysList =
        (itineraryData != null && itineraryData!["itinerary"] != null)
        ? (itineraryData!["itinerary"] as List)
        : [];

    final hasItinerary = daysList.isNotEmpty;
    final bool isMumbai = widget.trip.location.toLowerCase().contains("mumbai");

    return PopScope<void>(
      canPop: !isEditingItinerary,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && isEditingItinerary) _handleBackDuringEditing();
      },
      child: Scaffold(
        backgroundColor: AppTheme.surfaceBlueGrey,
        body: isMumbai && _selectedTopTab == 1
            ? SafeArea(
                child: Column(
                  children: [
                    _buildMumbaiDarshanAppBar(),
                    _buildTopModeToggle(),
                    const Expanded(child: MumbaiDarshanView()),
                  ],
                ),
              )
            : CustomScrollView(
                slivers: [
                  // ── Editorial Scenic Destination Hero Header ────────
                  _buildSliverHeroHeader(hasItinerary),

                  // ── Main Itinerary Content ──────────────────────────
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        if (isMumbai && !isEditingItinerary)
                          _buildTopModeToggle(),
                        if (!isEditingItinerary) _buildStartPointCard(),
                        if (hasItinerary && !isLoading) ...[
                          const SizedBox(height: 6),
                          _buildDaySummaryCard(daysList, selectedDayTab),
                        ],
                        if (!isEditingItinerary)
                          _buildPreferencesSection(hasItinerary),
                        if (isLoading)
                          _buildSkeletonTimeline()
                        else if (hasItinerary) ...[
                          const SizedBox(height: 8),
                          _buildDayTabsBar(daysList),
                          const SizedBox(height: 8),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 260),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0.025, 0),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: KeyedSubtree(
                              key: ValueKey(
                                "day-$selectedDayTab-edit-$isEditingItinerary",
                              ),
                              child: _buildDaysContent(daysList),
                            ),
                          ),
                        ] else ...[
                          _buildEmptyState(),
                        ],
                        SizedBox(height: isEditingItinerary ? 24 : 100),
                      ],
                    ),
                  ),
                ],
              ),
        bottomNavigationBar:
            (hasItinerary && !isLoading && _selectedTopTab == 0)
            ? _buildBottomNavigationBar()
            : null,
      ),
    );
  }

  Widget _buildMumbaiDarshanAppBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: Colors.white,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => isEditingItinerary
                ? _handleBackDuringEditing()
                : Navigator.of(context).pop(),
          ),
          const SizedBox(width: 8),
          const Text(
            "Mumbai Darshan Tour",
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppTheme.textSlatePrimary,
            ),
          ),
        ],
      ),
    );
  }

  // ── Scenic Destination Hero Header with Immersive Photography ──
  Widget _buildSliverHeroHeader(bool hasItinerary) {
    final String heroImage =
        (widget.trip.coverImage != null && widget.trip.coverImage!.isNotEmpty)
        ? widget.trip.coverImage!
        : "https://images.unsplash.com/photo-1501785888041-af3ef285b470?auto=format&fit=crop&w=1200&q=80";

    return SliverAppBar(
      expandedHeight: 250,
      pinned: true,
      elevation: 0,
      backgroundColor: AppTheme.coastalNavyDark,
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
            onPressed: () => isEditingItinerary
                ? _handleBackDuringEditing()
                : Navigator.of(context).pop(),
          ),
        ),
      ),
      actions: [
        if (hasItinerary && _selectedTopTab == 0 && !isEditingItinerary)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.35),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(
                  Icons.map_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                tooltip: "View Map",
                onPressed: () => _openMap(initialDay: selectedDayTab),
              ),
            ),
          ),
        if (hasItinerary && !isEditingItinerary)
          Padding(
            padding: const EdgeInsets.only(right: 12, top: 8, bottom: 8),
            child: TextButton.icon(
              icon: Icon(
                isPreferencesExpanded
                    ? Icons.keyboard_arrow_up
                    : Icons.tune_rounded,
                color: Colors.white,
                size: 16,
              ),
              label: Text(
                isPreferencesExpanded ? "Done" : "Tune",
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: TextButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.35),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
              ),
              onPressed: () {
                setState(() {
                  isPreferencesExpanded = !isPreferencesExpanded;
                });
              },
            ),
          ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            // Destination Cover Photo
            Image.network(
              heroImage,
              fit: BoxFit.cover,
              errorBuilder: (ctx, err, stack) {
                return Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppTheme.coastalBlueDark,
                        AppTheme.coastalNavyDark,
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.landscape_rounded,
                      size: 64,
                      color: Colors.white24,
                    ),
                  ),
                );
              },
            ),

            // Subtle dark navy gradient scrim for clean editorial legibility
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.45),
                    Colors.transparent,
                    AppTheme.coastalNavyDark.withValues(alpha: 0.90),
                  ],
                  stops: const [0.0, 0.4, 1.0],
                ),
              ),
            ),

            // Hero Destination Typography & Pills
            Positioned(
              left: 20,
              right: 20,
              bottom: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.trip.location,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.5,
                      shadows: [
                        Shadow(
                          color: Colors.black54,
                          blurRadius: 6,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _buildHeroBadge(
                        Icons.calendar_today_rounded,
                        "${widget.trip.days} Days",
                      ),
                      if (itineraryMapPlaces.isNotEmpty)
                        _buildHeroBadge(
                          Icons.place_rounded,
                          "${itineraryMapPlaces.length} Stops",
                        ),
                      _buildHeroBadge(
                        Icons.alt_route_rounded,
                        "Route Clustered",
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroBadge(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: Colors.white),
          const SizedBox(width: 4),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ── Day Summary Card at the Top (Interactive Totals) ──────────
  Widget _buildDaySummaryCard(List daysList, int selectedDay) {
    final summary = _computeDaySummary(daysList, selectedDay);
    final String title = selectedDay == 0
        ? "Trip Overview (${daysList.length} Days)"
        : "Day $selectedDay Overview";

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      padding: const EdgeInsets.all(18),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSlatePrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              if (isEditingItinerary)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.coastalBlueLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.edit_rounded,
                        size: 13,
                        color: AppTheme.coastalBlueDark,
                      ),
                      SizedBox(width: 4),
                      Text(
                        "EDITING",
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.coastalBlueDark,
                        ),
                      ),
                    ],
                  ),
                )
              else
                TextButton.icon(
                  onPressed: _startEditingItinerary,
                  icon: const Icon(Icons.edit_rounded, size: 16),
                  label: const Text("Edit Itinerary"),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _buildTopSummaryTile(
                icon: Icons.place_rounded,
                iconColor: AppTheme.coastalBlue,
                label: "STOPS",
                value: summary["stops"]!,
              ),
              const SizedBox(width: 10),
              _buildTopSummaryTile(
                icon: Icons.straighten_rounded,
                iconColor: AppTheme.modeTransit,
                label: "DISTANCE",
                value: summary["km"]!,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildTopSummaryTile(
                icon: Icons.schedule_rounded,
                iconColor: AppTheme.coastalSand,
                label: "TIME",
                value: summary["time"]!,
              ),
              const SizedBox(width: 10),
              _buildTopSummaryTile(
                icon: Icons.currency_rupee_rounded,
                iconColor: AppTheme.modeCab,
                label: "EST. COST",
                value: summary["cost"]!,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopSummaryTile({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: AppTheme.surfaceBlueGrey,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.borderBlueGreyLight),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: iconColor),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSlateSecondary,
                letterSpacing: 0.3,
              ),
              maxLines: 1,
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppTheme.textSlatePrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  // ── Start Point & Autocomplete Card ───────────────────────────
  Widget _buildStartPointCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      padding: const EdgeInsets.all(18),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: AppTheme.coastalBlueLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.trip_origin_rounded,
                  color: AppTheme.coastalBlue,
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  "Trip Starting Point",
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSlatePrimary,
                  ),
                ),
              ),
              if (currentStart != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: currentStart!.source == 'search'
                        ? AppTheme.coastalBlueLight
                        : AppTheme.modeWalkLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    currentStart!.source == 'search'
                        ? "Custom Search"
                        : "GPS Located",
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: currentStart!.source == 'search'
                          ? AppTheme.coastalBlueDark
                          : AppTheme.modeWalk,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Search textfield with integrated GPS icon button inside suffix
          TextField(
            controller: searchController,
            focusNode: searchFocusNode,
            onChanged: _onSearchChanged,
            style: const TextStyle(
              fontSize: 13,
              color: AppTheme.textSlatePrimary,
            ),
            decoration: InputDecoration(
              hintText:
                  "Search hotel, airport, or address in ${widget.trip.location}...",
              hintStyle: const TextStyle(
                fontSize: 13,
                color: AppTheme.textSlateSecondary,
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 20,
                color: AppTheme.coastalBlue,
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (searchController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(
                        Icons.clear_rounded,
                        size: 18,
                        color: AppTheme.textSlateSecondary,
                      ),
                      onPressed: () {
                        searchController.clear();
                        setState(() {
                          autocompleteSuggestions = [];
                          hasResolvedStartCoords = false;
                        });
                      },
                    ),
                  IconButton(
                    icon: (isDetectingLocation || isSearchingPlaces)
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppTheme.coastalBlue,
                            ),
                          )
                        : const Icon(
                            Icons.my_location_rounded,
                            size: 20,
                            color: AppTheme.coastalBlue,
                          ),
                    tooltip: "Use Current GPS Location",
                    onPressed: isDetectingLocation
                        ? null
                        : () => _detectUserLocation(isExplicitGpsTap: true),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
              filled: true,
              fillColor: AppTheme.surfaceBlueGrey,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppTheme.borderBlueGrey),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppTheme.borderBlueGrey),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(
                  color: AppTheme.coastalBlue,
                  width: 1.6,
                ),
              ),
            ),
          ),

          // Autocomplete suggestions list
          if (autocompleteSuggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 220),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.borderBlueGrey),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x140F172A),
                    blurRadius: 8,
                    offset: Offset(0, 3),
                  ),
                ],
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: autocompleteSuggestions.length,
                separatorBuilder: (ctx, idx) => const Divider(
                  height: 1,
                  color: AppTheme.borderBlueGreyLight,
                ),
                itemBuilder: (ctx, idx) {
                  final suggestion = autocompleteSuggestions[idx];
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.place_outlined,
                      color: AppTheme.coastalBlue,
                      size: 20,
                    ),
                    title: Text(
                      suggestion.primaryText,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: AppTheme.textSlatePrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: suggestion.secondaryText.isNotEmpty
                        ? Text(
                            suggestion.secondaryText,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSlateSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          )
                        : null,
                    onTap: () => _onSelectPrediction(suggestion),
                  );
                },
              ),
            ),
          ],

          if (currentStart != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  currentStart!.source == 'search'
                      ? Icons.search_rounded
                      : Icons.gps_fixed_rounded,
                  size: 12,
                  color: AppTheme.textSlateSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  '${currentStart!.lat.toStringAsFixed(5)}, ${currentStart!.lng.toStringAsFixed(5)}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSlateSecondary,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],

          if (locationStatusMessage != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: AppTheme.coastalSand,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    locationStatusMessage!,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.coastalSand,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ── Expandable Preferences Section with Themed Interest Chips ──
  Widget _buildPreferencesSection(bool hasItinerary) {
    if (!isPreferencesExpanded && hasItinerary) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      padding: const EdgeInsets.all(20),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                color: AppTheme.coastalBlue,
                size: 18,
              ),
              SizedBox(width: 8),
              Text(
                "Curate Your Travel Interests",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textSlatePrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            "Attractions are intelligently clustered geographically so each day explores one coherent area with optimal routes.",
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),

          // Beautifully styled interest chips with icons
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: interests.map((interest) {
              final isSelected = selectedInterests.contains(interest);
              final icon = _getInterestIcon(interest);

              return FilterChip(
                avatar: Icon(
                  icon,
                  size: 15,
                  color: isSelected ? Colors.white : AppTheme.coastalBlue,
                ),
                label: Text(
                  interest,
                  style: TextStyle(
                    fontSize: 12,
                    color: isSelected
                        ? Colors.white
                        : AppTheme.textSlatePrimary,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                  ),
                ),
                selected: isSelected,
                selectedColor: AppTheme.coastalBlue,
                backgroundColor: AppTheme.surfaceBlueGrey,
                checkmarkColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: isSelected
                        ? AppTheme.coastalBlue
                        : AppTheme.borderBlueGrey,
                  ),
                ),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      selectedInterests.add(interest);
                    } else {
                      selectedInterests.remove(interest);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 18),

          // Generate Itinerary Button (Zero overflow guaranteed via Flexible)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: isLoading ? null : _generateItinerary,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.coastalBlue,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              child: isLoading
                  ? const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        ),
                        SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            "Calculating Optimal Routes & Schedules...",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      hasItinerary
                          ? "Regenerate Route Itinerary"
                          : "Generate Travel Itinerary",
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Day Tabs Bar ───────────────────────────────────────────
  Widget _buildDayTabsBar(List daysList) {
    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 4),
      height: 48,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: daysList.length + (isEditingItinerary ? 0 : 1),
        itemBuilder: (context, index) {
          if (!isEditingItinerary && index == 0) {
            final isSelected = selectedDayTab == 0;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: const Text(
                  "All Days",
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                selected: isSelected,
                selectedColor: AppTheme.coastalBlue,
                labelStyle: TextStyle(
                  color: isSelected ? Colors.white : AppTheme.textSlatePrimary,
                ),
                backgroundColor: Colors.white,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                elevation: isSelected ? 1 : 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(
                    color: isSelected
                        ? AppTheme.coastalBlue
                        : AppTheme.borderBlueGrey,
                  ),
                ),
                onSelected: (sel) {
                  if (sel) setState(() => selectedDayTab = 0);
                },
              ),
            );
          }

          final dayData = daysList[isEditingItinerary ? index : index - 1];
          final dayNum = dayData["day"] is int
              ? dayData["day"]
              : int.tryParse(dayData["day"].toString()) ?? index;

          final isSelected = selectedDayTab == dayNum;
          final color = _getDayColor(dayNum);

          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              avatar: CircleAvatar(
                backgroundColor: isSelected ? Colors.white : color,
                radius: 4,
              ),
              label: Text(
                "Day $dayNum",
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
              selected: isSelected,
              selectedColor: color,
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : AppTheme.textSlatePrimary,
              ),
              backgroundColor: Colors.white,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              elevation: isSelected ? 1 : 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isSelected ? color : AppTheme.borderBlueGrey,
                ),
              ),
              onSelected: (sel) {
                if (sel) setState(() => selectedDayTab = dayNum);
              },
            ),
          );
        },
      ),
    );
  }

  // ── Days Content & Leg Logic ───────────────────────────────
  Widget _buildDaysContent(List daysList) {
    final filteredDays = !isEditingItinerary && selectedDayTab == 0
        ? daysList
        : daysList.where((d) {
            final num = d["day"] is int
                ? d["day"]
                : int.tryParse(d["day"].toString()) ?? 1;
            return num == selectedDayTab;
          }).toList();

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: filteredDays.length,
      itemBuilder: (context, dayIndex) {
        final day = filteredDays[dayIndex];
        final dayNum = day["day"] is int
            ? day["day"]
            : int.tryParse(day["day"].toString()) ?? (dayIndex + 1);
        final theme = day["theme"]?.toString() ?? "Day $dayNum Sightseeing";
        final area = day["area"]?.toString();
        final attractions = (day["attractions"] as List?) ?? [];
        final rawLegs = (day["legs"] as List?) ?? [];
        final color = _getDayColor(dayNum);

        // Compute global leg offset across all days
        int legOffset = 0;
        for (int d = 0; d < daysList.length; d++) {
          final current = daysList[d];
          final curNum = current["day"] is int
              ? current["day"]
              : int.tryParse(current["day"].toString()) ?? (d + 1);
          if (curNum == dayNum) break;
          final prevLegs = (current["legs"] as List?) ?? [];
          legOffset += prevLegs.length;
        }

        // Dynamic day summary driven by current option choices
        final daySummary = _computeDaySummary(daysList, dayNum);

        // Start point
        final dayStartPoint = day["startPoint"] != null
            ? Map<String, dynamic>.from(day["startPoint"])
            : null;
        final startName = dayStartPoint?["name"] ?? startPointName;
        final departureTime = dayStartPoint?["departureTime"] ?? "09:00";

        return Container(
          margin: const EdgeInsets.only(bottom: 28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppTheme.borderBlueGrey),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A0F172A),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Day Header Banner with Area & Dynamic Totals ──────
              Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.08),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(18),
                  ),
                  border: Border(
                    bottom: BorderSide(color: color.withValues(alpha: 0.15)),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            "DAY $dayNum",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            theme,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textSlatePrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!isEditingItinerary)
                          IconButton(
                            icon: Icon(
                              Icons.map_rounded,
                              color: color,
                              size: 22,
                            ),
                            tooltip: "View Day $dayNum Map",
                            onPressed: () => _openMap(initialDay: dayNum),
                          ),
                      ],
                    ),
                    if (area != null && area.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.near_me_rounded, size: 13, color: color),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              "Area: $area (No cross-area repetition)",
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppTheme.textSlateSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    // Real-time dynamic totals for this day (Zero overflow via horizontal scroll)
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.borderBlueGrey),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildMiniStat(
                              Icons.flag_rounded,
                              daySummary["stops"]!,
                            ),
                            const SizedBox(width: 16),
                            _buildMiniStat(
                              Icons.straighten_rounded,
                              daySummary["km"]!,
                            ),
                            const SizedBox(width: 16),
                            _buildMiniStat(
                              Icons.schedule_rounded,
                              daySummary["time"]!,
                            ),
                            const SizedBox(width: 16),
                            _buildMiniStat(
                              Icons.currency_rupee_rounded,
                              daySummary["cost"]!,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ── Start Point Departure Row ──────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: AppTheme.coastalBlue,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.near_me_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Start: $startName",
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textSlatePrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            "Departs at $departureTime",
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

              // ── Attractions Timeline & Legs ────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 16),
                child: Column(
                  children: [
                    if (attractions.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.explore_outlined,
                              color: AppTheme.textSlateMuted,
                              size: 30,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isEditingItinerary
                                  ? "This day is open for plans"
                                  : "No places planned for this day yet",
                              style: const TextStyle(
                                color: AppTheme.textSlateSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      _buildActivityTimeline(
                        attractions: attractions,
                        rawLegs: rawLegs,
                        legOffset: legOffset,
                        dayColor: color,
                        dayNumber: dayNum,
                      ),
                    if (isEditingItinerary)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                        child: SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => _addItineraryActivity(dayNum),
                            icon: const Icon(Icons.add_location_alt_outlined),
                            label: const Text("Add a place to this day"),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: color,
                              side: BorderSide(
                                color: color.withValues(alpha: 0.35),
                              ),
                              backgroundColor: color.withValues(alpha: 0.04),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildActivityTimeline({
    required List attractions,
    required List rawLegs,
    required int legOffset,
    required Color dayColor,
    required int dayNumber,
  }) {
    Widget buildActivity(int index) {
      final place = attractions[index];
      final globalLegIdx = legOffset + index;
      final leg = globalLegIdx < itineraryLegs.length
          ? itineraryLegs[globalLegIdx]
          : index < rawLegs.length
          ? ItineraryLeg.fromMap(Map<String, dynamic>.from(rawLegs[index]))
          : null;

      return Column(
        key: ValueKey(
          "day-$dayNumber-place-$index-${(place is Map ? place["name"] : "").toString().toLowerCase()}",
        ),
        children: [
          if (leg != null) _buildLegRow(leg, globalLegIdx, dayColor),
          _buildPlaceCard(
            place,
            index + 1,
            dayColor,
            dayNumber,
            isEditing: isEditingItinerary,
            activityIndex: index,
          ),
        ],
      );
    }

    if (isEditingItinerary) {
      return ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        itemCount: attractions.length,
        onReorderItem: (oldIndex, newIndex) =>
            _reorderItineraryActivities(dayNumber, oldIndex, newIndex),
        itemBuilder: (context, index) => buildActivity(index),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: attractions.length,
      itemBuilder: (context, index) => buildActivity(index),
    );
  }

  Widget _buildMiniStat(IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: AppTheme.textSlateSecondary),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: AppTheme.textSlatePrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildPlaceCard(
    dynamic placeMap,
    int index,
    Color dayColor,
    int dayNum, {
    required bool isEditing,
    required int activityIndex,
  }) {
    final Map<dynamic, dynamic> place = placeMap is Map ? placeMap : {};
    final name = place["name"]?.toString() ?? "";
    final description = place["description"]?.toString() ?? "";
    final arrivalTime =
        place["arrivalTime"]?.toString() ?? place["time"]?.toString();
    final leaveTime = place["leaveTime"]?.toString();
    final duration = place["duration"]?.toString();
    final bestTime = place["bestTime"]?.toString();
    final openingHours = place["openingHours"]?.toString() ?? "check locally";

    final isExpanded = expandedStopNames.contains(name);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 34,
          child: Column(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: dayColor,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    "$index",
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
              if (isEditing)
                ReorderableDragStartListener(
                  index: activityIndex,
                  child: const Padding(
                    padding: EdgeInsets.only(top: 5),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 20,
                      color: AppTheme.textSlateMuted,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.borderBlueGrey),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x060F172A),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topCenter,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  setState(() {
                    if (isExpanded) {
                      expandedStopNames.remove(name);
                    } else {
                      expandedStopNames.add(name);
                    }
                  });
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textSlatePrimary,
                                  height: 1.25,
                                ),
                              ),
                              if (arrivalTime != null &&
                                  arrivalTime.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  leaveTime != null && leaveTime.isNotEmpty
                                      ? '$arrivalTime – $leaveTime'
                                      : arrivalTime,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.coastalBlueDark,
                                  ),
                                ),
                              ],
                              if (duration != null && duration.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.hourglass_bottom_rounded,
                                      size: 13,
                                      color: AppTheme.textSlateSecondary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      duration,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textSlateSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (isEditing)
                          PopupMenuButton<String>(
                            tooltip: "Activity options",
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.more_horiz_rounded,
                              color: AppTheme.textSlateSecondary,
                            ),
                            onSelected: (action) {
                              final activity = Map<String, dynamic>.from(place);
                              if (action == "edit") {
                                _editItineraryActivity(
                                  dayNum,
                                  activityIndex,
                                  activity,
                                );
                              } else if (action == "move") {
                                _moveItineraryActivity(
                                  dayNum,
                                  activityIndex,
                                  activity,
                                );
                              } else if (action == "remove") {
                                _removeItineraryActivity(
                                  dayNum,
                                  activityIndex,
                                  activity,
                                );
                              }
                            },
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: "edit",
                                child: ListTile(
                                  dense: true,
                                  leading: Icon(Icons.edit_outlined),
                                  title: Text("Edit details"),
                                ),
                              ),
                              PopupMenuItem(
                                value: "move",
                                child: ListTile(
                                  dense: true,
                                  leading: Icon(Icons.drive_file_move_outline),
                                  title: Text("Move to another day"),
                                ),
                              ),
                              PopupMenuItem(
                                value: "remove",
                                child: ListTile(
                                  dense: true,
                                  leading: Icon(Icons.delete_outline_rounded),
                                  title: Text("Remove place"),
                                ),
                              ),
                            ],
                          )
                        else
                          Icon(
                            isExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: AppTheme.textSlateSecondary,
                            size: 22,
                          ),
                      ],
                    ),

                    if (!isExpanded && description.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppTheme.textSlateSecondary,
                          height: 1.45,
                        ),
                      ),
                    ],

                    if (isExpanded) ...[
                      const Divider(
                        height: 22,
                        color: AppTheme.borderBlueGreyLight,
                      ),
                      if (description.isNotEmpty) ...[
                        Text(
                          description,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppTheme.textSlateSecondary,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.coastalBlueLight,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.schedule_rounded,
                                  size: 12,
                                  color: AppTheme.coastalBlueDark,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  "Hours: $openingHours",
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.coastalBlueDark,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (bestTime != null && bestTime.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.secondaryAmberLight,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.wb_sunny_outlined,
                                    size: 12,
                                    color: AppTheme.secondaryAmberDark,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    "Best: $bestTime",
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.secondaryAmberDark,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (duration != null && duration.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            "Suggested Stay: $duration",
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSlateSecondary,
                            ),
                          ),
                        ),
                      Row(
                        children: [
                          ElevatedButton.icon(
                            icon: const Icon(Icons.map_rounded, size: 14),
                            label: const Text(
                              "View on Map",
                              style: TextStyle(fontSize: 12),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: dayColor,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              visualDensity: VisualDensity.compact,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              elevation: 0,
                            ),
                            onPressed: () => _openMap(initialDay: dayNum),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ── Mode Color Helper ──
  Color _getModeColor(String mode) {
    switch (mode.toLowerCase()) {
      case 'walk':
        return AppTheme.modeWalk;
      case 'bus':
      case 'train':
      case 'metro':
      case 'transit':
        return AppTheme.modeTransit;
      case 'auto':
      case 'cab':
      case 'taxi':
      case 'drive':
        return AppTheme.modeCab;
      default:
        return AppTheme.coastalBlue;
    }
  }

  // ── Leg Row with Transport Chips & Step Details ──
  Widget _buildLegRow(ItineraryLeg leg, int legIndex, Color dayColor) {
    final options = _ensureCompleteOptions(leg);
    final defaultIdx = _determineDefaultOptionIndex(
      options,
      leg.distanceMeters,
    );
    final currentOptionIdx =
        (leg.selectedOptionIndex >= 0 &&
            leg.selectedOptionIndex < options.length)
        ? leg.selectedOptionIndex
        : defaultIdx;
    final activeOption = options[currentOptionIdx];
    final isExpanded = expandedLegIndices.contains('$legIndex');
    final activeModeColor = _getModeColor(activeOption.mode);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Timeline vertical connector line
        SizedBox(
          width: 34,
          child: Center(
            child: Container(
              width: 2.0,
              height: isExpanded ? 140 : 56,
              decoration: BoxDecoration(
                color: dayColor.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
        ),

        const SizedBox(width: 10),
        Expanded(
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceBlueGrey,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.borderBlueGrey),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Horizontal scrolling selectable chips for all transport modes
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List.generate(options.length, (optIdx) {
                      final opt = options[optIdx];
                      final isSelected = optIdx == currentOptionIdx;
                      final modeColor = _getModeColor(opt.mode);
                      final icon = _getTransportIcon(opt.mode);

                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          avatar: Icon(
                            icon,
                            size: 14,
                            color: isSelected ? Colors.white : modeColor,
                          ),
                          label: Text(
                            opt.transitLine ?? opt.title,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isSelected
                                  ? Colors.white
                                  : AppTheme.textSlatePrimary,
                            ),
                          ),
                          selected: isSelected,
                          selectedColor: modeColor,
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(
                              color: isSelected
                                  ? modeColor
                                  : AppTheme.borderBlueGrey,
                            ),
                          ),
                          onSelected: (sel) {
                            if (sel && legIndex < itineraryLegs.length) {
                              setState(() {
                                itineraryLegs[legIndex] = leg
                                    .copyWithSelectedOption(optIdx);

                                if (opt.mode == 'bus' ||
                                    opt.mode == 'train' ||
                                    opt.mode == 'metro' ||
                                    opt.mode == 'transit') {
                                  expandedLegIndices.add('$legIndex');
                                }
                              });
                              _saveCurrentItinerary();
                            }
                          },
                        ),
                      );
                    }),
                  ),
                ),

                const SizedBox(height: 8),
                Text(
                  '${activeOption.duration}  ·  ${activeOption.distance}  ·  ${activeOption.cost}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSlateSecondary,
                  ),
                ),

                // Transit details badge: bus number / metro, boarding stop, alighting stop, departure time
                if (activeOption.boardingStop != null ||
                    activeOption.departureTime != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.directions_transit_rounded,
                        size: 12,
                        color: activeModeColor,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          [
                            if (activeOption.boardingStop != null)
                              "Board at ${activeOption.boardingStop}",
                            if (activeOption.alightingStop != null)
                              "alight at ${activeOption.alightingStop}",
                            if (activeOption.stopCount != null)
                              "${activeOption.stopCount} stops",
                            if (activeOption.departureTime != null)
                              "Dep: ${activeOption.departureTime}",
                          ].join(" • "),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.textSlateSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],

                // Step-by-step transit details toggle & view
                const SizedBox(height: 8),
                InkWell(
                  onTap: () {
                    setState(() {
                      if (isExpanded) {
                        expandedLegIndices.remove('$legIndex');
                      } else {
                        expandedLegIndices.add('$legIndex');
                      }
                    });
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isExpanded
                            ? "Hide route steps"
                            : "View step-by-step directions",
                        style: TextStyle(
                          fontSize: 11,
                          color: activeModeColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 14,
                        color: activeModeColor,
                      ),
                    ],
                  ),
                ),

                if (isExpanded) ...[
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.borderBlueGrey),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: _buildStepByStepWidgets(activeOption, leg),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  // Helper to build step-by-step directions
  List<Widget> _buildStepByStepWidgets(TransportOption opt, ItineraryLeg leg) {
    if (opt.steps.isNotEmpty) {
      return opt.steps.map((st) {
        final isWalk = st.type.toLowerCase().contains('walk');
        final icon = isWalk
            ? Icons.directions_walk_rounded
            : _getTransportIcon(opt.mode);
        final color = isWalk ? AppTheme.modeWalk : _getModeColor(opt.mode);

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  st.instruction,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textSlatePrimary,
                  ),
                ),
              ),
              if (st.duration != null && st.duration!.isNotEmpty) ...[
                const SizedBox(width: 4),
                Text(
                  st.duration!,
                  style: const TextStyle(
                    fontSize: 10,
                    color: AppTheme.textSlateSecondary,
                  ),
                ),
              ],
            ],
          ),
        );
      }).toList();
    }

    if (opt.mode == 'bus' ||
        opt.mode == 'train' ||
        opt.mode == 'metro' ||
        opt.mode == 'transit') {
      final board = opt.boardingStop ?? 'Transit Stop';
      final alight = opt.alightingStop ?? leg.to;
      final line = opt.transitLine ?? 'Transit';

      return [
        _buildSynthesizedStepRow(
          Icons.directions_walk_rounded,
          AppTheme.modeWalk,
          "Walk to $board",
        ),
        _buildSynthesizedStepRow(
          _getTransportIcon(opt.mode),
          AppTheme.modeTransit,
          "Board $line at $board${opt.stopCount != null ? ' (${opt.stopCount} stops)' : ''}",
        ),
        _buildSynthesizedStepRow(
          Icons.transfer_within_a_station_rounded,
          AppTheme.modeTransit,
          "Get off at $alight",
        ),
        _buildSynthesizedStepRow(
          Icons.directions_walk_rounded,
          AppTheme.modeWalk,
          "Walk to destination: ${leg.to}",
        ),
      ];
    }

    if (opt.mode == 'walk') {
      return [
        _buildSynthesizedStepRow(
          Icons.directions_walk_rounded,
          AppTheme.modeWalk,
          "Walk directly from ${leg.from} to ${leg.to} (${opt.distance}, ~${opt.duration})",
        ),
      ];
    }

    return [
      _buildSynthesizedStepRow(
        opt.mode == 'auto' ? Icons.electric_rickshaw : Icons.local_taxi_rounded,
        AppTheme.modeCab,
        "Hail ${opt.title} to ${leg.to} (${opt.distance}, ~${opt.duration})",
      ),
      _buildSynthesizedStepRow(
        Icons.info_outline_rounded,
        AppTheme.textSlateSecondary,
        "Fare based on standard meter rates (${opt.cost}). Pay directly or via meter.",
      ),
    ];
  }

  Widget _buildSynthesizedStepRow(IconData icon, Color color, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.textSlatePrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Shimmer Skeleton Loader ─────────────────────────────────
  Widget _buildSkeletonTimeline() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildShimmerBox(height: 38, width: double.infinity, radius: 12),
          const SizedBox(height: 16),
          for (int i = 0; i < 3; i++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    _buildShimmerBox(height: 32, width: 32, radius: 16),
                    const SizedBox(height: 4),
                    _buildShimmerBox(height: 70, width: 2.5, radius: 2),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildShimmerBox(height: 20, width: 140, radius: 6),
                      const SizedBox(height: 8),
                      _buildShimmerBox(
                        height: 14,
                        width: double.infinity,
                        radius: 4,
                      ),
                      const SizedBox(height: 6),
                      _buildShimmerBox(height: 14, width: 180, radius: 4),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _buildShimmerBox(height: 24, width: 80, radius: 12),
                          const SizedBox(width: 8),
                          _buildShimmerBox(height: 24, width: 80, radius: 12),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _buildShimmerBox({
    required double height,
    required double width,
    double radius = 8,
  }) {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, child) {
        return Container(
          height: height,
          width: width,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              colors: [
                Colors.grey.shade200,
                Colors.grey.shade100,
                Colors.grey.shade200,
              ],
              stops: [
                (_shimmerAnimation.value - 0.3).clamp(0.0, 1.0),
                _shimmerAnimation.value.clamp(0.0, 1.0),
                (_shimmerAnimation.value + 0.3).clamp(0.0, 1.0),
              ],
            ),
          ),
        );
      },
    );
  }

  // ── Bottom Floating Route Map Bar (Zero overflow guaranteed via Flexible) ──
  Widget _buildBottomNavigationBar() {
    if (isEditingItinerary) {
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Color(0x140F172A),
              blurRadius: 12,
              offset: Offset(0, -3),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: isSavingItineraryEdits
                      ? null
                      : _cancelItineraryEditing,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text("Cancel"),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: ElevatedButton.icon(
                  onPressed: isSavingItineraryEdits
                      ? null
                      : _saveItineraryEdits,
                  icon: isSavingItineraryEdits
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded),
                  label: Text(
                    isSavingItineraryEdits ? "Saving..." : "Save Changes",
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.coastalBlue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: const [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 12,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        child: Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                icon: const Icon(Icons.map_rounded, color: Colors.white),
                label: Flexible(
                  child: Text(
                    selectedDayTab == 0
                        ? "View Full Route Map (${itineraryMapPlaces.length} Stops)"
                        : "View Day $selectedDayTab on Map",
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: selectedDayTab == 0
                      ? AppTheme.coastalBlue
                      : _getDayColor(selectedDayTab),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                onPressed: () => _openMap(initialDay: selectedDayTab),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Inspiring Empty State ──────────────────────────────────
  Widget _buildEmptyState() {
    return Container(
      margin: const EdgeInsets.all(20),
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.borderBlueGrey),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: const BoxDecoration(
              color: AppTheme.coastalBlueLight,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.explore_rounded,
              size: 48,
              color: AppTheme.coastalBlue,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            "Ready to Explore?",
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppTheme.textSlatePrimary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            "Confirm your starting departure point above, select your favorite interests, and generate an area-clustered day-by-day travel itinerary with live routes and opening hours.",
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: AppTheme.textSlateSecondary,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityEditorDialogLifecycle extends StatefulWidget {
  const _ActivityEditorDialogLifecycle({
    required this.controllers,
    required this.onClosing,
    required this.child,
  });

  final List<TextEditingController> controllers;
  final VoidCallback onClosing;
  final Widget child;

  @override
  State<_ActivityEditorDialogLifecycle> createState() =>
      _ActivityEditorDialogLifecycleState();
}

class _ActivityEditorDialogLifecycleState
    extends State<_ActivityEditorDialogLifecycle> {
  bool _closingNotified = false;

  void _notifyClosing() {
    if (_closingNotified) return;
    _closingNotified = true;
    widget.onClosing();
  }

  @override
  void dispose() {
    _notifyClosing();
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _notifyClosing();
      },
      child: widget.child,
    );
  }
}
