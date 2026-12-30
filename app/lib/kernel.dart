import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

typedef Json = Map<String, dynamic>;
typedef _RequestNative = Pointer<Utf8> Function(Pointer<Uint8>, Size);
typedef _RequestDart = Pointer<Utf8> Function(Pointer<Uint8>, int);
typedef _ReleaseNative = Void Function(Pointer<Utf8>);
typedef _ReleaseDart = void Function(Pointer<Utf8>);

class Failure implements Exception {
  const Failure(this.code, this.message, [this.field = '']);

  final String code;
  final String message;
  final String field;

  @override
  String toString() => '$message · $code';
}

abstract interface class Gateway {
  Future<Json> send(Json command, {int? revision});
  Future<void> close();
}

class Kernel implements Gateway {
  Kernel._(this._inbox, this._worker, this._exits, this._errors) {
    _exits.listen((_) => _abort());
    _errors.listen((_) => _abort());
  }

  final SendPort _inbox;
  final Isolate _worker;
  final ReceivePort _exits;
  final ReceivePort _errors;
  final Map<String, Completer<Json>> _requests = {};
  final ReceivePort _replies = ReceivePort();
  final int _started = DateTime.now().microsecondsSinceEpoch;
  int _serial = 0;
  bool _closed = false;

  static String get defaultLibrary {
    final folder = File(Platform.resolvedExecutable).parent;
    final override = Platform.environment['METER_STUDIO_LIBRARY'];
    if (override != null) return override;
    if (Platform.isMacOS) {
      return '${folder.parent.path}/Frameworks/libmeter_bridge.dylib';
    }
    if (Platform.isWindows) return '${folder.path}\\meter_bridge.dll';
    return '${folder.path}/lib/libmeter_bridge.so';
  }

  static String get defaultHome {
    final environment = Platform.environment;
    final base = environment['HOME'] ?? environment['LOCALAPPDATA'];
    if (base == null) throw const Failure('NO_HOME', '找不到应用存储目录');
    if (Platform.isMacOS)
      return '$base/Library/Application Support/MeterLabStudio';
    return '$base/.meterlab-studio';
  }

  static Future<Kernel> connect({String? library}) async {
    final ready = ReceivePort();
    final errors = ReceivePort();
    final exits = ReceivePort();
    final worker = await Isolate.spawn(
      _serve,
      (ready.sendPort, library ?? defaultLibrary),
      onExit: exits.sendPort,
      onError: errors.sendPort,
    );
    try {
      final result = await ready.first.timeout(const Duration(seconds: 10));
      if (result is! SendPort) {
        throw Failure('BRIDGE_LOAD', 'Rust 模块加载失败：$result');
      }
      final kernel = Kernel._(result, worker, exits, errors);
      kernel._replies.listen(kernel._receive);
      return kernel;
    } catch (_) {
      worker.kill();
      errors.close();
      exits.close();
      rethrow;
    } finally {
      ready.close();
    }
  }

  static void _serve((SendPort, String) start) {
    try {
      final library = DynamicLibrary.open(start.$2);
      final version = library.lookupFunction<Uint32 Function(), int Function()>(
        'meter_api_version',
      );
      if (version() != 1) throw StateError('接口版本不匹配');
      final call = library.lookupFunction<_RequestNative, _RequestDart>(
        'meter_request',
      );
      final release = library.lookupFunction<_ReleaseNative, _ReleaseDart>(
        'meter_release',
      );
      final inbox = ReceivePort();
      start.$1.send(inbox.sendPort);
      inbox.listen((request) {
        final (replyPort, id, envelope) = request as (SendPort, String, Json);
        final encoded = jsonEncode(envelope).toNativeUtf8();
        Pointer<Utf8> result = nullptr;
        try {
          result = call(encoded.cast(), encoded.length);
          if (result == nullptr) throw StateError('Rust 未返回结果');
          replyPort.send((id, jsonDecode(result.toDartString()) as Json));
        } catch (error) {
          replyPort.send((
            id,
            <String, dynamic>{
              'error': {'code': 'BRIDGE_IO', 'message': '通信失败：$error'},
            },
          ));
        } finally {
          if (result != nullptr) release(result);
          malloc.free(encoded);
        }
      });
    } catch (error) {
      start.$1.send(error.toString());
    }
  }

  @override
  Future<Json> send(Json command, {int? revision}) {
    if (_closed) throw const Failure('CLOSED', '内核已关闭');
    final id = 'ui-$_started-${++_serial}';
    final completer = Completer<Json>();
    _requests[id] = completer;
    final envelope = <String, dynamic>{
      'v': 1,
      'id': id,
      'command': command,
      if (revision != null) 'expected_revision': revision,
    };
    _inbox.send((_replies.sendPort, id, envelope));
    return completer.future;
  }

  void _receive(dynamic message) {
    final (id, reply) = message as (String, Json);
    final waiting = _requests.remove(id);
    if (waiting == null) return;
    if (reply['error'] case final Map error) {
      waiting.completeError(
        Failure(error['code'], error['message'], error['field'] ?? ''),
      );
    } else if (reply['id'] != id || reply['v'] != 1 || reply['data'] is! Json) {
      waiting.completeError(const Failure('BAD_REPLY', '接口响应与请求不匹配'));
    } else {
      waiting.complete(reply['data'] as Json);
    }
  }

  void _abort() {
    if (_closed) return;
    _closed = true;
    for (final waiter in _requests.values) {
      waiter.completeError(const Failure('CLOSED', '内核连接已断开'));
    }
    _requests.clear();
    _exits.close();
    _errors.close();
    _replies.close();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    try {
      await send({'op': 'close_workspace'});
    } finally {
      _abort();
      _worker.kill();
    }
  }
}
