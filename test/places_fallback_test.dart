import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trip_dashboard/services/geocoding_service.dart';
import 'package:trip_dashboard/services/google_places_service.dart';

http.Response _nominatimResponse({
  String name = 'Fallback Place',
  String latitude = '19.1234',
  String longitude = '72.5678',
}) {
  return http.Response(
    jsonEncode([
      {
        'place_id': 12345,
        'osm_type': 'node',
        'osm_id': 67890,
        'name': name,
        'display_name': '$name, Mumbai, India',
        'lat': latitude,
        'lon': longitude,
      },
    ]),
    200,
  );
}

void main() {
  test('Nominatim results parse names and string coordinates', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'nominatim.openstreetmap.org');
      expect(request.headers['User-Agent'], contains('SmartTravelCompanion'));
      return _nominatimResponse();
    });

    try {
      final results = await GeocodingService(
        client: client,
      ).searchPlacesNominatim('unit place parsing test');

      expect(results, hasLength(1));
      expect(results.single['primaryText'], 'Fallback Place');
      expect(results.single['fullText'], 'Fallback Place, Mumbai, India');
      expect(results.single['lat'], 19.1234);
      expect(results.single['lon'], 72.5678);
    } finally {
      client.close();
    }
  });

  test(
    'starting-point search falls back to Nominatim and keeps coordinates',
    () async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/places/start-point-autocomplete')) {
          return http.Response('provider unavailable', 503);
        }
        if (request.url.host == 'nominatim.openstreetmap.org') {
          expect(
            request.url.queryParameters['q'],
            'unit start fallback, Mumbai',
          );
          return _nominatimResponse(name: 'Start Point');
        }
        return http.Response('Unexpected request', 500);
      });

      try {
        final results = await GeocodingService(client: client)
            .searchStartPointSuggestions(
              'unit start fallback',
              destination: 'Mumbai',
            );

        expect(results, hasLength(1));
        expect(results.single['primaryText'], 'Start Point');
        expect(results.single['lat'], 19.1234);
        expect(results.single['lon'], 72.5678);
      } finally {
        client.close();
      }
    },
  );

  test(
    'places search and detail lookup work without a Google API key',
    () async {
      final client = MockClient((request) async {
        if (request.url.host == 'nominatim.openstreetmap.org') {
          final query = request.url.queryParameters['q'];
          if (query == 'unit autocomplete fallback') {
            return _nominatimResponse(name: 'Autocomplete Place');
          }
          if (query == 'unit details fallback') {
            return _nominatimResponse(name: 'Details Place');
          }
        }
        return http.Response('Unexpected request', 500);
      });
      final geocodingService = GeocodingService(client: client);
      final service = GooglePlacesService(
        client: client,
        geocodingService: geocodingService,
        apiKeyProvider: () async => null,
      );
      var errorReported = false;

      try {
        final predictions = await service.getAutocomplete(
          'unit autocomplete fallback',
          onError: (_, _, _) => errorReported = true,
        );
        final details = await service.getPlaceDetails(
          'no-google-place-id',
          fallbackQuery: 'unit details fallback',
          onError: (_, _, _) => errorReported = true,
        );

        expect(predictions, hasLength(1));
        expect(predictions.single.primaryText, 'Autocomplete Place');
        expect(predictions.single.lat, 19.1234);
        expect(predictions.single.lon, 72.5678);
        expect(details, isNotNull);
        expect(details!['name'], 'Details Place');
        expect(details['lat'], 19.1234);
        expect(details['lon'], 72.5678);
        expect(errorReported, isFalse);
      } finally {
        client.close();
      }
    },
  );
}
