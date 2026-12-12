import 'dart:async';
import 'package:http/http.dart' as http;
import '../provider/AuthProvider.dart';

abstract class IHttpClient {
  Future<http.Response> get(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Duration? timeout,
  });

  Future<http.Response> post(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
  });

  Future<http.Response> patch(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
  });

  Future<http.Response> delete(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Duration? timeout,
  });
}

class DefaultHttpClient implements IHttpClient {
  const DefaultHttpClient();

  @override
  Future<http.Response> get(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    final req = authProvider.authorizedRequest((token) async {
      return await http.get(url, headers: headers);
    });
    return timeout != null ? await req.timeout(timeout) : await req;
  }

  @override
  Future<http.Response> post(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
  }) async {
    final req = authProvider.authorizedRequest((token) async {
      return await http.post(url, headers: headers, body: body);
    });
    return timeout != null ? await req.timeout(timeout) : await req;
  }

  @override
  Future<http.Response> patch(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Object? body,
    Duration? timeout,
  }) async {
    final req = authProvider.authorizedRequest((token) async {
      return await http.patch(url, headers: headers, body: body);
    });
    return timeout != null ? await req.timeout(timeout) : await req;
  }

  @override
  Future<http.Response> delete(
    AuthProvider authProvider,
    Uri url, {
    Map<String, String>? headers,
    Duration? timeout,
  }) async {
    final req = authProvider.authorizedRequest((token) async {
      return await http.delete(url, headers: headers);
    });
    return timeout != null ? await req.timeout(timeout) : await req;
  }
}
