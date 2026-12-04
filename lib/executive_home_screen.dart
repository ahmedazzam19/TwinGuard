import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// Shown after a successful EXECUTIVE sign-in.
///
/// Right now it only confirms the sign-in and shows where the CMS sent you.
/// The executive features (what executives can see and do in your app) go
/// here once they are defined.
class ExecutiveHomeScreen extends StatelessWidget {
  const ExecutiveHomeScreen({
    super.key,
    required this.onSignOut,
    this.landingTitle,
    this.landingPath,
  });

  /// Title and path of the page the CMS opened after login.
  final String? landingTitle;
  final String? landingPath;

  /// Called after the CMS session is cleared; should return to the login screen.
  final void Function(BuildContext context) onSignOut;

  Future<void> _signOut(BuildContext context) async {
    // Forget the CMS session held by the (invisible) WebView.
    await CookieManager.instance().deleteAllCookies();
    if (context.mounted) onSignOut(context);
  }

  @override
  Widget build(BuildContext context) {
    final title = (landingTitle ?? '').trim();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Executive'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => _signOut(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: Colors.green.shade700,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Signed in as an executive',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (title.isNotEmpty) Text('CMS page: $title'),
                        if (landingPath != null && landingPath!.isNotEmpty)
                          Text(
                            landingPath!,
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.construction_outlined),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Executive features will appear here. Sign-in works, '
                      'so the next step is deciding which CMS pages an '
                      'executive needs and building them.',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () => _signOut(context),
            icon: const Icon(Icons.logout),
            label: const Text('Sign out'),
          ),
        ],
      ),
    );
  }
}
