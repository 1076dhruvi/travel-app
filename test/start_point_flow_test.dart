import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:trip_dashboard/models/itinerary.dart';
import 'package:trip_dashboard/services/geocoding_service.dart';
import 'package:trip_dashboard/services/google_places_service.dart';
import 'package:trip_dashboard/services/itinerary_service.dart';

void main() {
  test(
    'selected Geoapify start point is sent to itinerary generation',
    () async {
      Map<String, dynamic>? receivedStartPoint;
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/places/start-point-autocomplete')) {
          final searchPayload =
              jsonDecode(request.body) as Map<String, dynamic>;
          expect(searchPayload['input'], 'Hotel Taj');
          expect(searchPayload['destination'], 'Mumbai');
          return http.Response(
            jsonEncode({
              'success': true,
              'predictions': [
                {
                  'placeId': 'geo-place-1',
                  'primaryText': 'Hotel Taj',
                  'secondaryText': 'Mumbai, India',
                  'fullText': 'Hotel Taj, Mumbai, India',
                  'lat': 18.9217,
                  'lon': 72.8333,
                },
                {
                  'placeId': 'missing-coordinates',
                  'primaryText': 'Unresolved place',
                },
              ],
            }),
            200,
          );
        }

        if (request.url.path.endsWith('/itinerary/generate')) {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          receivedStartPoint = Map<String, dynamic>.from(
            payload['startPoint'] as Map,
          );
          return http.Response(
            jsonEncode({'success': true, 'itinerary': []}),
            200,
          );
        }

        return http.Response('Not found', 404);
      });

      try {
        final suggestions = await GeocodingService(
          client: client,
        ).searchStartPointSuggestions('Hotel Taj', destination: 'Mumbai');
        expect(suggestions, hasLength(1));

        final selected = PlacePrediction.fromMap(suggestions.single);
        final startPoint = StartPoint(
          name: selected.primaryText,
          latitude: selected.lat!,
          longitude: selected.lon!,
          source: 'search',
        );

        await ItineraryService(client: client).generateItinerary(
          destination: 'Mumbai',
          days: 1,
          interests: const ['history'],
          startPoint: {
            'name': startPoint.name,
            'lat': startPoint.lat,
            'lon': startPoint.lng,
            'source': startPoint.source,
          },
        );

        expect(receivedStartPoint, {
          'name': 'Hotel Taj',
          'lat': 18.9217,
          'lon': 72.8333,
          'source': 'search',
        });
      } finally {
        client.close();
      }
    },
  );
}
