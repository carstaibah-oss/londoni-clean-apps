// Real push notifications (Firebase Cloud Messaging).
// The phone's FCM token is sent to the server (POST lc/v1/fcm); the server sends the
// notification through Firebase with the app's own chime (channel "lc_jobs", Android side).
import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';

class Push {
  static final msgKey = GlobalKey<ScaffoldMessengerState>();
  static final _ev = StreamController<Map<String, dynamic>>.broadcast();

  /// Fires when a notification arrives while the app is open, or when one is tapped.
  static Stream<Map<String, dynamic>> get events => _ev.stream;
  static bool _ready = false;
  static String? _tok;
  static void Function(Map<String, dynamic>)? onOpen;

  /// Customer app: offers & greetings on by default; the customer can switch them off.
  static bool get offers => Api.i.prefs.getBool('mkt') ?? true;
  static Future<void> setOffers(bool v) async {
    await Api.i.prefs.setBool('mkt', v);
    await register();
  }

  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (_) {
      return; // built without google-services.json: no push, the apps still poll
    }
    final m = FirebaseMessaging.instance;
    try {
      await m.requestPermission(alert: true, sound: true, badge: true);
    } catch (_) {}
    FirebaseMessaging.onMessage.listen((r) {
      final n = r.notification;
      HapticFeedback.heavyImpact();
      if (n != null) {
        // Same notification as when the app is closed: banner on top + the app's chime.
        final j = '${r.data['job'] ?? ''}', o = '${r.data['open'] ?? ''}';
        _show(n.title ?? '', n.body ?? '', j.isNotEmpty ? j : (o.isNotEmpty ? 'open:$o' : ''));
        msgKey.currentState?.showSnackBar(SnackBar(
          content: Text([n.title, n.body].whereType<String>().join('\n')),
          duration: const Duration(seconds: 6),
        ));
      }
      _ev.add(r.data);
    });
    FirebaseMessaging.onMessageOpenedApp.listen((r) => _opened(r.data));
    final first = await m.getInitialMessage();
    if (first != null) Future.delayed(const Duration(milliseconds: 800), () => _opened(first.data));
    m.onTokenRefresh.listen((t) {
      _tok = t;
      register();
    });
  }

  static const _native = MethodChannel('lc/notify');
  static Future<void> _show(String title, String body, String job) async {
    _native.setMethodCallHandler((c) async {
      if (c.method == 'open') _opened({'job': '${c.arguments ?? ''}'});
    });
    try {
      await _native.invokeMethod('show', {'title': title, 'body': body, 'job': job});
    } catch (_) {
      SystemSound.play(SystemSoundType.alert);
    }
  }

  /// Job a tapped notification is about; the staff home screens open it.
  static int? pendingJob;
  static final _open = StreamController<int>.broadcast();
  static Stream<int> get opens => _open.stream;

  /// Manager page a tapped notification points to (clients, messages, receipts, planner, cleaners).
  static String? pendingPage;
  static final _page = StreamController<String>.broadcast();
  static Stream<String> get pages => _page.stream;
  static String? takePage() {
    final p = pendingPage;
    pendingPage = null;
    return p;
  }

  /// Open what a notification points to (also used by the 🔔 list).
  static void open(Map<String, dynamic> d) => _opened(d);

  static void _opened(Map<String, dynamic> d) {
    final j = '${d['job'] ?? ''}';
    if (j.startsWith('open:')) d = {...d, 'job': '', 'open': j.substring(5)};
    _ev.add(d);
    final pg = '${d['open'] ?? ''}';
    if (pg.isNotEmpty) {
      pendingPage = pg;
      _page.add(pg);
    }
    final id = int.tryParse('${d['job'] ?? ''}');
    if (id != null && id > 0) {
      pendingJob = id;
      _open.add(id);
    }
    onOpen?.call(d);
  }

  /// Take the pending job once (null if none).
  static int? takeJob() {
    final j = pendingJob;
    pendingJob = null;
    return j;
  }

  /// Tell the server this phone's token. Staff apps: for the signed-in user.
  /// Book app: for every booking kept on this phone (status tokens).
  static Future<void> register({List<String>? bookings}) async {
    if (!_ready) return;
    try {
      _tok ??= await FirebaseMessaging.instance.getToken();
      if (_tok == null) return;
      final b = <String, dynamic>{'tok': _tok!, 'app': appFlavor ?? 'book'};
      if (bookings != null && bookings.isNotEmpty) b['t'] = bookings;
      if ((appFlavor ?? 'book') == 'book') b['mkt'] = offers ? '1' : '0';
      await Api.i.post('fcm', b);
    } catch (_) {}
  }

  /// Before logging out: stop notifications for this phone.
  static Future<void> unregister() async {
    if (!_ready || _tok == null) return;
    try {
      await Api.i.post('fcm', {'tok': _tok!, 'off': '1'});
    } catch (_) {}
  }
}
