
import 'package:flutter/material.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080E28),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080E28),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('Smart Home'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: const Color(0xFF17143D),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: const Color(0xFF452078),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.home_outlined,
                  size: 76,
                  color: Color(0xFFC4B5FD),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Welcome Home!',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'No devices added',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your smart devices will appear here '
                  'after you configure and save them.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white60,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      // Configure Page will open here.
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Configure Device'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF6D4AFF),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                      ),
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
