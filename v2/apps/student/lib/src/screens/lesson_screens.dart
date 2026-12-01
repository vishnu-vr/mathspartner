import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';
import 'package:pdfx/pdfx.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../providers.dart';
import '../widgets.dart';

/// A video, PDF, audio or note lesson, with a "mark as done" switch at the bottom.
class LessonScreen extends ConsumerStatefulWidget {
  const LessonScreen({super.key, required this.lesson});

  final Lesson lesson;

  @override
  ConsumerState<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends ConsumerState<LessonScreen> {
  bool? _done;
  bool _saving = false;

  Lesson get lesson => widget.lesson;

  Future<void> _setDone(bool done) async {
    setState(() => _saving = true);
    try {
      await ref.read(contentRepositoryProvider).markLesson(lesson.id, completed: done);
      refreshProgress(ref, courseId: lesson.courseId);
      if (mounted) setState(() => _done = done);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final completed = ref.watch(completedLessonsProvider(lesson.courseId)).value ?? const <String>{};
    final done = _done ?? completed.contains(lesson.id);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(lesson.title)),
      body: Centered(
        maxWidth: 900,
        child: switch (lesson.kind) {
          LessonKind.youtube => Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: _YoutubeBody(videoId: parseYoutubeId(lesson.youtubeVideoId ?? '') ?? ''),
            ),
          ),
          LessonKind.pdf => lesson.filePath == null
              ? const MessageView(icon: Icons.picture_as_pdf_outlined, message: 'This file is not available yet.')
              : PdfBody(path: lesson.filePath!),
          LessonKind.audio => _AudioBody(lesson: lesson),
          LessonKind.note => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: SelectableText(lesson.body ?? '', style: theme.textTheme.bodyLarge?.copyWith(height: 1.6)),
          ),
          LessonKind.quiz => const SizedBox.shrink(),
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Centered(
          bar: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: done
                ? OutlinedButton.icon(
                    onPressed: _saving ? null : () => _setDone(false),
                    icon: const Icon(Icons.check_circle_rounded, color: MpPalette.success),
                    label: const Text('Done · tap to undo'),
                  )
                : FilledButton.icon(
                    onPressed: _saving ? null : () => _setDone(true),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Mark as done'),
                  ),
          ),
        ),
      ),
    );
  }
}

class _YoutubeBody extends StatefulWidget {
  const _YoutubeBody({required this.videoId});

  final String videoId;

  @override
  State<_YoutubeBody> createState() => _YoutubeBodyState();
}

class _YoutubeBodyState extends State<_YoutubeBody> {
  late final _controller = YoutubePlayerController.fromVideoId(
    videoId: widget.videoId,
    params: const YoutubePlayerParams(showFullscreenButton: true),
  );

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: YoutubePlayer(controller: _controller, aspectRatio: 16 / 9),
  );
}

class _AudioBody extends ConsumerWidget {
  const _AudioBody({required this.lesson});

  final Lesson lesson;

  Future<void> _play(BuildContext context, WidgetRef ref) async {
    try {
      final url = lesson.filePath != null
          ? await ref.read(fileStoreProvider).signedUrl(lesson.filePath!)
          : lesson.externalUrl;
      if (url == null || !await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
        throw StateError('This audio could not be opened.');
      }
    } catch (e) {
      if (context.mounted) showMessage(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const IconTile(color: MpPalette.audio, icon: Icons.headphones_rounded, size: 96),
        const SizedBox(height: 24),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(200, 52)),
          onPressed: () => _play(context, ref),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Play audio'),
        ),
      ],
    ),
  );
}

/// A PDF on its own page (used for a quiz's solution PDF).
class PdfScreen extends StatelessWidget {
  const PdfScreen({super.key, required this.title, required this.path});

  final String title;
  final String path;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: PdfBody(path: path),
  );
}

/// Shows a PDF from storage. After the first time it opens from the phone, online or not.
class PdfBody extends ConsumerStatefulWidget {
  const PdfBody({super.key, required this.path});

  final String path;

  @override
  ConsumerState<PdfBody> createState() => _PdfBodyState();
}

class _PdfBodyState extends ConsumerState<PdfBody> {
  PdfControllerPinch? _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final store = ref.read(offlineStoreProvider);
      Uint8List? bytes = await store.file(widget.path);
      if (bytes == null) {
        bytes = await ref.read(fileStoreProvider).download(widget.path);
        await store.saveFile(widget.path, bytes);
      }
      final controller = PdfControllerPinch(document: PdfDocument.openData(bytes));
      if (!mounted) return controller.dispose();
      setState(() => _controller = controller);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return MessageView(
        icon: Icons.cloud_off_outlined,
        message: friendlyError(_error!),
        actionLabel: 'Try again',
        onAction: _load,
      );
    }
    final controller = _controller;
    if (controller == null) return const Center(child: CircularProgressIndicator());
    return PdfViewPinch(controller: controller);
  }
}
