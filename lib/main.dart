import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:http/http.dart'as http;
import 'package:media_store_plus/media_store_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
const Uuid uuid = Uuid();

// Backend URL
// Android phone connected by USB: run `adb reverse tcp:8080 tcp:8080`.
// The app can then reach the laptop backend through 127.0.0.1.
String get baseUrl {
  return 'http://192.168.1.26:8080';
}

// Stores phone-user details and their devices in the app's private folder.
class UserJsonStorage {
  static Future<File> _getFile(String phoneNumber) async {
    final directory = await getApplicationSupportDirectory();
    final safePhone = phoneNumber.replaceAll(RegExp(r'[^0-9]'), '');
    return File('${directory.path}/hm_${safePhone}_auto.json');
  }

  static Future<void> save({
    required String homeId,
    required String phoneNumber,
    required String role,
    required bool isNewRegistration,
    required List<Map<String, String>> devices,
  }) async {
    if (phoneNumber.isEmpty) return;

    final file = await _getFile(phoneNumber);
    final userDevices = <String, dynamic>{};

    for (var index = 0; index < devices.length; index++) {
      final device = devices[index];
      final deviceNumber = index + 1;
      final deviceKey = 'device_$deviceNumber';
     final mac = (device['MAC'] ?? '').trim();
     final deviceId = (device['id'] ?? '').trim();
      final roomName = (device['roomName'] ?? device['room'] ?? '').trim();
      final deviceName =
          (device['device_name'] ?? device['name'] ?? 'Device $deviceNumber')
              .trim();
      final relay1Name =
          (device['relay1Name'] ?? 'Relay 1').trim();
      final relay2Name =
          (device['relay2Name'] ?? 'Relay 2').trim();
      final relay1On =
          (device['relay1On'] ?? 'false').toLowerCase() == 'true';
      final relay2On =
          (device['relay2On'] ?? 'false').toLowerCase() == 'true';

      userDevices[deviceKey] = <String, dynamic>{
        'device_id': deviceId,
        'mac_$deviceNumber': mac,
        'room_$deviceNumber': roomName,
        'device_${deviceNumber}_name': deviceName,
        
        'relay_count': int.tryParse(device['relay'] ?? '2') ?? 2,
        'connected': (device['connected'] ?? 'false').toLowerCase() == 'true',
        'd${deviceNumber}r1': {
          'd${deviceNumber}r1_name': relay1Name,
          'd${deviceNumber}r1_Id': 1,
          'd${deviceNumber}r1_on': relay1On,
        },
        'd${deviceNumber}r2': {
          'd${deviceNumber}r2_name': relay2Name,
          'd${deviceNumber}r2_Id': 2,
          'd${deviceNumber}r2_on': relay2On,
        },
      };
    }

    final jsonData = <String, dynamic>{
      'user_number': phoneNumber.replaceAll(RegExp(r'[^0-9]'), ''),
      'user_devices': userDevices,
    };

    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(jsonData),
      flush: true,
    );
    debugPrint('User device JSON saved: ${file.path}');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (Platform.isAndroid) {
    await MediaStore.ensureInitialized();
    MediaStore.appFolder = 'SmartHome';
  }

  runApp(const SmartHomeApp());
}

class SmartHomeApp extends StatelessWidget {
  const SmartHomeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Home',
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const LoginScreen(),
    );
  }
}

enum OtpMethod { email, phone }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final emailController = TextEditingController();
  final phoneController = TextEditingController();
  final otpController = TextEditingController();

  OtpMethod selectedMethod = OtpMethod.email;

  bool isRegistering = false;
  bool otpRequested = false;
  bool isLoading = false;

  bool get isEmail => selectedMethod == OtpMethod.email;

  @override
  void dispose() {
    emailController.dispose();
    phoneController.dispose();
    otpController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String get endpointForSend {
    if (isEmail) {
      return isRegistering ? 'email-register' : 'email-login';
    }
    return isRegistering ? 'register' : 'send-otp';
  }

  String get endpointForVerify {
    if (isEmail) {
      return isRegistering
          ? 'verify-email-register'
          : 'verify-email-login';
    }
    return isRegistering ? 'verify-owner' : 'verify-login';
  }

  Future<void> sendOtp() async {
    if (isLoading) return;

    final email = emailController.text.trim().toLowerCase();
    final phone = phoneController.text.trim();

    if (isEmail) {
      final validEmail = RegExp(
        r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
      ).hasMatch(email);

      if (!validEmail) {
        showMessage('Please enter a valid email address.');
        return;
      }
    } else {
      if (!RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
        showMessage('Please enter a valid 10-digit phone number.');
        return;
      }
    }

    setState(() => isLoading = true);

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/$endpointForSend'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(
          isEmail ? {'email': email} : {'phone': phone},
        ),
      ).timeout(const Duration(seconds: 30));

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      if (!mounted) return;

      if (response.statusCode == 200 && data['success'] == true) {
        setState(() {
          otpRequested = true;
          otpController.clear();
        });

        showMessage(
          isEmail
              ? 'OTP sent to your email. Check Inbox or Spam.'
              : 'Demo OTP generated. Check laptop backend terminal.',
        );
      } else {
        showMessage(
          data['message']?.toString() ?? 'Failed to request OTP.',
        );
      }
    } catch (error) {
      showMessage(
        'Cannot connect to backend. Check server and Wi-Fi connection.',
      );
      debugPrint('Send OTP error: $error');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> verifyOtp() async {
    if (isLoading) return;

    if (!otpRequested) {
      showMessage('Please request an OTP first.');
      return;
    }

    final otp = otpController.text.trim();

    if (!RegExp(r'^[0-9]{6}$').hasMatch(otp)) {
      showMessage('Please enter a valid 6-digit OTP.');
      return;
    }

    setState(() => isLoading = true);

    try {
      final email = emailController.text.trim().toLowerCase();
      final phone = phoneController.text.trim();

      final requestBody = isEmail
          ? {'email': email, 'otp': otp}
          : {'phone': phone, 'otp': otp};

      final response = await http.post(
        Uri.parse('$baseUrl/$endpointForVerify'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(requestBody),
      ).timeout(const Duration(seconds: 15));

      final data = jsonDecode(response.body) as Map<String, dynamic>;

      if (!mounted) return;

      if (response.statusCode == 200 && data['success'] == true) {
        final homeId = data['homeId']?.toString();
        final token = data['token']?.toString();
        final role = data['role']?.toString();

        if (homeId == null || homeId.isEmpty) {
          showMessage('Home ID missing from server response.');
          return;
        }

        if (token == null ||
            token.isEmpty ||
            role == null ||
            role.isEmpty) {
          showMessage('Login token or role missing from server response.');
          return;
        }

        final registered = isRegistering;
        final identity = isEmail
            ? (data['email']?.toString() ?? email)
            : (data['phone']?.toString() ?? phone);

        final method = selectedMethod;

        setState(() {
          otpRequested = false;
          otpController.clear();
        });

        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => HomeScreen(
              homeId: homeId,
              identity: identity,
              method: method,
              registered: registered,
              token: token,
              role: role,
            ),
          ),
        );
      } else {
        showMessage(
          data['message']?.toString() ?? 'OTP verification failed.',
        );
      }
    } catch (error) {
      showMessage('Cannot connect to backend.');
      debugPrint('Verify OTP error: $error');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void changeMode(bool register) {
    if (isLoading) return;

    setState(() {
      isRegistering = register;
      otpRequested = false;
      emailController.clear();
      phoneController.clear();
      otpController.clear();
    });
  }

  void changeMethod(OtpMethod method) {
    if (isLoading || selectedMethod == method) return;

    setState(() {
      selectedMethod = method;
      otpRequested = false;
      otpController.clear();
    });
  }

  InputDecoration inputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF9698BD)),
      prefixIcon: Icon(icon, color: const Color(0xFFD0D2F4)),
      filled: true,
      fillColor: const Color(0x5919183C),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 18,
        vertical: 19,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(
          color: Color(0xFF49477E),
          width: 1.2,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(
          color: Color(0xFF9C7BFF),
          width: 1.6,
        ),
      ),
    );
  }

  Widget methodButton({
    required OtpMethod method,
    required String label,
    required IconData icon,
  }) {
    final selected = selectedMethod == method;

    return Expanded(
      child: OutlinedButton.icon(
        onPressed: isLoading ? null : () => changeMethod(method),
        icon: Icon(icon, size: 19),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor:
              selected ? Colors.white : const Color(0xFFC7C9E8),
          backgroundColor: selected
              ? const Color(0xFF6244B7)
              : const Color(0x3319183C),
          side: BorderSide(
            color: selected
                ? const Color(0xFFAA85FF)
                : const Color(0xFF49477E),
          ),
          padding: const EdgeInsets.symmetric(vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF080E28),
              Color(0xFF17143D),
              Color(0xFF452078),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 26,
                vertical: 20,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    const SmartHomeIllustration(),
                    const SizedBox(height: 12),
                    const Text(
                      'Smart Home',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Your Home. Smarter. Safer.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        color: Color(0xFFC7C9E8),
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      isRegistering ? 'Register Your Home' : 'Welcome Back',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isRegistering
                          ? 'Verify your ${isEmail ? 'email' : 'phone number'} to register'
                          : 'Enter your ${isEmail ? 'email' : 'phone number'} to continue',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFFC7C9E8),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        methodButton(
                          method: OtpMethod.email,
                          label: 'Email',
                          icon: Icons.email_outlined,
                        ),
                        const SizedBox(width: 12),
                        methodButton(
                          method: OtpMethod.phone,
                          label: 'Phone',
                          icon: Icons.phone_android,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (isEmail)
                      TextField(
                        controller: emailController,
                        enabled: !otpRequested && !isLoading,
                        keyboardType: TextInputType.emailAddress,
                        textCapitalization: TextCapitalization.none,
                        autocorrect: false,
                        style: const TextStyle(color: Colors.white),
                        decoration: inputDecoration(
                          hint: 'Email Address',
                          icon: Icons.email_outlined,
                        ),
                      )
                    else
                      TextField(
                        controller: phoneController,
                        enabled: !otpRequested && !isLoading,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        style: const TextStyle(color: Colors.white),
                        decoration: inputDecoration(
                          hint: 'Phone Number',
                          icon: Icons.phone_android,
                        ).copyWith(
                          prefixText: '+91  ',
                          prefixStyle: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    const SizedBox(height: 18),
                    if (otpRequested) ...[
                      TextField(
                        controller: otpController,
                        enabled: !isLoading,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        style: const TextStyle(
                          color: Colors.white,
                          letterSpacing: 5,
                        ),
                        decoration: inputDecoration(
                          hint: 'Enter 6-digit OTP',
                          icon: Icons.lock_outline,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isEmail
                            ? 'Check your email Inbox or Spam for the OTP.'
                            : 'Demo OTP appears in your laptop backend terminal.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFC7C9E8),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: isLoading
                            ? null
                            : () {
                                setState(() {
                                  otpRequested = false;
                                  otpController.clear();
                                });
                              },
                        child: Text(
                          isEmail
                              ? 'Change Email Address'
                              : 'Change Phone Number',
                          style: const TextStyle(
                            color: Color(0xFFAA85FF),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Container(
                      height: 58,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(32),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF3998FF),
                            Color(0xFF6950FF),
                            Color(0xFFBB45F5),
                          ],
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x40754AFF),
                            blurRadius: 18,
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ElevatedButton(
                        onPressed: isLoading
                            ? null
                            : (otpRequested ? verifyOtp : sendOtp),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          foregroundColor: Colors.white,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(32),
                          ),
                        ),
                        child: isLoading
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    otpRequested
                                        ? (isRegistering
                                            ? 'Verify & Register'
                                            : 'Verify & Log In')
                                        : 'Send OTP',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Icon(Icons.arrow_forward),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          isRegistering ? 'Already registered?' : 'New owner?',
                          style: const TextStyle(
                            color: Color(0xFFC7C9E8),
                          ),
                        ),
                        TextButton(
                          onPressed: isLoading
                              ? null
                              : () => changeMode(!isRegistering),
                          child: Text(
                            isRegistering ? 'Log In' : 'Register',
                            style: const TextStyle(
                              color: Color(0xFFAA85FF),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// HOME PAGE
class HomeScreen extends StatefulWidget {
  final String homeId;
  final String identity;
  final OtpMethod method;
  final bool registered;
  final String token;
  final String role;

  const HomeScreen({
    super.key,
    required this.homeId,
    required this.identity,
    required this.method,
    required this.registered,
    required this.token,
    required this.role,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<Map<String, String>> devices = [];
  Timer? deviceSyncTimer;

  @override
 @override
void initState() {
  super.initState();

  _loadDevices();

  if (canUseDeviceBackend) {
    deviceSyncTimer = Timer.periodic(
      const Duration(seconds: 5),
      (timer) {
        _fetchDevicesFromBackend(showErrors: false);
      },
    );
  }
}
  bool isLoadingDevices = false;

  // Current backend device APIs are enabled only for Email MASTER accounts.
 // Email MASTER and Phone OWNER both can use device backend.
bool get canUseDeviceBackend {
  final role = widget.role.toUpperCase();

  return (widget.method == OtpMethod.phone &&
          role == 'PHONE_OWNER') ||
      (widget.method == OtpMethod.email &&
          role == 'MASTER');
}

  Map<String, String> _deviceFromBackend(Map<String, dynamic> item) {
  final name = (item['name'] ?? item['device_name'] ?? '').toString();
  final mac = (item['mac'] ?? item['MAC'] ?? item['address'] ?? '').toString();

  return {
    'deviceId': (item['deviceId'] ?? item['id'] ?? '').toString(),
    'name': name,
    'device_name': name,
    'type': (item['type'] ?? 'Device').toString(),
    'MAC': mac,
    'address': (item['address'] ?? mac).toString(),
    'relay': (item['relay'] ?? 2).toString(),
    'connected': item['connected'] == true ||
            item['connected'].toString().toLowerCase() == 'true'
        ? 'true'
        : 'false',
    'roomName': (item['roomName'] ?? '').toString(),
    'relay1Name': (item['relay1Name'] ?? 'Relay 1').toString(),
    'relay2Name': (item['relay2Name'] ?? 'Relay 2').toString(),
    'relay1State': item['relay1State'] == true ? 'true' : 'false',
    'relay2State': item['relay2State'] == true ? 'true' : 'false',
  };
}

  Future<void> _loadDevices() async {
    // Load the local copy first so the screen can show saved device details
    // immediately, including relay names.
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('smart_home_devices_${widget.homeId}');

    if (saved != null && saved.isNotEmpty) {
      try {
        final decoded = jsonDecode(saved) as List<dynamic>;
        if (!mounted) return;
        setState(() {
          devices
            ..clear()
            ..addAll(decoded.map(
              (item) => Map<String, String>.from(item as Map),
            ));
        });
      } catch (error) {
        debugPrint('Could not load saved devices: $error');
      }
    }

    // For Email MASTER accounts, the backend database is the source of truth.
    if (canUseDeviceBackend) {
      await _fetchDevicesFromBackend(showErrors: false);
    }

    // Create the profile JSON for a newly registered phone account.
    // On later logins this updates an existing file without resetting its date.
    await _saveDevices();
  }

 

Future<void> _saveDevices() async {
  final prefs = await SharedPreferences.getInstance();

  final devicesJson = jsonEncode(devices);

  // Save devices in app's private storage.
  await prefs.setString(
    'smart_home_devices_${widget.homeId}',
    devicesJson,
  );

  // Save a separate JSON file for each phone number.
  if (Platform.isAndroid && widget.method == OtpMethod.phone) {
    try {
      final tempDirectory = await getTemporaryDirectory();

      final phoneNumber = widget.identity;
      final safePhone = phoneNumber.replaceAll(
        RegExp(r'[^0-9]'),
        '',
      );

      final jsonData = {
        'phoneNumber': phoneNumber,
        'devices': devices,
      };

      final tempFile = File(
        '${tempDirectory.path}/hm_$safePhone.json',
      );

      await tempFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(jsonData),
        flush: true,
      );

      final saveInfo = await MediaStore().saveFile(
        tempFilePath: tempFile.path,
        dirType: DirType.download,
        dirName: DirName.download,
        relativePath: 'SmartHome',
      );

      if (saveInfo != null && saveInfo.isSuccessful) {
        debugPrint('Public JSON saved: ${saveInfo.name}');
      } else {
        debugPrint('Public JSON save failed');
      }
    } catch (e) {
      debugPrint('Public JSON error: $e');
    }
  }

  // Keep existing private user JSON storage in sync.
  if (widget.method == OtpMethod.phone) {
    await UserJsonStorage.save(
      homeId: widget.homeId,
      phoneNumber: widget.identity,
      role: widget.role,
      isNewRegistration: widget.registered,
      devices: devices,
    );
  }
}


  Future<void> _fetchDevicesFromBackend({bool showErrors = true}) async {
    if (!canUseDeviceBackend) return;

    if (mounted) setState(() => isLoadingDevices = true);

    try {
      final response = await http.get(
        Uri.parse('$baseUrl/devices'),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 20));

      final dynamic decoded = jsonDecode(response.body);

      if (response.statusCode == 200 && decoded is Map<String, dynamic>) {
        final rawDevices = decoded['devices'];

        if (rawDevices is List) {
          final serverDevices = rawDevices
              .whereType<Map>()
              .map((item) => _deviceFromBackend(
                    Map<String, dynamic>.from(item),
                  ))
              .toList();

          // Keep locally saved relay labels when the same backend device exists.
          

          if (!mounted) return;
          setState(() {
            devices
              ..clear()
              ..addAll(serverDevices);
          });
          await _saveDevices();
        } else if (showErrors) {
          _showMessage('Backend response mein devices list nahi mili.');
        }
      } else {
        final message = decoded is Map
            ? (decoded['message']?.toString() ?? 'Could not load devices.')
            : 'Could not load devices.';
        if (showErrors) _showMessage(message);
        debugPrint('Load devices failed: ${response.statusCode} ${response.body}');
      }
    } catch (error) {
      if (showErrors) {
        _showMessage('Backend se devices load nahi ho sake. Server check karo.');
      }
      debugPrint('Load devices error: $error');
    } finally {
      if (mounted) setState(() => isLoadingDevices = false);
    }
  }
  Future<Map<String, String>?> _fetchSingleDeviceFromBackend(
    String deviceId,
  ) async {
    if (!canUseDeviceBackend) return null;

    try {
      final response = await http.get(
        Uri.parse('$baseUrl/devices'),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) return null;

      final rawDevices = decoded['devices'];

      if (rawDevices is! List) return null;

      for (final item in rawDevices) {
        if (item is Map) {
          final device = _deviceFromBackend(
            Map<String, dynamic>.from(item),
          );

          if (device['deviceId'] == deviceId) {
            return device;
          }
        }
      }

      return null;
    } catch (error) {
      debugPrint('Single device sync error: $error');
      return null;
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> openConfigurePage() async {
    final device = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => const ConfigurePage(),
      ),
    );

    if (!mounted || device == null) return;

    if (canUseDeviceBackend) {
      try {
        final response = await http.post(
          Uri.parse('$baseUrl/devices'),
          headers: {
            'Authorization': 'Bearer ${widget.token}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'name': device['name'] ?? device['device_name'] ?? '',
            'type': device['type'] ?? 'Device',
            'mac': device['MAC'] ?? device['address'] ?? '',
            'address': device['address'] ?? device['MAC'] ?? '',
            'relay': int.tryParse(device['relay'] ?? '2') ?? 2,
            'connected': device['connected'] == 'true',
          }),
        ).timeout(const Duration(seconds: 20));

        dynamic data;
        try {
          data = jsonDecode(response.body);
        } catch (_) {
          data = null;
        }

        if (response.statusCode == 200 || response.statusCode == 201) {
          await _fetchDevicesFromBackend();
          if (!mounted) return;
          _showMessage('${device['name']} added successfully.');
        } else {
          final message = data is Map
              ? (data['message']?.toString() ?? 'Device save nahi hua.')
              : 'Device save nahi hua.';
          _showMessage(message);
          debugPrint('Save device failed: ${response.statusCode} ${response.body}');
        }
      } catch (error) {
        _showMessage('Backend se connect nahi ho paya. Device save nahi hua.');
        debugPrint('Save device error: $error');
      }
      return;
    }

    // Existing local-only behavior for accounts not yet enabled for device APIs.
    setState(() {
      devices.add(device);
    });
    await _saveDevices();
    if (!mounted) return;
    _showMessage('${device['name']} added successfully (local storage).');
  }

  Future<void> _confirmDeleteDevice(int index) async {
    if (index < 0 || index >= devices.length) return;

    final deviceName = devices[index]['name'] ?? 'this device';

    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF17143D),
          title: const Text(
            'Delete device?',
            style: TextStyle(color: Colors.white),
          ),
          content: Text(
            'Are you sure you want to delete "$deviceName"?',
            style: const TextStyle(color: Color(0xFFC7C9E8)),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: Color(0xFFC4B5FD)),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (shouldDelete != true || !mounted) return;
    if (index >= devices.length) return;

    await _deleteDevice(index);
  }

  Future<void> _deleteDevice(int index) async {
    final device = devices[index];
    final deviceId = device['deviceId'];

    if (canUseDeviceBackend && deviceId != null && deviceId.isNotEmpty) {
      try {
        final response = await http.delete(
          Uri.parse('$baseUrl/devices/${Uri.encodeComponent(deviceId)}'),
          headers: {
            'Authorization': 'Bearer ${widget.token}',
            'Content-Type': 'application/json',
          },
        ).timeout(const Duration(seconds: 20));

        if (response.statusCode != 200) {
          dynamic data;
          try {
            data = jsonDecode(response.body);
          } catch (_) {
            data = null;
          }
          final message = data is Map
              ? (data['message']?.toString() ?? 'Device delete nahi hua.')
              : 'Device delete nahi hua.';
          _showMessage(message);
          debugPrint('Delete device failed: ${response.statusCode} ${response.body}');
          return;
        }

        await _fetchDevicesFromBackend();
        if (mounted) _showMessage('Device deleted successfully.');
        return;
      } catch (error) {
        _showMessage('Backend se connect nahi ho paya. Device delete nahi hua.');
        debugPrint('Delete device error: $error');
        return;
      }
    }

    setState(() {
      devices.removeAt(index);
    });
    await _saveDevices();
    if (mounted) _showMessage('Device removed.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080E28),
      appBar: AppBar(
        title: const Text('Smart Home'),
        backgroundColor: const Color(0xFF17143D),
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          if (canUseDeviceBackend)
            IconButton(
              tooltip: 'Refresh devices',
              onPressed: isLoadingDevices
                  ? null
                  : () => _fetchDevicesFromBackend(),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Welcome Home!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Home ID: ${widget.homeId}',
                style: const TextStyle(
                  color: Color(0xFFC7C9E8),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'My Devices',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Configure device',
                    onPressed: openConfigurePage,
                    icon: const Icon(
                      Icons.add_circle_outline,
                      color: Color(0xFFC4B5FD),
                      size: 30,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (isLoadingDevices && devices.isEmpty)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                Expanded(
                  child: devices.isEmpty
                      ? Center(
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
                            child: const Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.devices_other,
                                  size: 76,
                                  color: Color(0xFFC4B5FD),
                                ),
                                SizedBox(height: 18),
                                Text(
                                  'No devices added',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                SizedBox(height: 10),
                                Text(
                                  'Your smart devices will appear here '
                                  'after you configure and save them.',
                                  style: TextStyle(
                                    color: Color(0xFFC7C9E8),
                                    fontSize: 14,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: devices.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final device = devices[index];
                            final type = device['type'] ?? 'Device';

                            return Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF17143D),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: const Color(0xFF452078),
                                ),
                              ),
                              child: ListTile(
                                leading: Icon(
                                  type == 'Wi-Fi'
                                      ? Icons.wifi
                                      : Icons.bluetooth,
                                  color: const Color(0xFFC4B5FD),
                                  size: 30,
                                ),
                                title: Text(
                                  device['name'] ?? 'Unnamed device',
                                  style: const TextStyle(color: Colors.white),
                                ),
                                subtitle: Text(
                                  '$type device',
                                  style: const TextStyle(
                                    color: Color(0xFFC7C9E8),
                                  ),
                                ),
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => DeviceDetailsPage(
                                        device: Map<String, String>.from(device),
                                          fetchDeviceFromBackend: _fetchSingleDeviceFromBackend,
                                       onDeviceUpdated: (updatedDevice) async {
  final deviceIndex = devices.indexWhere(
    (item) => item['deviceId'] == updatedDevice['deviceId'],
  );

  if (deviceIndex == -1) return;

  setState(() {
    devices[deviceIndex] = updatedDevice;
  });

  await _saveDevices();

  if (!canUseDeviceBackend) return;

  try {
    final deviceId = updatedDevice['deviceId'];

    if (deviceId == null || deviceId.isEmpty) return;

    final response = await http.put(
      Uri.parse('$baseUrl/devices/$deviceId'),
      headers: {
        'Authorization': 'Bearer ${widget.token}',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'name': updatedDevice['name'] ?? '',
        'roomName': updatedDevice['roomName'] ?? '',
        'relay1Name': updatedDevice['relay1Name'] ?? 'Relay 1',
        'relay2Name': updatedDevice['relay2Name'] ?? 'Relay 2',
        'relay1State': updatedDevice['relay1State'] == 'true',
        'relay2State': updatedDevice['relay2State'] == 'true',
      }),
    ).timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      debugPrint(
        'Update device failed: ${response.statusCode} ${response.body}',
      );
    }
  } catch (error) {
    
    debugPrint('Update device error: $error');
  }
},
                                      ),
                                    ),
                                  );
                                },
trailing: IconButton(
                                  tooltip: 'Remove device',
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: Colors.white70,
                                  ),
                                  onPressed: () => _confirmDeleteDevice(index),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: openConfigurePage,
                  icon: const Icon(Icons.settings),
                  label: const Text('Configure Device'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6D4AFF),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 17),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
   @override
  void dispose() {
    deviceSyncTimer?.cancel();
    super.dispose();
  }
}

// DEVICE DETAILS PAGE
class DeviceDetailsPage extends StatefulWidget {
  final Map<String, String> device;
  final ValueChanged<Map<String, String>> onDeviceUpdated;
final Future<Map<String, String>?> Function(String deviceId)?
    fetchDeviceFromBackend;

  const DeviceDetailsPage({
    super.key,
    required this.device,
    required this.onDeviceUpdated,
        this.fetchDeviceFromBackend,
  });

  @override
  State<DeviceDetailsPage> createState() => _DeviceDetailsPageState();
}

class _DeviceDetailsPageState extends State<DeviceDetailsPage> {
  Timer? deviceDetailsSyncTimer;
bool isSyncingDeviceDetails = false;
  bool relay1On = false;
  bool relay2On = false;

  late String relay1Name;
  late String relay2Name;

 @override
void initState() {
  super.initState();

  relay1Name = widget.device['relay1Name'] ?? 'Relay 1';
  relay2Name = widget.device['relay2Name'] ?? 'Relay 2';

  relay1On = (widget.device['relay1State'] ??
          widget.device['relay1On'] ??
          'false') == 'true';

  relay2On = (widget.device['relay2State'] ??
          widget.device['relay2On'] ??
          'false') == 'true';

          if (widget.fetchDeviceFromBackend != null) {
    _syncDeviceDetails();

    deviceDetailsSyncTimer = Timer.periodic(
      const Duration(seconds: 5),
      (timer) {
        _syncDeviceDetails();
      },
    );
  }
}
  Future<void> _syncDeviceDetails() async {
    if (isSyncingDeviceDetails || !mounted) return;

    final fetchDevice = widget.fetchDeviceFromBackend;
    final deviceId = widget.device['deviceId'];

    if (fetchDevice == null || deviceId == null || deviceId.isEmpty) {
      return;
    }

    isSyncingDeviceDetails = true;

    try {
      final latestDevice = await fetchDevice(deviceId);

      if (!mounted || latestDevice == null) return;

      setState(() {
        widget.device.addAll(latestDevice);

        relay1Name = latestDevice['relay1Name'] ?? relay1Name;
        relay2Name = latestDevice['relay2Name'] ?? relay2Name;

        relay1On = latestDevice['relay1State'] == 'true';
        relay2On = latestDevice['relay2State'] == 'true';
      });
    } catch (error) {
      debugPrint('Device details sync error: $error');
    } finally {
      isSyncingDeviceDetails = false;
    }
  } 
Future<void> editDeviceDetails() async {
  var newName =
      widget.device['device_name'] ?? widget.device['name'] ?? '';

  var newRoom = widget.device['roomName'] ?? '';

  final result = await showDialog<Map<String, String>>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: const Color(0xFF17143D),
        title: const Text(
          'Edit Device Details',
          style: TextStyle(color: Colors.white),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: newName,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Device Name',
              ),
              onChanged: (value) {
                newName = value;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: newRoom,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Room Name',
              ),
              onChanged: (value) {
                newRoom = value;
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
            },
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final name = newName.trim();
              final room = newRoom.trim();

              if (name.isEmpty || room.isEmpty) return;

              Navigator.of(dialogContext).pop({
                'name': name,
                'roomName': room,
              });
            },
            child: const Text('Save'),
          ),
        ],
      );
    },
  );

  if (result == null || !mounted) return;

  setState(() {
    widget.device['name'] = result['name']!;
    widget.device['device_name'] = result['name']!;
    widget.device['roomName'] = result['roomName']!;
  });

  widget.onDeviceUpdated(
    Map<String, String>.from(widget.device),
  );

  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Device details updated in JSON.'),
    ),
  );
}


  Future<void> renameRelay({required int relayNumber}) async {
  String newName = relayNumber == 1 ? relay1Name : relay2Name;

  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: const Color(0xFF17143D),
        title: Text(
          'Rename Relay $relayNumber',
          style: const TextStyle(color: Colors.white),
        ),
        content: TextFormField(
          initialValue: newName,
          autofocus: true,
          maxLength: 30,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'Enter new name',
            hintText: 'e.g. Bedroom Light',
          ),
          onChanged: (value) {
            newName = value;
          },
          onFieldSubmitted: (value) {
            Navigator.pop(dialogContext, value.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext, newName.trim());
            },
            child: const Text('Save'),
          ),
        ],
      );
    },
  );

  if (result == null || result.trim().isEmpty || !mounted) return;

  setState(() {
    if (relayNumber == 1) {
      relay1Name = result.trim();
      widget.device['relay1Name'] = result.trim();
    } else {
      relay2Name = result.trim();
      widget.device['relay2Name'] = result.trim();
    }
  });

  widget.onDeviceUpdated(Map<String, String>.from(widget.device));

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Relay $relayNumber name saved.')),
  );
}

  Widget detailRow(String label, String value, IconData icon) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF17143D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF452078)),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFFC4B5FD), size: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(
                  color: Color(0xFFC7C9E8), fontSize: 13,
                )),
                const SizedBox(height: 5),
                SelectableText(value.isEmpty ? 'Not available' : value,
                  style: const TextStyle(
                    color: Colors.white, fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget relayCard({
    required String title,
    required bool isOn,
    required ValueChanged<bool> onChanged,
    required VoidCallback onRename,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF17143D),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF452078)),
      ),
      child: Row(
        children: [
          const Icon(Icons.electrical_services,
              color: Color(0xFFC4B5FD), size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(
                  color: Colors.white, fontSize: 17,
                  fontWeight: FontWeight.w600,
                )),
                Text(isOn ? 'ON' : 'OFF',
                  style: TextStyle(
                    color: isOn ? Colors.greenAccent : const Color(0xFFC7C9E8),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Rename $title',
            onPressed: onRename,
            icon: const Icon(Icons.edit_outlined,
                color: Color(0xFFC4B5FD)),
          ),
          Switch(
            value: isOn,
            activeThumbColor: const Color(0xFFC4B5FD),
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
  @override
  void dispose() {
    deviceDetailsSyncTimer?.cancel();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    final deviceName =
        widget.device['device_name'] ?? widget.device['name'] ?? 'Unknown';
    final macAddress =
        widget.device['MAC'] ?? widget.device['address'] ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFF080E28),
      appBar: AppBar(
        title: const Text('Device Details'),
        backgroundColor: const Color(0xFF17143D),
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Edit device and room name',
            onPressed: editDeviceDetails,
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Icon(Icons.memory, size: 64, color: Color(0xFFC4B5FD)),
            const SizedBox(height: 12),
            Text(deviceName, textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white, fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 24),
            detailRow('Device Name', deviceName, Icons.devices),
            detailRow(
  'Room Name',
  widget.device['roomName'] ?? '',
  Icons.meeting_room_outlined,
),
            detailRow('MAC Address', macAddress, Icons.bluetooth),
            detailRow('Connection Type',
                widget.device['type'] ?? 'Not available', Icons.cable),
            detailRow('Relay Count', widget.device['relay'] ?? '2',
                Icons.electrical_services),
            const SizedBox(height: 8),
            const Text('Relay Controls', style: TextStyle(
              color: Colors.white, fontSize: 20,
              fontWeight: FontWeight.w600,
            )),
            const SizedBox(height: 12),
            relayCard(
              title: relay1Name,
              isOn: relay1On,
              onChanged: (value) {
                setState(() {
                  relay1On = value;
                  widget.device['relay1On'] = value.toString();
                });
                widget.onDeviceUpdated(Map<String, String>.from(widget.device));
              },
              onRename: () => renameRelay(relayNumber: 1),
            ),
            relayCard(

              title: relay2Name,
              isOn: relay2On,
              onChanged: (value) {
                setState(() {
                  relay2On = value;
                  widget.device['relay2On'] = value.toString();
                });
                widget.onDeviceUpdated(Map<String, String>.from(widget.device));
              },
              onRename: () => renameRelay(relayNumber: 2),
            ),
            const SizedBox(height: 8),
            const Text(
              'Note: These switches currently change the app display only. '
              'Actual device control will be connected after the relay '
              'communication protocol/API is provided.',
              style: TextStyle(color: Color(0xFFC7C9E8), fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// CONFIGURE PAGE
class ConfigurePage extends StatefulWidget {
  const ConfigurePage({super.key});

  @override
  State<ConfigurePage> createState() => _ConfigurePageState();
}

class _ConfigurePageState extends State<ConfigurePage> {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController roomController = TextEditingController();
  final FlutterClassicBluetooth classicBluetooth = FlutterClassicBluetooth();

  String selectedType = 'Bluetooth BLE';
  bool isScanning = false;
  bool isConnectingClassic = false;
  bool isConnectingBle = false;
  BluetoothDevice? connectedBleDevice;
  String? connectedClassicAddress;
  BtcConnection? classicConnection;
  List<BtcDevice> classicResults = [];
  String? selectedBleAddress;
  final List<Map<String, dynamic>> wifiResults = [];
  String? selectedWiFiAddress;
  int? selectedWiFiPort;
  bool isConnectingWiFi = false;

  @override
  void dispose() {
    nameController.dispose();
    roomController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> scanForDevices() async {
    if (selectedType == 'Wi-Fi') {
      await scanWiFiDevices();
      return;
    }

    if (isScanning) return;

    // Generic Bluetooth Classic scanning is Android-only in this app.
    if (selectedType == 'Bluetooth Classic' && !Platform.isAndroid) {
      showMessage(
        'Bluetooth Classic scanning is not supported on iPhone. '
        'Please select Bluetooth BLE or Wi-Fi.',
      );
      return;
    }

    setState(() => isScanning = true);

    try {
      if (selectedType == 'Bluetooth Classic') {
        final permissionStatus =
            await classicBluetooth.requestPermissions();

        if (permissionStatus != BtcPermissionStatus.granted &&
            permissionStatus != BtcPermissionStatus.notRequired) {
          showMessage(
            'Bluetooth permission was not granted. Please allow it and try again.',
          );
          return;
        }

        final supported = await classicBluetooth.isSupported();
        if (!supported) {
          showMessage('This device does not support Bluetooth Classic.');
          return;
        }

        final enabled = await classicBluetooth.isEnabled();
        if (!enabled) {
          showMessage('Please turn on Bluetooth in your phone settings.');
          return;
        }

        final devices = await classicBluetooth.scan(
          timeout: const Duration(seconds: 10),
        );

        if (!mounted) return;
        setState(() => classicResults = devices);
        showMessage(
          devices.isEmpty
              ? 'No Classic devices found. Try pairing the device in Android Bluetooth settings first.'
              : 'Classic scan finished. Tap a device to connect.',
        );
      } else {
        // Android 12+ permissions are requested only on Android.
        // iOS BLE permissions are handled by FlutterBluePlus.
        if (Platform.isAndroid) {
          final scanPermission =
              await Permission.bluetoothScan.request();
          final connectPermission =
              await Permission.bluetoothConnect.request();

          if (!scanPermission.isGranted ||
              !connectPermission.isGranted) {
            showMessage(
              'Bluetooth permission is required to scan BLE devices.',
            );
            return;
          }
        }

        final supported = await FlutterBluePlus.isSupported;
        if (!supported) {
          showMessage(
            'This phone does not support Bluetooth Low Energy.',
          );
          return;
        }

        final adapterState =
            await FlutterBluePlus.adapterState.first;
        if (adapterState != BluetoothAdapterState.on) {
          showMessage('Please turn on Bluetooth, then scan again.');
          return;
        }

        await FlutterBluePlus.startScan(
          timeout: const Duration(seconds: 10),
        );
        showMessage('Scanning nearby BLE devices for 10 seconds...');
      }
    } catch (error) {
      showMessage('Bluetooth scan failed. Check Bluetooth and permissions.');
      debugPrint('Bluetooth scan error: $error');
    } finally {
      if (mounted) setState(() => isScanning = false);
    }
  }

 

  Future<void> scanWiFiDevices() async {
    if (isScanning) return;
    setState(() {
      isScanning = true;
      wifiResults.clear();
      selectedWiFiAddress = null;
      selectedWiFiPort = null;
    });
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      bool privateIp(String ip) =>
          ip.startsWith('192.168.') || ip.startsWith('10.') ||
          RegExp(r'^172\.(1[6-9]|2[0-9]|3[0-1])\.').hasMatch(ip);

      String? localIp;
      for (final network in interfaces) {
        if (!network.name.toLowerCase().contains('wlan') &&
            !network.name.toLowerCase().contains('wifi')) {
          continue;
        }
        for (final address in network.addresses) {
          if (privateIp(address.address)) {
            localIp = address.address;
            break;
          }
        }
        if (localIp != null) break;
      }
      if (localIp == null) {
        for (final network in interfaces) {
          for (final address in network.addresses) {
            if (privateIp(address.address)) {
              localIp = address.address;
              break;
            }
          }
          if (localIp != null) break;
        }
      }
      if (localIp == null) {
        showMessage('Phone Wi-Fi network nahi mila. Wi-Fi connect karke try karo.');
        return;
      }
      final parts = localIp.split('.');
      if (parts.length != 4) {
        showMessage('Wi-Fi network address read nahi ho saka.');
        return;
      }
      final subnet = '${parts[0]}.${parts[1]}.${parts[2]}';
      const ports = <int>[80, 443, 8080, 8000, 5000, 1883, 8883, 554, 22, 23, 445, 1400, 3000];

      Future<int?> scanHost(String ip) async {
        final attempts = ports.map((port) async {
          Socket? socket;
          try {
            socket = await Socket.connect(ip, port,
                timeout: const Duration(milliseconds: 600));
            return port;
          } catch (_) {
            return null;
          } finally {
            socket?.destroy();
          }
        });
        final values = await Future.wait(attempts);
        for (final value in values) {
          if (value != null) return value;
        }
        return null;
      }

      final found = <Map<String, dynamic>>[];
      final hosts = <String>[
        for (var n = 1; n <= 254; n++)
          if ('$subnet.$n' != localIp) '$subnet.$n',
      ];
      for (var start = 0; start < hosts.length; start += 20) {
        final end = (start + 20 < hosts.length) ? start + 20 : hosts.length;
        final results = await Future.wait(hosts.sublist(start, end).map((ip) async {
          final port = await scanHost(ip);
          if (port == null) return null;
          return <String, dynamic>{'name': 'Wi-Fi Device', 'ip': ip, 'port': port};
        }));
        for (final item in results) {
          if (item != null) found.add(item);
        }
        if (mounted) {
          setState(() {
            wifiResults
              ..clear()
              ..addAll(found);
          });
        }
      }
      if (!mounted) return;
      showMessage(found.isEmpty
          ? 'Koi responding Wi-Fi device nahi mila.'
          : '${found.length} network device(s) mile. Kisi device par tap karke connect karo.');
    } catch (error) {
      showMessage('Wi-Fi scan nahi ho saka. Phone ka Wi-Fi check karo.');
      debugPrint('Wi-Fi scan error: $error');
    } finally {
      if (mounted) setState(() => isScanning = false);
    }
  }

  Future<void> connectWiFiDevice(Map<String, dynamic> device) async {
    if (isConnectingWiFi) return;
    final ip = device['ip']?.toString() ?? '';
    final port = device['port'] as int?;
    if (ip.isEmpty || port == null) {
      showMessage('Device ka network address nahi mila.');
      return;
    }
    setState(() => isConnectingWiFi = true);
    Socket? socket;
    try {
      socket = await Socket.connect(ip, port, timeout: const Duration(seconds: 4));
      if (!mounted) return;
      setState(() {
        selectedWiFiAddress = ip;
        selectedWiFiPort = port;
        nameController.text = 'Wi-Fi Device ($ip)';
      });
      showMessage('Device reachable hai! Ab Save Device dabao.');
    } catch (error) {
      showMessage('Is device se connection nahi ho saka.');
      debugPrint('Wi-Fi connect error ($ip:$port): $error');
    } finally {
      socket?.destroy();
      if (mounted) setState(() => isConnectingWiFi = false);
    }
  }

  Widget buildWiFiResults() {
    if (wifiResults.isEmpty) {
      return const Center(
        child: Text(
          'Scan karne ke baad same Wi-Fi network par milne wale devices yahan dikhenge.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFC7C9E8)),
        ),
      );
    }
    return ListView.builder(
      itemCount: wifiResults.length,
      itemBuilder: (context, index) {
        final device = wifiResults[index];
        final ip = device['ip'] as String;
        final port = device['port'] as int;
        final selected = selectedWiFiAddress == ip && selectedWiFiPort == port;
        return Card(
          color: const Color(0xFF17143D),
          child: ListTile(
            leading: const Icon(Icons.wifi, color: Color(0xFFC4B5FD)),
            title: const Text('Wi-Fi Device'),
            subtitle: Text('$ip • Port $port'),
            trailing: selected
                ? const Icon(Icons.check_circle, color: Colors.greenAccent)
                : isConnectingWiFi
                    ? const SizedBox(width: 20, height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.link, color: Color(0xFFC4B5FD)),
            onTap: isConnectingWiFi ? null : () => connectWiFiDevice(device),
          ),
        );
      },
    );
  }

  Future<void> connectClassicDevice(BtcDevice device, String name) async {
  if (!Platform.isAndroid) {
    showMessage('Bluetooth Classic is not supported on iPhone.');
    return;
  }

  if (isConnectingClassic) return;

  final address = device.address.trim();

  if (address.isEmpty) {
    showMessage('Bluetooth device address not found.');
    return;
  }

  if (connectedClassicAddress == address && classicConnection != null) {
    showMessage('Already connected to $name.');
    return;
  }

  setState(() {
    isConnectingClassic = true;
  });

  try {
    final permissionStatus =
        await classicBluetooth.requestPermissions();

    if (permissionStatus != BtcPermissionStatus.granted &&
        permissionStatus != BtcPermissionStatus.notRequired) {
      showMessage('Bluetooth permission is required.');
      return;
    }

    if (!await classicBluetooth.isEnabled()) {
      showMessage('Please turn on Bluetooth.');
      return;
    }

    showMessage('Connecting to $name...');

    BtcConnection connection;

    try {
      connection = await classicBluetooth.connect(
        address: address,
        secure: false,
        timeout: const Duration(seconds: 20),
      );
    } catch (firstError) {
      debugPrint('Insecure connection failed: $firstError');

      connection = await classicBluetooth.connect(
        address: address,
        secure: true,
        timeout: const Duration(seconds: 20),
      );
    }

    if (!mounted) {
      await connection.finish();
      return;
    }

    setState(() {
      classicConnection = connection;
      connectedClassicAddress = address;
      nameController.text = name;
    });

    showMessage('Connected to $name successfully! Tap Save Device.');
  } catch (error) {
    showMessage('Bluetooth connection failed: $error');
    debugPrint('FULL CLASSIC ERROR: $error');
  } finally {
    if (mounted) {
      setState(() {
        isConnectingClassic = false;
      });
    }
  }
}


  Future<void> connectBleDevice(BluetoothDevice device, String name) async {
    if (isConnectingBle) return;

    final address = device.remoteId.str;
    if (connectedBleDevice?.remoteId.str == address) {
      showMessage('Already connected to $name.');
      return;
    }

    setState(() => isConnectingBle = true);
    try {
      if (!await FlutterBluePlus.isSupported) {
        showMessage('This phone does not support Bluetooth Low Energy.');
        return;
      }

      final adapterState = await FlutterBluePlus.adapterState.first;
      if (adapterState != BluetoothAdapterState.on) {
        showMessage('Please turn on Bluetooth and try again.');
        return;
      }

      showMessage('Connecting to $name...');
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 20),
      );

      // Discover the device's GATT services after connecting. Some devices
      // may connect successfully but expose no readable/writable services.
      var serviceCount = 0;
      try {
        final services = await device.discoverServices();
        serviceCount = services.length;
      } catch (serviceError) {
        debugPrint('BLE service discovery error: $serviceError');
      }

      if (!mounted) return;
      setState(() {
        connectedBleDevice = device;
        selectedBleAddress = address;
        nameController.text = name;
      });

      showMessage(
        serviceCount > 0
            ? 'Connected to $name! $serviceCount service(s) found. Tap Save Device.'
            : 'Connected to $name! No GATT services were reported. Tap Save Device.',
      );
    } catch (error) {
      debugPrint('FULL BLE CONNECTION ERROR ($address): $error');
      showMessage('BLE connection failed: $error');
    } finally {
      if (mounted) setState(() => isConnectingBle = false);
    }
  }


  void saveDevice() {
    final name = nameController.text.trim();
    final roomName = roomController.text.trim();
    if (name.isEmpty) {
      showMessage('Please enter a device name.');
      return;
    }
    if (roomName.isEmpty) {
      showMessage('Please enter a room name.');
      return;
    }

    if (selectedType == 'Bluetooth Classic' && !Platform.isAndroid) {
      showMessage('Bluetooth Classic is not available on iPhone.');
      return;
    }

    if (selectedType == 'Bluetooth Classic' && classicConnection == null) {
      showMessage('Please scan and connect to a Classic device before saving.');
      return;
    }

    if (selectedType == 'Bluetooth BLE' &&
        (connectedBleDevice == null || selectedBleAddress == null)) {
      showMessage('Please tap a BLE device and connect before saving.');
      return;
    }

    if (selectedType == 'Wi-Fi' &&
        (selectedWiFiAddress == null || selectedWiFiPort == null)) {
      showMessage('Pehle list mein se Wi-Fi device par tap karke connect karo.');
      return;
    }

    final macAddress = selectedType == 'Bluetooth Classic'
        ? (connectedClassicAddress ?? '')
        : selectedType == 'Bluetooth BLE'
            ? (selectedBleAddress ?? '')
            : '';

    Navigator.of(context).pop<Map<String, String>>({
      'id': uuid.v4(),
      'name': name,
      'type': selectedType,
      'device_name': name,
      'roomName': roomName,
      
      'MAC': macAddress,
      'relay': '2',
      if (selectedType == 'Wi-Fi') 'address': selectedWiFiAddress!,
      if (selectedType == 'Wi-Fi') 'port': selectedWiFiPort!.toString(),
      if (selectedType == 'Wi-Fi') 'connected': 'true',
      
      if (selectedType == 'Bluetooth Classic') 'connected': 'true',
      if (selectedType == 'Bluetooth BLE') 'connected': 'true',
    });
  }

  Widget buildBleResults() {
    return StreamBuilder<List<ScanResult>>(
      stream: FlutterBluePlus.scanResults,
      builder: (context, snapshot) {
        final results = snapshot.data ?? <ScanResult>[];
        if (results.isEmpty) {
          return const Center(
            child: Text(
              'Nearby BLE devices will appear here.\n'
              'Make sure the device is powered on and advertising.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFC7C9E8)),
            ),
          );
        }

        return ListView.builder(
          itemCount: results.length,
          itemBuilder: (context, index) {
            final result = results[index];
            final rawName = result.device.platformName.trim();
            final displayName = rawName.isEmpty ? 'Unknown BLE device' : rawName;
            return Card(
              color: const Color(0xFF17143D),
              child: ListTile(
                leading: const Icon(Icons.bluetooth, color: Color(0xFFC4B5FD)),
                title: Text(displayName),
                subtitle: Text(
                  '${result.device.remoteId.str} • Signal ${result.rssi} dBm',
                ),
                onTap: isConnectingBle
                    ? null
                    : () => connectBleDevice(result.device, displayName),
                trailing: connectedBleDevice?.remoteId.str ==
                        result.device.remoteId.str
                    ? const Icon(Icons.check_circle, color: Colors.greenAccent)
                    : isConnectingBle
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.link, color: Color(0xFFC4B5FD)),
              ),
            );
          },
        );
      },
    );
  }

  Widget buildClassicResults() {
    if (classicResults.isEmpty) {
      return const Center(
        child: Text(
          'Classic Bluetooth devices will appear here.\n'
          'Tap a device to connect. If needed, pair it first in Android Bluetooth settings.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFFC7C9E8)),
        ),
      );
    }

    return ListView.builder(
      itemCount: classicResults.length,
      itemBuilder: (context, index) {
        final device = classicResults[index];
        final displayName = device.displayName.trim();
        final fallbackName = (device.name ?? '').trim();
        final address = device.address.trim();
        final name = displayName.isNotEmpty
            ? displayName
            : fallbackName.isNotEmpty
                ? fallbackName
                : address.isNotEmpty
                    ? address
                    : 'Unknown Classic device';

        return Card(
          color: const Color(0xFF17143D),
          child: ListTile(
            leading: const Icon(
              Icons.bluetooth_connected,
              color: Color(0xFFC4B5FD),
            ),
            title: Text(name),
            subtitle: Text(
              '${device.address} • Signal ${device.rssi} dBm',
            ),
            onTap: isConnectingClassic
                ? null
                : () => connectClassicDevice(device, name),
            trailing: connectedClassicAddress == address
                ? const Icon(Icons.check_circle, color: Colors.greenAccent)
                : isConnectingClassic
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.link, color: Color(0xFFC4B5FD)),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF080E28),
      appBar: AppBar(
        title: const Text('Configure Devices'),
        backgroundColor: const Color(0xFF17143D),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.settings_input_component,
                size: 72,
                color: Color(0xFFC4B5FD),
              ),
              const SizedBox(height: 18),
              const Text(
                'Add a Device',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Enter a name and choose how the device connects.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFC7C9E8)),
              ),
              const SizedBox(height: 28),
              TextField(
                controller: nameController,
                style: const TextStyle(color: Colors.white),
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Device Name',
                  hintText: 'e.g. Living Room Light',
                  prefixIcon: const Icon(Icons.devices),
                  filled: true,
                  fillColor: const Color(0x5919183C),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: const BorderSide(color: Color(0xFF49477E)),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: roomController,
                style: const TextStyle(color: Colors.white),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Room Name',
                  hintText: 'e.g. Bedroom, Kitchen',
                  prefixIcon: const Icon(Icons.meeting_room_outlined),
                  filled: true,
                  fillColor: const Color(0x5919183C),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: const BorderSide(color: Color(0xFF49477E)),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: selectedType,
                dropdownColor: const Color(0xFF17143D),
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Connection Type',
                  prefixIcon: const Icon(Icons.cable),
                  filled: true,
                  fillColor: const Color(0x5919183C),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: const BorderSide(color: Color(0xFF49477E)),
                  ),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'Bluetooth BLE',
                    child: Text('Bluetooth Low Energy (BLE)'),
                  ),
                  if (Platform.isAndroid)
                    const DropdownMenuItem(
                      value: 'Bluetooth Classic',
                      child: Text('Bluetooth Classic'),
                    ),
                  const DropdownMenuItem(
                    value: 'Wi-Fi',
                    child: Text('Wi-Fi'),
                  ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => selectedType = value);
                },
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: isScanning ? null : scanForDevices,
                icon: isScanning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.radar),
                label: Text(isScanning ? 'Scanning...' : 'Scan for Devices'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFC4B5FD),
                  side: const BorderSide(color: Color(0xFF8067D8)),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: switch (selectedType) {
                  'Bluetooth BLE' => buildBleResults(),
                  'Bluetooth Classic' => buildClassicResults(),
                  'Wi-Fi' => buildWiFiResults(),
                  _ => const SizedBox.shrink(),
                },
              ),
              ElevatedButton.icon(
                onPressed: saveDevice,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save Device'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6D4AFF),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 17),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// LOGIN-PAGE ILLUSTRATION
class SmartHomeIllustration extends StatelessWidget {
  const SmartHomeIllustration({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 220,
      width: double.infinity,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 210,
            height: 170,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0x215146FF),
            ),
          ),
          const Positioned(
            top: 8,
            child: DeviceCircle(icon: Icons.lightbulb_outline),
          ),
          const Positioned(
            left: 24,
            top: 62,
            child: DeviceCircle(icon: Icons.videocam_outlined),
          ),
          const Positioned(
            right: 24,
            top: 62,
            child: DeviceCircle(icon: Icons.lock_outline),
          ),
          const Positioned(
            top: 82,
            child: Icon(
              Icons.wifi,
              size: 48,
              color: Color(0xFF39D9FF),
            ),
          ),
          Positioned(
            bottom: 18,
            child: Container(
              width: 170,
              height: 95,
              decoration: BoxDecoration(
                color: const Color(0xFF293C91),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: const Color(0xFF4F8FFF),
                  width: 1.5,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x40387BFF),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: EdgeInsets.only(bottom: 14),
                    child: Icon(
                      Icons.window,
                      size: 42,
                      color: Color(0xFFFFD88A),
                    ),
                  ),
                  Icon(
                    Icons.door_front_door_outlined,
                    size: 48,
                    color: Color(0xFFB6C8FF),
                  ),
                  Padding(
                    padding: EdgeInsets.only(bottom: 14),
                    child: Icon(
                      Icons.window,
                      size: 42,
                      color: Color(0xFFFFD88A),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: 98,
            child: CustomPaint(
              size: const Size(188, 66),
              painter: RoofPainter(),
            ),
          ),
        ],
      ),
    );
  }
}

class DeviceCircle extends StatelessWidget {
  final IconData icon;

  const DeviceCircle({
    super.key,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xCC273A91),
        border: Border.all(
          color: const Color(0xFF7189FF),
          width: 2,
        ),
      ),
      child: Icon(
        icon,
        color: Colors.white,
        size: 27,
      ),
    );
  }
}

class RoofPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final roofPath = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width / 2, 0)
      ..lineTo(size.width, size.height)
      ..close();

    final roofPaint = Paint()
      ..color = const Color(0xFF18245D)
      ..style = PaintingStyle.fill;

    final borderPaint = Paint()
      ..color = const Color(0xFF5597FF)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    canvas.drawPath(roofPath, roofPaint);
    canvas.drawPath(roofPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return false;
  }
}


