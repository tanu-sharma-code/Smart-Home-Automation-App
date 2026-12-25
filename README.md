# 🏠 Smart Home Automation System

A robust, full-stack Smart Home Automation platform consisting of a **cross-platform Flutter Mobile Application** (Android & iOS) and an integrated **Dart Shelf REST API Backend** powered by a persistent **SQLite Database** and **SMTP Email Service**.

The system enables secure authentication (Email & Phone OTP), multi-protocol device discovery (Bluetooth Low Energy, Bluetooth Classic, and LAN Wi-Fi socket probing), centralized device management, multi-room categorization, dynamic relay switching, BLE-confirmed per-relay scheduling, family member access with admin OTP verification, and multi-tier local and cloud data persistence.

> [!NOTE]
> **Latest Architecture Updates (Dec 2026)**
> - **Cloud VPS Backend (`hcm_ble_server`)**: All app API calls now target the FastAPI + PostgreSQL VPS backend via `API_BASE_URL` (default `https://ble.216.48.181.54.nip.io`). Local `familyBackendUrl` (`http://127.0.0.1:8081`) has been removed.
> - **Owner Name & Profile Page**: Registration captures the owner's full name (`owner_name`), persisted in `homes` and `SharedPreferences` (`auth_name`). `ProfilePage` displays account details, Home ID, login method, and family management for `PHONE_OWNER`.
> - **Family Member Access (Admin OTP Flow)**: Home owners (`PHONE_OWNER`) add family members via `AddMemberPage` using a 2-step **admin OTP verification** (`POST /api/v1/family/members/request-otp` → `POST /api/v1/family/members`), sending the OTP to the *admin's* phone (not each member). Active family members sign in directly with phone + password via `FamilyAccessPage` (`POST /api/v1/family/login`, no OTP required) and can view/control home devices.
> - **BLE-First Per-Relay Scheduling**: `SchedulePage` is gated on live BLE connection (`isConnected && bleWriteCharacteristic != null`) alongside the relay buttons in `DeviceDetailsPage`. Schedules use a compact, newline-terminated JSON protocol with automatic UTC epoch + timezone sync (`ts`), upsert (`sa`), toggle (`st`), delete (`sd`), and device confirmation ACKs (`ack`). **Schedules are only saved/updated/deleted on the VPS server after the BLE device confirms `ok: 1`.** See **[BLE_JSON_PROTOCOL.txt](BLE_JSON_PROTOCOL.txt)** for the full specification.
> - **App Polish**: Portrait orientation locked across Flutter, Android, and iOS; custom launcher icons generated via `flutter_launcher_icons` from `assets/icons/tib_logo.png`.

---

## 📑 Table of Contents

- [System Architecture](#-system-architecture)
- [Project Directory Structure](#-project-directory-structure)
- [Detailed Component Breakdown](#-detailed-component-breakdown)
  - [1. Flutter Mobile Client (`lib/`)](#1-flutter-mobile-client-lib)
  - [2. Dart Shelf Backend Server (`my_backend/`)](#2-dart-shelf-backend-server-my_backend)
- [End-to-End Operational Flows](#-end-to-end-operational-flows)
  - [A. Authentication & Session Flow](#a-authentication--session-flow)
  - [B. Hardware Discovery & Pairing Flow](#b-hardware-discovery--pairing-flow)
  - [C. Device Management & Sync Flow](#c-device-management--sync-flow)
  - [D. Device Control & Relay Switching Flow](#d-device-control--relay-switching-flow)
- [Function-by-Function Reference](#-function-by-function-reference)
  - [Flutter Client (`lib/main.dart`)](#flutter-client-libmaindart)
  - [Backend Server (`my_backend/bin/my_backend.dart`)](#backend-server-my_backendbinmy_backenddart)
  - [Database Operations (`my_backend/lib/database.dart`)](#database-operations-my_backendlibdatabasedart)
- [Backend REST API Specification](#-backend-rest-api-specification)
- [Database Schema (SQLite)](#-database-schema-sqlite)
- [Getting Started & Setup Guide](#-getting-started--setup-guide)

---

## 🏗 System Architecture

```text
┌────────────────────────────────────────────────────────────────────────┐
│                        FLUTTER CLIENT APPLICATION                     │
│                                                                        │
│   ┌────────────────────┐   ┌───────────────────┐   ┌───────────────┐   │
│   │    LoginScreen     │   │    HomeScreen     │   │ ConfigurePage │   │
│   │ Email / Phone OTP  │   │  Device Inventory │   │ BLE/BTC/Wi-Fi │   │
│   └─────────┬──────────┘   └─────────┬─────────┘   └───────┬───────┘   │
│             │                        │                     │           │
│             ▼                        ▼                     ▼           │
│     [ SharedPreferences ]    [ 5s Polling Timer ]   [ Hardware Protocols ]
│     [ UserJsonStorage   ]    [  Device Details  ]   • BLE (GATT)       │
│     [ MediaStore Export ]    [  Relay Toggles   ]   • Bluetooth Classic│
│                                                     • LAN TCP Probing  │
└───────────────────────────────┬────────────────────────────────────────┘
                                │ HTTP REST (Bearer Token)
                                ▼
┌────────────────────────────────────────────────────────────────────────┐
│                        DART SHELF BACKEND (Port 8080)                  │
│                                                                        │
│   ┌────────────────────┐   ┌───────────────────┐   ┌───────────────┐   │
│   │    Router & Auth   │   │  Session Manager  │   │ Email Service │   │
│   │ Pipeline & Filters │   │ 24h Bearer Tokens │   │  SMTP / Gmail │   │
│   └─────────┬──────────┘   └─────────┬─────────┘   └───────┬───────┘   │
│             │                        │                     │           │
│             └────────────────────────┼─────────────────────┘           │
│                                      ▼                                 │
│                         ┌────────────────────────┐                     │
│                         │   SQLite (smart_home)  │                     │
│                         │ Homes | Users | Devices│                     │
│                         └────────────────────────┘                     │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 📂 Project Directory Structure

```text
Home_Automation_App/
│
├── lib/                                      # Flutter client code
│   ├── main.dart                             # Complete UI, State, Ble/Classic/WiFi scan & APIs
│   ├── home_page.dart                        # Standalone Home page fallback template
│   ├── api_service.dart                      # Lightweight HTTP client test utility
│   ├── firebase_otp_test.dart                # Experimental Firebase Phone Auth module
│   └── main_backup_before_ios.dart           # Pre-iOS compatibility codebase backup
│
├── my_backend/                               # Standalone Dart backend service
│   ├── bin/
│   │   ├── my_backend.dart                   # Shelf HTTP server, routes, and OTP/session logic
│   │   └── my_backend_backup.dart            # Backup configuration of backend
│   ├── lib/
│   │   ├── database.dart                     # SQLite interface (AppDatabase class)
│   │   ├── email_service.dart                # SMTP email dispatcher for OTP verification
│   │   └── my_backend.dart                   # Backend export library
│   ├── check_database.dart                   # Utility script to inspect SQLite contents
│   ├── smart_home.db                         # Active SQLite database file
│   └── pubspec.yaml                          # Backend dependencies (shelf, sqlite3, mailer)
│
├── android/                                  # Android native project files & manifests
├── ios/                                      # iOS native project files & permissions
├── pubspec.yaml                              # Flutter dependencies & app metadata
└── README.md                                 # Documentation
```

---

## 🔍 Detailed Component Breakdown

### 1. Flutter Mobile Client (`lib/`)

The mobile application is built using Flutter with Material 3 styling on a dark gradient palette (`#080E28`, `#17143D`, `#452078`).

- **Entry Point (`main()`)**:
  - Initializes Flutter bindings (`WidgetsFlutterBinding.ensureInitialized()`).
  - Sets up Android MediaStore configuration (`MediaStore.appFolder = 'SmartHome'`) for public backup export.
  - Launches `SmartHomeApp`.

- **Authentication (`LoginScreen`)**:
  - Toggles between **Email OTP** and **Phone OTP**.
  - Supports both **Registration** (creates a new home with unique `HOME...` ID) and **Login** (retrieves existing home).
  - Handles real-time verification and navigates to `HomeScreen` upon receiving an authentication token and home identifier.

- **Dashboard & Inventory (`HomeScreen`)**:
  - Lists configured devices for the authenticated home.
  - Provides a **5-second periodic synchronization timer** that queries the backend (`GET /devices`) to update relay status and configuration without manual reload.
  - Offers swipeable/clickable device cards to enter device details or delete devices.

- **Device Pairing & Hardware Scanning (`ConfigurePage`)**:
  - **Bluetooth Low Energy (BLE)** via `flutter_blue_plus`: Scans for nearby advertising peripherals, establishes GATT connections, and discovers exposed GATT services.
  - **Bluetooth Classic (RFCOMM)** via `flutter_classic_bluetooth`: Android-only RFCOMM scanning and connection with fallback from insecure to secure socket connection.
  - **Wi-Fi Subnet Scanner**: Detects local interface IP (e.g. `192.168.1.X`), generates a target list across the subnet (`.1` through `.254`), and probes common IoT ports (`80`, `443`, `8080`, `8000`, `5000`, `1883`, `8883`, `554`, `22`, `23`, `445`, `1400`, `3000`) in parallel batches of 20 hosts.

- **Device Management & Control (`DeviceDetailsPage`)**:
  - Displays hardware metadata (MAC / IP address, connection protocol, room allocation).
  - Allows in-place editing of device name and assigned room name.
  - Controls two independent relays (**Relay 1** and **Relay 2**):
    - Toggles states (ON / OFF).
    - Customizes relay display names (e.g., "Ceiling Light", "Air Conditioner").
    - Synchronizes changes to both local persistent storage and the backend database.

- **Multi-Tier Persistence (`UserJsonStorage` & SharedPreferences)**:
  - **Tier 1 (Internal State Cache)**: Saved as a JSON string in `SharedPreferences` under `smart_home_devices_<homeId>`.
  - **Tier 2 (App Support JSON)**: Saved to app-private directory via `getApplicationSupportDirectory()` as `hm_<phone>_auto.json`.
  - **Tier 3 (Public Android Export)**: Writes `hm_<phone>.json` to the public `Downloads/SmartHome/` folder using `media_store_plus`.
  - **Tier 4 (Central Cloud/Server)**: Synchronized with the SQLite backend via REST API calls.

---

### 2. Dart Shelf Backend Server (`my_backend/`)

A lightweight, high-performance Dart HTTP server built on the `shelf` and `shelf_io` packages.

- **HTTP Server (`bin/my_backend.dart`)**:
  - Binds to `0.0.0.0:8080`.
  - Implements custom REST endpoints for authentication, device management, and family member invitations.
  - Employs an in-memory session manager with secure 256-bit cryptographically random tokens (`createLoginSession`).
  - Limits failed OTP verification attempts (max 5 attempts, 5-minute expiration).

- **Database Engine (`lib/database.dart`)**:
  - Direct integration with native SQLite via `sqlite3`.
  - Automatic migration check (`_addMissingDeviceColumns()`) that ensures backwards compatibility with existing database files.
  - Enforces relational consistency:
    - Unique index `one_master_per_home` ensuring exactly one `MASTER` user per home.
    - Foreign home association on devices (`devices_by_home` index).

- **Email Dispatcher (`lib/email_service.dart`)**:
  - Integrates with `mailer` using Gmail SMTP credentials.
  - Dispatches formatted HTML/text emails containing 6-digit one-time passcodes to verify email ownership.

---

## 🔄 End-to-End Operational Flows

### A. Authentication & Session Flow

```mermaid
sequenceDiagram
    autonumber
    actor User as Mobile App User
    participant App as Flutter (LoginScreen)
    participant Server as Dart Shelf Backend
    participant DB as SQLite DB
    participant Mail as SMTP Service (Gmail)

    User->>App: Choose Email/Phone & Enter ID
    App->>Server: POST /email-register OR /register
    alt Email Method
        Server->>Mail: Send 6-digit OTP
        Mail-->>User: OTP email delivered
    else Phone Method
        Server-->>Server: Log OTP to console (Demo mode)
    end
    Server-->>App: {success: true, message: "OTP sent"}

    User->>App: Input 6-digit OTP
    App->>Server: POST /verify-email-register OR /verify-owner
    Server->>Server: Validate OTP code & expiration (5 min)
    Server->>DB: Check / Register Home and User
    Server->>Server: Generate 256-bit Bearer Token (24h validity)
    Server-->>App: {homeId, token, role, identity}
    App->>App: Store credentials & Navigate to HomeScreen
```

### B. Hardware Discovery & Pairing Flow

```mermaid
flowchart TD
    Start([Open ConfigurePage]) --> SelectType{Select Connection Type}

    SelectType -->|Bluetooth BLE| BLE[Request BLE Permissions]
    BLE --> BLEScan[Start FlutterBluePlus scan for 10s]
    BLEScan --> BLEFilter[Filter devices starting with 'HCM_']
    BLEFilter --> BLEList[Display advertising HCM_ devices & RSSI]
    BLEList --> BLEConnect[Tap device -> Connect & Discover GATT services]
    BLEConnect --> Handshake[Listen for Device Handshake JSON]
    Handshake --> ParseJSON["Parse { MAC: <MAC>, Relay: N }"]
    ParseJSON --> DynRelay[Dynamically set Relay Count & MAC]

    SelectType -->|Bluetooth Classic| Classic[Request Classic Bluetooth Permissions]
    Classic --> ClassicScan[Scan RFCOMM devices]
    ClassicScan --> ClassicList[Display paired / discovered Classic devices]
    ClassicList --> ClassicConnect[Tap device -> Connect insecure/secure socket]

    SelectType -->|Wi-Fi / LAN| WiFi[Get Local IP from NetworkInterface]
    WiFi --> SubnetCalc[Extract Subnet e.g. 192.168.1.x]
    SubnetCalc --> BatchProbing[Batch probe hosts 1..254 on 13 IoT ports]
    BatchProbing --> WiFiList[Display responding IP & Port combinations]
    WiFiList --> WiFiConnect[Tap device -> Connect TCP test socket]

    DynRelay --> Form[Enter Device Name & Room Name]
    ClassicConnect --> Form
    WiFiConnect --> Form
    Form --> Save[Click Save Device]
    Save --> Done([Save dynamic relays d1r1..d1rN to JSON & backend])
```

### C. Device Management & Sync Flow

1. **Adding a Device**:
   - `ConfigurePage` generates a payload containing `deviceId`, `name`, `type`, `roomName`, `mac`/`address`, `port`, `relay` count (from handshake JSON or default), and initial relay states for all relays `1..N`.
   - If connected with an authorized backend account (`MASTER` or `PHONE_OWNER`), `HomeScreen` executes `POST /devices` with the Bearer token.
   - The backend validates the inputs, registers the record into the SQLite `devices` table, and returns HTTP 201.
   - The device is added to `devices[]` and stored locally in `SharedPreferences`, `UserJsonStorage` (with dynamic keys `d${deviceNumber}r1` through `d${deviceNumber}rN`), and exported via `MediaStore`.

2. **Periodic Background Synchronization**:
   - `HomeScreen` initializes a 5-second `Timer.periodic`.
   - Every tick triggers `_fetchDevicesFromBackend(showErrors: false)`.
   - The app fetches `GET /devices`, replaces local device state with server state, and persists updates.

3. **Updating a Device & Room**:
   - In `DeviceDetailsPage`, tapping the Edit icon opens a dialog to rename the device or room.
   - Clicking Save updates the local map and fires `onDeviceUpdated`.
   - `HomeScreen` sends `PUT /devices/{deviceId}` with the updated metadata to SQLite.

4. **Deleting a Device**:
   - User taps the trash icon on `HomeScreen`.
   - A confirmation dialog confirms intent.
   - `HomeScreen` calls `DELETE /devices/{deviceId}` on the backend and removes it from all local JSON caches.

### D. Device Control & Relay Switching Flow (7-Byte BLE Protocol)

```mermaid
sequenceDiagram
    autonumber
    actor User as User
    participant Details as DeviceDetailsPage
    participant BLE as BLE Peripheral (HCM_...)
    participant Home as HomeScreen
    participant Backend as Shelf Backend
    participant DB as SQLite DB

    User->>Details: Toggle Relay N (e.g. Relay 1, 2, ...)
    Details->>Details: Generate 7-byte packet with CRC-16 Modbus
    Note over Details: [0xAB] [0x0N] [0x0A] [0x00] [0x01/0x00] [CRC_LOW] [CRC_HIGH]
    Details->>BLE: Write packet to GATT characteristic
    BLE-->>Details: Hardware updates relay state
    Details->>Home: onDeviceUpdated(deviceMap with all relay states)
    Home->>Home: Update local devices list & save to JSON caches
    Home->>Backend: PUT /devices/{deviceId} (with new relay states)
    Backend->>DB: UPDATE devices SET relay states in SQLite
    DB-->>Backend: 1 row modified
    Backend-->>Home: 200 OK: Device updated successfully
```

#### 7-Byte BLE Packet Protocol Specification

| Byte Index | Field | Data Type | Value / Description | Example (Relay 1 ON) | Example (Relay 2 OFF) |
| :---: | :--- | :--- | :--- | :---: | :---: |
| **Byte 0** | **Header** | `uint8` | Fixed frame start byte `0xAB` | `0xAB` | `0xAB` |
| **Byte 1** | **Relay Index** | `uint8` | Relay address (`0x01` for Relay 1, `0x02` for Relay 2, etc.) | `0x01` | `0x02` |
| **Byte 2** | **Opcode** | `uint8` | Command identifier `0x0A` | `0x0A` | `0x0A` |
| **Byte 3** | **State MSB** | `uint8` | Fixed most significant byte `0x00` | `0x00` | `0x00` |
| **Byte 4** | **State LSB** | `uint8` | Relay state: `0x01` (ON) or `0x00` (OFF) | `0x01` | `0x00` |
| **Byte 5** | **CRC-16 Low** | `uint8` | CRC-16 Modbus checksum (Low Byte) | `0x2F` | `0x1E` |
| **Byte 6** | **CRC-16 High** | `uint8` | CRC-16 Modbus checksum (High Byte) | `0x79` | `0xBA` |

#### CRC-16 Modbus Calculation (Polynomial 0xA001 / 40961)
The CRC is computed over the first 5 bytes (`buffer[0..4]`):
```dart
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
```

---

## 🛠 Function-by-Function Reference

### Flutter Client (`lib/main.dart`)

#### Top-Level & Storage Helpers
| Function / Class | Description |
| :--- | :--- |
| `String get baseUrl` | Returns the backend API URL (defaults to `http://192.168.1.26:8080`). |
| `UserJsonStorage._getFile(phoneNumber)` | Resolves the application support directory path for private phone JSON files (`hm_<phone>_auto.json`). |
| `UserJsonStorage.save(...)` | Serializes phone identity and complete device structure into indented JSON and writes to disk. |
| `main()` | App entry point: initializes bindings, configures `MediaStore`, and runs `SmartHomeApp`. |

#### `_LoginScreenState`
| Method | Description |
| :--- | :--- |
| `sendOtp()` | Validates email or 10-digit phone format, issues POST to `/email-register`, `/email-login`, `/register`, or `/send-otp`, and initiates OTP entry mode. |
| `verifyOtp()` | Transmits entered 6-digit OTP to verification endpoints (`verify-email-register`, `verify-owner`, etc.), parses returned `token` and `homeId`, and navigates to `HomeScreen`. |
| `changeMode(bool register)` | Toggles between Registration and Login modes, clearing controllers. |
| `changeMethod(OtpMethod method)` | Switches between Email OTP and Phone OTP verification. |
| `inputDecoration(...)` | Constructs consistent custom input field styling with icons, tints, and borders. |

#### `_HomeScreenState`
| Method | Description |
| :--- | :--- |
| `initState()` | Initiates `_loadDevices()` and begins the 5-second periodic backend polling timer. |
| `canUseDeviceBackend` | Getter checking if current user is an authorized `MASTER` (Email) or `PHONE_OWNER` (Phone). |
| `_deviceFromBackend(...)` | Maps raw dynamic backend JSON device responses into the app's `Map<String, String>` model. |
| `_loadDevices()` | Loads cached devices from `SharedPreferences`, triggers backend refresh, and writes user storage files. |
| `_saveDevices()` | Saves the current device list into `SharedPreferences`, writes private `UserJsonStorage`, and exports public Android JSON via `MediaStore`. |
| `_fetchDevicesFromBackend(...)` | Issues `GET /devices` with Bearer auth, reconciles list with server state, and persists. |
| `_fetchSingleDeviceFromBackend(...)` | Queries backend for a specific `deviceId` to update device details. |
| `openConfigurePage()` | Launches `ConfigurePage` and handles returning device payload; persists via `POST /devices` if authorized. |
| `_confirmDeleteDevice(int index)` | Presents a confirmation dialog before deleting a device. |
| `_deleteDevice(int index)` | Calls `DELETE /devices/{deviceId}` on the server and removes the device locally. |

#### `_DeviceDetailsPageState`
| Method | Description |
| :--- | :--- |
| `initState()` | Populates relay names and boolean toggle states; starts 5-second single device sync timer. |
| `_syncDeviceDetails()` | Background task querying `_fetchSingleDeviceFromBackend` to mirror external hardware changes. |
| `editDeviceDetails()` | Displays modal dialog to edit device name and room name, notifying parent on save. |
| `renameRelay({relayNumber})` | Displays modal dialog to rename either Relay 1 or Relay 2, updating device metadata. |
| `relayCard(...)` | Reusable UI card widget rendering relay icon, name, status pill, rename button, and switch toggle. |

#### `_ConfigurePageState`
| Method | Description |
| :--- | :--- |
| `scanForDevices()` | Main scan dispatcher; routes to `scanWiFiDevices()`, Bluetooth Classic scanning, or BLE scanning based on selection. |
| `scanWiFiDevices()` | Inspects network interfaces for private IPv4 subnet, iterates hosts `.1` to `.254` across 13 common IoT ports, and captures responding hosts. |
| `connectWiFiDevice(device)` | Opens a direct TCP test socket against the selected device IP and port to ensure reachability. |
| `connectClassicDevice(device, name)` | Connects to Bluetooth Classic device via RFCOMM socket, testing insecure connection followed by secure connection fallback. |
| `connectBleDevice(device, name)` | Connects via `FlutterBluePlus`, triggers GATT service discovery, and registers device as active. |
| `saveDevice()` | Validates form fields and active connections, constructs device Map with a newly generated UUID, and pops back to caller. |

---

### Backend Server (`my_backend/bin/my_backend.dart`)

| Handler / Helper | Description |
| :--- | :--- |
| `generateHomeId()` | Generates a collision-free `HOME#########` identifier. |
| `createOtp(identity, action)` | Creates a 6-digit random code with a 5-minute expiry timestamp. |
| `checkOtp(...)` | Verifies the entered OTP against stored pending OTP, enforcing rate-limits (max 5 failed attempts). |
| `generateLoginToken()` | Generates a 32-byte cryptographically secure URL-safe base64 session token. |
| `createLoginSession(...)` | Stores an active session mapped to token with 24-hour expiration. |
| `getLoginSession(request)` | Extracts and validates the `Authorization: Bearer <token>` header. |
| `canManageDevices(session)` | Validates whether session belongs to a valid `PHONE_OWNER` or `MASTER` for that home. |

---

### Database Operations (`my_backend/lib/database.dart`)

| Method | Description |
| :--- | :--- |
| `registerOwner(homeId, phone)` | Inserts a new home and phone owner mapping into `homes`. |
| `getOwnerPhone(homeId)` | Retrieves the phone number associated with a given `homeId`. |
| `getHomeIdByPhone(phone)` | Looks up existing home ID associated with a phone number. |
| `registerEmailOwner(email, homeId)` | Registers a new email account and associates it with a home. |
| `getHomeIdByEmail(email)` | Returns the home ID linked to a normalized email. |
| `registerMaster(email)` | Assigns `MASTER` role to the user in `home_members` (enforcing single master constraint). |
| `inviteFamilyMember(master, family)` | Allows `MASTER` to add a new `FAMILY` user in `PENDING` status. |
| `addDevice(...)` | Inserts a full device record into `devices` table including room name and relay states. |
| `getDevicesByHome(homeId)` | Queries all devices registered under a specific home ordered by creation date. |
| `updateDevice(...)` | Updates name, room name, relay names, and relay on/off states for a device. |
| `deleteDevice(deviceId, homeId)` | Removes a device record belonging to a given home. |
| `_addMissingDeviceColumns()` | Inspects table schema via `PRAGMA table_info` and alters table to append new columns if missing. |

---

## 📡 Backend REST API Specification

Base URL: `http://<HOST>:8080`

### Authentication Endpoints

#### 1. Phone Registration / OTP Request
- **Endpoint**: `POST /register` or `POST /send-otp`
- **Body**:
  ```json
  { "phone": "9876543210" }
  ```
- **Response** (`200 OK`):
  ```json
  { "success": true, "message": "Demo OTP generated. Check backend terminal." }
  ```

#### 2. Phone OTP Verification
- **Endpoint**: `POST /verify-owner` (Registration) or `POST /verify-login` (Login)
- **Body**:
  ```json
  { "phone": "9876543210", "otp": "123456" }
  ```
- **Response** (`200 OK`):
  ```json
  {
    "success": true,
    "message": "Login successful",
    "homeId": "HOME123456789",
    "phone": "9876543210",
    "role": "PHONE_OWNER",
    "token": "dGVzdC10b2tlbi0xMjM0NQ"
  }
  ```

#### 3. Email Registration / OTP Request
- **Endpoint**: `POST /email-register` or `POST /email-login`
- **Body**:
  ```json
  { "email": "user@example.com" }
  ```
- **Response** (`200 OK`):
  ```json
  { "success": true, "message": "OTP sent to your email address" }
  ```

#### 4. Email OTP Verification
- **Endpoint**: `POST /verify-email-register` or `POST /verify-email-login`
- **Body**:
  ```json
  { "email": "user@example.com", "otp": "123456" }
  ```
- **Response** (`200 OK`):
  ```json
  {
    "success": true,
    "message": "Email login successful",
    "homeId": "HOME123456789",
    "email": "user@example.com",
    "role": "MASTER",
    "token": "dGVzdC10b2tlbi0xMjM0NQ",
    "expiresIn": 86400
  }
  ```

---

### Device Management Endpoints
*All device endpoints require the `Authorization: Bearer <token>` header.*

#### 1. Get Home Devices
- **Endpoint**: `GET /devices`
- **Response** (`200 OK`):
  ```json
  {
    "success": true,
    "devices": [
      {
        "deviceId": "DEV12345",
        "name": "Ceiling Fan",
        "type": "Bluetooth BLE",
        "mac": "AA:BB:CC:11:22:33",
        "address": "AA:BB:CC:11:22:33",
        "relay": 2,
        "connected": true,
        "roomName": "Living Room",
        "relay1Name": "Speed Regulator",
        "relay2Name": "Light",
        "relay1State": true,
        "relay2State": false,
        "createdAt": "2026-11-17 05:00:00"
      }
    ]
  }
  ```

#### 2. Add New Device
- **Endpoint**: `POST /devices`
- **Body**:
  ```json
  {
    "name": "Kitchen Light",
    "type": "Wi-Fi",
    "mac": "",
    "address": "192.168.1.45",
    "relay": 2,
    "connected": true,
    "roomName": "Kitchen",
    "relay1Name": "Spotlight",
    "relay2Name": "Cabinet Light",
    "relay1State": false,
    "relay2State": false
  }
  ```
- **Response** (`201 Created`):
  ```json
  {
    "success": true,
    "message": "Device added successfully",
    "device": { "deviceId": "DEV_ABC123", ... }
  }
  ```

#### 3. Update Device & Relays
- **Endpoint**: `PUT /devices/{deviceId}`
- **Body**:
  ```json
  {
    "name": "Main Kitchen Light",
    "roomName": "Kitchen",
    "relay1Name": "Spotlight",
    "relay2Name": "Counter Strip",
    "relay1State": true,
    "relay2State": false
  }
  ```
- **Response** (`200 OK`):
  ```json
  { "success": true, "message": "Device updated successfully" }
  ```

#### 4. Delete Device
- **Endpoint**: `DELETE /devices/{deviceId}`
- **Response** (`200 OK`):
  ```json
  { "success": true, "message": "Device deleted successfully" }
  ```

---

## 🗄 Database Schema (SQLite)

The backend creates and manages `smart_home.db` using the following schema:

```sql
-- 1. Homes (Phone Owners)
CREATE TABLE IF NOT EXISTS homes (
  id TEXT PRIMARY KEY,
  owner_phone TEXT NOT NULL
);

-- 2. Email Accounts & Home Mapping
CREATE TABLE IF NOT EXISTS email_users (
  email TEXT PRIMARY KEY,
  phone TEXT,
  home_id TEXT NOT NULL UNIQUE
);

-- 3. Home Members & Roles (MASTER, FAMILY)
CREATE TABLE IF NOT EXISTS home_members (
  email TEXT PRIMARY KEY,
  home_id TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('MASTER', 'FAMILY')),
  status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ACTIVE'))
);

-- Exactly one MASTER per Home
CREATE UNIQUE INDEX IF NOT EXISTS one_master_per_home
ON home_members(home_id)
WHERE role = 'MASTER';

-- 4. Devices Inventory & States
CREATE TABLE IF NOT EXISTS devices (
  device_id TEXT PRIMARY KEY,
  home_id TEXT NOT NULL,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  mac TEXT,
  address TEXT,
  relay INTEGER NOT NULL DEFAULT 2,
  connected INTEGER NOT NULL DEFAULT 0,
  room_name TEXT NOT NULL DEFAULT '',
  relay1_name TEXT NOT NULL DEFAULT 'Relay 1',
  relay2_name TEXT NOT NULL DEFAULT 'Relay 2',
  relay1_state INTEGER NOT NULL DEFAULT 0,
  relay2_state INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS devices_by_home ON devices(home_id);
```

---

## 🚀 Getting Started & Setup Guide

### 1. Prerequisites
- **Flutter SDK** (v3.13.4 or newer)
- **Dart SDK** (v3.13.4 or newer)
- **Android Studio** / **Xcode** (for device execution)
- Physical Android or iOS device (recommended for testing Bluetooth BLE, Classic Bluetooth, and Wi-Fi features)

---

### 2. Running the Dart Backend

1. Navigate to the backend directory:
   ```bash
   cd my_backend
   ```
2. Fetch dependencies:
   ```bash
   dart pub get
   ```
3. Run the backend server:
   ```bash
   dart run bin/my_backend.dart
   ```
   *The server starts listening on `http://0.0.0.0:8080` and initializes `smart_home.db`.*

---

### 3. Connecting the Flutter Client to the Backend

#### Option A: Running on Android Phone via USB (Recommended)
1. Enable **USB Debugging** on your Android phone and connect via USB.
2. Forward port `8080` from your phone to your PC:
   ```bash
   adb reverse tcp:8080 tcp:8080
   ```
3. Set `baseUrl` in `lib/main.dart` to:
   ```dart
   String get baseUrl => 'http://127.0.0.1:8080';
   ```

#### Option B: Running over Local Wi-Fi
1. Ensure both your computer and phone are connected to the same Wi-Fi network.
2. Find your computer's local IP address (e.g. `192.168.1.26`).
3. Set `baseUrl` in `lib/main.dart`:
   ```dart
   String get baseUrl => 'http://192.168.1.26:8080';
   ```

---

### 4. Running the Flutter App

1. From the project root, get dependencies:
   ```bash
   flutter pub get
   ```
2. Build and launch on your connected device:
   ```bash
   flutter run
   ```

---

### 5. Testing the Flows

1. **Authentication**:
   - Select **Email**, enter your email, tap **Send OTP**. Enter the code received via email (or select **Phone** and inspect the OTP in the backend terminal console).
   - Tap **Verify & Register** (or **Verify & Log In**).
2. **Device Discovery & Addition**:
   - Tap **Configure Device** on the home screen.
   - Choose **Bluetooth BLE**, **Bluetooth Classic**, or **Wi-Fi**.
   - Tap **Scan for Devices**.
   - Select a detected peripheral/host, enter a Device Name (e.g. `Hall Light`) and Room Name (e.g. `Living Room`), and tap **Save Device**.
3. **Relay Control & Real-time Sync**:
   - Tap on the added device card to open `DeviceDetailsPage`.
   - Toggle **Relay 1** or **Relay 2** ON/OFF.
   - Tap the pencil icon to rename a relay (e.g. `Chandelier Light`).
   - Notice that the state is saved locally and instantly synchronized with the SQLite database.
