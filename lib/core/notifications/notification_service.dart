import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin notificationsPlugin =
    FlutterLocalNotificationsPlugin();

/// Emite o payload (id da transação) sempre que o usuário toca em uma
/// notificação de lembrete, com o app em foreground/background.
final StreamController<String> notificationTapController =
    StreamController<String>.broadcast();

/// Id da ação "Marcar como pago" nos lembretes de transação agendada.
const kMarkPaidActionId = 'mark_paid';

/// Prefixo do payload emitido em [notificationTapController] quando o
/// usuário aciona "Marcar como pago" (o payload original é o id da transação).
const kMarkPaidPayloadPrefix = 'markpaid:';

/// Converte a resposta do plugin no payload do [notificationTapController]:
/// toque simples devolve o payload original; a ação "Marcar como pago"
/// devolve `markpaid:<id da transação>`.
String? notificationResponsePayload(NotificationResponse response) {
  final payload = response.payload;
  if (payload == null || payload.isEmpty) return null;
  if (response.actionId == kMarkPaidActionId) {
    return '$kMarkPaidPayloadPrefix$payload';
  }
  return payload;
}

Future<void>? _notificationsReady;

/// Inicializa as notificações uma única vez e devolve sempre o mesmo future.
///
/// A inicialização roda depois do primeiro frame (não bloqueia o startup);
/// quem agenda/dispara notificações logo na abertura do app deve aguardar
/// este future antes. Falhas são registradas e engolidas — o app segue sem
/// notificações, como já acontecia no startup.
Future<void> ensureNotificationsInitialized() {
  return _notificationsReady ??= () async {
    try {
      await initializeNotifications();
    } catch (e) {
      debugPrint('Failed to initialize notifications: $e');
    }
  }();
}

Future<void> initializeNotifications() async {
  tz_data.initializeTimeZones();
  try {
    final tzInfo = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(tzInfo.identifier));
  } catch (_) {
    // Mantém UTC como fallback se não for possível resolver o fuso local.
  }

  const androidInit = AndroidInitializationSettings('@mipmap/launcher_icon');
  const linuxInit = LinuxInitializationSettings(defaultActionName: 'Abrir');

  await notificationsPlugin.initialize(
    settings: const InitializationSettings(
      android: androidInit,
      linux: linuxInit,
    ),
    onDidReceiveNotificationResponse: (response) {
      final payload = notificationResponsePayload(response);
      if (payload != null) notificationTapController.add(payload);
    },
  );
}

Future<bool> requestAndroidNotificationPermission() async {
  if (!Platform.isAndroid) return true;
  final android = notificationsPlugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  if (android == null) return true;
  return await android.requestNotificationsPermission() ?? false;
}

Future<bool> areAndroidNotificationsEnabled() async {
  if (!Platform.isAndroid) return true;
  final android = notificationsPlugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  if (android == null) return true;
  return await android.areNotificationsEnabled() ?? false;
}
