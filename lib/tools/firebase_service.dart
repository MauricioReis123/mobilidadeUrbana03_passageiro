import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:http/http.dart' as http;
import '../config/omni_integration_contracts.dart';
import '../models/campanha_model.dart';

/// Modelo de Telemetria de Motorista no RTDB — Alinhado 100% ao nó `/drivers_online/{driver_id}`
class OmniMotoristaTelemetria {
  final String driverId;
  final bool isOnline;
  final String nome;
  final double lat;
  final double lng;
  final double heading;
  final double speedKmh;
  final String status;
  final String modeloVeiculo;
  final String placa;
  final double avaliacao;
  final int atualizadoEm;

  OmniMotoristaTelemetria({
    required this.driverId,
    required this.isOnline,
    required this.nome,
    required this.lat,
    required this.lng,
    required this.heading,
    this.speedKmh = 0.0,
    required this.status,
    required this.modeloVeiculo,
    required this.placa,
    required this.avaliacao,
    required this.atualizadoEm,
  });

  factory OmniMotoristaTelemetria.fromMap(String id, Map<dynamic, dynamic> map) {
    final bool online = map[OmniRtdbFields.isOnline] == true;
    final veiculo = map['veiculo'] is Map ? map['veiculo'] as Map : const {};
    return OmniMotoristaTelemetria(
      driverId: (map[OmniRtdbFields.driverId] ?? id).toString(),
      isOnline: online,
      nome: (map['nome'] ?? map['full_name'] ?? 'Motorista OMNI').toString(),
      lat: (map[OmniRtdbFields.lat] as num?)?.toDouble() ?? 0.0,
      lng: (map[OmniRtdbFields.lng] as num?)?.toDouble() ?? 0.0,
      heading: (map[OmniRtdbFields.bearing] as num?)?.toDouble() ??
          (map['heading'] as num?)?.toDouble() ??
          0.0,
      speedKmh: (map[OmniRtdbFields.speedKmh] as num?)?.toDouble() ?? 0.0,
      status: online ? 'online' : 'offline',
      modeloVeiculo: (veiculo['modelo'] ?? map['vehicle_model'] ?? 'Veículo OMNI').toString(),
      placa: (veiculo['placa'] ?? map['plate'] ?? '---').toString(),
      avaliacao: (map['avaliacao'] as num?)?.toDouble() ?? 5.0,
      atualizadoEm: (map[OmniRtdbFields.updatedAt] as num?)?.toInt() ?? 0,
    );
  }
}

/// Serviço Firebase Realtime Database para OMNI Passageiro
/// Modo Híbrido Inteligente:
/// - Usa o SDK nativo `FirebaseDatabase` quando `google-services.json` está presente;
/// - Faz fallback automático transparente para **Firebase RTDB REST + Server-Sent Events (`text/event-stream`)**
///   quando compilado sem `google-services.json`, garantindo 100% de funcionamento em tempo real no APK!
class OmniFirebaseService {
  static FirebaseDatabase? _database;
  static bool _inicializado = false;

  static final Map<String, StreamSubscription> _activeSubscriptions = {};

  /// Inicializa o Firebase RTDB com a URL oficial compartilhada
  static Future<void> inicializar() async {
    if (_inicializado) return;
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: OmniRtdbConfig.firebaseOptions);
      }
      _database = FirebaseDatabase.instanceFor(
        app: Firebase.app(),
        databaseURL: OmniRtdbConfig.databaseUrl,
      );
      try {
        _database!.setPersistenceEnabled(true);
      } catch (_) {}
      _inicializado = true;
    } catch (_) {
      // Fallback transparente via REST + SSE Streaming contra databaseUrl
      _database = null;
      _inicializado = false;
    }
  }

  static Uri _restUri(String path) {
    final cleanBase = OmniRtdbConfig.databaseUrl.replaceAll(RegExp(r'/+$'), '');
    final cleanPath = path.replaceAll(RegExp(r'^/+'), '');
    return Uri.parse('$cleanBase/$cleanPath.json');
  }

  static Future<dynamic> _restRequest(
    String path, {
    String method = 'GET',
    dynamic body,
  }) async {
    final uri = _restUri(path);
    const headers = {'Content-Type': 'application/json; charset=UTF-8', 'Accept': 'application/json'};
    late http.Response resp;
    final encoded = body != null ? jsonEncode(body) : null;

    switch (method.toUpperCase()) {
      case 'PUT':
        resp = await http.put(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 8));
        break;
      case 'POST':
        resp = await http.post(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 8));
        break;
      case 'PATCH':
        resp = await http.patch(uri, headers: headers, body: encoded).timeout(const Duration(seconds: 8));
        break;
      default:
        resp = await http.get(uri, headers: const {'Accept': 'application/json'}).timeout(const Duration(seconds: 8));
    }

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('RTDB REST HTTP ${resp.statusCode}');
    }
    if (resp.body.trim().isEmpty || resp.body.trim() == 'null') return null;
    return jsonDecode(resp.body);
  }

  static Map<String, dynamic> _applySsePatch(
    Map<String, dynamic>? current,
    String subPath,
    dynamic data,
  ) {
    final base = current != null ? Map<String, dynamic>.from(current) : <String, dynamic>{};
    final parts = subPath.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) {
      if (data is Map) {
        data.forEach((k, v) => base[k.toString()] = v);
      }
      return base;
    }

    Map<String, dynamic> cursor = base;
    for (int i = 0; i < parts.length - 1; i++) {
      final k = parts[i];
      final existing = cursor[k];
      if (existing is Map) {
        cursor[k] = Map<String, dynamic>.from(existing);
      } else {
        cursor[k] = <String, dynamic>{};
      }
      cursor = cursor[k] as Map<String, dynamic>;
    }

    final leaf = parts.last;
    if (data == null) {
      cursor.remove(leaf);
    } else if (data is Map && cursor[leaf] is Map) {
      final merged = Map<String, dynamic>.from(cursor[leaf] as Map);
      data.forEach((k, v) => merged[k.toString()] = v);
      cursor[leaf] = merged;
    } else {
      cursor[leaf] = data;
    }
    return base;
  }

  static Map<String, dynamic>? _applySsePut(
    Map<String, dynamic>? current,
    String subPath,
    dynamic data,
  ) {
    final parts = subPath.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) {
      if (data is Map) return Map<String, dynamic>.from(data);
      return null;
    }
    final base = current != null ? Map<String, dynamic>.from(current) : <String, dynamic>{};
    Map<String, dynamic> cursor = base;
    for (int i = 0; i < parts.length - 1; i++) {
      final k = parts[i];
      final existing = cursor[k];
      if (existing is Map) {
        cursor[k] = Map<String, dynamic>.from(existing);
      } else {
        cursor[k] = <String, dynamic>{};
      }
      cursor = cursor[k] as Map<String, dynamic>;
    }

    final leaf = parts.last;
    if (data == null) {
      cursor.remove(leaf);
    } else {
      cursor[leaf] = data;
    }
    return base;
  }

  /// Stream em tempo real via Server-Sent Events (SSE) do Firebase RTDB com reconexão automática + poll inicial
  static Stream<Map<String, dynamic>?> _streamSseNode(
    String path, {
    Duration fallbackInterval = const Duration(seconds: 3),
  }) {
    late final StreamController<Map<String, dynamic>?> controller;
    bool closed = false;
    Map<String, dynamic>? snapshotCache;
    http.Client? client;
    StreamSubscription<String>? lineSub;
    Timer? reconnectTimer;
    Timer? pollTimer;

    void emitCurrent() {
      if (!closed && !controller.isClosed) {
        controller.add(snapshotCache != null ? Map<String, dynamic>.from(snapshotCache!) : null);
      }
    }

    Future<void> pollOnce() async {
      if (closed) return;
      try {
        final raw = await _restRequest(path, method: 'GET');
        if (closed) return;
        snapshotCache = raw is Map ? Map<String, dynamic>.from(raw) : null;
        emitCurrent();
      } catch (_) {}
    }

    Future<void> connectSse() async {
      if (closed) return;
      await lineSub?.cancel();
      client?.close();
      client = http.Client();

      try {
        final req = http.Request('GET', _restUri(path));
        req.headers['Accept'] = 'text/event-stream';
        req.headers['Cache-Control'] = 'no-cache';

        final streamed = await client!.send(req).timeout(const Duration(seconds: 12));
        if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
          throw Exception('SSE HTTP ${streamed.statusCode}');
        }

        pollTimer?.cancel();
        pollTimer = null;

        String currentEvent = 'put';
        final dataBuffer = StringBuffer();

        lineSub = streamed.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen(
          (line) {
            if (closed) return;
            if (line.startsWith('event:')) {
              currentEvent = line.substring(6).trim();
            } else if (line.startsWith('data:')) {
              dataBuffer.writeln(line.substring(5).trim());
            } else if (line.trim().isEmpty && dataBuffer.isNotEmpty) {
              final rawJson = dataBuffer.toString().trim();
              dataBuffer.clear();
              if (currentEvent == 'keep-alive' || currentEvent == 'cancel' || rawJson == 'null') {
                return;
              }
              try {
                final decoded = jsonDecode(rawJson);
                if (decoded is Map) {
                  final subPath = (decoded['path'] ?? '/').toString();
                  final payload = decoded['data'];
                  if (currentEvent == 'patch') {
                    snapshotCache = _applySsePatch(snapshotCache, subPath, payload);
                    emitCurrent();
                  } else if (currentEvent == 'put') {
                    snapshotCache = _applySsePut(snapshotCache, subPath, payload);
                    emitCurrent();
                  }
                }
              } catch (_) {}
            }
          },
          onError: (_) {
            if (closed) return;
            pollTimer ??= Timer.periodic(fallbackInterval, (_) => pollOnce());
            reconnectTimer?.cancel();
            reconnectTimer = Timer(const Duration(seconds: 4), connectSse);
          },
          onDone: () {
            if (closed) return;
            pollTimer ??= Timer.periodic(fallbackInterval, (_) => pollOnce());
            reconnectTimer?.cancel();
            reconnectTimer = Timer(const Duration(seconds: 2), connectSse);
          },
          cancelOnError: false,
        );
      } catch (_) {
        if (closed) return;
        await pollOnce();
        pollTimer ??= Timer.periodic(fallbackInterval, (_) => pollOnce());
        reconnectTimer?.cancel();
        reconnectTimer = Timer(const Duration(seconds: 4), connectSse);
      }
    }

    controller = StreamController<Map<String, dynamic>?>.broadcast(
      onListen: () {
        pollOnce();
        connectSse();
      },
      onCancel: () {
        closed = true;
        pollTimer?.cancel();
        reconnectTimer?.cancel();
        lineSub?.cancel();
        client?.close();
      },
    );

    return controller.stream;
  }

  /// Escuta motoristas online em tempo real no nó compartilhado `/drivers_online`
  static Stream<List<OmniMotoristaTelemetria>> escutarMotoristasProximos() {
    List<OmniMotoristaTelemetria> parseDrivers(Map<dynamic, dynamic>? dados) {
      if (dados == null) return [];
      final lista = <OmniMotoristaTelemetria>[];
      dados.forEach((key, val) {
        if (val is Map) {
          final item = OmniMotoristaTelemetria.fromMap(key.toString(), val);
          if (item.isOnline) {
            lista.add(item);
          }
        }
      });
      return lista;
    }

    if (_database != null) {
      final ref = _database!.ref(OmniRtdbPaths.driversOnlineRoot);
      return ref.onValue.map((event) {
        final snapshot = event.snapshot;
        if (!snapshot.exists || snapshot.value == null || snapshot.value is! Map) return [];
        return parseDrivers(snapshot.value as Map<dynamic, dynamic>);
      });
    }

    return _streamSseNode(
      OmniRtdbPaths.driversOnlineRoot,
      fallbackInterval: const Duration(seconds: 4),
    ).map(parseDrivers);
  }

  /// Lê telemetria pontual de um motorista online em `/drivers_online/{driver_id}`
  static Future<OmniMotoristaTelemetria?> obterTelemetriaMotorista(String driverId) async {
    try {
      if (_database != null) {
        final snap = await _database!.ref(OmniRtdbPaths.driverOnline(driverId)).get();
        if (snap.exists && snap.value is Map) {
          return OmniMotoristaTelemetria.fromMap(driverId, snap.value as Map);
        }
      }
      final raw = await _restRequest(OmniRtdbPaths.driverOnline(driverId), method: 'GET');
      if (raw is Map) {
        return OmniMotoristaTelemetria.fromMap(driverId, raw);
      }
    } catch (_) {}
    return null;
  }

  /// Grava / atualiza snapshot completo da corrida em `/trips/{trip_id}` (PATCH)
  static Future<void> registrarDadosCorridaRtdb(
    String tripId,
    Map<String, dynamic> tripPayload,
  ) async {
    final sanitized = Map<String, dynamic>.from(tripPayload);
    sanitized[OmniRtdbFields.updatedAt] = DateTime.now().millisecondsSinceEpoch;

    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.trip(tripId)).update(sanitized);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.trip(tripId), method: 'PATCH', body: sanitized);
    } catch (_) {}
  }

  /// Busca snapshot instantâneo em `/trips/{trip_id}` (usado ao sincronizar manualmente)
  static Future<Map<String, dynamic>?> obterSnapshotCorrida(String tripId) async {
    if (_database != null) {
      try {
        final snap = await _database!.ref(OmniRtdbPaths.trip(tripId)).get();
        if (snap.exists && snap.value is Map) {
          return Map<String, dynamic>.from(snap.value as Map);
        }
      } catch (_) {}
    }
    try {
      final raw = await _restRequest(OmniRtdbPaths.trip(tripId), method: 'GET');
      if (raw is Map) {
        return Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
    return null;
  }

  /// Escuta atualizações em tempo real da corrida ativa em `/trips/{trip_id}`
  static Stream<Map<String, dynamic>?> escutarCorridaAtiva(String tripId) {
    if (_database != null) {
      final ref = _database!.ref(OmniRtdbPaths.trip(tripId));
      try {
        ref.keepSynced(true);
      } catch (_) {}
      return ref.onValue.map((event) {
        final snapshot = event.snapshot;
        if (!snapshot.exists || snapshot.value == null || snapshot.value is! Map) return null;
        return Map<String, dynamic>.from(snapshot.value as Map);
      });
    }
    return _streamSseNode(
      OmniRtdbPaths.trip(tripId),
      fallbackInterval: const Duration(seconds: 2),
    );
  }

  /// Grava status canônico da corrida em `/trips/{trip_id}/status` (set / PUT)
  static Future<void> atualizarStatusCorrida(String tripId, String canonicalStatus) async {
    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.tripStatus(tripId)).set(canonicalStatus);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.tripStatus(tripId), method: 'PUT', body: canonicalStatus);
    } catch (_) {}
  }

  /// Despacha oferta de corrida para `/dispatch_queue/{driver_id}/{trip_id}` (set / PUT)
  static Future<void> enviarOfertaDespacho({
    required String driverId,
    required String tripId,
    required Map<String, dynamic> offerPayload,
  }) async {
    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.dispatchOffer(driverId, tripId)).set(offerPayload);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(
        OmniRtdbPaths.dispatchOffer(driverId, tripId),
        method: 'PUT',
        body: offerPayload,
      );
    } catch (_) {}
  }

  static int _localChatSeq = 0;

  /// Gera `push_id` síncrono e determinístico antes de persistir no RTDB, evitando duplicidade otimista
  static String gerarPushIdChat(String tripId) {
    if (_database != null) {
      try {
        final key = _database!.ref(OmniRtdbPaths.tripChat(tripId)).push().key;
        if (key != null && key.trim().isNotEmpty) {
          return key.trim();
        }
      } catch (_) {}
    }
    _localChatSeq = (_localChatSeq + 1) % 10000;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return 'pas_${nowMs}_$_localChatSeq';
  }

  /// Envia mensagem no chat mascarado em `/trips/{trip_id}/chat` de forma idempotente (PUT quando `messageId` fornecido)
  static Future<String?> enviarMensagemChat({
    required String tripId,
    required String senderId,
    required String text,
    String? messageId,
    int? createdAtMs,
  }) async {
    final nowMs = createdAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final payload = {
      OmniRtdbFields.senderRole: 'passenger',
      OmniRtdbFields.senderId: senderId,
      OmniRtdbFields.text: text,
      OmniRtdbFields.createdAt: nowMs,
      OmniRtdbFields.isRead: false,
    };

    final cleanId = (messageId ?? '').trim();
    if (cleanId.isNotEmpty) {
      final path = '${OmniRtdbPaths.tripChat(tripId)}/$cleanId';
      if (_database != null) {
        try {
          await _database!.ref(path).set(payload);
          return cleanId;
        } catch (_) {}
      }
      try {
        await _restRequest(path, method: 'PUT', body: payload);
        return cleanId;
      } catch (_) {}
      return cleanId;
    }

    if (_database != null) {
      try {
        final pushRef = _database!.ref(OmniRtdbPaths.tripChat(tripId)).push();
        await pushRef.set(payload);
        return pushRef.key;
      } catch (_) {}
    }

    try {
      final resp = await _restRequest(
        OmniRtdbPaths.tripChat(tripId),
        method: 'POST',
        body: payload,
      );
      if (resp is Map && resp['name'] != null) {
        return resp['name'].toString();
      }
    } catch (_) {}
    return null;
  }

  /// Marca mensagens recebidas do motorista como lidas (`is_read: true`)
  static Future<void> marcarMensagensChatLidas(String tripId, List<String> pushIds) async {
    if (pushIds.isEmpty) return;
    for (final pid in pushIds) {
      final path = '${OmniRtdbPaths.tripChat(tripId)}/$pid';
      if (_database != null) {
        try {
          await _database!.ref(path).update({OmniRtdbFields.isRead: true});
          continue;
        } catch (_) {}
      }
      try {
        await _restRequest(path, method: 'PATCH', body: {OmniRtdbFields.isRead: true});
      } catch (_) {}
    }
  }

  /// Escuta mensagens em tempo real em `/trips/{trip_id}/chat` (SDK onChildAdded + SSE REST fallback)
  /// Emite Map com `'push_id'` para permitir deduplicação e sincronia bidirecional completa.
  static Stream<Map<String, dynamic>> escutarChatCorrida(String tripId) {
    if (_database != null) {
      final ref = _database!.ref(OmniRtdbPaths.tripChat(tripId));
      try {
        ref.keepSynced(true);
      } catch (_) {}
      return ref.onChildAdded.map((event) {
        final val = event.snapshot.value;
        if (val is Map) {
          final map = Map<String, dynamic>.from(val);
          if (event.snapshot.key != null) {
            map['push_id'] = event.snapshot.key;
          }
          return map;
        }
        return <String, dynamic>{};
      });
    }

    late final StreamController<Map<String, dynamic>> controller;
    final seenKeys = <String>{};
    StreamSubscription<Map<String, dynamic>?>? sub;

    controller = StreamController<Map<String, dynamic>>.broadcast(
      onListen: () {
        sub = _streamSseNode(
          OmniRtdbPaths.tripChat(tripId),
          fallbackInterval: const Duration(seconds: 2),
        ).listen((chatMap) {
          if (chatMap == null || controller.isClosed) return;
          final entries = chatMap.entries.where((e) => e.value is Map).toList();
          entries.sort((a, b) {
            final ta = ((a.value as Map)[OmniRtdbFields.createdAt] as num?)?.toInt() ?? 0;
            final tb = ((b.value as Map)[OmniRtdbFields.createdAt] as num?)?.toInt() ?? 0;
            return ta.compareTo(tb);
          });
          for (final entry in entries) {
            if (seenKeys.contains(entry.key)) continue;
            seenKeys.add(entry.key);
            final msg = Map<String, dynamic>.from(entry.value as Map);
            msg['push_id'] = entry.key;
            if (!controller.isClosed) controller.add(msg);
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );

    return controller.stream;
  }

  /// Aciona alerta crítico SOS em `/trips/{trip_id}/sos` (set / PUT)
  static Future<void> enviarAlertaSos({
    required String tripId,
    required String passengerId,
    required String driverId,
    required double lat,
    required double lng,
  }) async {
    final payload = {
      OmniRtdbFields.triggeredBy: 'passenger',
      OmniRtdbFields.passengerId: passengerId,
      OmniRtdbFields.driverId: driverId,
      OmniRtdbFields.lat: lat,
      OmniRtdbFields.lng: lng,
      OmniRtdbFields.status: 'ACTIVE',
      OmniRtdbFields.createdAt: DateTime.now().toUtc().toIso8601String(),
    };

    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.tripSos(tripId)).set(payload);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.tripSos(tripId), method: 'PUT', body: payload);
    } catch (_) {}
  }

  /// Atualiza flags de monitoramento e segurança da corrida em `/trips/{trip_id}/safety`
  static Future<void> atualizarFlagSegurancaCorrida(
    String tripId,
    Map<String, dynamic> patch,
  ) async {
    final sanitized = Map<String, dynamic>.from(patch);
    sanitized[OmniRtdbFields.updatedAt] = DateTime.now().millisecondsSinceEpoch;
    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.tripSafety(tripId)).update(sanitized);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.tripSafety(tripId), method: 'PATCH', body: sanitized);
    } catch (_) {}
  }

  /// Grava snapshot completo de rastreamento compartilhado em `/shared_tracks/{shareToken}`
  static Future<void> publicarRastreamentoCompartilhado(
    String shareToken,
    Map<String, dynamic> payload,
  ) async {
    final token = shareToken.trim();
    if (token.isEmpty) return;
    final sanitized = Map<String, dynamic>.from(payload);
    sanitized[OmniRtdbFields.updatedAt] = DateTime.now().millisecondsSinceEpoch;

    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.sharedTrack(token)).set(sanitized);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.sharedTrack(token), method: 'PUT', body: sanitized);
    } catch (_) {}
  }

  /// Atualiza posição ou status em `/shared_tracks/{shareToken}` em tempo real
  static Future<void> atualizarTelemetriaCompartilhada(
    String shareToken,
    Map<String, dynamic> patch,
  ) async {
    final token = shareToken.trim();
    if (token.isEmpty) return;
    final sanitized = Map<String, dynamic>.from(patch);
    sanitized[OmniRtdbFields.updatedAt] = DateTime.now().millisecondsSinceEpoch;

    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.sharedTrack(token)).update(sanitized);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.sharedTrack(token), method: 'PATCH', body: sanitized);
    } catch (_) {}
  }

  /// Publica oferta particular diretamente em `/private_offers/{offer_id}` caso o backend PHP esteja offline
  static Future<void> publicarOfertaPrivada(
    String offerId,
    Map<String, dynamic> payload,
  ) async {
    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.privateOffer(offerId)).set(payload);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.privateOffer(offerId), method: 'PUT', body: payload);
    } catch (_) {}
  }

  /// Escuta lances enviados por motoristas em `/private_bids/{offer_id}`
  static Stream<List<Map<String, dynamic>>> escutarLancesPrivados(String offerId) {
    List<Map<String, dynamic>> parseBids(Map<dynamic, dynamic>? val) {
      if (val == null) return [];
      final lista = <Map<String, dynamic>>[];
      val.forEach((key, v) {
        if (v is Map) {
          final m = Map<String, dynamic>.from(v);
          m.putIfAbsent(OmniRtdbFields.bidId, () => key.toString());
          lista.add(m);
        }
      });
      lista.sort((a, b) {
        final ba = (a[OmniRtdbFields.bidAmount] as num?)?.toDouble() ?? 0.0;
        final bb = (b[OmniRtdbFields.bidAmount] as num?)?.toDouble() ?? 0.0;
        return ba.compareTo(bb);
      });
      return lista;
    }

    if (_database != null) {
      final ref = _database!.ref(OmniRtdbPaths.privateBids(offerId));
      return ref.onValue.map((event) {
        final val = event.snapshot.value;
        if (val is! Map) return <Map<String, dynamic>>[];
        return parseBids(val);
      });
    }

    return _streamSseNode(
      OmniRtdbPaths.privateBids(offerId),
      fallbackInterval: const Duration(seconds: 3),
    ).map(parseBids);
  }

  /// Grava ou atualiza token push e tópicos do passageiro em `/passageiros_push/{passenger_id}`
  /// e espelha em `/passageiro_dispositivos/{passenger_id}` (PATCH, sem sobrescrever `incoming_call`)
  static Future<void> registrarTokenPushRtdb(
    String passengerId,
    Map<String, dynamic> payload,
  ) async {
    final pid = passengerId.trim();
    if (pid.isEmpty) return;
    final sanitized = Map<String, dynamic>.from(payload);
    sanitized[OmniRtdbFields.updatedAt] = DateTime.now().millisecondsSinceEpoch;

    final passengerDevicePath = '${OmniRtdbPaths.passengerDevicesRoot}/$pid';
    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.passageiroPush(pid)).set(sanitized);
        await _database!.ref(OmniRtdbPaths.passageiroDispositivo(pid)).update(sanitized);
        await _database!.ref(passengerDevicePath).update(sanitized);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.passageiroPush(pid), method: 'PUT', body: sanitized);
    } catch (_) {}
    try {
      await _restRequest(OmniRtdbPaths.passageiroDispositivo(pid), method: 'PATCH', body: sanitized);
    } catch (_) {}
    try {
      await _restRequest(passengerDevicePath, method: 'PATCH', body: sanitized);
    } catch (_) {}
  }

  /// Escuta campanhas promocionais em tempo real em `/campanhas_passageiro` (SDK + SSE fallback)
  static Stream<List<OmniCampanhaPassageiro>> escutarCampanhasPassageiro() {
    List<OmniCampanhaPassageiro> parseCampanhas(Map<dynamic, dynamic>? val) {
      if (val == null) return [];
      final lista = <OmniCampanhaPassageiro>[];
      val.forEach((key, v) {
        if (v is Map) {
          lista.add(OmniCampanhaPassageiro.fromMap(key.toString(), v));
        }
      });
      lista.sort((a, b) => b.id.compareTo(a.id));
      return lista;
    }

    if (_database != null) {
      final ref = _database!.ref(OmniRtdbPaths.campanhasPassageiroRoot);
      return ref.onValue.map((event) {
        final val = event.snapshot.value;
        if (val is! Map) return <OmniCampanhaPassageiro>[];
        return parseCampanhas(val);
      });
    }

    return _streamSseNode(
      OmniRtdbPaths.campanhasPassageiroRoot,
      fallbackInterval: const Duration(seconds: 6),
    ).map(parseCampanhas);
  }

  static String construirChaveContatoVoz({
    required String tripId,
    required String passengerId,
    String passengerPhoneMasked = '',
  }) {
    final phoneDigits = passengerPhoneMasked.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final pid = passengerId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    final tid = tripId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
    if (tid.isNotEmpty && pid.isNotEmpty) return '${tid}_$pid';
    if (pid.isNotEmpty && phoneDigits.isNotEmpty) return '${pid}_$phoneDigits';
    if (pid.isNotEmpty) return pid;
    if (tid.isNotEmpty) return tid;
    return phoneDigits.isNotEmpty ? 'tel_$phoneDigits' : 'contato_omni';
  }

  /// Cria ou atualiza chamada WebRTC nos paths oficiais compartilhados com o App Motorista:
  ///   - `/chamadas_voz/{call_id}` (sala completa com offer/answer/status)
  ///   - `/trips/{trip_id}/voice_call` (resumo da chamada na corrida)
  ///   - `/motorista_dispositivos/{driver_id}/incoming_call` ou `/passageiro_dispositivos/{passenger_id}/incoming_call`
  ///   - `/contatos_voz_corrida/{contact_bridge_key}`
  static Future<void> criarOuAtualizarChamadaWebRtc({
    required String tripId,
    required String callId,
    required Map<String, dynamic> payload,
    String? passengerId,
    String? driverId,
    String? contactBridgeKey,
    bool atualizarResumo = true,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final sanitized = Map<String, dynamic>.from(payload);
    sanitized[OmniRtdbFields.updatedAt] = nowMs;
    final rawStatus = (sanitized[OmniRtdbFields.status] ?? sanitized[OmniRtdbFields.state] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (rawStatus.isNotEmpty) {
      sanitized[OmniRtdbFields.status] = rawStatus;
      sanitized[OmniRtdbFields.state] = rawStatus;
    }

    final effPassengerId = (passengerId ?? sanitized['passenger_id'] ?? '').toString().trim();
    var effDriverId = (driverId ?? sanitized['driver_id'] ?? '').toString().trim();
    final effCallerRole = (sanitized['caller_role'] ?? '').toString().trim().toLowerCase();
    final effBridgeKey = (contactBridgeKey ?? sanitized['contact_bridge_key'] ?? '').toString().trim();

    if (effCallerRole == 'passenger' && effDriverId.isEmpty && tripId.isNotEmpty) {
      try {
        final tripSnap = await obterSnapshotCorrida(tripId);
        final snapDrv = (tripSnap?[OmniRtdbFields.driverId] ?? '').toString().trim();
        if (snapDrv.isNotEmpty) {
          effDriverId = snapDrv;
          sanitized[OmniRtdbFields.driverId] = snapDrv;
        }
      } catch (_) {}
    }

    Future<void> writeOrPatch(String path, Map<String, dynamic> data, {bool replace = false}) async {
      if (_database != null) {
        try {
          if (replace) {
            await _database!.ref(path).set(data);
          } else {
            await _database!.ref(path).update(data);
          }
          return;
        } catch (_) {}
      }
      try {
        await _restRequest(path, method: replace ? 'PUT' : 'PATCH', body: data);
      } catch (_) {}
    }

    final isInitialCreation = sanitized.containsKey('offer') || effCallerRole.isNotEmpty;
    await writeOrPatch(
      OmniRtdbPaths.chamadaVozRoom(callId),
      sanitized,
      replace: sanitized.containsKey('offer'),
    );

    if (!atualizarResumo) return;

    final summaryPatch = <String, dynamic>{
      OmniRtdbFields.callId: callId,
      if (tripId.isNotEmpty) OmniRtdbFields.tripId: tripId,
      if (effDriverId.isNotEmpty) OmniRtdbFields.driverId: effDriverId,
      if (sanitized['driver_name'] != null) 'driver_name': sanitized['driver_name'],
      if (effPassengerId.isNotEmpty) OmniRtdbFields.passengerId: effPassengerId,
      if (sanitized['passenger_name'] != null) 'passenger_name': sanitized['passenger_name'],
      if (sanitized['caller_role'] != null) OmniRtdbFields.callerRole: effCallerRole,
      if (sanitized['callee_role'] != null) OmniRtdbFields.calleeRole: sanitized['callee_role'],
      if (sanitized['caller_name'] != null) 'caller_name': sanitized['caller_name'],
      if (effBridgeKey.isNotEmpty) OmniRtdbFields.contactBridgeKey: effBridgeKey,
      if (rawStatus.isNotEmpty) OmniRtdbFields.status: rawStatus,
      if (rawStatus.isNotEmpty) OmniRtdbFields.state: rawStatus,
      OmniRtdbFields.updatedAt: nowMs,
    };

    final pendingWrites = <Future<void>>[];
    if (tripId.isNotEmpty) {
      pendingWrites.add(
        writeOrPatch(OmniRtdbPaths.tripVoiceCall(tripId), summaryPatch, replace: isInitialCreation),
      );
      pendingWrites.add(
        writeOrPatch(
          OmniRtdbPaths.tripWebRtcCall(tripId, callId),
          summaryPatch,
          replace: isInitialCreation,
        ),
      );
      pendingWrites.add(
        writeOrPatch(OmniRtdbPaths.tripActiveCall(tripId), summaryPatch, replace: isInitialCreation),
      );
    }
    if (effCallerRole == 'passenger' && effDriverId.isNotEmpty) {
      pendingWrites.add(
        writeOrPatch(
          OmniRtdbPaths.motoristaIncomingCall(effDriverId),
          summaryPatch,
          replace: isInitialCreation,
        ),
      );
    } else if (effPassengerId.isNotEmpty) {
      pendingWrites.add(
        writeOrPatch(OmniRtdbPaths.passageiroIncomingCall(effPassengerId), summaryPatch, replace: false),
      );
      pendingWrites.add(
        writeOrPatch(
          OmniRtdbPaths.passengerDeviceIncomingCall(effPassengerId),
          summaryPatch,
          replace: false,
        ),
      );
    }
    if (effBridgeKey.isNotEmpty && isInitialCreation) {
      pendingWrites.add(
        writeOrPatch(
          OmniRtdbPaths.contatoVozBridge(effBridgeKey),
          {
            ...summaryPatch,
            'last_call_id': callId,
            'rtdb_room_path': OmniRtdbPaths.chamadaVozRoom(callId),
          },
          replace: true,
        ),
      );
    }
    if (pendingWrites.isNotEmpty) {
      await Future.wait(pendingWrites);
    }
  }

  /// Envia candidato ICE para `/chamadas_voz/{call_id}/{caller|callee}_candidates` e espelhos na corrida
  static Future<void> adicionarIceCandidateWebRtc({
    required String tripId,
    required String callId,
    required bool isCaller,
    required Map<String, dynamic> candidate,
  }) async {
    final candSuffix = isCaller ? 'caller_candidates' : 'callee_candidates';
    final paths = <String>[
      isCaller
          ? OmniRtdbPaths.chamadaVozCallerCandidates(callId)
          : OmniRtdbPaths.chamadaVozCalleeCandidates(callId),
      if (tripId.isNotEmpty) '${OmniRtdbPaths.tripWebRtcCall(tripId, callId)}/$candSuffix',
      if (tripId.isNotEmpty) '${OmniRtdbPaths.tripVoiceCall(tripId)}/$candSuffix',
    ];

    Future<void> pushTo(String path) async {
      if (_database != null) {
        try {
          await _database!.ref(path).push().set(candidate);
          return;
        } catch (_) {}
      }
      try {
        await _restRequest(path, method: 'POST', body: candidate);
      } catch (_) {}
    }

    await Future.wait(paths.map(pushTo));
  }

  /// Escuta candidatos ICE remotos em tempo real (`onChildAdded` + SSE fallback)
  static Stream<Map<String, dynamic>> escutarCandidatosIceRemotos(
    String tripId,
    String callId, {
    required bool expectCaller,
  }) {
    final candPath = expectCaller
        ? OmniRtdbPaths.chamadaVozCallerCandidates(callId)
        : OmniRtdbPaths.chamadaVozCalleeCandidates(callId);

    if (_database != null) {
      final ref = _database!.ref(candPath);
      return ref.onChildAdded.map((event) {
        final val = event.snapshot.value;
        if (val is Map) {
          final m = Map<String, dynamic>.from(val);
          if (event.snapshot.key != null) m['_cand_key'] = event.snapshot.key;
          return m;
        }
        return <String, dynamic>{};
      });
    }

    late final StreamController<Map<String, dynamic>> controller;
    final seen = <String>{};
    StreamSubscription<Map<String, dynamic>?>? sub;

    controller = StreamController<Map<String, dynamic>>.broadcast(
      onListen: () {
        sub = _streamSseNode(
          candPath,
          fallbackInterval: const Duration(milliseconds: 900),
        ).listen((candMap) {
          if (candMap == null || controller.isClosed) return;
          for (final entry in candMap.entries) {
            if (seen.contains(entry.key) || entry.value is! Map) continue;
            seen.add(entry.key);
            final m = Map<String, dynamic>.from(entry.value as Map);
            m['_cand_key'] = entry.key;
            if (!controller.isClosed) controller.add(m);
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );

    return controller.stream;
  }

  /// Atualiza indicador de microfone mudo na sala WebRTC (`/chamadas_voz/{call_id}`)
  static Future<void> atualizarMudoChamadaWebRtc(
    String tripId,
    String callId, {
    required bool muted,
    bool isPassenger = true,
  }) async {
    final field = isPassenger ? 'passenger_muted' : 'driver_muted';
    final patch = {
      field: muted,
      OmniRtdbFields.updatedAt: DateTime.now().millisecondsSinceEpoch,
    };
    if (_database != null) {
      try {
        await _database!.ref(OmniRtdbPaths.chamadaVozRoom(callId)).update(patch);
        return;
      } catch (_) {}
    }
    try {
      await _restRequest(OmniRtdbPaths.chamadaVozRoom(callId), method: 'PATCH', body: patch);
    } catch (_) {}
  }

  /// Lê imediatamente a sala completa de chamada WebRTC em `/chamadas_voz/{call_id}`
  static Future<Map<String, dynamic>?> obterSalaChamadaWebRtc(
    String callId, {
    String? tripId,
  }) async {
    Future<Map<String, dynamic>?> readNode(String path) async {
      if (_database != null) {
        try {
          final snap = await _database!.ref(path).get();
          if (snap.exists && snap.value is Map) {
            return Map<String, dynamic>.from(snap.value as Map);
          }
        } catch (_) {}
      }
      try {
        final raw = await _restRequest(path, method: 'GET');
        if (raw is Map) {
          return Map<String, dynamic>.from(raw);
        }
      } catch (_) {}
      return null;
    }

    final primary = await readNode(OmniRtdbPaths.chamadaVozRoom(callId));
    if (primary != null) return primary;
    if (tripId != null && tripId.isNotEmpty) {
      return readNode(OmniRtdbPaths.tripWebRtcCall(tripId, callId));
    }
    return null;
  }

  /// Escuta sinalização WebRTC em tempo real em `/chamadas_voz/{call_id}`
  static Stream<Map<String, dynamic>?> escutarChamadaWebRtc(
    String tripId,
    String callId,
  ) {
    final path = OmniRtdbPaths.chamadaVozRoom(callId);
    if (_database != null) {
      final ref = _database!.ref(path);
      return ref.onValue.map((event) {
        final val = event.snapshot.value;
        if (!event.snapshot.exists || val == null || val is! Map) return null;
        return Map<String, dynamic>.from(val);
      });
    }
    return _streamSseNode(path, fallbackInterval: const Duration(milliseconds: 900));
  }

  static const Set<String> _ringingCallStatuses = {
    'RINGING',
    'CALLING',
    'INCOMING',
    'INITIATED',
    'PREPARING',
    'OFFER',
    'OFFERING',
    'PENDING',
  };

  static const Set<String> _terminalCallStatuses = {
    'ENDED',
    'REJECTED',
    'DECLINED',
    'MISSED',
    'CANCELLED',
    'FAILED',
    'CONNECTED',
    'ANSWERED',
  };

  static Map<String, dynamic> normalizarPayloadChamadaWebRtc(
    Map raw, {
    String? fallbackCallId,
  }) {
    final map = Map<String, dynamic>.from(raw);
    final callId = (map['call_id'] ?? map['callId'] ?? map['id'] ?? fallbackCallId ?? '')
        .toString()
        .trim();
    final callerRole = (map['caller_role'] ??
            map['callerRole'] ??
            map['role'] ??
            map['caller_type'] ??
            map['from'] ??
            '')
        .toString()
        .trim()
        .toLowerCase();
    final calleeRole = (map['callee_role'] ?? map['calleeRole'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final status = (map['status'] ?? map['state'] ?? map['call_status'] ?? '')
        .toString()
        .trim()
        .toUpperCase();
    final callerId = (map['caller_id'] ?? map['callerId'] ?? map['driver_id'] ?? '').toString().trim();
    final callerName =
        (map['caller_name'] ?? map['callerName'] ?? map['driver_name'] ?? '').toString().trim();
    final updatedAt = (map['updated_at'] as num?)?.toInt() ??
        (map['updatedAt'] as num?)?.toInt() ??
        (map['created_at'] as num?)?.toInt() ??
        (map['createdAt'] as num?)?.toInt() ??
        0;

    return <String, dynamic>{
      ...map,
      if (callId.isNotEmpty) 'call_id': callId,
      if (callerRole.isNotEmpty) 'caller_role': callerRole,
      if (calleeRole.isNotEmpty) 'callee_role': calleeRole,
      if (status.isNotEmpty) 'status': status,
      if (callerId.isNotEmpty) 'caller_id': callerId,
      if (callerName.isNotEmpty) 'caller_name': callerName,
      'updated_at': updatedAt,
    };
  }

  static bool ehChamadaRecebidaDoMotorista(Map<String, dynamic>? data) {
    if (data == null) return false;
    final role = (data['caller_role'] ?? '').toString().toLowerCase();
    if (role == 'passenger' || role == 'passageiro') return false;
    if (role == 'driver' || role == 'motorista') return true;
    final calleeRole = (data['callee_role'] ?? '').toString().toLowerCase();
    if (calleeRole == 'passenger' || calleeRole == 'passageiro') return true;
    return data['offer'] != null;
  }

  static bool ehStatusChamadaTocando(Map<String, dynamic>? data) {
    if (data == null) return false;
    final callId = (data['call_id'] ?? '').toString().trim();
    if (callId.isEmpty) return false;
    final status = (data['status'] ?? '').toString().toUpperCase();
    if (_terminalCallStatuses.contains(status)) return false;
    final updatedAt = (data['updated_at'] as num?)?.toInt() ?? 0;
    if (updatedAt > 0) {
      final idadeMs = DateTime.now().millisecondsSinceEpoch - updatedAt;
      // Ignora registros fantasmas muito antigos (> 6h) tolerando eventual diferença de relógio entre aparelhos
      if (idadeMs > 21600000) return false;
    }
    if (_ringingCallStatuses.contains(status)) return true;
    return status.isEmpty && data['offer'] != null && data['answer'] == null;
  }

  static Map<String, dynamic>? _selecionarChamadaAtivaCombinada({
    Map<String, dynamic>? voiceCallRaw,
    Map<String, dynamic>? passengerIncomingRaw,
    Map<String, dynamic>? legacyActiveRaw,
    Map<String, dynamic>? legacyCallsMapRaw,
  }) {
    final todosNorms = <Map<String, dynamic>>[];

    void coletar(Map<String, dynamic>? raw, {String? fallbackId}) {
      if (raw == null || raw.isEmpty) return;
      todosNorms.add(normalizarPayloadChamadaWebRtc(raw, fallbackCallId: fallbackId));
    }

    coletar(passengerIncomingRaw);
    coletar(voiceCallRaw);
    coletar(legacyActiveRaw);
    if (legacyCallsMapRaw != null) {
      for (final entry in legacyCallsMapRaw.entries) {
        if (entry.value is Map) {
          coletar(
            Map<String, dynamic>.from(entry.value as Map),
            fallbackId: entry.key.toString(),
          );
        }
      }
    }

    if (todosNorms.isEmpty) return null;

    // Se algum canal já registrou status terminal para o mesmo call_id, não reabre modal com snapshot antigo
    final terminalIds = <String>{};
    for (final m in todosNorms) {
      final cid = (m['call_id'] ?? '').toString();
      final st = (m['status'] ?? '').toString().toUpperCase();
      if (cid.isNotEmpty && _terminalCallStatuses.contains(st)) {
        terminalIds.add(cid);
      }
    }

    final tocando = todosNorms.where((m) {
      final cid = (m['call_id'] ?? '').toString();
      if (cid.isEmpty || terminalIds.contains(cid)) return false;
      return ehChamadaRecebidaDoMotorista(m) && ehStatusChamadaTocando(m);
    }).toList();

    if (tocando.isNotEmpty) {
      tocando.sort(
        (a, b) => ((b['updated_at'] as num?)?.toInt() ?? 0)
            .compareTo((a['updated_at'] as num?)?.toInt() ?? 0),
      );
      return tocando.first;
    }

    final terminais = todosNorms.where((m) {
      final st = (m['status'] ?? '').toString().toUpperCase();
      return _terminalCallStatuses.contains(st);
    }).toList();
    if (terminais.isNotEmpty) {
      terminais.sort(
        (a, b) => ((b['updated_at'] as num?)?.toInt() ?? 0)
            .compareTo((a['updated_at'] as num?)?.toInt() ?? 0),
      );
      return terminais.first;
    }

    todosNorms.sort(
      (a, b) => ((b['updated_at'] as num?)?.toInt() ?? 0)
          .compareTo((a['updated_at'] as num?)?.toInt() ?? 0),
    );
    return todosNorms.first;
  }

  /// Escuta chamada recebida do motorista em tempo real combinando:
  ///   1) `/trips/{trip_id}/voice_call` (path oficial do App Motorista na corrida)
  ///   2) `/passageiro_dispositivos/{passenger_id}/incoming_call` (path oficial direto no dispositivo do passageiro)
  ///   3) Paths legados (`active_call` / `webrtc_calls`) para compatibilidade retroativa
  static Stream<Map<String, dynamic>?> escutarChamadaAtivaCorrida(
    String tripId, {
    String? passengerId,
  }) {
    final cleanTripId = tripId.trim();
    final cleanPassengerId = (passengerId ?? '').trim();

    late final StreamController<Map<String, dynamic>?> controller;
    Map<String, dynamic>? lastVoiceCall;
    Map<String, dynamic>? lastPassengerIncoming;
    Map<String, dynamic>? lastLegacyActive;
    Map<String, dynamic>? lastLegacyCallsMap;
    final List<StreamSubscription<Map<String, dynamic>?>> subs = [];

    void emitCombined() {
      if (controller.isClosed) return;
      controller.add(
        _selecionarChamadaAtivaCombinada(
          voiceCallRaw: lastVoiceCall,
          passengerIncomingRaw: lastPassengerIncoming,
          legacyActiveRaw: lastLegacyActive,
          legacyCallsMapRaw: lastLegacyCallsMap,
        ),
      );
    }

    Stream<Map<String, dynamic>?> listenNode(String path, Duration fallbackInterval) {
      if (_database != null) {
        return _database!.ref(path).onValue.map((event) {
          final val = event.snapshot.value;
          if (!event.snapshot.exists || val == null || val is! Map) return null;
          return Map<String, dynamic>.from(val);
        });
      }
      return _streamSseNode(path, fallbackInterval: fallbackInterval);
    }

    controller = StreamController<Map<String, dynamic>?>.broadcast(
      onListen: () {
        if (cleanTripId.isNotEmpty) {
          subs.add(
            listenNode(OmniRtdbPaths.tripVoiceCall(cleanTripId), const Duration(seconds: 2))
                .listen((val) {
              lastVoiceCall = val;
              emitCombined();
            }),
          );
          subs.add(
            listenNode(OmniRtdbPaths.tripActiveCall(cleanTripId), const Duration(seconds: 3))
                .listen((val) {
              lastLegacyActive = val;
              emitCombined();
            }),
          );
          subs.add(
            listenNode(OmniRtdbPaths.tripWebRtcCallsRoot(cleanTripId), const Duration(seconds: 3))
                .listen((val) {
              lastLegacyCallsMap = val;
              emitCombined();
            }),
          );
        }
        if (cleanPassengerId.isNotEmpty) {
          subs.add(
            listenNode(
              OmniRtdbPaths.passageiroIncomingCall(cleanPassengerId),
              const Duration(seconds: 2),
            ).listen((val) {
              lastPassengerIncoming = val;
              emitCombined();
            }),
          );
          subs.add(
            listenNode(
              OmniRtdbPaths.passengerDeviceIncomingCall(cleanPassengerId),
              const Duration(seconds: 3),
            ).listen((val) {
              if (val != null) {
                lastPassengerIncoming = val;
                emitCombined();
              }
            }),
          );
        }
      },
      onCancel: () {
        for (final s in subs) {
          s.cancel();
        }
        subs.clear();
      },
    );

    return controller.stream;
  }

  /// Atualiza status final da chamada WebRTC (ended / rejected / missed) em todos os nós do contrato
  static Future<void> encerrarChamadaWebRtc(
    String tripId,
    String callId, {
    String status = 'ended',
    String? passengerId,
    String? driverId,
    String? rejectedBy,
    String? rejectionReason,
    String? rejectionMessage,
    String? endedBy,
    String? contactBridgeKey,
  }) async {
    final normalizedStatus = status.trim().toLowerCase();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final bool isRejected = normalizedStatus == 'rejected' || normalizedStatus == 'declined';
    final effRejectedBy = rejectedBy ?? (isRejected ? 'passenger' : null);
    final effRejectionReason = rejectionReason ?? (isRejected ? 'passenger_rejected' : null);
    final effRejectionMessage = rejectionMessage ??
        (isRejected ? 'O passageiro recusou a chamada telefônica' : null);
    final effEndedBy = endedBy ?? (isRejected ? 'passenger' : null);

    final roomPatch = <String, dynamic>{
      OmniRtdbFields.status: normalizedStatus,
      OmniRtdbFields.state: normalizedStatus,
      if (effRejectedBy != null) OmniRtdbFields.rejectedBy: effRejectedBy,
      if (effRejectionReason != null) OmniRtdbFields.rejectionReason: effRejectionReason,
      if (effRejectionMessage != null) OmniRtdbFields.rejectionMessage: effRejectionMessage,
      if (effEndedBy != null) 'ended_by': effEndedBy,
      'ended_at': nowMs,
      OmniRtdbFields.updatedAt: nowMs,
    };
    final summaryPatch = <String, dynamic>{
      OmniRtdbFields.callId: callId,
      OmniRtdbFields.status: normalizedStatus,
      OmniRtdbFields.state: normalizedStatus,
      if (effRejectedBy != null) OmniRtdbFields.rejectedBy: effRejectedBy,
      if (effRejectionReason != null) OmniRtdbFields.rejectionReason: effRejectionReason,
      if (effRejectionMessage != null) OmniRtdbFields.rejectionMessage: effRejectionMessage,
      if (effEndedBy != null) 'ended_by': effEndedBy,
      'ended_at': nowMs,
      OmniRtdbFields.updatedAt: nowMs,
    };

    Future<void> patchNode(String path, Map<String, dynamic> body) async {
      if (_database != null) {
        try {
          await _database!.ref(path).update(body);
          return;
        } catch (_) {}
      }
      try {
        await _restRequest(path, method: 'PATCH', body: body);
      } catch (_) {}
    }

    final cleanPassenger = (passengerId ?? '').trim();
    final cleanDriver = (driverId ?? '').trim();
    final effBridgeKey = (contactBridgeKey ?? '').trim().isNotEmpty
        ? contactBridgeKey!.trim()
        : (tripId.isNotEmpty && cleanPassenger.isNotEmpty
            ? construirChaveContatoVoz(tripId: tripId, passengerId: cleanPassenger)
            : '');

    final pendingPatches = <Future<void>>[
      patchNode(OmniRtdbPaths.chamadaVozRoom(callId), roomPatch),
    ];
    if (tripId.isNotEmpty) {
      pendingPatches.add(patchNode(OmniRtdbPaths.tripVoiceCall(tripId), summaryPatch));
      pendingPatches.add(patchNode(OmniRtdbPaths.tripWebRtcCall(tripId, callId), summaryPatch));
      pendingPatches.add(patchNode(OmniRtdbPaths.tripActiveCall(tripId), summaryPatch));
    }
    if (cleanPassenger.isNotEmpty) {
      pendingPatches.add(patchNode(OmniRtdbPaths.passageiroIncomingCall(cleanPassenger), summaryPatch));
      pendingPatches.add(patchNode(OmniRtdbPaths.passengerDeviceIncomingCall(cleanPassenger), summaryPatch));
    }
    if (cleanDriver.isNotEmpty) {
      pendingPatches.add(patchNode(OmniRtdbPaths.motoristaIncomingCall(cleanDriver), summaryPatch));
    }
    if (effBridgeKey.isNotEmpty) {
      pendingPatches.add(patchNode(OmniRtdbPaths.contatoVozBridge(effBridgeKey), summaryPatch));
    }
    await Future.wait(pendingPatches);
  }

  /// Escuta eventos de comportamento do motorista em `/trips/{trip_id}/driver_behavior`
  static Stream<Map<String, dynamic>?> escutarComportamentoMotorista(String tripId) {
    final path = OmniRtdbPaths.tripDriverBehavior(tripId);
    if (_database != null) {
      return _database!.ref(path).onValue.map((event) {
        final val = event.snapshot.value;
        if (!event.snapshot.exists || val == null || val is! Map) return null;
        return Map<String, dynamic>.from(val);
      });
    }
    return _streamSseNode(path, fallbackInterval: const Duration(seconds: 2));
  }

  /// Escuta telemetria ao vivo do motorista vinculado em `/drivers_online/{driver_id}`
  static Stream<OmniMotoristaTelemetria?> escutarTelemetriaMotoristaAtivo(String driverId) {
    final cleanId = driverId.trim();
    if (cleanId.isEmpty) return const Stream.empty();
    final path = OmniRtdbPaths.driverOnline(cleanId);
    if (_database != null) {
      return _database!.ref(path).onValue.map((event) {
        final val = event.snapshot.value;
        if (!event.snapshot.exists || val == null || val is! Map) return null;
        return OmniMotoristaTelemetria.fromMap(cleanId, val);
      });
    }
    return _streamSseNode(path, fallbackInterval: const Duration(seconds: 2)).map((map) {
      if (map == null) return null;
      return OmniMotoristaTelemetria.fromMap(cleanId, map);
    });
  }

  /// Procura no Firebase RTDB `/trips` a última corrida não-terminal vinculada ao passageiro para recuperação após fechamento inesperado
  static Future<Map<String, dynamic>?> buscarUltimaCorridaAtivaPassageiroRtdb(
    String passengerId,
  ) async {
    final pid = passengerId.trim();
    if (pid.isEmpty) return null;

    const terminalStatuses = {
      'COMPLETED',
      'CANCELLED',
      'CANCELLED_BY_PASSENGER',
      'CANCELLED_BY_DRIVER',
      'DECLINED',
      'CONCLUIDA',
      'CANCELADAPASSAGEIRO',
      'CANCELADAMOTORISTA',
    };

    Map<String, dynamic>? pickNewestActive(Map<dynamic, dynamic>? rawMap) {
      if (rawMap == null || rawMap.isEmpty) return null;
      final candidates = <Map<String, dynamic>>[];
      rawMap.forEach((key, val) {
        if (val is Map) {
          final m = Map<String, dynamic>.from(val);
          final rowPid = (m['passenger_id'] ?? m['passageiro_id'] ?? '').toString().trim();
          if (rowPid != pid) return;
          final st = (m['status'] ?? '').toString().trim().toUpperCase();
          if (st.isEmpty || terminalStatuses.contains(st)) return;
          m.putIfAbsent('trip_id', () => key.toString());
          m.putIfAbsent('id', () => (m['trip_id'] ?? key).toString());
          candidates.add(m);
        }
      });
      if (candidates.isEmpty) return null;
      candidates.sort((a, b) {
        final ta = (a['updated_at'] as num?)?.toInt() ??
            (a['created_at'] as num?)?.toInt() ??
            0;
        final tb = (b['updated_at'] as num?)?.toInt() ??
            (b['created_at'] as num?)?.toInt() ??
            0;
        return tb.compareTo(ta);
      });
      return candidates.first;
    }

    if (_database != null) {
      try {
        final snap = await _database!
            .ref(OmniRtdbPaths.tripsRoot)
            .orderByChild(OmniRtdbFields.passengerId)
            .equalTo(pid)
            .get()
            .timeout(const Duration(seconds: 6));
        if (snap.exists && snap.value is Map) {
          final found = pickNewestActive(snap.value as Map);
          if (found != null) return found;
        }
      } catch (_) {}
    }

    try {
      final cleanBase = OmniRtdbConfig.databaseUrl.replaceAll(RegExp(r'/+$'), '');
      final encodedPid = Uri.encodeQueryComponent('"$pid"');
      final filteredUri = Uri.parse(
        '$cleanBase/${OmniRtdbPaths.tripsRoot}.json?orderBy=%22passenger_id%22&equalTo=$encodedPid',
      );
      final resp = await http
          .get(filteredUri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final decoded = jsonDecode(resp.body);
        if (decoded is Map) {
          final found = pickNewestActive(decoded);
          if (found != null) return found;
        }
      }
    } catch (_) {
      try {
        final rawAll = await _restRequest(OmniRtdbPaths.tripsRoot, method: 'GET');
        if (rawAll is Map) {
          return pickNewestActive(rawAll);
        }
      } catch (_) {}
    }
    return null;
  }

  /// Encerra todos os listeners ativos para evitar vazamento de memória
  static void cancelarTodosListeners() {
    for (final sub in _activeSubscriptions.values) {
      sub.cancel();
    }
    _activeSubscriptions.clear();
  }
}
