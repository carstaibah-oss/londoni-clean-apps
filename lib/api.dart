import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'push.dart';
import 'ui.dart' show L;

/// The company the app works with when nothing else was chosen.
const String kHost = 'clean.londoni.co.uk';

class ApiError implements Exception {
  ApiError(this.message, [this.status = 0]);
  final String message;
  final int status;
  @override
  String toString() => message;
}

/// Talks to the Londoni Clean REST API (lc/v1) of the chosen company's website
/// (clean.londoni.co.uk unless the user connected the app to another company).
class Api {
  Api._();
  static final Api i = Api._();

  SharedPreferences? _p;
  String? token;
  Map<String, dynamic>? me;

  /// Company website: host plus an optional folder, e.g. "example.com" or "example.com/wp".
  String host = kHost;
  String get company => _p?.getString('company') ?? '';
  bool get isDefaultHost => host == kHost;

  Future<void> init() async {
    _p = await SharedPreferences.getInstance();
    host = _p!.getString('host') ?? kHost;
    token = _p!.getString('token');
    final m = _p!.getString('me');
    if (m != null) me = jsonDecode(m) as Map<String, dynamic>;
  }

  SharedPreferences get prefs => _p!;
  bool get loggedIn => token != null;

  Uri _u(String path, [Map<String, String>? q]) => apiUri(host, path, q);

  static Uri apiUri(String h, String path, [Map<String, String>? q]) {
    final i = h.indexOf('/');
    final dom = i < 0 ? h : h.substring(0, i);
    final dir = i < 0 ? '' : h.substring(i);
    return Uri.https(dom, '$dir/wp-json/lc/v1/$path', q);
  }

  /// "https://www.Example.com/wp/in/abc" -> "www.example.com/wp" (null if it is not a web address).
  static String? cleanHost(String input) {
    var t = input.trim();
    if (t.isEmpty) return null;
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null || !u.host.contains('.')) return null;
    final seg = u.pathSegments.where((x) => x.isNotEmpty).toList();
    const stops = {'in', 's', 'board', 'app', 'book', 'rate', 'wp-json', 'wp-admin'};
    final keep = <String>[];
    for (final x in seg) {
      if (stops.contains(x)) break;
      keep.add(x);
    }
    return [u.host.toLowerCase(), ...keep].join('/');
  }

  /// One-time login code inside a pasted WhatsApp link (".../in/<32 letters>").
  static String? linkCode(String input) => RegExp(r'/in/([A-Za-z0-9]{32})').firstMatch(input)?.group(1);

  /// Checks that the website runs Londoni Clean, then makes it this app's company.
  /// Logs out first when the company changes. Returns the company name.
  Future<String> connect(String input) async {
    final h = cleanHost(input);
    if (h == null) throw ApiError(L.t('اكتب رابط موقع الشركة، مثل example.com', "Type the company's website, like example.com"));
    dynamic j;
    try {
      final r = await http.get(apiUri(h, 'cfg'), headers: {'Accept': 'application/json'}).timeout(const Duration(seconds: 20));
      j = r.statusCode == 200 ? jsonDecode(utf8.decode(r.bodyBytes)) : null;
    } catch (_) {
      j = null;
    }
    if (j is! Map || j['company'] == null) {
      throw ApiError(L.t('لم نجد نظام التنظيف على هذا الموقع. تأكد من الرابط.', 'This website does not run the cleaning system. Check the link.'));
    }
    final name = '${j['company']}';
    if (h != host) {
      if (token != null) await logout();
      host = h;
      await prefs.setString('host', h);
    }
    await prefs.setString('company', name);
    return name;
  }

  /// For images that need the login (private papers).
  Map<String, String> get authHeaders => _h;
  Uri uri(String path, [Map<String, String>? q]) => _u(path, q);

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
    unawaited(Push.register()); // notifications start right after the first login, not only after a restart
  }

  Future<void> login(String phone, String pin, {String app = ''}) async =>
      _save((await post('tlogin', {'phone': phone, 'pin': pin, 'dev': 'android', 'app': app})) as Map<String, dynamic>);

  /// Book app: a letting agent / office logs in (phone or e-mail + password). Uses the same saved token.
  Future<void> officeLogin(String who, String pin) async {
    final j = (await post('ologin', {'who': who, 'pin': pin, 'dev': 'android'})) as Map;
    await _save({'token': j['token'], 'me': {'office': true, 'name': j['name'] ?? ''}});
  }

  bool get isOffice => token != null && me?['office'] == true;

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
