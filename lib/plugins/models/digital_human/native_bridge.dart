import 'package:flutter/services.dart';

/// Local inference commands, scoped to the page that owns the request.
class NativeDigitalHumanBridge {
  const NativeDigitalHumanBridge();
  static const methods = MethodChannel('ailab_mnn/native');
  static const eventChannel = EventChannel('ailab_mnn/events');
  Stream<Map<String, dynamic>> get events => eventChannel
      .receiveBroadcastStream()
      .map((event) => Map<String, dynamic>.from(event as Map));
  Future<Map<String, dynamic>> initialize(String session) async =>
      Map<String, dynamic>.from(
        await methods.invokeMethod<Map>('initialize', {'session': session}) ??
            {},
      );
  Future<int?> generate(String session, String prompt, bool speech) =>
      methods.invokeMethod<int>('generate', {
        'session': session,
        'prompt': prompt,
        'speech': speech,
      });
  Future<int?> startAsr(String session) =>
      methods.invokeMethod<int>('startAsr', {'session': session});
  Future<void> stopAsr(String session) =>
      methods.invokeMethod<void>('stopAsr', {'session': session});
  Future<void> interrupt(String session) =>
      methods.invokeMethod<void>('interrupt', {'session': session});
  Future<void> dispose(String session) =>
      methods.invokeMethod<void>('dispose', {'session': session});
  Future<void> tapAvatar() => methods.invokeMethod<void>('tapAvatar');
  Future<void> avatarVisible(bool visible) =>
      methods.invokeMethod<void>('avatarVisible', {'visible': visible});
  Future<void> expression(String name) =>
      methods.invokeMethod<void>('setExpression', {'name': name});
  Future<bool> requestMicrophone() async =>
      await methods.invokeMethod<bool>('requestMicrophone') ?? false;
}
