import 'dart:async';

import 'package:flutter/material.dart';

enum RewardedAdResult { rewarded, notCompleted, unavailable }

/// Shows a rewarded video ad and reports whether the user earned the reward.
///
/// The app only talks to this interface. To go live, add an implementation
/// backed by a real ad SDK (for example google_mobile_ads with a rewarded ad
/// unit) and override [rewardedAdServiceProvider] with it. Nothing else in the
/// app needs to change.
abstract class RewardedAdService {
  Future<RewardedAdResult> show(BuildContext context, {required String placement});
}

/// Development stand-in: a 5 second "ad" countdown. It is NOT a real ad and
/// earns no money; it exists so the unlock flow can be built and tested
/// before an ad network account is set up.
class SimulatedRewardedAdService implements RewardedAdService {
  const SimulatedRewardedAdService({this.seconds = 5});

  final int seconds;

  @override
  Future<RewardedAdResult> show(BuildContext context, {required String placement}) async {
    final result = await showDialog<RewardedAdResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SimulatedAdDialog(seconds: seconds),
    );
    return result ?? RewardedAdResult.notCompleted;
  }
}

class _SimulatedAdDialog extends StatefulWidget {
  const _SimulatedAdDialog({required this.seconds});

  final int seconds;

  @override
  State<_SimulatedAdDialog> createState() => _SimulatedAdDialogState();
}

class _SimulatedAdDialogState extends State<_SimulatedAdDialog> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) timer.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final done = _left <= 0;
    return AlertDialog(
      title: const Text('Sponsored video (demo)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.smart_display_rounded, size: 56),
          const SizedBox(height: 12),
          Text(done ? 'Thanks for watching!' : 'Reward in $_left s…'),
          const SizedBox(height: 8),
          const Text(
            'This is a placeholder for a real rewarded ad.',
            style: TextStyle(fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ],
      ),
      actions: [
        if (!done)
          TextButton(
            onPressed: () => Navigator.pop(context, RewardedAdResult.notCompleted),
            child: const Text('Close (no reward)'),
          ),
        if (done)
          FilledButton(
            onPressed: () => Navigator.pop(context, RewardedAdResult.rewarded),
            child: const Text('Claim reward'),
          ),
      ],
    );
  }
}
