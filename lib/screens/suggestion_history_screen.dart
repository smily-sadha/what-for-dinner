import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class SuggestionHistoryScreen extends StatelessWidget {
  const SuggestionHistoryScreen({super.key});

  Stream<QuerySnapshot> _getHistoryStream() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('suggestion_history')
        .orderBy('timestamp', descending: true)
        .snapshots();
  }

  void _showSuggestionDialog(
    BuildContext context,
    String suggestion,
    String? date,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Meal Suggestion'),
        content: SingleChildScrollView(child: Text(suggestion)),
        actions: [
          if (date != null)
            Padding(
              padding: const EdgeInsets.only(left: 16.0),
              child: Text(
                'Suggested on: $date',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Suggestion History')),
      body: StreamBuilder<QuerySnapshot>(
        stream: _getHistoryStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text('No history found.'));
          }

          final suggestions = snapshot.data!.docs;

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: suggestions.length,
            itemBuilder: (context, index) {
              final data = suggestions[index].data() as Map<String, dynamic>;
              final suggestion = data['suggestion'] ?? 'No suggestion';
              final timestamp = (data['timestamp'] as Timestamp?)?.toDate();
              final date = timestamp != null
                  ? '${timestamp.day}/${timestamp.month}/${timestamp.year} ${timestamp.hour}:${timestamp.minute.toString().padLeft(2, '0')}'
                  : null;

              return Card(
                elevation: 2,
                margin: const EdgeInsets.symmetric(vertical: 8),
                child: ListTile(
                  title: Text(
                    suggestion,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: date != null ? Text('Suggested on: $date') : null,
                  onTap: () => _showSuggestionDialog(context, suggestion, date),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
