import 'dart:convert';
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
      expect(rules, contains("resource.data.get('status', 'posted') == 'posted'"));
      expect(rules, contains("request.resource.data.status == 'voided'"));
      expect(rules, contains("affectedKeys().hasOnly(['status'])"));
      expect(rules, contains('allow delete: if false;'));
    });

    test('restricts shared tabs, groups, and append-only entries to members', () {
      expect(rules, contains('match /shared_tabs/{tabId}'));
      expect(rules, contains('match /shared_groups/{groupId}'));
      expect(rules, contains('request.resource.data.memberUids == [request.auth.uid]'));
      expect(rules, contains('request.resource.data.memberUids.size() <= 2'));
      expect(rules, contains('request.resource.data.memberUids.size() == resource.data.memberUids.size()'));
      expect(rules, contains('isMember(resource.data)'));
      expect(rules, contains('isJoiningViaInvite'));
      expect(rules, contains('request.resource.data.createdByUid == request.auth.uid'));
      expect(rules, contains('allow update, delete: if false;'));
    });

    test('enforces atomic invite claiming, memberNames isolation, and no listing', () {
      expect(rules, contains('match /invites/{code}'));
      expect(rules, contains('allow get: if isSignedIn();'));
      expect(rules, contains('allow list: if false;'));
      expect(rules, contains("code.matches('^[^/]+\$')"));
      expect(rules, contains("id.matches('^[^/]+\$')"));
      expect(rules, contains('getAfter(invitePath).data.claimedByUid == request.auth.uid'));
      expect(rules, contains('isMemberAfter(resource.data.kind, resource.data.targetId)'));
      expect(rules, contains("hasOnly([request.auth.uid])"));
      expect(rules, contains('resource.data.claimedByUid == null'));
      expect(rules, contains('request.resource.data.claimedByUid == request.auth.uid'));
      expect(rules, contains('allow delete: if isSignedIn() && resource.data.createdByUid == request.auth.uid;'));
    });
  });

  group('Firebase config files', () {
    test('firestore.indexes.json contains only valid composite indexes', () {
      final raw = File('../../firestore.indexes.json').readAsStringSync();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final indexes = (decoded['indexes'] as List).cast<Map<String, dynamic>>();
      expect(indexes, isNotEmpty);
      for (final index in indexes) {
        final fields = index['fields'] as List;
        expect(
          fields.length,
          greaterThanOrEqualTo(2),
          reason: 'Single-field index rejected on Firestore deploy: $index',
        );
      }
      final groups = indexes.map((i) => i['collectionGroup']).toSet();
      expect(groups, containsAll(['journal', 'shared_tabs', 'shared_groups']));
      expect(groups, isNot(contains('entries')));
    });

    test('firebase.json authorizes root, /app/, and /auth/callback/ redirect URIs', () {
      final raw = File('../../firebase.json').readAsStringSync();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final uris = ((decoded['auth'] as Map)['providers'] as Map)['googleSignIn']
          ['authorizedRedirectUris'] as List;
      expect(
        uris,
        containsAll([
          'https://saldo-finance-iota.vercel.app',
          'https://saldo-finance-iota.vercel.app/app/',
          'https://saldo-finance-iota.vercel.app/auth/callback/',
          'https://saldo-32bad.firebaseapp.com/__/auth/handler',
        ]),
      );
    });
  });
}
