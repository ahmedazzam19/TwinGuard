import 'package:flutter/material.dart';
import 'device_session.dart';
import 'setup_screen.dart';
import 'cms_login_screen.dart';

const String kBackendBaseUrl = "https://cms-twin-backend.onrender.com";
const String kCmsBaseUrl = 'https://cms.bahria.edu.pk';

void main() => runApp(const CmsTwinApp());

class CmsTwinApp extends StatelessWidget {
  const CmsTwinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'CMS Digital Twin',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: const _StartupRouter(),
    );
  }
}

class _StartupRouter extends StatefulWidget {
  const _StartupRouter();
  @override
  State<_StartupRouter> createState() => _StartupRouterState();
}

class _StartupRouterState extends State<_StartupRouter> {
  @override
  void initState() {
    super.initState();
    _decide();
  }

  Future<void> _decide() async {
    final session = DeviceSession(backendBaseUrl: kBackendBaseUrl);
    final token = await session.loadToken();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => token == null
            ? const SetupScreen(
                backendBaseUrl: kBackendBaseUrl,
                cmsBaseUrl: kCmsBaseUrl,
              )
            : const CmsLoginScreen(
                backendBaseUrl: kBackendBaseUrl,
                cmsBaseUrl: kCmsBaseUrl,
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
