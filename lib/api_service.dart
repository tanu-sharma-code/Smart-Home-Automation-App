
import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiService {
  // Address of your Dart Shelf backend
  static const String baseUrl = 'http://localhost:8080';

  // Get the light status from the backend
  static Future<String> getLightStatus() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/light'),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return 'Light status: ${data['light']}';
      } else {
        return 'Server error: ${response.statusCode}';
      }
    } catch (e) {
      return 'Connection failed. Is the server running?';
    }
  }
}
