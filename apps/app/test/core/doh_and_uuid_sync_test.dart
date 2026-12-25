import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:saldo/data/models/ledger_models.dart';
import 'package:saldo/data/services/doh_http_client_io.dart';
import 'package:saldo/data/services/supabase_service.dart';

void main() {
  group('DohFallbackHttpClient', () {
    test('falls back to DoH resolved client on SocketException and caches it', () async {
      var primaryCalls = 0;
      var dohCalls = 0;
      var pinnedCalls = 0;

      final client = DohFallbackHttpClient(
        primaryClient: MockClient((request) async {
          primaryCalls++;
          throw const SocketException('Failed host lookup: example.supabase.co');
        }),
        dohResolver: (host) async {
          dohCalls++;
          expect(host, 'example.supabase.co');
          return '172.64.149.246';
        },
        pinnedClientFactory: (host, ip) {
          expect(host, 'example.supabase.co');
          expect(ip, '172.64.149.246');
          return MockClient((request) async {
            pinnedCalls++;
            return http.Response(jsonEncode({'ok': true}), 200);
          });
        },
      );
      addTearDown(client.close);

      final first = await client.post(
        Uri.parse('https://example.supabase.co/auth/v1/signup'),
        body: jsonEncode({'email': 'a@b.com'}),
      );
      expect(first.statusCode, 200);
      expect(primaryCalls, 1);
      expect(dohCalls, 1);
      expect(pinnedCalls, 1);

      final second = await client.get(
        Uri.parse('https://example.supabase.co/auth/v1/settings'),
      );
      expect(second.statusCode, 200);
      expect(primaryCalls, 1);
      expect(dohCalls, 1);
      expect(pinnedCalls, 2);
    });

    test('skips DoH for localhost failures', () async {
      var dohCalls = 0;
      final client = DohFallbackHttpClient(
        primaryClient: MockClient((_) async {
          throw const SocketException('Connection refused');
        }),
        dohResolver: (_) async {
          dohCalls++;
          return '127.0.0.1';
        },
        pinnedClientFactory: (_, _) => MockClient((_) async => http.Response('{}', 200)),
      );
      addTearDown(client.close);

      await expectLater(
        client.get(Uri.parse('http://localhost:54321/rest/v1/accounts')),
        throwsA(isA<SocketException>()),
      );
      expect(dohCalls, 0);
    });
  });

  group('SupabaseService UUID account mapping', () {
    const fakeUrl = 'https://example.supabase.co';
    const fakeKey = 'anon-key-test';
    const fakeUser = 'user-uuid-1';
    const fakeToken = 'jwt-token-1';

    test('syncNewAccount and syncNewTransaction resolve local IDs to server UUIDs', () async {
      const cashServerUuid = '11111111-1111-4111-8111-111111111111';
      const walletServerUuid = '22222222-2222-4222-8222-222222222222';
      final recordedPayloads = <String, Map<String, dynamic>>{};

      final mockClient = MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path.endsWith('/rest/v1/accounts')) {
          return http.Response(
            jsonEncode([
              {
                'id': cashServerUuid,
                'name': 'Cash Wallet',
                'type': 'cash',
                'is_default': true,
              },
            ]),
            200,
          );
        }
        if (request.method == 'POST' && path.endsWith('/rest/v1/accounts')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          recordedPayloads['account'] = body;
          return http.Response(
            jsonEncode([
              {
                'id': walletServerUuid,
                ...body,
              },
            ]),
            201,
          );
        }
        if (request.method == 'POST' && path.endsWith('/rest/v1/balance_entries')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          recordedPayloads['balance_entry'] = body;
          return http.Response(jsonEncode([{'id': 'be-1', ...body}]), 201);
        }
        if (request.method == 'POST' && path.endsWith('/rest/v1/transactions')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          recordedPayloads[body['description'] as String] = body;
          return http.Response(
            jsonEncode([{'id': 'tx-server-1', ...body}]),
            201,
          );
        }
        return http.Response('[]', 200);
      });

      final service = SupabaseService(
        client: mockClient,
        supabaseUrl: fakeUrl,
        supabaseAnonKey: fakeKey,
      );

      final accountSynced = await service.syncNewAccount(
        accessToken: fakeToken,
        userId: fakeUser,
        account: const Account(
          id: 'acc-onb-999',
          name: 'Salary Wallet',
          kind: 'Bank',
          balance: 5000,
          isPrimary: false,
        ),
      );
      expect(accountSynced, isTrue);
      expect(recordedPayloads['balance_entry']?['account_id'], walletServerUuid);

      final customWalletTxSynced = await service.syncNewTransaction(
        accessToken: fakeToken,
        userId: fakeUser,
        entry: LedgerEntry(
          id: 'entry-1',
          type: EntryType.expense,
          amount: 450,
          title: 'Lunch Custom',
          category: 'Food',
          accountId: 'acc-onb-999',
          timestamp: DateTime.utc(2026, 12, 4),
        ),
      );
      expect(customWalletTxSynced, isTrue);
      expect(recordedPayloads['Lunch Custom']?['account_id'], walletServerUuid);

      final starterCashTxSynced = await service.syncNewTransaction(
        accessToken: fakeToken,
        userId: fakeUser,
        entry: LedgerEntry(
          id: 'entry-2',
          type: EntryType.expense,
          amount: 120,
          title: 'Chai Cash',
          category: 'Food',
          accountId: 'acc-cash',
          timestamp: DateTime.utc(2026, 12, 4),
        ),
      );
      expect(starterCashTxSynced, isTrue);
      expect(recordedPayloads['Chai Cash']?['account_id'], cashServerUuid);
    });
  });
}
