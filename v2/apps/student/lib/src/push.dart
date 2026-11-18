import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'config.dart';

/// Push notifications through Firebase Cloud Messaging topics:
/// "all" for everyone and "course_`id`" for each course a student has opened.
/// Does nothing unless the app is built with --dart-define=PUSH_ENABLED=true, which
/// needs the Firebase config files (see v2/README.md).
class PushService {
  static bool _ready = false;

  /// Lets a message that arrives while the app is open show as a snackbar.
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();

  static Future<void> init() async {
    if (!AppConfig.pushEnabled || kIsWeb) return;
    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();
      await messaging.subscribeToTopic('all');
      FirebaseMessaging.onMessage.listen((message) {
        final n = message.notification;
        if (n == null) return;
        messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text([n.title, n.body].whereType<String>().join('\n'))),
        );
      });
      _ready = true;
    } catch (e) {
      debugPrint('Push is not set up: $e');
    }
  }

  static Future<void> followCourse(String courseId) async {
    if (!_ready) return;
    try {
      await FirebaseMessaging.instance.subscribeToTopic(topicForCourse(courseId));
    } catch (e) {
      debugPrint('Could not follow course: $e');
    }
  }

  /// Topic names may only contain letters, digits and -_.~%
  static String topicForCourse(String courseId) => 'course_$courseId';
}
