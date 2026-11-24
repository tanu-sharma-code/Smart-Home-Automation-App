import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'dart:typed_data';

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
// Android phone connected by USB: run `adb reverse tcp:8081 tcp:8081`.
// Over Wi-Fi: use your laptop's LAN IP address.
String get baseUrl {
  return 'http://192.168.1.25:8081';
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
      final relayCount = int.tryParse(device['relay'] ?? '2') ?? 2;

      final deviceEntry = <String, dynamic>{
        'device_id': deviceId,
        'mac_$deviceNumber': mac,
        'room_$deviceNumber': roomName,
        'device_${deviceNumber}_name': deviceName,
        'relay_count': relayCount,
        'connected': (device['connected'] ?? 'false').toLowerCase() == 'true',
      };

      for (var r = 1; r <= relayCount; r++) {
        final rName = (device['relay${r}Name'] ?? 'Relay $r').trim();
        final rOn = (device['relay${r}On'] ?? device['relay${r}State'] ?? 'false')
                .toLowerCase() ==
            'true';
        deviceEntry['d${deviceNumber}r$r'] = {
          'd${deviceNumber}r${r}_name': rName,
          'd${deviceNumber}r${r}_Id': r,
          'd${deviceNumber}r${r}_on': rOn,
        };
      }

      userDevices[deviceKey] = deviceEntry;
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
    final relayCount = int.tryParse((item['relay'] ?? 2).toString()) ?? 2;

    final result = <String, String>{
      'deviceId': (item['deviceId'] ?? item['id'] ?? '').toString(),
      'name': name,
      'device_name': name,
      'type': (item['type'] ?? 'Device').toString(),
      'MAC': mac,
      'address': (item['address'] ?? mac).toString(),
      'relay': relayCount.toString(),
      'connected': item['connected'] == true ||
              item['connected'].toString().toLowerCase() == 'true'
          ? 'true'
          : 'false',
      'roomName': (item['roomName'] ?? '').toString(),
    };

    final maxRelay = relayCount > 4 ? relayCount : 4;
    for (var r = 1; r <= maxRelay; r++) {
      result['relay${r}Name'] = (item['relay${r}Name'] ?? 'Relay $r').toString();
      result['relay${r}State'] =
          item['relay${r}State'] == true ? 'true' : 'false';
    }

    return result;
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
    await _saveDevices(exportToPublicStorage: widget.registered);
  }

 

Future<void> _saveDevices({bool exportToPublicStorage = false}) async {
  final prefs = await SharedPreferences.getInstance();

  final devicesJson = jsonEncode(devices);

  // Save devices in app's private storage.
  await prefs.setString(
    'smart_home_devices_${widget.homeId}',
    devicesJson,
  );

  // Save a separate JSON file for each phone number only when explicitly exporting
  // (e.g. registration) to prevent creating hundreds of duplicate files during 5s polls.
  if (exportToPublicStorage && Platform.isAndroid && widget.method == OtpMethod.phone) {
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

      // Clean up previous public file if it exists to avoid Android MediaStore creating (1), (2), etc.
      try {
        await MediaStore().deleteFile(
          fileName: 'hm_$safePhone.json',
          dirType: DirType.download,
          dirName: DirName.download,
          relativePath: 'SmartHome',
        );
      } catch (_) {}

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
          await _saveDevices(exportToPublicStorage: false);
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
        builder: (_) => ConfigurePage(
          token: widget.token,
          baseUrl: baseUrl,
        ),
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

  if (!canUseDeviceBackend) {
    await _saveDevices(exportToPublicStorage: false);
    return;
  }

  try {
    final deviceId = updatedDevice['deviceId'];

    if (deviceId == null || deviceId.isEmpty) return;

      final relayCount = int.tryParse(updatedDevice['relay'] ?? '2') ?? 2;
      final payload = <String, dynamic>{
        'name': updatedDevice['name'] ?? '',
        'roomName': updatedDevice['roomName'] ?? '',
        'relay': relayCount,
        'relay1Name': updatedDevice['relay1Name'] ?? 'Relay 1',
        'relay2Name': updatedDevice['relay2Name'] ?? 'Relay 2',
        'relay3Name': updatedDevice['relay3Name'] ?? 'Relay 3',
        'relay4Name': updatedDevice['relay4Name'] ?? 'Relay 4',
        'relay1State': updatedDevice['relay1State'] == 'true',
        'relay2State': updatedDevice['relay2State'] == 'true',
        'relay3State': updatedDevice['relay3State'] == 'true',
        'relay4State': updatedDevice['relay4State'] == 'true',
      };

      final response = await http.put(
        Uri.parse('$baseUrl/devices/$deviceId'),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      debugPrint(
        'Update device failed: ${response.statusCode} ${response.body}',
      );
    }
  } catch (error) {
    
    debugPrint('Update device error: $error');
  }

  await _saveDevices(exportToPublicStorage: false);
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

class _DeviceDetailsPageState extends State<DeviceDetailsPage> with WidgetsBindingObserver {
  Timer? deviceDetailsSyncTimer;
  bool isSyncingDeviceDetails = false;

  final Map<int, bool> relayStates = {};
  final Map<int, String> relayNames = {};
  final Map<int, DateTime> lastUserToggle = {};
  DateTime? _lastHardwareSyncTime;

  BluetoothDevice? bleDevice;
  BluetoothCharacteristic? bleWriteCharacteristic;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  final List<StreamSubscription> _bleSubscriptions = [];
  final StringBuffer _bleIncomingBuffer = StringBuffer();

  bool isConnecting = false;
  bool isConnected = false;
  String connectionStatus = 'Disconnected';
  String? lastSentPacketHex;
  String? lastSentInfo;

  List<BluetoothService> bleDiscoveredServices = [];

  Timer? _autoReconnectTimer;
  bool _userManuallyDisconnected = false;

  int get relayCount => int.tryParse(widget.device['relay'] ?? '4') ?? 4;
  String get deviceMac =>
      widget.device['MAC'] ?? widget.device['mac'] ?? widget.device['address'] ?? '';
  bool get isBleDevice {
    final type = (widget.device['type'] ?? '').toLowerCase();
    if (type.contains('ble') || type.contains('bluetooth')) return true;
    final mac = deviceMac.trim();
    if (mac.contains(':')) return true;
    if (RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
        .hasMatch(mac)) {
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final count = relayCount;
    final maxR = count > 4 ? count : 4;
    for (var i = 1; i <= maxR; i++) {
      relayNames[i] = widget.device['relay${i}Name'] ?? 'Relay $i';
      relayStates[i] = (widget.device['relay${i}State'] ??
              widget.device['relay${i}On'] ??
              'false') ==
          'true';
    }

    if (widget.fetchDeviceFromBackend != null) {
      _syncDeviceDetails();

      deviceDetailsSyncTimer = Timer.periodic(
        const Duration(seconds: 5),
        (timer) {
          _syncDeviceDetails();
        },
      );
    }

    if (isBleDevice) {
      _setupBle();

      // Continuous auto-connect loop while on this device screen:
      // If not connected and not currently connecting and user has not manually disconnected,
      // automatically attempt connection every 4 seconds.
      _autoReconnectTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
        if (!mounted) return;
        if (isBleDevice && !isConnected && !isConnecting && !_userManuallyDisconnected) {
          debugPrint('DeviceDetailsPage: Auto-connecting to BLE...');
          connectToBle(isAutoConnect: true);
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      // When phone is backgrounded or screen locks, disconnect BLE so another phone can communicate
      debugPrint('DeviceDetailsPage: App paused. Releasing BLE for other phones.');
      _disconnectBle(isBackgroundPause: true);
    } else if (state == AppLifecycleState.resumed) {
      debugPrint('DeviceDetailsPage: App resumed. Resuming auto-connect.');
      if (isBleDevice && !_userManuallyDisconnected && !isConnected && !isConnecting) {
        connectToBle(isAutoConnect: true);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoReconnectTimer?.cancel();
    deviceDetailsSyncTimer?.cancel();
    _connectionSubscription?.cancel();
    for (final sub in _bleSubscriptions) {
      sub.cancel();
    }
    _bleSubscriptions.clear();

    // Cleanly disconnect from BLE peripheral on exit so other phone can connect immediately
    if (bleDevice != null) {
      try {
        bleDevice!.disconnect();
      } catch (e) {
        debugPrint('DeviceDetailsPage dispose disconnect error: $e');
      }
    }

    super.dispose();
  }

  void showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // ========================================================
  // 7-BYTE RELAY PROTOCOL & CRC-16 MODBUS
  // Protocol: AB [Relay#] 0A [0000(OFF)/0001(ON)] [CRC-16 Modbus (2 Bytes)]
  // ========================================================
  static int crc16Modbus(List<int> buffer, int length) {
    int crcTemp = 0xFFFF;
    for (int pos = 0; pos < length; pos++) {
      crcTemp ^= (buffer[pos] & 0xFF);
      for (int i = 0; i < 8; i++) {
        if ((crcTemp & 1) != 0) {
          crcTemp = ((crcTemp >> 1) ^ 40961) & 0xFFFF;
        } else {
          crcTemp = (crcTemp >> 1) & 0xFFFF;
        }
      }
    }
    return crcTemp & 0xFFFF;
  }

  static Uint8List buildRelayPacket({
    required int relayNumber,
    required bool isOn,
  }) {
    // 7-byte packet:
    // Byte 0: 0xAB
    // Byte 1: Relay number count (0x01, 0x02, ...)
    // Byte 2: 0x0A
    // Byte 3: 0x00 (State MSB)
    // Byte 4: 0x01 (ON) or 0x00 (OFF)
    // Byte 5: Checksum Low Byte
    // Byte 6: Checksum High Byte
    final buffer = [
      0xAB,
      relayNumber & 0xFF,
      0x0A,
      0x00,
      isOn ? 0x01 : 0x00,
    ];

    final crc = crc16Modbus(buffer, 5);
    final crcLow = crc & 0xFF;
    final crcHigh = (crc >> 8) & 0xFF;

    return Uint8List.fromList([...buffer, crcLow, crcHigh]);
  }

  // ========================================================
  // BLE CONNECTION MANAGEMENT
  // ========================================================
  Future<void> _disconnectBle({bool isBackgroundPause = false}) async {
    for (final sub in _bleSubscriptions) {
      try {
        await sub.cancel();
      } catch (_) {}
    }
    _bleSubscriptions.clear();

    if (bleDevice != null) {
      try {
        await bleDevice!.disconnect().timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
      } catch (e) {
        debugPrint('BLE disconnect error: $e');
      }
    }

    if (!mounted) return;
    setState(() {
      isConnected = false;
      isConnecting = false;
      bleWriteCharacteristic = null;
      connectionStatus = isBackgroundPause ? 'Paused (Background)' : 'Disconnected';
    });
  }

  void _listenToConnectionState(BluetoothDevice device) {
    _connectionSubscription?.cancel();
    _connectionSubscription = device.connectionState.listen((state) {
      if (!mounted) return;
      setState(() {
        isConnected = state == BluetoothConnectionState.connected;
        if (isConnected) {
          connectionStatus = 'Connected & Ready';
          isConnecting = false;
        } else {
          connectionStatus = isConnecting ? 'Connecting...' : 'Disconnected';
          bleWriteCharacteristic = null;
        }
      });

      // If connection dropped unexpectedly while on this screen, attempt auto-reconnect
      if (state == BluetoothConnectionState.disconnected &&
          !_userManuallyDisconnected &&
          !isConnecting) {
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted && !isConnected && !isConnecting && !_userManuallyDisconnected) {
            connectToBle(isAutoConnect: true);
          }
        });
      }
    });
  }

  Future<void> _setupBle() async {
    final mac = deviceMac.trim();
    try {
      if (mac.isNotEmpty) {
        final isValidDirectId = !Platform.isIOS || !mac.contains(':');
        if (isValidDirectId) {
          bleDevice = BluetoothDevice.fromId(mac);
          _listenToConnectionState(bleDevice!);
        }
      }

      await connectToBle(isAutoConnect: true);
    } catch (e) {
      debugPrint('Error setting up BLE device: $e');
      if (mounted) {
        setState(() {
          connectionStatus = 'BLE Init error';
        });
      }
    }
  }

  Future<BluetoothDevice?> _scanAndFindDevice({Duration timeout = const Duration(seconds: 5)}) async {
    final mac = deviceMac.trim().toLowerCase();
    final targetName = (widget.device['name'] ?? widget.device['device_name'] ?? '').trim().toLowerCase();

    // 1. Check already connected devices in system first
    try {
      final connectedList = FlutterBluePlus.connectedDevices;
      for (final dev in connectedList) {
        final devId = dev.remoteId.str.trim().toLowerCase();
        final devName = dev.platformName.trim().toLowerCase();
        if ((mac.isNotEmpty && devId == mac) ||
            (targetName.isNotEmpty && devName == targetName)) {
          return dev;
        }
      }
    } catch (_) {}

    // 2. Scan and listen to scanResults stream until match is found
    BluetoothDevice? foundDevice;
    StreamSubscription? scanSub;
    final completer = Completer<BluetoothDevice?>();

    try {
      scanSub = FlutterBluePlus.scanResults.listen((results) {
        for (final r in results) {
          final devId = r.device.remoteId.str.trim().toLowerCase();
          final pName = r.device.platformName.trim().toLowerCase();
          final advName = r.advertisementData.advName.trim().toLowerCase();

          final matchesMac = mac.isNotEmpty && devId == mac;
          final matchesName = targetName.isNotEmpty &&
              (pName == targetName || advName == targetName);

          if (matchesMac || matchesName) {
            foundDevice = r.device;
            // Update in-memory ID if platform ID differs (e.g. iOS UUID)
            widget.device['MAC'] = r.device.remoteId.str;
            if (!completer.isCompleted) {
              completer.complete(r.device);
            }
            break;
          }
        }
      });

      if (!FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.startScan(timeout: timeout);
      }

      await Future.any([
        completer.future,
        Future.delayed(timeout),
      ]);
    } catch (e) {
      debugPrint('Scan error: $e');
    } finally {
      await scanSub?.cancel();
      try {
        if (FlutterBluePlus.isScanningNow) {
          await FlutterBluePlus.stopScan();
        }
      } catch (_) {}
    }

    return foundDevice;
  }

  Future<void> connectToBle({bool isAutoConnect = false}) async {
    if (isConnecting) return;
    if (isConnected && bleWriteCharacteristic != null) return;

    if (!isAutoConnect) {
      _userManuallyDisconnected = false;
    }

    // 1. Android 12+ Permission check
    if (Platform.isAndroid) {
      try {
        final connectPerm = await Permission.bluetoothConnect.request();
        final scanPerm = await Permission.bluetoothScan.request();
        if (!connectPerm.isGranted || !scanPerm.isGranted) {
          if (mounted) {
            setState(() {
              isConnecting = false;
              connectionStatus = 'Bluetooth permission required';
            });
            if (!isAutoConnect) {
              showMessage('Bluetooth permission required to connect to device.');
            }
          }
          return;
        }
      } catch (e) {
        debugPrint('Permission request error: $e');
      }
    }

    // 2. Bluetooth Adapter check
    try {
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) {
        if (mounted) {
          setState(() {
            isConnecting = false;
            connectionStatus = 'BLE not supported';
          });
        }
        return;
      }

      final adapterState = await FlutterBluePlus.adapterState.first;
      if (adapterState != BluetoothAdapterState.on) {
        if (Platform.isAndroid) {
          try {
            await FlutterBluePlus.turnOn();
          } catch (_) {}
        }
        if (mounted) {
          setState(() {
            isConnecting = false;
            connectionStatus = 'Bluetooth is OFF';
          });
          if (!isAutoConnect) {
            showMessage('Please turn on Bluetooth to connect.');
          }
        }
        return;
      }
    } catch (e) {
      debugPrint('Adapter check error: $e');
    }

    setState(() {
      isConnecting = true;
      connectionStatus = isAutoConnect ? 'Auto-connecting...' : 'Connecting...';
    });

    try {
      final mac = deviceMac.trim();
      BluetoothDevice? targetDevice = bleDevice;

      final canUseDirectId = mac.isNotEmpty && (!Platform.isIOS || !mac.contains(':'));
      if (targetDevice == null && canUseDirectId) {
        try {
          targetDevice = BluetoothDevice.fromId(mac);
          bleDevice = targetDevice;
          _listenToConnectionState(targetDevice);
        } catch (e) {
          debugPrint('Error creating device fromId: $e');
        }
      }

      // Check current connection state
      BluetoothConnectionState currentState = BluetoothConnectionState.disconnected;
      if (targetDevice != null) {
        try {
          currentState = await targetDevice.connectionState.first;
        } catch (_) {}
      }

      if (currentState != BluetoothConnectionState.connected) {
        bool connected = false;

        // Try direct connect first if direct ID is plausible
        if (targetDevice != null && canUseDirectId) {
          try {
            await targetDevice.connect(
              license: License.nonprofit,
              timeout: const Duration(seconds: 4),
              autoConnect: false,
            );
            connected = true;
          } catch (directConnError) {
            debugPrint('Direct connect failed ($directConnError), falling back to active scan...');
          }
        }

        // If direct connect failed, scan to locate and prime Android/iOS radio cache
        if (!connected) {
          targetDevice = await _scanAndFindDevice(timeout: const Duration(seconds: 5));
          if (targetDevice == null) {
            throw Exception('Device not found. Make sure it is powered on and in range.');
          }

          bleDevice = targetDevice;
          _listenToConnectionState(targetDevice);

          if (Platform.isAndroid) {
            try {
              await targetDevice.clearGattCache();
            } catch (_) {}
          }

          await targetDevice.connect(
            license: License.nonprofit,
            timeout: const Duration(seconds: 8),
            autoConnect: false,
          );
        }
      }

      // Discover GATT services to locate writeable and status-reporting characteristics
      final services = await targetDevice!.discoverServices();
      BluetoothCharacteristic? writeChar;

      // Cancel previous subscriptions if reconnecting
      for (final sub in _bleSubscriptions) {
        sub.cancel();
      }
      _bleSubscriptions.clear();

      debugPrint('=== BLE GATT Services Discovered (${services.length}) ===');
      for (final service in services) {
        final sUuid = service.uuid.str.toLowerCase();
        // Skip standard generic services 1800 (Generic Access) and 1801 (Generic Attribute)
        if (sUuid.startsWith('00001800') ||
            sUuid.startsWith('00001801') ||
            sUuid == '1800' ||
            sUuid == '1801') {
          continue;
        }

        debugPrint('SERVICE: ${service.uuid}');
        for (final c in service.characteristics) {
          final cUuid = c.uuid.str.toLowerCase();
          // Skip standard characteristic 2A05 (Service Changed) etc.
          if (cUuid.startsWith('00002a') || cUuid.startsWith('2a')) {
            continue;
          }

          final props = <String>[];
          if (c.properties.read) props.add('READ');
          if (c.properties.write) props.add('WRITE');
          if (c.properties.writeWithoutResponse) props.add('WRITE_NO_RSP');
          if (c.properties.notify) props.add('NOTIFY');
          if (c.properties.indicate) props.add('INDICATE');
          debugPrint('  CUSTOM CHAR: ${c.uuid}  [${props.join(', ')}]');

          final customCharUuid = widget.device['char_uuid']?.toLowerCase();

          // Match write characteristic
          if (writeChar == null &&
              (c.properties.write || c.properties.writeWithoutResponse)) {
            if (customCharUuid != null && customCharUuid.isNotEmpty) {
              if (cUuid == customCharUuid) {
                writeChar = c;
                debugPrint('  ^^^ Matched saved custom characteristic: ${c.uuid}');
              }
            } else {
              writeChar = c;
              debugPrint('  ^^^ Selected custom characteristic for writes: ${c.uuid}');
            }
          }

          // Subscribe to ALL custom notify / indicate characteristics
          if (c.properties.notify || c.properties.indicate) {
            try {
              await c.setNotifyValue(true);
              final sub = c.onValueReceived.listen((bytes) {
                if (bytes.isNotEmpty) {
                  _handleIncomingBleBytes(bytes);
                }
              });
              _bleSubscriptions.add(sub);
              debugPrint('  ^^^ Subscribed to notify on custom char: ${c.uuid}');
            } catch (e) {
              debugPrint('  Could not enable notify on ${c.uuid}: $e');
            }
          }

          // Also read any custom readable characteristic upon connection
          if (c.properties.read) {
            try {
              final val = await c.read();
              if (val.isNotEmpty) {
                debugPrint('  ^^^ Read initial value from ${c.uuid} (${val.length} bytes)');
                _handleIncomingBleBytes(val);
              }
            } catch (e) {
              debugPrint('  Read attempt on ${c.uuid} failed: $e');
            }
          }
        }
      }
      debugPrint('==========================================');

      if (!mounted) return;

      setState(() {
        bleDiscoveredServices = services;
        bleWriteCharacteristic = writeChar;
        isConnected = true;
        isConnecting = false;
        connectionStatus = writeChar != null
            ? 'Connected & Ready'
            : 'Connected (No write characteristic)';
      });

      if (!isAutoConnect) {
        if (writeChar != null) {
          showMessage('BLE connected. Ready to control relays.');
        } else {
          showMessage(
              'Connected to device, but no writable characteristic found.');
        }
      }
    } catch (e) {
      debugPrint('BLE connect error: $e');
      if (mounted) {
        setState(() {
          isConnected = false;
          isConnecting = false;
          connectionStatus = 'Connection failed';
        });
        if (!isAutoConnect) {
          showMessage(
            'Failed to connect to BLE device. If using two phones, make sure the other phone has disconnected or closed the app.',
          );
        }
      }
    }
  }

  void _handleIncomingBleBytes(List<int> bytes) {
    try {
      final chunk = utf8.decode(bytes, allowMalformed: true);
      debugPrint('BLE incoming chunk received (${bytes.length} bytes): $chunk');
      _bleIncomingBuffer.write(chunk);
      final text = _bleIncomingBuffer.toString();

      final startIdx = text.indexOf('{');
      final endIdx = text.lastIndexOf('}');
      if (startIdx != -1 && endIdx != -1 && endIdx > startIdx) {
        final jsonSub = text.substring(startIdx, endIdx + 1);
        try {
          final dynamic decoded = jsonDecode(jsonSub);
          if (decoded is Map<String, dynamic>) {
            _bleIncomingBuffer.clear();
            _applyDeviceHardwareJson(decoded);
          }
        } catch (_) {
          // Keep buffering until complete JSON is accumulated
        }
      }

      if (_bleIncomingBuffer.length > 2048) {
        _bleIncomingBuffer.clear();
      }
    } catch (e) {
      debugPrint('Error buffering/parsing incoming BLE bytes: $e');
    }
  }

  void _applyDeviceHardwareJson(Map<String, dynamic> data) {
    debugPrint('HARDWARE JSON RECEIVED FROM DEVICE: $data');

    final newRelayStr = data['relay']?.toString();
    final newRelayCount = int.tryParse(newRelayStr ?? '') ?? relayCount;
    final statusList = data['status'];

    if (!mounted) return;

    _lastHardwareSyncTime = DateTime.now();

    setState(() {
      if (newRelayStr != null) {
        widget.device['relay'] = newRelayCount.toString();
      }
      if (data['device_name'] != null &&
          data['device_name'].toString().isNotEmpty) {
        widget.device['name'] = data['device_name'].toString();
        widget.device['device_name'] = data['device_name'].toString();
      }
      if (data['MAC'] != null && data['MAC'].toString().isNotEmpty) {
        widget.device['MAC'] = data['MAC'].toString();
      }

      // Sequentially map status list [0, 0, 0, 0] to Relay 1, Relay 2, etc.
      if (statusList is List) {
        for (var i = 0; i < statusList.length; i++) {
          final rNum = i + 1;
          final isOn = statusList[i] == 1 ||
              statusList[i] == '1' ||
              statusList[i] == true;
          relayStates[rNum] = isOn;
          widget.device['relay${rNum}State'] = isOn.toString();
          widget.device['relay${rNum}On'] = isOn.toString();
        }
      }
    });

    // Notify parent to save to local cache & sync confirmed hardware ground truth to backend server
    widget.onDeviceUpdated(Map<String, String>.from(widget.device));
    showMessage('Device sync: $newRelayCount relays updated from hardware status.');
  }

  // ========================================================
  // RELAY TOGGLE & PACKET TRANSMISSION
  // ========================================================
  Future<void> _handleRelayToggle(int relayNumber, bool value) async {
    setState(() {
      relayStates[relayNumber] = value;
      lastUserToggle[relayNumber] = DateTime.now();
      widget.device['relay${relayNumber}On'] = value.toString();
      widget.device['relay${relayNumber}State'] = value.toString();
    });

    // 1. Maintain existing local persistence & backend update flow
    widget.onDeviceUpdated(Map<String, String>.from(widget.device));

    // 2. Build 7-byte packet with CRC-16 Modbus
    final packet = buildRelayPacket(relayNumber: relayNumber, isOn: value);
    final packetHex = packet
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');

    setState(() {
      lastSentPacketHex = packetHex;
      lastSentInfo = 'Relay #$relayNumber (${value ? "ON" : "OFF"})';
    });

    debugPrint('Transmitting Relay Packet: $packetHex');

    // 3. Send via BLE if this is a BLE device
    if (isBleDevice) {
      if (bleDevice == null && deviceMac.isNotEmpty) {
        bleDevice = BluetoothDevice.fromId(deviceMac.trim());
      }

      if (!isConnected || bleWriteCharacteristic == null) {
        showMessage('Connecting to BLE device before transmitting...');
        await connectToBle();
      }

      final char = bleWriteCharacteristic;
      if (char != null) {
        try {
          debugPrint('Writing to characteristic: ${char.uuid} (withoutResponse: ${!char.properties.write})');
          await char.write(
            packet,
            withoutResponse: !char.properties.write,
          );
          showMessage('Sent to Relay $relayNumber: $packetHex');
        } catch (e) {
          debugPrint('BLE packet send error: $e');
          showMessage('BLE send failed: $e');
        }
      } else {
        showMessage('BLE device not connected. Packet: $packetHex');
      }
    } else {
      showMessage('Packet generated ($packetHex) for Relay $relayNumber');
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

        final serverRelayCount =
            int.tryParse(latestDevice['relay'] ?? '') ?? relayCount;
        widget.device['relay'] = serverRelayCount.toString();

        final now = DateTime.now();
        final maxR = serverRelayCount > 4 ? serverRelayCount : 4;
        final hardwareRecent = _lastHardwareSyncTime != null &&
            now.difference(_lastHardwareSyncTime!).inSeconds < 10;

        for (var i = 1; i <= maxR; i++) {
          relayNames[i] =
              latestDevice['relay${i}Name'] ?? relayNames[i] ?? 'Relay $i';
          final lastToggled = lastUserToggle[i];
          final isRecent =
              lastToggled != null && now.difference(lastToggled).inSeconds < 4;
          if (!hardwareRecent &&
              !isRecent &&
              latestDevice.containsKey('relay${i}State')) {
            relayStates[i] = latestDevice['relay${i}State'] == 'true';
          }
        }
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
    String newName = relayNames[relayNumber] ?? 'Relay $relayNumber';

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
      relayNames[relayNumber] = result.trim();
      widget.device['relay${relayNumber}Name'] = result.trim();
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
  Widget bleStatusCard() {
    if (!isBleDevice) return const SizedBox.shrink();

    final statusColor = isConnected
        ? Colors.greenAccent
        : isConnecting
            ? Colors.orangeAccent
            : Colors.redAccent;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF17143D),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color:
              isConnected ? const Color(0xFF34D399) : const Color(0xFF452078),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: statusColor,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'BLE Connection Status',
                  style: TextStyle(color: Color(0xFFC7C9E8), fontSize: 12),
                ),
                Text(
                  connectionStatus,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          if (isConnecting)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            IconButton(
              tooltip: isConnected ? 'Reconnect' : 'Connect',
              onPressed: () => connectToBle(isAutoConnect: false),
              icon: Icon(
                isConnected ? Icons.refresh : Icons.bluetooth_connected,
                size: 22,
                color: const Color(0xFFC4B5FD),
              ),
            ),
        ],
      ),
    );
  }

  Widget bleUuidInspectorCard() {
    if (!isBleDevice || bleDiscoveredServices.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0D1B2A),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF1E40AF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.manage_search_rounded,
                  color: Color(0xFF60A5FA), size: 18),
              const SizedBox(width: 8),
              const Text(
                'BLE GATT UUID Inspector',
                style: TextStyle(
                  color: Color(0xFF93C5FD),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                '${bleDiscoveredServices.length} service${bleDiscoveredServices.length != 1 ? 's' : ''}',
                style: const TextStyle(
                  color: Color(0xFF6B7280),
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...bleDiscoveredServices.map((service) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(bottom: 4),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E3A5F),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.hub_outlined,
                          size: 14, color: Color(0xFF60A5FA)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: SelectableText(
                          'SVC: ${service.uuid.toString().toUpperCase()}',
                          style: const TextStyle(
                            color: Color(0xFF93C5FD),
                            fontSize: 11,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ...service.characteristics.map((c) {
                  final props = <String>[];
                  if (c.properties.read) props.add('R');
                  if (c.properties.write) props.add('W');
                  if (c.properties.writeWithoutResponse) props.add('WNR');
                  if (c.properties.notify) props.add('N');
                  if (c.properties.indicate) props.add('I');

                  final isWritable = c.properties.write ||
                      c.properties.writeWithoutResponse;
                  final isSelected =
                      bleWriteCharacteristic?.uuid == c.uuid;

                  return InkWell(
                    onTap: isWritable
                        ? () {
                            setState(() {
                              bleWriteCharacteristic = c;
                              widget.device['char_uuid'] =
                                  c.uuid.str.toLowerCase();
                            });
                            widget.onDeviceUpdated(
                                Map<String, String>.from(widget.device));
                            showMessage(
                                'Selected ${c.uuid.str.toUpperCase()} for commands');
                          }
                        : null,
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      margin: const EdgeInsets.only(left: 14, bottom: 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF14532D)
                            : const Color(0xFF111827),
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF16A34A)
                              : isWritable
                                  ? const Color(0xFF374151)
                                  : Colors.transparent,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'CHAR: ${c.uuid.str.toUpperCase()}',
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.greenAccent
                                    : isWritable
                                        ? Colors.white
                                        : const Color(0xFF6B7280),
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFF1F2937),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              props.join('/'),
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.white
                                    : const Color(0xFF9CA3AF),
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (isSelected) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.check_circle,
                                size: 14, color: Colors.greenAccent),
                          ] else if (isWritable) ...[
                            const SizedBox(width: 6),
                            const Text(
                              'TAP TO USE',
                              style: TextStyle(
                                color: Color(0xFF818CF8),
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 6),
              ],
            );
          }),
          const Text(
            'W = Write  WNR = Write No Response  R = Read  N = Notify  I = Indicate\n'
            '🟢 Green = currently active write characteristic\n'
            '👉 Tap any writable (W / WNR) characteristic to switch to it!',
            style:
                TextStyle(color: Color(0xFF93C5FD), fontSize: 11, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget packetInspectorCard() {
    if (lastSentPacketHex == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF10193E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF6366F1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.send_rounded,
                  color: Color(0xFF818CF8), size: 18),
              const SizedBox(width: 8),
              const Text(
                'Last Transmitted 7-Byte Packet',
                style: TextStyle(
                  color: Color(0xFFC7C9E8),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              if (lastSentInfo != null)
                Text(
                  lastSentInfo!,
                  style: const TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF080E28),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              lastSentPacketHex!,
              style: const TextStyle(
                color: Color(0xFF67E8F9),
                fontSize: 16,
                letterSpacing: 2,
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Format: [AB] [Relay#] [0A] [0000/0001] [CRC-16 Modbus (Low, High)]',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          ),
        ],
      ),
    );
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
            // BLE Connection Status Card
            bleStatusCard(),

            // UUID Inspector — shows all GATT services & characteristics
            bleUuidInspectorCard(),

            // Inspector showing last sent 7-byte packet
            packetInspectorCard(),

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
            for (int i = 1; i <= relayCount; i++) ...[
              relayCard(
                title: relayNames[i] ?? 'Relay $i',
                isOn: relayStates[i] ?? false,
                onChanged: (value) => _handleRelayToggle(i, value),
                onRename: () => renameRelay(relayNumber: i),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0x3317143D),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF332F64)),
              ),
              child: const Text(
                '⚡ Protocol: Toggling sends a 7-byte packet over BLE:\n'
                '• Byte 0: 0xAB (Header)\n'
                '• Byte 1: Relay # (0x01, 0x02, ...)\n'
                '• Byte 2: 0x0A (Opcode)\n'
                '• Bytes 3-4: 0x00 0x00 (OFF) or 0x00 0x01 (ON)\n'
                '• Bytes 5-6: CRC-16 Modbus (Low, High)',
                style: TextStyle(
                  color: Color(0xFFC7C9E8),
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// CONFIGURE PAGE
class ConfigurePage extends StatefulWidget {
  final String? token;
  final String? baseUrl;

  const ConfigurePage({
    super.key,
    this.token,
    this.baseUrl,
  });

  @override
  State<ConfigurePage> createState() => _ConfigurePageState();
}

class _ConfigurePageState extends State<ConfigurePage> {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController roomController = TextEditingController();
  final FlutterClassicBluetooth classicBluetooth = FlutterClassicBluetooth();

  String selectedType = 'Bluetooth BLE';
  int detectedRelayCount = 4;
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
    if (connectedBleDevice != null) {
      try {
        connectedBleDevice!.disconnect();
      } catch (e) {
        debugPrint('ConfigurePage dispose disconnect error: $e');
      }
    }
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
      const ports = <int>[80, 443, 8081, 8000, 5000, 1883, 8883, 554, 22, 23, 445, 1400, 3000];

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

    // Verify if MAC is already claimed by another user before connecting
    if (widget.token != null && widget.baseUrl != null) {
      try {
        final checkUri = Uri.parse(
          '${widget.baseUrl}/devices/check-mac?mac=${Uri.encodeComponent(address)}',
        );
        final checkRes = await http.get(
          checkUri,
          headers: {
            'Authorization': 'Bearer ${widget.token}',
            'Content-Type': 'application/json',
          },
        ).timeout(const Duration(seconds: 5));

        if (checkRes.statusCode == 200) {
          final data = jsonDecode(checkRes.body);
          if (data is Map && data['isTakenByOther'] == true) {
            showMessage(
              'This device is already registered by another phone number. You cannot connect or add it.',
            );
            return;
          }
        }
      } catch (e) {
        debugPrint('MAC check error: $e');
      }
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
        for (final s in services) {
          for (final c in s.characteristics) {
            if (c.properties.read && !c.uuid.str.startsWith('00002a')) {
              try {
                final val = await c.read();
                if (val.isNotEmpty) {
                  final str = utf8.decode(val, allowMalformed: true);
                  final dynamic parsed = jsonDecode(str);
                  if (parsed is Map && parsed['relay'] != null) {
                    detectedRelayCount =
                        int.tryParse(parsed['relay'].toString()) ??
                            detectedRelayCount;
                  }
                }
              } catch (_) {}
            }
          }
        }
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
            ? 'Connected to $name! $serviceCount service(s) found ($detectedRelayCount relays). Tap Save Device.'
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

    // Disconnect BLE so DeviceDetailsPage or other phones can cleanly establish connection
    if (connectedBleDevice != null) {
      try {
        connectedBleDevice!.disconnect();
      } catch (e) {
        debugPrint('saveDevice disconnect error: $e');
      }
    }

    Navigator.of(context).pop<Map<String, String>>({
      'id': uuid.v4(),
      'name': name,
      'type': selectedType,
      'device_name': name,
      'roomName': roomName,
      'MAC': macAddress,
      'relay': detectedRelayCount.toString(),
      'relay1Name': 'Relay 1',
      'relay2Name': 'Relay 2',
      'relay3Name': 'Relay 3',
      'relay4Name': 'Relay 4',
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


