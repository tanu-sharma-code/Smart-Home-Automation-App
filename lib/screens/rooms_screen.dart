import 'package:flutter/material.dart';

class RoomsScreen extends StatefulWidget {
  const RoomsScreen({super.key});

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  bool livingLightOn = false;
  bool livingFanOn = false;
  bool livingAcOn = false;

  bool bedroomLightOn = false;
  bool bedroomFanOn = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Rooms',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),

      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [

          // Living Room
          const Text(
            'Living Room',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          deviceCard(
            icon: Icons.lightbulb_outline,
            name: 'Light',
            isOn: livingLightOn,
            iconColor: Colors.amber,
            onTap: () {
              setState(() {
                livingLightOn = !livingLightOn;
              });
            },
          ),

          const SizedBox(height: 12),

          deviceCard(
            icon: Icons.air,
            name: 'Fan',
            isOn: livingFanOn,
            iconColor: Colors.teal,
            onTap: () {
              setState(() {
                livingFanOn = !livingFanOn;
              });
            },
          ),

          const SizedBox(height: 12),

          deviceCard(
            icon: Icons.ac_unit,
            name: 'Air Conditioner',
            isOn: livingAcOn,
            iconColor: Colors.lightBlue,
            onTap: () {
              setState(() {
                livingAcOn = !livingAcOn;
              });
            },
          ),

          const SizedBox(height: 30),

          // Bedroom
          const Text(
            'Bedroom',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          deviceCard(
            icon: Icons.lightbulb_outline,
            name: 'Light',
            isOn: bedroomLightOn,
            iconColor: Colors.amber,
            onTap: () {
              setState(() {
                bedroomLightOn = !bedroomLightOn;
              });
            },
          ),

          const SizedBox(height: 12),

          deviceCard(
            icon: Icons.air,
            name: 'Fan',
            isOn: bedroomFanOn,
            iconColor: Colors.teal,
            onTap: () {
              setState(() {
                bedroomFanOn = !bedroomFanOn;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget deviceCard({
    required IconData icon,
    required String name,
    required bool isOn,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),

      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),

        border: Border.all(
          color: isOn
              ? iconColor.withOpacity(0.5)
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
            padding: const EdgeInsets.all(12),

            decoration: BoxDecoration(
              color: isOn
                  ? iconColor.withOpacity(0.15)
                  : Colors.grey.shade100,

              borderRadius: BorderRadius.circular(14),
            ),

            child: Icon(
              icon,
              size: 30,
              color: isOn ? iconColor : Colors.grey,
            ),
          ),

          const SizedBox(width: 16),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 5),

                Text(
                  isOn ? 'ON' : 'OFF',
                  style: TextStyle(
                    color: isOn
                        ? Colors.green.shade700
                        : Colors.grey,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

          Switch(
            value: isOn,
            onChanged: (value) {
              onTap();
            },
          ),
        ],
      ),
    );
  }
}