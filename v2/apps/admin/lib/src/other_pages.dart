import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mp_core/mp_core.dart';

import 'common.dart';

class AnnouncementsPage extends ConsumerWidget {
  const AnnouncementsPage({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final courses = await ref.read(coursesProvider.future);
    if (!context.mounted) return;
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => _AnnouncementDialog(courses: courses),
    );
    if (added == true) ref.invalidate(announcementsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final courses = {for (final c in ref.watch(coursesProvider).value ?? const <Course>[]) c.id: c.title};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHeader(
          title: 'Announcements',
          breadcrumb: 'Shown in the app; also sent as a notification once push is set up',
          actions: [
            FilledButton.icon(
              style: compactFilled,
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('New announcement'),
            ),
          ],
        ),
        Expanded(
          child: AsyncView<List<Announcement>>(
            value: ref.watch(announcementsProvider),
            onRetry: () => ref.invalidate(announcementsProvider),
            builder: (items) => items.isEmpty
                ? const Center(
                    child: Text('No announcements yet.', style: TextStyle(color: MpPalette.muted)),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    children: [
                      for (final a in items)
                        ListTile(
                          title: Text(a.title),
                          subtitle: Text(
                            [
                              if (a.body.isNotEmpty) a.body,
                              '${a.courseId == null ? 'Everyone' : courses[a.courseId] ?? 'One course'} · '
                                  '${a.createdAt.toLocal().toString().substring(0, 16)} · '
                                  '${a.sentAt == null ? 'notification not sent' : 'notification sent'}',
                            ].join('\n'),
                          ),
                          isThreeLine: a.body.isNotEmpty,
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: 'Delete',
                            onPressed: () async {
                              final sure = await confirm(
                                context,
                                title: 'Delete this announcement?',
                                message: 'It disappears from the app. A notification already sent cannot be recalled.',
                              );
                              if (!sure || !context.mounted) return;
                              await guard(context, () => ref.read(adminRepositoryProvider).deleteAnnouncement(a.id));
                              ref.invalidate(announcementsProvider);
                            },
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class _AnnouncementDialog extends ConsumerStatefulWidget {
  const _AnnouncementDialog({required this.courses});

  final List<Course> courses;

  @override
  ConsumerState<_AnnouncementDialog> createState() => _AnnouncementDialogState();
}

class _AnnouncementDialogState extends ConsumerState<_AnnouncementDialog> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String? _courseId;

  Future<void> _send() async {
    if (_title.text.trim().isEmpty) return showMessage(context, 'Write a title.');
    final admin = ref.read(adminRepositoryProvider);
    String? pushProblem;
    final ok = await guard(context, () async {
      final saved = await admin.addAnnouncement(title: _title.text, body: _body.text, courseId: _courseId);
      pushProblem = await admin.sendAnnouncementPush(saved.id);
    });
    if (!ok || !mounted) return;
    showMessage(
      context,
      pushProblem == null
          ? 'Posted and sent to phones.'
          : 'Posted in the app. The phone notification was not sent: $pushProblem',
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('New announcement'),
    content: SizedBox(
      width: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Title'),
          ),
          TextField(
            controller: _body,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Message (optional)'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            initialValue: _courseId,
            decoration: const InputDecoration(labelText: 'Send to'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Everyone')),
              for (final c in widget.courses)
                DropdownMenuItem(value: c.id, child: Text('Students who opened "${c.title}"')),
            ],
            onChanged: (v) => setState(() => _courseId = v),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _send, child: const Text('Post')),
    ],
  );
}

class StudentsPage extends ConsumerWidget {
  const StudentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView<List<Profile>>(
    value: ref.watch(studentsProvider),
    onRetry: () => ref.invalidate(studentsProvider),
    builder: (people) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneHeader(title: 'Students', breadcrumb: '${people.length} accounts, newest first'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              for (final p in people)
                ListTile(
                  leading: Icon(p.isAdmin ? Icons.admin_panel_settings_outlined : Icons.person_outline),
                  title: Text(p.fullName.isEmpty ? '(no name yet)' : p.fullName),
                  subtitle: Text(p.isAdmin ? 'Admin' : 'Student'),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
