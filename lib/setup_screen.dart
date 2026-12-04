import 'package:flutter/material.dart';
import 'device_session.dart';
import 'cms_login_screen.dart';

class SetupScreen extends StatefulWidget {
  final String backendBaseUrl;
  final String cmsBaseUrl;
  const SetupScreen({
    super.key,
    required this.backendBaseUrl,
    required this.cmsBaseUrl,
  });

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  bool _busy = false;

  Future<void> _choose(ConsentMode mode) async {
    final enrollment = await _askEnrollment(context);
    if (enrollment == null || enrollment.trim().isEmpty) return;

    setState(() => _busy = true);
    final session = DeviceSession(backendBaseUrl: widget.backendBaseUrl);
    try {
      await session.register(enrollment: enrollment.trim(), mode: mode);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => CmsLoginScreen(
            backendBaseUrl: widget.backendBaseUrl,
            cmsBaseUrl: widget.cmsBaseUrl,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not register this device: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askEnrollment(BuildContext context) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Your enrollment number'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: 'XX-XXXXXX-XXX'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 64),
              const Icon(Icons.hub_outlined, size: 72),
              const SizedBox(height: 16),
              const Text(
                'CMS Digital Twin',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const Text(
                "Let's get you set up",
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
              const Spacer(),
              _ConsentOption(
                title: 'Sign in with CMS',
                subtitle: 'Saved here, so trends and alerts can work',
                enabled: !_busy,
                onTap: () => _choose(ConsentMode.save),
              ),
              const SizedBox(height: 12),
              _ConsentOption(
                title: 'Fetch once, save nothing',
                subtitle: 'Sign in yourself, every time',
                enabled: !_busy,
                onTap: () => _choose(ConsentMode.fetchOnly),
              ),
              const SizedBox(height: 24),
              if (_busy) const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConsentOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;
  const _ConsentOption({
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward),
            ],
          ),
        ),
      ),
    );
  }
}
