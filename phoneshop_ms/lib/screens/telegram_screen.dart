import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../components/common.dart';
import '../components/store_app_bar.dart';
import '../components/ux.dart';
import '../data/api_service.dart';
import '../hooks/language.dart';
import '../theme/app_theme.dart';

const _telegramBlue = Color(0xFF229ED9);

// Order updates on Telegram: "Connect" opens the shop bot with a one-time
// link, and the page turns to "connected" as soon as Start is pressed there.
// The admin also sees who on the team gets the shop's alerts.
class TelegramScreen extends StatefulWidget {
  final bool admin;

  const TelegramScreen({super.key, this.admin = false});

  @override
  State<TelegramScreen> createState() => _TelegramScreenState();
}

class _TelegramScreenState extends State<TelegramScreen> {
  bool _loading = true;
  bool _enabled = false;
  bool _connected = false;
  bool _busy = false;
  bool _waiting = false; // the link is open in Telegram
  String? _error;
  Map<String, dynamic>? _team;
  Timer? _check;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _check?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (enabled, connected) = await ApiService.fetchTelegram();
      _enabled = enabled;
      _connected = connected;
      if (widget.admin) _team = await ApiService.fetchTelegramTeam();
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    try {
      final link = await ApiService.telegramLink();
      final opened = await launchUrl(
        Uri.parse(link),
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (!opened) {
        showMessage(
          context,
          trf('មិនអាចបើក Telegram', "Can't open Telegram"),
          error: true,
        );
      } else {
        _waitForStart();
      }
    } catch (e) {
      if (mounted) showMessage(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  // Every 3 s for the 15 minutes the link lasts
  void _waitForStart() {
    _check?.cancel();
    setState(() => _waiting = true);
    var tries = 0;
    _check = Timer.periodic(const Duration(seconds: 3), (timer) async {
      if (++tries > 300) {
        timer.cancel();
        if (mounted) setState(() => _waiting = false);
        return;
      }
      try {
        if (await ApiService.telegramConnected()) {
          timer.cancel();
          if (!mounted) return;
          setState(() {
            _connected = true;
            _waiting = false;
          });
          showMessage(
            context,
            trf('បានភ្ជាប់ Telegram ✓', 'Telegram connected ✓'),
          );
          if (widget.admin) _load();
        }
      } catch (_) {
        // Try again on the next tick
      }
    });
  }

  Future<void> _disconnect() async {
    setState(() => _busy = true);
    try {
      await ApiService.disconnectTelegram();
      if (mounted) setState(() => _connected = false);
      if (widget.admin) _load();
    } catch (e) {
      if (mounted) showMessage(context, e.toString(), error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _test() async {
    try {
      final sent = await ApiService.sendTelegramTest();
      if (!mounted) return;
      showMessage(
        context,
        sent == 0
            ? trf('មិនទាន់មាននរណាភ្ជាប់ទេ', 'Nobody has connected yet')
            : trf('បានផ្ញើទៅ $sent នាក់', 'Sent to $sent'),
      );
    } catch (e) {
      if (mounted) showMessage(context, e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: storeAppBar(title: const Text('Telegram')),
      body: _loading
          ? const ListSkeleton(rows: 2)
          : _error != null
          ? StatusView(
              icon: Icons.wifi_off_rounded,
              error: true,
              title: trf('មិនអាចភ្ជាប់ទៅហាងបានទេ', "Can't reach the shop"),
              message: _error!,
              actionLabel: trf('ព្យាយាមម្តងទៀត', 'Try again'),
              onAction: _load,
            )
          : ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                _statusCard(),
                if (widget.admin && _team != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  _teamCard(),
                ],
              ],
            ),
    );
  }

  Widget _statusCard() {
    final what = widget.admin
        ? trf(
            'Order ថ្មី · បានទទួលប្រាក់ · ត្រូវបង្វិលប្រាក់ · Trade-in ថ្មី · ស្តុកជិតអស់',
            'New orders · payments · refunds due · trade-ins · low stock',
          )
        : trf(
            'ស្ថានភាព Order · ការបង់ប្រាក់ · ទំនិញមានវិញ · ចុះតម្លៃ',
            'Order updates · payments · back in stock · price drops',
          );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: _telegramBlue,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.send_rounded, color: Colors.white),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      !_enabled
                          ? trf('មិនទាន់បើក', 'Not set up yet')
                          : _connected
                          ? trf('បានភ្ជាប់ហើយ', 'Connected')
                          : trf('មិនទាន់ភ្ជាប់', 'Not connected'),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: _connected ? AppColors.green : AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trf(
                        'ទទួលសារពីហាងនៅ Telegram',
                        'Shop messages on Telegram',
                      ),
                      style: TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            what,
            style: TextStyle(color: AppColors.text, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_enabled)
            Text(
              widget.admin
                  ? trf(
                      'បង្កើត Bot នៅ @BotFather ហើយដាក់ TELEGRAM_BOT_TOKEN ក្នុង .env របស់ Server',
                      'Create a bot with @BotFather and put TELEGRAM_BOT_TOKEN in the server .env',
                    )
                  : trf(
                      'ហាងនឹងបើកមុខងារនេះឆាប់ៗ',
                      'The shop will switch this on soon',
                    ),
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            )
          else if (_connected)
            OutlinedButton.icon(
              onPressed: _busy ? null : _disconnect,
              icon: const Icon(Icons.link_off_rounded),
              label: Text(trf('ផ្តាច់', 'Disconnect')),
            )
          else ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _telegramBlue,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: _busy ? null : _connect,
                icon: const Icon(Icons.send_rounded),
                label: Text(trf('ភ្ជាប់ Telegram', 'Connect Telegram')),
              ),
            ),
            if (_waiting) ...[
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trf(
                        'ចុច «Start» នៅក្នុង Telegram ហើយត្រឡប់មកវិញ',
                        'Press "Start" in Telegram, then come back',
                      ),
                      style: TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _teamCard() {
    final team = [
      for (final m in (_team!['team'] as List? ?? []))
        Map<String, dynamic>.from(m as Map),
    ];
    final bot = '${_team!['bot'] ?? ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                trf('ក្រុមការងារ', 'Team') + (bot.isEmpty ? '' : ' · @$bot'),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            if (_enabled)
              TextButton.icon(
                onPressed: _test,
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: Text(trf('ផ្ញើសារសាកល្បង', 'Send a test')),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            children: [
              for (final m in team)
                ListTile(
                  leading: Icon(
                    m['role'] == 'admin'
                        ? Icons.admin_panel_settings_outlined
                        : Icons.badge_outlined,
                    color: AppColors.muted,
                  ),
                  title: Text('${m['name']}'),
                  subtitle: Text(
                    m['role'] == 'admin' ? 'Admin' : trf('បុគ្គលិក', 'Staff'),
                  ),
                  trailing: m['connected'] == true
                      ? Icon(Icons.check_circle, color: AppColors.green)
                      : Text(
                          trf('មិនទាន់ភ្ជាប់', 'Not connected'),
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          trf(
            'បុគ្គលិកម្នាក់ៗ Login ក្នុង App ហើយចុច «ភ្ជាប់ Telegram» ដោយខ្លួនឯង · អតិថិជនបានភ្ជាប់ ${_team!['customers_connected'] ?? 0} នាក់',
            'Each staff member logs in and presses "Connect Telegram" · ${_team!['customers_connected'] ?? 0} customers connected',
          ),
          style: TextStyle(color: AppColors.muted, fontSize: 12, height: 1.5),
        ),
      ],
    );
  }
}
