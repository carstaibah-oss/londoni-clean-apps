// Londoni Clean native apps: one code base, three apps (build flavors).
//   manager -> Manager app (board, dispatch, review, cleaners, settings)
//   cleaner -> Cleaner app (my jobs, photos, checklist, finish)
//   book    -> Customer app (book a clean, follow it, pay, rate)
// Data comes from the Londoni Clean REST API on clean.londoni.co.uk.
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'book.dart';
import 'cleaner.dart';
import 'login.dart';
import 'manager.dart';
import 'ui.dart';

String get flavor => appFlavor ?? 'book';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: kNavy, statusBarIconBrightness: Brightness.light));
  await Api.i.init();
  await L.load();
  runApp(const CleanApp());
}

class CleanApp extends StatefulWidget {
  const CleanApp({super.key});
  @override
  State<CleanApp> createState() => _CleanAppState();
}

class _CleanAppState extends State<CleanApp> {
  final _nav = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _sub;
  String? _pendingLink;

  @override
  void initState() {
    super.initState();
    _links();
  }

  Future<void> _links() async {
    final al = AppLinks();
    try {
      final u = await al.getInitialLink();
      if (u != null) _handle(u);
    } catch (_) {}
    _sub = al.uriLinkStream.listen(_handle);
  }

  /// https://clean.londoni.co.uk/in/<code>  -> one-time login link from WhatsApp
  /// https://clean.londoni.co.uk/s/<token>  -> customer's booking status
  void _handle(Uri u) {
    if (u.host != kHost || u.pathSegments.length < 2) return;
    final a = u.pathSegments[0], b = u.pathSegments[1];
    if (a == 'in' && flavor != 'book') {
      setState(() => _pendingLink = b);
    } else if (a == 's' && flavor == 'book') {
      Bookings.add(b).then((_) => _nav.currentState?.push(MaterialPageRoute(builder: (_) => StatusPage(token: b))));
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    Widget home;
    if (flavor == 'book') {
      home = BookHome(onLang: _refresh);
    } else if (_pendingLink != null || !Api.i.loggedIn) {
      final code = _pendingLink;
      home = LoginPage(
        key: ValueKey(code),
        linkCode: code,
        manager: flavor == 'manager',
        onDone: () => setState(() => _pendingLink = null),
        onLang: _refresh,
      );
    } else if (flavor == 'manager') {
      home = ManagerHome(onLogout: _refresh, onLang: _refresh);
    } else {
      home = CleanerHome(onLogout: _refresh, onLang: _refresh);
    }
    return MaterialApp(
      navigatorKey: _nav,
      debugShowCheckedModeBanner: false,
      title: flavor == 'manager' ? 'Clean Manager' : (flavor == 'cleaner' ? 'Cleaner' : 'Book Clean'),
      theme: appTheme(),
      builder: (ctx, child) => Directionality(textDirection: L.ar ? TextDirection.rtl : TextDirection.ltr, child: child!),
      home: home,
    );
  }
}
