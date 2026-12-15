import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

const Color kNavy = Color(0xFF0F2A4A);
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
class St {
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
        'sent' => L.t('أُرسل للمنظّف', 'Sent to cleaner'),
        'accepted' => L.t('مقبول', 'Accepted'),
        'started' => L.t('بدأ العمل', 'Started'),
        'check' => L.t('بانتظار الموافقة', 'Waiting for check'),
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
      colorScheme: ColorScheme.fromSeed(seedColor: kNavy, primary: kNavy, secondary: kGold),
      appBarTheme: const AppBarTheme(backgroundColor: kNavy, foregroundColor: Colors.white),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: kNavy, minimumSize: const Size(0, 46))),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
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

class _PhotoView extends StatelessWidget {
  const _PhotoView(this.photos, this.start);
  final List photos;
  final int start;
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black),
        body: PageView(
          controller: PageController(initialPage: start),
          children: [for (final p in photos) InteractiveViewer(child: Center(child: Image.network('${(p as Map)['url']}')))],
        ),
      );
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
      if ('${j['price'] ?? ''}'.isNotEmpty) line(Icons.payments, '£${j['price']}${'${j['paid'] ?? ''}'.isNotEmpty ? '  ✓ ${L.t('مدفوع', 'paid')} (${j['paid']})' : ''}')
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
