import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class TuneDialog extends StatelessWidget {
  const TuneDialog({
    super.key,
    required this.title,
    this.content,
    this.actions,
    this.backgroundColor,
  });
  final Widget title;
  final Widget? content;
  final List<Widget>? actions;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: backgroundColor ?? AppTheme.cardBg,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DefaultTextStyle(
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
              child: title,
            ),
            if (content != null)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: content,
                ),
              ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children:
                  actions ??
                  [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                  ],
            ),
          ],
        ),
      ),
    ),
  );
}
