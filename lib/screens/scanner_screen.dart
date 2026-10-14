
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
  final Set<String> pairingDevices = {};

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
      onError: (error) => addLog('BLE results error: $error'),
    );

    scanningSubscription =
        FlutterBluePlus.isScanning.listen((scanning) {
      if (!mounted) return;

      setState(() => isScanning = scanning);
    });

    classicSubscription =
        classicEvents.receiveBroadcastStream().listen(
      (event) {
        if (!mounted || event is! Map) return;

        final device = Map<String, dynamic>.from(event);
        final status = device['status']?.toString();
        final id = device['id']?.toString() ?? '';

        if (status == 'finished') {
          addLog('Classic scan finished');
          return;
        }

        final index = classicDevices.indexWhere(
          (item) => item['id']?.toString() == id,
        );

        if (['paired', 'pairing', 'not_paired'].contains(status)) {
          if (index != -1) {
            classicDevices[index]['bondState'] = status;
          } else if (id.isNotEmpty) {
            classicDevices.add({
              ...device,
              'bondState': status,
            });
          }

          if (status == 'paired') {
            pairingDevices.remove(id);
            addLog('Pairing successful: ${device['name']}');
          } else if (status == 'pairing') {
            addLog('Pairing in progress: ${device['name']}');
          } else {
            pairingDevices.remove(id);
            addLog('Device is not paired: ${device['name']}');
          }

          setState(() {});
          return;
        }

        device['bondState'] ??= 'unknown';

        if (index == -1) {
          classicDevices.add(device);
          addLog(
            'Classic device found: '
            '${device['name'] ?? 'Unknown device'}',
          );
        } else {
          classicDevices[index] = {
            ...classicDevices[index],
            ...device,
          };
        }

        setState(() {});
      },
      onError: (error) => addLog('Classic scan error: $error'),
    );
  }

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

    try {
      final supported = await FlutterBluePlus.isSupported;

      if (supported) {
        final adapterState =
            await FlutterBluePlus.adapterState.first;

        addLog('Bluetooth status: $adapterState');

        if (adapterState == BluetoothAdapterState.on) {
          await FlutterBluePlus.startScan(
            timeout: const Duration(seconds: 15),
          );
          addLog('BLE scan started');
        } else {
          addLog('Turn Bluetooth ON to scan BLE devices');
        }
      } else {
        addLog('BLE is not supported on this device');
      }
    } catch (error) {
      addLog('BLE scan error: $error');
    }

    try {
      await classicMethods.invokeMethod('startClassicScan');
      addLog('Classic scan request sent');
    } on PlatformException catch (error) {
      addLog('Classic scan error: ${error.code} - ${error.message}');
    } on MissingPluginException {
      addLog('Classic native code unavailable');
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
    addLog('Stopping scanner');

    try {
      await FlutterBluePlus.stopScan();
    } catch (error) {
      addLog('BLE stop error: $error');
    }

    try {
      await classicMethods.invokeMethod('stopClassicScan');
    } catch (error) {
      addLog('Classic stop error: $error');
    }

    if (mounted) {
      setState(() => isScanning = false);
    }
  }

  Future<void> pairClassicDevice(
    Map<String, dynamic> device,
  ) async {
    final id = device['id']?.toString() ?? '';
    final name = device['name']?.toString() ?? 'Bluetooth device';

    if (id.isEmpty) {
      showMessage('Device address is missing');
      return;
    }

    if (pairingDevices.contains(id)) return;

    setState(() => pairingDevices.add(id));
    addLog('Requesting pairing: $name');

    try {
      final result = await classicMethods.invokeMethod<String>(
        'pairClassicDevice',
        {'address': id},
      );

      addLog('Pairing result for $name: $result');

      if (result == 'already_paired') {
        updateBondState(id, 'paired');
        showMessage('$name is already paired');
      } else if (result == 'pairing_started') {
        updateBondState(id, 'pairing');
        showMessage('Pairing requested for $name');
      } else {
        pairingDevices.remove(id);
        showMessage('Pairing could not be started');
      }
    } on PlatformException catch (error) {
      pairingDevices.remove(id);
      addLog('Pairing error: ${error.code} - ${error.message}');
      showMessage(error.message ?? 'Pairing failed');
    } catch (error) {
      pairingDevices.remove(id);
      addLog('Pairing error: $error');
      showMessage('Pairing failed');
    }

    if (mounted) setState(() {});
  }

  void updateBondState(String id, String state) {
    final index = classicDevices.indexWhere(
      (item) => item['id']?.toString() == id,
    );

    if (index != -1) {
      classicDevices[index]['bondState'] = state;
    }

    if (state == 'paired') {
      pairingDevices.remove(id);
    }

    if (mounted) setState(() {});
  }

  Future<void> connectClassicDevice(
    Map<String, dynamic> device,
  ) async {
    final id = device['id']?.toString() ?? '';
    final name = device['name']?.toString() ?? 'Bluetooth device';

    if (id.isEmpty) {
      showMessage('Device address is missing');
      return;
    }

    final bondState = device['bondState']?.toString();

    if (bondState != 'paired') {
      showMessage('Pair the device first');
      return;
    }

    addLog('Opening Android Bluetooth settings for $name');

    try {
      await classicMethods.invokeMethod('openBluetoothSettings');
      showMessage(
        'Select $name in Bluetooth settings to connect it',
      );
    } on PlatformException catch (error) {
      addLog('Bluetooth settings error: ${error.message}');
      showMessage(error.message ?? 'Could not open Bluetooth settings');
    } catch (error) {
      addLog('Connection settings error: $error');
      showMessage('Could not open Bluetooth settings');
    }
  }

  Future<void> connectBle(BluetoothDevice device) async {
    final name = device.platformName.isNotEmpty
        ? device.platformName
        : device.remoteId.toString();

    addLog('Connecting to BLE device: $name');

    try {
      await device.connect(
        license: License.free,
        timeout: const Duration(seconds: 15),
      );

      addLog('BLE connected: $name');
      showMessage('BLE connected: $name');
    } catch (error) {
      addLog('BLE connection error: $error');
      showMessage('BLE connection failed');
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

    classicMethods.invokeMethod('stopClassicScan').catchError((_) {});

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
                        trailing: ElevatedButton(
                          onPressed: () => connectBle(device),
                          child: const Text('Connect'),
                        ),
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
                    final id = device['id']?.toString() ?? '';
                    final name =
                        device['name']?.toString() ?? 'Unknown Device';
                    final bondState =
                        device['bondState']?.toString() ?? 'unknown';

                    final isPaired = bondState == 'paired';
                    final isPairing =
                        bondState == 'pairing' ||
                        pairingDevices.contains(id);

                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.bluetooth_audio),
                        title: Text(name),
                        subtitle: Text(
                          'ID: $id\n'
                          'Status: ${isPaired ? 'Paired' : isPairing ? 'Pairing...' : 'Not paired'}',
                        ),
                        isThreeLine: true,
                        trailing: isPaired
                            ? ElevatedButton(
                                onPressed: () =>
                                    connectClassicDevice(device),
                                child: const Text('Connect'),
                              )
                            : ElevatedButton(
                                onPressed: isPairing
                                    ? null
                                    : () => pairClassicDevice(device),
                                child: Text(
                                  isPairing ? 'Pairing...' : 'Pair',
                                ),
                              ),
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
