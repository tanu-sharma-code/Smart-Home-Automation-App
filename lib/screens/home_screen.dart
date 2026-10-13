
import 'package:flutter/material.dart';
import '../utils/app_logger.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool isLivingLightOn = false;
  bool isLivingFanOn = false;
  bool isLivingAcOn = false;

  bool isBedroomLightOn = false;
  bool isBedroomFanOn = false;

  int get totalDevices => 5;

  int get activeDevices {
    int count = 0;

    if (isLivingLightOn) count++;
    if (isLivingFanOn) count++;
    if (isLivingAcOn) count++;
    if (isBedroomLightOn) count++;
    if (isBedroomFanOn) count++;

    return count;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.indigo,
        foregroundColor: Colors.white,
        title: const Text(
          'Home Automation',
          style: TextStyle(
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.notifications_outlined),
          ),
        ],
      ),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // Home heading
            const Text(
              'Good Morning 👋',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey,
              ),
            ),

            const SizedBox(height: 4),

            const Text(
              'My Home',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.bold,
                color: Color(0xFF202124),
              ),
            ),

            const SizedBox(height: 20),

            // Summary card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFF3949AB),
                    Color(0xFF5C6BC0),
                  ],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.indigo.withOpacity(0.25),
                    blurRadius: 12,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  summaryItem(
                    icon: Icons.devices,
                    value: '$totalDevices',
                    label: 'Devices',
                  ),
                  summaryItem(
                    icon: Icons.power_settings_new,
                    value: '$activeDevices',
                    label: 'Active',
                  ),
                  summaryItem(
                    icon: Icons.home_outlined,
                    value: '2',
                    label: 'Rooms',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 28),

            // Living Room
            roomTitle(
              icon: Icons.weekend_outlined,
              title: 'Living Room',
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: deviceCard(
                    icon: Icons.lightbulb_outline,
                    deviceName: 'Light',
                    isOn: isLivingLightOn,
                    iconColor: Colors.amber,
                    onTap: () {
                      setState(() {
                        isLivingLightOn = !isLivingLightOn;
                      });
                    },
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: deviceCard(
                    icon: Icons.air,
                    deviceName: 'Fan',
                    isOn: isLivingFanOn,
                    iconColor: Colors.teal,
                    onTap: () {
                      setState(() {
                        isLivingFanOn = !isLivingFanOn;
                      });
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            deviceCard(
              icon: Icons.ac_unit,
              deviceName: 'Air Conditioner',
              isOn: isLivingAcOn,
              iconColor: Colors.lightBlue,
              onTap: () {
                setState(() {
                  isLivingAcOn = !isLivingAcOn;
                });
              },
            ),

            const SizedBox(height: 30),

            // Bedroom
            roomTitle(
              icon: Icons.bed_outlined,
              title: 'Bedroom',
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: deviceCard(
                    icon: Icons.lightbulb_outline,
                    deviceName: 'Light',
                    isOn: isBedroomLightOn,
                    iconColor: Colors.amber,
                    onTap: () {
                      setState(() {
                        isBedroomLightOn = !isBedroomLightOn;
                      });
                    },
                  ),
                ),

                const SizedBox(width: 12),

                Expanded(
                  child: deviceCard(
                    icon: Icons.air,
                    deviceName: 'Fan',
                    isOn: isBedroomFanOn,
                    iconColor: Colors.teal,
                    onTap: () {
                      setState(() {
                        isBedroomFanOn = !isBedroomFanOn;
                      });
                    },
                  ),
                ),
              ],
            ),

            const SizedBox(height: 30),

            // Bottom information
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: Colors.grey.shade200,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.wifi,
                      color: Colors.green.shade600,
                    ),
                  ),

                  const SizedBox(width: 14),

                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Home Connected',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'All devices are ready',
                          style: TextStyle(
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),

                  Icon(
                    Icons.check_circle,
                    color: Colors.green,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  // Summary item
  Widget summaryItem({
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Column(
      children: [
        Icon(
          icon,
          color: Colors.white,
          size: 28,
        ),

        const SizedBox(height: 8),

        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.bold,
          ),
        ),

        const SizedBox(height: 2),

        Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.8),
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  // Room title
  Widget roomTitle({
    required IconData icon,
    required String title,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.indigo.shade50,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            color: Colors.indigo,
            size: 22,
          ),
        ),

        const SizedBox(width: 10),

        Text(
          title,
          style: const TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.bold,
            color: Color(0xFF202124),
          ),
        ),
      ],
    );
  }

  // Device card
  Widget deviceCard({
    required IconData icon,
    required String deviceName,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isOn
                      ? iconColor.withOpacity(0.15)
                      : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: isOn ? iconColor : Colors.grey,
                  size: 28,
                ),
              ),

              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isOn
                      ? Colors.green.shade50
                      : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  isOn ? 'ON' : 'OFF',
                  style: TextStyle(
                    color: isOn
                        ? Colors.green.shade700
                        : Colors.grey.shade600,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          Text(
            deviceName,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onTap,
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    isOn ? Colors.red.shade50 : Colors.indigo.shade50,
                foregroundColor:
                    isOn ? Colors.red.shade700 : Colors.indigo,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                isOn ? 'Turn OFF' : 'Turn ON',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

