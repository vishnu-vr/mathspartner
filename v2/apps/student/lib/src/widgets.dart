import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A short message a student can act on, instead of a raw exception.
String friendlyError(Object error) {
  if (error is AuthException) return error.message;
  if (error is PostgrestException) {
    return switch (error.code) {
      'P0002' => 'This is no longer available.',
      '42501' => 'You do not have access to this.',
      _ => error.message,
    };
  }
  if (error is StateError) return error.message;
  if (error is SocketException || error is TimeoutException || '$error'.contains('ClientException')) {
    return 'No internet connection. Check your connection and try again.';
  }
  return 'Something went wrong. Please try again.';
}

/// Shows loading, an error with a retry button, or the data.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.onRetry, required this.builder});

  final AsyncValue<T> value;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) => value.when(
    skipLoadingOnRefresh: true,
    data: builder,
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => MessageView(
      icon: Icons.cloud_off_outlined,
      message: friendlyError(error),
      actionLabel: 'Try again',
      onAction: onRetry,
    ),
  );
}

class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.icon, required this.message, this.actionLabel, this.onAction});

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
          if (actionLabel != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    ),
  );
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

// ---------------------------------------------------------------------------
// Building blocks for the app's look
// ---------------------------------------------------------------------------

/// A rounded, tinted square holding an icon (or a letter).
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.color, this.icon, this.letter, this.size = 44});

  final Color color;
  final IconData? icon;
  final String? letter;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = dark ? Color.lerp(color, Colors.white, 0.45)! : color;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.22 : 0.08),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: icon != null
          ? Icon(icon, color: foreground, size: size * 0.5)
          : Text(
              (letter ?? '?').toUpperCase(),
              style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: size * 0.42),
            ),
    );
  }
}

/// A card that can be tapped, with the app's rounded shape and thin outline.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(16), this.color});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
    color: color,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// A ring showing progress from 0 to 1, with something in the middle.
class ProgressRing extends StatelessWidget {
  const ProgressRing({super.key, required this.value, required this.child, this.size = 56, this.stroke = 6, this.color});

  final double value;
  final Widget child;
  final double size;
  final double stroke;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      alignment: Alignment.center,
      children: [
        SizedBox(
          // The stroke is drawn centred on the circle's edge; inset it so none of it falls outside.
          width: size - stroke,
          height: size - stroke,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => CircularProgressIndicator(
              value: v,
              strokeWidth: stroke,
              strokeCap: StrokeCap.round,
              color: color,
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

/// A small heading above a group of cards.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
    child: Row(
      children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        ?trailing,
      ],
    ),
  );
}

/// A number with a caption, used in rows of quick facts.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.value, required this.label, this.icon, this.color});

  final String value;
  final String label;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              IconTile(icon: icon, color: color ?? theme.colorScheme.primary, size: 32),
              const SizedBox(height: 10),
            ],
            Text(value, style: theme.textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps content readable on tablets and in the browser.
/// Set [bar] when used for a bottom bar, so it is only as tall as its content.
class Centered extends StatelessWidget {
  const Centered({super.key, required this.child, this.maxWidth = 720, this.bar = false});

  final Widget child;
  final double maxWidth;
  final bool bar;

  @override
  Widget build(BuildContext context) {
    if (!bar) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
    }
    // A bottom bar: only as tall as its content, but as wide as the page (up to maxWidth).
    return LayoutBuilder(
      builder: (context, constraints) => Align(
        heightFactor: 1,
        child: SizedBox(width: constraints.maxWidth < maxWidth ? constraints.maxWidth : maxWidth, child: child),
      ),
    );
  }
}
