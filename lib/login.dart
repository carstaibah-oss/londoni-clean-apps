import 'package:flutter/material.dart';

import 'api.dart';
import 'company.dart';
import 'ui.dart';

/// Phone + password login, or a one-time WhatsApp login link (linkCode).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.linkCode, required this.manager, required this.onDone, required this.onLang});
  final String? linkCode;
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
      await Api.i.login(_phone.text.trim(), _pin.text);
      widget.onDone();
    } catch (e) {
      setState(() => _err = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
              const SizedBox(height: 16),
              if (widget.linkCode != null && _busy)
                const Center(child: CircularProgressIndicator(color: kGold))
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
                        onSubmitted: (_) => _login(),
                        decoration: InputDecoration(
                          labelText: L.t('كلمة السر', 'Password'),
                          prefixIcon: const Icon(Icons.lock),
                          suffixIcon: IconButton(icon: Icon(_hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => _hide = !_hide)),
                        ),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(onPressed: _busy ? null : _login, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(L.t('دخول', 'Log in'))),
                      TextButton(onPressed: _busy ? null : _forgot, child: Text(L.t('نسيت كلمة السر؟', 'Forgot password?'))),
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
                L.t('أول مرة؟ افتح رابط الدخول الذي أرسله لك المدير على واتساب (أو الصقه من «تغيير» فوق)، ثم اختر كلمة سرك من «حسابي».',
                    'First time? Open the login link your manager sent you on WhatsApp (or paste it under "Change" above), then choose your password in "My account".'),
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
    final min = (me['min'] ?? 6) as int;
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
      ]),
    );
  }
}
