import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class GeocodingService {
  static const String apiKey = "70101d58fc2d4441a91d29558f9157bb";
  static const Duration _nominatimCacheDuration = Duration(minutes: 5);
  static final Map<String, _NominatimSearchCache> _nominatimCache = {};
  static final Map<String, Future<List<Map<String, dynamic>>>>
  _nominatimRequests = {};
  static Future<void> _nominatimRequestQueue = Future<void>.value();
  static DateTime? _lastNominatimRequestAt;

  final http.Client? _client;

  GeocodingService({http.Client? client}) : _client = client;

  Future<List<Map<String, dynamic>>> searchStartPointSuggestions(
    String query, {
    String destination = '',
  }) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) return [];

    try {
      final url = Uri.parse(
        '${AppConfig.apiBaseUrl}/places/start-point-autocomplete',
      );
      final response =
          await (_client?.post(
                    url,
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode({
                      'input': trimmedQuery,
                      'destination': destination,
                    }),
                  ) ??
                  http.post(
                    url,
                    headers: {'Content-Type': 'application/json'},
                    body: jsonEncode({
                      'input': trimmedQuery,
                      'destination': destination,
                    }),
                  ))
              .timeout(const Duration(seconds: 8));
      final decoded = jsonDecode(response.body);
      if (response.statusCode == 200 &&
          decoded is Map &&
          decoded['success'] == true) {
        final predictions = decoded['predictions'] as List? ?? [];
        final validPredictions = <Map<String, dynamic>>[];
        for (final item in predictions.whereType<Map>()) {
          final prediction = Map<String, dynamic>.from(item);
          final lat = _parseCoordinate(prediction['lat'], -90, 90);
          final lon = _parseCoordinate(prediction['lon'], -180, 180);
          if (lat == null || lon == null) continue;
          prediction['lat'] = lat;
          prediction['lon'] = lon;
          validPredictions.add(prediction);
        }
        if (validPredictions.isNotEmpty) return validPredictions;
      } else {
        debugPrint(
          'Starting-point provider returned ${response.statusCode}; trying Nominatim.',
        );
      }
    } catch (error) {
      debugPrint(
        'Starting-point provider unavailable; trying Nominatim: $error',
      );
    }

    final nominatimQuery =
        destination.trim().isEmpty ||
            trimmedQuery.toLowerCase().contains(
              destination.trim().toLowerCase(),
            )
        ? trimmedQuery
        : '$trimmedQuery, ${destination.trim()}';
    return searchPlacesNominatim(nominatimQuery);
  }

  Future<List<Map<String, dynamic>>> searchPlaces(String query) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) return [];

    final encodedQuery = Uri.encodeQueryComponent(trimmedQuery);
    final url = Uri.parse(
      "https://api.geoapify.com/v1/geocode/autocomplete"
      "?text=$encodedQuery&limit=10&apiKey=$apiKey",
    );

    try {
      final response = await (_client?.get(url) ?? http.get(url)).timeout(
        const Duration(seconds: 6),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final features = data is Map ? data["features"] as List? ?? [] : [];
        final results = <Map<String, dynamic>>[];

        for (final feature in features.whereType<Map>()) {
          final properties = feature["properties"];
          if (properties is! Map) continue;
          final lat = _parseCoordinate(properties["lat"], -90, 90);
          final lon = _parseCoordinate(properties["lon"], -180, 180);
          if (lat == null || lon == null) continue;
          final cleanName = _createCleanName(
            Map<String, dynamic>.from(properties),
          );
          if (cleanName.isEmpty) continue;
          results.add({"name": cleanName, "lat": lat, "lon": lon});
        }
        if (results.isNotEmpty) return results;
      } else {
        debugPrint('Geoapify search returned ${response.statusCode}.');
      }
    } catch (error) {
      debugPrint('Geoapify search unavailable; trying Nominatim: $error');
    }

    return searchPlacesNominatim(trimmedQuery);
  }

  Future<List<Map<String, dynamic>>> searchPlacesNominatim(
    String query, {
    int limit = 6,
  }) async {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) return [];
    final safeLimit = limit < 1 ? 1 : (limit > 10 ? 10 : limit);
    final cacheKey = '${trimmedQuery.toLowerCase()}|$safeLimit';
    final cached = _nominatimCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.savedAt) < _nominatimCacheDuration) {
      return _copyPlaces(cached.places);
    }

    final pending = _nominatimRequests[cacheKey];
    if (pending != null) return _copyPlaces(await pending);

    final request = _fetchNominatimPlaces(trimmedQuery, safeLimit);
    _nominatimRequests[cacheKey] = request;
    try {
      final places = await request;
      if (places.isNotEmpty) {
        _nominatimCache[cacheKey] = _NominatimSearchCache(
          savedAt: DateTime.now(),
          places: places,
        );
      }
      return _copyPlaces(places);
    } finally {
      if (identical(_nominatimRequests[cacheKey], request)) {
        _nominatimRequests.remove(cacheKey);
      }
    }
  }

  Future<List<Map<String, dynamic>>> _fetchNominatimPlaces(
    String query,
    int limit,
  ) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'jsonv2',
      'addressdetails': '1',
      'namedetails': '1',
      'limit': '$limit',
    });

    try {
      final response = await _getNominatim(uri);
      if (response.statusCode != 200) {
        debugPrint('Nominatim search returned ${response.statusCode}.');
        return [];
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) return [];
      final results = <Map<String, dynamic>>[];

      for (final item in decoded.whereType<Map>()) {
        final place = Map<String, dynamic>.from(item);
        final latitude = _parseCoordinate(place['lat'], -90, 90);
        final longitude = _parseCoordinate(place['lon'], -180, 180);
        if (latitude == null || longitude == null) continue;

        final displayName = place['display_name']?.toString().trim() ?? '';
        final namedetails = place['namedetails'];
        final name = place['name']?.toString().trim().isNotEmpty == true
            ? place['name'].toString().trim()
            : namedetails is Map &&
                  namedetails['name']?.toString().trim().isNotEmpty == true
            ? namedetails['name'].toString().trim()
            : (displayName.isEmpty ? '' : displayName.split(',').first.trim());
        if (name.isEmpty) continue;
        final secondaryText = displayName.startsWith(name)
            ? displayName
                  .substring(name.length)
                  .replaceFirst(RegExp(r'^,\s*'), '')
            : displayName;
        final osmId =
            place['osm_id']?.toString() ?? place['place_id']?.toString();
        final osmType = place['osm_type']?.toString() ?? 'place';

        results.add({
          'placeId': osmId == null ? '' : 'nominatim:$osmType:$osmId',
          'primaryText': name,
          'secondaryText': secondaryText,
          'fullText': displayName.isEmpty ? name : displayName,
          'name': displayName.isEmpty ? name : displayName,
          'lat': latitude,
          'lon': longitude,
        });
      }

      return results;
    } catch (error) {
      debugPrint('Nominatim search failed: $error');
      return [];
    }
  }

  Future<http.Response> _getNominatim(Uri uri) {
    final completer = Completer<http.Response>();
    _nominatimRequestQueue = _nominatimRequestQueue.then((_) async {
      final lastRequestAt = _lastNominatimRequestAt;
      if (lastRequestAt != null) {
        final remaining =
            const Duration(seconds: 1) -
            DateTime.now().difference(lastRequestAt);
        if (remaining > Duration.zero) await Future<void>.delayed(remaining);
      }
      _lastNominatimRequestAt = DateTime.now();

      try {
        final headers = {
          'User-Agent':
              'SmartTravelCompanion/1.0 (https://github.com/1076dhruvi/travel-app)',
          'Accept': 'application/json',
        };
        final response =
            await (_client?.get(uri, headers: headers) ??
                    http.get(uri, headers: headers))
                .timeout(const Duration(seconds: 8));
        completer.complete(response);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  static double? _parseCoordinate(
    dynamic value,
    double minimum,
    double maximum,
  ) {
    final coordinate = value is num
        ? value.toDouble()
        : double.tryParse('$value');
    if (coordinate == null ||
        !coordinate.isFinite ||
        coordinate < minimum ||
        coordinate > maximum) {
      return null;
    }
    return coordinate;
  }

  static List<Map<String, dynamic>> _copyPlaces(
    List<Map<String, dynamic>> places,
  ) => places.map((place) => Map<String, dynamic>.from(place)).toList();

  String _createCleanName(Map<String, dynamic> properties) {
    final name = properties["name"]?.toString().trim() ?? "";
    final city = properties["city"]?.toString().trim() ?? "";
    final state = properties["state"]?.toString().trim() ?? "";
    final country = properties["country"]?.toString().trim() ?? "";

    final parts = <String>[];

    // Priority 1: Include specific location/attraction name
    if (name.isNotEmpty) {
      parts.add(name);
    }

    // Priority 2: Add city if it's different from the place name
    if (city.isNotEmpty && city.toLowerCase() != name.toLowerCase()) {
      parts.add(city);
    }

    // Priority 3: Add state
    if (state.isNotEmpty &&
        state.toLowerCase() != name.toLowerCase() &&
        state.toLowerCase() != city.toLowerCase()) {
      parts.add(state);
    }

    // Priority 4: Add country
    if (country.isNotEmpty) {
      parts.add(country);
    }

    return parts.join(", ");
  }

  // Used across the app for fallback coordinates lookup
  Future<Map<String, double>?> getCoordinates(String location) async {
    final trimmedLocation = location.trim();
    if (trimmedLocation.isEmpty) return null;
    final encodedLocation = Uri.encodeQueryComponent(trimmedLocation);

    final url = Uri.parse(
      "https://api.geoapify.com/v1/geocode/search"
      "?text=$encodedLocation"
      "&limit=1"
      "&apiKey=$apiKey",
    );

    try {
      final response = await (_client?.get(url) ?? http.get(url)).timeout(
        const Duration(seconds: 6),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final features = data is Map ? data["features"] as List? ?? [] : [];

        for (final feature in features.whereType<Map>()) {
          final properties = feature["properties"];
          if (properties is! Map) continue;
          final lat = _parseCoordinate(properties["lat"], -90, 90);
          final lon = _parseCoordinate(properties["lon"], -180, 180);
          if (lat != null && lon != null) {
            return {"lat": lat, "lon": lon};
          }
        }
      } else {
        debugPrint(
          'Geoapify coordinate search returned ${response.statusCode}.',
        );
      }
    } catch (error) {
      debugPrint('Geoapify coordinate search unavailable: $error');
    }

    final places = await searchPlacesNominatim(trimmedLocation, limit: 1);
    if (places.isEmpty) return null;
    return {
      'lat': places.first['lat'] as double,
      'lon': places.first['lon'] as double,
    };
  }
}

class _NominatimSearchCache {
  const _NominatimSearchCache({required this.savedAt, required this.places});

  final DateTime savedAt;
  final List<Map<String, dynamic>> places;
}
