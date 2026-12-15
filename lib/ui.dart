import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

// Londoni brand colours (same as londoni.co.uk).
const Color kNavy = Color(0xFF0B2A4A);
const Color kNavy2 = Color(0xFF14325C);
const Color kGoldLight = Color(0xFFE8C873);
const Color kBg = Color(0xFFF3F6FA);
const Color kGold = Color(0xFFC9A227);

/// Language: English by default, Arabic on request (saved).
class L {
  static bool ar = false;
  static String t(String a, String e) => ar ? a : e;
  static Future<void> load() async => ar = Api.i.prefs.getString('lang') == 'ar';
  static Future<void> toggle() async {
    ar = !ar;
    await Api.i.prefs.setString('lang', ar ? 'ar' : 'en');
  }
}

const sizesAr = ['استوديو', 'غرفة نوم واحدة', 'غرفتا نوم', '3 غرف نوم', '4+ غرف', 'مكتب', 'محل تجاري', 'مطعم / مقهى', 'محطة وقود', 'مستودع / مصنع / مبنى', 'أخرى (حدّد)'];
const sizesEn = ['Studio', '1 bedroom', '2 bedrooms', '3 bedrooms', '4+ bedrooms', 'Office', 'Shop', 'Restaurant / café', 'Petrol station', 'Warehouse / factory / building', 'Other (please specify)'];
const typesAr = ['بعد إقامة قصيرة (Airbnb)', 'نهاية عقد إيجار', 'تنظيف عادي', 'تنظيف عميق', 'بعد أعمال البناء / الترميم', 'تنظيف مطبخ تجاري', 'أخرى (حدّد)'];
const typesEn = ['After short stay (Airbnb)', 'End of tenancy', 'Regular clean', 'Deep clean', 'After builders / renovation', 'Commercial kitchen clean', 'Other (please specify)'];
const checksAr = ['المطبخ', 'الحمّامات', 'الأسرّة والشراشف', 'الأرضيات والكنس', 'إفراغ النفايات', 'المناشف والمستلزمات'];
const checksEn = ['Kitchen', 'Bathrooms', 'Beds and sheets', 'Floors and hoovering', 'Bins emptied', 'Towels and supplies'];

/// Status lights, same colours as the website.
/// Rules the manager sets in the plugin (read from the server, so no app update is needed).
class Rules {
  static Map r = {};
  static bool get receiptPhoto => r['receipt_photo'] == true;
}

/// JSON number that may come as a string.
int toInt(dynamic x) => x is int ? x : int.tryParse('${x ?? ''}') ?? 0;

class St {
  /// true in the Cleaner app: status words from her side.
  static bool cleaner = false;
  static const order = ['new', 'sent', 'accepted', 'started', 'check', 'done', 'cancelled'];
  static Color color(String s) => switch (s) {
        'new' => const Color(0xFFD93636),
        'sent' => const Color(0xFF2F6FD6),
        'accepted' => const Color(0xFFE7B416),
        'started' => const Color(0xFFF07C1A),
        'check' => const Color(0xFF8A4FD8),
        'done' => const Color(0xFF2E9E5B),
        _ => Colors.grey,
      };
  static String name(String s) => switch (s) {
        'new' => L.t('جديد', 'New'),
        'sent' => cleaner ? L.t('جديد: اقبل أو ارفض', 'New – please answer') : L.t('أُرسل للمنظّف', 'Sent to cleaner'),
        'accepted' => L.t('مقبول', 'Accepted'),
        'started' => L.t('بدأ العمل', 'Started'),
        'check' => cleaner ? L.t('بانتظار المكتب', 'Waiting for the office') : L.t('بانتظار الموافقة', 'Waiting for check'),
        'done' => L.t('منتهٍ', 'Done'),
        'cancelled' => L.t('ملغى', 'Cancelled'),
        _ => s,
      };
}

/// UK date: 2026-12-12 -> 12/12/2026
String ukD(String? d) {
  if (d == null || d.length < 10) return d ?? '';
  return '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}';
}

String hm(int unix) {
  if (unix <= 0) return '';
  final t = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
  String two(int x) => x.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
}

Future<void> openUrl(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {}
}

void call(String phone) => openUrl('tel:${phone.replaceAll(' ', '')}');
void wa(String digits, [String text = '']) => openUrl('https://wa.me/$digits${text.isEmpty ? '' : '?text=${Uri.encodeComponent(text)}'}');
void maps(String addr) => openUrl('https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(addr)}');

void toast(BuildContext ctx, String msg, {bool err = false}) {
  ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(msg), backgroundColor: err ? Colors.red.shade700 : kNavy));
}

/// Runs an API call, shows the error if any. Returns true on success.
Future<bool> run(BuildContext ctx, Future<void> Function() f, {String? ok}) async {
  try {
    await f();
    if (ok != null && ctx.mounted) toast(ctx, ok);
    return true;
  } catch (e) {
    if (ctx.mounted) toast(ctx, '$e', err: true);
    return false;
  }
}

ThemeData appTheme() => ThemeData(
      useMaterial3: true,
      fontFamily: 'Outfit',
      scaffoldBackgroundColor: kBg,
      colorScheme: ColorScheme.fromSeed(seedColor: kNavy, primary: kNavy2, secondary: kGold, surface: Colors.white),
      appBarTheme: const AppBarTheme(
        backgroundColor: kNavy,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Outfit', color: kGoldLight, fontSize: 19, fontWeight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE3E8F0))),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: kNavy2,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: kNavy2,
          minimumSize: const Size(0, 44),
          side: const BorderSide(color: kNavy2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: kGoldLight,
        labelTextStyle: WidgetStateProperty.all(const TextStyle(fontFamily: 'Outfit', fontSize: 12, fontWeight: FontWeight.w600, color: kNavy)),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(backgroundColor: kGoldLight, foregroundColor: kNavy),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFD5DCE6))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: kNavy2, width: 1.6)),
      ),
    );

class StatusChip extends StatelessWidget {
  const StatusChip(this.st, {super.key});
  final String st;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: St.color(st), borderRadius: BorderRadius.circular(20)),
        child: Text(St.name(st), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
      );
}

/// Thumbnails; tap opens full size.
class PhotoRow extends StatelessWidget {
  const PhotoRow(this.photos, {super.key});
  final List photos;
  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (ctx, i) {
          final p = photos[i] as Map;
          return GestureDetector(
            onTap: () => Navigator.push(ctx, MaterialPageRoute(builder: (_) => _PhotoView(photos, i))),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network('${p['thumb'] ?? p['url']}', width: 84, height: 84, fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(width: 84, color: Colors.black12)),
            ),
          );
        },
      ),
    );
  }
}

/// Full-screen photos: swipe left/right, arrows, "2 / 5", pinch to zoom, next photos pre-loaded.
class _PhotoView extends StatefulWidget {
  const _PhotoView(this.photos, this.start);
  final List photos;
  final int start;
  @override
  State<_PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<_PhotoView> {
  late final PageController _pc = PageController(initialPage: widget.start);
  late int _i = widget.start;
  String _url(int i) => '${(widget.photos[i] as Map)['url']}';

  void _pre(int i) {
    for (final k in [i - 1, i + 1]) {
      if (k >= 0 && k < widget.photos.length) precacheImage(NetworkImage(_url(k)), context);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pre(_i);
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _go(int d) => _pc.animateToPage(_i + d, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final n = widget.photos.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, centerTitle: true, title: Text('${_i + 1} / $n')),
      body: Directionality(textDirection: TextDirection.ltr, child: Stack(children: [
        PageView.builder(
          controller: _pc,
          itemCount: n,
          onPageChanged: (i) {
            setState(() => _i = i);
            _pre(i);
          },
          itemBuilder: (_, i) => InteractiveViewer(
            maxScale: 4,
            child: Center(
              child: Image.network(
                _url(i),
                gaplessPlayback: true,
                loadingBuilder: (_, child, p) => p == null ? child : const Center(child: CircularProgressIndicator(color: Colors.white)),
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image, color: Colors.white54, size: 60),
              ),
            ),
          ),
        ),
        if (n > 1 && _i > 0)
          Align(alignment: Alignment.centerLeft, child: IconButton(iconSize: 40, color: Colors.white70, onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left))),
        if (n > 1 && _i < n - 1)
          Align(alignment: Alignment.centerRight, child: IconButton(iconSize: 40, color: Colors.white70, onPressed: () => _go(1), icon: const Icon(Icons.chevron_right))),
      ])),
    );
  }
}

class Section extends StatelessWidget {
  const Section(this.title, this.children, {super.key});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: kNavy)),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(40),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54, fontSize: 16)),
      );
}

/// Lines of a job: date, address, size/type, notes.
class JobInfo extends StatelessWidget {
  const JobInfo(this.j, {super.key, this.showCustomer = true});
  final Map j;
  final bool showCustomer;
  @override
  Widget build(BuildContext context) {
    Widget line(IconData i, String t) => t.trim().isEmpty
        ? const SizedBox.shrink()
        : Padding(padding: const EdgeInsets.only(bottom: 4), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(i, size: 18, color: kNavy), const SizedBox(width: 8), Expanded(child: Text(t))]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      line(Icons.event, '${ukD(j['date'])}  ${j['time'] ?? ''}'),
      line(Icons.place, '${j['addr'] ?? ''} ${j['pc'] ?? ''}'),
      line(Icons.home_work, [j['size'], j['type']].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
      if (showCustomer) line(Icons.person, [j['name'], j['phone']].where((x) => x != null && '$x'.isNotEmpty).join(' · ')),
      line(Icons.notes, '${j['notes'] ?? ''}'),
      if ('${j['price'] ?? ''}'.isNotEmpty) line(Icons.payments, '£${j['price']}${((j['fee'] as num?) ?? 0) > 0 ? ' + £${j['fee']} ${L.t('رسوم', 'fee')}' : ''}${'${j['paid'] ?? ''}'.isNotEmpty ? '  ✓ ${L.t('مدفوع', 'paid')} (${j['paid']})' : ''}')
      else if ('${j['est'] ?? ''}'.isNotEmpty) line(Icons.payments, '${L.t('تقديري', 'approx')} £${j['est']}'),
    ]);
  }
}

class LangButton extends StatelessWidget {
  const LangButton({super.key, required this.onChanged});
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () async {
          await L.toggle();
          onChanged();
        },
        child: Text(L.ar ? 'EN' : 'ع', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      );
}

/// Red "URGENT: next tenant waiting" tag on a job card.
class UrgentTag extends StatelessWidget {
  const UrgentTag({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: const Color(0xFFC53030), borderRadius: BorderRadius.circular(8)),
          child: Text('🚨 URGENT · ${L.t('المستأجر ينتظر', 'next tenant waiting')}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      );
}


/// "Version 1.2.0 · build 15" (build = GitHub build number, set by CI with --dart-define=BUILD=N).
const String kVersion = '1.3.0';
const String kBuild = String.fromEnvironment('BUILD', defaultValue: 'dev');
String get versionText => 'v$kVersion · build $kBuild';

class VersionText extends StatelessWidget {
  const VersionText({super.key, this.light = false});
  final bool light;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(8),
        child: Text(versionText, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 12, color: light ? Colors.white60 : Colors.black45)),
      );
}

/// Minutes a job took: from "started" to "check"/"done" (times kept by the server).
int jobMins(Map j) {
  final ts = (j['ts'] as Map?) ?? {};
  final a = (ts['started'] as num?)?.toInt() ?? 0;
  final b = ((ts['check'] ?? ts['done']) as num?)?.toInt() ?? 0;
  if (a == 0 || b <= a) return 0;
  return ((b - a) / 60).round().clamp(0, 16 * 60);
}

/// (jobs, minutes) finished since Monday 00:00 this week.
(int, int) weekWork(List jobs, {int? cleaner}) {
  final now = DateTime.now();
  final mon = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1)).millisecondsSinceEpoch ~/ 1000;
  var n = 0, m = 0;
  for (final x in jobs) {
    final j = x as Map;
    if (cleaner != null && (j['cl'] as num?)?.toInt() != cleaner) continue;
    final ts = (j['ts'] as Map?) ?? {};
    final end = ((ts['check'] ?? ts['done']) as num?)?.toInt() ?? 0;
    if (end < mon) continue;
    n++;
    m += jobMins(j);
  }
  return (n, m);
}

String hrs(int mins) => L.t('${mins ~/ 60}س ${mins % 60}د', '${mins ~/ 60}h ${mins % 60}m');


/// Big home-page button: icon, title, one line under it, optional red badge.
class HomeTile extends StatelessWidget {
  const HomeTile({super.key, required this.icon, required this.label, required this.onTap, this.sub = '', this.badge = 0});
  final IconData icon;
  final String label;
  final String sub;
  final int badge;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: const Color(0xFFFFF6DC), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, color: kNavy2, size: 26),
                ),
                const Spacer(),
                if (badge > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFC53030), borderRadius: BorderRadius.circular(12)),
                    child: Text('$badge', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: kNavy)),
                if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.black54)),
              ]),
            ]),
          ),
        ),
      );
}

/// How a cleaner is paid, in words: "£12/hour", "£40 per job", "£400 a week, paid Friday".
String payText(Map? p) {
  if (p == null || '${p['rate'] ?? ''}'.isEmpty || '${p['rate']}' == '0') return L.t('لم يحدد الأجر', 'Pay not set');
  final r = '£${p['rate']}';
  switch ('${p['type']}') {
    case 'hour':
      return L.t('$r بالساعة', '$r an hour');
    case 'salary':
      final week = p['period'] != 'month';
      final dayN = (p['payday'] as num?)?.toInt() ?? 5;
      const wd = ['', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
      const wdAr = ['', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
      return week
          ? L.t('راتب $r أسبوعيًا، يوم القبض ${wdAr[dayN.clamp(1, 7)]}', '$r salary a week, paid ${wd[dayN.clamp(1, 7)]}')
          : L.t('راتب $r شهريًا، يوم القبض $dayN من الشهر', '$r salary a month, paid on day $dayN');
    default:
      return L.t('$r لكل عمل', '$r per job');
  }
}

/// Next pay day for a salary, as yyyy-mm-dd.
String nextPayday(Map p) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final n = (p['payday'] as num?)?.toInt() ?? 5;
  DateTime d;
  if (p['period'] == 'month') {
    d = DateTime(now.year, now.month, n.clamp(1, 28));
    if (d.isBefore(today)) d = DateTime(now.year, now.month + 1, n.clamp(1, 28));
  } else {
    d = today.add(Duration(days: (n.clamp(1, 7) - now.weekday + 7) % 7));
  }
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Earned this week and this month (piece / hour). Salary: the fixed amount.
(double, double) earnings(Map? p, List jobs, {int? cleaner}) {
  if (p == null) return (0, 0);
  final rate = double.tryParse('${p['rate'] ?? ''}') ?? 0;
  final now = DateTime.now();
  final mon = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1)).millisecondsSinceEpoch ~/ 1000;
  final m1 = DateTime(now.year, now.month, 1).millisecondsSinceEpoch ~/ 1000;
  if (p['type'] == 'salary') return p['period'] == 'month' ? (rate * 12 / 52, rate) : (rate, rate * 52 / 12);
  double w = 0, m = 0;
  for (final x in jobs) {
    final j = x as Map;
    if (cleaner != null && (j['cl'] as num?)?.toInt() != cleaner) continue;
    final ts = (j['ts'] as Map?) ?? {};
    final end = ((ts['check'] ?? ts['done']) as num?)?.toInt() ?? 0;
    if (end == 0) continue;
    final v = p['type'] == 'hour' ? rate * jobMins(j) / 60 : rate;
    if (end >= mon) w += v;
    if (end >= m1) m += v;
  }
  return (w, m);
}

/// 2026-12-15
String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// "Coming soon" service (e.g. mobile car wash). Text and on/off come from the website
/// (WP admin › 🌐 Website). It can't be booked yet: a tap only says so.
class SoonCard extends StatefulWidget {
  const SoonCard(this.s, {super.key});
  final Map s;
  @override
  State<SoonCard> createState() => _SoonCardState();
}

class _SoonCardState extends State<SoonCard> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final raw = '${widget.s[L.ar ? 'ar' : 'en'] ?? widget.s['en'] ?? ''}'.replaceFirst(RegExp(r'^\s*🚗\s*'), '');
    final url = '${widget.s['url'] ?? ''}';
    return AnimatedBuilder(
      animation: _a,
      builder: (_, __) {
        final v = _a.value;
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(
              begin: Alignment(-1 + v, 0),
              end: Alignment(1 + v, 0),
              colors: const [Color(0xFFFF3D6E), Color(0xFFFFB800), Color(0xFF22C3A6), Color(0xFF3A7BFF)],
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              toast(context, L.t('قريباً إن شاء الله، ما يتحجز بعد 🙏', 'Coming soon. It can’t be booked yet 🙏'));
              if (url.isNotEmpty) openUrl(url);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Transform.translate(offset: Offset(0, -4 * v), child: Transform.rotate(angle: (v - .5) * .2, child: const Text('🚗', style: TextStyle(fontSize: 30)))),
                const SizedBox(width: 12),
                Expanded(child: Text(raw, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15, shadows: [Shadow(blurRadius: 2, color: Colors.black26)]))),
                Transform.scale(
                  scale: 1 + .1 * v,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                    child: Text(L.t('قريباً', 'COMING SOON'), style: const TextStyle(color: Color(0xFFE0245E), fontWeight: FontWeight.w800, fontSize: 11)),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
