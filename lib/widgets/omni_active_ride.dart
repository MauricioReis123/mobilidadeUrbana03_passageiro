import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../constants/omni_constants.dart';
import '../models/categoria_model.dart';
import '../models/corrida_model.dart';
import '../state/omni_app_state.dart';
import '../theme/omni_theme.dart';
import '../tools/firebase_service.dart';
import '../tools/passenger_notification_service.dart';
import 'omni_webrtc_call_sheet.dart';
import 'ride_flow/omni_cancel_ride_sheet.dart';
import 'ride_flow/omni_edit_route_in_ride_sheet.dart';
import 'ride_flow/omni_ride_receipt_sheet.dart';
import 'ride_flow/omni_share_ride_sheet.dart';
import 'ride_flow/omni_support_tickets_sheet.dart';

/// Painel Completo de Pós-Pedido e Corrida em Andamento — 100% Real e Interativo
/// Integra url_launcher (190 / Ligar para motorista), chat persistido em OmniAppState,
/// cronômetro real de espera, alteração de destino com recálculo, gorjeta e suporte real.
class OmniActiveRide extends StatefulWidget {
  final OmniCorridaModel corrida;
  final VoidCallback onAvancarStatus;
  final VoidCallback onCancelar;
  final Future<void> Function(OmniCancelConfirmation confirmacao)? onCancelarComDetalhes;
  final ValueChanged<int> onFinalizarComAvaliacao;
  final Future<void> Function(int estrelas, double gorjeta, List<String> elogios)? onFinalizarCompleto;
  final Future<void> Function(int estrelas, double gorjeta, List<String> elogios, double taxaEspera)?
      onFinalizarComDetalhes;
  final ValueChanged<String>? onAlterarDestino;

  const OmniActiveRide({
    super.key,
    required this.corrida,
    required this.onAvancarStatus,
    required this.onCancelar,
    this.onCancelarComDetalhes,
    required this.onFinalizarComAvaliacao,
    this.onFinalizarCompleto,
    this.onFinalizarComDetalhes,
    this.onAlterarDestino,
  });

  @override
  State<OmniActiveRide> createState() => _OmniActiveRideState();
}

class _OmniActiveRideState extends State<OmniActiveRide> with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  int _avaliacaoEstrelas = 5;
  final Set<String> _elogiosSelecionados = {'Direção segura', 'Carro impecável'};
  double _gorjetaSelecionada = 0.0;
  bool _gravacaoAudioAtiva = false;
  bool _enviouEstouChegando = false;
  bool _enviandoAvaliacao = false;

  static const int _limiteBuscaSegundos = 45;
  static const double _tarifaEsperaPorMinuto = 0.45;

  int _segundosEspera = 120;
  int _segundosEsperaExcedente = 0;
  int _segundosRadar = 0;
  bool _reprocessandoBusca = false;
  Timer? _waitTimer;
  Timer? _radarTimer;
  StreamSubscription<Map<String, dynamic>?>? _incomingCallSub;
  String _incomingCallListeningKey = '';
  Map<String, dynamic>? _chamadaMotoristaRecebida;

  static const List<String> _opcoesElogio = [
    'Direção segura',
    'Carro impecável',
    'Ótima conversa',
    'Rota rápida',
    'Música boa',
  ];

  static const List<double> _opcoesGorjeta = [0.0, 2.0, 5.0, 10.0];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
    _syncTimers();
    _syncIncomingCallListener();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncIncomingCallListener();
  }

  @override
  void didUpdateWidget(covariant OmniActiveRide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.corrida.status != widget.corrida.status) {
      _syncTimers();
    }
    if (oldWidget.corrida.id != widget.corrida.id || oldWidget.corrida.status != widget.corrida.status) {
      _syncIncomingCallListener();
    }
  }

  void _syncIncomingCallListener() {
    final isTerminal = widget.corrida.status == OmniStatusCorrida.concluida ||
        widget.corrida.status == OmniStatusCorrida.canceladaPassageiro ||
        widget.corrida.status == OmniStatusCorrida.canceladaMotorista;
    if (isTerminal) {
      _incomingCallSub?.cancel();
      _incomingCallSub = null;
      _incomingCallListeningKey = '';
      if (_chamadaMotoristaRecebida != null && mounted) {
        setState(() => _chamadaMotoristaRecebida = null);
      }
      return;
    }

    final passengerId = context.read<OmniAppState>().passageiro.id.trim();
    final newKey = '${widget.corrida.id}|$passengerId';
    if (_incomingCallListeningKey == newKey && _incomingCallSub != null) return;

    _incomingCallSub?.cancel();
    _incomingCallSub = null;
    _incomingCallListeningKey = newKey;

    _incomingCallSub = OmniFirebaseService.escutarChamadaAtivaCorrida(
      widget.corrida.id,
      passengerId: passengerId,
    ).listen((data) {
      if (!mounted) return;
      if (data == null) {
        if (_chamadaMotoristaRecebida != null) {
          final prevCid = (_chamadaMotoristaRecebida?['call_id'] ?? '').toString();
          dismissOmniIncomingDriverCallModalIfMatches(prevCid);
          setState(() => _chamadaMotoristaRecebida = null);
        }
        return;
      }

      final ehMotorista = OmniFirebaseService.ehChamadaRecebidaDoMotorista(data);
      final tocando = OmniFirebaseService.ehStatusChamadaTocando(data);
      final callId = (data['call_id'] ?? '').toString();

      if (ehMotorista && tocando && callId.isNotEmpty) {
        setState(() => _chamadaMotoristaRecebida = data);
        _abrirModalChamadaMotoristaRecebida(data);
      } else {
        dismissOmniIncomingDriverCallModalIfMatches(callId);
        if (_chamadaMotoristaRecebida != null) {
          setState(() => _chamadaMotoristaRecebida = null);
        }
      }
    });
  }

  void _abrirModalChamadaMotoristaRecebida(Map<String, dynamic> data) {
    if (!mounted) return;
    final callId = (data['call_id'] ?? '').toString();
    if (callId.isEmpty) return;

    final appState = context.read<OmniAppState>();
    final motorista = widget.corrida.motorista;
    final callerNameRaw = (data['driver_name'] ?? data['caller_name'] ?? '').toString().trim();
    final driverName = (motorista != null && motorista.nome.trim().isNotEmpty)
        ? motorista.nome
        : (callerNameRaw.isNotEmpty ? callerNameRaw : 'Motorista OMNI');
    final driverId = (motorista != null && motorista.id.isNotEmpty)
        ? motorista.id
        : (data['driver_id'] ?? data['caller_id'] ?? widget.corrida.motoristaId ?? '').toString();
    final driverInitials = motorista != null
        ? motorista.iniciais
        : (driverName.trim().isNotEmpty ? driverName.trim().substring(0, 1).toUpperCase() : 'M');
    final vehicleInfo = motorista != null
        ? '${motorista.modeloVeiculo} · ${motorista.placaVeiculo}'
        : 'Corrida OMNI';

    unawaited(
      showOmniIncomingDriverCallModal(
        context: context,
        tripId: widget.corrida.id,
        callId: callId,
        passengerId: appState.passageiro.id,
        passengerName: appState.passageiro.nome,
        driverId: driverId,
        driverName: driverName,
        driverInitials: driverInitials,
        vehicleInfo: vehicleInfo,
        onFallbackPhoneDialer: () => _ligarTelefone(motorista?.telefone ?? '', driverName),
        onAnsweredOrDeclined: () {
          if (mounted) {
            setState(() => _chamadaMotoristaRecebida = null);
          }
        },
      ),
    );
  }

  void _syncTimers() {
    _waitTimer?.cancel();
    _radarTimer?.cancel();

    if (widget.corrida.status == OmniStatusCorrida.buscandoMotorista) {
      _segundosRadar = math.max(
        0,
        DateTime.now().difference(widget.corrida.criadoEm).inSeconds,
      );
      _radarTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() => _segundosRadar++);
      });
    } else if (widget.corrida.status == OmniStatusCorrida.aguardandoPassageiro) {
      final aguardandoDesde = widget.corrida.aguardandoDesde;
      final decorrido = aguardandoDesde != null
          ? math.max(0, DateTime.now().difference(aguardandoDesde).inSeconds)
          : 0;
      if (decorrido < 120) {
        _segundosEspera = 120 - decorrido;
        _segundosEsperaExcedente = 0;
      } else {
        _segundosEspera = 0;
        _segundosEsperaExcedente = decorrido - 120;
      }
      _waitTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        setState(() {
          if (_segundosEspera > 0) {
            _segundosEspera--;
          } else {
            _segundosEsperaExcedente++;
          }
        });
      });
    }
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    _radarTimer?.cancel();
    _incomingCallSub?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  String get _tempoEsperaFormatado {
    final min = (_segundosEspera ~/ 60).toString().padLeft(2, '0');
    final seg = (_segundosEspera % 60).toString().padLeft(2, '0');
    return '$min:$seg';
  }

  String get _tempoExcedenteFormatado {
    final min = (_segundosEsperaExcedente ~/ 60).toString().padLeft(2, '0');
    final seg = (_segundosEsperaExcedente % 60).toString().padLeft(2, '0');
    return '+$min:$seg';
  }

  double get _valorEsperaAdicional => (_segundosEsperaExcedente / 60.0) * _tarifaEsperaPorMinuto;

  Future<void> _reenviarRadar(OmniAppState appState) async {
    if (_reprocessandoBusca) return;
    setState(() => _reprocessandoBusca = true);
    try {
      await appState.reenviarBuscaMotoristas();
      if (!mounted) return;
      setState(() => _segundosRadar = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chamado reenviado para os motoristas próximos!')),
      );
    } finally {
      if (mounted) setState(() => _reprocessandoBusca = false);
    }
  }

  Future<void> _abrirTrocaCategoriaRadar(OmniAppState appState) async {
    final corrida = widget.corrida;
    final escolhida = await showModalBottomSheet<OmniCategoriaModel>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.72),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          decoration: const BoxDecoration(
            color: OmniConstants.darkCard,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Trocar categoria para encontrar mais rápido',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(height: 4),
              const Text(
                'O chamado atual será atualizado com a nova tarifa e reenviado no radar:',
                style: TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: OmniCategoriaModel.categoriasPadrao.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final cat = OmniCategoriaModel.categoriasPadrao[idx];
                    final isAtual = cat.id == corrida.categoria.id;
                    final novoValor = cat.calcularValorEstimado(
                      km: corrida.distanciaKm,
                      minutos: corrida.tempoMinutos,
                      paradasCount: corrida.paradas.length,
                      descontoPercentual: corrida.descontoPercentual,
                      descontoValorFixo: corrida.descontoValorFixo,
                    );
                    return Material(
                      color: isAtual ? OmniConstants.neonCyan.withValues(alpha: 0.12) : OmniConstants.darkSurface,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: isAtual ? null : () => Navigator.of(ctx).pop(cat),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isAtual ? OmniConstants.neonCyan : OmniConstants.darkBorderSubtle,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isAtual ? '${cat.nome} (Atual)' : cat.nome,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                    Text(
                                      cat.descricao,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'R\$ ${novoValor.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                  color: OmniConstants.neonCyan,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (escolhida != null && mounted) {
      await appState.trocarCategoriaEmBusca(escolhida);
      if (!mounted) return;
      setState(() => _segundosRadar = 0);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Categoria alterada para ${escolhida.nome}. Buscando motoristas!')),
      );
    }
  }

  Future<void> _confirmarCancelamento(OmniAppState appState) async {
    final confirmacao = await showOmniCancelRideSheet(
      context,
      corrida: widget.corrida,
    );
    if (confirmacao == null || !mounted) return;

    if (widget.onCancelarComDetalhes != null) {
      await widget.onCancelarComDetalhes!(confirmacao);
      return;
    }

    await appState.cancelarCorridaAtiva(
      motivo: confirmacao.motivo,
      observacao: confirmacao.observacao,
      taxaCancelamento: confirmacao.taxaPrevista,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          confirmacao.taxaPrevista > 0
              ? 'Corrida cancelada · Taxa: R\$ ${confirmacao.taxaPrevista.toStringAsFixed(2)}'
              : 'Corrida cancelada gratuitamente.',
        ),
      ),
    );
  }

  int get _etapaAtualIndex {
    switch (widget.corrida.status) {
      case OmniStatusCorrida.solicitada:
      case OmniStatusCorrida.buscandoMotorista:
        return 0;
      case OmniStatusCorrida.aceita:
      case OmniStatusCorrida.aCaminhoEmbarque:
        return 1;
      case OmniStatusCorrida.aguardandoPassageiro:
        return 2;
      case OmniStatusCorrida.emAndamento:
        return 3;
      case OmniStatusCorrida.concluida:
        return 4;
      default:
        return 0;
    }
  }

  String _getStatusLabel() {
    final corrida = widget.corrida;
    final eta = corrida.motorista?.distanciaMinutos ?? corrida.categoria.tempoEstimadoMinutos;
    if ((corrida.finalizandoCorridaAnterior ||
            corrida.estadoFilaMotorista == 'FINISHING_PREVIOUS_TRIP') &&
        corrida.status != OmniStatusCorrida.concluida) {
      return 'Motorista finalizando embarque anterior · Em seguida vai até você';
    }
    final customMsg = corrida.mensagemComportamentoMotorista?.trim() ?? '';
    if (customMsg.isNotEmpty &&
        (corrida.status == OmniStatusCorrida.aceita ||
            corrida.status == OmniStatusCorrida.aCaminhoEmbarque)) {
      return customMsg;
    }
    switch (corrida.status) {
      case OmniStatusCorrida.buscandoMotorista:
        return 'Buscando motorista parceiro próximo... (${_segundosRadar}s)';
      case OmniStatusCorrida.aceita:
        return 'Motorista aceitou! Preparando saída';
      case OmniStatusCorrida.aCaminhoEmbarque:
        return 'Motorista a $eta min do local de partida';
      case OmniStatusCorrida.aguardandoPassageiro:
        return 'Motorista chegou ao local de embarque!';
      case OmniStatusCorrida.emAndamento:
        return 'Em viagem · Chegada prevista em ${corrida.tempoMinutos} min';
      case OmniStatusCorrida.concluida:
        return 'Você chegou ao seu destino!';
      default:
        return 'Aguardando atualização...';
    }
  }

  String _getEtaBadge() {
    final eta = widget.corrida.motorista?.distanciaMinutos ?? widget.corrida.categoria.tempoEstimadoMinutos;
    switch (widget.corrida.status) {
      case OmniStatusCorrida.buscandoMotorista:
        return 'RADAR';
      case OmniStatusCorrida.aceita:
        return '$eta MIN';
      case OmniStatusCorrida.aCaminhoEmbarque:
        return '$eta MIN';
      case OmniStatusCorrida.aguardandoPassageiro:
        return 'NO LOCAL';
      case OmniStatusCorrida.emAndamento:
        return '${widget.corrida.tempoMinutos} MIN';
      case OmniStatusCorrida.concluida:
        return 'FINALIZADA';
      default:
        return 'OMNI';
    }
  }

  Future<void> _ligarTelefone(String numero, String rotulo) async {
    final limpo = numero.replaceAll(RegExp(r'[^0-9+]'), '');
    final uri = Uri(scheme: 'tel', path: limpo.isEmpty ? '190' : limpo);
    try {
      final abriu = await launchUrl(uri);
      if (!abriu && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Discador indisponível. Número de $rotulo: $numero')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Número de $rotulo: $numero')),
        );
      }
    }
  }

  Future<void> _abrirOpcoesLigacao(OmniAppState appState) async {
    final motorista = widget.corrida.motorista;
    if (motorista == null) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
          decoration: const BoxDecoration(
            color: OmniConstants.darkCard,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Falar com ${motorista.nome}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(height: 4),
              const Text(
                'Escolha entre chamada de voz gratuita dentro do app ou ligação telefônica comum:',
                style: TextStyle(fontSize: 12, color: OmniConstants.textMuted),
              ),
              const SizedBox(height: 14),
              Material(
                color: OmniConstants.neonCyan.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    showOmniWebRtcCallSheet(
                      context: context,
                      tripId: widget.corrida.id,
                      passengerId: appState.passageiro.id,
                      passengerName: appState.passageiro.nome,
                      driverId: motorista.id.isNotEmpty
                          ? motorista.id
                          : (widget.corrida.motoristaId ?? ''),
                      driverName: motorista.nome,
                      driverInitials: motorista.iniciais,
                      vehicleInfo: '${motorista.modeloVeiculo} · ${motorista.placaVeiculo}',
                      onFallbackPhoneDialer: () => _ligarTelefone(motorista.telefone, motorista.nome),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.55)),
                    ),
                    child: const Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: OmniConstants.neonCyan,
                          foregroundColor: Colors.black,
                          child: Icon(Icons.headset_mic_rounded, size: 20),
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Chamada de Voz no App (WebRTC)',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: OmniConstants.neonCyan,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Tempo real via Firebase · Sem expor seu número + alerta Push',
                                style: TextStyle(fontSize: 11, color: OmniConstants.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.arrow_forward_ios_rounded, size: 15, color: OmniConstants.neonCyan),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Material(
                color: OmniConstants.darkSurface,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _ligarTelefone(motorista.telefone, motorista.nome);
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: OmniConstants.darkBorder),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.phone_outlined, color: Colors.white, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Ligação Telefônica Normal (Android)',
                                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                motorista.telefone.isNotEmpty
                                    ? 'Abrir discador para ${motorista.telefone}'
                                    : 'Abrir discador telefônico do aparelho',
                                style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.open_in_new_rounded, size: 16, color: OmniConstants.textMuted),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _abrirCompartilhamentoReal() {
    showOmniShareRideSheet(
      context,
      corrida: widget.corrida,
    );
  }

  Future<void> _abrirAlterarRota(OmniAppState appState) async {
    final res = await showOmniEditRouteInRideSheet(
      context,
      corrida: widget.corrida,
      latRef: appState.posicaoAtual.lat,
      lngRef: appState.posicaoAtual.lng,
    );
    if (res == null || !mounted) return;

    await appState.atualizarRotaEmViagem(
      novoDestino: res.novoDestino,
      destinoCoordenada: res.destinoCoordenada,
      novasParadas: res.novasParadas,
      paradasCoordenadas: res.paradasCoordenadas,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.novasParadas.isEmpty
              ? 'Destino recalculado para: ${res.novoDestino}'
              : 'Rota atualizada com ${res.novasParadas.length} parada(s) · Destino: ${res.novoDestino}',
        ),
      ),
    );
  }

  void _abrirModalSeguranca() {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 380),
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: OmniConstants.darkCard,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: OmniConstants.rubyRedAlert.withValues(alpha: 0.45)),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: OmniConstants.rubyRedAlert.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.shield_rounded, color: OmniConstants.rubyRedAlert, size: 24),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Central SOS OMNI',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                            Text(
                              'Proteção e monitoramento 24h',
                              style: TextStyle(fontSize: 12, color: OmniConstants.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Sua localização GPS está conectada à corrida no Firebase RTDB. Você também pode compartilhar o trajeto ao vivo com seus contatos de confiança.',
                    style: TextStyle(fontSize: 12.5, height: 1.5, color: OmniConstants.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _abrirCompartilhamentoReal();
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OmniConstants.emeraldSuccess,
                      side: BorderSide(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.55)),
                      minimumSize: const Size(double.infinity, 44),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.share_location_rounded, size: 18),
                    label: const Text(
                      'COMPARTILHAR ROTA COM CONTATOS',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: OmniConstants.darkSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _gravacaoAudioAtiva
                            ? OmniConstants.neonCyan.withValues(alpha: 0.5)
                            : OmniConstants.darkBorder,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.security_rounded,
                          size: 18,
                          color: _gravacaoAudioAtiva ? OmniConstants.neonCyan : OmniConstants.textMuted,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Modo viagem monitorada',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                              ),
                              Text(
                                'Sinaliza proteção ativa na Central OMNI',
                                style: TextStyle(fontSize: 10.5, color: OmniConstants.textMuted),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: _gravacaoAudioAtiva,
                          onChanged: (v) {
                            setState(() => _gravacaoAudioAtiva = v);
                            setDialogState(() {});
                            context.read<OmniAppState>().atualizarMonitoramentoAudioSeguranca(v);
                          },
                          activeThumbColor: OmniConstants.neonCyan,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final appState = context.read<OmniAppState>();
                      Navigator.of(ctx).pop();
                      await appState.acionarSosCorrida();
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('Alerta SOS registrado em tempo real no RTDB e enviado à Central OMNI!'),
                        ),
                      );
                      await _ligarTelefone('190', 'Emergência Policial');
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OmniConstants.rubyRedAlert,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.warning_amber_rounded, size: 18),
                    label: const Text(
                      'CHAMAR POLÍCIA (190)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.05),
                      foregroundColor: OmniConstants.textSecondary,
                      minimumSize: const Size(double.infinity, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Fechar Alerta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _abrirChatRapido() {
    final TextEditingController msgController = TextEditingController();
    const List<String> respostasRapidas = [
      'Estou chegando!',
      'Estou aguardando na entrada',
      'Pode aguardar 1 minuto?',
    ];

    context.read<OmniAppState>().marcarChatMotoristaComoLido();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer<OmniAppState>(
        builder: (ctx, appState, _) {
          final mensagens = appState.mensagensChat;
          if (appState.mensagensNaoLidasMotorista > 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              appState.marcarChatMotoristaComoLido();
            });
          }
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return SafeArea(
            child: Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.78),
              padding: EdgeInsets.only(bottom: bottomInset),
              decoration: const BoxDecoration(
                color: OmniConstants.darkCard,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const Icon(Icons.chat_bubble_outline_rounded, color: OmniConstants.neonCyan, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Chat com ${widget.corrida.motorista?.nome ?? "Motorista"}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                              ),
                              const Text(
                                'Tempo real via Firebase RTDB',
                                style: TextStyle(fontSize: 10.5, color: OmniConstants.neonCyan),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20, color: OmniConstants.textMuted),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: OmniConstants.darkBorder),
                  Flexible(
                    child: mensagens.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                            child: Text(
                              'Nenhuma mensagem ainda. Envie uma mensagem em tempo real para o motorista.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 12.5, color: OmniConstants.textMuted),
                            ),
                          )
                        : ListView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(16),
                            itemCount: mensagens.length,
                            itemBuilder: (_, i) {
                              final msg = mensagens[i];
                              final isMe = msg.autor == 'passageiro';
                              final hora =
                                  '${msg.enviadaEm.hour.toString().padLeft(2, '0')}:${msg.enviadaEm.minute.toString().padLeft(2, '0')}';
                              return Align(
                                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  constraints: const BoxConstraints(maxWidth: 280),
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                  decoration: BoxDecoration(
                                    color: isMe ? OmniConstants.neonCyan : OmniConstants.darkSurface,
                                    borderRadius: BorderRadius.circular(14),
                                    border: isMe ? null : Border.all(color: OmniConstants.darkBorderSubtle),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        msg.texto,
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: isMe ? Colors.black : Colors.white,
                                          fontWeight: isMe ? FontWeight.w600 : FontWeight.w400,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        isMe ? '$hora · ${msg.lida ? "Lida" : "Enviada"}' : hora,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: isMe ? Colors.black54 : OmniConstants.textDim,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: respostasRapidas.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 6),
                      itemBuilder: (_, idx) => ActionChip(
                        label: Text(respostasRapidas[idx], style: const TextStyle(fontSize: 11)),
                        backgroundColor: OmniConstants.darkSurface,
                        side: const BorderSide(color: OmniConstants.darkBorder),
                        onPressed: () => appState.enviarMensagemChat(respostasRapidas[idx]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                    decoration: const BoxDecoration(
                      color: OmniConstants.darkSurface,
                      border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: msgController,
                            style: const TextStyle(fontSize: 13, color: Colors.white),
                            decoration: const InputDecoration(
                              hintText: 'Enviar mensagem...',
                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                            onSubmitted: (val) {
                              if (val.trim().isEmpty) return;
                              appState.enviarMensagemChat(val);
                              msgController.clear();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: OmniConstants.neonCyan,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: () {
                              final txt = msgController.text.trim();
                              if (txt.isEmpty) return;
                              appState.enviarMensagemChat(txt);
                              msgController.clear();
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: const Padding(
                              padding: EdgeInsets.all(10),
                              child: Icon(Icons.send_rounded, color: Colors.black, size: 18),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(msgController.dispose);
  }

  Future<void> _enviarAvaliacao() async {
    if (_enviandoAvaliacao) return;
    setState(() => _enviandoAvaliacao = true);
    if (widget.onFinalizarComDetalhes != null) {
      await widget.onFinalizarComDetalhes!(
        _avaliacaoEstrelas,
        _gorjetaSelecionada,
        _elogiosSelecionados.toList(),
        double.parse(_valorEsperaAdicional.toStringAsFixed(2)),
      );
    } else if (widget.onFinalizarCompleto != null) {
      await widget.onFinalizarCompleto!(
        _avaliacaoEstrelas,
        _gorjetaSelecionada,
        _elogiosSelecionados.toList(),
      );
    } else {
      widget.onFinalizarComAvaliacao(_avaliacaoEstrelas);
    }
    if (mounted) setState(() => _enviandoAvaliacao = false);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<OmniAppState>();
    final corrida = widget.corrida;
    final bool buscando = corrida.status == OmniStatusCorrida.buscandoMotorista;
    final bool aguardando = corrida.status == OmniStatusCorrida.aguardandoPassageiro;
    final bool concluida = corrida.status == OmniStatusCorrida.concluida;
    final double valorBase = corrida.valorFinal ?? corrida.valorEstimado;
    final double esperaAdicional = double.parse(_valorEsperaAdicional.toStringAsFixed(2));
    final double totalComGorjeta = valorBase + esperaAdicional + _gorjetaSelecionada;
    final int pontosPrevistos = math.max(
      10,
      (totalComGorjeta * (1 + appState.nivelFidelidadeAtual.cashbackPorCorrida * 10)).round(),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: OmniTheme.cardDecoration(
        backgroundColor: OmniConstants.darkCard,
        borderColor: OmniConstants.darkBorder,
        borderRadius: 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Barra de Status + Badge ETA + Stepper
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: OmniConstants.darkSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.3)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    FadeTransition(
                      opacity: Tween<double>(begin: 0.35, end: 1.0).animate(_pulseController),
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          color: OmniConstants.neonCyan,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(color: OmniConstants.neonCyan.withValues(alpha: 0.8), blurRadius: 8),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: OmniConstants.neonCyan.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _getEtaBadge(),
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    color: OmniConstants.neonCyan,
                                  ),
                                ),
                              ),
                              if (_gravacaoAudioAtiva) ...[
                                const SizedBox(width: 6),
                                const Icon(Icons.mic_rounded, size: 13, color: OmniConstants.rubyRedAlert),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _getStatusLabel(),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: OmniConstants.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!concluida) ...[
                      const SizedBox(width: 8),
                      Material(
                        color: OmniConstants.neonCyan.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: widget.onAvancarStatus,
                          borderRadius: BorderRadius.circular(12),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Sincronizar',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: OmniConstants.neonCyan,
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(Icons.sync_rounded, size: 13, color: OmniConstants.neonCyan),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: List.generate(4, (idx) {
                    final active = idx <= _etapaAtualIndex;
                    return Expanded(
                      child: Container(
                        height: 4,
                        margin: EdgeInsets.only(right: idx < 3 ? 5 : 0),
                        decoration: BoxDecoration(
                          color: active ? OmniConstants.neonCyan : Colors.white.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),

          if (_chamadaMotoristaRecebida != null && !concluida) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: OmniConstants.emeraldSuccess.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.55)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 18,
                    backgroundColor: OmniConstants.emeraldSuccess,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.phone_in_talk_rounded, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${corrida.motorista?.nome ?? 'Motorista'} está ligando no app',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                        const Text(
                          'Chamada de voz WebRTC em tempo real',
                          style: TextStyle(fontSize: 10.5, color: Color(0xFF6EE7B7)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancelar Chamada',
                      onPressed: () {
                        final callData = _chamadaMotoristaRecebida;
                        final cid = (callData?['call_id'] ?? '').toString();
                        final did = (callData?['driver_id'] ??
                                callData?['caller_id'] ??
                                corrida.motorista?.id ??
                                corrida.motoristaId ??
                                '')
                            .toString();
                        unawaited(pararToqueChamadaRecebida(cid));
                        dismissOmniIncomingDriverCallModalIfMatches(cid);
                        setState(() => _chamadaMotoristaRecebida = null);
                        if (cid.isNotEmpty) {
                          unawaited(
                            OmniFirebaseService.encerrarChamadaWebRtc(
                              corrida.id,
                              cid,
                              status: 'rejected',
                              passengerId: appState.passageiro.id,
                              driverId: did,
                              rejectedBy: 'passenger',
                              rejectionReason: 'passenger_rejected',
                              rejectionMessage: 'O passageiro recusou a chamada telefônica',
                              endedBy: 'passenger',
                            ),
                          );
                          if (did.isNotEmpty) {
                            unawaited(
                              OmniPassengerNotificationService.notificarMotoristaPush(
                                eventType: 'WEBRTC_CALL_REJECTED',
                                driverId: did,
                                tripId: corrida.id,
                                passengerId: appState.passageiro.id,
                                title: 'Chamada recusada pelo passageiro',
                                body: 'O passageiro recusou a chamada telefônica',
                                extraData: {
                                  'call_id': cid,
                                  'status': 'rejected',
                                  'rejected_by': 'passenger',
                                  'rejection_reason': 'passenger_rejected',
                                  'rejection_message': 'O passageiro recusou a chamada telefônica',
                                },
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.call_end_rounded, color: OmniConstants.rubyRedAlert, size: 20),
                    ),
                    ElevatedButton(
                      onPressed: () async {
                        final callData = _chamadaMotoristaRecebida;
                        final cid = (callData?['call_id'] ?? '').toString();
                        final motorista = corrida.motorista;
                        final callerNameRaw =
                            (callData?['driver_name'] ?? callData?['caller_name'] ?? '').toString().trim();
                        final driverName = (motorista != null && motorista.nome.trim().isNotEmpty)
                            ? motorista.nome
                            : (callerNameRaw.isNotEmpty ? callerNameRaw : 'Motorista OMNI');
                        final driverId = (motorista != null && motorista.id.isNotEmpty)
                            ? motorista.id
                            : (callData?['driver_id'] ?? callData?['caller_id'] ?? corrida.motoristaId ?? '')
                                .toString();
                        final driverInitials = motorista != null
                            ? motorista.iniciais
                            : (driverName.trim().isNotEmpty
                                ? driverName.trim().substring(0, 1).toUpperCase()
                                : 'M');
                        final vehicleInfo = motorista != null
                            ? '${motorista.modeloVeiculo} · ${motorista.placaVeiculo}'
                            : 'Corrida OMNI';

                        dismissOmniIncomingDriverCallModalIfMatches(cid);
                        setState(() => _chamadaMotoristaRecebida = null);
                        if (cid.isNotEmpty) {
                          await pararToqueChamadaRecebida(cid);
                          if (!mounted) return;
                          await showOmniDriverConversationSheet(
                            context: context,
                            tripId: corrida.id,
                            callId: cid,
                            passengerId: appState.passageiro.id,
                            passengerName: appState.passageiro.nome,
                            driverId: driverId,
                            driverName: driverName,
                            driverInitials: driverInitials,
                            vehicleInfo: vehicleInfo,
                            onFallbackPhoneDialer: () => _ligarTelefone(motorista?.telefone ?? '', driverName),
                          );
                        }
                      },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OmniConstants.emeraldSuccess,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: const Size(0, 34),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Atender', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ],

          if (!concluida &&
              (corrida.finalizandoCorridaAnterior ||
                  corrida.emCorridaEncadeada ||
                  corrida.estadoFilaMotorista == 'FINISHING_PREVIOUS_TRIP')) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: OmniConstants.amberWarning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: OmniConstants.amberWarning.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 17,
                    backgroundColor: OmniConstants.amberWarning,
                    foregroundColor: Colors.black,
                    child: Icon(Icons.alt_route_rounded, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Corrida encadeada · Desembarque anterior em curso',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: OmniConstants.amberWarning,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          (corrida.corridaAnteriorKmRestantes != null ||
                                  corrida.corridaAnteriorEtaMinutos != null)
                              ? 'Seu motorista está concluindo uma viagem próxima (${corrida.corridaAnteriorKmRestantes != null ? '${corrida.corridaAnteriorKmRestantes!.toStringAsFixed(1)} km · ' : ''}${corrida.corridaAnteriorEtaMinutos ?? 3} min) e segue direto para você.'
                              : 'Seu motorista está concluindo o desembarque do passageiro anterior antes de iniciar o trajeto até você.',
                          style: const TextStyle(fontSize: 11, color: OmniConstants.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (!concluida &&
              ((corrida.mensagemComportamentoMotorista != null &&
                      corrida.mensagemComportamentoMotorista!.trim().isNotEmpty) ||
                  (corrida.eventoComportamentoMotorista != null &&
                      corrida.eventoComportamentoMotorista!.trim().isNotEmpty) ||
                  corrida.velocidadeMotoristaKmh != null ||
                  corrida.motoristaOnlineAgora == false)) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: corrida.motoristaOnlineAgora == false
                    ? OmniConstants.rubyRedAlert.withValues(alpha: 0.10)
                    : OmniConstants.neonCyan.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: corrida.motoristaOnlineAgora == false
                      ? OmniConstants.rubyRedAlert.withValues(alpha: 0.4)
                      : OmniConstants.neonCyan.withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    corrida.motoristaOnlineAgora == false
                        ? Icons.wifi_off_rounded
                        : Icons.speed_rounded,
                    size: 16,
                    color: corrida.motoristaOnlineAgora == false
                        ? OmniConstants.rubyRedAlert
                        : OmniConstants.neonCyan,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      corrida.motoristaOnlineAgora == false
                          ? 'Sinal de GPS do motorista oscilando no momento — tentando reconectar...'
                          : (corrida.mensagemComportamentoMotorista?.trim().isNotEmpty == true
                              ? corrida.mensagemComportamentoMotorista!.trim()
                              : 'Monitoramento ao vivo: ${(corrida.eventoComportamentoMotorista ?? 'em rota').replaceAll('_', ' ')}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: OmniConstants.textSecondary),
                    ),
                  ),
                  if (corrida.velocidadeMotoristaKmh != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: OmniConstants.darkBorder),
                      ),
                      child: Text(
                        '${corrida.velocidadeMotoristaKmh!.round()} km/h',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: OmniConstants.neonCyan,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (buscando) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: OmniConstants.darkSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _segundosRadar >= _limiteBuscaSegundos
                      ? OmniConstants.amberWarning.withValues(alpha: 0.55)
                      : OmniConstants.neonCyan.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                children: [
                  LinearProgressIndicator(
                    minHeight: 4,
                    backgroundColor: const Color(0x1A00FFCC),
                    color: _segundosRadar >= _limiteBuscaSegundos
                        ? OmniConstants.amberWarning
                        : OmniConstants.neonCyan,
                  ),
                  const SizedBox(height: 16),
                  Icon(
                    _segundosRadar >= _limiteBuscaSegundos
                        ? Icons.hourglass_bottom_rounded
                        : Icons.radar_rounded,
                    size: 36,
                    color: _segundosRadar >= _limiteBuscaSegundos
                        ? OmniConstants.amberWarning
                        : OmniConstants.neonCyan,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _segundosRadar >= _limiteBuscaSegundos
                        ? 'Demorando mais que o normal (${corrida.categoria.nome})'
                        : 'Conectando com motoristas ${corrida.categoria.nome}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Rodada #${corrida.rodadasBusca} · Destino: ${corrida.destino.endereco ?? ""}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
                  ),
                  if (_segundosRadar >= _limiteBuscaSegundos) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: OmniConstants.amberWarning.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: OmniConstants.amberWarning.withValues(alpha: 0.35)),
                      ),
                      child: const Text(
                        'Nenhum motorista aceitou nesta rodada. Você pode reenviar o radar ou trocar para outra categoria.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: OmniConstants.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _reprocessandoBusca ? null : () => _reenviarRadar(appState),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: OmniConstants.neonCyan,
                              side: BorderSide(color: OmniConstants.neonCyan.withValues(alpha: 0.5)),
                              minimumSize: const Size(0, 40),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            icon: const Icon(Icons.refresh_rounded, size: 15),
                            label: const Text('Reenviar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _reprocessandoBusca ? null : () => _abrirTrocaCategoriaRadar(appState),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: OmniConstants.neonCyan,
                              foregroundColor: Colors.black,
                              minimumSize: const Size(0, 40),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            ),
                            icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                            label: const Text('Trocar Categoria', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (aguardando) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: (_segundosEspera > 0 ? OmniConstants.amberWarning : OmniConstants.rubyRedAlert)
                    .withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: (_segundosEspera > 0 ? OmniConstants.amberWarning : OmniConstants.rubyRedAlert)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _segundosEspera > 0 ? Icons.timer_outlined : Icons.warning_amber_rounded,
                    color: _segundosEspera > 0 ? OmniConstants.amberWarning : OmniConstants.rubyRedAlert,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _segundosEspera > 0
                              ? 'Tempo de espera gratuito: $_tempoEsperaFormatado'
                              : 'Tolerância encerrada · $_tempoExcedenteFormatado adicional',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: _segundosEspera > 0 ? OmniConstants.amberWarning : OmniConstants.rubyRedAlert,
                          ),
                        ),
                        Text(
                          _segundosEspera > 0
                              ? 'Encontre seu motorista e informe o código OTP.'
                              : 'Espera adicional: +R\$ ${_valorEsperaAdicional.toStringAsFixed(2)} (R\$ 0,45/min)',
                          style: const TextStyle(fontSize: 11, color: OmniConstants.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    onPressed: _enviouEstouChegando
                        ? null
                        : () {
                            setState(() => _enviouEstouChegando = true);
                            appState.enviarMensagemChat('Estou indo para o ponto de embarque!');
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Aviso "Estou indo!" enviado ao motorista.')),
                            );
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _segundosEspera > 0 ? OmniConstants.amberWarning : OmniConstants.rubyRedAlert,
                      foregroundColor: _segundosEspera > 0 ? Colors.black : Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      minimumSize: const Size(0, 34),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: Text(
                      _enviouEstouChegando ? 'Enviado' : 'Estou indo',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (!buscando && !concluida) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    OmniConstants.neonCyan.withValues(alpha: 0.14),
                    Colors.transparent,
                    OmniConstants.neonCyanDark.withValues(alpha: 0.1),
                  ],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CÓDIGO DE EMBARQUE (OTP)',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                            color: OmniConstants.neonCyan,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Informe ao motorista para iniciar a viagem',
                          style: TextStyle(fontSize: 11.5, color: OmniConstants.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.6)),
                      boxShadow: [
                        BoxShadow(color: OmniConstants.neonCyan.withValues(alpha: 0.28), blurRadius: 12),
                      ],
                    ),
                    child: Text(
                      corrida.otpEmbarque,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                        color: OmniConstants.neonCyan,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (!buscando && corrida.motorista != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: OmniConstants.darkSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: OmniConstants.darkBorderSubtle),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: OmniConstants.neonCyan.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                          border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.45)),
                        ),
                        child: Center(
                          child: Text(
                            corrida.motorista!.iniciais,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: OmniConstants.neonCyan,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    corrida.motorista!.nome,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.star_rounded, size: 14, color: Color(0xFFFBBF24)),
                                const SizedBox(width: 2),
                                Text(
                                  corrida.motorista!.avaliacao.toStringAsFixed(2),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFFFBBF24),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${corrida.motorista!.modeloVeiculo} · ${corrida.motorista!.corVeiculo}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: OmniConstants.darkBorder),
                            ),
                            child: Text(
                              corrida.motorista!.placaVeiculo,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.4,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            corrida.categoria.nome,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: OmniConstants.neonCyan,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.only(top: 10),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: OmniConstants.darkBorderSubtle)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _DriverActionButton(
                            icon: Icons.phone_outlined,
                            label: 'Ligar',
                            onTap: () => _abrirOpcoesLigacao(appState),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _DriverActionButton(
                            icon: Icons.chat_bubble_outline_rounded,
                            label: appState.mensagensNaoLidasMotorista > 0
                                ? 'Mensagem (${appState.mensagensNaoLidasMotorista})'
                                : 'Mensagem',
                            onTap: _abrirChatRapido,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: _abrirCompartilhamentoReal,
                            borderRadius: BorderRadius.circular(12),
                            child: const SizedBox(
                              width: 40,
                              height: 38,
                              child: Icon(Icons.share_outlined, size: 17, color: OmniConstants.neonCyan),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Material(
                          color: OmniConstants.rubyRedAlert.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: _abrirModalSeguranca,
                            borderRadius: BorderRadius.circular(12),
                            child: const SizedBox(
                              width: 40,
                              height: 38,
                              child: Icon(Icons.shield_outlined, size: 17, color: OmniConstants.rubyRedAlert),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (corrida.shareToken != null && corrida.shareToken!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: InkWell(
                        onTap: _abrirCompartilhamentoReal,
                        borderRadius: BorderRadius.circular(8),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.share_location_rounded, size: 13, color: OmniConstants.emeraldSuccess),
                            SizedBox(width: 5),
                            Text(
                              'Rastreamento ao vivo ativo · Toque para enviar',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: OmniConstants.emeraldSuccess,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          if (!concluida) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: OmniConstants.darkSurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: OmniConstants.darkBorderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.flag_outlined, size: 16, color: OmniConstants.neonCyan),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              corrida.destino.endereco ?? 'Destino',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                            Text(
                              '${corrida.perfilPagamento == 'corporativo' ? 'Corporativo' : 'Pessoal'} · R\$ ${valorBase.toStringAsFixed(2)}${corrida.paradas.isNotEmpty ? ' · ${corrida.paradas.length} parada(s)' : ''}${corrida.preferencias.possuiCustomizacao ? ' · ${corrida.preferencias.temperatura}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10.5, color: OmniConstants.textMuted),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => _abrirAlterarRota(appState),
                        style: TextButton.styleFrom(
                          foregroundColor: OmniConstants.neonCyan,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          minimumSize: const Size(0, 32),
                        ),
                        child: const Text('Paradas / Alterar', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  if (corrida.paradas.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: corrida.paradas.asMap().entries.map((entry) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: OmniConstants.amberWarning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: OmniConstants.amberWarning.withValues(alpha: 0.35)),
                          ),
                          child: Text(
                            'P${entry.key + 1}: ${entry.value.endereco ?? "Parada"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: OmniConstants.amberWarning,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (concluida) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: OmniConstants.darkSurface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.35)),
              ),
              child: Column(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: OmniConstants.emeraldSuccess.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                      border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.4)),
                    ),
                    child: const Icon(Icons.check_circle_outline_rounded, size: 30, color: Color(0xFF34D399)),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Viagem Finalizada com Sucesso!',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: OmniConstants.goldAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: OmniConstants.goldAccent.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      '+$pontosPrevistos pontos serão creditados no OMNI Club',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: OmniConstants.goldAccent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Como foi a sua experiência com ${corrida.motorista?.nome ?? "seu motorista"}?',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: OmniConstants.textMuted),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (index) {
                      final star = index + 1;
                      final active = star <= _avaliacaoEstrelas;
                      return IconButton(
                        onPressed: () => setState(() => _avaliacaoEstrelas = star),
                        icon: Icon(
                          active ? Icons.star_rounded : Icons.star_outline_rounded,
                          size: 32,
                          color: active ? const Color(0xFFFBBF24) : OmniConstants.textDim,
                        ),
                      );
                    }),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: _opcoesElogio.map((elogio) {
                      final active = _elogiosSelecionados.contains(elogio);
                      return FilterChip(
                        label: Text(elogio),
                        selected: active,
                        onSelected: (v) {
                          setState(() {
                            if (v) {
                              _elogiosSelecionados.add(elogio);
                            } else {
                              _elogiosSelecionados.remove(elogio);
                            }
                          });
                        },
                        selectedColor: OmniConstants.neonCyan.withValues(alpha: 0.18),
                        backgroundColor: OmniConstants.darkCard,
                        checkmarkColor: OmniConstants.neonCyan,
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: active ? OmniConstants.neonCyan : OmniConstants.textSecondary,
                        ),
                        side: BorderSide(
                          color: active ? OmniConstants.neonCyan : OmniConstants.darkBorder,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'ADICIONAR GORJETA (100% PARA O MOTORISTA)',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: OmniConstants.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: _opcoesGorjeta.map((val) {
                      final active = _gorjetaSelecionada == val;
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Material(
                            color: active ? OmniConstants.neonCyan : OmniConstants.darkCard,
                            borderRadius: BorderRadius.circular(10),
                            child: InkWell(
                              onTap: () => setState(() => _gorjetaSelecionada = val),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                height: 36,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: active ? OmniConstants.neonCyan : OmniConstants.darkBorder,
                                  ),
                                ),
                                child: Text(
                                  val == 0 ? 'Sem' : 'R\$ ${val.toStringAsFixed(0)}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: active ? Colors.black : OmniConstants.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: OmniConstants.darkBorderSubtle),
                    ),
                    child: Builder(
                      builder: (ctx) {
                        final tarifaDist = double.parse(
                          (corrida.distanciaKm * corrida.categoria.valorKm).toStringAsFixed(2),
                        );
                        final tarifaTempo = double.parse(
                          (corrida.tempoMinutos * corrida.categoria.valorMinuto).toStringAsFixed(2),
                        );
                        final taxaParadas = corrida.taxaParadas;
                        final brutoRef = math.max(
                          corrida.categoria.tarifaMinima,
                          corrida.categoria.tarifaBase + tarifaDist + tarifaTempo + taxaParadas,
                        );
                        final descontoRef =
                            double.parse(math.max(0.0, brutoRef - valorBase).toStringAsFixed(2));
                        final cobradoMetodo = double.parse(
                          math.max(0.0, totalComGorjeta - corrida.valorAbatidoCarteira).toStringAsFixed(2),
                        );
                        final metodoLabel = corrida.valorAbatidoCarteira > 0 && cobradoMetodo <= 0
                            ? 'OMNI Cash'
                            : (corrida.metodoPagamento == 'pix'
                                ? 'PIX'
                                : (corrida.cartaoResumo ??
                                    (corrida.metodoPagamento == 'cartao' ? 'Cartão' : 'Na hora')));

                        return Column(
                          children: [
                            _ReceiptLine(
                              label: 'Tarifa Base',
                              value: 'R\$ ${corrida.categoria.tarifaBase.toStringAsFixed(2)}',
                            ),
                            const SizedBox(height: 6),
                            _ReceiptLine(
                              label: 'Distância (${corrida.distanciaKm.toStringAsFixed(1)} km)',
                              value: 'R\$ ${tarifaDist.toStringAsFixed(2)}',
                            ),
                            const SizedBox(height: 6),
                            _ReceiptLine(
                              label: 'Tempo (${corrida.tempoMinutos} min)',
                              value: 'R\$ ${tarifaTempo.toStringAsFixed(2)}',
                            ),
                            if (taxaParadas > 0) ...[
                              const SizedBox(height: 6),
                              _ReceiptLine(
                                label: 'Paradas (${corrida.paradas.length})',
                                value: 'R\$ ${taxaParadas.toStringAsFixed(2)}',
                              ),
                            ],
                            if (esperaAdicional > 0) ...[
                              const SizedBox(height: 6),
                              _ReceiptLine(
                                label: 'Espera adicional no embarque',
                                value: 'R\$ ${esperaAdicional.toStringAsFixed(2)}',
                              ),
                            ],
                            if (descontoRef > 0) ...[
                              const SizedBox(height: 6),
                              _ReceiptLine(
                                label: corrida.cupomAplicado != null
                                    ? 'Desconto (${corrida.cupomAplicado})'
                                    : 'Desconto aplicado',
                                value: '-R\$ ${descontoRef.toStringAsFixed(2)}',
                              ),
                            ],
                            if (_gorjetaSelecionada > 0) ...[
                              const SizedBox(height: 6),
                              _ReceiptLine(
                                label: 'Gorjeta ao motorista',
                                value: 'R\$ ${_gorjetaSelecionada.toStringAsFixed(2)}',
                              ),
                            ],
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Divider(height: 1, color: OmniConstants.darkBorder),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  'Valor Total da Viagem',
                                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white),
                                ),
                                Text(
                                  'R\$ ${totalComGorjeta.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w900,
                                    color: OmniConstants.neonCyan,
                                  ),
                                ),
                              ],
                            ),
                            if (corrida.valorAbatidoCarteira > 0) ...[
                              const SizedBox(height: 6),
                              _ReceiptLine(
                                label: 'Abatido Saldo OMNI Cash',
                                value: '-R\$ ${corrida.valorAbatidoCarteira.toStringAsFixed(2)}',
                              ),
                            ],
                            const SizedBox(height: 6),
                            _ReceiptLine(
                              label: 'Cobrado em $metodoLabel',
                              value: 'R\$ ${cobradoMetodo.toStringAsFixed(2)}',
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => showOmniRideReceiptSheet(
                      context,
                      corrida: corrida,
                      gorjeta: _gorjetaSelecionada,
                      taxaEspera: esperaAdicional,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: OmniConstants.neonCyan,
                      side: BorderSide(color: OmniConstants.neonCyan.withValues(alpha: 0.45)),
                      minimumSize: const Size(double.infinity, 42),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 17),
                    label: const Text(
                      'Ver Recibo Completo',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: _enviandoAvaliacao ? null : _enviarAvaliacao,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: OmniConstants.neonCyan,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: _enviandoAvaliacao
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                          )
                        : const Text(
                            'ENVIAR AVALIAÇÃO E FECHAR',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                          ),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: () async {
                      final navContext = Navigator.of(context).context;
                      final ticket = await appState.registrarProtocoloSuporte(
                        'Item esquecido · Corrida ${corrida.id}',
                        'Destino: ${corrida.destino.endereco ?? ""}',
                        categoria: 'item_esquecido',
                        tripId: corrida.id,
                        tripResumo:
                            '${corrida.origem.endereco ?? "Origem"} -> ${corrida.destino.endereco ?? "Destino"} · R\$ ${totalComGorjeta.toStringAsFixed(2)}',
                      );
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Protocolo ${ticket.protocolCode} de item esquecido registrado no suporte OMNI!',
                          ),
                          action: SnackBarAction(
                            label: 'Ver Chamados',
                            onPressed: () => showOmniSupportTicketsSheet(navContext),
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.help_outline_rounded, size: 15, color: OmniConstants.textMuted),
                    label: const Text(
                      'Esqueceu um item ou precisa de ajuda?',
                      style: TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (!concluida) ...[
            const SizedBox(height: 10),
            Center(
              child: TextButton(
                onPressed: () => _confirmarCancelamento(appState),
                child: const Text(
                  'Cancelar Solicitação de Viagem',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: OmniConstants.rubyRedAlert),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DriverActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _DriverActionButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.05),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 38,
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: OmniConstants.neonCyan),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: OmniConstants.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReceiptLine extends StatelessWidget {
  final String label;
  final String value;

  const _ReceiptLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: OmniConstants.textMuted)),
        Text(value, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: OmniConstants.textMuted)),
      ],
    );
  }
}
