import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class MealSuggestionScreen extends StatefulWidget {
  const MealSuggestionScreen({super.key});

  @override
  State<MealSuggestionScreen> createState() => _MealSuggestionScreenState();
}

class _MealSuggestionScreenState extends State<MealSuggestionScreen> {
  String? _suggestion;
  bool _loading = false;

  List<String> _pantryItems = [];
  List<String> _selectedItems = [];

  String _dietPreference = 'Veg';
  int _maxCalories = 500;

  final _calorieController = TextEditingController();

  final List<String> _nonVegKeywords = [
    'chicken',
    'egg',
    'mutton',
    'fish',
    'prawn',
    'meat',
    'beef',
    'lamb',
  ];

  @override
  void initState() {
    super.initState();
    _loadPantryItems();
  }

  Future<void> _loadPantryItems() async {
    final items = await _getPantryItems();
    setState(() {
      _pantryItems = items;
      _selectedItems = List.from(items);
    });
    _getMealSuggestion();
  }

  Future<List<String>> _getPantryItems() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final snapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('pantry')
        .get();

    return snapshot.docs
        .map((doc) => doc['name'].toString().toLowerCase())
        .toList();
  }

  bool _hasNonVegIngredient(List<String> items) {
    return items.any(
      (item) => _nonVegKeywords.any((nonVeg) => item.contains(nonVeg)),
    );
  }

  Future<void> _getMealSuggestion() async {
    setState(() {
      _loading = true;
      _suggestion = null;
    });

    if (_selectedItems.isEmpty) {
      setState(() {
        _loading = false;
        _suggestion = 'Please select some pantry ingredients.';
      });
      return;
    }

    if (_dietPreference == 'Non-Veg' && !_hasNonVegIngredient(_selectedItems)) {
      setState(() {
        _loading = false;
        _suggestion =
            'For Non-Veg meals, please select at least one non-veg item.';
      });
      return;
    }

    if (_dietPreference == 'Veg' && _hasNonVegIngredient(_selectedItems)) {
      setState(() {
        _loading = false;
        _suggestion =
            'You selected non-veg ingredients. Remove them for a Veg meal.';
      });
      return;
    }

    final prompt =
        """
Suggest a ${_dietPreference.toLowerCase()} dinner recipe using: ${_selectedItems.join(", ")}.
Keep it under ${_maxCalories > 0 ? "$_maxCalories calories" : "a reasonable amount of calories"}.
List ingredients used, steps, and give a dish name.
Only suggest ${_dietPreference.toLowerCase()} meals.
""";

    final apiKey = dotenv.env['OPENROUTER_API_KEY'];
    if (apiKey == null) {
      setState(() {
        _loading = false;
        _suggestion = 'Missing API key. Please configure it.';
      });
      return;
    }

    final response = await http.post(
      Uri.parse("https://openrouter.ai/api/v1/chat/completions"),
      headers: {
        "Authorization": "Bearer $apiKey",
        "Content-Type": "application/json",
      },
      body: jsonEncode({
        "model": "anthropic/claude-3-sonnet",
        "messages": [
          {
            "role": "system",
            "content":
                "You are a helpful and creative AI that suggests Indian and global meal recipes.",
          },
          {"role": "user", "content": prompt},
        ],
        "temperature": 0.7,
        "max_tokens": 512,
      }),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final content = data['choices'][0]['message']['content'];

      setState(() {
        _suggestion = content.trim();
        _loading = false;
      });

      await FirebaseFirestore.instance
          .collection('users')
          .doc(FirebaseAuth.instance.currentUser?.uid)
          .collection('suggestion_history')
          .add({
            'suggestion': _suggestion,
            'timestamp': Timestamp.now(),
            'ingredients_used': _selectedItems,
            'diet': _dietPreference,
            'max_calories': _maxCalories,
          });
    } else {
      print('OpenRouter Error: ${response.body}');
      setState(() {
        _suggestion = 'Failed to get suggestion. Try again.';
        _loading = false;
      });
    }
  }

  Future<void> _deductUsedIngredients() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final pantryRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('pantry');

    final pantrySnapshot = await pantryRef.get();

    for (final doc in pantrySnapshot.docs) {
      final data = doc.data();
      final name = data['name'].toString().toLowerCase();
      final quantity = data['quantity'];
      final unit = data['unit'];

      if (_selectedItems.contains(name)) {
        double newQuantity = (quantity - 1).clamp(0, double.infinity);
        await pantryRef.doc(doc.id).update({'quantity': newQuantity});
      }
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pantry updated based on recipe taken.')),
    );

    _loadPantryItems(); // Reload updated list
  }

  double _normalizeToKg(double quantity, String unit) {
    unit = unit.toLowerCase();
    if (unit == 'g' || unit == 'gram' || unit == 'grams')
      return quantity / 1000;
    if (unit == 'kg' || unit == 'kilogram' || unit == 'kilograms')
      return quantity;
    return quantity; // fallback: assume already in kg
  }

  Future<void> _takeRecipe() async {
    if (_suggestion == null) return;

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final pantryRef = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('pantry');

    final pantrySnapshot = await pantryRef.get();
    final pantryDocs = pantrySnapshot.docs;

    final lines = _suggestion!.split('\n');

    bool inIngredientSection = false;

    // Regex to match quantities, including fractional
    final ingredientPattern = RegExp(
      r'^[-•]?\s*(\d+\/\d+|\d+(?:\.\d+)?)?\s*([a-zA-Z]+)?\s*(.*)',
      caseSensitive: false,
    );

    for (final line in lines) {
      final trimmed = line.trim();

      // Detect start of ingredients section
      if (trimmed.toLowerCase().startsWith('ingredients')) {
        inIngredientSection = true;
        print('📋 Entered Ingredients section');
        continue;
      }

      // Stop at Steps or Description
      if (trimmed.toLowerCase().startsWith('steps') ||
          trimmed.toLowerCase().startsWith('this ')) {
        inIngredientSection = false;
        print('🛑 Left Ingredients section');
        continue;
      }

      // Skip non-ingredient content
      if (!inIngredientSection || trimmed.isEmpty) {
        print('❌ Skipping line: "$line"');
        continue;
      }

      final match = ingredientPattern.firstMatch(trimmed);
      if (match != null) {
        String? rawQty = match.group(1);
        final String unit = (match.group(2) ?? '').toLowerCase();
        final String rawName = match.group(3)?.toLowerCase().trim() ?? '';

        double qty = 1.0; // default
        if (rawQty != null) {
          if (rawQty.contains('/')) {
            final parts = rawQty.split('/');
            if (parts.length == 2) {
              qty = double.tryParse(parts[0])! / double.tryParse(parts[1])!;
            }
          } else {
            qty = double.tryParse(rawQty) ?? 1.0;
          }
        }

        bool matched = false;

        for (final doc in pantryDocs) {
          final data = doc.data() as Map<String, dynamic>;
          final pantryName = (data['name'] as String).toLowerCase().trim();
          final pantryQty = (data['quantity'] ?? 0).toDouble();
          final pantryUnit = (data['unit'] ?? '').toLowerCase().trim();

          if (rawName.contains(pantryName) || pantryName.contains(rawName)) {
            print('✅ Matched Pantry Item: "$pantryName" with "$rawName"');

            double adjustedQty = qty;

            if (unit == 'g' && pantryUnit == 'kilograms') {
              adjustedQty = qty / 1000;
            } else if (unit == 'kg' && pantryUnit == 'grams') {
              adjustedQty = qty * 1000;
            } else if (unit != pantryUnit &&
                unit.isNotEmpty &&
                pantryUnit.isNotEmpty) {
              print('⚠️ Unit mismatch: $unit vs $pantryUnit for $pantryName');
              continue;
            }

            final newQty = pantryQty - adjustedQty;
            await pantryRef.doc(doc.id).update({
              'quantity': double.parse(
                (newQty > 0 ? newQty : 0).toStringAsFixed(3),
              ),
            });
            print(
              '🧮 Updated "$pantryName": $pantryQty → ${newQty.toStringAsFixed(3)} $pantryUnit',
            );
            matched = true;
            break;
          }
        }

        if (!matched) {
          print('❌ No matching pantry item found for: $rawName');
        }
      } else {
        print('❌ No ingredient match for line: "$line"');
      }
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Pantry updated based on the recipe.')),
    );
  }

  Widget _buildCheckboxItem(String item) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: 1,
      child: CheckboxListTile(
        title: Text(item[0].toUpperCase() + item.substring(1)),
        value: _selectedItems.contains(item),
        onChanged: (checked) {
          setState(() {
            if (checked!) {
              _selectedItems.add(item);
            } else {
              _selectedItems.remove(item);
            }
          });
        },
        secondary: const Icon(Icons.kitchen),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Meal Suggestion'),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Diet Preference',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: _dietPreference,
                    items: ['Veg', 'Non-Veg']
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setState(() => _dietPreference = value!),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _calorieController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Max Calories (optional)',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.local_fire_department),
                    ),
                    onChanged: (val) => _maxCalories = int.tryParse(val) ?? 0,
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Your Pantry Items',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  if (_pantryItems.isEmpty)
                    const Text('No pantry items found.')
                  else
                    Column(
                      children: _pantryItems
                          .map((item) => _buildCheckboxItem(item))
                          .toList(),
                    ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _getMealSuggestion,
                    icon: const Icon(Icons.fastfood),
                    label: const Text('Get Meal Suggestion'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      textStyle: const TextStyle(fontSize: 16),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_suggestion != null)
                    ElevatedButton.icon(
                      onPressed: _takeRecipe,
                      icon: const Icon(Icons.check),
                      label: const Text('Take This Recipe'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        minimumSize: const Size.fromHeight(48),
                        textStyle: const TextStyle(fontSize: 16),
                      ),
                    ),
                  const SizedBox(height: 12),

                  Card(
                    elevation: 2,
                    color: Colors.grey[100],
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _suggestion!,
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
