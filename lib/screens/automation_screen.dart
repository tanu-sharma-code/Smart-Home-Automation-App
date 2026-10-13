import 'package:flutter/material.dart';

class AutomationScreen extends StatefulWidget {
  const AutomationScreen({super.key});

  @override
  State<AutomationScreen> createState() => _AutomationScreenState();
}

class _AutomationScreenState extends State<AutomationScreen> {
  bool eveningLights = true;
  bool temperatureControl = false;
  bool awayMode = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Automation',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),

      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          automationCard(
            icon: Icons.access_time,
            title: 'Evening Lights',
            description: 'Turn ON living room light at 7:00 PM',
            isEnabled: eveningLights,
            onChanged: (value) {
              setState(() {
                eveningLights = value;
              });
            },
          ),

          const SizedBox(height: 16),

          automationCard(
            icon: Icons.thermostat_outlined,
            title: 'Temperature Control',
            description: 'Turn ON AC when temperature is high',
            isEnabled: temperatureControl,
            onChanged: (value) {
              setState(() {
                temperatureControl = value;
              });
            },
          ),

          const SizedBox(height: 16),

          automationCard(
            icon: Icons.directions_walk,
            title: 'Away Mode',
            description: 'Turn OFF devices when nobody is home',
            isEnabled: awayMode,
            onChanged: (value) {
              setState(() {
                awayMode = value;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget automationCard({
    required IconData icon,
    required String title,
    required String description,
    required bool isEnabled,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),

      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),

        border: Border.all(
          color: isEnabled
              ? Colors.green.withOpacity(0.5)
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
              color: isEnabled
                  ? Colors.green.shade100
                  : Colors.grey.shade100,

              borderRadius: BorderRadius.circular(14),
            ),

            child: Icon(
              icon,
              size: 30,
              color: isEnabled
                  ? Colors.green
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

                const SizedBox(height: 5),

                Text(
                  isEnabled ? 'Enabled' : 'Disabled',
                  style: TextStyle(
                    color: isEnabled
                        ? Colors.green.shade700
                        : Colors.grey,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),

          Switch(
            value: isEnabled,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}