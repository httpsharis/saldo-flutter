import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Function that resolves [host] to an IPv4 address using DNS-over-HTTPS.
typedef DohHostResolver = Future<String?> Function(String host);

/// Factory creating an [http.Client] whose TCP sockets connect to [ip] while
/// keeping full TLS SNI and certificate verification for [host].
typedef PinnedIpClientFactory = http.Client Function(String host, String ip);

/// Creates a resilient IO HTTP client that transparently falls back to Google
/// DNS-over-HTTPS when the system DNS fails (e.g. ISP `NXDOMAIN` blocks).
http.Client createResilientHttpClient() => DohFallbackHttpClient();

class _PinnedClientEntry {
  _PinnedClientEntry(this.ip, this.client, this.expiresAt);

  final String ip;
  final http.Client client;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// An [http.BaseClient] that retries failed DNS/socket lookups using a
/// DNS-over-HTTPS resolved IPv4 socket while preserving strict TLS verification.
class DohFallbackHttpClient extends http.BaseClient {
  DohFallbackHttpClient({
    http.Client? primaryClient,
    DohHostResolver? dohResolver,
    PinnedIpClientFactory? pinnedClientFactory,
    this.cacheTtl = const Duration(minutes: 5),
  })  : _primary = primaryClient ?? http.Client(),
        _dohResolver = dohResolver ?? resolveHostViaGoogleDoh,
        _pinnedClientFactory = pinnedClientFactory ?? _defaultPinnedClient;

  final http.Client _primary;
  final DohHostResolver _dohResolver;
  final PinnedIpClientFactory _pinnedClientFactory;
  final Duration cacheTtl;
  final Map<String, _PinnedClientEntry> _pinnedClients = {};

  /// Resolves [host] to its first valid IPv4 `A` record via Google DoH.
  static Future<String?> resolveHostViaGoogleDoh(String host) async {
    final client = http.Client();
    try {
      final uri = Uri.https('dns.google', '/resolve', {
        'name': host,
        'type': 'A',
      });
      final res = await client
          .get(uri, headers: const {'Accept': 'application/dns-json'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200 || res.body.isEmpty) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return null;
      final answers = decoded['Answer'];
      if (answers is! List) return null;
      for (final item in answers) {
        if (item is! Map) continue;
        final type = item['type'];
        final data = item['data'];
        if (type == 1 && data is String) {
          final addr = InternetAddress.tryParse(data.trim());
          if (addr != null && addr.type == InternetAddressType.IPv4) {
            return addr.address;
          }
        }
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static http.Client _defaultPinnedClient(String host, String ip) {
    final ioClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) {
        final target = uri.host == host ? ip : uri.host;
        return Socket.startConnect(target, uri.port);
      };
    return IOClient(ioClient);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final host = request.url.host;
    final cached = _pinnedClients[host];
    if (cached != null && !cached.isExpired) {
      final retryCopy = _cloneRequest(request);
      try {
        return await cached.client.send(retryCopy);
      } catch (e) {
        if (!_shouldRetryViaDoh(e, host)) rethrow;
        cached.client.close();
        _pinnedClients.remove(host);
      }
    }

    final fallbackSnapshot = _cloneRequest(request);
    try {
      return await _primary.send(request);
    } catch (e) {
      if (!_shouldRetryViaDoh(e, host)) rethrow;
      final ip = await _dohResolver(host);
      if (ip == null || ip.isEmpty) rethrow;
      _pinnedClients[host]?.client.close();
      final pinned = _pinnedClientFactory(host, ip);
      _pinnedClients[host] = _PinnedClientEntry(
        ip,
        pinned,
        DateTime.now().add(cacheTtl),
      );
      return pinned.send(fallbackSnapshot);
    }
  }

  static bool _shouldRetryViaDoh(Object error, String host) {
    if (host.isEmpty ||
        host == 'localhost' ||
        InternetAddress.tryParse(host) != null) {
      return false;
    }
    if (error is SocketException || error is TimeoutException) {
      return true;
    }
    if (error is http.ClientException) {
      final lower = error.message.toLowerCase();
      return lower.contains('socketexception') ||
          lower.contains('failed host lookup') ||
          lower.contains('timed out') ||
          lower.contains('connection failed');
    }
    return false;
  }

  static http.BaseRequest _cloneRequest(http.BaseRequest original) {
    if (original is http.Request) {
      final copy = http.Request(original.method, original.url)
        ..followRedirects = original.followRedirects
        ..maxRedirects = original.maxRedirects
        ..persistentConnection = original.persistentConnection
        ..headers.addAll(original.headers)
        ..bodyBytes = original.bodyBytes;
      return copy;
    }
    return original;
  }

  @override
  void close() {
    _primary.close();
    for (final entry in _pinnedClients.values) {
      entry.client.close();
    }
    _pinnedClients.clear();
  }
}
