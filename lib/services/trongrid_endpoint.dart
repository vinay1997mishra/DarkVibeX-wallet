// TronGrid endpoint fallback.
//
// Why: on some WiFi networks the DNS lookup for nile.trongrid.io fails
// (SocketException: "Failed host lookup") even though the server is up.
// The app retries the same request once on the fallback endpoint
// (api.nileex.io, Nile only) before showing an error.
//
// Rules:
//   - Retry ONLY on network errors: DNS lookup failed, connection
//     failed, TLS failure, timeout.
//   - A server answer — any HTTP status, including 4xx/5xx — is
//     returned as-is and never retried: the server answered, so
//     another endpoint would say the same thing.
//   - Each attempt gets 30 seconds; a timeout counts as a network
//     error and falls back too.

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Runs one TronGrid request against [baseUrls] in order, returning the
/// first response. [request] performs the HTTP call for a given base URL.
Future<http.Response> tronGridRequest(
  List<String> baseUrls,
  Future<http.Response> Function(String baseUrl) request,
) async {
  if (baseUrls.isEmpty) {
    throw Exception('No TronGrid endpoint configured.');
  }
  Object? lastError;
  StackTrace? lastStackTrace;
  for (final baseUrl in baseUrls) {
    try {
      return await request(baseUrl).timeout(
        const Duration(seconds: 30),
      );
    } on IOException catch (e, stack) {
      // SocketException (DNS/connect failed), HandshakeException (TLS).
      lastError = e;
      lastStackTrace = stack;
    } on http.ClientException catch (e, stack) {
      lastError = e;
      lastStackTrace = stack;
    } on TimeoutException catch (e, stack) {
      lastError = e;
      lastStackTrace = stack;
    }
    // Network error on this endpoint — try the next one.
  }
  Error.throwWithStackTrace(
    lastError ?? Exception('TronGrid request failed on all endpoints.'),
    lastStackTrace ?? StackTrace.current,
  );
}
