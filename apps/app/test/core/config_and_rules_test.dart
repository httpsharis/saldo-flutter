import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saldo/core/config.dart';

void main() {
  group('AppConfig', () {
    test('returns expected auth redirect URIs for web and mobile', () {
      expect(
        AppConfig.authRedirectUri(isWeb: true),
        'https://saldo-finance-iota.vercel.app/app/',
      );
      expect(
        AppConfig.authRedirectUri(isWeb: false),
        'saldo://auth-callback',
      );
    });

    test('exposes default Firebase project id and config getters', () {
      expect(AppConfig.firebaseProjectId, 'saldo-32bad');
      expect(AppConfig.firebaseWebApiKey, isA<String>());
      expect(AppConfig.firebaseAppId, isA<String>());
      expect(AppConfig.googleWebClientId, isA<String>());
      expect(AppConfig.isFirebaseConfigured, isA<bool>());
    });
  });

  group('firestore.rules security invariants', () {
    late String rules;

    setUpAll(() {
      rules = File('../../firestore.rules').readAsStringSync();
    });

    test('isolates user data without overlapping append-only journal rule', () {
      expect(rules, contains('request.auth != null && request.auth.uid == uid'));
      expect(rules, contains("collection != 'journal'"));
      expect(rules, contains('match /users/{uid}/journal/{entryId}'));
      expect(rules, contains('data.postings is list && data.postings.size() >= 2'));
      expect(rules, contains("resource.data.status == 'posted'"));
      expect(rules, contains("request.resource.data.status == 'voided'"));
      expect(rules, contains("affectedKeys().hasOnly(['status'])"));
      expect(rules, contains('allow delete: if false;'));
    });

    test('restricts shared tabs, groups, and append-only entries to members', () {
      expect(rules, contains('match /shared_tabs/{tabId}'));
      expect(rules, contains('request.resource.data.memberUids.size() <= 2'));
      expect(rules, contains('match /shared_groups/{groupId}'));
      expect(rules, contains('isMember(resource.data)'));
      expect(rules, contains('isJoiningViaInvite'));
      expect(rules, contains('request.resource.data.createdByUid == request.auth.uid'));
      expect(rules, contains('allow update, delete: if false;'));
    });

    test('prevents invite scraping and enforces single-claim updates', () {
      expect(rules, contains('match /invites/{code}'));
      expect(rules, contains('allow get: if isSignedIn();'));
      expect(rules, contains('allow list: if false;'));
      expect(rules, contains('resource.data.claimedByUid == null'));
      expect(rules, contains('request.resource.data.claimedByUid == request.auth.uid'));
      expect(rules, contains('allow delete: if isSignedIn() && resource.data.createdByUid == request.auth.uid;'));
    });
  });
}
