import 'dart:async';

import 'package:flutter/material.dart';

import 'database/app_database.dart';
import 'screens/add_subscription_screen.dart';
import 'screens/calendar_screen.dart';
import 'screens/insights_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/subscription_detail_screen.dart';
import 'screens/voice_assistant_screen.dart';
import 'services/assistant_command_parser.dart';
import 'services/voice_assistant_service.dart';

/// Uygulama genelinde kullanılan navigator anahtarı. Bildirimlere ve Siri /
/// Google Assistant derin bağlantılarına dokunulduğunda ilgili ekrana
/// yönlendirme yapmak için kullanılır.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

int? _pendingSubscriptionId;
AssistantExecutionResult? _pendingAssistantNav;

/// Bildirim payload'ından gelen abonelik kimliğini açar.
void openSubscriptionFromNotification(int subscriptionId) {
  _pendingSubscriptionId = subscriptionId;
  _tryOpenNotification();
}

/// Siri veya Google Assistant komutundan gelen ekran geçişini uygular.
void handleAssistantNavigation(AssistantExecutionResult result) {
  _pendingAssistantNav = result;
  _tryOpenAssistantNav();
}

void _tryOpenNotification() {
  if (_pendingSubscriptionId == null) return;
  if (appNavigatorKey.currentState == null) {
    Timer(const Duration(milliseconds: 250), _tryOpenNotification);
    return;
  }
  final id = _pendingSubscriptionId!;
  _pendingSubscriptionId = null;
  _openDetail(id);
}

void _tryOpenAssistantNav() {
  final pending = _pendingAssistantNav;
  if (pending == null) return;
  final navigator = appNavigatorKey.currentState;
  if (navigator == null) {
    Timer(const Duration(milliseconds: 250), _tryOpenAssistantNav);
    return;
  }
  _pendingAssistantNav = null;

  final target = pending.navigateTo;
  if (target == null) return;

  switch (target) {
    case AssistantTargetScreen.dashboard:
      navigator.popUntil((route) => route.isFirst);
      break;
    case AssistantTargetScreen.addSubscription:
      navigator.push(
        MaterialPageRoute(
          builder: (_) => AddSubscriptionScreen(
            initialName: pending.initialDraftName,
          ),
        ),
      );
      break;
    case AssistantTargetScreen.calendar:
      navigator.push(
        MaterialPageRoute(builder: (_) => const CalendarScreen()),
      );
      break;
    case AssistantTargetScreen.insights:
      navigator.push(
        MaterialPageRoute(builder: (_) => const InsightsScreen()),
      );
      break;
    case AssistantTargetScreen.settings:
      navigator.push(
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      );
      break;
    case AssistantTargetScreen.voiceAssistant:
      navigator.push(
        MaterialPageRoute(builder: (_) => const VoiceAssistantScreen()),
      );
      break;
    case AssistantTargetScreen.subscriptionDetail:
      if (pending.subscriptionId != null) {
        _openDetail(pending.subscriptionId!);
      }
      break;
  }
}

Future<void> _openDetail(int id) async {
  final matches = (await AppDatabase.instance.getSubscriptions())
      .where((s) => s.id == id)
      .toList();
  final navigator = appNavigatorKey.currentState;
  if (matches.isEmpty || navigator == null) return;
  navigator.push(
    MaterialPageRoute(
      builder: (_) => SubscriptionDetailScreen(subscription: matches.first),
    ),
  );
}
