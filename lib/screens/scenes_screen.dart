import 'package:flutter/material.dart';

class ScenesScreen extends StatefulWidget {
  const ScenesScreen({super.key});

  @override
  State<ScenesScreen> createState() => _ScenesScreenState();
}

class _ScenesScreenState extends State<ScenesScreen> {
  bool goodMorning = false;
  bool movieTime = false;
  bool goodNight = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Scenes',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),

      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          sceneCard(
            icon: Icons.wb_sunny_outlined,
            title: 'Good Morning',
            description: 'Turn ON lights and start the fan',
            isActive: goodMorning,
            onPressed: () {
              setState(() {
                goodMorning = !goodMorning;
              });
            },
          ),

          const SizedBox(height: 16),

          sceneCard(
            icon: Icons.movie_outlined,
            title: 'Movie Time',
            description: 'Turn OFF light and turn ON AC',
            isActive: movieTime,
            onPressed: () {
              setState(() {
                movieTime = !movieTime;
              });
            },
          ),

          const SizedBox(height: 16),

          sceneCard(
            icon: Icons.nightlight_outlined,
            title: 'Good Night',
            description: 'Turn OFF all devices',
            isActive: goodNight,
            onPressed: () {
              setState(() {
                goodNight = !goodNight;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget sceneCard({
    required IconData icon,
    required String title,
    required String description,
    required bool isActive,
    required VoidCallback onPressed,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),

        border: Border.all(
          color: isActive
              ? Colors.orange.withOpacity(0.5)
              : Colors.grey.shade200,
        ),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(14),

            decoration: BoxDecoration(
              color: isActive
                  ? Colors.orange.shade100
                  : Colors.grey.shade100,

              borderRadius: BorderRadius.circular(14),
            ),

            child: Icon(
              icon,
              size: 30,
              color: isActive
                  ? Colors.orange
                  : Colors.grey,
            ),
          ),

          const SizedBox(width: 16),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 5),

                Text(
                  description,
                  style: const TextStyle(
                    color: Colors.grey,
                  ),
                ),
              ],
            ),
          ),

          IconButton(
            onPressed: onPressed,

            icon: Icon(
              isActive
                  ? Icons.pause_circle
                  : Icons.play_circle_outline,

              size: 32,

              color: isActive
                  ? Colors.orange
                  : Colors.indigo,
            ),
          ),
        ],
      ),
    );
  }
}