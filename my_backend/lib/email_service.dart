
import 'dart:io';

import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

class EmailService {
  Future<void> sendOtp(String receiverEmail, String otp) async {
    // Read Gmail settings from environment variables
    final senderEmail = Platform.environment['SMTP_EMAIL'];
    final appPassword = Platform.environment['SMTP_APP_PASSWORD'];

    if (senderEmail == null ||
        senderEmail.isEmpty ||
        appPassword == null ||
        appPassword.isEmpty) {
      throw StateError('Gmail SMTP settings are missing');
    }

    // Connect to Gmail SMTP
    final smtpServer = gmail(senderEmail, appPassword);

    // Prepare the OTP email
    final message = Message()
      ..from = Address(senderEmail, 'Smart Home')
      ..recipients.add(receiverEmail)
      ..subject = 'Smart Home - Email Verification OTP'
      ..text = '''
Your Smart Home verification OTP is: $otp

This OTP is valid for 5 minutes.

Do not share this OTP with anyone.
''';

    // Send the email
    await send(message, smtpServer);
  }
}
