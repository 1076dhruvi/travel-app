import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:http/http.dart' as http;
import 'geocoding_service.dart';

double? _parseCoordinate(dynamic value, double minimum, double maximum) {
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

class PlacePrediction {
  final String placeId;
  final String primaryText;
  final String secondaryText;
  final String fullText;
  final double? lat;
  final double? lon;

  PlacePrediction({
    required this.placeId,
    required this.primaryText,
    required this.secondaryText,
    required this.fullText,
    this.lat,
    this.lon,
  });

  factory PlacePrediction.fromMap(Map<String, dynamic> map) {
    return PlacePrediction(
      placeId: map['placeId']?.toString() ?? '',
      primaryText:
          map['primaryText']?.toString() ??
          map['structured_formatting']?['main_text']?.toString() ??
          map['description']?.toString() ??
          '',
      secondaryText:
          map['secondaryText']?.toString() ??
          map['structured_formatting']?['secondary_text']?.toString() ??
          '',
      fullText:
          map['fullText']?.toString() ?? map['description']?.toString() ?? '',
      lat: _parseCoordinate(map['lat'], -90, 90),
      lon: _parseCoordinate(map['lon'], -180, 180),
    );
  }
}

class GooglePlacesService {
  static final Map<String, List<PlacePrediction>> _autocompleteCache = {};
  static final Map<String, Future<List<PlacePrediction>>>
  _autocompleteRequests = {};
  static final Map<String, Map<String, dynamic>> _detailsCache = {};

  final GeocodingService _geocodingService;
  final http.Client? _client;
  final Future<String?> Function()? _apiKeyProvider;
  String? _cachedApiKey;
  bool _apiKeyLookupCompleted = false;
  Future<String?>? _apiKeyLookup;

  GooglePlacesService({
    GeocodingService? geocodingService,
    http.Client? client,
    Future<String?> Function()? apiKeyProvider,
  }) : _geocodingService = geocodingService ?? GeocodingService(),
       _client = client,
       _apiKeyProvider = apiKeyProvider;

  String get _baseUrl {
    if (kIsWeb) return 'http://localhost:3000';

    try {
      if (Platform.isAndroid) return 'http://10.0.2.2:3000';
    } catch (_) {}

    return 'http://localhost:3000';
  }

  /// Retrieves the Google API key from the environment or backend.
  Future<String?> getApiKey() async {
    if (_apiKeyProvider != null) return _apiKeyProvider();

    const envKey = String.fromEnvironment(
      'GOOGLE_PLACES_API_KEY',
      defaultValue: String.fromEnvironment('GOOGLE_API_KEY'),
    );

    if (envKey.isNotEmpty) return envKey;

    if (_apiKeyLookupCompleted) {
      return _cachedApiKey;
    }

    return _apiKeyLookup ??= _loadApiKey();
  }

  Future<String?> _loadApiKey() async {
    try {
      final res =
          await (_client?.get(Uri.parse('$_baseUrl/api/places/key')) ??
                  http.get(Uri.parse('$_baseUrl/api/places/key')))
              .timeout(const Duration(seconds: 4));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);

        if (data['apiKey'] != null && data['apiKey'].toString().isNotEmpty) {
          _cachedApiKey = data['apiKey'].toString();
        }
      }
    } catch (e) {
      debugPrint('[Google Places API Key Error]: $e');
    } finally {
      _apiKeyLookupCompleted = true;
    }

    return _cachedApiKey;
  }

  /// Autocomplete using Google Places API (New).
  Future<List<PlacePrediction>> getAutocomplete(
    String query, {
    String? sessionToken,
    void Function(int status, String userMessage, String bodySnippet)? onError,
  }) async {
    final cleanQuery = query.trim();

    if (cleanQuery.isEmpty) return [];

    final cacheKey = cleanQuery.toLowerCase();

    if (_autocompleteCache.containsKey(cacheKey)) {
      return _autocompleteCache[cacheKey]!;
    }

    final pending = _autocompleteRequests[cacheKey];
    if (pending != null) return pending;

    final request = _loadAutocomplete(
      cleanQuery,
      sessionToken: sessionToken,
      onError: onError,
    );
    _autocompleteRequests[cacheKey] = request;
    try {
      final results = await request;
      if (results.isNotEmpty) _autocompleteCache[cacheKey] = results;
      return results;
    } finally {
      if (identical(_autocompleteRequests[cacheKey], request)) {
        _autocompleteRequests.remove(cacheKey);
      }
    }
  }

  Future<List<PlacePrediction>> _loadAutocomplete(
    String cleanQuery, {
    String? sessionToken,
    void Function(int status, String userMessage, String bodySnippet)? onError,
  }) async {
    int? googleErrorStatus;
    String? googleErrorMessage;
    String? googleErrorBody;
    final apiKey = await getApiKey();

    if (apiKey != null && apiKey.isNotEmpty) {
      try {
        final url = Uri.parse(
          'https://places.googleapis.com/v1/places:autocomplete',
        );
        final bodyPayload = <String, dynamic>{
          'input': cleanQuery,
          'includedRegionCode': 'in',
          if (sessionToken != null && sessionToken.isNotEmpty)
            'sessionToken': sessionToken,
          'locationBias': {
            'circle': {
              'center': {'latitude': 19.076, 'longitude': 72.8777},
              'radius': 50000.0,
            },
          },
        };
        final response =
            await (_client?.post(
                      url,
                      headers: {
                        'Content-Type': 'application/json',
                        'X-Goog-Api-Key': apiKey,
                      },
                      body: jsonEncode(bodyPayload),
                    ) ??
                    http.post(
                      url,
                      headers: {
                        'Content-Type': 'application/json',
                        'X-Goog-Api-Key': apiKey,
                      },
                      body: jsonEncode(bodyPayload),
                    ))
                .timeout(const Duration(seconds: 7));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final suggestions = data is Map
              ? data['suggestions'] as List? ?? []
              : [];
          final results = <PlacePrediction>[];
          for (final suggestion in suggestions.whereType<Map>()) {
            final pred = suggestion['placePrediction'];
            if (pred is! Map) continue;
            final rawPlace = pred['place']?.toString() ?? '';
            final rawId =
                pred['placeId']?.toString() ??
                (rawPlace.startsWith('places/')
                    ? rawPlace.substring(7)
                    : rawPlace);
            final structured = pred['structuredFormat'];
            final structuredFormat = structured is Map ? structured : const {};
            final mainText =
                _nestedText(structuredFormat['mainText']) ??
                _nestedText(pred['text']) ??
                '';
            final secondaryText =
                _nestedText(structuredFormat['secondaryText']) ?? '';
            final fullText = _nestedText(pred['text']) ?? mainText;
            if (fullText.isEmpty) continue;
            results.add(
              PlacePrediction(
                placeId: rawId.isNotEmpty ? rawId : rawPlace,
                primaryText: mainText.isNotEmpty ? mainText : fullText,
                secondaryText: secondaryText,
                fullText: fullText,
              ),
            );
          }
          if (results.isNotEmpty) return results;
        } else {
          googleErrorStatus = response.statusCode;
          googleErrorBody = response.body.length > 300
              ? response.body.substring(0, 300)
              : response.body;
          googleErrorMessage =
              'Places autocomplete returned status ${response.statusCode}.';
          final lower = response.body.toLowerCase();
          if (response.statusCode == 403 ||
              lower.contains('api_not_enabled') ||
              lower.contains('servicedisabled') ||
              lower.contains('not enabled')) {
            googleErrorMessage =
                "Google Cloud Places API (New) is not enabled for your project. "
                "Please enable 'Places API (New)' in Google Cloud Console.";
          }
          debugPrint(
            '[Places API Autocomplete Error] Status: '
            '${response.statusCode}, Body: $googleErrorBody',
          );
        }
      } catch (error) {
        googleErrorStatus = 500;
        googleErrorMessage = 'Failed to connect to Google Places API: $error';
        googleErrorBody = error.toString();
        debugPrint('[Google Places Autocomplete Exception]: $error');
      }
    }

    final fallback = await _geocodingService.searchPlacesNominatim(cleanQuery);
    final fallbackResults = fallback
        .map(PlacePrediction.fromMap)
        .where((prediction) => prediction.lat != null && prediction.lon != null)
        .toList();
    if (fallbackResults.isNotEmpty) return fallbackResults;

    if (googleErrorStatus != null) {
      onError?.call(
        googleErrorStatus,
        googleErrorMessage ?? 'Place search failed.',
        googleErrorBody ?? '',
      );
    }
    return [];
  }

  static String? _nestedText(dynamic value) {
    if (value is String) return value;
    if (value is Map) return value['text']?.toString();
    return null;
  }

  /// Retrieves place details using Google Places API (New).
  Future<Map<String, dynamic>?> getPlaceDetails(
    String placeId, {
    String? fallbackQuery,
    void Function(int status, String userMessage, String bodySnippet)? onError,
  }) async {
    if (placeId.isEmpty &&
        (fallbackQuery == null || fallbackQuery.trim().isEmpty)) {
      return null;
    }

    if (placeId.isNotEmpty && _detailsCache.containsKey(placeId)) {
      return _detailsCache[placeId];
    }

    int? googleErrorStatus;
    String? googleErrorMessage;
    String? googleErrorBody;
    final apiKey = placeId.isEmpty ? null : await getApiKey();
    if (apiKey != null && apiKey.isNotEmpty && placeId.isNotEmpty) {
      try {
        final normalizedId = placeId.startsWith('places/')
            ? placeId.substring(7)
            : placeId;
        final url = Uri.parse(
          'https://places.googleapis.com/v1/places/$normalizedId',
        );
        final response =
            await (_client?.get(
                      url,
                      headers: {
                        'X-Goog-Api-Key': apiKey,
                        'X-Goog-FieldMask': 'location,displayName',
                      },
                    ) ??
                    http.get(
                      url,
                      headers: {
                        'X-Goog-Api-Key': apiKey,
                        'X-Goog-FieldMask': 'location,displayName',
                      },
                    ))
                .timeout(const Duration(seconds: 7));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final loc = data is Map ? data['location'] : null;
          if (loc is Map) {
            final lat = _parseCoordinate(loc['latitude'], -90, 90);
            final lon = _parseCoordinate(loc['longitude'], -180, 180);
            if (lat != null && lon != null) {
              final name = _nestedText(data['displayName']);
              final result = {'lat': lat, 'lon': lon, 'name': name};
              _detailsCache[placeId] = result;
              return result;
            }
          }
          googleErrorStatus = 502;
          googleErrorMessage =
              'Place details response did not contain coordinates.';
          googleErrorBody = response.body.length > 300
              ? response.body.substring(0, 300)
              : response.body;
        } else {
          googleErrorStatus = response.statusCode;
          googleErrorBody = response.body.length > 300
              ? response.body.substring(0, 300)
              : response.body;
          googleErrorMessage =
              'Place details returned status ${response.statusCode}.';
          final lower = response.body.toLowerCase();
          if (response.statusCode == 403 ||
              lower.contains('api_not_enabled') ||
              lower.contains('servicedisabled') ||
              lower.contains('not enabled')) {
            googleErrorMessage =
                "Google Cloud Places API (New) is not enabled for your project. "
                "Please enable 'Places API (New)' in Google Cloud Console.";
          }
        }
      } catch (error) {
        googleErrorStatus = 500;
        googleErrorMessage =
            'Failed to connect to Google Places Details API: $error';
        googleErrorBody = error.toString();
        debugPrint('[Google Place Details Exception]: $error');
      }
    }

    final cleanFallbackQuery = fallbackQuery?.trim() ?? '';
    if (cleanFallbackQuery.isNotEmpty) {
      final fallback = await _geocodingService.searchPlacesNominatim(
        cleanFallbackQuery,
        limit: 1,
      );
      if (fallback.isNotEmpty) {
        final place = fallback.first;
        final lat = _parseCoordinate(place['lat'], -90, 90);
        final lon = _parseCoordinate(place['lon'], -180, 180);
        if (lat != null && lon != null) {
          final result = {
            'lat': lat,
            'lon': lon,
            'name': place['primaryText']?.toString() ?? cleanFallbackQuery,
          };
          if (placeId.isNotEmpty) _detailsCache[placeId] = result;
          return result;
        }
      }
    }

    if (googleErrorStatus != null) {
      onError?.call(
        googleErrorStatus,
        googleErrorMessage ?? 'Place details lookup failed.',
        googleErrorBody ?? '',
      );
    }
    return null;
  }

  /// Reverse geocodes coordinates to a place or neighbourhood name.
  Future<String?> reverseGeocode(double lat, double lon) async {
    try {
      final url = Uri.parse('$_baseUrl/api/places/reverse-geocode');

      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'lat': lat, 'lon': lon}),
          )
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        if (data['name'] != null) {
          return data['name'].toString();
        }
      }
    } catch (e) {
      debugPrint('[Google Places Reverse Geocode Error]: $e');
    }

    return 'Location (${lat.toStringAsFixed(3)}, ${lon.toStringAsFixed(3)})';
  }
}
