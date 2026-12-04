import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'firebase_service.dart';
import 'passenger_notification_service.dart';

enum OmniWebRtcCallPhase {
  idle,
  preparing,
  ringing,
  connecting,
  connected,
  ended,
  error,
}

/// Serviço de Chamada de Voz em Tempo Real (WebRTC Audio + Sinalização Firebase RTDB)
/// Alinhado 100% ao protocolo `/chamadas_voz/{call_id}`, `/trips/{trip_id}/voice_call`,
/// `/passageiro_dispositivos/{passenger_id}/incoming_call` e `/motorista_dispositivos/{driver_id}/incoming_call`.
class OmniWebRtcCallService extends ChangeNotifier {
  static const Map<String, dynamic> _iceConfig = {
    'iceServers': [
      {
        'urls': [
          'stun:stun.l.google.com:19302',
          'stun:stun1.l.google.com:19302',
          'stun:stun2.l.google.com:19302',
          'stun:stun3.l.google.com:19302',
          'stun:stun4.l.google.com:19302',
        ],
      },
      {'urls': 'stun:stun.services.mozilla.com:3478'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  StreamSubscription<Map<String, dynamic>?>? _callSub;
  StreamSubscription<Map<String, dynamic>>? _candidateSub;
  Timer? _durationTimer;
  Timer? _ringTimeoutTimer;

  OmniWebRtcCallPhase _phase = OmniWebRtcCallPhase.idle;
  String? _errorMessage;
  String? _tripId;
  String? _callId;
  String? _driverId;
  String? _passengerId;
  String? _contactBridgeKey;
  bool _isCaller = true;
  bool _muted = false;
  bool _driverMuted = false;
  bool _speakerOn = true;
  bool _remoteDescriptionSet = false;
  bool _settingRemoteOffer = false;
  int _elapsedSeconds = 0;
  bool _disposed = false;

  OmniWebRtcCallService({bool isIncomingInitial = false})
      : _isCaller = !isIncomingInitial,
        _phase = isIncomingInitial
            ? OmniWebRtcCallPhase.connecting
            : OmniWebRtcCallPhase.idle;

  final Set<String> _appliedCandidateKeys = <String>{};
  final List<RTCIceCandidate> _pendingRemoteCandidates = <RTCIceCandidate>[];

  OmniWebRtcCallPhase get phase => _phase;
  String? get errorMessage => _errorMessage;
  String? get callId => _callId;
  bool get isIncoming => !_isCaller;
  bool get muted => _muted;
  bool get driverMuted => _driverMuted;
  bool get speakerOn => _speakerOn;
  int get elapsedSeconds => _elapsedSeconds;

  String get formattedDuration {
    final min = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final sec = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$min:$sec';
  }

  String get statusLabel {
    if (!_isCaller) {
      switch (_phase) {
        case OmniWebRtcCallPhase.idle:
        case OmniWebRtcCallPhase.preparing:
          return 'Atendendo ligação do motorista...';
        case OmniWebRtcCallPhase.ringing:
        case OmniWebRtcCallPhase.connecting:
          return 'Conectando áudio da conversa...';
        case OmniWebRtcCallPhase.connected:
          return 'Em conversa com o motorista · $formattedDuration';
        case OmniWebRtcCallPhase.ended:
          return 'Conversa encerrada';
        case OmniWebRtcCallPhase.error:
          return _errorMessage ?? 'Não foi possível conectar a conversa';
      }
    }
    switch (_phase) {
      case OmniWebRtcCallPhase.idle:
        return 'Pronto para chamar';
      case OmniWebRtcCallPhase.preparing:
        return 'Preparando áudio seguro...';
      case OmniWebRtcCallPhase.ringing:
        return 'Chamando motorista no app...';
      case OmniWebRtcCallPhase.connecting:
        return 'Conectando áudio em tempo real...';
      case OmniWebRtcCallPhase.connected:
        return 'Conectado · $formattedDuration';
      case OmniWebRtcCallPhase.ended:
        return 'Chamada encerrada';
      case OmniWebRtcCallPhase.error:
        return _errorMessage ?? 'Não foi possível conectar a chamada';
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Inicia chamada WebRTC do Passageiro para o Motorista via RTDB + FCM Push
  Future<void> iniciarChamadaParaMotorista({
    required String tripId,
    required String passengerId,
    required String passengerName,
    required String driverId,
    required String driverName,
  }) async {
    if (_phase == OmniWebRtcCallPhase.preparing ||
        _phase == OmniWebRtcCallPhase.ringing ||
        _phase == OmniWebRtcCallPhase.connected) {
      return;
    }

    final cleanTripId = tripId.trim().isNotEmpty ? tripId.trim() : 'chat_direto';
    final cleanPassengerId = passengerId.trim();
    final cleanDriverId = driverId.trim();
    final cleanPassengerName =
        passengerName.trim().isNotEmpty ? passengerName.trim() : 'Passageiro OMNI';
    final cleanDriverName =
        driverName.trim().isNotEmpty ? driverName.trim() : 'Motorista OMNI';
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final bridgeKey = OmniFirebaseService.construirChaveContatoVoz(
      tripId: cleanTripId,
      passengerId: cleanPassengerId,
    );

    _tripId = cleanTripId;
    _passengerId = cleanPassengerId;
    _driverId = cleanDriverId;
    _contactBridgeKey = bridgeKey;
    _isCaller = true;
    _callId = 'call_${cleanTripId}_$nowMs';
    _errorMessage = null;
    _elapsedSeconds = 0;
    _remoteDescriptionSet = false;
    _settingRemoteOffer = false;
    _appliedCandidateKeys.clear();
    _pendingRemoteCandidates.clear();
    _phase = OmniWebRtcCallPhase.preparing;
    _safeNotify();

    try {
      await _inicializarPeerEMidia();

      final offer = await _peerConnection!.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': false,
      });
      await _peerConnection!.setLocalDescription(offer);

      final callPayload = <String, dynamic>{
        'call_id': _callId,
        'trip_id': cleanTripId,
        'driver_id': cleanDriverId,
        'driver_name': cleanDriverName,
        'passenger_id': cleanPassengerId,
        'passenger_name': cleanPassengerName,
        'contact_bridge_key': bridgeKey,
        'caller_role': 'passenger',
        'caller_id': cleanPassengerId,
        'caller_name': cleanPassengerName,
        'callee_role': 'driver',
        'callee_id': cleanDriverId,
        'callee_name': cleanDriverName,
        'status': 'ringing',
        'state': 'ringing',
        'audio_mode': 'webrtc_speakerphone',
        'media': 'audio',
        'offer': {
          'type': offer.type ?? 'offer',
          'sdp': offer.sdp ?? '',
        },
        'created_at': nowMs,
        'updated_at': nowMs,
      };

      await OmniFirebaseService.criarOuAtualizarChamadaWebRtc(
        tripId: cleanTripId,
        callId: _callId!,
        payload: callPayload,
        passengerId: cleanPassengerId,
        driverId: cleanDriverId,
        contactBridgeKey: bridgeKey,
      );

      // Dispara FCM Push imediato ao motorista para acordar/notificar mesmo com app fechado
      unawaited(
        OmniPassengerNotificationService.notificarMotoristaPush(
          eventType: 'WEBRTC_CALL',
          driverId: cleanDriverId,
          tripId: cleanTripId,
          passengerId: cleanPassengerId,
          title: 'Chamada de voz OMNI recebida',
          body: '$cleanPassengerName está chamando você no app.',
          extraData: {
            'call_id': _callId ?? '',
            'trip_id': cleanTripId,
            'caller_role': 'passenger',
            'caller_name': cleanPassengerName,
            'callee_role': 'driver',
            'passenger_id': cleanPassengerId,
            'passenger_name': cleanPassengerName,
            'driver_id': cleanDriverId,
            'contact_bridge_key': bridgeKey,
            'status': 'ringing',
            'state': 'ringing',
            'media': 'audio',
          },
        ),
      );

      _phase = OmniWebRtcCallPhase.ringing;
      _safeNotify();

      _iniciarEscutaSinalizacao(cleanTripId, _callId!);
      _iniciarEscutaCandidatosRemotos(cleanTripId, _callId!, expectCaller: false);

      // Timeout amigável se o motorista não atender em 45s
      _ringTimeoutTimer?.cancel();
      _ringTimeoutTimer = Timer(const Duration(seconds: 45), () {
        if (!_disposed && _phase == OmniWebRtcCallPhase.ringing) {
          _errorMessage = 'Sem resposta no app. Você pode usar o discador telefônico abaixo.';
          unawaited(encerrarChamada(status: 'missed', notifyError: true));
        }
      });
    } catch (e) {
      _errorMessage = 'Permita acesso ao microfone para ligar pelo app ($e).';
      _phase = OmniWebRtcCallPhase.error;
      _safeNotify();
      await _limparMidiaEConexao();
    }
  }

  /// Atende uma chamada WebRTC recebida do motorista (lê imediatamente `/chamadas_voz/{call_id}` e escuta atualizações)
  Future<void> atenderChamadaDoMotorista({
    required String tripId,
    required String callId,
    String passengerId = '',
    String driverId = '',
  }) async {
    final cleanTripId = tripId.trim().isNotEmpty ? tripId.trim() : 'chat_direto';
    _tripId = cleanTripId;
    _callId = callId.trim();
    if (passengerId.trim().isNotEmpty) _passengerId = passengerId.trim();
    if (driverId.trim().isNotEmpty) _driverId = driverId.trim();
    _isCaller = false;
    _errorMessage = null;
    _elapsedSeconds = 0;
    _remoteDescriptionSet = false;
    _settingRemoteOffer = false;
    _appliedCandidateKeys.clear();
    _pendingRemoteCandidates.clear();
    _phase = OmniWebRtcCallPhase.connecting;
    _safeNotify();

    try {
      await _inicializarPeerEMidia();
      final initialRoom = await OmniFirebaseService.obterSalaChamadaWebRtc(
        _callId!,
        tripId: cleanTripId,
      );
      if (initialRoom != null && !_disposed) {
        await _processarDadosSinalizacao(cleanTripId, _callId!, initialRoom);
      }
      if (!_disposed && _phase != OmniWebRtcCallPhase.ended) {
        _iniciarEscutaSinalizacao(cleanTripId, _callId!);
        _iniciarEscutaCandidatosRemotos(cleanTripId, _callId!, expectCaller: true);
      }
    } catch (e) {
      _errorMessage = 'Falha ao atender chamada WebRTC: $e';
      _phase = OmniWebRtcCallPhase.error;
      _safeNotify();
      await _limparMidiaEConexao();
    }
  }

  void _applySpeakerphoneSafely() {
    if (kIsWeb) return;
    unawaited(Helper.setSpeakerphoneOn(_speakerOn).catchError((_) {}));
    Future.delayed(const Duration(milliseconds: 350), () {
      if (!_disposed && _phase != OmniWebRtcCallPhase.ended) {
        unawaited(Helper.setSpeakerphoneOn(_speakerOn).catchError((_) {}));
      }
    });
  }

  Future<void> _inicializarPeerEMidia() async {
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': false,
    });

    _peerConnection = await createPeerConnection(_iceConfig, {
      'mandatory': {
        'OfferToReceiveAudio': true,
        'OfferToReceiveVideo': false,
      },
      'optional': [
        {'DtlsSrtpKeyAgreement': true},
      ],
    });

    for (final track in _localStream!.getAudioTracks()) {
      track.enabled = !_muted;
      await _peerConnection!.addTrack(track, _localStream!);
    }

    _applySpeakerphoneSafely();

    _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
      final tid = _tripId;
      final cid = _callId;
      if (tid == null || cid == null || (candidate.candidate ?? '').trim().isEmpty) return;
      unawaited(
        OmniFirebaseService.adicionarIceCandidateWebRtc(
          tripId: tid,
          callId: cid,
          isCaller: _isCaller,
          candidate: {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        ),
      );
    };

    _peerConnection!.onTrack = (RTCTrackEvent event) {
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
      }
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
      }
      for (final track in event.streams.expand((s) => s.getAudioTracks())) {
        track.enabled = true;
      }
      _applySpeakerphoneSafely();
      _marcarConectado();
    };

    _peerConnection!.onIceConnectionState = (RTCIceConnectionState state) {
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _marcarConectado();
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        if (!_disposed && _phase != OmniWebRtcCallPhase.ended) {
          _errorMessage = 'Conexão de áudio interrompida.';
          unawaited(encerrarChamada(status: 'ended', notifyError: true));
        }
      }
    };

    _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _marcarConectado();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        if (!_disposed && _phase == OmniWebRtcCallPhase.connected) {
          unawaited(encerrarChamada(status: 'ended'));
        }
      }
    };
  }

  void _marcarConectado() {
    if (_disposed || _phase == OmniWebRtcCallPhase.connected) return;
    _ringTimeoutTimer?.cancel();
    _phase = OmniWebRtcCallPhase.connected;
    _durationTimer?.cancel();
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed) return;
      _elapsedSeconds++;
      _safeNotify();
    });

    if (_tripId != null && _callId != null) {
      unawaited(
        OmniFirebaseService.criarOuAtualizarChamadaWebRtc(
          tripId: _tripId!,
          callId: _callId!,
          payload: {
            'status': 'connected',
            'state': 'connected',
            'connected_at': DateTime.now().millisecondsSinceEpoch,
          },
          passengerId: _passengerId,
          driverId: _driverId,
          contactBridgeKey: _contactBridgeKey,
        ),
      );
    }
    _applySpeakerphoneSafely();
    _safeNotify();
  }

  void _iniciarEscutaSinalizacao(String tripId, String callId) {
    _callSub?.cancel();
    _callSub = OmniFirebaseService.escutarChamadaWebRtc(tripId, callId).listen((data) async {
      if (_disposed || data == null || _peerConnection == null) return;
      await _processarDadosSinalizacao(tripId, callId, data);
    });
  }

  void _iniciarEscutaCandidatosRemotos(
    String tripId,
    String callId, {
    required bool expectCaller,
  }) {
    _candidateSub?.cancel();
    _candidateSub = OmniFirebaseService.escutarCandidatosIceRemotos(
      tripId,
      callId,
      expectCaller: expectCaller,
    ).listen((candMap) {
      if (_disposed || _peerConnection == null || candMap.isEmpty) return;
      final k = (candMap['_cand_key'] ?? candMap['candidate'] ?? '').toString();
      if (k.isEmpty) return;
      unawaited(_aplicarCandidatosRemotos({k: candMap}));
    });
  }

  Future<void> _processarDadosSinalizacao(
    String tripId,
    String callId,
    Map<String, dynamic> data,
  ) async {
    if (_disposed || _peerConnection == null) return;

    final pid = (data['passenger_id'] ?? '').toString().trim();
    if ((_passengerId == null || _passengerId!.isEmpty) && pid.isNotEmpty) {
      _passengerId = pid;
    }
    final did = (data['driver_id'] ?? '').toString().trim();
    if ((_driverId == null || _driverId!.isEmpty) && did.isNotEmpty) {
      _driverId = did;
    }

    final remoteDriverMuted = data['driver_muted'] == true;
    if (remoteDriverMuted != _driverMuted) {
      _driverMuted = remoteDriverMuted;
      _safeNotify();
    }

    final remoteStatus = (data['status'] ?? data['state'] ?? '').toString().trim().toLowerCase();
    if (remoteStatus == 'rejected' || remoteStatus == 'declined') {
      final rejMsg = (data['rejection_message'] ?? '').toString().trim();
      _errorMessage = rejMsg.isNotEmpty ? rejMsg : 'Chamada recusada pelo motorista.';
      await encerrarChamada(status: 'rejected', notifyError: true, updateRemote: false);
      return;
    }
    if (remoteStatus == 'ended' ||
        remoteStatus == 'missed' ||
        remoteStatus == 'cancelled') {
      await encerrarChamada(status: remoteStatus, updateRemote: false);
      return;
    }

    if (_isCaller) {
      // Passageiro é o caller: aguarda `answer` + `callee_candidates`
      final answer = data['answer'];
      if (!_remoteDescriptionSet && !_settingRemoteOffer && answer != null) {
        final String sdp = answer is Map
            ? (answer['sdp'] ?? '').toString()
            : (answer is String ? answer : '');
        final String type = answer is Map
            ? (answer['type'] ?? 'answer').toString()
            : 'answer';
        if (sdp.isNotEmpty) {
          _settingRemoteOffer = true;
          try {
            await _peerConnection!.setRemoteDescription(RTCSessionDescription(sdp, type));
            _remoteDescriptionSet = true;
            _ringTimeoutTimer?.cancel();
            if (_phase == OmniWebRtcCallPhase.ringing) {
              _phase = OmniWebRtcCallPhase.connecting;
              _safeNotify();
            }
            await _drenarCandidatosPendentes();
            _marcarConectado();
          } finally {
            _settingRemoteOffer = false;
          }
        }
      }
      await _aplicarCandidatosRemotos(data['callee_candidates'] ?? data['receiver_candidates']);
    } else {
      // Passageiro está atendendo: aplica `offer`, grava `answer` + `status: connected`, lê `caller_candidates`
      final offer = data['offer'] ?? data['sdp_offer'];
      if (!_remoteDescriptionSet && !_settingRemoteOffer && offer != null) {
        final String sdp = offer is Map
            ? (offer['sdp'] ?? '').toString()
            : (offer is String ? offer : '');
        final String type = offer is Map
            ? (offer['type'] ?? 'offer').toString()
            : 'offer';
        if (sdp.isNotEmpty) {
          _settingRemoteOffer = true;
          try {
            await _peerConnection!.setRemoteDescription(RTCSessionDescription(sdp, type));
            _remoteDescriptionSet = true;
            final answer = await _peerConnection!.createAnswer({
              'offerToReceiveAudio': true,
              'offerToReceiveVideo': false,
            });
            await _peerConnection!.setLocalDescription(answer);
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            await OmniFirebaseService.criarOuAtualizarChamadaWebRtc(
              tripId: tripId,
              callId: callId,
              payload: {
                'status': 'connected',
                'state': 'connected',
                'answered_by': 'passenger',
                'connected_at': nowMs,
                'answer': {
                  'type': answer.type ?? 'answer',
                  'sdp': answer.sdp ?? '',
                },
              },
              passengerId: _passengerId,
              driverId: _driverId,
              contactBridgeKey: _contactBridgeKey,
            );
            await _drenarCandidatosPendentes();
            _marcarConectado();
          } finally {
            _settingRemoteOffer = false;
          }
        }
      }
      await _aplicarCandidatosRemotos(
        data['caller_candidates'] ?? data['driver_candidates'] ?? data['ice_candidates'],
      );
    }
  }

  Future<void> _aplicarCandidatosRemotos(dynamic rawMap) async {
    if (rawMap is! Map || _peerConnection == null) return;
    for (final entry in rawMap.entries) {
      final key = entry.key.toString();
      if (_appliedCandidateKeys.contains(key)) continue;
      final val = entry.value;
      if (val is! Map) continue;

      final candStr = (val['candidate'] ?? '').toString();
      if (candStr.isEmpty) continue;
      final sdpMid = val['sdpMid']?.toString();
      final sdpMLineIndex = (val['sdpMLineIndex'] as num?)?.toInt() ?? 0;

      _appliedCandidateKeys.add(key);
      final candidate = RTCIceCandidate(candStr, sdpMid, sdpMLineIndex);
      if (_remoteDescriptionSet) {
        try {
          await _peerConnection!.addCandidate(candidate);
        } catch (_) {}
      } else {
        _pendingRemoteCandidates.add(candidate);
      }
    }
  }

  Future<void> _drenarCandidatosPendentes() async {
    if (_peerConnection == null || _pendingRemoteCandidates.isEmpty) return;
    final copy = List<RTCIceCandidate>.from(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final c in copy) {
      try {
        await _peerConnection!.addCandidate(c);
      } catch (_) {}
    }
  }

  Future<void> toggleMute() async {
    _muted = !_muted;
    final stream = _localStream;
    if (stream != null) {
      for (final track in stream.getAudioTracks()) {
        track.enabled = !_muted;
      }
    }
    if (_tripId != null && _callId != null) {
      unawaited(
        OmniFirebaseService.atualizarMudoChamadaWebRtc(
          _tripId!,
          _callId!,
          muted: _muted,
          isPassenger: true,
        ),
      );
    }
    _safeNotify();
  }

  Future<void> toggleSpeakerphone() async {
    _speakerOn = !_speakerOn;
    if (!kIsWeb) {
      try {
        await Helper.setSpeakerphoneOn(_speakerOn);
      } catch (_) {}
    }
    _safeNotify();
  }

  Future<void> encerrarChamada({
    String status = 'ended',
    bool notifyError = false,
    bool updateRemote = true,
  }) async {
    final normalizedStatus = status.trim().toLowerCase();
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    await _callSub?.cancel();
    _callSub = null;
    await _candidateSub?.cancel();
    _candidateSub = null;

    final tid = _tripId;
    final cid = _callId;
    if (updateRemote && tid != null && cid != null) {
      final bool isRejected = normalizedStatus == 'rejected' || normalizedStatus == 'declined';
      unawaited(
        OmniFirebaseService.encerrarChamadaWebRtc(
          tid,
          cid,
          status: normalizedStatus,
          passengerId: _passengerId,
          driverId: _driverId,
          rejectedBy: isRejected ? 'passenger' : null,
          rejectionReason: isRejected ? 'passenger_rejected' : null,
          rejectionMessage: isRejected ? 'O passageiro recusou a chamada telefônica' : null,
          endedBy: 'passenger',
          contactBridgeKey: _contactBridgeKey,
        ),
      );
      if (_driverId != null && _driverId!.isNotEmpty && (_phase == OmniWebRtcCallPhase.ringing || isRejected)) {
        unawaited(
          OmniPassengerNotificationService.notificarMotoristaPush(
            eventType: isRejected ? 'WEBRTC_CALL_REJECTED' : 'WEBRTC_CALL_ENDED',
            driverId: _driverId!,
            tripId: tid,
            passengerId: _passengerId ?? '',
            title: isRejected ? 'Chamada recusada pelo passageiro' : 'Chamada encerrada',
            body: isRejected
                ? 'O passageiro recusou a chamada telefônica'
                : 'O passageiro encerrou a tentativa de chamada no app.',
            extraData: {
              'call_id': cid,
              'status': normalizedStatus,
              'state': normalizedStatus,
              if (isRejected) 'rejected_by': 'passenger',
              if (isRejected) 'rejection_reason': 'passenger_rejected',
              if (isRejected) 'rejection_message': 'O passageiro recusou a chamada telefônica',
            },
          ),
        );
      }
    }

    await _limparMidiaEConexao();
    _phase = notifyError ? OmniWebRtcCallPhase.error : OmniWebRtcCallPhase.ended;
    _safeNotify();
  }

  Future<void> _limparMidiaEConexao() async {
    try {
      final tracks = _localStream?.getTracks() ?? const <MediaStreamTrack>[];
      for (final t in tracks) {
        await t.stop();
      }
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;

    try {
      await _remoteStream?.dispose();
    } catch (_) {}
    _remoteStream = null;

    try {
      await _peerConnection?.close();
      await _peerConnection?.dispose();
    } catch (_) {}
    _peerConnection = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _ringTimeoutTimer?.cancel();
    _durationTimer?.cancel();
    _callSub?.cancel();
    _candidateSub?.cancel();
    unawaited(_limparMidiaEConexao());
    super.dispose();
  }
}
