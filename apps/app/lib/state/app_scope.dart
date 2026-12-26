/// Inherited scope exposing Saldo v3 modular controllers and default gateway.
library;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../core/config.dart';
import '../data/backend_gateway.dart';
import '../data/firebase_native_gateway.dart';
import '../data/firebase_rest_gateway.dart';
import 'auth_controller.dart';
import 'ledger_controller.dart';
import 'people_controller.dart';

/// Provides [AuthController], [LedgerController], and [PeopleController].
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.auth,
    required this.ledger,
    required this.people,
    required super.child,
  });

  final AuthController auth;
  final LedgerController ledger;
  final PeopleController people;

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found above BuildContext.');
    return scope!;
  }

  static AuthController authOf(BuildContext context) => of(context).auth;
  static LedgerController ledgerOf(BuildContext context) => of(context).ledger;
  static PeopleController peopleOf(BuildContext context) => of(context).people;

  @override
  bool updateShouldNotify(covariant AppScope oldWidget) =>
      oldWidget.auth != auth ||
      oldWidget.ledger != ledger ||
      oldWidget.people != people;
}

/// Returns whether the current platform uses native FlutterFire plugins.
bool get supportsNativeFirebase =>
    kIsWeb ||
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS ||
    defaultTargetPlatform == TargetPlatform.macOS;

/// Initializes Firebase when configured on supported platforms, never throwing.
Future<bool> initializeFirebaseSafely() async {
  if (!AppConfig.isFirebaseConfigured || !supportsNativeFirebase) return false;
  if (Firebase.apps.isNotEmpty) return true;
  try {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: AppConfig.firebaseWebApiKey,
        appId: AppConfig.firebaseAppId,
        messagingSenderId: AppConfig.firebaseMessagingSenderId,
        projectId: AppConfig.firebaseProjectId,
        authDomain: '${AppConfig.firebaseProjectId}.firebaseapp.com',
      ),
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Chooses FlutterFire native gateway on supported initialized platforms,
/// otherwise falling back cleanly to the pure REST gateway.
BackendGateway createDefaultGateway({bool firebaseInitialized = false}) =>
    (firebaseInitialized && supportsNativeFirebase)
        ? FirebaseNativeGateway()
        : FirebaseRestGateway();
