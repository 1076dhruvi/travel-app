
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class RoutingService {
  Future<dynamic> getRoute({
    required Map<String, dynamic> start,
    required Map<String, dynamic> end,
  }) async {
    final url = Uri.parse(AppConfig.routingOptimizeUrl);

    final response = await http.post(
      url,
      headers: {"Content-Type": "application/json"},
      body: jsonEncode({
        "start": start,
        "end": end,
      }),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception("Failed to fetch route");
    }
  }
}
