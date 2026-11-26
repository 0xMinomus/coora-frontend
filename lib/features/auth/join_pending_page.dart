import 'package:material_ui/material_ui.dart';

import '../../shared/ui.dart';
import 'login_page.dart';

/// Tujuan setelah login bila ada undangan yang tertunda.
class JoinPendingPage extends StatefulWidget {
  const JoinPendingPage({super.key});
  @override
  State<JoinPendingPage> createState() => _JoinPendingPageState();
}

class _JoinPendingPageState extends State<JoinPendingPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) finishSignIn(context);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Semantics(
        label: tr('Bergabung ke workspace', 'Joining workspace'),
        child: const CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
  );
}
