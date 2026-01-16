import 'dart:convert';
import 'package:http/http.dart' as http;

class AIService {
  static const String _baseUrl =
      'https://openrouter.ai/api/v1/chat/completions';
  static const String _apiKey = String.fromEnvironment('OPENROUTER_API_KEY');

  static Future<String?> getMealSuggestion(String pantryItems) async {
    try {
      final response = await http.post(
        Uri.parse(_baseUrl),
        headers: {
          'Authorization': 'Bearer $_apiKey',
          'Content-Type': 'application/json',
          'HTTP-Referer': 'https://yourapp.com', // optional, for analytics
          'X-Title': 'WhatsForDinnerApp', // optional
        },
        body: jsonEncode({
          "model": "anthropic/claude-3-sonnet",
          "messages": [
            {"role": "user", "content": "Suggest a meal using: $pantryItems"},
          ],
          "max_tokens": 500,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return data['choices'][0]['message']['content'];
      } else {
        print("AI Error: ${data['error']['message']}");
        return "Failed to get suggestions. Try again later.";
      }
    } catch (e) {
      print("AI Exception: $e");
      return "Error occurred. Please check your network or API key.";
    }
  }
}
