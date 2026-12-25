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
// Override at build/run time with `--dart-define=API_BASE_URL=https://your-domain.com`.
// Local FastAPI dev server (`hcm_ble_server`): port 8010 (or `adb reverse tcp:8010 tcp:8010`).
const String _envBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://ble.216.48.181.54.nip.io',
);

String get baseUrl {
  return _envBaseUrl;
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
        final rawRName = (device['relay${r}Name'] ?? '').trim();
        final rName = (rawRName.isEmpty || rawRName == 'Relay $r') ? 'Device $r' : rawRName;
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

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  if (Platform.isAndroid) {
    await MediaStore.ensureInitialized();
    MediaStore.appFolder = 'SmartHome';
  }

  final prefs = await SharedPreferences.getInstance();
  final savedToken = prefs.getString('auth_token');
  final savedHomeId = prefs.getString('auth_home_id');
  final savedIdentity = prefs.getString('auth_identity');
  final savedName = prefs.getString('auth_name') ?? '';
  final savedMethod = prefs.getString('auth_method') ?? 'email';
  final savedRole = prefs.getString('auth_role');
  final savedRegistered = prefs.getBool('auth_registered') ?? true;

  Widget initialScreen = const LoginScreen();

  if (savedToken != null &&
      savedToken.isNotEmpty &&
      savedHomeId != null &&
      savedHomeId.isNotEmpty &&
      savedIdentity != null &&
      savedIdentity.isNotEmpty &&
      savedRole != null &&
      savedRole.isNotEmpty) {
    initialScreen = HomeScreen(
      homeId: savedHomeId,
      identity: savedIdentity,
      name: savedName,
      method: savedMethod == 'phone' ? OtpMethod.phone : OtpMethod.email,
      registered: savedRegistered,
      token: savedToken,
      role: savedRole,
    );
  }

  runApp(SmartHomeApp(initialScreen: initialScreen));
}

class SmartHomeApp extends StatelessWidget {
  final Widget initialScreen;
  const SmartHomeApp({super.key, this.initialScreen = const LoginScreen()});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Smart Home',
      themeMode: ThemeMode.system,
      theme: ThemeData(
        brightness: Brightness.light,
        useMaterial3: true,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: const Color(0xFFF4F5F9),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Color(0xFF0F172A),
          elevation: 0,
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6D4AFF),
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        fontFamily: 'Roboto',
        scaffoldBackgroundColor: const Color(0xFF080E28),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF17143D),
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6D4AFF),
          brightness: Brightness.dark,
        ),
      ),
      home: initialScreen,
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
  final nameController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  bool obscurePassword = true;
  bool obscureConfirmPassword = true;
  final emailController = TextEditingController();
  final phoneController = TextEditingController();
  final otpController = TextEditingController();
  

  OtpMethod selectedMethod = OtpMethod.phone;

  bool isRegistering = false;
  bool otpRequested = false;
  bool isLoading = false;
  String? pendingTransactionId;

  bool get isEmail => selectedMethod == OtpMethod.email;

  @override
  void dispose() {
    nameController .dispose();
     passwordController.dispose();
    confirmPasswordController.dispose();
    emailController.dispose();
    phoneController.dispose();
    otpController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    if (!mounted) return;
    TopToast.showMessage(context, message);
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

  String _extractApiError(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final msg = decoded['message'] ?? decoded['detail'];
        if (msg is String && msg.trim().isNotEmpty) {
          return msg.trim();
        }
        if (msg is List && msg.isNotEmpty) {
          final first = msg.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
          return first.toString();
        }
      }
    } catch (_) {
      // Non-JSON error body; fall through to fallback.
    }
    return fallback;
  }

  Future<void> sendOtp() async {
    if (isLoading) return;
    if (isRegistering) {
  final name = nameController.text.trim();

  if (name.isEmpty) {
    showMessage('Please enter your full name.');
    return;
  }

  if (name.length < 2) {
    showMessage('Name must be at least 2 characters.');
    return;
  }
  final password = passwordController.text;
final confirmPassword = confirmPasswordController.text;

if (password.length < 8) {
  showMessage('Password must be at least 8 characters.');
  return;
}

if (!RegExp(r'[A-Z]').hasMatch(password)) {
  showMessage('Password must contain an uppercase letter.');
  return;
}

if (!RegExp(r'[a-z]').hasMatch(password)) {
  showMessage('Password must contain a lowercase letter.');
  return;
}

if (!RegExp(r'[0-9]').hasMatch(password)) {
  showMessage('Password must contain a number.');
  return;
}

if (!RegExp(r'[^A-Za-z0-9]').hasMatch(password)) {
  showMessage('Password must contain a special character.');
  return;
}

if (password != confirmPassword) {
  showMessage('Passwords do not match.');
  return;
}
}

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
      final e164Phone = '+91$phone';
      final Uri uri = isEmail
          ? Uri.parse('$baseUrl/$endpointForSend')
          : Uri.parse('$baseUrl/api/v1/otp/send');
      final Map<String, dynamic> body = isEmail
          ? {'email': email}
          : {
    'phoneNumber': e164Phone,
    'action': isRegistering ? 'register' : 'login',
    if (isRegistering) 'name': nameController.text.trim(),
  };

      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (data['success'] == true) {
          final txId = data['transactionId']?.toString();
          if (!isEmail && (txId == null || txId.isEmpty)) {
            showMessage('Server did not return an OTP transaction ID.');
            return;
          }

          setState(() {
            pendingTransactionId = isEmail ? null : txId;
            otpRequested = true;
            otpController.clear();
          });

          showMessage(
            isEmail
                ? 'OTP sent to your email. Check Inbox or Spam.'
                : 'OTP sent via SMS to $e164Phone.',
          );
          return;
        }
      }

      if (isEmail && response.statusCode == 404) {
        showMessage(
          'Email OTP is not enabled on this server. Please use Phone OTP.',
        );
        return;
      }

      showMessage(_extractApiError(response, 'Failed to request OTP.'));
    } catch (error) {
      showMessage(
        'Cannot connect to backend. Check server and internet connection.',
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

    if (!isEmail &&
        (pendingTransactionId == null || pendingTransactionId!.isEmpty)) {
      showMessage('Please request a new OTP.');
      return;
    }

    setState(() => isLoading = true);

    try {
      final email = emailController.text.trim().toLowerCase();
      final phone = phoneController.text.trim();
      final e164Phone = '+91$phone';

      final Uri uri = isEmail
          ? Uri.parse('$baseUrl/$endpointForVerify')
          : Uri.parse('$baseUrl/api/v1/otp/verify');

    final Map<String, dynamic> requestBody = isEmail
    ? {
        'email': email,
        'otp': otp,
        if (isRegistering) 'name': nameController.text.trim(),
        if (isRegistering) 'password': passwordController.text,
      }
    : {
        'phoneNumber': e164Phone,
        'otpCode': otp,
        'transactionId': pendingTransactionId,
        'action': isRegistering ? 'register' : 'login',
        if (isRegistering) 'name': nameController.text.trim(),
        if (isRegistering) 'password': passwordController.text,
      };

      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (data['success'] == true) {
          final homeId = data['homeId']?.toString();
          final token = (data['access_token'] ?? data['token'])?.toString();
          final role = data['role']?.toString() ??
              (isEmail ? 'MASTER' : 'PHONE_OWNER');

          if (homeId == null || homeId.isEmpty) {
            showMessage('Home ID missing from server response.');
            return;
          }

          if (token == null || token.isEmpty || role.isEmpty) {
            showMessage('Login token or role missing from server response.');
            return;
          }

          final registered = isRegistering;
          final identity = isEmail
              ? (data['email']?.toString() ?? email)
              : (data['phoneNumber']?.toString() ??
                  data['phone']?.toString() ??
                  e164Phone);

          final method = selectedMethod;

          // Persist session so user stays logged in
          final prefs = await SharedPreferences.getInstance();
          final responseName = data['name']?.toString().trim() ?? '';

final name = responseName.isNotEmpty
    ? responseName
    : (isRegistering ? nameController.text.trim() : '');
          await prefs.setString('auth_token', token);
          await prefs.setString('auth_home_id', homeId);
          await prefs.setString('auth_identity', identity);
          await prefs.setString('auth_name', name);
          await prefs.setString('auth_method', method.name);
          await prefs.setString('auth_role', role);
          await prefs.setBool('auth_registered', registered);

          setState(() {
            otpRequested = false;
            pendingTransactionId = null;
            otpController.clear();
          });

          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => HomeScreen(
                homeId: homeId,
                identity: identity,
                name: name,
                method: method,
                registered: registered,
                token: token,
                role: role,
              ),
            ),
          );
          return;
        }
      }

      showMessage(_extractApiError(response, 'OTP verification failed.'));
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
      pendingTransactionId = null;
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
      pendingTransactionId = null;
      otpController.clear();
    });
  }

  InputDecoration inputDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: Color(0xFF9698BD)),
      prefixIcon: Icon(icon, color: const Color(0xFFD0D2F4)),
      suffixIcon: suffixIcon,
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
                    if (isRegistering)
  TextField(
    controller: nameController,
    enabled: !otpRequested && !isLoading,
    textCapitalization: TextCapitalization.words,
    keyboardType: TextInputType.name,
    style: const TextStyle(color: Colors.white),
    decoration: inputDecoration(
      hint: 'Full Name',
      icon: Icons.person_outline,
    ),
  ),
if (isRegistering)
  const SizedBox(height: 18),
  if (isRegistering)
  TextField(
    controller: passwordController,
    enabled: !otpRequested && !isLoading,
    obscureText: obscurePassword,
    style: const TextStyle(color: Colors.white),
    decoration: inputDecoration(
      hint: 'Create Password',
      icon: Icons.lock_outline,
      suffixIcon: IconButton(
        icon: Icon(
          obscurePassword ? Icons.visibility_off : Icons.visibility,
          color: const Color(0xFFD0D2F4),
        ),
        onPressed: () {
          setState(() => obscurePassword = !obscurePassword);
        },
      ),
    ),
  ),
if (isRegistering)
  const SizedBox(height: 18),
if (isRegistering)
  TextField(
    controller: confirmPasswordController,
    enabled: !otpRequested && !isLoading,
    obscureText: obscureConfirmPassword,
    style: const TextStyle(color: Colors.white),
    decoration: inputDecoration(
      hint: 'Confirm Password',
      icon: Icons.lock_outline,
      suffixIcon: IconButton(
        icon: Icon(
          obscureConfirmPassword ? Icons.visibility_off : Icons.visibility,
          color: const Color(0xFFD0D2F4),
        ),
        onPressed: () {
          setState(() => obscureConfirmPassword = !obscureConfirmPassword);
        },
      ),
    ),
  ),
if (isRegistering)
  const SizedBox(height: 18),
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
                            : 'Enter the 6-digit OTP sent to your phone via SMS.',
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
                                  pendingTransactionId = null;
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
TextButton.icon(
  onPressed: isLoading
      ? null
      : () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const FamilyAccessPage(),
            ),
          );
        },
  icon: const Icon(
    Icons.family_restroom,
    color: Color(0xFFAA85FF),
  ),
  label: const Text(
    'Family Member Login',
    style: TextStyle(
      color: Color(0xFFAA85FF),
      fontWeight: FontWeight.bold,
    ),
  ),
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

class FamilyAccessPage extends StatefulWidget {
  const FamilyAccessPage({super.key});

  @override
  State<FamilyAccessPage> createState() =>
      _FamilyAccessPageState();
}

class _FamilyAccessPageState extends State<FamilyAccessPage> {
  final phoneController = TextEditingController();
  final passwordController = TextEditingController();

  bool isLoading = false;
  bool obscurePassword = true;

  @override
  void dispose() {
    phoneController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  void showMessage(String message) {
    if (!mounted) return;
    TopToast.showMessage(context, message);
  }

  Future<void> familyPasswordLogin() async {
    final phone = phoneController.text.trim();
    final password = passwordController.text;

    if (!RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
      showMessage('Enter a valid 10-digit phone number.');
      return;
    }

    if (password.isEmpty) {
      showMessage('Enter your password.');
      return;
    }

    setState(() => isLoading = true);

    try {
      final e164Phone = '+91$phone';
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/v1/family/login'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'phoneNumber': e164Phone,
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (!mounted) return;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        showMessage('Invalid server response.');
        return;
      }

      final data = Map<String, dynamic>.from(decoded);

      if (response.statusCode == 200 && data['success'] == true) {
        await openFamilyHome(data);
        return;
      }

      showMessage(
        data['detail']?.toString() ??
            data['message']?.toString() ??
            'Login failed.',
      );
    } catch (e) {
      showMessage('Cannot connect to server.');
      debugPrint('Family login error: $e');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> openFamilyHome(Map<String, dynamic> data) async {
    final token = (data['access_token'] ?? data['token'])?.toString() ?? '';
    final homeId = data['homeId']?.toString() ?? '';
    final phone = data['phoneNumber']?.toString() ??
        data['phone']?.toString() ??
        '+91${phoneController.text.trim()}';
    final name = data['name']?.toString() ?? '';

    if (token.isEmpty || homeId.isEmpty) {
      showMessage('Login response is incomplete.');
      return;
    }

    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('auth_token', token);
    await prefs.setString('auth_home_id', homeId);
    await prefs.setString('auth_identity', phone);
    await prefs.setString('auth_name', name);
    await prefs.setString('auth_method', 'phone');
    await prefs.setString('auth_role', 'FAMILY');
    await prefs.setBool('auth_registered', true);

    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => HomeScreen(
          homeId: homeId,
          identity: phone,
          name: name,
          method: OtpMethod.phone,
          registered: true,
          token: token,
          role: 'FAMILY',
        ),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF10102D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF10102D),
        foregroundColor: Colors.white,
        title: const Text('Family Member Login'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 25),
              const Icon(
                Icons.family_restroom,
                size: 65,
                color: Color(0xFFAA85FF),
              ),
              const SizedBox(height: 20),
              const Text(
                'Family Member Login',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Sign in using the phone number and password added by your home owner.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFFC7C9E8),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 25),
              TextField(
                controller: phoneController,
                enabled: !isLoading,
                keyboardType: TextInputType.phone,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  prefixText: '+91 ',
                  labelStyle: TextStyle(color: Colors.white70),
                  enabledBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: Color.fromRGBO(255, 255, 255, 0.384)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: passwordController,
                enabled: !isLoading,
                obscureText: obscurePassword,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Password',
                  labelStyle: const TextStyle(color: Colors.white70),
                  enabledBorder: const OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.white38),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderSide: BorderSide(color: Colors.white),
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscurePassword ? Icons.visibility_off : Icons.visibility,
                      color: Colors.white70,
                    ),
                    onPressed: () {
                      setState(() => obscurePassword = !obscurePassword);
                    },
                  ),
                ),
              ),
              const SizedBox(height: 25),
              ElevatedButton(
                onPressed: isLoading ? null : familyPasswordLogin,
                child: isLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Login'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// PRESSABLE ANIMATION WIDGET
class AnimatedPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scaleFactor;

  const AnimatedPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scaleFactor = 0.96,
  });

  @override
  State<AnimatedPressable> createState() => _AnimatedPressableState();
}

class _AnimatedPressableState extends State<AnimatedPressable>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _scaleAnimation = Tween<double>(
      begin: 1.0,
      end: widget.scaleFactor,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    ));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails details) {
    if (widget.onTap != null || widget.onLongPress != null) {
      _controller.forward();
    }
  }

  void _onTapUp(TapUpDetails details) {
    if (widget.onTap != null || widget.onLongPress != null) {
      _controller.reverse();
    }
  }

  void _onTapCancel() {
    if (widget.onTap != null || widget.onLongPress != null) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: _onTapDown,
      onTapUp: _onTapUp,
      onTapCancel: _onTapCancel,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) => Transform.scale(
          scale: _scaleAnimation.value,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

// HOME PAGE
class HomeScreen extends StatefulWidget {
  final String homeId;
  final String identity;
  final String name;
  final OtpMethod method;
  final bool registered;
  final String token;
  final String role;

  const HomeScreen({
    super.key,
    required this.homeId,
    required this.identity,
    required this.name,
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

  late String _homeId;
  late String _token;
  late String _role;
  late String _name;
  bool _canManageDevices = false;
  bool _isSwitchingHome = false;
  List<Map<String, dynamic>> _availableHomes = [];

  bool get canManageDevicesInHome {
    final role = _role.toUpperCase();
    return role == 'PHONE_OWNER' || role == 'MASTER' || _canManageDevices;
  }

  @override
  void initState() {
    super.initState();
    _homeId = widget.homeId;
    _token = widget.token;
    _role = widget.role;
    _name = widget.name;
    _canManageDevices = _role.toUpperCase() == 'PHONE_OWNER' ||
        _role.toUpperCase() == 'MASTER';

    _loadDevices();

    if (canUseDeviceBackend) {
      _fetchAvailableHomes();
      deviceSyncTimer = Timer.periodic(
        const Duration(seconds: 5),
        (timer) {
          _fetchDevicesFromBackend(showErrors: false);
        },
      );
    }
  }
  bool isLoadingDevices = false;
  final Map<String, DateTime> _lastLocalDeviceUpdate = {};

  String _localDeviceKey(Map<String, String> device) {
    final id = (device['deviceId'] ?? device['id'] ?? '').trim();
    if (id.isNotEmpty) return 'id:$id';
    final mac = (device['MAC'] ?? device['mac'] ?? device['address'] ?? '').trim().toLowerCase();
    return 'mac:$mac';
  }

  // Current backend device APIs are enabled only for Email MASTER accounts.
 // Email MASTER and Phone OWNER both can use device backend.
bool get canUseDeviceBackend {
  final role = _role.toUpperCase();

  return (widget.method == OtpMethod.phone &&
          (role == 'PHONE_OWNER' || role == 'FAMILY')) ||
      (widget.method == OtpMethod.email &&
          role == 'MASTER');
}

  Future<void> _fetchAvailableHomes() async {
    if (_token.isEmpty || widget.method != OtpMethod.phone) return;
    try {
      final response = await http
          .get(
            Uri.parse('$baseUrl/api/v1/auth/homes'),
            headers: {
              'Authorization': 'Bearer $_token',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted) return;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['homes'] is List) {
          final parsed = (data['homes'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          final liveCanManage = data['canManageDevices'] == true;
          final liveRole = data['currentRole']?.toString() ?? _role;
          setState(() {
            _availableHomes = parsed;
            _canManageDevices = liveCanManage;
            _role = liveRole;
          });
        }
      } else if (response.statusCode == 401) {
        // Family member was removed from this home
        _showMessage('Your access to this home was removed.');
        await _logout();
      }
    } catch (e) {
      debugPrint('Fetch homes error: $e');
    }
  }

  Future<void> _switchHome(String targetHomeId) async {
    if (_isSwitchingHome || targetHomeId == _homeId) return;
    setState(() => _isSwitchingHome = true);
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/v1/auth/switch-home'),
            headers: {
              'Authorization': 'Bearer $_token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'homeId': targetHomeId}),
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final newToken = (data['access_token'] ?? data['token'])?.toString() ?? '';
        final newHomeId = data['homeId']?.toString() ?? targetHomeId;
        final newRole = data['role']?.toString() ?? 'FAMILY';
        final newName = data['name']?.toString() ?? _name;
        final newCanManage = data['canManageDevices'] == true;

        if (newToken.isEmpty) {
          _showMessage('Failed to switch home.');
          return;
        }

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('auth_token', newToken);
        await prefs.setString('auth_home_id', newHomeId);
        await prefs.setString('auth_role', newRole);
        await prefs.setString('auth_name', newName);
        await prefs.setBool('auth_can_manage_devices', newCanManage);

        setState(() {
          _token = newToken;
          _homeId = newHomeId;
          _role = newRole;
          _name = newName;
          _canManageDevices = newCanManage;
          devices.clear();
        });

        await _fetchAvailableHomes();
        await _fetchDevicesFromBackend();
        _showMessage('Switched to ${data['label'] ?? newHomeId}');
      } else {
        _showMessage('Could not switch to the selected home.');
      }
    } catch (e) {
      debugPrint('Switch home error: $e');
      _showMessage('Unable to connect to server.');
    } finally {
      if (mounted) setState(() => _isSwitchingHome = false);
    }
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

    for (var r = 1; r <= relayCount; r++) {
      final itemRName = (item['relay${r}Name'] ?? '').toString();
      result['relay${r}Name'] = (itemRName.isEmpty || itemRName == 'Relay $r') ? 'Device $r' : itemRName;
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

          // Preserve locally known roomName and custom relay names/states
          for (final sDev in serverDevices) {
            final sId = sDev['deviceId'] ?? '';
            final sMac = (sDev['MAC'] ?? '').trim().toLowerCase();
            final localMatch = devices.firstWhere(
              (d) {
                final dId = d['deviceId'] ?? '';
                final dMac = (d['MAC'] ?? '').trim().toLowerCase();
                return (sId.isNotEmpty && dId == sId) ||
                    (sMac.isNotEmpty && dMac == sMac);
              },
              orElse: () => {},
            );
            if (localMatch.isNotEmpty) {
              if ((sDev['roomName'] == null || sDev['roomName']!.isEmpty) &&
                  (localMatch['roomName'] != null &&
                      localMatch['roomName']!.isNotEmpty)) {
                sDev['roomName'] = localMatch['roomName']!;
              }

              final lastUpdated = _lastLocalDeviceUpdate[_localDeviceKey(localMatch)];
              final isLocallyRecent = lastUpdated != null &&
                  DateTime.now().difference(lastUpdated).inSeconds < 20;
              final isLocallyConnected = localMatch['connected'] == 'true';

              // If device is actively connected or was just updated by hardware/local user,
              // preserve local relay count so 5s server polls don't revert UI before PUT completes.
              if ((isLocallyConnected || isLocallyRecent) &&
                  (localMatch['relay'] ?? '').isNotEmpty) {
                sDev['relay'] = localMatch['relay']!;
                if (isLocallyConnected) {
                  sDev['connected'] = 'true';
                }
              }

              final rCount = int.tryParse(sDev['relay'] ?? localMatch['relay'] ?? '2') ?? 2;
              for (var r = rCount + 1; r <= 32; r++) {
                sDev.remove('relay${r}Name');
                sDev.remove('relay${r}State');
                sDev.remove('relay${r}On');
              }

              for (var r = 1; r <= rCount; r++) {
                final localRName = localMatch['relay${r}Name'];
                final serverRName = sDev['relay${r}Name'];
                // If locally we have a custom name and server only returned default 'Device $r' or 'Relay $r', preserve local
                if (localRName != null &&
                    localRName.trim().isNotEmpty &&
                    localRName != 'Relay $r' &&
                    localRName != 'Device $r' &&
                    (serverRName == null ||
                        serverRName.trim().isEmpty ||
                        serverRName == 'Relay $r' ||
                        serverRName == 'Device $r')) {
                  sDev['relay${r}Name'] = localRName.trim();
                }

                // If device was actively connected locally or recently updated, preserve active relay states
                if (isLocallyConnected || isLocallyRecent) {
                  if (localMatch.containsKey('relay${r}State')) {
                    sDev['relay${r}State'] = localMatch['relay${r}State']!;
                  }
                  if (localMatch.containsKey('relay${r}On')) {
                    sDev['relay${r}On'] = localMatch['relay${r}On']!;
                  }
                }
              }
            }
          }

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
            ? ((decoded['message'] ?? decoded['detail'])?.toString() ??
                'Could not load devices.')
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
    TopToast.showMessage(context, message);
  }

  Future<void> openConfigurePage() async {
    if (!canManageDevicesInHome) {
      _showMessage('Only the home admin or an approved member can add devices.');
      return;
    }
    final device = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => ConfigurePage(
          token: _token,
          baseUrl: baseUrl,
          existingDevices: devices,
        ),
      ),
    );

    if (!mounted || device == null) return;

    if (canUseDeviceBackend) {
      try {
        final rCount = int.tryParse(device['relay'] ?? '2') ?? 2;
        final rawMac = (device['MAC'] ?? device['address'] ?? '').trim();
        final safeMac = rawMac.length >= 6
            ? rawMac
            : 'DEV-${(device['id'] ?? uuid.v4()).replaceAll(RegExp(r'[^A-Za-z0-9]'), '').padRight(6, '0')}';
        final postBody = <String, dynamic>{
          'name': device['name'] ?? device['device_name'] ?? '',
          'type': device['type'] ?? 'Device',
          'mac': safeMac,
          'address': (device['address'] ?? safeMac).trim(),
          'relay': rCount,
          'connected': device['connected'] == 'true',
          'roomName': device['roomName'] ?? '',
        };
        for (var r = 1; r <= rCount; r++) {
          final rName = device['relay${r}Name'];
          postBody['relay${r}Name'] = (rName == null || rName.isEmpty || rName == 'Relay $r') ? 'Device $r' : rName;
          postBody['relay${r}State'] = device['relay${r}State'] == 'true';
        }

        final response = await http.post(
          Uri.parse('$baseUrl/devices'),
          headers: {
            'Authorization': 'Bearer $_token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(postBody),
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
              ? ((data['message'] ?? data['detail'])?.toString() ??
                  'Device save nahi hua.')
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
    final localMac = (device['MAC'] ?? device['address'] ?? '').trim().toLowerCase();
    if (localMac.isNotEmpty &&
        devices.any((d) =>
            (d['MAC'] ?? d['address'] ?? '').trim().toLowerCase() == localMac)) {
      _showMessage('This device is already added to a room.');
      return;
    }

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
              ? ((data['message'] ?? data['detail'])?.toString() ??
                  'Device delete nahi hua.')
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

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        return AlertDialog(
          backgroundColor: isDark ? const Color(0xFF17143D) : Colors.white,
          title: Text(
            'Log Out',
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF0F172A),
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            'Are you sure you want to log out of your account?',
            style: TextStyle(
              color: isDark ? const Color(0xFFC7C9E8) : const Color(0xFF64748B),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Log Out'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    deviceSyncTimer?.cancel();

    try {
      await http.post(
        Uri.parse('$baseUrl/api/v1/auth/logout'),
        headers: {
          'Authorization': 'Bearer ${widget.token}',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));
    } catch (error) {
      debugPrint('Logout API error (continuing local sign-out): $error');
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('auth_home_id');
    await prefs.remove('auth_identity');
    await prefs.remove('auth_method');
    await prefs.remove('auth_role');
    await prefs.remove('auth_registered');

    if (!mounted) return;

    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

 void _openProfilePage() {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ProfilePage(
        name: _name,
        identity: widget.identity,
        homeId: _homeId,
        method: widget.method,
        role: _role,
        token: _token,
        canManageDevices: canManageDevicesInHome,
        availableHomes: _availableHomes,
        onSwitchHome: _switchHome,
        onLogout: _logout,
      ),
    ),
  );
}

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF080E28) : const Color(0xFFF4F5F9),
      appBar: AppBar(
        title: const Text('Smart Home'),
        backgroundColor: isDark ? const Color(0xFF17143D) : Colors.white,
        foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          if (canUseDeviceBackend)
            IconButton(
              tooltip: 'Refresh devices',
              onPressed: isLoadingDevices
                  ? null
                  : () => _fetchDevicesFromBackend(),
              icon: Icon(
                Icons.refresh,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
          Padding(
  padding: const EdgeInsets.only(right: 8),
  child: Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        widget.name.isNotEmpty ? widget.name : 'User',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: isDark ? Colors.white : const Color(0xFF0F172A),
        ),
      ),
      Text(
        widget.identity,
        style: TextStyle(
          fontSize: 11,
          color: isDark ? Colors.white70 : Colors.black54,
        ),
      ),
    ],
  ),
),
IconButton(
  tooltip: 'Profile & Account',
 onPressed: _openProfilePage,
  icon: Icon(
    Icons.account_circle_outlined,
    size: 26,
    color: isDark ? Colors.white : const Color(0xFF0F172A),
  ),
),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Welcome Home!',
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                  fontSize: 27,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Home ID: $_homeId',
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFC7C9E8)
                            : const Color(0xFF64748B),
                        fontSize: 14,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6D4AFF).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _role.toUpperCase() == 'FAMILY'
                          ? (canManageDevicesInHome ? 'FAMILY â€¢ APPROVED' : 'FAMILY')
                          : 'ADMIN',
                      style: const TextStyle(
                        color: Color(0xFF8B80F9),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (_availableHomes.length > 1) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF17143D) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: const Color(0xFF6D4AFF).withValues(alpha: 0.35),
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _availableHomes.any((h) => h['homeId'] == _homeId)
                          ? _homeId
                          : _availableHomes.first['homeId']?.toString(),
                      items: _availableHomes.map((home) {
                        final hId = home['homeId']?.toString() ?? '';
                        final hLabel = home['label']?.toString() ?? hId;
                        final hRole = (home['role']?.toString() ?? 'FAMILY').toUpperCase() ==
                                'PHONE_OWNER'
                            ? 'Admin'
                            : 'Family';
                        return DropdownMenuItem<String>(
                          value: hId,
                          child: Text('$hLabel ($hRole)'),
                        );
                      }).toList(),
                      onChanged: _isSwitchingHome
                          ? null
                          : (value) {
                              if (value != null) _switchHome(value);
                            },
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'My Devices',
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (canManageDevicesInHome)
                    IconButton(
                      tooltip: 'Configure device',
                      onPressed: openConfigurePage,
                      icon: Icon(
                        Icons.add_circle_outline,
                        color: isDark
                            ? const Color(0xFFC4B5FD)
                            : const Color(0xFF6D4AFF),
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
                              color: isDark
                                  ? const Color(0xFF17143D)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: isDark
                                    ? const Color(0xFF452078)
                                    : const Color(0xFFE2E8F0),
                              ),
                              boxShadow: isDark
                                  ? null
                                  : const [
                                      BoxShadow(
                                        color: Color(0x0A000000),
                                        blurRadius: 10,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.devices_other,
                                  size: 76,
                                  color: isDark
                                      ? const Color(0xFFC4B5FD)
                                      : const Color(0xFF6D4AFF),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  'No devices added',
                                  style: TextStyle(
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Your smart devices will appear here '
                                  'after you configure and save them.',
                                  style: TextStyle(
                                    color: isDark
                                        ? const Color(0xFFC7C9E8)
                                        : const Color(0xFF64748B),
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
                              const SizedBox(height: 14),
                          itemBuilder: (context, index) {
                            final device = devices[index];
                            final roomName = (device['roomName'] ?? '')
                                    .trim()
                                    .isNotEmpty
                                ? device['roomName']!.trim()
                                : ((device['name'] ?? '').trim().isNotEmpty
                                    ? device['name']!.trim()
                                    : 'ROOM ${index + 1}');
                            final relayCount =
                                int.tryParse(device['relay'] ?? '2') ?? 2;

                            return AnimatedPressable(
                              onTap: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => DeviceDetailsPage(
                                      device:
                                          Map<String, String>.from(device),
                                      token: _token,
                                      canManageDevices: canManageDevicesInHome,
                                      fetchDeviceFromBackend:
                                          _fetchSingleDeviceFromBackend,
                                      onDeviceUpdated:
                                          (updatedDevice) async {
                                        final targetId = updatedDevice['deviceId'] ?? updatedDevice['id'] ?? '';
                                        final targetMac = (updatedDevice['MAC'] ?? updatedDevice['mac'] ?? '').trim().toLowerCase();
                                        final deviceIndex =
                                            devices.indexWhere(
                                          (item) {
                                            final dId = item['deviceId'] ?? item['id'] ?? '';
                                            final dMac = (item['MAC'] ?? item['mac'] ?? '').trim().toLowerCase();
                                            if (targetId.isNotEmpty && dId == targetId) return true;
                                            if (targetMac.isNotEmpty && dMac == targetMac) return true;
                                            return false;
                                          },
                                        );

                                        final int relayCount = int.tryParse(
                                                updatedDevice['relay'] ?? '2') ??
                                            2;
                                        final cleanedDevice =
                                            Map<String, String>.from(updatedDevice);
                                        cleanedDevice['relay'] =
                                            relayCount.toString();
                                        for (var r = relayCount + 1; r <= 32; r++) {
                                          cleanedDevice.remove('relay${r}Name');
                                          cleanedDevice.remove('relay${r}State');
                                          cleanedDevice.remove('relay${r}On');
                                        }

                                        _lastLocalDeviceUpdate[
                                            _localDeviceKey(cleanedDevice)] = DateTime.now();

                                        if (deviceIndex != -1) {
                                          setState(() {
                                            devices[deviceIndex] = cleanedDevice;
                                          });
                                        }

                                        if (!canUseDeviceBackend) {
                                          await _saveDevices(
                                              exportToPublicStorage: false);
                                          return;
                                        }

                                        try {
                                          final deviceId =
                                              cleanedDevice['deviceId'] ?? cleanedDevice['id'];

                                          if (deviceId == null ||
                                              deviceId.isEmpty) return;

                                          final payload = <String, dynamic>{
                                            'name': cleanedDevice['name'] ?? '',
                                            'roomName': cleanedDevice['roomName'] ?? '',
                                            'relay': relayCount,
                                          };

                                          for (var r = 1; r <= relayCount; r++) {
                                            final rName = cleanedDevice['relay${r}Name'];
                                            payload['relay${r}Name'] = (rName == null || rName.isEmpty || rName == 'Relay $r')
                                                ? 'Device $r'
                                                : rName;
                                            payload['relay${r}State'] =
                                                cleanedDevice['relay${r}State'] == 'true' ||
                                                cleanedDevice['relay${r}On'] == 'true';
                                          }

                                          debugPrint('[HomeScreen] onDeviceUpdated PUT to /devices/$deviceId with payload: $payload');

                                          final response = await http
                                              .put(
                                                Uri.parse(
                                                    '$baseUrl/devices/${Uri.encodeComponent(deviceId)}'),
                                                headers: {
                                                  'Authorization':
                                                      'Bearer ${widget.token}',
                                                  'Content-Type':
                                                      'application/json',
                                                },
                                                body: jsonEncode(payload),
                                              )
                                              .timeout(
                                                  const Duration(seconds: 20));

                                          debugPrint('[HomeScreen] onDeviceUpdated response: ${response.statusCode} ${response.body}');

                                          if (response.statusCode != 200) {
                                            debugPrint(
                                              'Update device failed: ${response.statusCode} ${response.body}',
                                            );
                                          }
                                        } catch (error) {
                                          debugPrint(
                                              'Update device error: $error');
                                        }

                                        await _saveDevices(
                                            exportToPublicStorage: false);
                                      },
                                      onDeleteDevice: () async {
                                        await _deleteDevice(index);
                                      },
                                    ),
                                  ),
                                );
                              },
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                  vertical: 24,
                                ),
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: isDark
                                        ? const [
                                            Color(0xFF211B50),
                                            Color(0xFF141138),
                                          ]
                                        : const [
                                            Colors.white,
                                            Color(0xFFF8FAFC),
                                          ],
                                  ),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF4D3885)
                                        : const Color(0xFFE2E8F0),
                                    width: 1.5,
                                  ),
                                  boxShadow: [
                                    if (isDark)
                                      const BoxShadow(
                                        color: Color(0x226D4AFF),
                                        blurRadius: 14,
                                        offset: Offset(0, 5),
                                      )
                                    else
                                      const BoxShadow(
                                        color: Color(0x0C000000),
                                        blurRadius: 12,
                                        offset: Offset(0, 4),
                                      ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            roomName,
                                            style: TextStyle(
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0F172A),
                                              fontSize: 22,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                          const SizedBox(height: 14),
                                          Text(
                                            'Connections: $relayCount',
                                            style: TextStyle(
                                              color: isDark
                                                  ? const Color(0xFFC7C9E8)
                                                  : const Color(0xFF64748B),
                                              fontSize: 15,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.arrow_forward_ios_rounded,
                                      color: isDark
                                          ? const Color(0xFF8B80F9)
                                          : const Color(0xFF6D4AFF),
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              if (canManageDevicesInHome) ...[
                const SizedBox(height: 16),
                AnimatedPressable(
                  onTap: openConfigurePage,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 17),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6D4AFF),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x336D4AFF),
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.settings, color: Colors.white),
                        SizedBox(width: 8),
                        Text(
                          'Configure Device',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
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

// profile page//
class ProfilePage extends StatelessWidget {
  final String name;
  final String identity;
  final String homeId;
  final String token;
  final OtpMethod method;
  final String role;
  final bool canManageDevices;
  final List<Map<String, dynamic>> availableHomes;
  final Future<void> Function(String homeId)? onSwitchHome;
  final VoidCallback onLogout;

  const ProfilePage({
    super.key,
    required this.name,
    required this.identity,
    required this.homeId,
    required this.token,
    required this.method,
    required this.role,
    this.canManageDevices = false,
    this.availableHomes = const [],
    this.onSwitchHome,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayName = name.isNotEmpty ? name : 'User';
    final initialLetter =
        displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    final textColor =
        isDark ? Colors.white : const Color(0xFF0F172A);
    final secondaryColor =
        isDark ? const Color(0xFFC7C9E8) : const Color(0xFF64748B);

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF080E28) : const Color(0xFFF4F5F9),
      appBar: AppBar(
        title: const Text('My Profile'),
        backgroundColor:
            isDark ? const Color(0xFF17143D) : Colors.white,
        foregroundColor: textColor,
        elevation: 0,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 30),
              CircleAvatar(
                radius: 48,
                backgroundColor: const Color(0xFF6D4AFF),
                child: Text(
                  initialLetter,
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                displayName,
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                identity,
                style: TextStyle(
                  fontSize: 15,
                  color: secondaryColor,
                ),
              ),
              const SizedBox(height: 12),
              Chip(
                label: Text(role.toUpperCase()),
                backgroundColor:
                    const Color(0xFF6D4AFF).withOpacity(0.15),
                labelStyle: const TextStyle(
                  color: Color(0xFF8B80F9),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 32),
              Card(
                color: isDark
                    ? const Color(0xFF221F4B)
                    : Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      _profileDetail(
                        'Home ID',
                        homeId,
                        textColor,
                        secondaryColor,
                      ),
                      const Divider(height: 28),
                      _profileDetail(
                        'Login Method',
                        method == OtpMethod.email ? 'Email' : 'Phone',
                        textColor,
                        secondaryColor,
                      ),
                      const Divider(height: 28),
                      _profileDetail(
                        'Device Pairing',
                        canManageDevices ? 'Allowed' : 'View & Control Only',
                        textColor,
                        secondaryColor,
                      ),
                    ],
                  ),
                ),
              ),
              if (availableHomes.length > 1 && onSwitchHome != null) ...[
                const SizedBox(height: 16),
                Card(
                  color: isDark ? const Color(0xFF221F4B) : Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Switch Home',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...availableHomes.map((h) {
                          final hId = h['homeId']?.toString() ?? '';
                          final hLabel = h['label']?.toString() ?? hId;
                          final hRole = (h['role']?.toString() ?? 'FAMILY').toUpperCase() ==
                                  'PHONE_OWNER'
                              ? 'Admin'
                              : 'Family';
                          final selected = hId == homeId;
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              selected ? Icons.home : Icons.home_outlined,
                              color: selected ? const Color(0xFF6D4AFF) : secondaryColor,
                            ),
                            title: Text(hLabel, style: TextStyle(color: textColor)),
                            subtitle: Text('$hId â€¢ $hRole', style: TextStyle(color: secondaryColor)),
                            trailing: selected ? const Icon(Icons.check, color: Color(0xFF6D4AFF)) : null,
                            onTap: selected
                                ? null
                                : () async {
                                    Navigator.pop(context);
                                    await onSwitchHome!(hId);
                                  },
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
          const SizedBox(height: 16),
          if (role == 'PHONE_OWNER') ...[
  SizedBox(
    width: double.infinity,
    child: ElevatedButton.icon(
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => AddMemberPage(token: token),
          ),
        );
      },
      icon: const Icon(Icons.person_add),
      label: const Text('Manage Family Members'),
    ),
  ),
  const SizedBox(height: 16),
],
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    onLogout();
                  },
                  icon: const Icon(Icons.logout),
                  label: const Text('Log Out'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(
                      color: Colors.redAccent,
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileDetail(
    String title,
    String value,
    Color textColor,
    Color secondaryColor,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: TextStyle(color: secondaryColor)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
// ==========================================
// ADD FAMILY MEMBER PAGE
// ==========================================

class AddMemberPage extends StatefulWidget {
  final String token;

  const AddMemberPage({
    super.key,
    required this.token,
  });

  @override
  State<AddMemberPage> createState() => _AddMemberPageState();
}

class _AddMemberPageState extends State<AddMemberPage> {
  final nameController = TextEditingController();
  final phoneController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  final otpController = TextEditingController();

  bool isLoading = false;
  bool isLoadingMembers = false;
  bool otpSent = false;
  bool obscurePassword = true;
  bool obscureConfirmPassword = true;
  String? pendingTransactionId;
  String? adminPhoneDisplay;
  List<Map<String, dynamic>> members = [];

  @override
  void initState() {
    super.initState();
    fetchMembers();
  }

  String _errorMessage(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final msg = decoded['detail'] ?? decoded['message'];
        if (msg is String && msg.trim().isNotEmpty) return msg.trim();
      }
    } catch (_) {}
    return fallback;
  }

  void _showMsg(String message) {
    if (!mounted) return;
    TopToast.showMessage(context, message);
  }

  Future<void> fetchMembers() async {
    setState(() => isLoadingMembers = true);
    try {
      final response = await http
          .get(
            Uri.parse('$baseUrl/api/v1/family/members'),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['members'] is List) {
          setState(() {
            members = (data['members'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          });
        }
      }
    } catch (e) {
      debugPrint('Fetch family members error: $e');
    } finally {
      if (mounted) setState(() => isLoadingMembers = false);
    }
  }

  bool _validateMemberInputs() {
    final name = nameController.text.trim();
    final phone = phoneController.text.trim();
    final password = passwordController.text;
    final confirm = confirmPasswordController.text;

    if (name.length < 2) {
      _showMsg('Enter a valid name (at least 2 characters).');
      return false;
    }
    if (!RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
      _showMsg('Enter a valid 10-digit member phone number.');
      return false;
    }
    if (password.length < 8 ||
        !RegExp(r'[A-Z]').hasMatch(password) ||
        !RegExp(r'[a-z]').hasMatch(password) ||
        !RegExp(r'[0-9]').hasMatch(password) ||
        !RegExp(r'[^A-Za-z0-9]').hasMatch(password)) {
      _showMsg(
        'Password needs 8+ chars, uppercase, lowercase, number, and special char.',
      );
      return false;
    }
    if (password != confirm) {
      _showMsg('Passwords do not match.');
      return false;
    }
    return true;
  }

  Future<void> requestAdminOtp() async {
    if (isLoading) return;
    if (!_validateMemberInputs()) return;

    setState(() => isLoading = true);
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/v1/family/members/request-otp'),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 25));

      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final txId = data['transactionId']?.toString();
        if (data['success'] == true && txId != null && txId.isNotEmpty) {
          setState(() {
            otpSent = true;
            pendingTransactionId = txId;
            adminPhoneDisplay = data['adminPhoneNumber']?.toString();
            otpController.clear();
          });
          _showMsg(
            'Verification OTP sent to your admin phone'
            '${adminPhoneDisplay != null ? ' ($adminPhoneDisplay)' : ''}.',
          );
          return;
        }
      }

      _showMsg(_errorMessage(response, 'Failed to send admin OTP.'));
    } catch (error) {
      _showMsg('Unable to connect to server.');
      debugPrint('Request admin OTP error: $error');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> verifyAndAddMember() async {
    if (isLoading) return;
    if (!_validateMemberInputs()) return;

    final otp = otpController.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(otp)) {
      _showMsg('Enter the valid 6-digit OTP sent to your phone.');
      return;
    }
    if (pendingTransactionId == null || pendingTransactionId!.isEmpty) {
      _showMsg('Please request an admin OTP first.');
      return;
    }

    setState(() => isLoading = true);
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/v1/family/members'),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'name': nameController.text.trim(),
              'phoneNumber': '+91${phoneController.text.trim()}',
              'password': passwordController.text,
              'otpCode': otp,
              'transactionId': pendingTransactionId,
            }),
          )
          .timeout(const Duration(seconds: 25));

      if (!mounted) return;

      if ((response.statusCode == 200 || response.statusCode == 201)) {
        final data = jsonDecode(response.body);
        if (data is Map && data['success'] == true) {
          _showMsg(data['message']?.toString() ?? 'Family member added.');
          nameController.clear();
          phoneController.clear();
          passwordController.clear();
          confirmPasswordController.clear();
          otpController.clear();
          setState(() {
            otpSent = false;
            pendingTransactionId = null;
          });
          await fetchMembers();
          return;
        }
      }

      _showMsg(_errorMessage(response, 'Failed to add family member.'));
    } catch (error) {
      _showMsg('Unable to connect to server.');
      debugPrint('Add member error: $error');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> removeMember(String phoneNumber) async {
    try {
      final encoded = Uri.encodeComponent(phoneNumber);
      final response = await http
          .delete(
            Uri.parse('$baseUrl/api/v1/family/members/$encoded'),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode == 200) {
        _showMsg('Family member removed.');
        await fetchMembers();
      } else {
        _showMsg(_errorMessage(response, 'Failed to remove member.'));
      }
    } catch (e) {
      _showMsg('Unable to connect to server.');
    }
  }

  Future<void> _showResetPasswordDialog(String memberName, String phoneNumber) async {
    final newPassCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    var hideNew = true;
    var hideConfirm = true;
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: Text('Reset Password â€¢ $memberName'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: newPassCtrl,
                    obscureText: hideNew,
                    decoration: InputDecoration(
                      labelText: 'New Password',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(hideNew ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setDialogState(() => hideNew = !hideNew),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: hideConfirm,
                    decoration: InputDecoration(
                      labelText: 'Confirm Password',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(hideConfirm ? Icons.visibility_off : Icons.visibility),
                        onPressed: () => setDialogState(() => hideConfirm = !hideConfirm),
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final pw = newPassCtrl.text;
                          final cf = confirmCtrl.text;
                          if (pw.length < 8 ||
                              !RegExp(r'[A-Z]').hasMatch(pw) ||
                              !RegExp(r'[a-z]').hasMatch(pw) ||
                              !RegExp(r'[0-9]').hasMatch(pw) ||
                              !RegExp(r'[^A-Za-z0-9]').hasMatch(pw)) {
                            _showMsg(
                              'Password needs 8+ chars, uppercase, lowercase, number, and special char.',
                            );
                            return;
                          }
                          if (pw != cf) {
                            _showMsg('Passwords do not match.');
                            return;
                          }
                          setDialogState(() => saving = true);
                          try {
                            final encoded = Uri.encodeComponent(phoneNumber);
                            final response = await http
                                .patch(
                                  Uri.parse('$baseUrl/api/v1/family/members/$encoded/reset-password'),
                                  headers: {
                                    'Authorization': 'Bearer ${widget.token}',
                                    'Content-Type': 'application/json',
                                  },
                                  body: jsonEncode({'newPassword': pw}),
                                )
                                .timeout(const Duration(seconds: 20));
                            if (!mounted) return;
                            if (response.statusCode == 200) {
                              Navigator.pop(dialogCtx);
                              _showMsg('Password reset for $memberName.');
                            } else {
                              _showMsg(_errorMessage(response, 'Failed to reset password.'));
                            }
                          } catch (_) {
                            _showMsg('Unable to connect to server.');
                          } finally {
                            if (dialogCtx.mounted) {
                              setDialogState(() => saving = false);
                            }
                          }
                        },
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );

    newPassCtrl.dispose();
    confirmCtrl.dispose();
  }

  @override
  void dispose() {
    nameController.dispose();
    phoneController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    otpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Family Members'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Add Family Member',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Verification OTP will be sent to your (admin) phone number. '
                      'The family member can then log in with their phone and password.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameController,
                      enabled: !isLoading && !otpSent,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Member Name',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.person),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneController,
                      enabled: !isLoading && !otpSent,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(10),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Member Phone Number',
                        prefixText: '+91 ',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.phone),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: passwordController,
                      enabled: !isLoading && !otpSent,
                      obscureText: obscurePassword,
                      decoration: InputDecoration(
                        labelText: 'Member Password',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.lock),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscurePassword ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () {
                            setState(() => obscurePassword = !obscurePassword);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmPasswordController,
                      enabled: !isLoading && !otpSent,
                      obscureText: obscureConfirmPassword,
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscureConfirmPassword ? Icons.visibility_off : Icons.visibility,
                          ),
                          onPressed: () {
                            setState(() => obscureConfirmPassword = !obscureConfirmPassword);
                          },
                        ),
                      ),
                    ),
                    if (otpSent) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: otpController,
                        enabled: !isLoading,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(6),
                        ],
                        decoration: InputDecoration(
                          labelText: 'Admin OTP',
                          helperText: adminPhoneDisplay != null
                              ? 'Sent to $adminPhoneDisplay'
                              : 'Sent to your admin phone',
                          border: const OutlineInputBorder(),
                          prefixIcon: const Icon(Icons.sms),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: isLoading
                          ? null
                          : (otpSent ? verifyAndAddMember : requestAdminOtp),
                      child: isLoading
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              otpSent
                                  ? 'Verify Admin OTP & Add Member'
                                  : 'Send OTP to My Phone',
                            ),
                    ),
                    if (otpSent)
                      TextButton(
                        onPressed: isLoading
                            ? null
                            : () => setState(() {
                                  otpSent = false;
                                  pendingTransactionId = null;
                                  otpController.clear();
                                }),
                        child: const Text('Edit Details'),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Current Family Members',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            if (isLoadingMembers)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (members.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No family members added yet.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else
              ...members.map((member) {
                final mName = member['name']?.toString() ?? 'Member';
                final mPhone = member['phoneNumber']?.toString() ?? '';
                final mStatus = member['status']?.toString() ?? 'ACTIVE';
                final mCanManage = member['canManageDevices'] == true;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        ListTile(
                          leading: const CircleAvatar(child: Icon(Icons.person)),
                          title: Text(mName),
                          subtitle: Text('$mPhone â€¢ $mStatus'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Reset password',
                                icon: const Icon(Icons.lock_reset),
                                onPressed: mPhone.isEmpty
                                    ? null
                                    : () => _showResetPasswordDialog(mName, mPhone),
                              ),
                              IconButton(
                                tooltip: 'Remove member',
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                onPressed: mPhone.isEmpty ? null : () => removeMember(mPhone),
                              ),
                            ],
                          ),
                        ),
                        SwitchListTile(
                          dense: true,
                          title: const Text(
                            'Allow adding & deleting devices',
                            style: TextStyle(fontSize: 13),
                          ),
                          value: mCanManage,
                          onChanged: mPhone.isEmpty
                              ? null
                              : (val) async {
                                  try {
                                    final encoded = Uri.encodeComponent(mPhone);
                                    final response = await http
                                        .patch(
                                          Uri.parse('$baseUrl/api/v1/family/members/$encoded/permission'),
                                          headers: {
                                            'Authorization': 'Bearer ${widget.token}',
                                            'Content-Type': 'application/json',
                                          },
                                          body: jsonEncode({'canManageDevices': val}),
                                        )
                                        .timeout(const Duration(seconds: 20));
                                    if (!mounted) return;
                                    if (response.statusCode == 200) {
                                      _showMsg(val
                                          ? '$mName can now manage devices.'
                                          : 'Revoked device management for $mName.');
                                      await fetchMembers();
                                    } else {
                                      _showMsg(_errorMessage(response, 'Failed to update permission.'));
                                    }
                                  } catch (_) {
                                    _showMsg('Unable to connect to server.');
                                  }
                                },
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

// DEVICE DETAILS PAGE
class DeviceDetailsPage extends StatefulWidget {
  final Map<String, String> device;
  final String? token;
  final bool canManageDevices;
  final ValueChanged<Map<String, String>> onDeviceUpdated;
  final Future<Map<String, String>?> Function(String deviceId)?
      fetchDeviceFromBackend;
  final Future<void> Function()? onDeleteDevice;

  const DeviceDetailsPage({
    super.key,
    required this.device,
    this.token,
    this.canManageDevices = true,
    required this.onDeviceUpdated,
    this.fetchDeviceFromBackend,
    this.onDeleteDevice,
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
  final Map<int, DateTime> lastUserRename = {};
  DateTime? _lastHardwareSyncTime;

  BluetoothDevice? bleDevice;
  BluetoothCharacteristic? bleWriteCharacteristic;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  final List<StreamSubscription> _bleSubscriptions = [];
  final StringBuffer _bleIncomingBuffer = StringBuffer();
  final ValueNotifier<bool> _bleReadyNotifier = ValueNotifier<bool>(false);
  final Map<String, Completer<Map<String, dynamic>>> _pendingBleAcks = {};

  bool get _isBleReady => isConnected && bleWriteCharacteristic != null;

  void _updateBleReady() {
    final ready = isConnected && bleWriteCharacteristic != null;
    if (_bleReadyNotifier.value != ready) {
      _bleReadyNotifier.value = ready;
    }
  }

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

  Map<String, String> _buildCurrentDeviceMap() {
    final map = Map<String, String>.from(widget.device);
    final count = relayCount;
    map['relay'] = count.toString();
    for (var r = count + 1; r <= 32; r++) {
      map.remove('relay${r}Name');
      map.remove('relay${r}State');
      map.remove('relay${r}On');
    }
    for (var r = 1; r <= count; r++) {
      final name = relayNames[r];
      map['relay${r}Name'] = (name == null || name.trim().isEmpty || name == 'Relay $r')
          ? 'Device $r'
          : name.trim();
      final stateVal = (relayStates[r] == true).toString();
      map['relay${r}State'] = stateVal;
      map['relay${r}On'] = stateVal;
    }
    return map;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final count = relayCount;
    for (var i = 1; i <= count; i++) {
      final name = widget.device['relay${i}Name'];
      relayNames[i] = (name == null || name.trim().isEmpty || name == 'Relay $i')
          ? 'Device $i'
          : name;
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
    TopToast.dismiss();
    _autoReconnectTimer?.cancel();
    deviceDetailsSyncTimer?.cancel();
    _connectionSubscription?.cancel();
    for (final sub in _bleSubscriptions) {
      sub.cancel();
    }
    _bleSubscriptions.clear();

    // Cleanly disconnect from BLE peripheral on exit so other phone can connect immediately
    for (final completer in _pendingBleAcks.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('BLE connection closed'));
      }
    }
    _pendingBleAcks.clear();
    _bleReadyNotifier.dispose();

    if (bleDevice != null) {
      try {
        bleDevice!.disconnect();
      } catch (e) {
        debugPrint('DeviceDetailsPage dispose disconnect error: $e');
      }
    }

    super.dispose();
  }

  void _showTopToast({
    required String title,
    String? subtitle,
    required IconData icon,
    required Color accentColor,
    String? badgeText,
    Duration duration = const Duration(milliseconds: 2200),
  }) {
    if (!mounted) return;
    TopToast.show(
      context,
      title: title,
      subtitle: subtitle,
      icon: icon,
      accentColor: accentColor,
      badgeText: badgeText,
      duration: duration,
    );
  }

  void showMessage(String message) {
    if (!mounted) return;
    TopToast.showMessage(context, message);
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
    _updateBleReady();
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
      _updateBleReady();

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
      _updateBleReady();

      if (writeChar != null) {
        final roomName = (widget.device['roomName'] ?? '').trim();
        final deviceName =
            (widget.device['name'] ?? widget.device['device_name'] ?? '').trim();
        final roomLabel = roomName.isNotEmpty
            ? roomName
            : (deviceName.isNotEmpty ? deviceName : 'Device');
        _showTopToast(
          title: 'Connected to $roomLabel',
          subtitle: (deviceName.isNotEmpty && deviceName != roomLabel)
              ? '$deviceName â€¢ Ready to control'
              : 'Ready to control',
          icon: Icons.bluetooth_connected_rounded,
          accentColor: const Color(0xFF10B981),
          badgeText: 'LIVE',
          duration: const Duration(milliseconds: 2400),
        );
        // Automatically sync current UTC epoch + timezone offset to the device
        unawaited(_syncDeviceTimeOverBle());
      }
    } catch (e) {
      debugPrint('BLE connect error: $e');
      if (mounted) {
        setState(() {
          isConnected = false;
          isConnecting = false;
          connectionStatus = 'Connection failed';
        });
      }
    }
  }

  Future<Map<String, dynamic>?> _sendBleJsonAndWaitAck(
    Map<String, dynamic> payload, {
    required String expectedRef,
    String? expectedId,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final char = bleWriteCharacteristic;
    if (!isConnected || char == null) {
      return null;
    }

    final ackKey = expectedId != null && expectedId.isNotEmpty
        ? '$expectedRef:$expectedId'
        : expectedRef;

    final existing = _pendingBleAcks.remove(ackKey);
    if (existing != null && !existing.isCompleted) {
      existing.completeError(StateError('Replaced by newer BLE command'));
    }

    final completer = Completer<Map<String, dynamic>>();
    _pendingBleAcks[ackKey] = completer;

    final encoded = '${jsonEncode(payload)}\n';
    final bytes = utf8.encode(encoded);
    const chunkSize = 180;

    try {
      debugPrint('BLE TX JSON ($expectedRef, ${bytes.length} bytes): $encoded');
      final useWithoutResponse = !char.properties.write;
      for (var offset = 0; offset < bytes.length; offset += chunkSize) {
        final end =
            (offset + chunkSize < bytes.length) ? offset + chunkSize : bytes.length;
        await char.write(
          bytes.sublist(offset, end),
          withoutResponse: useWithoutResponse,
        );
      }
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      debugPrint('BLE ACK timeout waiting for $ackKey');
      return null;
    } catch (e) {
      debugPrint('BLE JSON command error ($ackKey): $e');
      return null;
    } finally {
      _pendingBleAcks.remove(ackKey);
    }
  }

  Future<bool> _syncDeviceTimeOverBle() async {
    final now = DateTime.now();
    final epochSeconds = now.toUtc().millisecondsSinceEpoch ~/ 1000;
    final tzOffsetMinutes = now.timeZoneOffset.inMinutes;
    final ack = await _sendBleJsonAndWaitAck(
      {
        'c': 'ts',
        'e': epochSeconds,
        'tz': tzOffsetMinutes,
      },
      expectedRef: 'ts',
      timeout: const Duration(seconds: 4),
    );
    return ack != null && (ack['ok'] == 1 || ack['ok'] == true);
  }

  void _resolveBleProtocolReply(Map<String, dynamic> decoded) {
    final cmd = decoded['c']?.toString();
    if (cmd == 'ack') {
      final ref = decoded['ref']?.toString() ?? '';
      final id = decoded['id']?.toString();
      final key = (id != null && id.isNotEmpty) ? '$ref:$id' : ref;
      final completer = _pendingBleAcks.remove(key) ?? _pendingBleAcks.remove(ref);
      if (completer != null && !completer.isCompleted) {
        completer.complete(decoded);
      }
      return;
    }
    if (cmd == 'sl') {
      final completer = _pendingBleAcks.remove('sl');
      if (completer != null && !completer.isCompleted) {
        completer.complete(decoded);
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
            final cmd = decoded['c']?.toString();
            if (cmd == 'ack' || cmd == 'sl') {
              _resolveBleProtocolReply(decoded);
            } else {
              _applyDeviceHardwareJson(decoded);
            }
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
    final parsedRelayCount = int.tryParse(newRelayStr ?? '');
    final previousRelayCount = relayCount;
    final newRelayCount = (parsedRelayCount != null && parsedRelayCount > 0)
        ? parsedRelayCount
        : previousRelayCount;
    final statusList = data['status'];

    if (!mounted) return;

    _lastHardwareSyncTime = DateTime.now();

    setState(() {
      widget.device['connected'] = 'true';

      if (parsedRelayCount != null && parsedRelayCount > 0) {
        widget.device['relay'] = newRelayCount.toString();
        if (newRelayCount < previousRelayCount) {
          for (var r = newRelayCount + 1; r <= 32; r++) {
            relayNames.remove(r);
            relayStates.remove(r);
            widget.device.remove('relay${r}Name');
            widget.device.remove('relay${r}State');
            widget.device.remove('relay${r}On');
          }
        } else if (newRelayCount > previousRelayCount) {
          for (var r = previousRelayCount + 1; r <= newRelayCount; r++) {
            final existingName = widget.device['relay${r}Name'];
            relayNames[r] ??= (existingName == null ||
                    existingName.trim().isEmpty ||
                    existingName == 'Relay $r')
                ? 'Device $r'
                : existingName;
            relayStates[r] ??= false;
          }
        }
      }
      if (data['device_name'] != null &&
          data['device_name'].toString().isNotEmpty) {
        widget.device['name'] = data['device_name'].toString();
        widget.device['device_name'] = data['device_name'].toString();
      }
      if (data['MAC'] != null && data['MAC'].toString().isNotEmpty) {
        widget.device['MAC'] = data['MAC'].toString();
      }

      // Sequentially map status list [0, 0, ...] to Relay 1, Relay 2, etc. up to newRelayCount
      if (statusList is List) {
        final limit = statusList.length < newRelayCount
            ? statusList.length
            : newRelayCount;
        for (var i = 0; i < limit; i++) {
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
    widget.onDeviceUpdated(_buildCurrentDeviceMap());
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
    widget.onDeviceUpdated(_buildCurrentDeviceMap());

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

    final rawTitle = relayNames[relayNumber];
    final rTitle = (rawTitle == null || rawTitle.trim().isEmpty || rawTitle == 'Relay $relayNumber')
        ? 'Device $relayNumber'
        : rawTitle;
    final relayColor = relayPalette[(relayNumber - 1) % relayPalette.length];
    _showTopToast(
      title: rTitle,
      subtitle: value ? 'Switched ON' : 'Switched OFF',
      icon: Icons.power_settings_new_rounded,
      accentColor: value ? relayColor : const Color(0xFF64748B),
      badgeText: value ? 'ON' : 'OFF',
      duration: const Duration(milliseconds: 1600),
    );

    // 3. Send via BLE if this is a BLE device
    if (isBleDevice) {
      if (bleDevice == null && deviceMac.isNotEmpty) {
        bleDevice = BluetoothDevice.fromId(deviceMac.trim());
      }

      if (!isConnected || bleWriteCharacteristic == null) {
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
        } catch (e) {
          debugPrint('BLE packet send error: $e');
        }
      }
    }
  }

  Future<void> _syncDeviceDetails() async {
    if (isSyncingDeviceDetails || !mounted) return;

    final fetchDevice = widget.fetchDeviceFromBackend;
    final deviceId = (widget.device['deviceId'] ?? widget.device['id'] ?? '').trim();

    if (fetchDevice == null || deviceId.isEmpty) {
      return;
    }

    isSyncingDeviceDetails = true;

    try {
      final latestDevice = await fetchDevice(deviceId);

      if (!mounted || latestDevice == null) return;

      final now = DateTime.now();
      final hardwareRecent = _lastHardwareSyncTime != null &&
          now.difference(_lastHardwareSyncTime!).inSeconds < 30;
      final hardwareAuthoritative = isConnected || hardwareRecent;
      final currentRelayCount = relayCount;
      final serverRelayCount =
          int.tryParse(latestDevice['relay'] ?? '') ?? currentRelayCount;
      final bool serverRelayDiffersFromHardware =
          hardwareAuthoritative && serverRelayCount != currentRelayCount;

      setState(() {
        if (latestDevice['name'] != null && latestDevice['name']!.isNotEmpty) {
          widget.device['name'] = latestDevice['name']!;
          widget.device['device_name'] = latestDevice['name']!;
        }
        if (latestDevice['roomName'] != null && latestDevice['roomName']!.isNotEmpty) {
          widget.device['roomName'] = latestDevice['roomName']!;
        }

        // Only accept server relay count when hardware is NOT actively connected/recently synced.
        if (!hardwareAuthoritative) {
          widget.device['relay'] = serverRelayCount.toString();
          if (serverRelayCount < currentRelayCount) {
            for (var r = serverRelayCount + 1; r <= 32; r++) {
              relayNames.remove(r);
              relayStates.remove(r);
              widget.device.remove('relay${r}Name');
              widget.device.remove('relay${r}State');
              widget.device.remove('relay${r}On');
            }
          } else if (serverRelayCount > currentRelayCount) {
            for (var r = currentRelayCount + 1; r <= serverRelayCount; r++) {
              final existingName = latestDevice['relay${r}Name'];
              relayNames[r] ??= (existingName == null ||
                      existingName.trim().isEmpty ||
                      existingName == 'Relay $r')
                  ? 'Device $r'
                  : existingName.trim();
              relayStates[r] ??= latestDevice['relay${r}State'] == 'true';
            }
          }
        }

        final effectiveRelayCount = relayCount;
        for (var i = 1; i <= effectiveRelayCount; i++) {
          final serverName = latestDevice['relay${i}Name'];
          final lastRenamed = lastUserRename[i];
          final isRecentlyRenamed =
              lastRenamed != null && now.difference(lastRenamed).inSeconds < 30;

          // Never overwrite custom local name with backend default 'Device $i' or 'Relay $i'
          if (!isRecentlyRenamed && serverName != null && serverName.trim().isNotEmpty) {
            final cleanServerName = serverName.trim();
            if (cleanServerName != 'Relay $i' && cleanServerName != 'Device $i') {
              relayNames[i] = cleanServerName;
            } else if (relayNames[i] == null || relayNames[i]!.isEmpty || relayNames[i] == 'Relay $i') {
              relayNames[i] = 'Device $i';
            }
          }

          final lastToggled = lastUserToggle[i];
          final isRecent =
              lastToggled != null && now.difference(lastToggled).inSeconds < 10;

          // When BLE is connected or hardware synced recently, physical hardware is ground truth
          if (!hardwareAuthoritative &&
              !isRecent &&
              latestDevice.containsKey('relay${i}State')) {
            relayStates[i] = latestDevice['relay${i}State'] == 'true';
          }
        }

        widget.device.addAll(_buildCurrentDeviceMap());
      });

      // If hardware is authoritative and server still has an outdated relay count, push hardware count to server.
      if (serverRelayDiffersFromHardware) {
        widget.onDeviceUpdated(_buildCurrentDeviceMap());
      }
    } catch (error) {
      debugPrint('Device details sync error: ');
    } finally {
      isSyncingDeviceDetails = false;
    }
  }

  Future<void> _confirmDelete() async {
    final displayName = (widget.device['roomName'] ?? '').trim().isNotEmpty
        ? widget.device['roomName']!.trim()
        : (widget.device['name'] ?? 'this device');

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
            'Are you sure you want to delete "$displayName"?',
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

    Navigator.of(context).pop();
    if (widget.onDeleteDevice != null) {
      await widget.onDeleteDevice!();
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

  widget.onDeviceUpdated(_buildCurrentDeviceMap());

  _showTopToast(
    title: 'Updated ${result['name']}',
    subtitle: 'Room: ${result['roomName']}',
    icon: Icons.edit_rounded,
    accentColor: const Color(0xFF00B4D8),
    badgeText: 'SAVED',
  );
}


  Future<void> renameRelay({required int relayNumber}) async {
    final rawName = relayNames[relayNumber];
    String newName = (rawName == null || rawName.trim().isEmpty || rawName == 'Relay $relayNumber')
        ? 'Device $relayNumber'
        : rawName;

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF17143D),
          title: Text(
            'Rename Device $relayNumber',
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
      lastUserRename[relayNumber] = DateTime.now();
      widget.device['relay${relayNumber}Name'] = result.trim();
    });

    widget.onDeviceUpdated(_buildCurrentDeviceMap());

    _showTopToast(
      title: 'Renamed to ${result.trim()}',
      subtitle: 'Switch $relayNumber updated',
      icon: Icons.edit_rounded,
      accentColor: relayPalette[(relayNumber - 1) % relayPalette.length],
      badgeText: 'SAVED',
    );
  }

  static const List<Color> relayPalette = [
    Color(0xFF00B4D8), // Vibrant Cyan / Sky
    Color(0xFF8B5CF6), // Purple / Violet
    Color(0xFFF59E0B), // Warm Amber
    Color(0xFF10B981), // Emerald Green
    Color(0xFFEC4899), // Pink / Rose
    Color(0xFF3B82F6), // Royal Blue
    Color(0xFFF97316), // Vivid Orange
    Color(0xFF14B8A6), // Teal
  ];

  Widget detailRow(String label, String value, IconData icon, bool isDark) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF17143D) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF452078) : const Color(0xFFE2E8F0),
        ),
        boxShadow: isDark
            ? null
            : const [
                BoxShadow(
                  color: Color(0x08000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: Row(
        children: [
          Icon(icon,
              color: isDark
                  ? const Color(0xFFC4B5FD)
                  : const Color(0xFF6D4AFF),
              size: 24),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                      color: isDark
                          ? const Color(0xFFC7C9E8)
                          : const Color(0xFF64748B),
                      fontSize: 13,
                    )),
                const SizedBox(height: 5),
                SelectableText(
                  value.isEmpty ? 'Not available' : value,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    fontSize: 15,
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

  Widget relayBox({
    required int relayNumber,
    required String title,
    required bool isOn,
    required ValueChanged<bool> onChanged,
    required VoidCallback onRename,
    required bool isDark,
  }) {
    final relayColor = relayPalette[(relayNumber - 1) % relayPalette.length];

    return AnimatedPressable(
      onLongPress: onRename,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF17143D) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isOn
                ? relayColor
                : (isDark ? const Color(0xFF332F64) : const Color(0xFFE2E8F0)),
            width: isOn ? 2.0 : 1.2,
          ),
          boxShadow: [
            if (isOn)
              BoxShadow(
                color: relayColor.withOpacity(0.32),
                blurRadius: 12,
                offset: const Offset(0, 4),
              )
            else if (!isDark)
              const BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: -8,
              right: -8,
              child: IconButton(
                iconSize: 16,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: 'Rename $title',
                icon: Icon(
                  Icons.edit_outlined,
                  color: isDark
                      ? const Color(0xFF8B80F9)
                      : const Color(0xFF94A3B8),
                ),
                onPressed: onRename,
              ),
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Switch.adaptive(
                  value: isOn,
                  activeColor: Colors.white,
                  activeTrackColor: relayColor,
                  inactiveThumbColor: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFFCBD5E1),
                  inactiveTrackColor: isDark
                      ? const Color(0xFF221F4B)
                      : const Color(0xFFF1F5F9),
                  onChanged: onChanged,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget bleStatusDot() {
    if (!isBleDevice) return const SizedBox.shrink();

    final statusColor = isConnected
        ? const Color(0xFF22C55E)
        : Colors.orangeAccent;

    return Tooltip(
      message: isConnected
          ? 'Connected'
          : (isConnecting ? 'Connecting...' : 'Disconnected (tap to connect)'),
      child: GestureDetector(
        onTap: () {
          if (!isConnecting) {
            connectToBle(isAutoConnect: false);
          }
        },
        child: Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(left: 8),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: statusColor,
            boxShadow: [
              BoxShadow(
                color: statusColor.withOpacity(0.6),
                blurRadius: 6,
                spreadRadius: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }



  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final deviceName =
        widget.device['device_name'] ?? widget.device['name'] ?? 'Unknown';

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF080E28) : const Color(0xFFF4F5F9),
      appBar: AppBar(
        title: const Text('Device Details'),
        backgroundColor: isDark ? const Color(0xFF17143D) : Colors.white,
        foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          if (widget.canManageDevices)
            IconButton(
              tooltip: 'Delete room',
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: _confirmDelete,
            ),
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
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    deviceName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                bleStatusDot(),
              ],
            ),
            const SizedBox(height: 24),
            detailRow(
              'Room Name',
              (widget.device['roomName'] ?? '').trim().isNotEmpty
                  ? widget.device['roomName']!.trim()
                  : 'Not set',
              Icons.meeting_room_outlined,
              isDark,
            ),
          
            const SizedBox(height: 16),
            if (!_isBleReady)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.bluetooth_disabled, color: Colors.amber),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isConnecting
                            ? 'Connecting via BLE...'
                            : 'Connect via BLE to control relays and manage schedules.',
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    if (!isConnecting)
                      TextButton(
                        onPressed: () => connectToBle(isAutoConnect: false),
                        child: const Text('Connect'),
                      ),
                  ],
                ),
              ),

            Opacity(
              opacity: _isBleReady ? 1.0 : 0.45,
              child: Card(
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ListTile(
                  enabled: _isBleReady,
                  leading: const CircleAvatar(
                    child: Icon(Icons.schedule),
                  ),
                  title: const Text(
                    'Scheduling',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    _isBleReady
                        ? 'Manage automatic relay ON/OFF timings'
                        : 'Available when connected via BLE',
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: !_isBleReady
                      ? null
                      : () {
                          final deviceId = (widget.device['deviceId'] ??
                                  widget.device['id'] ??
                                  '')
                              .trim();
                          final relayCount =
                              int.tryParse(widget.device['relay'] ?? '2') ?? 2;
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => SchedulePage(
                                deviceId: deviceId,
                                deviceName: widget.device['name'] ??
                                    widget.device['device_name'] ??
                                    'Device',
                                relayCount: relayCount,
                                relayNames: Map<int, String>.from(relayNames),
                                token: widget.token,
                                bleReadyNotifier: _bleReadyNotifier,
                                sendBleJsonCommand: _sendBleJsonAndWaitAck,
                                syncDeviceTime: _syncDeviceTimeOverBle,
                              ),
                            ),
                          );
                        },
                ),
              ),
            ),

            const SizedBox(height: 24),
            Text(
              'Devices',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF0F172A),
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            AbsorbPointer(
              absorbing: !_isBleReady,
              child: Opacity(
                opacity: _isBleReady ? 1.0 : 0.45,
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                    childAspectRatio: 1.15,
                  ),
                  itemCount: relayCount,
                  itemBuilder: (context, gridIndex) {
                    final relayNumber = gridIndex + 1;
                    final rawName = relayNames[relayNumber];
                    final rName = (rawName == null ||
                            rawName.trim().isEmpty ||
                            rawName == 'Relay $relayNumber')
                        ? 'Device $relayNumber'
                        : rawName;
                    final isOn = relayStates[relayNumber] ?? false;

                    return relayBox(
                      relayNumber: relayNumber,
                      title: rName,
                      isOn: isOn,
                      onChanged: (value) => _handleRelayToggle(relayNumber, value),
                      onRename: () => renameRelay(relayNumber: relayNumber),
                      isDark: isDark,
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 20),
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
  final List<Map<String, String>>? existingDevices;

  const ConfigurePage({
    super.key,
    this.token,
    this.baseUrl,
    this.existingDevices,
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

  bool _isDeviceAlreadyAdded(String? address) {
    if (address == null || address.trim().isEmpty || widget.existingDevices == null) {
      return false;
    }
    final clean = address.trim().toLowerCase();
    return widget.existingDevices!.any((dev) {
      final m = (dev['MAC'] ?? dev['mac'] ?? dev['address'] ?? '').trim().toLowerCase();
      return m.isNotEmpty && m == clean;
    });
  }

  Map<String, String>? _getExistingDevice(String? address) {
    if (address == null || address.trim().isEmpty || widget.existingDevices == null) {
      return null;
    }
    final clean = address.trim().toLowerCase();
    for (final dev in widget.existingDevices!) {
      final m = (dev['MAC'] ?? dev['mac'] ?? dev['address'] ?? '').trim().toLowerCase();
      if (m.isNotEmpty && m == clean) return dev;
    }
    return null;
  }

  String _getNextRoomName() {
    final usedNumbers = <int>{};
    final roomRegex = RegExp(r'^ROOM\s*(\d+)$', caseSensitive: false);

    if (widget.existingDevices != null) {
      for (final dev in widget.existingDevices!) {
        final rName = (dev['roomName'] ?? dev['room'] ?? '').trim();
        final match = roomRegex.firstMatch(rName);
        if (match != null) {
          final num = int.tryParse(match.group(1)!);
          if (num != null) usedNumbers.add(num);
        }
      }
    }

    int nextNum = 1;
    while (usedNumbers.contains(nextNum)) {
      nextNum++;
    }
    return 'ROOM $nextNum';
  }

  @override
  void initState() {
    super.initState();
    roomController.text = _getNextRoomName();
  }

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
    TopToast.showMessage(context, message);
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
    final existing = _getExistingDevice(ip);
    if (existing != null) {
      final room = existing['roomName'] ?? existing['room'] ?? 'another room';
      showMessage('This device is already added in "$room".');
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
        if (roomController.text.trim().isEmpty) {
          roomController.text = _getNextRoomName();
        }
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

  Widget buildWiFiResults(bool isDark) {
    final availableWiFi = wifiResults
        .where((d) => !_isDeviceAlreadyAdded(d['ip']?.toString()))
        .toList();
    if (availableWiFi.isEmpty) {
      final hasFiltered = wifiResults.isNotEmpty;
      return Center(
        child: Text(
          hasFiltered
              ? 'All discovered Wi-Fi devices are already added to your rooms.'
              : 'Scan karne ke baad same Wi-Fi network par milne wale devices yahan dikhenge.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: isDark ? const Color(0xFFC7C9E8) : const Color(0xFF64748B),
          ),
        ),
      );
    }
    return ListView.builder(
      itemCount: availableWiFi.length,
      itemBuilder: (context, index) {
        final device = availableWiFi[index];
        final ip = device['ip'] as String;
        final port = device['port'] as int;
        final selected = selectedWiFiAddress == ip && selectedWiFiPort == port;
        return Card(
          color: isDark ? const Color(0xFF17143D) : Colors.white,
          elevation: isDark ? 0 : 2,
          child: ListTile(
            leading: Icon(
              Icons.wifi,
              color: isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D4AFF),
            ),
            title: Text(
              'Wi-Fi Device',
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            subtitle: Text(
              '$ip â€¢ Port $port',
              style: TextStyle(
                color: isDark ? const Color(0xFFC7C9E8) : const Color(0xFF64748B),
              ),
            ),
            trailing: selected
                ? const Icon(Icons.check_circle, color: Colors.greenAccent)
                : isConnectingWiFi
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        Icons.link,
                        color: isDark
                            ? const Color(0xFFC4B5FD)
                            : const Color(0xFF6D4AFF),
                      ),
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

  final existing = _getExistingDevice(address);
  if (existing != null) {
    final room = existing['roomName'] ?? existing['room'] ?? 'another room';
    showMessage('This device is already added in "$room".');
    return;
  }

  if (connectedClassicAddress == address && classicConnection != null) {
    showMessage('Already connected to $name.');
    return;
  }

  // Verify if MAC is already registered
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
        if (data is Map) {
          if (data['isOwnedByYou'] == true) {
            showMessage('This device is already registered in your home.');
            return;
          }
          if (data['isTakenByOther'] == true) {
            showMessage(
              'This device is already registered by another phone number. You cannot connect or add it.',
            );
            return;
          }
        }
      }
    } catch (e) {
      debugPrint('Classic MAC check error: $e');
    }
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
      if (roomController.text.trim().isEmpty) {
        roomController.text = _getNextRoomName();
      }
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
    final existing = _getExistingDevice(address);
    if (existing != null) {
      final room = existing['roomName'] ?? existing['room'] ?? 'another room';
      showMessage('This device is already added in "$room".');
      return;
    }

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
          if (data is Map) {
            if (data['isOwnedByYou'] == true) {
              showMessage('This device is already registered in your home.');
              return;
            }
            if (data['isTakenByOther'] == true) {
              showMessage(
                'This device is already registered by another phone number. You cannot connect or add it.',
              );
              return;
            }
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
        if (roomController.text.trim().isEmpty) {
          roomController.text = _getNextRoomName();
        }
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
            : (selectedWiFiAddress ?? '');

    final existing = _getExistingDevice(macAddress);
    if (existing != null) {
      final room = existing['roomName'] ?? existing['room'] ?? 'another room';
      showMessage('This device is already saved in "$room".');
      return;
    }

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
      for (var r = 1; r <= detectedRelayCount; r++) 'relay${r}Name': 'Device $r',
      for (var r = 1; r <= detectedRelayCount; r++) 'relay${r}State': 'false',
      if (selectedType == 'Wi-Fi') 'address': selectedWiFiAddress!,
      if (selectedType == 'Wi-Fi') 'port': selectedWiFiPort!.toString(),
      if (selectedType == 'Wi-Fi') 'connected': 'true',
      
      if (selectedType == 'Bluetooth Classic') 'connected': 'true',
      if (selectedType == 'Bluetooth BLE') 'connected': 'true',
    });
  }

  Widget buildBleResults(bool isDark) {
    return StreamBuilder<List<ScanResult>>(
      stream: FlutterBluePlus.scanResults,
      builder: (context, snapshot) {
        final allResults = snapshot.data ?? <ScanResult>[];
        final results = allResults
            .where((r) => !_isDeviceAlreadyAdded(r.device.remoteId.str))
            .toList();
        if (results.isEmpty) {
          final hasFiltered = allResults.isNotEmpty;
          return Center(
            child: Text(
              hasFiltered
                  ? 'All discovered BLE devices are already added to your rooms.'
                  : 'Nearby BLE devices will appear here.\n'
                    'Make sure the device is powered on and advertising.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isDark
                    ? const Color(0xFFC7C9E8)
                    : const Color(0xFF64748B),
              ),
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
              color: isDark ? const Color(0xFF17143D) : Colors.white,
              elevation: isDark ? 0 : 2,
              child: ListTile(
                leading: Icon(
                  Icons.bluetooth,
                  color: isDark
                      ? const Color(0xFFC4B5FD)
                      : const Color(0xFF6D4AFF),
                ),
                title: Text(
                  displayName,
                  style: TextStyle(
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
                subtitle: Text(
                  '${result.device.remoteId.str} â€¢ Signal ${result.rssi} dBm',
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFFC7C9E8)
                        : const Color(0xFF64748B),
                  ),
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
                        : Icon(
                            Icons.link,
                            color: isDark
                                ? const Color(0xFFC4B5FD)
                                : const Color(0xFF6D4AFF),
                          ),
              ),
            );
          },
        );
      },
    );
  }

  Widget buildClassicResults(bool isDark) {
    final availableClassic = classicResults
        .where((d) => !_isDeviceAlreadyAdded(d.address))
        .toList();
    if (availableClassic.isEmpty) {
      final hasFiltered = classicResults.isNotEmpty;
      return Center(
        child: Text(
          hasFiltered
              ? 'All discovered Bluetooth Classic devices are already added to your rooms.'
              : 'Classic Bluetooth devices will appear here.\n'
                'Tap a device to connect. If needed, pair it first in Android Bluetooth settings.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: isDark
                ? const Color(0xFFC7C9E8)
                : const Color(0xFF64748B),
          ),
        ),
      );
    }

    return ListView.builder(
      itemCount: availableClassic.length,
      itemBuilder: (context, index) {
        final device = availableClassic[index];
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
          color: isDark ? const Color(0xFF17143D) : Colors.white,
          elevation: isDark ? 0 : 2,
          child: ListTile(
            leading: Icon(
              Icons.bluetooth_connected,
              color: isDark
                  ? const Color(0xFFC4B5FD)
                  : const Color(0xFF6D4AFF),
            ),
            title: Text(
              name,
              style: TextStyle(
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            subtitle: Text(
              '${device.address} â€¢ Signal ${device.rssi} dBm',
              style: TextStyle(
                color: isDark
                    ? const Color(0xFFC7C9E8)
                    : const Color(0xFF64748B),
              ),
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
                    : Icon(
                        Icons.link,
                        color: isDark
                            ? const Color(0xFFC4B5FD)
                            : const Color(0xFF6D4AFF),
                      ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF080E28) : const Color(0xFFF4F5F9),
      appBar: AppBar(
        title: const Text('Configure Devices'),
        backgroundColor: isDark ? const Color(0xFF17143D) : Colors.white,
        foregroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: nameController,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Device Name',
                  hintText: 'e.g. Living Room Light',
                  prefixIcon: Icon(
                    Icons.devices,
                    color: isDark
                        ? const Color(0xFFC4B5FD)
                        : const Color(0xFF6D4AFF),
                  ),
                  filled: true,
                  fillColor: isDark
                      ? const Color(0x5919183C)
                      : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF49477E)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: roomController,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Room Name',
                  hintText: 'e.g. Bedroom, Kitchen',
                  prefixIcon: Icon(
                    Icons.meeting_room_outlined,
                    color: isDark
                        ? const Color(0xFFC4B5FD)
                        : const Color(0xFF6D4AFF),
                  ),
                  filled: true,
                  fillColor: isDark
                      ? const Color(0x5919183C)
                      : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF49477E)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                initialValue: selectedType,
                dropdownColor: isDark
                    ? const Color(0xFF17143D)
                    : Colors.white,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  labelText: 'Connection Type',
                  prefixIcon: Icon(
                    Icons.cable,
                    color: isDark
                        ? const Color(0xFFC4B5FD)
                        : const Color(0xFF6D4AFF),
                  ),
                  filled: true,
                  fillColor: isDark
                      ? const Color(0x5919183C)
                      : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF49477E)
                          : const Color(0xFFCBD5E1),
                    ),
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
                  foregroundColor: isDark
                      ? const Color(0xFFC4B5FD)
                      : const Color(0xFF6D4AFF),
                  side: BorderSide(
                    color: isDark
                        ? const Color(0xFF8067D8)
                        : const Color(0xFF6D4AFF),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: switch (selectedType) {
                  'Bluetooth BLE' => buildBleResults(isDark),
                  'Bluetooth Classic' => buildClassicResults(isDark),
                  'Wi-Fi' => buildWiFiResults(isDark),
                  _ => const SizedBox.shrink(),
                },
              ),
              const SizedBox(height: 14),
              Center(
                child: AnimatedPressable(
                  onTap: saveDevice,
                  child: Container(
                    width: 220,
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6D4AFF),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x336D4AFF),
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.save_outlined, color: Colors.white),
                        SizedBox(width: 8),
                        Text(
                          'Save Device',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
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

class TopToast {
  static OverlayEntry? _activeEntry;
  static Timer? _timer;

  static void dismiss() {
    _timer?.cancel();
    _timer = null;
    _activeEntry?.remove();
    _activeEntry = null;
  }

  static void show(
    BuildContext context, {
    required String title,
    String? subtitle,
    required IconData icon,
    required Color accentColor,
    String? badgeText,
    Duration duration = const Duration(milliseconds: 2200),
  }) {
    dismiss();

    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => _TopToastBanner(
        title: title,
        subtitle: subtitle,
        icon: icon,
        accentColor: accentColor,
        badgeText: badgeText,
        isDark: isDark,
        onDismiss: () {
          if (_activeEntry == entry) {
            dismiss();
          }
        },
      ),
    );

    _activeEntry = entry;
    overlay.insert(entry);
    _timer = Timer(duration, () {
      if (_activeEntry == entry) {
        dismiss();
      }
    });
  }

  static void showMessage(BuildContext context, String message) {
    final lower = message.toLowerCase();
    IconData icon = Icons.info_outline_rounded;
    Color accent = const Color(0xFF00B4D8);
    String? badge;

    if (lower.contains('fail') ||
        lower.contains('error') ||
        lower.contains('cannot') ||
        lower.contains('nahi') ||
        lower.contains('missing') ||
        lower.contains('invalid') ||
        lower.contains('required') ||
        lower.contains('please') ||
        lower.contains('already') ||
        lower.contains('permission') ||
        lower.contains('turn on') ||
        lower.contains('not support') ||
        lower.contains('no ')) {
      icon = Icons.warning_amber_rounded;
      accent = const Color(0xFFF59E0B);
    } else if (lower.contains('scan') || lower.contains('connecting')) {
      icon = Icons.radar_rounded;
      accent = const Color(0xFF00B4D8);
    } else if (lower.contains('success') ||
        lower.contains('added') ||
        lower.contains('connected') ||
        lower.contains('saved') ||
        lower.contains('ready') ||
        lower.contains('deleted') ||
        lower.contains('removed') ||
        lower.contains('sent')) {
      icon = Icons.check_circle_rounded;
      accent = const Color(0xFF10B981);
    }

    show(
      context,
      title: message,
      icon: icon,
      accentColor: accent,
      badgeText: badge,
      duration: const Duration(milliseconds: 2400),
    );
  }
}

class _TopToastBanner extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final Color accentColor;
  final String? badgeText;
  final bool isDark;
  final VoidCallback onDismiss;

  const _TopToastBanner({
    required this.title,
    this.subtitle,
    required this.icon,
    required this.accentColor,
    this.badgeText,
    required this.isDark,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final topOffset = MediaQuery.of(context).padding.top + 10;
    final bgColor = isDark ? const Color(0xFF17143D) : Colors.white;
    final borderColor = accentColor.withValues(alpha: isDark ? 0.55 : 0.35);

    return Positioned(
      top: topOffset,
      left: 16,
      right: 16,
      child: IgnorePointer(
        ignoring: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) {
                return Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, (1 - t) * -18),
                    child: child,
                  ),
                );
              },
              child: GestureDetector(
                onTap: onDismiss,
                onVerticalDragEnd: (details) {
                  if ((details.primaryVelocity ?? 0) < -100) {
                    onDismiss();
                  }
                },
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: bgColor.withValues(alpha: isDark ? 0.96 : 0.98),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderColor, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: accentColor.withValues(alpha: isDark ? 0.22 : 0.16),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                        const BoxShadow(
                          color: Color(0x28000000),
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            icon,
                            color: accentColor,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.1,
                                ),
                              ),
                              if (subtitle != null && subtitle!.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isDark
                                        ? const Color(0xFFB4B6D6)
                                        : const Color(0xFF64748B),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (badgeText != null && badgeText!.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: accentColor.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              badgeText!,
                              style: TextStyle(
                                color: accentColor,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
// scheduling /

typedef BleJsonCommandSender = Future<Map<String, dynamic>?> Function(
  Map<String, dynamic> payload, {
  required String expectedRef,
  String? expectedId,
  Duration timeout,
});

class SchedulePage extends StatefulWidget {
  final String deviceId;
  final String deviceName;
  final int relayCount;
  final Map<int, String> relayNames;
  final String? token;
  final ValueNotifier<bool>? bleReadyNotifier;
  final BleJsonCommandSender? sendBleJsonCommand;
  final Future<bool> Function()? syncDeviceTime;

  const SchedulePage({
    super.key,
    required this.deviceId,
    required this.deviceName,
    required this.relayCount,
    this.relayNames = const {},
    this.token,
    this.bleReadyNotifier,
    this.sendBleJsonCommand,
    this.syncDeviceTime,
  });

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _UiSchedule {
  final String scheduleId;
  final int relayNumber;
  final String action;
  final TimeOfDay time;
  final List<String> days;
  bool enabled;

  _UiSchedule({
    required this.scheduleId,
    required this.relayNumber,
    required this.action,
    required this.time,
    required this.days,
    this.enabled = true,
  });

  factory _UiSchedule.fromJson(Map<String, dynamic> json) {
    final daysList = (json['days'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        <String>[];
    return _UiSchedule(
      scheduleId: json['scheduleId']?.toString() ?? '',
      relayNumber: int.tryParse(json['relayNumber']?.toString() ?? '1') ?? 1,
      action: (json['action']?.toString() ?? 'ON').toUpperCase(),
      time: TimeOfDay(
        hour: int.tryParse(json['hour']?.toString() ?? '18') ?? 18,
        minute: int.tryParse(json['minute']?.toString() ?? '0') ?? 0,
      ),
      days: daysList,
      enabled: json['enabled'] == true,
    );
  }
}

class _SchedulePageState extends State<SchedulePage> {
  int selectedRelayNumber = 1;
  String selectedAction = 'ON';
  TimeOfDay selectedTime = const TimeOfDay(hour: 18, minute: 0);

  static const Map<String, int> _dayBits = {
    'Mon': 1,
    'Tue': 2,
    'Wed': 4,
    'Thu': 8,
    'Fri': 16,
    'Sat': 32,
    'Sun': 64,
  };

  final List<String> weekDays = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'
  ];

  final Set<String> selectedDays = {};
  List<_UiSchedule> schedules = [];
  bool isLoading = false;
  bool isSaving = false;

  bool get _hasBackend =>
      (widget.token ?? '').isNotEmpty && widget.deviceId.isNotEmpty;

  bool get _isBleReady => widget.bleReadyNotifier?.value ?? false;

  int _daysToBitmask(Iterable<String> days) {
    var mask = 0;
    for (final day in days) {
      mask |= _dayBits[day] ?? 0;
    }
    return mask;
  }

  @override
  void initState() {
    super.initState();
    if (_hasBackend) {
      _loadSchedules();
    }
  }

  String _relayLabel(int number) {
    final custom = widget.relayNames[number]?.trim() ?? '';
    if (custom.isNotEmpty && custom != 'Relay $number') {
      return '$custom (Relay $number)';
    }
    return 'Relay $number';
  }

  void _showMsg(String message) {
    if (!mounted) return;
    TopToast.showMessage(context, message);
  }

  String _ackErrorMessage(Map<String, dynamic>? ack, String fallback) {
    if (ack == null) {
      return 'No confirmation from BLE device (timed out).';
    }
    final err = ack['err']?.toString() ?? '';
    switch (err) {
      case 'full':
        return 'Device schedule memory is full.';
      case 'bad_relay':
        return 'Device rejected invalid relay number.';
      case 'bad_time':
        return 'Device rejected invalid time.';
      case 'nvs':
        return 'Device failed to save schedule in memory.';
      case 'not_found':
        return 'Schedule was not found on the device.';
      case 'dup':
        return 'Duplicate schedule already exists on the device.';
      default:
        return fallback;
    }
  }

  Future<void> _loadSchedules() async {
    setState(() => isLoading = true);
    try {
      final response = await http
          .get(
            Uri.parse(
              '$baseUrl/api/v1/schedules?deviceId=${Uri.encodeComponent(widget.deviceId)}',
            ),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map && data['schedules'] is List) {
          setState(() {
            schedules = (data['schedules'] as List)
                .whereType<Map>()
                .map((e) => _UiSchedule.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          });
        }
      }
    } catch (e) {
      debugPrint('Load schedules error: $e');
      _showMsg('Unable to load schedules from server.');
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: selectedTime,
    );

    if (time != null) {
      setState(() {
        selectedTime = time;
      });
    }
  }

  Future<void> addSchedule() async {
    if (isSaving) return;
    if (!_isBleReady || widget.sendBleJsonCommand == null) {
      _showMsg('Connect to the device via BLE before adding a schedule.');
      return;
    }
    if (selectedDays.isEmpty) {
      _showMsg('Please select repeat days.');
      return;
    }
    if (!_hasBackend) {
      _showMsg('Sync this device with the cloud first to save schedules.');
      return;
    }

    // Local duplicate check for same relay, time, and overlapping days
    final hasOverlap = schedules.any((s) =>
        s.relayNumber == selectedRelayNumber &&
        s.time.hour == selectedTime.hour &&
        s.time.minute == selectedTime.minute &&
        s.days.any((d) => selectedDays.contains(d)));
    if (hasOverlap) {
      _showMsg('A schedule already exists for this relay at the same time/day.');
      return;
    }

    setState(() => isSaving = true);
    try {
      // 1. Sync device clock over BLE first
      if (widget.syncDeviceTime != null) {
        await widget.syncDeviceTime!();
      }

      // 2. Generate a shared ID so BLE device and VPS database match
      final scheduleId = 'SCH_${uuid.v4().replaceAll('-', '').substring(0, 10)}';
      final daysList = selectedDays.toList();

      // 3. Send compact 1-relay JSON over BLE and wait for device ACK
      final ack = await widget.sendBleJsonCommand!(
        {
          'c': 'sa',
          'id': scheduleId,
          'r': selectedRelayNumber,
          'a': selectedAction == 'ON' ? 1 : 0,
          'h': selectedTime.hour,
          'm': selectedTime.minute,
          'd': _daysToBitmask(daysList),
          'en': 1,
        },
        expectedRef: 'sa',
        expectedId: scheduleId,
        timeout: const Duration(seconds: 5),
      );

      if (!mounted) return;
      final isConfirmed = ack != null && (ack['ok'] == 1 || ack['ok'] == true);
      if (!isConfirmed) {
        _showMsg(_ackErrorMessage(ack, 'Device did not confirm the schedule.'));
        return;
      }

      // 4. ONLY save to VPS server after BLE device confirms ok == 1
      final response = await http
          .post(
            Uri.parse('$baseUrl/api/v1/schedules'),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'scheduleId': scheduleId,
              'deviceId': widget.deviceId,
              'relayNumber': selectedRelayNumber,
              'action': selectedAction,
              'hour': selectedTime.hour,
              'minute': selectedTime.minute,
              'days': daysList,
              'enabled': true,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (!mounted) return;
      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body);
        if (data is Map && data['schedule'] is Map) {
          setState(() {
            schedules.add(
              _UiSchedule.fromJson(Map<String, dynamic>.from(data['schedule'])),
            );
            selectedDays.clear();
          });
          _showMsg('Confirmed by device & saved to cloud.');
          return;
        }
      }
      _showMsg('Saved on device, but failed to sync to cloud server.');
    } catch (e) {
      debugPrint('Add schedule error: $e');
      _showMsg('Failed to send or save schedule.');
    } finally {
      if (mounted) setState(() => isSaving = false);
    }
  }

  Future<void> toggleSchedule(_UiSchedule schedule, bool value) async {
    if (!_isBleReady || widget.sendBleJsonCommand == null) {
      _showMsg('Connect to the device via BLE to toggle schedules.');
      return;
    }
    if (!_hasBackend || schedule.scheduleId.isEmpty) return;

    // 1. Send toggle JSON over BLE and wait for device ACK
    final ack = await widget.sendBleJsonCommand!(
      {
        'c': 'st',
        'id': schedule.scheduleId,
        'en': value ? 1 : 0,
      },
      expectedRef: 'st',
      expectedId: schedule.scheduleId,
      timeout: const Duration(seconds: 5),
    );

    if (!mounted) return;
    final isConfirmed = ack != null && (ack['ok'] == 1 || ack['ok'] == true);
    if (!isConfirmed) {
      _showMsg(_ackErrorMessage(ack, 'Device did not confirm schedule toggle.'));
      return;
    }

    // 2. Only update VPS server after device confirmation
    setState(() => schedule.enabled = value);
    try {
      final response = await http
          .put(
            Uri.parse(
              '$baseUrl/api/v1/schedules/${Uri.encodeComponent(schedule.scheduleId)}',
            ),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'enabled': value}),
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode != 200) {
        _showMsg('Updated on device, but failed to update cloud server.');
      }
    } catch (e) {
      if (!mounted) return;
      _showMsg('Updated on device, but cloud sync failed.');
    }
  }

  Future<void> deleteSchedule(_UiSchedule schedule, int index) async {
    if (!_isBleReady || widget.sendBleJsonCommand == null) {
      _showMsg('Connect to the device via BLE to delete schedules.');
      return;
    }
    if (!_hasBackend || schedule.scheduleId.isEmpty) return;

    // 1. Send delete JSON over BLE and wait for device ACK
    final ack = await widget.sendBleJsonCommand!(
      {
        'c': 'sd',
        'id': schedule.scheduleId,
      },
      expectedRef: 'sd',
      expectedId: schedule.scheduleId,
      timeout: const Duration(seconds: 5),
    );

    if (!mounted) return;
    final isConfirmed = ack != null && (ack['ok'] == 1 || ack['ok'] == true);
    if (!isConfirmed) {
      _showMsg(_ackErrorMessage(ack, 'Device did not confirm schedule deletion.'));
      return;
    }

    // 2. Only delete from VPS server after device confirmation
    try {
      final response = await http
          .delete(
            Uri.parse(
              '$baseUrl/api/v1/schedules/${Uri.encodeComponent(schedule.scheduleId)}',
            ),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      if (response.statusCode == 200) {
        setState(() => schedules.removeAt(index));
        _showMsg('Deleted from device & cloud.');
      } else {
        _showMsg('Deleted from device, but failed to delete from cloud.');
      }
    } catch (e) {
      _showMsg('Deleted from device, but cloud sync failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalRelays = widget.relayCount > 0 ? widget.relayCount : 1;
    if (selectedRelayNumber > totalRelays) {
      selectedRelayNumber = 1;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('Scheduling â€¢ ${widget.deviceName}'),
      ),
      body: ValueListenableBuilder<bool>(
        valueListenable: widget.bleReadyNotifier ?? ValueNotifier<bool>(false),
        builder: (context, bleReady, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!bleReady)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.45)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.bluetooth_disabled, color: Colors.amber),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'BLE disconnected. Reconnect on the previous screen to add, toggle, or delete schedules.',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              AbsorbPointer(
                absorbing: !bleReady,
                child: Opacity(
                  opacity: bleReady ? 1.0 : 0.45,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Create Schedule',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 20),
                          DropdownButtonFormField<int>(
                            value: selectedRelayNumber,
                            decoration: const InputDecoration(
                              labelText: 'Select Relay',
                              border: OutlineInputBorder(),
                            ),
                            items: List.generate(
                              totalRelays,
                              (index) {
                                final num = index + 1;
                                return DropdownMenuItem(
                                  value: num,
                                  child: Text(_relayLabel(num)),
                                );
                              },
                            ),
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => selectedRelayNumber = value);
                              }
                            },
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<String>(
                            value: selectedAction,
                            decoration: const InputDecoration(
                              labelText: 'Action',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(value: 'ON', child: Text('Turn ON')),
                              DropdownMenuItem(value: 'OFF', child: Text('Turn OFF')),
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => selectedAction = value);
                              }
                            },
                          ),
                          const SizedBox(height: 16),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.access_time),
                            title: const Text('Schedule Time'),
                            subtitle: Text(selectedTime.format(context)),
                            trailing: const Icon(Icons.edit),
                            onTap: pickTime,
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Repeat Days',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: weekDays.map((day) {
                              final selected = selectedDays.contains(day);
                              return FilterChip(
                                label: Text(day),
                                selected: selected,
                                onSelected: (value) {
                                  setState(() {
                                    if (value) {
                                      selectedDays.add(day);
                                    } else {
                                      selectedDays.remove(day);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: (isSaving || !bleReady) ? null : addSchedule,
                              icon: isSaving
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.add_alarm),
                              label: const Text('Add Schedule'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Saved Schedules',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              if (isLoading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (schedules.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No schedules added yet'),
                  ),
                ),
              ...schedules.asMap().entries.map((entry) {
                final index = entry.key;
                final schedule = entry.value;

                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.schedule),
                    title: Text(
                      '${_relayLabel(schedule.relayNumber)} â€¢ ${schedule.action}',
                    ),
                    subtitle: Text(
                      '${schedule.time.format(context)}\n'
                      '${schedule.days.join(', ')}',
                    ),
                    isThreeLine: true,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Switch(
                          value: schedule.enabled,
                          onChanged: bleReady
                              ? (value) => toggleSchedule(schedule, value)
                              : null,
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.delete_outline,
                            color: bleReady ? Colors.redAccent : Colors.grey,
                          ),
                          onPressed: bleReady
                              ? () => deleteSchedule(schedule, index)
                              : null,
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    );
  }
}




