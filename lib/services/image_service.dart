import 'dart:convert';
import 'package:http/http.dart' as http;

class ImageService {
  static const String accessKey = "8F8VHaiMkTr-KvusJywGSpyAsHvE82blFdp8y0Vehhc";

  Future<String?> getCoverImage(String city) async {
    final url = Uri.parse(
      "https://api.unsplash.com/search/photos"
      "?query=$city travel"
      "&per_page=1",
    );

    final response = await http.get(
      url,
      headers: {"Authorization": "Client-ID $accessKey"},
    );

    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body);
    if (data is! Map) return null;

    final results = data["results"];
    if (results is! List || results.isEmpty || results.first is! Map) {
      return null;
    }

    final urls = results.first["urls"];
    return urls is Map ? urls["regular"] as String? : null;
  }
}
