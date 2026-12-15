import 'package:flutter/material.dart';

import 'api.dart';
import 'company.dart';
import 'ui.dart';

/// Phone + password login, or a one-time WhatsApp login link (linkCode).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.linkCode, this.openJoin = false, required this.manager, required this.onDone, required this.onLang});
  final String? linkCode;
  /// Opened from the QR poster of an agency office: go straight to the sign-up screen.
  final bool openJoin;
  final bool manager;
  final VoidCallback onDone;
  final VoidCallback onLang;
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _phone = TextEditingController();
  final _pin = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    if (widget.linkCode != null) WidgetsBinding.instance.addPostFrameCallback((_) => _useLink());
    if (widget.openJoin && widget.linkCode == null) WidgetsBinding.instance.addPostFrameCallback((_) => _join());
  }

  Future<void> _useLink([String? code]) async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      if (Api.i.loggedIn) await Api.i.logout();
      await Api.i.loginLink(code ?? widget.linkCode!);
      widget.onDone();
    } catch (e) {
      setState(() => _err = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _company() async {
    final r = await showCompanySheet(context);
    if (r == null || !mounted) return;
    setState(() {});
    if (r.code != null) _useLink(r.code);
  }

  Future<void> _login() async {
    if (_phone.text.trim().isEmpty || _pin.text.isEmpty) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await Api.i.login(_phone.text.trim(), _pin.text, app: widget.manager ? 'manager' : 'cleaner');
      widget.onDone();
    } on ApiError catch (e) {
      if (e.status == 404 && !widget.manager) {
        if (mounted) setState(() => _busy = false);
        await _newNumber();
        return;
      }
      setState(() => _err = '$e');
    } catch (e) {
      setState(() => _err = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// A sign-up waiting for the office: try to log in with what the cleaner typed when signing up.
  Future<void> _check() async {
    final ph = Api.i.prefs.getString('join_phone') ?? '', pin = Api.i.prefs.getString('join_pin') ?? '';
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await Api.i.login(ph, pin);
      await Api.i.prefs.remove('join_phone');
      await Api.i.prefs.remove('join_pin');
      widget.onDone();
    } on ApiError catch (e) {
      if (e.status == 403 && e.message.contains('approve')) {
        setState(() => _err = L.t('لسه ما وافقت الشركة. حاول بعدين.', 'The office has not approved it yet. Try again later.'));
      } else {
        await Api.i.prefs.remove('join_phone');
        await Api.i.prefs.remove('join_pin');
        setState(() => _err = '$e');
      }
    } catch (e) {
      setState(() => _err = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Unknown number in the Cleaner app: ask only her name, then send the sign-up with the same phone + PIN.
  Future<void> _newNumber() async {
    final name = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (x) => AlertDialog(
        title: Text(L.t('أهلًا! رقمك جديد', 'Welcome! New number')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(L.t('اكتبي اسمك، ونرسل طلبك للشركة.', 'Write your name and we send your sign-up to the office.')),
          const SizedBox(height: 10),
          TextField(controller: name, autofocus: true, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: L.t('اسمك', 'Your name'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x, false), child: Text(L.t('إلغاء', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(x, true), child: Text(L.t('أرسل', 'Send'))),
        ],
      ),
    );
    if (go != true || name.text.trim().length < 2 || !mounted) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await Api.i.post('join', {'name': name.text.trim(), 'phone': _phone.text.trim(), 'pin': _pin.text, 'office': Api.i.prefs.getString('join_office') ?? ''});
      await Api.i.prefs.setString('join_phone', _phone.text.trim());
      await Api.i.prefs.setString('join_pin', _pin.text);
    } catch (e) {
      _err = '$e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    final ok = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const JoinPage()));
    if (ok == true && mounted) setState(() => _err = null);
  }

  Future<void> _forgot() async {
    if (_phone.text.trim().isEmpty) {
      setState(() => _err = L.t('اكتب رقم هاتفك أولًا', 'Type your phone number first'));
      return;
    }
    await run(context, () => Api.i.post('forgot', {'phone': _phone.text.trim()}),
        ok: L.t('أخبرنا المدير. سيرسل لك رابط دخول جديدًا على واتساب.', 'We told your manager. They will send you a new login link on WhatsApp.'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kNavy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Align(alignment: AlignmentDirectional.centerEnd, child: LangButton(onChanged: () {
                setState(() {});
                widget.onLang();
              })),
              const Icon(Icons.cleaning_services, color: kGold, size: 72),
              const SizedBox(height: 12),
              Text(widget.manager ? L.t('تطبيق المدير', 'Manager app') : L.t('تطبيق المنظّف', 'Cleaner app'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Center(child: CompanyChip(dark: true, onTap: _company)),
              const VersionText(light: true),
              const SizedBox(height: 16),
              if (widget.linkCode != null && _busy)
                const Center(child: CircularProgressIndicator(color: kGold))
              else if (!widget.manager && Api.i.prefs.getString('join_phone') != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Icon(Icons.hourglass_top, color: kGold, size: 40),
                      const SizedBox(height: 8),
                      Text(L.t('طلبك وصل للشركة ✓', 'The office got your sign-up ✓'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(L.t('ننتظر موافقتهم. بعد الموافقة اضغط «تحقق» وتدخل مباشرة.', 'Waiting for them to approve it. Then tap "Check" to log in.'), textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(onPressed: _busy ? null : _check, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(L.t('تحقق', 'Check'))),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                await Api.i.prefs.remove('join_phone');
                                await Api.i.prefs.remove('join_pin');
                                setState(() => _err = null);
                              },
                        child: Text(L.t('عندي حساب، أدخل بالرقم وكلمة السر', 'I have an account: log in')),
                      ),
                    ]),
                  ),
                )
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextField(controller: _phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('رقم الهاتف', 'Phone number'), prefixIcon: const Icon(Icons.phone))),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pin,
                        obscureText: _hide,
                        textDirection: TextDirection.ltr,
                        keyboardType: widget.manager ? TextInputType.visiblePassword : TextInputType.number,
                        onSubmitted: (_) => _login(),
                        decoration: InputDecoration(
                          labelText: widget.manager ? L.t('كلمة السر', 'Password') : L.t('الرقم السري (4 إلى 6 أرقام)', 'PIN (4 to 6 digits)'),
                          prefixIcon: const Icon(Icons.lock),
                          suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _busy ? null : _login, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(L.t('دخول', 'Log in'))),
                      TextButton(onPressed: _busy ? null : _forgot, child: Text(L.t('نسيت كلمة السر؟', 'Forgot password?'))),
                      if (!widget.manager) ...[
                        const Divider(),
                        OutlinedButton.icon(onPressed: _busy ? null : _join, icon: const Icon(Icons.person_add), label: Text(L.t('سجّل كمنظّف جديد', 'Sign up as a new cleaner'))),
                      ],
                    ]),
                  ),
                ),
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_err!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFB4AB))),
                ),
              const SizedBox(height: 16),
              Text(
                widget.manager
                    ? L.t('أول مرة؟ افتح رابط الدخول الذي وصلك على واتساب.', 'First time? Open the login link you got on WhatsApp.')
                    : L.t('أول مرة؟ اكتبي رقمك واختاري رقمًا سريًا من 4 إلى 6 أرقام، واضغطي «دخول». تبقين داخلة دائمًا.',
                        'First time? Type your phone number, choose a 4 to 6 digit PIN and tap "Log in". You stay logged in.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Set phone + password (used from cleaner and manager "My account").
class AccountSheet extends StatefulWidget {
  const AccountSheet({super.key, required this.onLogout});
  final VoidCallback onLogout;
  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet> {
  final _phone = TextEditingController(text: '${Api.i.me?['phone'] ?? ''}');
  final _pin = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final me = Api.i.me ?? {};
    final min = me['min'] == null ? 6 : toInt(me['min']);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${me['name'] ?? ''}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        Text('🏢 ${Api.i.company.isNotEmpty ? Api.i.company : Api.i.host}', style: const TextStyle(color: Colors.black54)),
        Text(me['pin'] == true ? L.t('لديك كلمة سر ✓', 'You have a password ✓') : L.t('اختر كلمة سر لتدخل بها لاحقًا', 'Choose a password to log in next time')),
        const SizedBox(height: 12),
        TextField(controller: _phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('رقم الهاتف', 'Phone number'))),
        const SizedBox(height: 10),
        TextField(controller: _pin, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('كلمة سر جديدة ($min أحرف على الأقل)', 'New password (at least $min characters)'))),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            final ok = await run(context, () async {
              await Api.i.post('mypin', {'phone': _phone.text.trim(), 'pin': _pin.text});
              await Api.i.refreshMe();
            }, ok: L.t('تم الحفظ ✓', 'Saved ✓'));
            if (ok && context.mounted) Navigator.pop(context);
          },
          child: Text(L.t('حفظ', 'Save')),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          onPressed: () async {
            await Api.i.logout();
            if (context.mounted) Navigator.pop(context);
            widget.onLogout();
          },
          label: Text(L.t('تسجيل الخروج', 'Log out')),
        ),
        const VersionText(),
      ]),
    );
  }
}


/// New cleaner signs up: name, phone, password. The office approves it on the board.
class JoinPage extends StatefulWidget {
  const JoinPage({super.key});
  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> {
  final _name = TextEditingController(), _phone = TextEditingController(), _pin = TextEditingController(), _pin2 = TextEditingController();
  bool _busy = false, _hide = true;
  String? _err;

  Future<void> _send() async {
    final name = _name.text.trim(), phone = _phone.text.trim(), pin = _pin.text;
    String? e;
    if (name.length < 2 || phone.length < 9) e = L.t('اكتب اسمك ورقم هاتفك', 'Write your name and phone number');
    if (e == null && pin.length < 4) e = L.t('الرقم السري 4 أرقام على الأقل', 'PIN: at least 4 digits');
    if (e == null && pin != _pin2.text) e = L.t('كلمتا السر غير متطابقتين', 'The two passwords are different');
    if (e != null) return setState(() => _err = e);
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await Api.i.post('join', {'name': name, 'phone': phone, 'pin': pin, 'office': Api.i.prefs.getString('join_office') ?? ''});
      await Api.i.prefs.setString('join_phone', phone);
      await Api.i.prefs.setString('join_pin', pin);
      if (mounted) Navigator.pop(context, true);
    } catch (x) {
      setState(() => _err = '$x');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final co = Api.i.company.isNotEmpty ? Api.i.company : Api.i.host;
    return Scaffold(
      appBar: AppBar(title: Text(L.t('سجّل كمنظّف', 'Sign up as a cleaner'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(L.t('ستنضم إلى: $co', 'You are joining: $co'), style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: L.t('اسمك', 'Your name'), prefixIcon: const Icon(Icons.person))),
        const SizedBox(height: 10),
        TextField(controller: _phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: L.t('رقم الهاتف (واتساب)', 'Phone number (WhatsApp)'), prefixIcon: const Icon(Icons.phone))),
        const SizedBox(height: 10),
        TextField(
          controller: _pin,
          obscureText: _hide,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: L.t('اختر رقمًا سريًا (4 إلى 6 أرقام)', 'Choose a PIN (4 to 6 digits)'),
            prefixIcon: const Icon(Icons.lock),
            suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
          ),
        ),
        const SizedBox(height: 10),
        TextField(controller: _pin2, obscureText: _hide, keyboardType: TextInputType.number, textDirection: TextDirection.ltr, onSubmitted: (_) => _send(), decoration: InputDecoration(labelText: L.t('اكتب كلمة السر مرة ثانية', 'Type the password again'), prefixIcon: const Icon(Icons.lock_outline))),
        if (_err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err!, style: const TextStyle(color: Colors.red))),
        const SizedBox(height: 16),
        FilledButton(onPressed: _busy ? null : _send, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(L.t('أرسل الطلب', 'Send'))),
        const SizedBox(height: 8),
        Text(L.t('الشركة توافق على طلبك، وبعدها تدخل بالرقم وكلمة السر.', 'The office approves your sign-up, then you log in with your phone and password.'), style: const TextStyle(color: Colors.black54)),
      ]),
    );
  }
}
