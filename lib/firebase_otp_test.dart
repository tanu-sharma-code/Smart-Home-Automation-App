
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class FirebaseOtpTestScreen extends StatefulWidget {
  const FirebaseOtpTestScreen({super.key});

  @override
  State<FirebaseOtpTestScreen> createState() =>
      _FirebaseOtpTestScreenState();
}

class _FirebaseOtpTestScreenState
    extends State<FirebaseOtpTestScreen> {
  final phoneController = TextEditingController();
  final otpController = TextEditingController();

  String? verificationId;
  bool loading = false;
  String message = '';

  @override
  void dispose() {
    phoneController.dispose();
    otpController.dispose();
    super.dispose();
  }

  Future<void> sendOtp() async {
    final phone = phoneController.text.trim();

    if (!RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
      setState(() => message = 'Enter a valid 10-digit number');
      return;
    }

    setState(() {
      loading = true;
      message = 'Requesting Firebase OTP...';
    });

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: '+91$phone',
        verificationCompleted: (credential) async {
          try {
            await FirebaseAuth.instance
                .signInWithCredential(credential);

            if (mounted) {
              setState(() => message = 'Firebase verified automatically!');
            }
          } on FirebaseAuthException catch (e) {
            if (mounted) {
              setState(() => message = e.message ?? e.code);
            }
          }
        },
        verificationFailed: (e) {
          if (!mounted) return;
          setState(() {
            loading = false;
            message = 'Firebase error: ${e.message ?? e.code}';
          });
        },
        codeSent: (id, resendToken) {
          if (!mounted) return;
          setState(() {
            verificationId = id;
            loading = false;
            message = 'Enter your Firebase test OTP';
          });
        },
        codeAutoRetrievalTimeout: (id) {
          verificationId = id;
          if (mounted) {
            setState(() => loading = false);
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          message = 'Error: $e';
        });
      }
    }
  }

  Future<void> verifyOtp() async {
    final id = verificationId;
    final otp = otpController.text.trim();

    if (id == null) {
      setState(() => message = 'First request an OTP');
      return;
    }

    if (!RegExp(r'^[0-9]{6}$').hasMatch(otp)) {
      setState(() => message = 'Enter a 6-digit OTP');
      return;
    }

    setState(() => loading = true);

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: id,
        smsCode: otp,
      );

      final result = await FirebaseAuth.instance
          .signInWithCredential(credential);

      if (!mounted) return;

      setState(() {
        message = result.user != null
            ? 'Firebase OTP verified successfully!'
            : 'Verification failed';
      });
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() => message = e.message ?? e.code);
      }
    } catch (e) {
      if (mounted) {
        setState(() => message = 'Error: $e');
      }
    } finally {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Firebase OTP Test')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: '10-digit test phone number',
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: loading ? null : sendOtp,
              child: const Text('Send OTP'),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: otpController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Firebase Test OTP',
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: loading ? null : verifyOtp,
              child: const Text('Verify OTP'),
            ),
            const SizedBox(height: 20),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
