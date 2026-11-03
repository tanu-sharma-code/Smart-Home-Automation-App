
import 'dart:convert';
import 'dart:math';

import 'package:my_backend/database.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

void main() async {
  final database = AppDatabase();
  final random = Random.secure();

  String? demoOtp;
  String? pendingPhone;
  String? pendingAction;
  DateTime? otpExpiry;
  int failedAttempts = 0;

  String generateHomeId() {
    String homeId;

    do {
      homeId =
          'HOME${random.nextInt(1000000000).toString().padLeft(9, '0')}';
    } while (database.getOwnerPhone(homeId) != null);

    return homeId;
  }

  void clearOtp() {
    demoOtp = null;
    pendingPhone = null;
    pendingAction = null;
    otpExpiry = null;
    failedAttempts = 0;
  }

  Response jsonResponse(
    int status,
    Map<String, dynamic> data,
  ) {
    return Response(
      status,
      body: jsonEncode(data),
      headers: {'Content-Type': 'application/json'},
    );
  }

  Response generateOtp(String phone, String action) {
    pendingPhone = phone;
    pendingAction = action;
    demoOtp = (100000 + random.nextInt(900000)).toString();
    otpExpiry = DateTime.now().add(
      const Duration(minutes: 5),
    );
    failedAttempts = 0;

    print('----------------------------');
    print(action == 'login' ? 'OWNER LOGIN' : 'OWNER REGISTRATION');
    print('Phone Number: $phone');
    print('LOCAL TEST OTP: $demoOtp');
    print('OTP valid for 5 minutes');
    print('----------------------------');

    return jsonResponse(200, {
      'success': true,
      'message': 'Demo OTP generated. Check backend terminal.',
    });
  }

  final handler = const Pipeline().addHandler((request) async {
    if (request.method == 'GET' && request.url.path.isEmpty) {
      return Response.ok('Smart Home Backend is Running');
    }

    if (request.method == 'GET' && request.url.path == 'light') {
      return Response.ok('Light is ON');
    }

    // REGISTER - Send OTP
    if (request.method == 'POST' &&
        request.url.path == 'register') {
      try {
        final data = jsonDecode(await request.readAsString());

        if (data is! Map<String, dynamic>) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid request data',
          });
        }

        final phone = data['phone'];

        if (phone is! String ||
            !RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Enter a valid 10-digit phone number',
          });
        }

        if (database.getHomeIdByPhone(phone) != null) {
          return jsonResponse(409, {
            'success': false,
            'message': 'Phone already registered. Please log in.',
          });
        }

        return generateOtp(phone, 'register');
      } on FormatException {
        return jsonResponse(400, {
          'success': false,
          'message': 'Invalid JSON',
        });
      }
    }

    // LOGIN - Send OTP
    if (request.method == 'POST' &&
        request.url.path == 'send-otp') {
      try {
        final data = jsonDecode(await request.readAsString());

        if (data is! Map<String, dynamic>) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid request data',
          });
        }

        final phone = data['phone'];

        if (phone is! String ||
            !RegExp(r'^[0-9]{10}$').hasMatch(phone)) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Enter a valid 10-digit phone number',
          });
        }

        final homeId = database.getHomeIdByPhone(phone);

        if (homeId == null) {
          return jsonResponse(404, {
            'success': false,
            'message': 'Phone not registered. Please register first.',
          });
        }

        return generateOtp(phone, 'login');
      } on FormatException {
        return jsonResponse(400, {
          'success': false,
          'message': 'Invalid JSON',
        });
      }
    }

    // VERIFY OTP - REGISTER OR LOGIN
    if (request.method == 'POST' &&
        (request.url.path == 'verify-owner' ||
            request.url.path == 'verify-login')) {
      try {
        final data = jsonDecode(await request.readAsString());

        if (data is! Map<String, dynamic>) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid request data',
          });
        }

        final enteredOtp = data['otp'];

        if (enteredOtp is! String ||
            !RegExp(r'^[0-9]{6}$').hasMatch(enteredOtp)) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid OTP format',
          });
        }

        if (demoOtp == null ||
            pendingPhone == null ||
            pendingAction == null ||
            otpExpiry == null) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Please request an OTP first',
          });
        }

        final requestedAction =
            request.url.path == 'verify-login' ? 'login' : 'register';

        if (pendingAction != requestedAction) {
          return jsonResponse(400, {
            'success': false,
            'message': 'OTP requested for a different action',
          });
        }

        if (!DateTime.now().isBefore(otpExpiry!)) {
          clearOtp();
          return jsonResponse(400, {
            'success': false,
            'message': 'OTP expired',
          });
        }

        if (failedAttempts >= 5) {
          clearOtp();
          return jsonResponse(429, {
            'success': false,
            'message': 'Too many attempts. Request a new OTP.',
          });
        }

        if (enteredOtp != demoOtp) {
          failedAttempts++;

          if (failedAttempts >= 5) {
            clearOtp();
            return jsonResponse(429, {
              'success': false,
              'message': 'Too many attempts. Request a new OTP.',
            });
          }

          return jsonResponse(400, {
            'success': false,
            'message': 'Incorrect OTP',
          });
        }

        final phone = pendingPhone!;
        String homeId;

        if (requestedAction == 'login') {
          final existingHomeId = database.getHomeIdByPhone(phone);

          if (existingHomeId == null) {
            clearOtp();
            return jsonResponse(404, {
              'success': false,
              'message': 'Registered home not found',
            });
          }

          homeId = existingHomeId;
        } else {
          if (database.getHomeIdByPhone(phone) != null) {
            clearOtp();
            return jsonResponse(409, {
              'success': false,
              'message': 'Phone already registered. Please log in.',
            });
          }

          homeId = generateHomeId();
          database.registerOwner(homeId, phone);
        }

        clearOtp();

        print('----------------------------');
        print(requestedAction == 'login'
            ? 'OWNER LOGGED IN'
            : 'OWNER REGISTERED');
        print('Home ID: $homeId');
        print('Phone Number: $phone');
        print('----------------------------');

        return jsonResponse(200, {
          'success': true,
          'message': requestedAction == 'login'
              ? 'Login successful'
              : 'Owner registered successfully',
          'homeId': homeId,
          'phone': phone,
        });
      } on FormatException {
        return jsonResponse(400, {
          'success': false,
          'message': 'Invalid JSON',
        });
      }
    }

    return Response.notFound('Page not found');
  });

  final server = await io.serve(
    handler,
    '0.0.0.0',
    8080,
  );

  print(
    'Server running at '
    'http://${server.address.host}:${server.port}',
  );
  print('SQLite Database Initialized');
}
