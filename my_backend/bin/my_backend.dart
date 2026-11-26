
import 'dart:convert';
import 'dart:math';

import 'package:my_backend/database.dart';
import 'package:my_backend/email_service.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

// ==========================================
// OTP DATA
// ==========================================

class PendingOtp {
  final String code;
  final String identity;
  final String action;
  final DateTime expiresAt;

  int failedAttempts = 0;

  PendingOtp({
    required this.code,
    required this.identity,
    required this.action,
    required this.expiresAt,
  });
}

// ==========================================
// LOGIN SESSION DATA
// ==========================================

class LoginSession {
  final String identity;
  final String homeId;
  final String role;
  final String method;
  final DateTime expiresAt;

  LoginSession({
    required this.identity,
    required this.homeId,
    required this.role,
    required this.method,
    required this.expiresAt,
  });
}

void main() async {
  final database = AppDatabase();
  final emailService = EmailService();
  final random = Random.secure();

  final phoneOtps = <String, PendingOtp>{};
  final emailOtps = <String, PendingOtp>{};
  final sessions = <String, LoginSession>{};

  // ==========================================
  // HOME ID GENERATOR
  // ==========================================

  String generateHomeId() {
    String homeId;

    do {
      homeId =
          'HOME${random.nextInt(1000000000).toString().padLeft(9, '0')}';
    } while (
        database.getOwnerPhone(homeId) != null ||
        database.emailHomeIdExists(homeId));

    return homeId;
  }

  // ==========================================
  // JSON RESPONSE
  // ==========================================

  Response jsonResponse(
    int status,
    Map<String, dynamic> data,
  ) {
    return Response(
      status,
      body: jsonEncode(data),
      headers: {
        'Content-Type': 'application/json',
      },
    );
  }

  // ==========================================
  // OTP HELPERS
  // ==========================================

  String generateCode() {
    return (100000 + random.nextInt(900000)).toString();
  }

  PendingOtp createOtp(
    String identity,
    String action,
  ) {
    return PendingOtp(
      code: generateCode(),
      identity: identity,
      action: action,
      expiresAt: DateTime.now().add(
        const Duration(minutes: 5),
      ),
    );
  }

  Response? checkOtp(
    PendingOtp? pending,
    String enteredOtp,
    String action,
    void Function() clear,
  ) {
    if (!RegExp(r'^[0-9]{6}$').hasMatch(enteredOtp)) {
      return jsonResponse(400, {
        'success': false,
        'message': 'Enter a valid 6-digit OTP',
      });
    }

    if (pending == null || pending.action != action) {
      return jsonResponse(400, {
        'success': false,
        'message': 'Please request an OTP first',
      });
    }

    if (!DateTime.now().isBefore(pending.expiresAt)) {
      clear();

      return jsonResponse(400, {
        'success': false,
        'message': 'OTP expired. Request a new OTP.',
      });
    }

    if (pending.failedAttempts >= 5) {
      clear();

      return jsonResponse(429, {
        'success': false,
        'message': 'Too many attempts. Request a new OTP.',
      });
    }

    if (pending.code != enteredOtp) {
      pending.failedAttempts++;

      if (pending.failedAttempts >= 5) {
        clear();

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

    return null;
  }

  // ==========================================
  // SECURE LOGIN TOKEN HELPERS
  // ==========================================

  String generateLoginToken() {
    final bytes = List<int>.generate(
      32,
      (_) => random.nextInt(256),
    );

    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  String createLoginSession({
    required String identity,
    required String homeId,
    required String role,
    required String method,
  }) {
    final token = generateLoginToken();

    sessions[token] = LoginSession(
      identity: identity,
      homeId: homeId,
      role: role,
      method: method,
      expiresAt: DateTime.now().add(
        const Duration(hours: 24),
      ),
    );

    return token;
  }

  LoginSession? getLoginSession(Request request) {
    final authorization = request.headers['authorization'];

    if (authorization == null ||
        !authorization.startsWith('Bearer ')) {
      return null;
    }

    final token = authorization.substring(7).trim();
    final session = sessions[token];

    if (session == null) {
      return null;
    }

    if (!DateTime.now().isBefore(session.expiresAt)) {
      sessions.remove(token);
      return null;
    }

    return session;
  }

  // ==========================================
  // EMAIL MASTER VERIFICATION
  // ==========================================

  bool isValidEmailMaster(LoginSession session) {
    return session.method == 'email' &&
        session.role == 'MASTER' &&
        database.getHomeIdByEmail(session.identity) ==
            session.homeId;
  }
  // ==========================================
// DEVICE ACCESS VERIFICATION
// ==========================================

bool canManageDevices(LoginSession session) {
  final isPhoneOwner =
      session.method == 'phone' &&
      session.role == 'PHONE_OWNER' &&
      database.getHomeIdByPhone(session.identity) ==
          session.homeId;

  return isPhoneOwner || isValidEmailMaster(session);
}

  // ==========================================
  // REQUEST HELPERS
  // ==========================================

  Future<Map<String, dynamic>?> readJson(
    Request request,
  ) async {
    try {
      final decoded = jsonDecode(
        await request.readAsString(),
      );

      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {
      // Invalid JSON is handled by the caller.
    }

    return null;
  }

  bool validPhone(String phone) {
    return RegExp(r'^[0-9]{10}$').hasMatch(phone);
  }

  bool validEmail(String email) {
    return RegExp(
      r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
    ).hasMatch(email);
  }

  // ==========================================
  // BACKEND ROUTES
  // ==========================================

  final handler = const Pipeline().addHandler(
    (request) async {
      final path = request.url.path;
      final method = request.method;

      // ======================================
      // BACKEND STATUS
      // ======================================

      if (method == 'GET' && path.isEmpty) {
        return Response.ok(
          'Smart Home Backend is Running',
        );
      }

      if (method == 'GET' && path == 'light') {
        return Response.ok('Light is ON');
      }

      // ======================================
      // PHONE REGISTRATION / LOGIN
      // ======================================

      if (method == 'POST' &&
          (path == 'register' || path == 'send-otp')) {
        final data = await readJson(request);

        if (data == null) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid JSON',
          });
        }

        final phone = data['phone'];

        if (phone is! String || !validPhone(phone)) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Enter a valid 10-digit phone number',
          });
        }

        final action =
            path == 'register' ? 'register' : 'login';

        final existingHome =
            database.getHomeIdByPhone(phone);

        if (action == 'register' &&
            existingHome != null) {
          return jsonResponse(409, {
            'success': false,
            'message':
                'Phone already registered. Please log in.',
          });
        }

        if (action == 'login' &&
            existingHome == null) {
          return jsonResponse(404, {
            'success': false,
            'message':
                'Phone not registered. Please register first.',
          });
        }

        final pending = createOtp(phone, action);

        phoneOtps['$action:$phone'] = pending;

        print('----------------------------');
        print('PHONE ${action.toUpperCase()}');
        print('Phone Number: $phone');
        print('LOCAL TEST OTP: ${pending.code}');
        print('OTP valid for 5 minutes');
        print('----------------------------');

        return jsonResponse(200, {
          'success': true,
          'message':
              'Demo OTP generated. Check backend terminal.',
        });
      }

      // ======================================
      // PHONE OTP VERIFICATION
      // ======================================

      if (method == 'POST' &&
          (path == 'verify-owner' ||
              path == 'verify-login')) {
        final data = await readJson(request);

        if (data == null ||
            data['otp'] is! String) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid OTP request',
          });
        }

        final action = path == 'verify-owner'
            ? 'register'
            : 'login';

        final enteredOtp = data['otp'] as String;
        final suppliedPhone = data['phone'];

        final matching = phoneOtps.entries.where(
          (entry) {
            return entry.value.action == action &&
                (suppliedPhone == null ||
                    suppliedPhone ==
                        entry.value.identity);
          },
        ).toList();

        if (matching.length != 1) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Please request OTP again',
          });
        }

        final entry = matching.single;
        final pending = entry.value;

        final error = checkOtp(
          pending,
          enteredOtp,
          action,
          () => phoneOtps.remove(entry.key),
        );

        if (error != null) {
          return error;
        }

        final phone = pending.identity;
        String homeId;

        if (action == 'login') {
          final existing =
              database.getHomeIdByPhone(phone);

          if (existing == null) {
            phoneOtps.remove(entry.key);

            return jsonResponse(404, {
              'success': false,
              'message':
                  'Registered home not found',
            });
          }

          homeId = existing;
        } else {
          if (database.getHomeIdByPhone(phone) !=
              null) {
            phoneOtps.remove(entry.key);

            return jsonResponse(409, {
              'success': false,
              'message':
                  'Phone already registered. Please log in.',
            });
          }

          homeId = generateHomeId();

          database.registerOwner(
            homeId,
            phone,
          );
        }

        phoneOtps.remove(entry.key);

        final token = createLoginSession(
          identity: phone,
          homeId: homeId,
          role: 'PHONE_OWNER',
          method: 'phone',
        );

        print(
          'PHONE ${action.toUpperCase()} SUCCESS: $homeId',
        );

        return jsonResponse(200, {
          'success': true,
          'message': action == 'login'
              ? 'Login successful'
              : 'Owner registered successfully',
          'homeId': homeId,
          'phone': phone,
          'role': 'PHONE_OWNER',
          'token': token,
        });
      }

      // ======================================
      // EMAIL REGISTRATION / LOGIN
      // ======================================

      if (method == 'POST' &&
          (path == 'email-register' ||
              path == 'email-login')) {
        final data = await readJson(request);

        if (data == null ||
            data['email'] is! String) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Enter a valid email address',
          });
        }

        final email =
            (data['email'] as String)
                .trim()
                .toLowerCase();

        if (!validEmail(email)) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Enter a valid email address',
          });
        }

        final action =
            path == 'email-register'
                ? 'register'
                : 'login';

        final existingHome =
            database.getHomeIdByEmail(email);

        if (action == 'register' &&
            existingHome != null) {
          return jsonResponse(409, {
            'success': false,
            'message':
                'Email already registered. Please log in.',
          });
        }

        if (action == 'login' &&
            existingHome == null) {
          return jsonResponse(404, {
            'success': false,
            'message':
                'Email not registered. Please register first.',
          });
        }

        final pending = createOtp(
          email,
          action,
        );

        final otpKey = '$action:$email';

        try {
          await emailService.sendOtp(
            email,
            pending.code,
          );
        } catch (error) {
          print(
            'Email sending failed: ${error.runtimeType}',
          );

          return jsonResponse(502, {
            'success': false,
            'message':
                'Could not send email OTP. Check Gmail SMTP setup.',
          });
        }

        emailOtps[otpKey] = pending;

        print('----------------------------');
        print('EMAIL ${action.toUpperCase()}');
        print('Email OTP sent to: $email');
        print('OTP valid for 5 minutes');
        print('----------------------------');

        return jsonResponse(200, {
          'success': true,
          'message':
              'OTP sent to your email address',
        });
      }

      // ======================================
      // EMAIL OTP VERIFICATION + MASTER TOKEN
      // ======================================

      if (method == 'POST' &&
          (path == 'verify-email-register' ||
              path == 'verify-email-login')) {
        final data = await readJson(request);

        if (data == null ||
            data['email'] is! String ||
            data['otp'] is! String) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Email and OTP are required',
          });
        }

        final email =
            (data['email'] as String)
                .trim()
                .toLowerCase();

        final enteredOtp =
            data['otp'] as String;

        if (!validEmail(email)) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Invalid email address',
          });
        }

        final action =
            path == 'verify-email-register'
                ? 'register'
                : 'login';

        final otpKey = '$action:$email';
        final pending = emailOtps[otpKey];

        final error = checkOtp(
          pending,
          enteredOtp,
          action,
          () => emailOtps.remove(otpKey),
        );

        if (error != null) {
          return error;
        }

        String homeId;

        if (action == 'login') {
          final existing =
              database.getHomeIdByEmail(email);

          if (existing == null) {
            emailOtps.remove(otpKey);

            return jsonResponse(404, {
              'success': false,
              'message':
                  'Registered email not found',
            });
          }

          homeId = existing;
        } else {
          if (database.getHomeIdByEmail(email) !=
              null) {
            emailOtps.remove(otpKey);

            return jsonResponse(409, {
              'success': false,
              'message':
                  'Email already registered',
            });
          }

          homeId = generateHomeId();

          database.registerEmailOwner(
            email,
            homeId,
          );
        }

        final masterRegistered =
            database.registerMaster(email);

        emailOtps.remove(otpKey);

        if (!masterRegistered) {
          return jsonResponse(409, {
            'success': false,
            'message':
                'Could not assign MASTER role for this home.',
          });
        }

        final token = createLoginSession(
          identity: email,
          homeId: homeId,
          role: 'MASTER',
          method: 'email',
        );

        print('----------------------------');
        print('EMAIL ${action.toUpperCase()} SUCCESS');
        print('Email: $email');
        print('Home ID: $homeId');
        print('Role: MASTER');
        print('Login session created');
        print('----------------------------');

        return jsonResponse(200, {
          'success': true,
          'message': action == 'login'
              ? 'Email login successful'
              : 'Email registration successful',
          'homeId': homeId,
          'email': email,
          'role': 'MASTER',
          'token': token,
          'expiresIn': 86400,
        });
      }

      // ======================================
      // MASTER INVITES FAMILY MEMBER
      // ======================================

      if (method == 'POST' &&
          path == 'invite-family') {
        final session =
            getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message':
                'Please login first',
          });
        }

        if (session.role != 'MASTER' ||
            session.method != 'email') {
          return jsonResponse(403, {
            'success': false,
            'message':
                'Only MASTER can invite family members',
          });
        }

        final data = await readJson(request);

        if (data == null ||
            data['email'] is! String) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Family email is required',
          });
        }

        final familyEmail =
            (data['email'] as String)
                .trim()
                .toLowerCase();

        if (!validEmail(familyEmail)) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Enter a valid family email',
          });
        }

        if (database.getHomeIdByEmail(
              session.identity,
            ) !=
            session.homeId) {
          return jsonResponse(403, {
            'success': false,
            'message':
                'MASTER home verification failed',
          });
        }

        final invited =
            database.inviteFamilyMember(
          session.identity,
          familyEmail,
        );

        if (!invited) {
          return jsonResponse(409, {
            'success': false,
            'message':
                'Invitation could not be created. Email may already be registered or invited.',
          });
        }

        print('----------------------------');
        print('FAMILY INVITATION CREATED');
        print('MASTER: ${session.identity}');
        print('FAMILY: $familyEmail');
        print('Home ID: ${session.homeId}');
        print('Status: PENDING');
        print('----------------------------');

        return jsonResponse(200, {
          'success': true,
          'message':
              'Family invitation created successfully',
          'familyEmail': familyEmail,
          'homeId': session.homeId,
          'role': 'FAMILY',
          'status': 'PENDING',
        });
      }

      // ======================================
      // DEVICE APIs - EMAIL MASTER ONLY
      // ======================================

      // --------------------------------------
      // ADD DEVICE
      // POST /devices
      // --------------------------------------

      if (method == 'POST' &&
          path == 'devices') {
        final session =
            getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message': 'Please login first',
          });
        }

         if (!canManageDevices(session)) {
          return jsonResponse(403, {
            'success': false,
            'message':
                
    'Only the registered home owner can manage devices',
          });
        }

        final data = await readJson(request);

        if (data == null) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid JSON',
          });
        }

        // Support both name and device_name.
        final rawName =
            data['name'] ?? data['device_name'];

        // Support both mac and MAC.
        final rawMac =
            data['mac'] ?? data['MAC'];

        final rawType = data['type'];
        final rawAddress = data['address'];

        if (rawName is! String ||
            rawType is! String) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Device name and type are required',
          });
        }

        final name = rawName.trim();
        final type = rawType.trim();

        if (name.isEmpty || type.isEmpty) {
          return jsonResponse(400, {
            'success': false,
            'message':
                'Device name and type cannot be empty',
          });
        }

        if (rawMac != null && rawMac is! String) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid MAC address',
          });
        }

        if (rawAddress != null &&
            rawAddress is! String) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid device address',
          });
        }

        // Relay validation.
        int relay = 2;
        final relayValue = data['relay'];

        if (relayValue is int) {
          relay = relayValue;
        } else if (relayValue is String) {
          final parsedRelay =
              int.tryParse(relayValue);

          if (parsedRelay == null) {
            return jsonResponse(400, {
              'success': false,
              'message': 'Invalid relay value',
            });
          }

          relay = parsedRelay;
        } else if (relayValue != null) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid relay value',
          });
        }

        if (relay < 0 || relay > 255) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Relay value must be between 0 and 255',
          });
        }

        // Connected validation.
        bool connected = false;
        final connectedValue = data['connected'];

        if (connectedValue is bool) {
          connected = connectedValue;
        } else if (connectedValue is String) {
          final value =
              connectedValue.toLowerCase();

          if (value == 'true') {
            connected = true;
          } else if (value == 'false') {
            connected = false;
          } else {
            return jsonResponse(400, {
              'success': false,
              'message': 'Invalid connected value',
            });
          }
        } else if (connectedValue != null) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid connected value',
          });
        }

        // Check if MAC is already registered
        final cleanMac = (rawMac as String?)?.trim();
        if (cleanMac != null && cleanMac.isNotEmpty) {
          final registeredHomeId = database.getHomeIdByMac(cleanMac);
          if (registeredHomeId != null) {
            if (registeredHomeId == session.homeId) {
              return jsonResponse(409, {
                'success': false,
                'message': 'This device has already been added to your home.',
              });
            } else {
              return jsonResponse(409, {
                'success': false,
                'message': 'This device is already registered by another phone number / account.',
              });
            }
          }
        }

        // Server generates unique device ID.
        final deviceId =
            'DEV${generateLoginToken()}';

        // Home ID always comes from login session.
        database.addDevice(
  deviceId: deviceId,
  homeId: session.homeId,
  name: name,
  type: type,
  mac: (rawMac as String?)?.trim(),
  address: (rawAddress as String?)?.trim(),
  relay: relay,
  connected: connected,
  roomName: data['roomName'] is String
      ? data['roomName']
      : '',
  relay1Name: data['relay1Name'] is String
      ? data['relay1Name']
      : 'Relay 1',
  relay2Name: data['relay2Name'] is String
      ? data['relay2Name']
      : 'Relay 2',
  relay1State: data['relay1State'] == true,
  relay2State: data['relay2State'] == true,
);

        return jsonResponse(201, {
          'success': true,
          'message': 'Device added successfully',
          'device': {
            'deviceId': deviceId,
            'name': name,
            'type': type,
            'mac': (rawMac as String?)?.trim(),
            'address': (rawAddress as String?)?.trim(),
            'relay': relay,
            'connected': connected,
            'roomName': data['roomName'] is String
                ? data['roomName']
                : '',
            'relay1Name': data['relay1Name'] is String
                ? data['relay1Name']
                : 'Relay 1',
            'relay2Name': data['relay2Name'] is String
                ? data['relay2Name']
                : 'Relay 2',
            'relay1State': data['relay1State'] == true,
            'relay2State': data['relay2State'] == true,
          },
        });
      }

      // --------------------------------------
      // CHECK MAC OWNERSHIP
      // GET /devices/check-mac?mac=...
      // --------------------------------------

      if (method == 'GET' &&
          request.url.pathSegments.length == 2 &&
          request.url.pathSegments[0] == 'devices' &&
          request.url.pathSegments[1] == 'check-mac') {
        final session = getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message': 'Please login first',
          });
        }

        final mac = request.url.queryParameters['mac']?.trim();
        if (mac == null || mac.isEmpty) {
          return jsonResponse(400, {
            'success': false,
            'message': 'MAC address query parameter is required',
          });
        }

        final registeredHome = database.getHomeIdByMac(mac);
        final isTakenByOther = registeredHome != null && registeredHome != session.homeId;

        return jsonResponse(200, {
          'success': true,
          'mac': mac,
          'isRegistered': registeredHome != null,
          'isOwnedByYou': registeredHome == session.homeId,
          'isTakenByOther': isTakenByOther,
        });
      }

      // --------------------------------------
      // GET ALL DEVICES
      // GET /devices
      // --------------------------------------

      if (method == 'GET' &&
          path == 'devices') {
        final session =
            getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message': 'Please login first',
          });
        }

       if (!canManageDevices(session)) {
          return jsonResponse(403, {
            'success': false,
            'message':
    'Only the registered home owner can view devices',
          });
        }

        final databaseDevices =
            database.getDevicesByHome(session.homeId);

        final devices = databaseDevices.map(
          (device) {
            return {
              'deviceId': device['device_id'],
              'name': device['name'],
              'type': device['type'],
              'mac': device['mac'],
              'address': device['address'],
              'relay': device['relay'],
              'connected': device['connected'] == 1,
              'roomName': device['room_name'],
              'relay1Name': device['relay1_name'],
              'relay2Name': device['relay2_name'],
              'relay3Name': device['relay3_name'] ?? 'Relay 3',
              'relay4Name': device['relay4_name'] ?? 'Relay 4',
              'relay1State': device['relay1_state'] == 1,
              'relay2State': device['relay2_state'] == 1,
              'relay3State': (device['relay3_state'] ?? 0) == 1,
              'relay4State': (device['relay4_state'] ?? 0) == 1,
              'createdAt': device['created_at'],
            };
          },
        ).toList();

        return jsonResponse(200, {
          'success': true,
          'devices': devices,
        });
      }

      // --------------------------------------


      // --------------------------------------
      // UPDATE DEVICE
      // PUT /devices/{deviceId}
      // --------------------------------------

      if (method == 'PUT' &&
          request.url.pathSegments.length == 2 &&
          request.url.pathSegments[0] == 'devices') {
        final session = getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message': 'Please login first',
          });
        }

        if (!canManageDevices(session)) {
          return jsonResponse(403, {
            'success': false,
            'message': 'Only the registered home owner can update devices',
          });
        }

        final deviceId = request.url.pathSegments[1];

        if (deviceId.isEmpty) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Device ID is required',
          });
        }

        final data = jsonDecode(await request.readAsString());

        if (data is! Map<String, dynamic> ||
            data['name'] is! String ||
            data['roomName'] is! String ||
            data['relay1Name'] is! String ||
            data['relay2Name'] is! String ||
            data['relay1State'] is! bool ||
            data['relay2State'] is! bool) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Invalid device update data',
          });
        }

        final relayCount = data['relay'] is int
            ? (data['relay'] as int)
            : (int.tryParse(data['relay']?.toString() ?? '2') ?? 2);

        final updated = database.updateDevice(
          deviceId: deviceId,
          homeId: session.homeId,
          name: data['name'],
          roomName: data['roomName'],
          relay: relayCount,
          relay1Name: data['relay1Name'],
          relay2Name: data['relay2Name'],
          relay3Name: data['relay3Name']?.toString() ?? 'Relay 3',
          relay4Name: data['relay4Name']?.toString() ?? 'Relay 4',
          relay1State: data['relay1State'] == true,
          relay2State: data['relay2State'] == true,
          relay3State: data['relay3State'] == true,
          relay4State: data['relay4State'] == true,
        );

        if (!updated) {
          return jsonResponse(404, {
            'success': false,
            'message': 'Device not found in your home',
          });
        }

        return jsonResponse(200, {
          'success': true,
          'message': 'Device updated successfully',
        });
      }

      // DELETE DEVICE
      // DELETE /devices/{deviceId}
      // --------------------------------------

      if (method == 'DELETE' &&
          request.url.pathSegments.length == 2 &&
          request.url.pathSegments[0] == 'devices') {
        final session =
            getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message': 'Please login first',
          });
        }

        if (!canManageDevices(session)) {
          return jsonResponse(403, {
            'success': false,
           'message':
    'Only the registered home owner can delete devices',
          });
        }

        final deviceId =
            request.url.pathSegments[1];

        if (deviceId.isEmpty) {
          return jsonResponse(400, {
            'success': false,
            'message': 'Device ID is required',
          });
        }

        // Delete only if device belongs to this home.
        final deleted = database.deleteDevice(
          deviceId,
          session.homeId,
        );

        if (!deleted) {
          return jsonResponse(404, {
            'success': false,
            'message':
                'Device not found in your home',
          });
        }

        print('----------------------------');
        print('DEVICE DELETED');
        print('Device ID: $deviceId');
        print('Home ID: ${session.homeId}');
        print('----------------------------');

        return jsonResponse(200, {
          'success': true,
          'message': 'Device deleted successfully',
        });
      }

      // ======================================
      // CHECK CURRENT LOGIN SESSION
      // ======================================

      if (method == 'GET' &&
          path == 'me') {
        final session =
            getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message':
                'Login required or session expired',
          });
        }

        return jsonResponse(200, {
          'success': true,
          'identity': session.identity,
          'homeId': session.homeId,
          'role': session.role,
          'method': session.method,
        });
      }

      // ======================================
      // LOGOUT
      // ======================================

      if (method == 'POST' &&
          path == 'logout') {
        final authorization =
            request.headers['authorization'];

        if (authorization == null ||
            !authorization.startsWith('Bearer ')) {
          return jsonResponse(401, {
            'success': false,
            'message':
                'Login token required',
          });
        }

        final token =
            authorization.substring(7).trim();

        final session =
            getLoginSession(request);

        if (session == null) {
          return jsonResponse(401, {
            'success': false,
            'message':
                'Invalid or expired session',
          });
        }

        sessions.remove(token);

        return jsonResponse(200, {
          'success': true,
          'message':
              'Logged out successfully',
        });
      }

      return Response.notFound(
        'Page not found',
      );
    },
  );

  final server = await io.serve(
    handler,
    '0.0.0.0',
    8081,
  );

  print(
    'Server running at '
    'http://${server.address.host}:${server.port}',
  );

  print('SQLite Database Initialized');
}
