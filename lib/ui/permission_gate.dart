import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services.dart';

/// Просит доступ ко всем файлам (нужен, чтобы читать и переписывать теги
/// в любой папке) и к уведомлениям, потом показывает приложение.
class PermissionGate extends StatefulWidget {
  final Widget child;
  const PermissionGate({super.key, required this.child});

  @override
  State<PermissionGate> createState() => _PermissionGateState();
}

class _PermissionGateState extends State<PermissionGate> with WidgetsBindingObserver {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check(request: false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Пользователь вернулся из системных настроек.
    if (state == AppLifecycleState.resumed && _granted == false) _check(request: false);
  }

  Future<bool> _has() async =>
      await Permission.manageExternalStorage.isGranted || await Permission.storage.isGranted;

  Future<void> _check({required bool request}) async {
    var ok = await _has();
    if (!ok && request) {
      await Permission.manageExternalStorage.request();
      ok = await _has();
      if (!ok) {
        await Permission.storage.request();
        ok = await _has();
      }
    }
    if (ok) {
      await Permission.notification.request();
      if (_granted != true) Services.library.scan();
    }
    if (mounted) setState(() => _granted = ok);
  }

  @override
  Widget build(BuildContext context) {
    if (_granted == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_granted!) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.folder_open, size: 72),
              const SizedBox(height: 24),
              Text('Нужен доступ к файлам', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              const Text(
                'playolo читает музыку из памяти телефона и умеет исправлять теги прямо в файлах. '
                'Для этого Android требует разрешение «Доступ ко всем файлам».',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => _check(request: true), child: const Text('Выдать доступ')),
            ],
          ),
        ),
      ),
    );
  }
}
