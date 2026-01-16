import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'suggestion_history_screen.dart';

import 'nearbyshop.dart';
import 'package:flutter_tts/flutter_tts.dart';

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
  String _mealType = 'Meal';
  String _cuisineType = 'Any';
  int _cookingTime = 0;
  int _servingSize = 1;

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

  final List<String> _mealTypes = [
    'Meal',
    'Tea',
    'Juice',
    'Beverages',
    'Snacks',
    'Sweets',
    'Dairy Products',
  ];

  final FlutterTts flutterTts = FlutterTts();
  bool _isSpeaking = false;

  @override
  void initState() {
    super.initState();
    _loadPantryItems(
      regenerateSuggestion: false,
    ); // ✅ Just refresh pantry items
  }

  Map<String, String> normalizeUnit = {
    'g': 'grams',
    'gram': 'grams',
    'grams': 'grams',
    'kg': 'kilograms',
    'kilogram': 'kilograms',
    'kilograms': 'kilograms',
    'l': 'liters',
    'liter': 'liters',
    'liters': 'liters',
    'ml': 'milliliters',
    'milliliter': 'milliliters',
    'milliliters': 'milliliters',
    'cup': 'cup',
    'tablespoon': 'tablespoon',
    'teaspoon': 'teaspoon',
  };

  Map<String, double> unitToGrams = {
    'grams': 1.0,
    'kilograms': 1000.0,
    'milligrams': 0.001,
  };

  Map<String, double> unitToLiters = {'liters': 1.0, 'milliliters': 0.001};

  Map<String, double> unitToSpoons = {
    'tablespoon': 15.0,
    'teaspoon': 5.0,
    'cup': 240.0,
  };

  final Map<String, List<String>> mealTypeKeywords = {
    'Tea': ['tea', 'milk', 'sugar', 'ginger', 'cardamom'],
    'Snacks': [
      'potato',
      'besan',
      'bread',
      'onion',
      'chilli',
      'cornflakes',
      'puffed rice',
    ],
    'Juice': [
      'orange',
      'apple',
      'grape',
      'mango',
      'watermelon',
      'lemon',
      'sugar',
    ],
    'Beverages': [
      'coffee',
      'milk',
      'buttermilk',
      'lassi',
      'smoothie',
      'juice',
      'water',
    ],
    'Sweets': [
      'jaggery',
      'sugar',
      'ghee',
      'milk',
      'flour',
      'maida',
      'semolina',
      'condensed milk',
    ],
    'Dairy Products': [
      'milk',
      'curd',
      'cheese',
      'butter',
      'paneer',
      'ghee',
      'cream',
    ],
    'Meal': [], // Allow all items
  };

  Future<void> _loadPantryItems({bool regenerateSuggestion = true}) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final detailedItems = await fetchPantryItemsWithDetails(uid);

    final namesOnly = detailedItems
        .map((item) => item['name'] as String)
        .toList();

    final allowedKeywords = mealTypeKeywords[_mealType] ?? [];
    final filteredNames = _mealType == 'Meal' || allowedKeywords.isEmpty
        ? namesOnly
        : namesOnly.where((item) {
            return allowedKeywords.any((kw) => item.toLowerCase().contains(kw));
          }).toList();

    setState(() {
      _pantryItems = namesOnly; // show all in UI
      _selectedItems = filteredNames; // auto-select only relevant ones
    });

    if (regenerateSuggestion) {
      _getMealSuggestion();
    }
  }

  bool _hasNonVegIngredient(List<String> items) {
    return items.any(
      (item) => _nonVegKeywords.any((nonVeg) => item.contains(nonVeg)),
    );
  }

  Future<List<Map<String, dynamic>>> fetchPantryItemsWithDetails(
    String userId,
  ) async {
    final pantrySnapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('pantry')
        .get();

    final pantryItems = pantrySnapshot.docs.map((doc) {
      final data = doc.data();
      return {
        'id': doc.id,
        'name': data['name'],
        'quantity': data['quantity'], // e.g., 100
        'unit': data['unit'], // e.g., grams
      };
    }).toList();

    return pantryItems;
  }

  Future<void> _getMealSuggestion() async {
    setState(() {
      _loading = true;
      _suggestion = null;
    });

    /// ✅ Auto-filter based on Meal Type & Diet Preference
    if (_mealType == 'Meal') {
      if (_dietPreference == 'Veg') {
        _selectedItems.removeWhere(
          (item) => _nonVegKeywords.any(
            (nonVeg) => item.toLowerCase().contains(nonVeg.toLowerCase()),
          ),
        );
      } else if (_dietPreference == 'Non-Veg') {
        final hasNonVeg = _selectedItems.any(
          (item) => _nonVegKeywords.any(
            (nonVeg) => item.toLowerCase().contains(nonVeg.toLowerCase()),
          ),
        );
        if (!hasNonVeg) {
          setState(() {
            _loading = false;
            _suggestion =
                'For Non-Veg meals, please select at least one non-veg item.';
          });
          return;
        }
      }
    }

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
Suggest a ${_dietPreference.toLowerCase()} ${_mealType.toLowerCase()} recipe using only these ingredients: ${_selectedItems.join(", ")}.
- Cuisine: ${_cuisineType}
- Cooking Time: ${_cookingTime > 0 ? "$_cookingTime minutes" : "Any"}
- Serving Size: $_servingSize
- Max Calories: ${_maxCalories > 0 ? "$_maxCalories" : "a reasonable amount"}

List:
- Dish name
- Ingredients (with quantities and units)
- Steps to make it

For non-'meal' types, avoid full meals. Keep it culturally appropriate to Indian meal categories.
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
        "model": "openai/gpt-3.5-turbo",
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
            'meal_type': _mealType,
          });
    } else {
      setState(() {
        _suggestion = 'Failed to get suggestion. Try again.';
        _loading = false;
      });
    }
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
    final user = FirebaseAuth.instance.currentUser;
    final userId = user?.uid;
    if (userId == null || (_suggestion?.isEmpty ?? true)) return;

    List<String> extractedIngredients = [];
    bool insideIngredients = false;

    List<String> pantryAvailable = [];
    List<String> pantryMissing = [];

    final lines = _suggestion!.split('\n');
    for (final line in lines) {
      final lowerLine = line.toLowerCase().trim();

      if (lowerLine.contains('ingredients')) {
        insideIngredients = true;
        continue;
      }

      if (lowerLine.contains('steps') || lowerLine.contains('instructions')) {
        insideIngredients = false;
        continue;
      }

      if (!insideIngredients || line.trim().isEmpty) continue;

      final match = RegExp(
        r'[-•]?\s*([\d.]+)\s*(g|gram|grams|kg|kilograms|ml|l|liters|tsp|teaspoon|tbsp|tablespoon|cup|cups)?\s+(.+)',
        caseSensitive: false,
      ).firstMatch(line.trim());

      if (match != null) {
        final quantity = double.tryParse(match.group(1)!);
        final unit = match.group(2) ?? '';
        final name = match.group(3)?.toLowerCase().trim() ?? '';

        if (quantity != null && name.isNotEmpty) {
          extractedIngredients.add('$quantity $unit $name');
        }
      }
    }

    final pantrySnapshot = await FirebaseFirestore.instance
        .collection('users')
        .doc(userId)
        .collection('pantry')
        .get();

    final pantryItems = pantrySnapshot.docs.map((doc) {
      final data = doc.data();
      return {
        'id': doc.id,
        'name': (data['name'] ?? '').toString().toLowerCase().trim(),
        'quantity': (data['quantity'] ?? 0).toDouble(),
        'unit': (data['unit'] ?? '').toString().toLowerCase().trim(),
      };
    }).toList();

    for (final ingredient in extractedIngredients) {
      final match = RegExp(
        r'([\d.]+)\s*(g|gram|grams|kg|kilograms|ml|l|liters|tsp|teaspoon|tbsp|tablespoon|cup|cups)?\s+(.+)',
        caseSensitive: false,
      ).firstMatch(ingredient);

      if (match != null) {
        final quantity = double.tryParse(match.group(1)!);
        final unit = match.group(2)?.toLowerCase().trim() ?? '';
        final name = match.group(3)?.toLowerCase().trim() ?? '';

        if (quantity == null || name.isEmpty) continue;

        String normalize(String unit) {
          if (unit.contains('gram') || unit == 'g') return 'grams';
          if (unit.contains('kg')) return 'kilograms';
          if (unit.contains('ml')) return 'ml';
          if (unit.contains('l')) return 'liters';
          if (unit.contains('tsp')) return 'teaspoon';
          if (unit.contains('tbsp')) return 'tablespoon';
          return unit;
        }

        final normUnit = normalize(unit);

        final pantryMatch = pantryItems.firstWhere(
          (item) => name.contains(item['name']),
          orElse: () => {},
        );

        if (pantryMatch.isEmpty || pantryMatch['id'] == null) continue;

        final pantryId = pantryMatch['id'];
        double pantryQty = (pantryMatch['quantity'] ?? 0).toDouble();
        final pantryUnit = normalize(pantryMatch['unit']);

        if (pantryUnit != normUnit) {
          continue;
        }

        final newQty = (pantryQty - quantity).clamp(0, double.infinity);

        await FirebaseFirestore.instance
            .collection('users')
            .doc(userId)
            .collection('pantry')
            .doc(pantryId)
            .update({'quantity': newQty});
      }
    }
  }

  void _showFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
            left: 16,
            right: 16,
            top: 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: Icon(Icons.drag_handle, size: 30, color: Colors.grey),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Filter Your Preferences',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),

                /// Diet Preference
                DropdownButtonFormField<String>(
                  value: _dietPreference,
                  items: ['Veg', 'Non-Veg'].map((value) {
                    return DropdownMenuItem(value: value, child: Text(value));
                  }).toList(),
                  onChanged: (value) {
                    setState(() => _dietPreference = value!); // ✅ CORRECT
                    _loadPantryItems();
                  },
                  decoration: const InputDecoration(
                    labelText: 'Diet Preference',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                /// Meal Type
                DropdownButtonFormField<String>(
                  value: _mealType,
                  items: _mealTypes.map((type) {
                    return DropdownMenuItem(value: type, child: Text(type));
                  }).toList(),
                  onChanged: (value) => setState(() => _mealType = value!),
                  decoration: const InputDecoration(
                    labelText: 'Meal Type',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                /// Cuisine Type
                DropdownButtonFormField<String>(
                  value: _cuisineType,
                  items: ['Any', 'Indian', 'Italian', 'Chinese', 'Mexican']
                      .map(
                        (cuisine) => DropdownMenuItem(
                          value: cuisine,
                          child: Text(cuisine),
                        ),
                      )
                      .toList(),
                  onChanged: (val) => setState(() => _cuisineType = val!),
                  decoration: const InputDecoration(
                    labelText: 'Cuisine Type',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                /// Cooking Time
                TextField(
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Cooking Time (in minutes)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.timer),
                  ),
                  onChanged: (val) =>
                      _cookingTime = int.tryParse(val.toString()) ?? 0,
                ),
                const SizedBox(height: 12),

                /// Serving Size
                TextField(
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Serving Size',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.people),
                  ),
                  onChanged: (val) =>
                      _servingSize = int.tryParse(val.toString()) ?? 1,
                ),
                const SizedBox(height: 12),

                /// Max Calories
                TextField(
                  controller: _calorieController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Max Calories (optional)',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.local_fire_department),
                  ),
                  onChanged: (val) =>
                      _maxCalories = int.tryParse(val.toString()) ?? 0,
                ),
                const SizedBox(height: 24),

                /// Apply Button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      if (_dietPreference == 'Veg') {
                        setState(() {
                          _selectedItems.removeWhere(
                            (item) => _nonVegKeywords.any(
                              (nonVeg) => item.toLowerCase().contains(
                                nonVeg.toLowerCase(),
                              ),
                            ),
                          );
                        });
                      }
                      Navigator.pop(context); // close filter sheet
                    },
                    icon: const Icon(Icons.check),
                    label: const Text('Apply Filters'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCheckboxItem(String item) {
    final allowedKeywords = mealTypeKeywords[_mealType] ?? [];
    final isRelevant = _mealType == 'Meal' || allowedKeywords.isEmpty
        ? true
        : allowedKeywords.any((kw) => item.toLowerCase().contains(kw));

    return Opacity(
      opacity: isRelevant ? 1.0 : 0.4, // visually dim irrelevant items
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 4),
        elevation: 1,
        child: CheckboxListTile(
          title: Text(item[0].toUpperCase() + item.substring(1)),
          value: _selectedItems.contains(item),
          onChanged: isRelevant
              ? (checked) {
                  setState(() {
                    if (checked!) {
                      _selectedItems.add(item);
                    } else {
                      _selectedItems.remove(item);
                    }
                  });
                }
              : null, // ❌ disable tapping if not relevant
          secondary: const Icon(Icons.kitchen),
        ),
      ),
    );
  }

  void _speakSuggestion() async {
    if (_isSpeaking) {
      await flutterTts.stop();
      setState(() {
        _isSpeaking = false;
      });
      return;
    }
    if (_suggestion != null && _suggestion!.isNotEmpty) {
      await flutterTts.setLanguage('en-US');
      await flutterTts.setSpeechRate(0.5);
      await flutterTts.speak(_suggestion!);
      setState(() {
        _isSpeaking = true;
      });
    }
  }

  @override
  void dispose() {
    flutterTts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFFFFE0B2), Color(0xFFFF7043)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                /// Header Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '🍽️ Smart Meal Suggestion',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.map, color: Colors.white),
                          tooltip: 'Nearby Shops',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => NearbyShopsScreen(),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.filter_list,
                            color: Colors.white,
                          ),
                          tooltip: 'Filters',
                          onPressed: _showFilterSheet,
                        ),
                        IconButton(
                          icon: const Icon(Icons.history, color: Colors.white),
                          tooltip: 'View History',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) =>
                                    const SuggestionHistoryScreen(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                /// Pantry Items
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Your Pantry Items',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_pantryItems.isEmpty)
                          const Text(
                            'No pantry items found.',
                            style: TextStyle(color: Colors.white),
                          )
                        else
                          Column(
                            children: _pantryItems
                                .map(_buildCheckboxItem)
                                .toList(),
                          ),

                        const SizedBox(height: 24),

                        /// Suggest Button
                        ElevatedButton.icon(
                          onPressed: _getMealSuggestion,
                          icon: const Icon(Icons.fastfood),
                          label: const Text('Get Meal Suggestion'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.deepOrange,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                            textStyle: const TextStyle(fontSize: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),

                        const SizedBox(height: 24),

                        /// Result Suggestion
                        if (_suggestion != null) ...[
                          const Text(
                            'Meal Suggestion',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Stack(
                            children: [
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black12,
                                      blurRadius: 6,
                                      offset: Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Text(
                                  _suggestion!,
                                  style: const TextStyle(fontSize: 15),
                                ),
                              ),
                              Positioned(
                                top: 0,
                                right: 0,
                                child: IconButton(
                                  icon: Icon(
                                    _isSpeaking ? Icons.stop : Icons.volume_up,
                                    color: Colors.deepOrange,
                                  ),
                                  onPressed: _speakSuggestion,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: _takeRecipe,
                            icon: const Icon(Icons.check_circle),
                            label: const Text('Take This Recipe'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.green,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
