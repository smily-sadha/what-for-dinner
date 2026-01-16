import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'package:url_launcher/url_launcher.dart';

class NearbyShopsScreen extends StatefulWidget {
  const NearbyShopsScreen({super.key});

  @override
  State<NearbyShopsScreen> createState() => _NearbyShopsScreenState();
}

class _NearbyShopsScreenState extends State<NearbyShopsScreen> {
  List<dynamic> _places = [];
  List<dynamic> _filteredPlaces = [];
  bool _loading = false;
  String? _error;

  final String _apiKey = dotenv.env['GOOGLE_PLACES_API_KEY'] ?? '';

  final List<String> _mealOptions = [
    'Chicken',
    'Chicken Fry',
    'Mutton',
    'Chicken 65',
    'Chicken Soup',
    'Naatu Kozhi',
    'Leg Piece',
    'Biriyani',
    'Mutton Biriyani',
    'Chicken Biriyani',
    'Pepper Chicken',
    'Mutton Chukka',
    'Tandoori Chicken',
    'Grilled Chicken',
    'Fish Fry',
    'Prawn Fry',
    'Crab Masala',
    'Egg Curry',
    'Boiled Egg',
    'Kothu Parotta',
  ];

  List<String> _selectedMeals = [];

  @override
  void initState() {
    super.initState();
    _fetchNearbyShops();
  }

  Future<List<String>> _fetchReviews(String placeId) async {
    final detailsUrl =
        'https://maps.googleapis.com/maps/api/place/details/json'
        '?place_id=$placeId&fields=reviews&key=$_apiKey';

    try {
      final response = await http.get(Uri.parse(detailsUrl));
      final data = json.decode(response.body);

      if (response.statusCode == 200 && data['status'] == 'OK') {
        final reviews = data['result']['reviews'] as List<dynamic>?;
        return reviews?.map((r) => r['text']?.toString() ?? '').toList() ?? [];
      }
    } catch (e) {
      print('❌ Error fetching reviews: $e');
    }

    return [];
  }

  int _calculateMealScore(List<String> reviews) {
    int score = 0;
    for (var review in reviews) {
      final lower = review.toLowerCase();
      for (var meal in _selectedMeals) {
        final keyword = meal.toLowerCase().replaceAll(' ', '');
        if (lower.contains(keyword)) {
          score += 1;
        }
      }
    }
    return score;
  }

  Future<int> _getMealMentionScoreFromReviews(String placeId) async {
    final url =
        'https://maps.googleapis.com/maps/api/place/details/json'
        '?place_id=$placeId&fields=reviews&key=$_apiKey';

    try {
      final response = await http.get(Uri.parse(url));
      final data = json.decode(response.body);

      if (response.statusCode == 200 && data['status'] == 'OK') {
        final reviews = data['result']['reviews'] as List<dynamic>?;

        if (reviews == null) return 0;

        int score = 0;

        for (var review in reviews) {
          final rating = review['rating'] ?? 0;
          final text = (review['text'] ?? '').toString().toLowerCase();

          // Only consider positive reviews
          if (rating >= 4) {
            for (var meal in _selectedMeals) {
              String mealLower = meal.toLowerCase();

              // Match whole words (like "chicken 65")
              if (text.contains(mealLower)) {
                score++;
              }
            }
          }
        }

        return score;
      }
    } catch (e) {
      print('❌ Error analyzing reviews: $e');
    }

    return 0;
  }

  Future<void> _fetchNearbyShops() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      Position position = await _getCurrentLocation();

      final url =
          'https://maps.googleapis.com/maps/api/place/nearbysearch/json'
          '?location=${position.latitude},${position.longitude}'
          '&radius=10000&type=restaurant'
          '&key=$_apiKey';

      final response = await http.get(Uri.parse(url));
      final data = json.decode(response.body);

      if (response.statusCode == 200 && data['status'] == 'OK') {
        List<dynamic> rawPlaces = data['results'];

        List<Map<String, dynamic>> analyzedPlaces = [];

        for (var place in rawPlaces) {
          final placeId = place['place_id'];
          final reviews = await _fetchReviews(placeId);

          int mealScore = 0;

          for (String review in reviews) {
            final lower = review.toLowerCase();
            for (var meal in _selectedMeals) {
              final keyword = meal.toLowerCase().replaceAll(' ', '');
              if (lower.contains(keyword)) {
                mealScore++;
              }
            }
          }

          place['mealScore'] = mealScore;
          analyzedPlaces.add(place);
        }

        // Sort all analyzed places by the number of praises for selected meals
        analyzedPlaces.sort(
          (a, b) => (b['mealScore'] ?? 0).compareTo(a['mealScore'] ?? 0),
        );

        setState(() {
          _places = analyzedPlaces;
          _filteredPlaces = analyzedPlaces;
        });
      } else {
        setState(() {
          _error = data['error_message'] ?? 'Error: ${data['status']}';
        });
      }
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    } finally {
      setState(() => _loading = false);
    }
  }

  Map<String, int> _analyzeFoodMentions(List<dynamic> reviews) {
    final Map<String, int> mentions = {};

    for (final review in reviews) {
      final rating = review['rating'] ?? 0;
      final text = (review['text'] ?? '').toString().toLowerCase();

      if (rating >= 4) {
        for (final meal in _mealOptions) {
          final keyword = meal.toLowerCase().replaceAll(' ', '');
          if (text.contains(keyword)) {
            mentions[meal] = (mentions[meal] ?? 0) + 1;
          }
        }
      }
    }

    return mentions;
  }

  // Replace the `_fetchAndLogReviews` function in your existing code with this improved version:

  Future<void> _fetchAndLogReviews(String placeId, String name) async {
    final detailsUrl =
        'https://maps.googleapis.com/maps/api/place/details/json'
        '?place_id=$placeId&fields=name,reviews&key=$_apiKey';

    try {
      final response = await http.get(Uri.parse(detailsUrl));
      final data = json.decode(response.body);

      if (response.statusCode == 200 && data['status'] == 'OK') {
        final reviews = data['result']['reviews'] as List<dynamic>?;

        if (reviews != null && reviews.isNotEmpty) {
          print('\n\uD83D\uDCDD Reviews for "$name":');

          final Map<String, int> mentions = {};

          for (var review in reviews) {
            final author = review['author_name'] ?? 'Anonymous';
            final rating = review['rating'] ?? 'N/A';
            final text = review['text']?.toString() ?? '';

            print('- $author (\u2B50 $rating): $text');

            if (rating >= 4) {
              for (var meal in _mealOptions) {
                final keyword = meal.toLowerCase().replaceAll(' ', '');
                if (text.toLowerCase().contains(keyword)) {
                  mentions[meal] = (mentions[meal] ?? 0) + 1;
                }
              }
            }
          }

          if (mentions.isNotEmpty) {
            final sorted = mentions.entries.toList()
              ..sort((a, b) => b.value.compareTo(a.value));

            print('\n\uD83C\uDF7D\uFE0F Most praised meals at "$name":');
            for (var entry in sorted) {
              print('- ${entry.key}: ${entry.value} mentions');
            }

            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Top praised meal at $name: ${sorted.first.key} (${sorted.first.value} mentions)',
                ),
                duration: const Duration(seconds: 3),
              ),
            );
          } else {
            print('\u274C No specific meals mentioned positively.');
          }
        } else {
          print('\u2139\uFE0F No reviews found for "$name".');
        }
      } else {
        print(
          "⚠️ Failed to fetch reviews: ${data['error_message'] ?? data['status']}",
        );
      }
    } catch (e) {
      print('\u274C Error fetching reviews: $e');
    }
  }

  void _logTopMeals(Map<String, int> mealFrequency) {
    if (mealFrequency.isEmpty) return;

    // Sort by frequency
    final sorted = mealFrequency.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    print('🍽️ Top meals mentioned in hotel names:');
    for (var entry in sorted) {
      print('${entry.key}: ${entry.value} times');
    }

    // Optional: Show snackbar or alert
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Top mentioned: ${sorted.first.key} (${sorted.first.value} times)',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _openMaps(double lat, double lng, String name) async {
    final Uri googleMapsUrl = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving&dir_action=navigate',
    );

    if (await canLaunchUrl(googleMapsUrl)) {
      await launchUrl(googleMapsUrl, mode: LaunchMode.externalApplication);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not open Google Maps')));
    }
  }

  List<dynamic> _applyFilter(List<dynamic> places) {
    if (_selectedMeals.isEmpty) return places;

    Map<String, int> mealFrequency = {};

    final filtered = places.where((place) {
      final name = place['name']?.toString().toLowerCase() ?? '';
      bool matches = false;

      for (String meal in _selectedMeals) {
        String keyword = meal.toLowerCase().replaceAll(' ', '');
        if (name.contains(keyword)) {
          matches = true;
          mealFrequency[meal] = (mealFrequency[meal] ?? 0) + 1;
        }
      }

      return matches;
    }).toList();

    _logTopMeals(mealFrequency);

    return filtered;
  }

  Future<Position> _getCurrentLocation() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      await Geolocator.openLocationSettings();
      throw Exception('Location services are disabled.');
    }

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission denied.');
      }
    }

    return await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }

  void _showFilterSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext ctx) {
        List<String> tempSelection = List.from(_selectedMeals);

        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          builder: (context, scrollController) {
            return StatefulBuilder(
              builder: (context, setModalState) {
                return Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      const Text(
                        'Select Meal Filters',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollController,
                          itemCount: _mealOptions.length,
                          itemBuilder: (context, index) {
                            final meal = _mealOptions[index];
                            return CheckboxListTile(
                              title: Text(meal),
                              value: tempSelection.contains(meal),
                              onChanged: (val) {
                                setModalState(() {
                                  if (val == true) {
                                    tempSelection.add(meal);
                                  } else {
                                    tempSelection.remove(meal);
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ),
                      ElevatedButton(
                        child: const Text('Apply Filter'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          setState(() {
                            _selectedMeals = tempSelection;
                          });
                          _fetchNearbyShops();
                        },
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nearby Hotels'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _fetchNearbyShops,
          ),
          IconButton(
            icon: const Icon(Icons.filter_alt_outlined),
            tooltip: 'Filter',
            onPressed: _showFilterSheet,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            )
          : _filteredPlaces.isEmpty
          ? const Center(child: Text('No matching hotels found nearby.'))
          : ListView.builder(
              itemCount: _filteredPlaces.length,
              itemBuilder: (context, index) {
                final place = _filteredPlaces[index];
                final name = place['name'] ?? 'Unnamed';
                final address = place['vicinity'] ?? 'No address';
                final rating = place['rating']?.toString() ?? 'N/A';

                return Card(
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: ListTile(
                    leading: const Icon(Icons.hotel, color: Colors.teal),
                    title: Text(name),
                    subtitle: Text(
                      '$address\nMeals praised: ${place['mealScore'] ?? 0}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Text('⭐ $rating'),
                    onTap: () {
                      final location = place['geometry']['location'];
                      final lat = location['lat'];
                      final lng = location['lng'];
                      final String name = place['name'] ?? 'Unknown';
                      final placeId = place['place_id'];

                      final String command =
                          'https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=driving';

                      // Log to Logcat
                      print('🧭 Google Maps Navigation Command for "$name":');
                      print(command);

                      _fetchAndLogReviews(placeId, name);
                      // Launch the map
                      _openMaps(lat, lng, name);
                    },
                  ),
                );
              },
            ),
    );
  }
}
