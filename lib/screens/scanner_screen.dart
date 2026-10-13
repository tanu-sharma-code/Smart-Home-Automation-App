
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  static const classicMethods =
      MethodChannel('home_automation/classic');

  static const classicEvents =
      EventChannel('home_automation/classic_events');

  final List<ScanResult> bleDevices = [];
  final List<Map<String, dynamic>> classicDevices = [];
  final List<String> logs = [];

  StreamSubscription<List<ScanResult>>? bleSubscription;
  StreamSubscription<bool>? scanningSubscription;
  StreamSubscription<dynamic>? classicSubscription;

  bool isScanning = false;

  @override
  void initState() {
    super.initState();

    addLog('Bluetooth Scanner opened');

    bleSubscription = FlutterBluePlus.scanResults.listen(
      (results) {
        if (!mounted) return;

        for (final result in results) {
          final index = bleDevices.indexWhere(
            (item) =>
                item.device.remoteId == result.device.remoteId,
          );

          if (index == -1) {
            bleDevices.add(result);

            final name = result.device.platformName.isNotEmpty
                ? result.device.platformName
                : 'Unknown BLE Device';

            addLog(
              'BLE device found: $name | '
              'ID: ${result.device.remoteId} | '
              'Signal: ${result.rssi} dBm',
            );
          } else {
            bleDevices[index] = result;
          }
        }

        setState(() {});
      },
      onError: (error) {
        addLog('BLE results error: $error');
      },
    );

    scanningSubscription =
        FlutterBluePlus.isScanning.listen((scanning) {
      if (!mounted) return;

      setState(() => isScanning = scanning);

      addLog(
        scanning ? 'BLE scan running' : 'BLE scan stopped',
      );
    });

    classicSubscription =
        classicEvents.receiveBroadcastStream().listen(
      (event) {
        if (!mounted || event is! Map) return;

        if (event['status'] == 'finished') {
          addLog('Classic scan finished');
          return;
        }

        final device = Map<String, dynamic>.from(event);

        final index = classicDevices.indexWhere(
          (item) => item['id'] == device['id'],
        );

        if (index == -1) {
          classicDevices.add(device);

          addLog(
            'Classic device found: '
            '${device['name'] ?? 'Unknown device'}',
          );
        } else {
          classicDevices[index] = device;
        }

        setState(() {});
      },
      onError: (error) {
        addLog('Classic scan error: $error');
      },
    );
  }

  // Display logs in the app and print them in VS Code Terminal.
  void addLog(String message) {
    final time = DateTime.now().toString().substring(11, 19);
    final logMessage = '[$time] $message';

    debugPrint('[BluetoothScanner] $logMessage');

    if (!mounted) return;

    setState(() {
      logs.insert(0, logMessage);

      if (logs.length > 100) {
        logs.removeLast();
      }
    });
  }

  Future<void> startScan() async {
    if (isScanning) return;

    setState(() {
      bleDevices.clear();
      classicDevices.clear();
      logs.clear();
      isScanning = true;
    });

    addLog('Scanner started');
    addLog('Checking Bluetooth support...');

    try {
      final supported = await FlutterBluePlus.isSupported;

      if (!supported) {
        addLog('Bluetooth LE is not supported on this device');
        return;
      }

      // Check whether Bluetooth is switched on.
      final adapterState =
          await FlutterBluePlus.adapterState.first;

      addLog('Bluetooth status: $adapterState');

      if (adapterState != BluetoothAdapterState.on) {
        addLog('Please turn Bluetooth ON and try again');
        return;
      }

      addLog('Starting BLE scan...');

      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 15),
      );

      addLog('BLE scan started successfully');
    } catch (error, stackTrace) {
      addLog('BLE scan error: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    // Start Classic scanning using your existing native Android code.
    try {
      addLog('Starting Bluetooth Classic scan...');

      await classicMethods.invokeMethod('startClassicScan');

      addLog('Classic scan request sent');
    } on PlatformException catch (error) {
      addLog(
        'Classic scan error: ${error.code} - ${error.message}',
      );
    } on MissingPluginException catch (error) {
      addLog('Classic scanner is not configured: $error');
    } catch (error) {
      addLog('Classic scan error: $error');
    }

    await Future.delayed(const Duration(seconds: 20));

    if (mounted) {
      setState(() => isScanning = false);
      addLog('Scan session ended');
    }
  }

  Future<void> stopScan() async {
    addLog('Stopping scanner...');

    try {
      await FlutterBluePlus.stopScan();
      addLog('BLE scan stopped by user');
    } catch (error) {
      addLog('BLE stop error: $error');
    }

    try {
      await classicMethods.invokeMethod('stopClassicScan');
      addLog('Classic scan stop requested');
    } on PlatformException catch (error) {
      addLog('Classic stop error: ${error.message}');
    } on MissingPluginException {
      addLog('Classic scanner native code is unavailable');
    } catch (error) {
      addLog('Classic stop error: $error');
    }

    if (mounted) {
      setState(() => isScanning = false);
    }
  }

  Future<void> connectBle(BluetoothDevice device) async {
    final name = device.platformName.isNotEmpty
        ? device.platformName
        : device.remoteId.toString();

    addLog('Connecting to $name...');

    try {
      await device.connect(
        license: License.free,
        timeout: const Duration(seconds: 15),
      );

      addLog('Connected successfully: $name');
    } catch (error) {
      addLog('Connection failed: $error');
    }
  }

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Widget sectionTitle(String title, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Text('$count found'),
        ],
      ),
    );
  }

  Widget buildLogs() {
    return Container(
      height: 220,
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(10),
      ),
      child: logs.isEmpty
          ? const Center(
              child: Text(
                'Logs will appear here',
                style: TextStyle(color: Colors.white70),
              ),
            )
          : ListView.builder(
              itemCount: logs.length,
              itemBuilder: (context, index) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    logs[index],
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                );
              },
            ),
    );
  }

  @override
  void dispose() {
    bleSubscription?.cancel();
    scanningSubscription?.cancel();
    classicSubscription?.cancel();

    FlutterBluePlus.stopScan();

    classicMethods
        .invokeMethod('stopClassicScan')
        .catchError((_) {});

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bluetooth Scanner'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: isScanning ? stopScan : startScan,
                icon: Icon(
                  isScanning
                      ? Icons.stop_circle
                      : Icons.bluetooth_searching,
                ),
                label: Text(
                  isScanning ? 'Stop Scan' : 'Scan Devices',
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                children: [
                  sectionTitle('BLE Devices', bleDevices.length),

                  if (bleDevices.isEmpty)
                    const ListTile(
                      title: Text('No BLE devices found yet'),
                    ),

                  ...bleDevices.map((result) {
                    final device = result.device;
                    final name = device.platformName.isNotEmpty
                        ? device.platformName
                        : 'Unknown BLE Device';

                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.bluetooth),
                        title: Text(name),
                        subtitle: Text(
                          'ID: ${device.remoteId}\n'
                          'Signal: ${result.rssi} dBm',
                        ),
                        isThreeLine: true,
                        trailing: const Icon(Icons.link),
                        onTap: () => connectBle(device),
                      ),
                    );
                  }),

                  sectionTitle(
                    'Bluetooth Classic Devices',
                    classicDevices.length,
                  ),

                  if (classicDevices.isEmpty)
                    const ListTile(
                      title: Text('No Classic devices found yet'),
                    ),

                  ...classicDevices.map((device) {
                    final deviceName =
                        device['name']?.toString() ?? '';

                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.bluetooth_audio),
                        title: Text(
                          deviceName.isNotEmpty
                              ? deviceName
                              : 'Unknown Classic Device',
                        ),
                        subtitle: Text(
                          device['id']?.toString() ?? '',
                        ),
                        trailing: const Icon(Icons.link),
                        onTap: () {
                          addLog(
                            'Classic device selected: '
                            '${device['name'] ?? device['id']}',
                          );

                          showMessage(
                            'Classic connection support requires '
                            'native Android connection code.',
                          );
                        },
                      ),
                    );
                  }),

                  const SizedBox(height: 12),

                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Live Logs',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          setState(() => logs.clear());
                          debugPrint(
                            '[BluetoothScanner] Logs cleared',
                          );
                        },
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Clear'),
                      ),
                    ],
                  ),

                  buildLogs(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}