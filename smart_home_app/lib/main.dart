
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

// Connect Android phone to laptop backend over local Wi-Fi/network.
String get baseUrl {
  if (Platform.isAndroid) {
    return 'http://192.168.1.26:8080';
  }
  return 'http://localhost:8080';
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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

    setState(() {
      isLoading = true;
    });

    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/$endpointForSend'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(
              isEmail ? {'email': email} : {'phone': phone},
            ),
          )
          .timeout(const Duration(seconds: 30));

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
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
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

    setState(() {
      isLoading = true;
    });

    try {
      final email = emailController.text.trim().toLowerCase();
      final phone = phoneController.text.trim();

      final requestBody = isEmail
          ? {'email': email, 'otp': otp}
          : {'phone': phone, 'otp': otp};

      final response = await http
          .post(
            Uri.parse('$baseUrl/$endpointForVerify'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(seconds: 15));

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

        if (token == null || token.isEmpty || role == null || role.isEmpty) {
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
      if (mounted) {
        setState(() {
          isLoading = false;
        });
      }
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
      prefixIcon: Icon(
        icon,
        color: const Color(0xFFD0D2F4),
      ),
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
          foregroundColor: selected
              ? Colors.white
              : const Color(0xFFC7C9E8),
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
                      isRegistering
                          ? 'Register Your Home'
                          : 'Welcome Back',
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

                    // Choose email or phone.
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
                                mainAxisAlignment:
                                    MainAxisAlignment.center,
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
                          isRegistering
                              ? 'Already registered?'
                              : 'New owner?',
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

class HomeScreen extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final isEmail = method == OtpMethod.email;

    return Scaffold(
      backgroundColor: const Color(0xFF080E28),
      appBar: AppBar(
        title: const Text('Smart Home'),
        backgroundColor: const Color(0xFF17143D),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.check_circle,
                color: Colors.greenAccent,
                size: 75,
              ),
              const SizedBox(height: 20),
              Text(
                registered
                    ? 'Registration Successful!'
                    : 'Login Successful!',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              Text(
                'Home ID: $homeId',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              Text(
                '${isEmail ? 'Email' : 'Phone'}: $identity',
                style: const TextStyle(
                  color: Color(0xFFC7C9E8),
                  fontSize: 16,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
