import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'push.dart';

const String kHost = 'clean.londoni.co.uk';

class ApiError implements Exception {
  ApiError(this.message, [this.status = 0]);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// Talks to the Londoni Clean REST API (lc/v1) on clean.londoni.co.uk.
class Api {
  Api._();
  static final Api i = Api._();

  SharedPreferences? _p;
  String? token;
  Map<String, dynamic>? me;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    token = _p!.getString('token');
    final m = _p!.getString('me');
    if (m != null) me = jsonDecode(m) as Map<String, dynamic>;
  }

  SharedPreferences get prefs => _p!;
  bool get loggedIn => token != null;

  Uri _u(String path, [Map<String, String>? q]) => Uri.https(kHost, '/wp-json/lc/v1/$path', q);

  Map<String, String> get _h => {
        'Accept': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  dynamic _read(http.Response r) {
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      throw ApiError('Server error (${r.statusCode})', r.statusCode);
    }
    if (r.statusCode >= 400) {
      if (r.statusCode == 401 && token != null) {
        _clear();
        throw ApiError('Please log in again / سجّل الدخول من جديد', 401);
      }
      final msg = j is Map && j['message'] is String ? j['message'] as String : 'Error ${r.statusCode}';
      throw ApiError(msg, r.statusCode);
    }
    return j;
  }

  Future<dynamic> get(String path, [Map<String, String>? q]) async {
    try {
      return _read(await http.get(_u(path, q), headers: _h).timeout(const Duration(seconds: 25)));
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError('No internet connection / لا يوجد اتصال بالإنترنت');
    }
  }

  /// Form-encoded POST. Lists become key[]=a&key[]=b, like the website sends.
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) async {
    final parts = <String>[];
    (body ?? {}).forEach((k, v) {
      if (v == null) return;
      if (v is List) {
        for (final x in v) {
          parts.add('${Uri.encodeQueryComponent('$k[]')}=${Uri.encodeQueryComponent('$x')}');
        }
      } else {
        parts.add('${Uri.encodeQueryComponent(k)}=${Uri.encodeQueryComponent('$v')}');
      }
    });
    try {
      return _read(await http
          .post(_u(path), headers: {..._h, 'Content-Type': 'application/x-www-form-urlencoded'}, body: parts.join('&'))
          .timeout(const Duration(seconds: 30)));
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError('No internet connection / لا يوجد اتصال بالإنترنت');
    }
  }

  Future<dynamic> upload(String path, Map<String, String> fields, String filePath) async {
    final req = http.MultipartRequest('POST', _u(path))
      ..headers.addAll(_h)
      ..fields.addAll(fields)
      ..files.add(await http.MultipartFile.fromPath('file', filePath));
    try {
      final s = await req.send().timeout(const Duration(seconds: 120));
      return _read(await http.Response.fromStream(s));
    } on ApiError {
      rethrow;
    } catch (_) {
      throw ApiError('Upload failed, check the internet / فشل الرفع، تحقق من الإنترنت');
    }
  }

  Future<void> _save(Map<String, dynamic> j) async {
    token = j['token'] as String;
    me = (j['me'] as Map).cast<String, dynamic>();
    await prefs.setString('token', token!);
    await prefs.setString('me', jsonEncode(me));
  }

  Future<void> login(String phone, String pin) async =>
      _save((await post('tlogin', {'phone': phone, 'pin': pin, 'dev': 'android'})) as Map<String, dynamic>);

  Future<void> loginLink(String code) async =>
      _save((await post('tin', {'code': code, 'dev': 'android'})) as Map<String, dynamic>);

  Future<void> refreshMe() async {
    me = (await get('me') as Map).cast<String, dynamic>();
    await prefs.setString('me', jsonEncode(me));
  }

  void _clear() {
    token = null;
    me = null;
    prefs.remove('token');
    prefs.remove('me');
  }

  Future<void> logout() async {
    await Push.unregister();
    try {
      await post('tout');
    } catch (_) {}
    _clear();
  }
}
