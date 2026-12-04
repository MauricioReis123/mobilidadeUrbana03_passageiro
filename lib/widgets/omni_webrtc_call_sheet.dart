import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../constants/omni_constants.dart';
import '../tools/firebase_service.dart';
import '../tools/passenger_notification_service.dart';
import '../tools/webrtc_call_service.dart';

const MethodChannel _omniCallAudioChannel = MethodChannel('com.omni.passageiro/heads_up');

String? _activeIncomingCallDialogId;
VoidCallback? _dismissActiveIncomingCallDialog;
final Map<String, DateTime> _recentlyHandledCallIds = <String, DateTime>{};

/// Marca localmente que uma chamada já foi atendida ou recusada para evitar reabertura imediata do modal
void registrarChamadaAtendidaOuRecusadaLocalmente(String? callId) {
  if (callId != null && callId.trim().isNotEmpty) {
    _recentlyHandledCallIds[callId.trim()] = DateTime.now();
  }
}

/// Interrompe o toque nativo de chamada recebida no Android e marca a chamada como tratada
Future<void> pararToqueChamadaRecebida([String? callId]) async {
  registrarChamadaAtendidaOuRecusadaLocalmente(callId);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await _omniCallAudioChannel.invokeMethod('stopIncomingCallRing');
      await Future.delayed(const Duration(milliseconds: 120));
    } catch (_) {}
  }
}

/// Fecha o modal de chamada recebida caso o motorista encerre/cancele antes do atendimento
void dismissOmniIncomingDriverCallModalIfMatches(String? callId) {
  if (callId != null && callId.isNotEmpty) {
    _recentlyHandledCallIds.remove(callId);
  }
  if (_dismissActiveIncomingCallDialog == null) return;
  if (callId == null || callId.isEmpty || callId == _activeIncomingCallDialogId) {
    _dismissActiveIncomingCallDialog?.call();
  }
}

/// Exibe modal em tempo real quando o motorista inicia chamada de voz WebRTC pelo Firebase RTDB
Future<void> showOmniIncomingDriverCallModal({
  required BuildContext context,
  required String tripId,
  required String callId,
  required String passengerId,
  required String passengerName,
  required String driverId,
  required String driverName,
  required String driverInitials,
  required String vehicleInfo,
  required VoidCallback onFallbackPhoneDialer,
  VoidCallback? onAnsweredOrDeclined,
}) async {
  if (callId.isEmpty) return;
  if (_activeIncomingCallDialogId == callId) {
    return;
  }
  final lastHandledAt = _recentlyHandledCallIds[callId];
  if (lastHandledAt != null &&
      DateTime.now().difference(lastHandledAt) < const Duration(seconds: 6)) {
    return;
  }

  _activeIncomingCallDialogId = callId;

  try {
    await HapticFeedback.heavyImpact();
  } catch (_) {}

  if (!context.mounted) {
    if (_activeIncomingCallDialogId == callId) {
      _activeIncomingCallDialogId = null;
    }
    return;
  }

  final action = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.86),
    builder: (dialogCtx) {
      _dismissActiveIncomingCallDialog = () {
        if (dialogCtx.mounted && Navigator.of(dialogCtx).canPop()) {
          Navigator.of(dialogCtx).pop('dismissed_remote');
        }
      };
      return _OmniIncomingDriverCallDialog(
        driverName: driverName,
        driverInitials: driverInitials,
        vehicleInfo: vehicleInfo,
      );
    },
  );

  _dismissActiveIncomingCallDialog = null;
  if (_activeIncomingCallDialogId == callId) {
    _activeIncomingCallDialogId = null;
  }
  if (action == 'answer' || action == 'reject') {
    _recentlyHandledCallIds[callId] = DateTime.now();
  }

  if (action == 'answer') {
    await pararToqueChamadaRecebida(callId);
    onAnsweredOrDeclined?.call();
    if (!context.mounted) return;
    await showOmniDriverConversationSheet(
      context: context,
      tripId: tripId,
      callId: callId,
      passengerId: passengerId,
      passengerName: passengerName,
      driverId: driverId,
      driverName: driverName,
      driverInitials: driverInitials,
      vehicleInfo: vehicleInfo,
      onFallbackPhoneDialer: onFallbackPhoneDialer,
    );
  } else if (action == 'reject') {
    await pararToqueChamadaRecebida(callId);
    onAnsweredOrDeclined?.call();
    await OmniFirebaseService.encerrarChamadaWebRtc(
      tripId,
      callId,
      status: 'rejected',
      passengerId: passengerId,
      driverId: driverId,
      rejectedBy: 'passenger',
      rejectionReason: 'passenger_rejected',
      rejectionMessage: 'O passageiro recusou a chamada telefônica',
      endedBy: 'passenger',
    );
    if (driverId.trim().isNotEmpty) {
      unawaited(
        OmniPassengerNotificationService.notificarMotoristaPush(
          eventType: 'WEBRTC_CALL_REJECTED',
          driverId: driverId,
          tripId: tripId,
          passengerId: passengerId,
          title: 'Chamada recusada pelo passageiro',
          body: 'O passageiro recusou a chamada telefônica',
          extraData: {
            'call_id': callId,
            'trip_id': tripId,
            'passenger_id': passengerId,
            'driver_id': driverId,
            'status': 'rejected',
            'state': 'rejected',
            'rejected_by': 'passenger',
            'rejection_reason': 'passenger_rejected',
            'rejection_message': 'O passageiro recusou a chamada telefônica',
          },
        ),
      );
    }
  }
}

class _OmniIncomingDriverCallDialog extends StatefulWidget {
  final String driverName;
  final String driverInitials;
  final String vehicleInfo;

  const _OmniIncomingDriverCallDialog({
    required this.driverName,
    required this.driverInitials,
    required this.vehicleInfo,
  });

  @override
  State<_OmniIncomingDriverCallDialog> createState() => _OmniIncomingDriverCallDialogState();
}

class _OmniIncomingDriverCallDialogState extends State<_OmniIncomingDriverCallDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ringPulse;
  Timer? _beepFeedbackTimer;

  @override
  void initState() {
    super.initState();
    _ringPulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
    _iniciarBeepsChamada();
  }

  void _iniciarBeepsChamada() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      unawaited(
        _omniCallAudioChannel.invokeMethod('startIncomingCallRing').catchError((_) {}),
      );
    } else {
      unawaited(SystemSound.play(SystemSoundType.alert).catchError((_) {}));
    }

    _beepFeedbackTimer?.cancel();
    _beepFeedbackTimer = Timer.periodic(const Duration(milliseconds: 1800), (_) {
      if (!mounted) return;
      unawaited(HapticFeedback.mediumImpact().catchError((_) {}));
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
        unawaited(SystemSound.play(SystemSoundType.alert).catchError((_) {}));
      }
    });
  }

  void _pararBeepsChamada() {
    _beepFeedbackTimer?.cancel();
    _beepFeedbackTimer = null;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      unawaited(
        _omniCallAudioChannel.invokeMethod('stopIncomingCallRing').catchError((_) {}),
      );
    }
  }

  @override
  void dispose() {
    _pararBeepsChamada();
    _ringPulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
        decoration: BoxDecoration(
          color: OmniConstants.darkCard,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.65), width: 1.4),
          boxShadow: [
            BoxShadow(
              color: OmniConstants.emeraldSuccess.withValues(alpha: 0.24),
              blurRadius: 32,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: OmniConstants.emeraldSuccess.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.45)),
              ),
              child: const Text(
                'CHAMADA RECEBIDA · WEBRTC OMNI',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.9,
                  color: Color(0xFF6EE7B7),
                ),
              ),
            ),
            const SizedBox(height: 18),
            AnimatedBuilder(
              animation: _ringPulse,
              builder: (_, child) {
                final scale = 1.0 + (_ringPulse.value * 0.10);
                return Transform.scale(scale: scale, child: child);
              },
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: OmniConstants.emeraldSuccess.withValues(alpha: 0.18),
                  border: Border.all(color: OmniConstants.emeraldSuccess, width: 2.2),
                  boxShadow: [
                    BoxShadow(
                      color: OmniConstants.emeraldSuccess.withValues(alpha: 0.4),
                      blurRadius: 24,
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  widget.driverInitials,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '${widget.driverName} está ligando',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
            if (widget.vehicleInfo.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                widget.vehicleInfo,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: OmniConstants.textMuted),
              ),
            ],
            const SizedBox(height: 10),
            const Text(
              'Ligação de voz gratuita pelo aplicativo em tempo real.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF6EE7B7), fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      _pararBeepsChamada();
                      Navigator.of(context).pop('reject');
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OmniConstants.rubyRedAlert,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    icon: const Icon(Icons.call_end_rounded, size: 19),
                    label: const Text(
                      'Cancelar Chamada',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      _pararBeepsChamada();
                      Navigator.of(context).pop('answer');
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OmniConstants.emeraldSuccess,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    icon: const Icon(Icons.call_rounded, size: 20),
                    label: const Text(
                      'Atender',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Abre diretamente o painel de CONVERSA AO VIVO após o passageiro atender a ligação do motorista
Future<void> showOmniDriverConversationSheet({
  required BuildContext context,
  required String tripId,
  required String callId,
  required String passengerId,
  required String passengerName,
  required String driverId,
  required String driverName,
  required String driverInitials,
  required String vehicleInfo,
  required VoidCallback onFallbackPhoneDialer,
}) async {
  registrarChamadaAtendidaOuRecusadaLocalmente(callId);
  await showModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _OmniWebRtcCallSheet(
      tripId: tripId,
      passengerId: passengerId,
      passengerName: passengerName,
      driverId: driverId,
      driverName: driverName,
      driverInitials: driverInitials,
      vehicleInfo: vehicleInfo,
      onFallbackPhoneDialer: onFallbackPhoneDialer,
      incomingCallId: callId,
    ),
  );
}

/// Abre o painel ao vivo da chamada de voz WebRTC + Firebase RTDB com o motorista
Future<void> showOmniWebRtcCallSheet({
  required BuildContext context,
  required String tripId,
  required String passengerId,
  required String passengerName,
  required String driverId,
  required String driverName,
  required String driverInitials,
  required String vehicleInfo,
  required VoidCallback onFallbackPhoneDialer,
  String? incomingCallId,
}) async {
  if (incomingCallId != null && incomingCallId.trim().isNotEmpty) {
    await showOmniDriverConversationSheet(
      context: context,
      tripId: tripId,
      callId: incomingCallId,
      passengerId: passengerId,
      passengerName: passengerName,
      driverId: driverId,
      driverName: driverName,
      driverInitials: driverInitials,
      vehicleInfo: vehicleInfo,
      onFallbackPhoneDialer: onFallbackPhoneDialer,
    );
    return;
  }

  await showModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _OmniWebRtcCallSheet(
      tripId: tripId,
      passengerId: passengerId,
      passengerName: passengerName,
      driverId: driverId,
      driverName: driverName,
      driverInitials: driverInitials,
      vehicleInfo: vehicleInfo,
      onFallbackPhoneDialer: onFallbackPhoneDialer,
    ),
  );
}

class _OmniWebRtcCallSheet extends StatefulWidget {
  final String tripId;
  final String passengerId;
  final String passengerName;
  final String driverId;
  final String driverName;
  final String driverInitials;
  final String vehicleInfo;
  final VoidCallback onFallbackPhoneDialer;
  final String? incomingCallId;

  const _OmniWebRtcCallSheet({
    required this.tripId,
    required this.passengerId,
    required this.passengerName,
    required this.driverId,
    required this.driverName,
    required this.driverInitials,
    required this.vehicleInfo,
    required this.onFallbackPhoneDialer,
    this.incomingCallId,
  });

  @override
  State<_OmniWebRtcCallSheet> createState() => _OmniWebRtcCallSheetState();
}

class _OmniWebRtcCallSheetState extends State<_OmniWebRtcCallSheet>
    with SingleTickerProviderStateMixin {
  late final OmniWebRtcCallService _callService;
  late final AnimationController _pulseCtrl;

  bool get _isConversationMode =>
      widget.incomingCallId != null && widget.incomingCallId!.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..repeat(reverse: true);

    _callService = OmniWebRtcCallService(isIncomingInitial: _isConversationMode)
      ..addListener(_onCallChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_isConversationMode) {
        _callService.atenderChamadaDoMotorista(
          tripId: widget.tripId,
          callId: widget.incomingCallId!,
          passengerId: widget.passengerId,
          driverId: widget.driverId,
        );
      } else {
        _callService.iniciarChamadaParaMotorista(
          tripId: widget.tripId,
          passengerId: widget.passengerId,
          passengerName: widget.passengerName,
          driverId: widget.driverId,
          driverName: widget.driverName,
        );
      }
    });
  }

  void _onCallChanged() {
    if (!mounted) return;
    setState(() {});
    if (_callService.phase == OmniWebRtcCallPhase.ended) {
      Future.delayed(const Duration(milliseconds: 500), () {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  @override
  void dispose() {
    _callService.removeListener(_onCallChanged);
    _callService.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = _callService.phase == OmniWebRtcCallPhase.connected;
    final isError = _callService.phase == OmniWebRtcCallPhase.error;
    final isConversation = _isConversationMode;
    final Color accentColor = isError
        ? OmniConstants.rubyRedAlert
        : ((isConnected || isConversation)
            ? OmniConstants.emeraldSuccess
            : OmniConstants.neonCyan);

    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 26),
        decoration: const BoxDecoration(
          color: OmniConstants.darkCard,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: accentColor.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isConversation
                        ? Icons.graphic_eq_rounded
                        : Icons.lock_rounded,
                    size: 12,
                    color: accentColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    isConversation
                        ? (isConnected
                            ? 'CONVERSA ATIVA COM O MOTORISTA · ÁUDIO AO VIVO'
                            : 'ATENDENDO LIGAÇÃO · CONECTANDO CONVERSA')
                        : 'CHAMADA DE VOZ NO APP · WEBRTC + FIREBASE',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.7,
                      color: accentColor,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            FadeTransition(
              opacity: isConnected
                  ? const AlwaysStoppedAnimation(1.0)
                  : Tween<double>(begin: 0.55, end: 1.0).animate(_pulseCtrl),
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(color: accentColor, width: 2),
                ),
                child: Center(
                  child: Text(
                    widget.driverInitials,
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: (isConnected || isConversation) && !isError
                          ? const Color(0xFF34D399)
                          : accentColor,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.driverName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Colors.white),
            ),
            const SizedBox(height: 4),
            Text(
              widget.vehicleInfo,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: OmniConstants.textMuted),
            ),
            const SizedBox(height: 10),
            Text(
              _callService.statusLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: isError
                    ? const Color(0xFFFCA5A5)
                    : ((isConnected || isConversation)
                        ? const Color(0xFF34D399)
                        : OmniConstants.neonCyan),
              ),
            ),
            if (isConversation && !isError) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  _AudioParticipantPill(
                    icon: _callService.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    label: _callService.muted ? 'Você: Silenciado' : 'Você: Microfone ativo',
                    active: !_callService.muted,
                  ),
                  _AudioParticipantPill(
                    icon: _callService.driverMuted
                        ? Icons.volume_off_rounded
                        : Icons.record_voice_over_rounded,
                    label: _callService.driverMuted
                        ? 'Motorista: Silenciado'
                        : (isConnected ? 'Motorista: Na conversa' : 'Motorista: Conectando'),
                    active: isConnected && !_callService.driverMuted,
                    warning: _callService.driverMuted,
                  ),
                ],
              ),
            ] else if (_callService.driverMuted) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: OmniConstants.amberWarning.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: OmniConstants.amberWarning.withValues(alpha: 0.45)),
                ),
                child: const Text(
                  'Microfone do motorista silenciado',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFFCD34D),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _CallControlButton(
                  icon: _callService.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  label: _callService.muted ? 'Mudo' : 'Microfone',
                  active: _callService.muted,
                  onTap: _callService.toggleMute,
                ),
                Column(
                  children: [
                    Material(
                      color: OmniConstants.rubyRedAlert,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () async {
                          await _callService.encerrarChamada(status: 'ENDED');
                          if (context.mounted && Navigator.of(context).canPop()) {
                            Navigator.of(context).pop();
                          }
                        },
                        child: const SizedBox(
                          width: 64,
                          height: 64,
                          child: Icon(Icons.call_end_rounded, color: Colors.white, size: 28),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isConversation ? 'Encerrar Conversa' : 'Encerrar',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ],
                ),
                _CallControlButton(
                  icon: _callService.speakerOn ? Icons.volume_up_rounded : Icons.hearing_rounded,
                  label: _callService.speakerOn ? 'Viva-voz' : 'Auricular',
                  active: _callService.speakerOn,
                  onTap: _callService.toggleSpeakerphone,
                ),
              ],
            ),
            if (!isConversation || isError) ...[
              const SizedBox(height: 18),
              TextButton.icon(
                onPressed: () async {
                  await _callService.encerrarChamada(status: 'ENDED');
                  if (context.mounted && Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                  widget.onFallbackPhoneDialer();
                },
                icon: const Icon(Icons.phone_forwarded_rounded, size: 16, color: OmniConstants.textSecondary),
                label: Text(
                  isConversation
                      ? 'Áudio indisponível? Ligar via telefone tradicional'
                      : 'Preferir ligação telefônica normal (Discador Android)',
                  style: const TextStyle(fontSize: 12, color: OmniConstants.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _AudioParticipantPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool warning;

  const _AudioParticipantPill({
    required this.icon,
    required this.label,
    required this.active,
    this.warning = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = warning
        ? OmniConstants.amberWarning
        : (active ? OmniConstants.emeraldSuccess : OmniConstants.textMuted);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: warning
                  ? const Color(0xFFFCD34D)
                  : (active ? const Color(0xFF6EE7B7) : OmniConstants.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _CallControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _CallControlButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: active
              ? OmniConstants.neonCyan.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: 0.08),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: active ? OmniConstants.neonCyan : OmniConstants.darkBorder,
                ),
              ),
              child: Icon(
                icon,
                color: active ? OmniConstants.neonCyan : Colors.white,
                size: 22,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: OmniConstants.textSecondary),
        ),
      ],
    );
  }
}
