// All previous imports
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class WeeklyPlannerScreen extends StatefulWidget {
  @override
  _WeeklyPlannerScreenState createState() => _WeeklyPlannerScreenState();
}

class _WeeklyPlannerScreenState extends State<WeeklyPlannerScreen> {
  final List<String> days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  List<Map<String, dynamic>> pantryItems = [];
  bool isLoading = true;

  Map<String, Map<String, dynamic>> weeklyDinners = {};
  Map<String, bool> isRegenerating = {}; // tracks regeneration per day

  @override
  void initState() {
    super.initState();
    fetchPantryAndGenerateMeals();
  }

  Future<void> fetchPantryAndGenerateMeals() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid;
      if (uid == null) return;

      final pantrySnapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('pantry')
          .get();

      pantryItems = pantrySnapshot.docs.map((doc) {
        final data = doc.data();
        return {
          'name': data['name'] ?? '',
          'quantity': data['quantity'] ?? 0,
          'unit': data['unit'] ?? '',
        };
      }).toList();

      for (final day in days) {
        final savedMealDoc = await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('weekly_meals')
            .doc(day)
            .get();

        if (savedMealDoc.exists) {
          weeklyDinners[day] = savedMealDoc.data()!;
        } else {
          final dinner = await generateDinnerFromAI(day);
          weeklyDinners[day] = dinner;

          await FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('weekly_meals')
              .doc(day)
              .set(dinner);
        }

        isRegenerating[day] = false;
      }

      setState(() => isLoading = false);
    } catch (e) {
      print('❌ Error fetching pantry or AI meals: $e');
      setState(() => isLoading = false);
    }
  }

  Future<void> regenerateDinner(String day) async {
    setState(() {
      isRegenerating[day] = true;
    });

    final newDinner = await generateDinnerFromAI(day);

    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid;
    if (uid != null) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('weekly_meals')
          .doc(day)
          .set(newDinner);
    }

    setState(() {
      weeklyDinners[day] = newDinner;
      isRegenerating[day] = false;
    });
  }

  Future<Map<String, dynamic>> generateDinnerFromAI(String day) async {
    final pantryList = pantryItems
        .map((item) => '${item['name']} (${item['quantity']} ${item['unit']})')
        .join(', ');

    final prompt =
        '''
You are a smart Indian meal planner. Suggest a unique *dinner* recipe for **$day** using only the available pantry ingredients below.

Return result strictly as JSON, no extra text or markdown:

{
  "meal": "Dish name",
  "ingredients": [
    {"name": "ingredient1", "quantity": 100, "unit": "grams"},
    {"name": "ingredient2", "quantity": 1, "unit": "cup"}
  ],
  "recipe": "Step-by-step cooking instructions"
}

Pantry: $pantryList
''';

    final apiKey = dotenv.env['OPENROUTER_API_KEY'];
    if (apiKey == null) {
      return {'meal': 'API key missing', 'ingredients': []};
    }

    try {
      final response = await http.post(
        Uri.parse('https://openrouter.ai/api/v1/chat/completions'),
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'model': 'openai/gpt-3.5-turbo',
          'messages': [
            {'role': 'user', 'content': prompt},
          ],
          'temperature': 0.7,
          'max_tokens': 512,
        }),
      );

      if (response.statusCode != 200) {
        print('❌ Claude API error: ${response.body}');
        return {'meal': 'AI Error', 'ingredients': []};
      }

      var content = jsonDecode(
        response.body,
      )['choices'][0]['message']['content'].trim();
      content = content
          .replaceAll(RegExp(r'^```json'), '')
          .replaceAll(RegExp(r'^```|```$'), '');

      final parsed = jsonDecode(content);
      return {
        'meal': parsed['meal'],
        'ingredients': List<Map<String, dynamic>>.from(parsed['ingredients']),
        'recipe': parsed['recipe'],
      };
    } catch (e) {
      print('❌ Parsing error: $e');
      return {'meal': 'Could not parse meal', 'ingredients': []};
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly AI Dinner Planner')),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: days.length,
              itemBuilder: (context, index) {
                final day = days[index];
                final dinner = weeklyDinners[day] ?? {};
                final ingredients = dinner['ingredients'] ?? [];
                final recipe = dinner['recipe'] ?? '';
                final regenerating = isRegenerating[day] ?? false;

                return Card(
                  margin: const EdgeInsets.all(8),
                  child: ExpansionTile(
                    title: Text(
                      '$day - Dinner',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                      ),
                    ),
                    children: [
                      ListTile(
                        title: Text(
                          dinner['meal'] ?? 'No meal generated',
                          style: const TextStyle(fontSize: 16),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (ingredients.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              const Text(
                                'Ingredients:',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              ...ingredients.map<Widget>(
                                (item) => Text(
                                  '- ${item['name']} (${item['quantity']} ${item['unit']})',
                                ),
                              ),
                            ],
                            if (recipe.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              const Text(
                                'Recipe:',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(recipe),
                            ],
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              icon: regenerating
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.refresh),
                              label: const Text('Regenerate Dinner'),
                              onPressed: regenerating
                                  ? null
                                  : () => regenerateDinner(day),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
