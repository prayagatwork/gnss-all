import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/access_keys.dart';

class AccessGate extends StatefulWidget {
  final Widget child;

  const AccessGate({super.key, required this.child});

  @override
  State<AccessGate> createState() => _AccessGateState();
}

class _AccessGateState extends State<AccessGate> {
  final TextEditingController _controller = TextEditingController();
  bool? _accepted;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAccess();
  }

  Future<void> _loadAccess() async {
    final preferences = await SharedPreferences.getInstance();
    final acceptedKey = preferences.getString(AccessKeys.sharedPreferenceKey);
    final hasValidAcceptedKey =
        acceptedKey != null && AccessKeys.accepts(acceptedKey);
    if (hasValidAcceptedKey) {
      final usedKeys =
          preferences.getStringList(AccessKeys.usedSharedPreferenceKey) ??
              const <String>[];
      await preferences.setStringList(
        AccessKeys.usedSharedPreferenceKey,
        AccessKeys.markUsed(acceptedKey, usedKeys),
      );
    }
    if (!mounted) return;
    setState(() {
      _accepted = hasValidAcceptedKey;
    });
  }

  Future<void> _submit() async {
    final normalizedKey = AccessKeys.normalize(_controller.text);
    if (!AccessKeys.accepts(normalizedKey)) {
      setState(() => _error = 'Enter a valid access key.');
      return;
    }

    final preferences = await SharedPreferences.getInstance();
    final usedKeys =
        preferences.getStringList(AccessKeys.usedSharedPreferenceKey) ??
            const <String>[];
    if (AccessKeys.hasBeenUsed(normalizedKey, usedKeys)) {
      setState(() => _error = 'This access key has already been used.');
      return;
    }

    await preferences.setString(
      AccessKeys.sharedPreferenceKey,
      normalizedKey,
    );
    await preferences.setStringList(
      AccessKeys.usedSharedPreferenceKey,
      AccessKeys.markUsed(normalizedKey, usedKeys),
    );
    if (!mounted) return;
    setState(() {
      _accepted = true;
      _error = null;
    });
  }

  Future<void> _pasteFromClipboard() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text;
    if (text == null || text.trim().isEmpty) return;
    _controller.text = text;
    setState(() => _error = null);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accepted = _accepted;
    if (accepted == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (accepted) return widget.child;

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Card(
                elevation: 3,
                color: Theme.of(context).colorScheme.surface,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _AccessHeader(
                        title: 'GNSS TrackMap Access',
                        subtitle: 'Verify your one-time key to continue.',
                      ),
                      const SizedBox(height: 22),
                      const _VerificationInfo(
                        items: [
                          _VerificationItem(
                            icon: Icons.verified_user_outlined,
                            label: 'Offline verification',
                          ),
                          _VerificationItem(
                            icon: Icons.looks_one_outlined,
                            label: 'One use per key',
                          ),
                          _VerificationItem(
                            icon: Icons.devices_outlined,
                            label: 'Device access saved',
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      TextField(
                        controller: _controller,
                        autofocus: true,
                        maxLines: 3,
                        minLines: 1,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Access key',
                          helperText: 'Paste the full key exactly once.',
                          errorText: _error,
                          prefixIcon: const Icon(Icons.key_outlined),
                          suffixIcon: IconButton(
                            tooltip: 'Paste key',
                            onPressed: _pasteFromClipboard,
                            icon: const Icon(Icons.content_paste),
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _submit(),
                      ),
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final clearButton = OutlinedButton.icon(
                            onPressed: () {
                              _controller.clear();
                              setState(() => _error = null);
                            },
                            icon: const Icon(Icons.clear),
                            label: const Text('Clear'),
                          );
                          final unlockButton = FilledButton.icon(
                            onPressed: _submit,
                            icon: const Icon(Icons.lock_open),
                            label: const Text('Verify & Unlock'),
                          );

                          if (constraints.maxWidth < 320) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                clearButton,
                                const SizedBox(height: 12),
                                unlockButton,
                              ],
                            );
                          }

                          return Row(
                            children: [
                              Expanded(child: clearButton),
                              const SizedBox(width: 12),
                              Expanded(flex: 2, child: unlockButton),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AccessHeader extends StatelessWidget {
  final String title;
  final String subtitle;

  const _AccessHeader({required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.lock_outline,
            size: 30,
            color: colors.onPrimaryContainer,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colors.onSurface,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VerificationInfo extends StatelessWidget {
  final List<_VerificationItem> items;

  const _VerificationInfo({required this.items});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in items)
              Chip(
                avatar: Icon(item.icon, size: 18),
                label: Text(item.label),
                labelStyle: TextStyle(
                  color: colors.onSecondaryContainer,
                  fontWeight: FontWeight.w700,
                ),
                backgroundColor: colors.secondaryContainer,
                side: BorderSide.none,
              ),
          ],
        ),
      ),
    );
  }
}

class _VerificationItem {
  final IconData icon;
  final String label;

  const _VerificationItem({required this.icon, required this.label});
}
