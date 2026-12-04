import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/omni_integration_contracts.dart';
import '../constants/omni_constants.dart';
import '../models/campanha_model.dart';
import '../models/categoria_model.dart';
import '../models/corrida_model.dart';
import '../models/fidelidade_model.dart';
import '../models/motorista_model.dart';
import '../models/pacote_model.dart';
import '../models/passageiro_model.dart';
import '../models/passenger_settings_model.dart';
import '../tools/auth_service.dart';
import '../tools/backends_service.dart';
import '../tools/firebase_service.dart';
import '../tools/location_service.dart';
import '../tools/mapas_service.dart';
import '../tools/passenger_notification_service.dart';
import '../tools/sql_service.dart';
import '../widgets/ride_flow/omni_payment_method_sheet.dart';

/// Cartão de crédito/débito salvo pelo passageiro
class OmniCartaoSalvo {
  final String id;
  final String bandeira;
  final String ultimos4;
  final String titular;

  const OmniCartaoSalvo({
    required this.id,
    required this.bandeira,
    required this.ultimos4,
    required this.titular,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'bandeira': bandeira,
    'ultimos4': ultimos4,
    'titular': titular,
  };

  factory OmniCartaoSalvo.fromJson(Map<String, dynamic> json) => OmniCartaoSalvo(
    id: json['id'] ?? '',
    bandeira: json['bandeira'] ?? 'Cartão',
    ultimos4: json['ultimos4'] ?? '0000',
    titular: json['titular'] ?? '',
  );
}

/// Registro real de corrida concluída no histórico (com detalhamento completo para Recibo)
class OmniHistoricoCorrida {
  final String id;
  final String origem;
  final String destino;
  final List<String> paradas;
  final String categoriaNome;
  final double valorTotal;
  final double gorjeta;
  final double distanciaKm;
  final int tempoMinutos;
  final int avaliacao;
  final int pontosGanhos;
  final DateTime concluidaEm;
  final String metodoPagamento;
  final String perfilPagamento;
  final String? cartaoResumo;
  final double valorAbatidoCarteira;
  final double valorCobradoMetodo;
  final String? cupomAplicado;
  final double descontoAplicado;
  final double tarifaBase;
  final double valorDistancia;
  final double valorTempo;
  final double taxaParadas;
  final double taxaEspera;
  final String statusPagamento;
  final String? motoristaNome;
  final String? motoristaVeiculo;
  final String? motoristaPlaca;
  final String? pixTransacaoId;

  const OmniHistoricoCorrida({
    required this.id,
    required this.origem,
    required this.destino,
    this.paradas = const [],
    required this.categoriaNome,
    required this.valorTotal,
    required this.gorjeta,
    required this.distanciaKm,
    this.tempoMinutos = 0,
    required this.avaliacao,
    required this.pontosGanhos,
    required this.concluidaEm,
    this.metodoPagamento = 'pix',
    this.perfilPagamento = 'pessoal',
    this.cartaoResumo,
    this.valorAbatidoCarteira = 0.0,
    double? valorCobradoMetodo,
    this.cupomAplicado,
    this.descontoAplicado = 0.0,
    this.tarifaBase = 0.0,
    this.valorDistancia = 0.0,
    this.valorTempo = 0.0,
    this.taxaParadas = 0.0,
    this.taxaEspera = 0.0,
    this.statusPagamento = 'aprovado',
    this.motoristaNome,
    this.motoristaVeiculo,
    this.motoristaPlaca,
    this.pixTransacaoId,
  }) : valorCobradoMetodo = valorCobradoMetodo ?? valorTotal;

  String get resumoPagamentoCurto {
    if (valorAbatidoCarteira > 0 && valorCobradoMetodo <= 0.0) {
      return 'OMNI Cash';
    }
    switch (metodoPagamento) {
      case 'pix':
        return valorAbatidoCarteira > 0 ? 'PIX + Saldo' : 'PIX';
      case 'cartao':
        final base = cartaoResumo ?? 'Cartão';
        return valorAbatidoCarteira > 0 ? '$base + Saldo' : base;
      default:
        return valorAbatidoCarteira > 0 ? 'Na hora + Saldo' : 'Na hora';
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'origem': origem,
    'destino': destino,
    if (paradas.isNotEmpty) 'paradas': paradas,
    'categoria_nome': categoriaNome,
    'valor_total': valorTotal,
    'gorjeta': gorjeta,
    'distancia_km': distanciaKm,
    'tempo_minutos': tempoMinutos,
    'avaliacao': avaliacao,
    'pontos_ganhos': pontosGanhos,
    'concluida_em': concluidaEm.toIso8601String(),
    'metodo_pagamento': metodoPagamento,
    'perfil_pagamento': perfilPagamento,
    if (cartaoResumo != null) 'cartao_resumo': cartaoResumo,
    'valor_abatido_carteira': valorAbatidoCarteira,
    'valor_cobrado_metodo': valorCobradoMetodo,
    if (cupomAplicado != null) 'cupom_aplicado': cupomAplicado,
    'desconto_aplicado': descontoAplicado,
    'tarifa_base': tarifaBase,
    'valor_distancia': valorDistancia,
    'valor_tempo': valorTempo,
    'taxa_paradas': taxaParadas,
    'taxa_espera': taxaEspera,
    'status_pagamento': statusPagamento,
    if (motoristaNome != null) 'motorista_nome': motoristaNome,
    if (motoristaVeiculo != null) 'motorista_veiculo': motoristaVeiculo,
    if (motoristaPlaca != null) 'motorista_placa': motoristaPlaca,
    if (pixTransacaoId != null) 'pix_transacao_id': pixTransacaoId,
  };

  factory OmniHistoricoCorrida.fromJson(Map<String, dynamic> json) {
    final total = (json['valor_total'] as num?)?.toDouble() ?? 0.0;
    final abatido = (json['valor_abatido_carteira'] as num?)?.toDouble() ?? 0.0;
    final cobrado = (json['valor_cobrado_metodo'] as num?)?.toDouble() ??
        math.max(0.0, total - abatido);
    final rawParadas = json['paradas'];
    final paradasList = rawParadas is List
        ? rawParadas.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    return OmniHistoricoCorrida(
      id: json['id'] ?? '',
      origem: json['origem'] ?? '',
      destino: json['destino'] ?? '',
      paradas: paradasList,
      categoriaNome: json['categoria_nome'] ?? 'OMNI Pop',
      valorTotal: total,
      gorjeta: (json['gorjeta'] as num?)?.toDouble() ?? 0.0,
      distanciaKm: (json['distancia_km'] as num?)?.toDouble() ?? 0.0,
      tempoMinutos: (json['tempo_minutos'] as num?)?.toInt() ?? 0,
      avaliacao: (json['avaliacao'] as num?)?.toInt() ?? 5,
      pontosGanhos: (json['pontos_ganhos'] as num?)?.toInt() ?? 0,
      concluidaEm: DateTime.tryParse(json['concluida_em'] ?? '') ?? DateTime.now(),
      metodoPagamento: (json['metodo_pagamento'] ?? 'pix').toString(),
      perfilPagamento: (json['perfil_pagamento'] ?? 'pessoal').toString(),
      cartaoResumo: json['cartao_resumo']?.toString(),
      valorAbatidoCarteira: abatido,
      valorCobradoMetodo: cobrado,
      cupomAplicado: json['cupom_aplicado']?.toString(),
      descontoAplicado: (json['desconto_aplicado'] as num?)?.toDouble() ?? 0.0,
      tarifaBase: (json['tarifa_base'] as num?)?.toDouble() ?? 0.0,
      valorDistancia: (json['valor_distancia'] as num?)?.toDouble() ?? 0.0,
      valorTempo: (json['valor_tempo'] as num?)?.toDouble() ?? 0.0,
      taxaParadas: (json['taxa_paradas'] as num?)?.toDouble() ?? 0.0,
      taxaEspera: (json['taxa_espera'] as num?)?.toDouble() ?? 0.0,
      statusPagamento: (json['status_pagamento'] ?? 'aprovado').toString(),
      motoristaNome: json['motorista_nome']?.toString(),
      motoristaVeiculo: json['motorista_veiculo']?.toString(),
      motoristaPlaca: json['motorista_placa']?.toString(),
      pixTransacaoId: json['pix_transacao_id']?.toString(),
    );
  }
}

/// Notificação real da Caixa de Entrada do passageiro
class OmniNotificacao {
  final String id;
  final String titulo;
  final String mensagem;
  final DateTime criadaEm;
  final bool lida;
  final String? cupomAcao;

  const OmniNotificacao({
    required this.id,
    required this.titulo,
    required this.mensagem,
    required this.criadaEm,
    this.lida = false,
    this.cupomAcao,
  });

  OmniNotificacao copyWith({bool? lida}) => OmniNotificacao(
    id: id,
    titulo: titulo,
    mensagem: mensagem,
    criadaEm: criadaEm,
    lida: lida ?? this.lida,
    cupomAcao: cupomAcao,
  );
}

/// Mensagem de chat da corrida ativa sincronizada em tempo real via Firebase RTDB
class OmniMensagemChat {
  final String? id;
  final String autor; // 'passageiro' | 'motorista'
  final String texto;
  final DateTime enviadaEm;
  final bool lida;

  const OmniMensagemChat({
    this.id,
    required this.autor,
    required this.texto,
    required this.enviadaEm,
    this.lida = false,
  });

  OmniMensagemChat copyWith({String? id, bool? lida}) => OmniMensagemChat(
    id: id ?? this.id,
    autor: autor,
    texto: texto,
    enviadaEm: enviadaEm,
    lida: lida ?? this.lida,
  );
}

/// Rascunho de repetição de viagem disparado pelo Histórico ou Recibo
class OmniRebookDraft {
  final String origem;
  final String destino;
  final List<String> paradas;
  final String categoriaNome;

  const OmniRebookDraft({
    required this.origem,
    required this.destino,
    this.paradas = const [],
    required this.categoriaNome,
  });
}

/// Chamado real de suporte, item esquecido ou revisão de tarifa do passageiro
class OmniSupportTicket {
  final String id;
  final String protocolCode;
  final String categoria; // 'item_esquecido' | 'revisao_tarifa' | 'atendimento' | 'seguranca'
  final String assunto;
  final String detalhes;
  final String status; // 'aberto' | 'em_analise' | 'resolvido'
  final String? tripId;
  final String? tripResumo;
  final double? valorContestado;
  final String? respostaSuporte;
  final DateTime criadoEm;
  final DateTime atualizadoEm;

  const OmniSupportTicket({
    required this.id,
    required this.protocolCode,
    this.categoria = 'atendimento',
    required this.assunto,
    required this.detalhes,
    this.status = 'aberto',
    this.tripId,
    this.tripResumo,
    this.valorContestado,
    this.respostaSuporte,
    required this.criadoEm,
    required this.atualizadoEm,
  });

  bool get estaAberto => status != 'resolvido';

  String get categoriaLabel {
    switch (categoria) {
      case 'item_esquecido':
        return 'Item esquecido';
      case 'revisao_tarifa':
        return 'Contestação de tarifa';
      case 'seguranca':
        return 'Segurança';
      default:
        return 'Atendimento';
    }
  }

  String get statusLabel {
    switch (status) {
      case 'em_analise':
        return 'Em análise';
      case 'resolvido':
        return 'Resolvido';
      default:
        return 'Aberto';
    }
  }

  OmniSupportTicket copyWith({
    String? id,
    String? protocolCode,
    String? categoria,
    String? assunto,
    String? detalhes,
    String? status,
    String? tripId,
    String? tripResumo,
    double? valorContestado,
    String? respostaSuporte,
    DateTime? criadoEm,
    DateTime? atualizadoEm,
  }) {
    return OmniSupportTicket(
      id: id ?? this.id,
      protocolCode: protocolCode ?? this.protocolCode,
      categoria: categoria ?? this.categoria,
      assunto: assunto ?? this.assunto,
      detalhes: detalhes ?? this.detalhes,
      status: status ?? this.status,
      tripId: tripId ?? this.tripId,
      tripResumo: tripResumo ?? this.tripResumo,
      valorContestado: valorContestado ?? this.valorContestado,
      respostaSuporte: respostaSuporte ?? this.respostaSuporte,
      criadoEm: criadoEm ?? this.criadoEm,
      atualizadoEm: atualizadoEm ?? this.atualizadoEm,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'protocol_code': protocolCode,
    'categoria': categoria,
    'assunto': assunto,
    'detalhes': detalhes,
    'status': status,
    if (tripId != null && tripId!.isNotEmpty) 'trip_id': tripId,
    if (tripResumo != null && tripResumo!.isNotEmpty) 'trip_summary': tripResumo,
    if (valorContestado != null) 'contested_amount': valorContestado,
    if (respostaSuporte != null && respostaSuporte!.isNotEmpty) 'admin_reply': respostaSuporte,
    'criado_em': criadoEm.toIso8601String(),
    'atualizado_em': atualizadoEm.toIso8601String(),
  };

  static String normalizarStatus(String raw) {
    final s = raw.trim().toLowerCase();
    if (s == 'resolvido' || s == 'resolved' || s == 'closed' || s == 'concluido') {
      return 'resolvido';
    }
    if (s == 'em_analise' || s == 'in_review' || s == 'analyzing' || s == 'in_progress') {
      return 'em_analise';
    }
    return 'aberto';
  }

  factory OmniSupportTicket.fromJson(Map<String, dynamic> json) {
    final proto = (json['protocol_code'] ?? json['ticket_uid'] ?? json['id'] ?? '').toString();
    final rawId = (json['id'] ?? proto).toString();
    final criadoStr = (json['criado_em'] ?? json['created_at'] ?? '').toString();
    final atualStr = (json['atualizado_em'] ?? json['updated_at'] ?? criadoStr).toString();
    final criadoDt = DateTime.tryParse(criadoStr) ?? DateTime.now();
    final atualDt = DateTime.tryParse(atualStr) ?? criadoDt;
    final rawContested = json['contested_amount'] ?? json['valor_contestado'];
    final double? parsedContested = rawContested is num
        ? rawContested.toDouble()
        : (rawContested != null ? double.tryParse(rawContested.toString()) : null);
    final rawReply = (json['admin_reply'] ?? json['resposta_suporte'] ?? '').toString().trim();
    final rawTripId = (json['trip_id'] ?? '').toString().trim();
    final rawTripResumo = (json['trip_summary'] ?? json['trip_resumo'] ?? '').toString().trim();

    return OmniSupportTicket(
      id: rawId.isEmpty ? 'tkt_${criadoDt.millisecondsSinceEpoch}' : rawId,
      protocolCode: proto.isEmpty ? 'OMNI-SUP-${criadoDt.millisecondsSinceEpoch % 10000}' : proto,
      categoria: (json['categoria'] ?? json['category'] ?? 'atendimento').toString(),
      assunto: (json['assunto'] ?? json['subject'] ?? 'Chamado OMNI').toString(),
      detalhes: (json['detalhes'] ?? json['details'] ?? '').toString(),
      status: normalizarStatus((json['status'] ?? 'aberto').toString()),
      tripId: rawTripId.isEmpty ? null : rawTripId,
      tripResumo: rawTripResumo.isEmpty ? null : rawTripResumo,
      valorContestado: parsedContested,
      respostaSuporte: rawReply.isEmpty ? null : rawReply,
      criadoEm: criadoDt,
      atualizadoEm: atualDt,
    );
  }
}

/// Gerenciador Central de Estado Real do OMNI Passageiro (Provider / ChangeNotifier)
/// 100% real: GPS alta precisão (bestForNavigation), geocodificação real OSRM/Nominatim/Photon,
/// persistência em SharedPreferences + MySQL (PHP) e tempo real via Firebase RTDB.
class OmniAppState extends ChangeNotifier {
  static const String _keyPassageiro = 'omni_passageiro_v2';
  static const String _keyCartoes = 'omni_cartoes_v2';
  static const String _keyHistorico = 'omni_historico_v2';
  static const String _keyRecentes = 'omni_recentes_v2';
  static const String _keyPacotes = 'omni_pacotes_ativos_v2';
  static const String _keyCasa = 'omni_endereco_casa_v2';
  static const String _keyTrabalho = 'omni_endereco_trabalho_v2';
  static const String _keyCampanhasNotificadas = 'omni_campanhas_notificadas_v1';
  static const String _keyPassengerSettings = 'omni_passenger_settings_v1';
  static const String _keyLoginConfirmado = 'omni_login_confirmado_v1';
  static const String _keyIsWpAdmin = 'omni_is_wp_admin_v1';
  static const String _keyAdminToken = 'omni_admin_session_token_v1';
  static const String _keyWpLogin = 'omni_wp_admin_login_v1';
  static const String _keyAdminPanelUrl = 'omni_admin_panel_url_v1';
  static const String _keyAdminHandoffUrl = 'omni_admin_handoff_url_v1';
  static const String _keyFirebaseUid = 'omni_firebase_uid_v1';
  static const String _keySuporteTickets = 'omni_suporte_tickets_v1';
  static const String _keyCorridaAtiva = 'omni_corrida_ativa_v1';
  static const String _keyChatAtivo = 'omni_chat_ativo_v1';

  SharedPreferences? _prefs;
  final Completer<void> _cacheCompleter = Completer<void>();
  bool _cacheCarregado = false;
  bool _inicializado = false;
  bool _servicosPosLoginIniciados = false;
  bool _loginConfirmado = false;
  bool _isWpAdmin = false;
  String _adminSessionToken = '';
  String _wpAdminLogin = '';
  String _adminPanelUrl = '';
  String _adminHandoffUrl = '';
  String _firebaseUid = '';
  bool _modoTestePassageiro = false;
  OmniPassengerSettings _settings = const OmniPassengerSettings();

  bool _gpsCarregando = false;
  bool _gpsAtivo = false;
  bool _rtdbConectado = false;
  String? _erroGps;
  double? _gpsPrecisaoMetros;
  bool _precisaoReduzidaAlerta = false;
  String _cidadeAtual = '';

  OmniPassageiroModel _passageiro = OmniPassageiroModel(
    id: 'pas_${DateTime.now().millisecondsSinceEpoch}',
    nome: 'Passageiro OMNI',
    email: '',
    telefone: '',
    cpf: '',
    nivelFidelidade: 'OMNI Start',
    saldoPontos: 0,
    codigoIndicacao: 'OMNI-${(1000 + math.Random().nextInt(9000))}',
    saldoCarteira: 0.0,
    avaliacaoMedia: 5.0,
  );

  OmniCoordenada _posicaoAtual = const OmniCoordenada(
    lat: -23.561414,
    lng: -46.655881,
    endereco: 'Obtendo localização GPS...',
  );

  String _enderecoCasa = '';
  String _enderecoTrabalho = '';
  List<OmniCartaoSalvo> _cartoesSalvos = [];
  List<OmniHistoricoCorrida> _historicoCorridas = [];
  List<OmniDestinoRecente> _destinosRecentes = [];
  Set<String> _pacotesAtivosIds = {};
  int _amigosIndicados = 0;
  double _bonusIndicacoes = 0.0;

  // Telemetria em tempo real de motoristas, campanhas e corrida (Firebase RTDB)
  List<OmniMotoristaModel> _motoristasOnline = [];
  List<OmniCampanhaPassageiro> _campanhasRaw = [];
  final Set<String> _campanhasNotificadasIds = {};
  DateTime? _sessionStartedAt;
  StreamSubscription<List<OmniMotoristaTelemetria>>? _driversSub;
  StreamSubscription<List<OmniCampanhaPassageiro>>? _campanhasSub;
  StreamSubscription<Map<String, dynamic>?>? _activeRideSub;
  StreamSubscription<Map<String, dynamic>>? _chatSub;
  StreamSubscription<Map<String, dynamic>?>? _driverBehaviorSub;
  StreamSubscription<OmniMotoristaTelemetria?>? _assignedDriverSub;
  String? _assignedDriverListeningId;
  bool _recuperandoCorridaRemota = false;
  bool _sincronizandoReconciliacao = false;
  int _gpsSnapSeq = 0;

  // Corrida ativa + chat bidirecional RTDB + notificações
  OmniCorridaModel? _corridaAtiva;
  String? _ultimoShareAutoTripId;
  final List<OmniMensagemChat> _mensagensChat = [];
  final Set<String> _chatPushIdsVistos = {};
  final List<OmniNotificacao> _notificacoes = [];
  List<OmniSupportTicket> _chamadosSuporte = [];
  OmniRebookDraft? _rebookPendente;

  // Getters públicos
  bool get cacheCarregado => _cacheCarregado;
  bool get inicializado => _inicializado;
  bool get loginConfirmado => _loginConfirmado;
  bool get isWpAdmin => _isWpAdmin;
  String get adminSessionToken => _adminSessionToken;
  String get wpAdminLogin => _wpAdminLogin;
  String get adminPanelUrl =>
      _adminPanelUrl.isNotEmpty ? _adminPanelUrl : OmniRouterConfig.adminPanelFallbackUrl;
  String get adminHandoffUrl =>
      _adminHandoffUrl.isNotEmpty ? _adminHandoffUrl : adminPanelUrl;
  String get firebaseUid => _firebaseUid;
  bool get modoTestePassageiro => _modoTestePassageiro;
  OmniPassengerSettings get settings => _settings;

  bool get gpsCarregando => _gpsCarregando;
  bool get gpsAtivo => _gpsAtivo;
  bool get rtdbConectado => _rtdbConectado;
  String? get erroGps => _erroGps;
  double? get gpsPrecisaoMetros => _gpsPrecisaoMetros;
  bool get precisaoReduzidaAlerta => _precisaoReduzidaAlerta;
  String get cidadeAtual => _cidadeAtual;
  bool get ehProprietarioAutorizado =>
      _isWpAdmin || _passageiro.email.trim().toLowerCase() == OmniRtdbConfig.ownerEmail;
  List<OmniCampanhaPassageiro> get campanhasAtivas => _campanhasRaw
      .where((c) => c.ehAtivaParaPassageiro && c.aplicaNaCidade(_cidadeAtual))
      .toList();

  /// Categoria padrão definida nas configurações do passageiro
  OmniCategoriaModel get categoriaFavorita {
    for (final cat in OmniCategoriaModel.categoriasPadrao) {
      if (cat.id == _settings.categoriaFavoritaId) return cat;
    }
    return OmniCategoriaModel.categoriasPadrao.first;
  }

  /// Seleção de pagamento padrão definitiva salva em cache pelo passageiro
  OmniPaymentSelection get paymentSelectionPadrao {
    OmniCartaoSalvo? cartaoSelecionado;
    if (_settings.metodoPagamentoPadrao == 'cartao' && _cartoesSalvos.isNotEmpty) {
      if (_settings.cartaoPadraoId != null && _settings.cartaoPadraoId!.isNotEmpty) {
        for (final c in _cartoesSalvos) {
          if (c.id == _settings.cartaoPadraoId) {
            cartaoSelecionado = c;
            break;
          }
        }
      }
      cartaoSelecionado ??= _cartoesSalvos.first;
    }
    return OmniPaymentSelection(
      metodoPagamento: _settings.metodoPagamentoPadrao,
      perfilPagamento: _settings.perfilPagamentoPadrao,
      usarSaldoCarteira: _settings.usarSaldoCarteiraPadrao,
      cartaoId: cartaoSelecionado?.id,
      cartaoResumo: cartaoSelecionado != null
          ? '${cartaoSelecionado.bandeira} •••• ${cartaoSelecionado.ultimos4}'
          : null,
    );
  }

  OmniPassageiroModel get passageiro => _passageiro;
  OmniCoordenada get posicaoAtual => _posicaoAtual;
  String get enderecoCasa => _enderecoCasa;
  String get enderecoTrabalho => _enderecoTrabalho;
  List<OmniCartaoSalvo> get cartoesSalvos => List.unmodifiable(_cartoesSalvos);
  List<OmniHistoricoCorrida> get historicoCorridas => List.unmodifiable(_historicoCorridas);
  List<OmniDestinoRecente> get destinosRecentes => List.unmodifiable(_destinosRecentes);
  Set<String> get pacotesAtivosIds => Set.unmodifiable(_pacotesAtivosIds);
  int get amigosIndicados => _amigosIndicados;
  double get bonusIndicacoes => _bonusIndicacoes;

  List<OmniMotoristaModel> get motoristasOnline => List.unmodifiable(_motoristasOnline);
  OmniCorridaModel? get corridaAtiva => _corridaAtiva;
  List<OmniMensagemChat> get mensagensChat => List.unmodifiable(_mensagensChat);
  int get mensagensNaoLidasMotorista =>
      _mensagensChat.where((m) => m.autor == 'motorista' && !m.lida).length;
  List<OmniNotificacao> get notificacoes => List.unmodifiable(_notificacoes);
  int get notificacoesNaoLidas => _notificacoes.where((n) => !n.lida).length;
  List<OmniSupportTicket> get chamadosSuporte => List.unmodifiable(_chamadosSuporte);
  int get chamadosAbertosCount => _chamadosSuporte.where((t) => t.estaAberto).length;
  OmniRebookDraft? get rebookPendente => _rebookPendente;

  OmniCampanhaPassageiro? encontrarCampanhaPorCupom(String codigo) {
    final norm = codigo.trim().toUpperCase();
    if (norm.isEmpty) return null;
    for (final c in campanhasAtivas) {
      if (c.codigoCupom.toUpperCase() == norm) return c;
    }
    return null;
  }

  /// Nível de fidelidade atual calculado dinamicamente pelos pontos reais
  OmniNivelFidelidade get nivelFidelidadeAtual {
    OmniNivelFidelidade atual = OmniNivelFidelidade.niveis.first;
    for (final niv in OmniNivelFidelidade.niveis) {
      if (_passageiro.saldoPontos >= niv.pontosNecessarios) {
        atual = niv;
      }
    }
    return atual;
  }

  String get backendDominio => OmniRouterConfig.configuredInput;
  String get backendProtocolo => OmniRouterConfig.configuredScheme;

  Future<String> salvarBackendProtocolo(String scheme, {bool aquecer = true}) async {
    final saved = await OmniBackendUniversal.salvarProtocoloEmCache(scheme, aquecer: aquecer);
    notifyListeners();
    return saved;
  }

  Future<String> salvarBackendDominio(
    String rawValue, {
    String? preferredScheme,
    bool aquecer = true,
  }) async {
    final saved = await OmniBackendUniversal.salvarDominioEmCache(
      rawValue,
      preferredScheme: preferredScheme,
      aquecer: aquecer,
    );
    notifyListeners();
    return saved;
  }

  Future<void> aguardarCacheCarregado() async {
    if (_cacheCarregado) return;
    await _cacheCompleter.future.catchError((_) {});
  }

  /// Inicializa cache local imediatamente; só dispara permissões GPS/Push se já houver login salvo em cache
  Future<void> inicializar() async {
    if (_inicializado) return;
    _sessionStartedAt = DateTime.now().toUtc();
    _prefs = await SharedPreferences.getInstance();
    await OmniBackendUniversal.carregarDominioDoCache();
    _carregarDadosLocais();
    _cacheCarregado = true;
    if (!_cacheCompleter.isCompleted) {
      _cacheCompleter.complete();
    }
    _inicializado = true;

    if (_notificacoes.isEmpty) {
      _notificacoes.add(
        OmniNotificacao(
          id: 'notif_welcome',
          titulo: 'Bem-vindo ao OMNI Passageiro',
          mensagem: 'Ative o cupom OMNI15 para ganhar 15% de desconto na sua corrida.',
          criadaEm: DateTime.now(),
          cupomAcao: 'OMNI15',
        ),
      );
    }

    notifyListeners();
    if (_loginConfirmado) {
      unawaited(iniciarServicosPosLogin());
    }
  }

  /// Inicia GPS, Push FCM, RTDB, recuperação de corrida ativa e sincronia SQL após o login
  Future<void> iniciarServicosPosLogin() async {
    if (_servicosPosLoginIniciados) return;
    _servicosPosLoginIniciados = true;
    _iniciarEscutaCampanhasRtdb();
    _iniciarEscutaMotoristasRtdb();

    if (_corridaAtiva != null) {
      _escutarCorridaAtivaRtdb(_corridaAtiva!.id);
      unawaited(sincronizarCorridaRtdb());
    }

    // Sequencia GPS antes de Push para não colidir diálogos de permissão no Android e já ter `_cidadeAtual`
    await atualizarLocalizacaoGps(forceRefresh: true);
    if (_settings.notificacoesPushAtivas) {
      await OmniPassengerNotificationService.inicializar(
        passengerId: _passageiro.id,
        cidadeAtual: _cidadeAtual,
      );
    }
    unawaited(recuperarCorridaAtivaRemota());
    unawaited(_sincronizarDadosIniciaisSql());
  }

  /// Conclui login/cadastro do passageiro (Firebase Auth) e persiste sessão em cache
  Future<void> concluirLoginPassageiro({
    required String uid,
    required String nome,
    required String email,
    String telefone = '',
    String cpf = '',
  }) async {
    final cleanEmail = email.trim();
    final cleanNome = nome.trim().isNotEmpty
        ? nome.trim()
        : (cleanEmail.contains('@') ? cleanEmail.split('@').first : 'Passageiro OMNI');
    final sameAccount =
        _passageiro.email.trim().toLowerCase() == cleanEmail.toLowerCase() &&
        cleanEmail.isNotEmpty;
    final newId = uid.trim().isNotEmpty
        ? 'pas_${uid.trim()}'
        : (sameAccount ? _passageiro.id : 'pas_${DateTime.now().millisecondsSinceEpoch}');

    _firebaseUid = uid.trim();
    _loginConfirmado = true;
    _isWpAdmin = false;
    _adminSessionToken = '';
    _wpAdminLogin = '';
    _adminPanelUrl = '';
    _adminHandoffUrl = '';
    _modoTestePassageiro = false;

    _passageiro = OmniPassageiroModel(
      id: newId,
      nome: (sameAccount && nome.trim().isEmpty) ? _passageiro.nome : cleanNome,
      email: cleanEmail,
      telefone: telefone.trim().isNotEmpty ? telefone.trim() : (sameAccount ? _passageiro.telefone : ''),
      cpf: cpf.trim().isNotEmpty ? cpf.trim() : (sameAccount ? _passageiro.cpf : ''),
      fotoUrl: _passageiro.fotoUrl,
      nivelFidelidade: sameAccount ? nivelFidelidadeAtual.nome : 'OMNI Start',
      saldoPontos: sameAccount ? _passageiro.saldoPontos : 0,
      codigoIndicacao: _passageiro.codigoIndicacao,
      saldoCarteira: sameAccount ? _passageiro.saldoCarteira : 0.0,
      avaliacaoMedia: sameAccount ? _passageiro.avaliacaoMedia : 5.0,
    );

    await _salvarPassageiro();
    await _prefs?.setBool(_keyLoginConfirmado, true);
    await _prefs?.setBool(_keyIsWpAdmin, false);
    await _prefs?.setString(_keyFirebaseUid, _firebaseUid);
    await _prefs?.remove(_keyAdminToken);
    await _prefs?.remove(_keyWpLogin);
    await _prefs?.remove(_keyAdminPanelUrl);
    await _prefs?.remove(_keyAdminHandoffUrl);

    notifyListeners();
    unawaited(_sincronizarPerfilComSettingsSql());
    unawaited(iniciarServicosPosLogin());
  }

  /// Conclui login de Dono / Administrador WordPress e salva token assinado em cache (sem senha em texto claro)
  Future<void> concluirLoginWpAdmin({
    required String wpLogin,
    required String email,
    required String displayName,
    required String adminToken,
    required String panelUrl,
    required String handoffUrl,
  }) async {
    _loginConfirmado = true;
    _isWpAdmin = true;
    _adminSessionToken = adminToken;
    _wpAdminLogin = wpLogin;
    _adminPanelUrl = panelUrl;
    _adminHandoffUrl = handoffUrl;
    _modoTestePassageiro = false;

    final cleanNome = displayName.trim().isNotEmpty ? displayName.trim() : wpLogin;
    final cleanEmail = email.trim().isNotEmpty ? email.trim() : OmniRtdbConfig.ownerEmail;
    _passageiro = OmniPassageiroModel(
      id: _passageiro.id,
      nome: cleanNome,
      email: cleanEmail,
      telefone: _passageiro.telefone,
      cpf: _passageiro.cpf,
      fotoUrl: _passageiro.fotoUrl,
      nivelFidelidade: nivelFidelidadeAtual.nome,
      saldoPontos: _passageiro.saldoPontos,
      codigoIndicacao: _passageiro.codigoIndicacao,
      saldoCarteira: _passageiro.saldoCarteira,
      avaliacaoMedia: _passageiro.avaliacaoMedia,
    );

    await _salvarPassageiro();
    await _prefs?.setBool(_keyLoginConfirmado, true);
    await _prefs?.setBool(_keyIsWpAdmin, true);
    await _prefs?.setString(_keyAdminToken, adminToken);
    await _prefs?.setString(_keyWpLogin, wpLogin);
    await _prefs?.setString(_keyAdminPanelUrl, panelUrl);
    await _prefs?.setString(_keyAdminHandoffUrl, handoffUrl);

    notifyListeners();
    unawaited(_sincronizarPerfilComSettingsSql());
    unawaited(iniciarServicosPosLogin());
  }

  void alternarModoTestePassageiro(bool ativar) {
    _modoTestePassageiro = ativar;
    notifyListeners();
  }

  /// Atualiza e grava definitivamente em cache + MySQL todas as configurações e forma de pagamento padrão do passageiro
  Future<void> atualizarConfiguracoesPassageiro(OmniPassengerSettings novoSettings) async {
    _settings = novoSettings;
    await _prefs?.setString(_keyPassengerSettings, jsonEncode(_settings.toJson()));
    notifyListeners();
    unawaited(_sincronizarPerfilComSettingsSql());
  }

  Future<void> sairDaConta() async {
    _activeRideSub?.cancel();
    _chatSub?.cancel();
    _driverBehaviorSub?.cancel();
    _assignedDriverSub?.cancel();
    _assignedDriverListeningId = null;
    _driversSub?.cancel();
    _campanhasSub?.cancel();
    _corridaAtiva = null;
    _rebookPendente = null;
    _mensagensChat.clear();
    _chatPushIdsVistos.clear();
    unawaited(_limparEstadoCorridaAtivaLocal());
    _servicosPosLoginIniciados = false;
    _loginConfirmado = false;
    _isWpAdmin = false;
    _adminSessionToken = '';
    _wpAdminLogin = '';
    _adminPanelUrl = '';
    _adminHandoffUrl = '';
    _firebaseUid = '';
    _modoTestePassageiro = false;

    await _prefs?.setBool(_keyLoginConfirmado, false);
    await _prefs?.setBool(_keyIsWpAdmin, false);
    await _prefs?.remove(_keyAdminToken);
    await _prefs?.remove(_keyWpLogin);
    await _prefs?.remove(_keyAdminPanelUrl);
    await _prefs?.remove(_keyAdminHandoffUrl);
    await _prefs?.remove(_keyFirebaseUid);
    await OmniAuthService.signOutFirebase();
    notifyListeners();
  }

  Future<void> _sincronizarPerfilComSettingsSql() async {
    try {
      final profilePayload = <String, dynamic>{
        ..._passageiro.toJson(),
        'settings': _settings.toJson(),
      };
      await OmniBackendUniversal.executar(
        OmniBackendMethods.profileUpsert,
        args: {
          'passenger_id': _passageiro.id,
          'full_name': _passageiro.nome,
          'email': _passageiro.email,
          'phone': _passageiro.telefone,
          'cpf': _passageiro.cpf,
          'loyalty_tier': _passageiro.nivelFidelidade,
          'loyalty_points': _passageiro.saldoPontos,
          'wallet_balance': _passageiro.saldoCarteira,
          'profile_json': profilePayload,
        },
      );
    } catch (_) {}
  }

  void _iniciarEscutaCampanhasRtdb() {
    _campanhasSub?.cancel();
    _campanhasSub = OmniFirebaseService.escutarCampanhasPassageiro().listen((lista) {
      _campanhasRaw = lista;
      final agoraUtc = DateTime.now().toUtc();
      bool salvouVistos = false;

      for (final c in lista) {
        if (c.status != 'enviada' || !c.ehAtivaParaPassageiro || !c.aplicaNaCidade(_cidadeAtual)) {
          continue;
        }
        if (_campanhasNotificadasIds.contains(c.id)) continue;

        final dispDt = DateTime.tryParse(c.disparadaEm.trim())?.toUtc();
        final recemDisparada = dispDt == null ||
            (_sessionStartedAt != null && !dispDt.isBefore(_sessionStartedAt!)) ||
            agoraUtc.difference(dispDt).inHours <= 24;

        _campanhasNotificadasIds.add(c.id);
        salvouVistos = true;

        if (recemDisparada) {
          _adicionarNotificacao(
            titulo: c.titulo.isNotEmpty ? c.titulo : 'Nova Campanha OMNI',
            mensagem: c.mensagem,
            cupomAcao: c.codigoCupom.isNotEmpty ? c.codigoCupom : null,
          );
          unawaited(
            OmniPassengerNotificationService.exibirNotificacaoHeadsUp(
              titulo: c.titulo.isNotEmpty ? c.titulo : 'Promoção OMNI',
              mensagem: c.mensagem,
              cupomCodigo: c.codigoCupom,
              campaignId: c.id,
            ),
          );
        }
      }

      if (salvouVistos) {
        unawaited(
          _prefs?.setStringList(
            _keyCampanhasNotificadas,
            _campanhasNotificadasIds.toList(),
          ),
        );
      }
      notifyListeners();
    });
  }

  Future<void> _sincronizarDadosIniciaisSql() async {
    try {
      await OmniBackendUniversal.executar(OmniBackendMethods.bootstrapTables);
      unawaited(sincronizarChamadosSuporte());
      final sqlRows = await OmniSqlService.obterHistoricoCorridas(_passageiro.id);
      if (sqlRows.isEmpty) return;

      final existentesIds = _historicoCorridas.map((h) => h.id).toSet();
      bool adicionou = false;
      String? activeSqlTripId;
      Map<String, dynamic>? activeSqlTripJson;

      for (final row in sqlRows) {
        final tripId = (row['trip_id'] ?? '').toString();
        if (tripId.isEmpty) continue;

        Map<String, dynamic> tripJson = {};
        final rawJson = row['trip_json'];
        if (rawJson is String && rawJson.isNotEmpty) {
          try {
            final parsed = jsonDecode(rawJson);
            if (parsed is Map) tripJson = Map<String, dynamic>.from(parsed);
          } catch (_) {}
        }

        final statusStr = (row['status'] ?? tripJson['status'] ?? '').toString().toUpperCase();
        if (statusStr == OmniTripStatus.cancelled ||
            statusStr == 'CANCELLED_BY_PASSENGER' ||
            statusStr == 'CANCELLED_BY_DRIVER' ||
            statusStr == OmniTripStatus.declined) {
          continue;
        }

        if (OmniCorridaModel.ehStatusBrutoAtivo(statusStr)) {
          if (activeSqlTripId == null) {
            activeSqlTripId = tripId;
            activeSqlTripJson = {
              ...tripJson,
              'id': tripId,
              'trip_id': tripId,
              'passenger_id': _passageiro.id,
              'status': statusStr,
              if (row['created_at'] != null && tripJson['created_at'] == null)
                'created_at': row['created_at'],
              if (row['fare_amount'] != null && tripJson['estimated_fare'] == null)
                'estimated_fare': double.tryParse(row['fare_amount'].toString()) ?? 18.0,
            };
          }
          continue;
        }

        if (existentesIds.contains(tripId)) continue;

        final origMap = tripJson['origin'] ?? tripJson['origem'];
        final destMap = tripJson['destination'] ?? tripJson['destino'];
        final origAddr = origMap is Map ? (origMap['address'] ?? origMap['endereco'] ?? 'Origem').toString() : 'Origem';
        final destAddr = destMap is Map ? (destMap['address'] ?? destMap['endereco'] ?? 'Destino').toString() : 'Destino';
        final fare = double.tryParse((row['fare_amount'] ?? tripJson['estimated_fare'] ?? '0').toString()) ?? 0.0;
        final dist = (tripJson['distance_km'] as num?)?.toDouble() ??
            (tripJson['distancia_km'] as num?)?.toDouble() ??
            0.0;
        final cat = (tripJson['category'] ?? tripJson['categoria']?['nome'] ?? 'OMNI Pop').toString();

        final payMap = tripJson['payment_summary'] is Map
            ? Map<String, dynamic>.from(tripJson['payment_summary'])
            : <String, dynamic>{};
        final rawWaypoints = tripJson['waypoints'] ?? tripJson['paradas'];
        final sqlParadas = rawWaypoints is List
            ? rawWaypoints
                .map((w) => w is Map ? (w['address'] ?? w['endereco'] ?? '').toString() : '')
                .where((s) => s.isNotEmpty)
                .toList()
            : const <String>[];
        final sqlMethod = (payMap['method'] ?? tripJson['metodo_pagamento'] ?? 'pix').toString();
        final sqlProfile = (payMap['profile'] ?? tripJson['perfil_pagamento'] ?? 'pessoal').toString();
        final sqlCardSummary = (payMap['card_summary'] ?? tripJson['cartao_resumo'])?.toString();
        final sqlWalletDeducted = (payMap['wallet_deducted'] as num?)?.toDouble() ??
            (tripJson['valor_abatido_carteira'] as num?)?.toDouble() ??
            0.0;
        final sqlMethodCharged = (payMap['method_charged'] as num?)?.toDouble() ??
            math.max(0.0, fare - sqlWalletDeducted);
        final sqlPayStatus = (payMap['payment_status'] ?? tripJson['status_pagamento'] ?? 'aprovado').toString();
        final sqlDuration = (tripJson['eta_minutes'] as num?)?.toInt() ??
            (tripJson['tempo_minutos'] as num?)?.toInt() ??
            0;

        _historicoCorridas.add(
          OmniHistoricoCorrida(
            id: tripId,
            origem: origAddr,
            destino: destAddr,
            paradas: sqlParadas,
            categoriaNome: cat,
            valorTotal: fare,
            gorjeta: 0.0,
            distanciaKm: dist,
            tempoMinutos: sqlDuration,
            avaliacao: 5,
            pontosGanhos: math.max(10, fare.round()),
            concluidaEm: DateTime.tryParse((row['created_at'] ?? '').toString()) ?? DateTime.now(),
            metodoPagamento: sqlMethod,
            perfilPagamento: sqlProfile,
            cartaoResumo: sqlCardSummary,
            valorAbatidoCarteira: sqlWalletDeducted,
            valorCobradoMetodo: sqlMethodCharged,
            taxaParadas: sqlParadas.length * 1.50,
            statusPagamento: sqlPayStatus,
          ),
        );
        existentesIds.add(tripId);
        adicionou = true;
      }

      if (_corridaAtiva == null && activeSqlTripId != null && activeSqlTripJson != null) {
        final rtdbSnap = await OmniFirebaseService.obterSnapshotCorrida(activeSqlTripId);
        final merged = <String, dynamic>{
          ...activeSqlTripJson,
          if (rtdbSnap != null) ...rtdbSnap,
        };
        final recovered = OmniCorridaModel.fromJson(merged);
        if (OmniCorridaModel.ehStatusAtivo(recovered.status)) {
          _corridaAtiva = recovered;
          await _salvarEstadoCorridaAtivaLocal();
          _escutarCorridaAtivaRtdb(recovered.id);
          await _aplicarSnapshotCorridaRtdb(recovered.id, merged);
          notifyListeners();
        }
      }

      if (adicionou) {
        _historicoCorridas.sort((a, b) => b.concluidaEm.compareTo(a.concluidaEm));
        await _prefs?.setString(
          _keyHistorico,
          jsonEncode(_historicoCorridas.map((h) => h.toJson()).toList()),
        );
        notifyListeners();
      }
    } catch (_) {}
  }

  void _carregarDadosLocais() {
    final pStr = _prefs?.getString(_keyPassageiro);
    if (pStr != null) {
      try {
        _passageiro = OmniPassageiroModel.fromJson(jsonDecode(pStr) as Map<String, dynamic>);
      } catch (_) {}
    }

    _enderecoCasa = _prefs?.getString(_keyCasa) ?? '';
    _enderecoTrabalho = _prefs?.getString(_keyTrabalho) ?? '';

    final cStr = _prefs?.getString(_keyCartoes);
    if (cStr != null) {
      try {
        final list = jsonDecode(cStr) as List;
        _cartoesSalvos = list.map((e) => OmniCartaoSalvo.fromJson(Map<String, dynamic>.from(e))).toList();
      } catch (_) {}
    }

    final hStr = _prefs?.getString(_keyHistorico);
    if (hStr != null) {
      try {
        final list = jsonDecode(hStr) as List;
        _historicoCorridas = list
            .map((e) => OmniHistoricoCorrida.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {}
    }

    final rStr = _prefs?.getString(_keyRecentes);
    if (rStr != null) {
      try {
        final list = jsonDecode(rStr) as List;
        _destinosRecentes = list
            .map((e) => OmniDestinoRecente.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {}
    }

    final pIds = _prefs?.getStringList(_keyPacotes);
    if (pIds != null) {
      _pacotesAtivosIds = pIds.toSet();
    }

    final notifiedIds = _prefs?.getStringList(_keyCampanhasNotificadas);
    if (notifiedIds != null) {
      _campanhasNotificadasIds.addAll(notifiedIds);
    }

    _loginConfirmado = _prefs?.getBool(_keyLoginConfirmado) ?? false;
    _isWpAdmin = _prefs?.getBool(_keyIsWpAdmin) ?? false;
    _adminSessionToken = _prefs?.getString(_keyAdminToken) ?? '';
    _wpAdminLogin = _prefs?.getString(_keyWpLogin) ?? '';
    _adminPanelUrl = _prefs?.getString(_keyAdminPanelUrl) ?? '';
    _adminHandoffUrl = _prefs?.getString(_keyAdminHandoffUrl) ?? '';
    _firebaseUid = _prefs?.getString(_keyFirebaseUid) ?? '';

    final settingsStr = _prefs?.getString(_keyPassengerSettings);
    if (settingsStr != null) {
      try {
        _settings = OmniPassengerSettings.fromJson(
          Map<String, dynamic>.from(jsonDecode(settingsStr) as Map),
        );
      } catch (_) {}
    }

    final ticketsStr = _prefs?.getString(_keySuporteTickets);
    if (ticketsStr != null) {
      try {
        final list = jsonDecode(ticketsStr) as List;
        _chamadosSuporte = list
            .map((e) => OmniSupportTicket.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      } catch (_) {}
    }

    // Integridade da sessão WP Admin: exige token assinado em cache
    if (_isWpAdmin && _adminSessionToken.isEmpty) {
      _isWpAdmin = false;
      _loginConfirmado = false;
    }

    // Restaura corrida ativa e chat em cache imediatamente para tolerância a fechamento/queda
    final corridaStr = _prefs?.getString(_keyCorridaAtiva);
    if (corridaStr != null && corridaStr.isNotEmpty) {
      try {
        final rawCorrida = Map<String, dynamic>.from(jsonDecode(corridaStr) as Map);
        final restored = OmniCorridaModel.fromJson(rawCorrida);
        final jaNoHistorico = _historicoCorridas.any((h) => h.id == restored.id);
        final aguardandoAvaliacao =
            restored.status == OmniStatusCorrida.concluida && !jaNoHistorico;
        if (restored.id.isNotEmpty &&
            (OmniCorridaModel.ehStatusAtivo(restored.status) || aguardandoAvaliacao)) {
          _corridaAtiva = restored;
        } else {
          unawaited(_prefs?.remove(_keyCorridaAtiva));
          unawaited(_prefs?.remove(_keyChatAtivo));
        }
      } catch (_) {}
    }

    final chatStr = _prefs?.getString(_keyChatAtivo);
    if (_corridaAtiva != null && chatStr != null && chatStr.isNotEmpty) {
      try {
        final list = jsonDecode(chatStr) as List;
        _mensagensChat.clear();
        _chatPushIdsVistos.clear();
        for (final item in list) {
          if (item is! Map) continue;
          final m = Map<String, dynamic>.from(item);
          final id = m['id']?.toString();
          if (id != null && id.isNotEmpty) {
            _chatPushIdsVistos.add(id);
          }
          _mensagensChat.add(
            OmniMensagemChat(
              id: id,
              autor: (m['autor'] ?? 'motorista').toString(),
              texto: (m['texto'] ?? '').toString(),
              enviadaEm: DateTime.tryParse((m['enviada_em'] ?? '').toString()) ?? DateTime.now(),
              lida: m['lida'] == true,
            ),
          );
        }
      } catch (_) {}
    }
  }

  Future<void> _salvarPassageiro() async {
    await _prefs?.setString(_keyPassageiro, jsonEncode(_passageiro.toJson()));
  }

  Future<void> _salvarEstadoCorridaAtivaLocal() async {
    final corrida = _corridaAtiva;
    if (corrida == null) {
      await _limparEstadoCorridaAtivaLocal();
      return;
    }
    try {
      await _prefs?.setString(_keyCorridaAtiva, jsonEncode(corrida.toJson()));
      final chatPayload = _mensagensChat
          .map(
            (m) => <String, dynamic>{
              if (m.id != null) 'id': m.id,
              'autor': m.autor,
              'texto': m.texto,
              'enviada_em': m.enviadaEm.toIso8601String(),
              'lida': m.lida,
            },
          )
          .toList();
      await _prefs?.setString(_keyChatAtivo, jsonEncode(chatPayload));
    } catch (_) {}
  }

  Future<void> _limparEstadoCorridaAtivaLocal() async {
    await _prefs?.remove(_keyCorridaAtiva);
    await _prefs?.remove(_keyChatAtivo);
  }

  /// Captura real de localização em máxima precisão (bestForNavigation + Kalman 1D + 100% gratuito)
  Future<void> atualizarLocalizacaoGps({bool forceRefresh = false}) async {
    _gpsCarregando = true;
    _erroGps = null;
    notifyListeners();

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _gpsAtivo = false;
        _erroGps = 'Serviço de localização (GPS) desativado no aparelho.';
        _posicaoAtual = OmniCoordenada(
          lat: _posicaoAtual.lat,
          lng: _posicaoAtual.lng,
          endereco: 'Localização manual · Ative o GPS',
        );
      } else {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          _gpsAtivo = false;
          _erroGps = 'Permissão de GPS negada. Você pode digitar seu endereço de partida.';
          _posicaoAtual = OmniCoordenada(
            lat: _posicaoAtual.lat,
            lng: _posicaoAtual.lng,
            endereco: 'Digite seu endereço de partida',
          );
        } else {
          final posPrecisa = await OmniLocationService.capturarPosicaoFina(
            resolverEndereco: true,
            forceRefreshAddress: forceRefresh,
          );
          _gpsAtivo = true;
          _gpsPrecisaoMetros = posPrecisa.accuracyMeters;
          _precisaoReduzidaAlerta = posPrecisa.reducedAccuracyAlert;
          if (posPrecisa.cidade.isNotEmpty) {
            _cidadeAtual = posPrecisa.cidade;
          }
          final enderecoLegivel = posPrecisa.enderecoCompleto;
          _posicaoAtual = OmniCoordenada(
            lat: posPrecisa.lat,
            lng: posPrecisa.lng,
            endereco: (enderecoLegivel != null && enderecoLegivel.isNotEmpty)
                ? enderecoLegivel
                : 'GPS Atual (${posPrecisa.lat.toStringAsFixed(5)}, ${posPrecisa.lng.toStringAsFixed(5)})',
          );
          unawaited(
            OmniPassengerNotificationService.sincronizarTopicosPassageiro(
              passengerId: _passageiro.id,
              cidadeAtual: _cidadeAtual,
            ),
          );
        }
      }
    } catch (_) {
      _gpsAtivo = false;
      _erroGps = 'GPS indisponível neste ambiente. Digite seu endereço normalmente.';
      if (_posicaoAtual.endereco == 'Obtendo localização GPS...') {
        _posicaoAtual = OmniCoordenada(
          lat: _posicaoAtual.lat,
          lng: _posicaoAtual.lng,
          endereco: 'Localização atual (informe sua rua)',
        );
      }
    } finally {
      _gpsCarregando = false;
      notifyListeners();
    }
  }

  /// Ajuste fino do pino de partida no mapa com Debounce 800ms + deslocamento mínimo 10m
  void ajustarPinoOrigem(
    double deltaLat,
    double deltaLng, {
    void Function(OmniCoordenada novaPosicao)? onEnderecoResolvido,
  }) {
    final novaLat = _posicaoAtual.lat + deltaLat;
    final novaLng = _posicaoAtual.lng + deltaLng;
    _posicaoAtual = OmniCoordenada(
      lat: novaLat,
      lng: novaLng,
      endereco: _posicaoAtual.endereco,
    );
    notifyListeners();

    OmniLocationService.reverterComDebounce(novaLat, novaLng, (detalhado) {
      if (detalhado == null) return;
      _posicaoAtual = OmniCoordenada(
        lat: novaLat,
        lng: novaLng,
        endereco: detalhado.enderecoCompleto,
      );
      if (detalhado.cidade.isNotEmpty) {
        _cidadeAtual = detalhado.cidade;
      }
      notifyListeners();
      onEnderecoResolvido?.call(_posicaoAtual);
    });
  }

  /// Escuta motoristas reais no Firebase Realtime Database (`/drivers_online`)
  void _iniciarEscutaMotoristasRtdb() {
    _driversSub?.cancel();
    _driversSub = OmniFirebaseService.escutarMotoristasProximos().listen(
      (telemetriaList) {
        _rtdbConectado = true;
        _motoristasOnline = telemetriaList
            .where((t) => t.status != 'offline')
            .map((t) {
              final distKm = OmniMapasService.calcularDistanciaHaversine(
                _posicaoAtual,
                OmniCoordenada(lat: t.lat, lng: t.lng),
              );
              final etaMin = math.max(2, ((distKm / 25.0) * 60).round());
              return OmniMotoristaModel.fromTelemetria(t, distanciaMinutos: etaMin);
            })
            .toList();
        notifyListeners();
      },
      onError: (_) {
        _rtdbConectado = false;
        notifyListeners();
      },
    );
  }

  /// Calcula rota dinâmica utilizando as coordenadas reais selecionadas ou atuais
  OmniEstimativaRota calcularEstimativaDinamica({
    required String origemTexto,
    required String destinoTexto,
    List<String> paradasTextos = const [],
    OmniCoordenada? origemCoordenada,
    OmniCoordenada? destinoCoordenada,
    List<OmniCoordenada>? paradasCoordenadas,
  }) {
    final coordOrigem = origemCoordenada != null
        ? OmniCoordenada(
            lat: origemCoordenada.lat,
            lng: origemCoordenada.lng,
            endereco: origemTexto,
          )
        : OmniCoordenada(
            lat: _posicaoAtual.lat,
            lng: _posicaoAtual.lng,
            endereco: origemTexto,
          );

    final coordDestino = destinoCoordenada != null
        ? OmniCoordenada(
            lat: destinoCoordenada.lat,
            lng: destinoCoordenada.lng,
            endereco: destinoTexto,
          )
        : OmniCoordenada(
            lat: coordOrigem.lat,
            lng: coordOrigem.lng,
            endereco: destinoTexto,
          );

    final coordsParadas = <OmniCoordenada>[];
    for (int i = 0; i < paradasTextos.length; i++) {
      if (paradasCoordenadas != null && i < paradasCoordenadas.length) {
        coordsParadas.add(paradasCoordenadas[i]);
      }
    }

    return OmniMapasService.calcularRotaComParadas(
      origem: coordOrigem,
      destino: coordDestino,
      paradas: coordsParadas,
    );
  }

  /// Atualiza perfil real do passageiro (Local + MySQL `omni_passageiros`)
  Future<void> atualizarPerfil({
    required String nome,
    required String email,
    required String telefone,
    required String cpf,
  }) async {
    final cleanNome = nome.trim().isEmpty ? _passageiro.nome : nome.trim();
    final prefixo = cleanNome.split(' ').first.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    final codigo = prefixo.isEmpty
        ? _passageiro.codigoIndicacao
        : 'OMNI-$prefixo-${_passageiro.codigoIndicacao.split('-').last}';

    _passageiro = OmniPassageiroModel(
      id: _passageiro.id,
      nome: cleanNome,
      email: email.trim(),
      telefone: telefone.trim(),
      cpf: cpf.trim(),
      fotoUrl: _passageiro.fotoUrl,
      nivelFidelidade: nivelFidelidadeAtual.nome,
      saldoPontos: _passageiro.saldoPontos,
      codigoIndicacao: codigo,
      saldoCarteira: _passageiro.saldoCarteira,
      avaliacaoMedia: _passageiro.avaliacaoMedia,
    );
    await _salvarPassageiro();
    notifyListeners();
    unawaited(_sincronizarPerfilComSettingsSql());
  }

  /// Salva endereços reais de Casa ou Trabalho (Local + MySQL `omni_passageiro_favoritos`)
  Future<void> salvarEnderecoFavorito({required bool ehCasa, required String endereco}) async {
    final limpo = endereco.trim();
    if (limpo.isEmpty) return;

    if (ehCasa) {
      _enderecoCasa = limpo;
      await _prefs?.setString(_keyCasa, limpo);
    } else {
      _enderecoTrabalho = limpo;
      await _prefs?.setString(_keyTrabalho, limpo);
    }
    notifyListeners();

    final coord = await OmniMapasService.geocodificarEnderecoPorTexto(
      query: limpo,
      latReferencia: _posicaoAtual.lat,
      lngReferencia: _posicaoAtual.lng,
    );
    await OmniSqlService.salvarLocalFavorito(
      passageiroId: _passageiro.id,
      rotulo: ehCasa ? 'Casa' : 'Trabalho',
      endereco: coord?.endereco ?? limpo,
      lat: coord?.lat ?? _posicaoAtual.lat,
      lng: coord?.lng ?? _posicaoAtual.lng,
    );
  }

  /// Cadastra cartão real (armazena apenas bandeira e últimos 4 dígitos por segurança PCI)
  Future<OmniCartaoSalvo> adicionarCartao({
    required String numeroCompleto,
    required String titular,
  }) async {
    final digitos = numeroCompleto.replaceAll(RegExp(r'\D'), '');
    final ultimos4 = digitos.length >= 4 ? digitos.substring(digitos.length - 4) : digitos.padLeft(4, '0');
    String bandeira = 'Cartão';
    if (digitos.startsWith('4')) {
      bandeira = 'Visa';
    } else if (digitos.startsWith('5')) {
      bandeira = 'Mastercard';
    } else if (digitos.startsWith('6') || digitos.startsWith('50')) {
      bandeira = 'Elo';
    }

    final novo = OmniCartaoSalvo(
      id: 'card_${DateTime.now().millisecondsSinceEpoch}',
      bandeira: bandeira,
      ultimos4: ultimos4,
      titular: titular.trim().isEmpty ? _passageiro.nome : titular.trim(),
    );
    _cartoesSalvos.insert(0, novo);
    await _prefs?.setString(_keyCartoes, jsonEncode(_cartoesSalvos.map((c) => c.toJson()).toList()));
    notifyListeners();
    return novo;
  }

  Future<void> removerCartao(String cardId) async {
    _cartoesSalvos.removeWhere((c) => c.id == cardId);
    await _prefs?.setString(_keyCartoes, jsonEncode(_cartoesSalvos.map((c) => c.toJson()).toList()));
    if (_settings.cartaoPadraoId == cardId) {
      if (_cartoesSalvos.isNotEmpty) {
        _settings = _settings.copyWith(cartaoPadraoId: _cartoesSalvos.first.id);
      } else {
        _settings = _settings.copyWith(
          metodoPagamentoPadrao: _settings.metodoPagamentoPadrao == 'cartao' ? 'pix' : _settings.metodoPagamentoPadrao,
          clearCartaoPadrao: true,
        );
      }
      await _prefs?.setString(_keyPassengerSettings, jsonEncode(_settings.toJson()));
    }
    notifyListeners();
  }

  /// Adiciona crédito real à carteira OMNI Cash após confirmação Pix
  Future<void> creditarSaldoCarteira(double valor) async {
    _passageiro = OmniPassageiroModel(
      id: _passageiro.id,
      nome: _passageiro.nome,
      email: _passageiro.email,
      telefone: _passageiro.telefone,
      cpf: _passageiro.cpf,
      fotoUrl: _passageiro.fotoUrl,
      nivelFidelidade: nivelFidelidadeAtual.nome,
      saldoPontos: _passageiro.saldoPontos,
      codigoIndicacao: _passageiro.codigoIndicacao,
      saldoCarteira: double.parse((_passageiro.saldoCarteira + valor).toStringAsFixed(2)),
      avaliacaoMedia: _passageiro.avaliacaoMedia,
    );
    await _salvarPassageiro();
    _adicionarNotificacao(
      titulo: 'Recarga OMNI Cash confirmada',
      mensagem: 'R\$ ${valor.toStringAsFixed(2)} adicionados ao seu saldo disponível.',
    );
    notifyListeners();
  }

  /// Ativa pacote de viagens após confirmação Pix
  Future<void> ativarPacote(OmniPacoteModel pacote) async {
    _pacotesAtivosIds.add(pacote.id);
    await _prefs?.setStringList(_keyPacotes, _pacotesAtivosIds.toList());
    _adicionarNotificacao(
      titulo: '${pacote.titulo} ativado!',
      mensagem: '${pacote.totalViagens} viagens com ${pacote.porcentagemDesconto}% OFF válidas por ${pacote.validadeDias} dias.',
    );
    notifyListeners();
  }

  /// Registra um destino recente real pesquisado ou utilizado
  Future<void> registrarDestinoRecente(String endereco, double distanciaKm) async {
    final limpo = endereco.trim();
    if (limpo.isEmpty) return;
    _destinosRecentes.removeWhere((d) => d.titulo.toLowerCase() == limpo.toLowerCase());
    _destinosRecentes.insert(
      0,
      OmniDestinoRecente(
        titulo: limpo,
        subtitulo: 'Distância estimada: ${distanciaKm.toStringAsFixed(1)} km',
        distanciaKm: distanciaKm,
        precoAbaixoNormal: distanciaKm < 8.0,
      ),
    );
    if (_destinosRecentes.length > 8) {
      _destinosRecentes = _destinosRecentes.sublist(0, 8);
    }
    await _prefs?.setString(_keyRecentes, jsonEncode(_destinosRecentes.map((r) => r.toJson()).toList()));
    notifyListeners();
  }

  String _normalizarCodigoCategoria(String rawId) {
    final c = rawId.toLowerCase();
    if (c.contains('black')) return 'BLACK';
    if (c.contains('confort') || c.contains('comfort')) return 'COMFORT';
    if (c.contains('moto')) return 'MOTO';
    if (c.contains('envio') || c.contains('delivery')) return 'DELIVERY';
    return 'POP';
  }

  /// Inicia corrida 100% real: geocodifica endereços ausentes, calcula rota OSRM real,
  /// grava em SQL + `/trips/{trip_id}` + `/dispatch_queue/{driver_id}/{trip_id}` e escuta motorista real no RTDB.
  Future<OmniCorridaModel> iniciarCorrida({
    required String origemEndereco,
    required String destinoEndereco,
    required List<String> paradas,
    OmniCoordenada? origemCoordenada,
    OmniCoordenada? destinoCoordenada,
    List<OmniCoordenada>? paradasCoordenadas,
    required OmniCategoriaModel categoria,
    required double valorFinal,
    required String metodoPagamento,
    required String perfilPagamento,
    required bool usarSaldoCarteira,
    String? cupomAplicado,
    double descontoPercentual = 0.0,
    double descontoValorFixo = 0.0,
    required OmniPreferenciasViagem preferencias,
    OmniAgendamentoCorrida? agendamento,
    OmniPassageiroTerceiro? passageiroTerceiro,
    required double distanciaKm,
    required int tempoMinutos,
    String routeProvider = 'haversine_viario',
    OmniPixResumo? pixCobranca,
    String? cartaoId,
    String? cartaoResumo,
  }) async {
    final otpSeguro = (1000 + math.Random.secure().nextInt(9000)).toString();
    final rideId = 'rid_omni_${DateTime.now().millisecondsSinceEpoch}';

    OmniCoordenada coordOrigem = origemCoordenada != null
        ? OmniCoordenada(
            lat: origemCoordenada.lat,
            lng: origemCoordenada.lng,
            endereco: origemEndereco,
          )
        : (await OmniMapasService.geocodificarEnderecoPorTexto(
              query: origemEndereco,
              latReferencia: _posicaoAtual.lat,
              lngReferencia: _posicaoAtual.lng,
            ) ??
            OmniCoordenada(
              lat: _posicaoAtual.lat,
              lng: _posicaoAtual.lng,
              endereco: origemEndereco,
            ));

    OmniCoordenada coordDestino = destinoCoordenada != null
        ? OmniCoordenada(
            lat: destinoCoordenada.lat,
            lng: destinoCoordenada.lng,
            endereco: destinoEndereco,
          )
        : (await OmniMapasService.geocodificarEnderecoPorTexto(
              query: destinoEndereco,
              latReferencia: coordOrigem.lat,
              lngReferencia: coordOrigem.lng,
            ) ??
            OmniCoordenada(
              lat: coordOrigem.lat,
              lng: coordOrigem.lng,
              endereco: destinoEndereco,
            ));

    final coordsParadas = <OmniCoordenada>[];
    for (int i = 0; i < paradas.length; i++) {
      final pText = paradas[i].trim();
      if (pText.isEmpty) continue;
      if (paradasCoordenadas != null && i < paradasCoordenadas.length) {
        coordsParadas.add(
          OmniCoordenada(
            lat: paradasCoordenadas[i].lat,
            lng: paradasCoordenadas[i].lng,
            endereco: pText,
          ),
        );
      } else {
        final geoParada = await OmniMapasService.geocodificarEnderecoPorTexto(
          query: pText,
          latReferencia: coordOrigem.lat,
          lngReferencia: coordOrigem.lng,
        );
        coordsParadas.add(
          geoParada ?? OmniCoordenada(lat: coordOrigem.lat, lng: coordOrigem.lng, endereco: pText),
        );
      }
    }

    // Recalcula rota OSRM caso destino tenha acabado de ser geocodificado
    double kmEfetivo = distanciaKm;
    int minEfetivo = tempoMinutos;
    double valorEfetivo = valorFinal;
    String providerEfetivo = routeProvider;

    if (destinoCoordenada == null &&
        (coordDestino.lat != coordOrigem.lat || coordDestino.lng != coordOrigem.lng)) {
      final rotaReal = await OmniMapasService.calcularRotaRealComParadas(
        origem: coordOrigem,
        destino: coordDestino,
        paradas: coordsParadas,
      );
      kmEfetivo = rotaReal.distanciaKm;
      minEfetivo = rotaReal.duracaoMinutos;
      providerEfetivo = rotaReal.routeProvider;
      valorEfetivo = categoria.calcularValorEstimado(
        km: kmEfetivo,
        minutos: minEfetivo,
        paradasCount: coordsParadas.length,
        descontoPercentual: descontoPercentual,
        descontoValorFixo: descontoValorFixo,
      );
    }

    // Resolve resumo do cartão quando pagamento é por cartão
    String? resolvedCartaoId = cartaoId;
    String? resolvedCartaoResumo = cartaoResumo;
    if (metodoPagamento == 'cartao' &&
        (resolvedCartaoResumo == null || resolvedCartaoResumo.isEmpty) &&
        _cartoesSalvos.isNotEmpty) {
      OmniCartaoSalvo? match;
      if (resolvedCartaoId != null && resolvedCartaoId.isNotEmpty) {
        for (final c in _cartoesSalvos) {
          if (c.id == resolvedCartaoId) {
            match = c;
            break;
          }
        }
      }
      if (match == null && _settings.cartaoPadraoId != null && _settings.cartaoPadraoId!.isNotEmpty) {
        for (final c in _cartoesSalvos) {
          if (c.id == _settings.cartaoPadraoId) {
            match = c;
            break;
          }
        }
      }
      match ??= _cartoesSalvos.first;
      resolvedCartaoId = match.id;
      resolvedCartaoResumo = '${match.bandeira} •••• ${match.ultimos4}';
    }

    // Calcula acerto unificado: abatimento OMNI Cash + saldo restante no método
    final double abatidoCarteira = (usarSaldoCarteira && _passageiro.saldoCarteira > 0)
        ? double.parse(math.min(_passageiro.saldoCarteira, valorEfetivo).toStringAsFixed(2))
        : 0.0;
    final double valorCobradoMetodo =
        double.parse(math.max(0.0, valorEfetivo - abatidoCarteira).toStringAsFixed(2));
    String statusPagamento;
    if (valorCobradoMetodo == 0.0 && abatidoCarteira > 0) {
      statusPagamento = 'aprovado';
    } else if (metodoPagamento == 'pix') {
      statusPagamento =
          (pixCobranca != null && pixCobranca.status == 'aprovado') ? 'aprovado' : 'pendente';
    } else if (metodoPagamento == 'cartao') {
      statusPagamento = 'aprovado';
    } else {
      statusPagamento = 'acerto_motorista';
    }

    final novaCorrida = OmniCorridaModel(
      id: rideId,
      passageiroId: _passageiro.id,
      origem: coordOrigem,
      destino: coordDestino,
      paradas: coordsParadas,
      categoria: categoria,
      valorEstimado: valorEfetivo,
      metodoPagamento: metodoPagamento,
      perfilPagamento: perfilPagamento,
      usarSaldoCarteira: usarSaldoCarteira,
      cupomAplicado: cupomAplicado,
      descontoPercentual: descontoPercentual,
      descontoValorFixo: descontoValorFixo,
      preferencias: preferencias,
      agendamento: agendamento,
      passageiroTerceiro: passageiroTerceiro,
      status: OmniStatusCorrida.buscandoMotorista,
      otpEmbarque: otpSeguro,
      distanciaKm: kmEfetivo,
      tempoMinutos: minEfetivo,
      criadoEm: DateTime.now(),
      pixCobranca: pixCobranca,
      cartaoId: resolvedCartaoId,
      cartaoResumo: resolvedCartaoResumo,
      valorAbatidoCarteira: abatidoCarteira,
      valorCobradoMetodo: valorCobradoMetodo,
      statusPagamento: statusPagamento,
    );

    _corridaAtiva = novaCorrida;
    _mensagensChat.clear();
    _chatPushIdsVistos.clear();
    unawaited(_salvarEstadoCorridaAtivaLocal());
    notifyListeners();

    unawaited(registrarDestinoRecente(destinoEndereco, kmEfetivo));

    // Debita saldo da carteira caso o usuário tenha ativado OMNI Cash
    if (abatidoCarteira > 0) {
      _passageiro = OmniPassageiroModel(
        id: _passageiro.id,
        nome: _passageiro.nome,
        email: _passageiro.email,
        telefone: _passageiro.telefone,
        cpf: _passageiro.cpf,
        fotoUrl: _passageiro.fotoUrl,
        nivelFidelidade: nivelFidelidadeAtual.nome,
        saldoPontos: _passageiro.saldoPontos,
        codigoIndicacao: _passageiro.codigoIndicacao,
        saldoCarteira: double.parse((_passageiro.saldoCarteira - abatidoCarteira).toStringAsFixed(2)),
        avaliacaoMedia: _passageiro.avaliacaoMedia,
      );
      unawaited(_salvarPassageiro());
      notifyListeners();
    }

    final catCode = _normalizarCodigoCategoria(categoria.id);
    final tripType = categoria.ehEnvio ? 'DELIVERY' : 'PASSENGER';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cleanPhone = _passageiro.telefone.replaceAll(RegExp(r'\D'), '');
    final phoneMasked = cleanPhone.length >= 4
        ? '(**) ****-${cleanPhone.substring(cleanPhone.length - 4)}'
        : '';
    final passengerFcmToken = OmniPassengerNotificationService.currentFcmToken;

    final tripPayload = <String, dynamic>{
      ...novaCorrida.toJson(),
      OmniRtdbFields.tripId: rideId,
      OmniRtdbFields.status: OmniTripStatus.searching,
      OmniRtdbFields.state: OmniTripStatus.searching,
      OmniRtdbFields.passengerId: _passageiro.id,
      OmniRtdbFields.passengerName: _passageiro.nome,
      OmniRtdbFields.passengerRating: _passageiro.avaliacaoMedia,
      if (phoneMasked.isNotEmpty) OmniRtdbFields.passengerPhoneMasked: phoneMasked,
      if (passengerFcmToken != null && passengerFcmToken.isNotEmpty)
        'passenger_fcm_token': passengerFcmToken,
      'passenger_channel_id': 'omni_passenger_campaigns_high',
      'payment_method': metodoPagamento,
      OmniRtdbFields.tripType: tripType,
      OmniRtdbFields.category: catCode,
      OmniRtdbFields.estimatedFare: valorEfetivo,
      OmniRtdbFields.distanceKm: kmEfetivo,
      OmniRtdbFields.etaMinutes: minEfetivo,
      OmniRtdbFields.otpCode: novaCorrida.otpEmbarque,
      OmniRtdbFields.origin: {
        OmniRtdbFields.address: origemEndereco,
        OmniRtdbFields.lat: novaCorrida.origem.lat,
        OmniRtdbFields.lng: novaCorrida.origem.lng,
      },
      OmniRtdbFields.destination: {
        OmniRtdbFields.address: destinoEndereco,
        OmniRtdbFields.lat: novaCorrida.destino.lat,
        OmniRtdbFields.lng: novaCorrida.destino.lng,
      },
      if (coordsParadas.isNotEmpty)
        OmniRtdbFields.waypoints: coordsParadas
            .map((p) => {
                  OmniRtdbFields.address: p.endereco ?? '',
                  OmniRtdbFields.lat: p.lat,
                  OmniRtdbFields.lng: p.lng,
                })
            .toList(),
      'payment_summary': {
        'method': metodoPagamento,
        'profile': perfilPagamento,
        if (resolvedCartaoId != null) 'card_id': resolvedCartaoId,
        if (resolvedCartaoResumo != null) 'card_summary': resolvedCartaoResumo,
        'wallet_deducted': abatidoCarteira,
        'method_charged': valorCobradoMetodo,
        'payment_status': statusPagamento,
        if (pixCobranca != null) 'pix_tx_id': pixCobranca.idTransacao,
      },
      OmniRtdbFields.routeProvider: providerEfetivo,
      OmniRtdbFields.createdAt: nowIso,
    };

    final offerPayload = <String, dynamic>{
      OmniRtdbFields.tripId: rideId,
      OmniRtdbFields.status: OmniTripStatus.dispatching,
      OmniRtdbFields.passengerId: _passageiro.id,
      OmniRtdbFields.passengerName: _passageiro.nome,
      OmniRtdbFields.passengerRating: _passageiro.avaliacaoMedia,
      if (phoneMasked.isNotEmpty) OmniRtdbFields.passengerPhoneMasked: phoneMasked,
      if (passengerFcmToken != null && passengerFcmToken.isNotEmpty)
        'passenger_fcm_token': passengerFcmToken,
      'payment_method': metodoPagamento,
      OmniRtdbFields.tripType: tripType,
      OmniRtdbFields.category: catCode,
      OmniRtdbFields.estimatedFare: valorEfetivo,
      OmniRtdbFields.distanceKm: kmEfetivo,
      OmniRtdbFields.etaMinutes: minEfetivo,
      OmniRtdbFields.otpCode: novaCorrida.otpEmbarque,
      OmniRtdbFields.origin: tripPayload[OmniRtdbFields.origin],
      OmniRtdbFields.destination: tripPayload[OmniRtdbFields.destination],
      if (coordsParadas.isNotEmpty) OmniRtdbFields.waypoints: tripPayload[OmniRtdbFields.waypoints],
      OmniRtdbFields.routeProvider: providerEfetivo,
      OmniRtdbFields.createdAt: nowIso,
      OmniRtdbFields.expiresAt: nowMs + 30000,
    };

    // 1. Grava `/trips/{trip_id}` E despacha em paralelo para todos os motoristas online sem aguardar HTTP/PHP
    final bool dispatchedLocally = _motoristasOnline.isNotEmpty;
    final rtdbTasks = <Future<void>>[
      OmniFirebaseService.registrarDadosCorridaRtdb(rideId, tripPayload),
      for (final drv in _motoristasOnline)
        OmniFirebaseService.enviarOfertaDespacho(
          driverId: drv.id,
          tripId: rideId,
          offerPayload: offerPayload,
        ),
    ];

    // 2. Inicia escuta em tempo real de `/trips/{trip_id}` e `/trips/{trip_id}/chat` imediatamente
    _escutarCorridaAtivaRtdb(rideId);
    unawaited(Future.wait(rtdbTasks));
    unawaited(_salvarEstadoCorridaAtivaLocal());

    // 3. Despacha para o Backend PHP (SQL + FCM Push) de forma não bloqueante para zero lag no passageiro
    unawaited(
      OmniBackendUniversal.executar(
        OmniBackendMethods.tripRequest,
        args: {
          'trip': {
            ...tripPayload,
            'rtdb_already_dispatched': dispatchedLocally,
          },
        },
        chaveIdempotencia: rideId,
      ).then((resp) {
        if (_corridaAtiva?.id != rideId) return;
        if (resp.sucesso && resp.dados is Map && resp.dados['motorista'] is Map) {
          final drv = OmniMotoristaModel.fromJson(Map<String, dynamic>.from(resp.dados['motorista']));
          _corridaAtiva = _corridaAtiva?.copyWith(
            motorista: drv,
            status: OmniStatusCorrida.aceita,
          );
          _escutarComportamentoEDriverAtivo(rideId, drv.id);
          unawaited(_salvarEstadoCorridaAtivaLocal());
          notifyListeners();
        }
      }),
    );

    return _corridaAtiva ?? novaCorrida;
  }

  OmniStatusCorrida? _mapearStatusCanonicoRtdb(String raw) {
    switch (raw.toUpperCase()) {
      case OmniTripStatus.searching:
      case OmniTripStatus.searchingDriver:
      case OmniTripStatus.dispatching:
        return OmniStatusCorrida.buscandoMotorista;
      case OmniTripStatus.accepted:
        return OmniStatusCorrida.aceita;
      case OmniTripStatus.driverEnRoute:
        return OmniStatusCorrida.aCaminhoEmbarque;
      case OmniTripStatus.driverArrived:
      case OmniTripStatus.boardingConfirmed:
        return OmniStatusCorrida.aguardandoPassageiro;
      case OmniTripStatus.inProgress:
      case OmniTripStatus.tripInProgress:
        return OmniStatusCorrida.emAndamento;
      case OmniTripStatus.completed:
        return OmniStatusCorrida.concluida;
      case OmniTripStatus.cancelled:
      case OmniTripStatus.cancelledByPassenger:
        return OmniStatusCorrida.canceladaPassageiro;
      case OmniTripStatus.cancelledByDriver:
      case OmniTripStatus.declined:
        return OmniStatusCorrida.canceladaMotorista;
      default:
        final match = OmniStatusCorrida.values.where((s) => s.name == raw);
        return match.isNotEmpty ? match.first : null;
    }
  }

  Future<void> _enriquecerMotoristaCorridaAsync(
    String rideId,
    String drvId, {
    required bool fetchTelemetry,
  }) async {
    try {
      final results = await Future.wait<dynamic>([
        fetchTelemetry
            ? OmniFirebaseService.obterTelemetriaMotorista(drvId)
            : Future<OmniMotoristaTelemetria?>.value(null),
        OmniSqlService.obterDadosPublicosMotorista(drvId),
      ]);
      if (_corridaAtiva?.id != rideId || _corridaAtiva?.motorista?.id != drvId) return;

      final telemetria = results[0] as OmniMotoristaTelemetria?;
      final infoSql = results[1] as Map<String, dynamic>?;
      final d = infoSql?['driver'] is Map
          ? Map<String, dynamic>.from(infoSql!['driver'])
          : const <String, dynamic>{};
      final v = infoSql?['vehicle'] is Map
          ? Map<String, dynamic>.from(infoSql!['vehicle'])
          : const <String, dynamic>{};

      final atual = _corridaAtiva!;
      final m = atual.motorista!;
      final sqlNome = (d['full_name'] ?? d['name'] ?? '').toString().trim();
      final sqlFoto = (d['photo_url'] ?? '').toString().trim();
      final sqlTel = (d['phone'] ?? d['phone_masked'] ?? '').toString().trim();
      final sqlModelo = '${v['brand'] ?? ''} ${v['model'] ?? ''}'.trim();
      final sqlPlaca = (v['plate'] ?? '').toString().trim();
      final sqlCor = (v['color'] ?? '').toString().trim();

      final novoNome = sqlNome.isNotEmpty
          ? sqlNome
          : ((m.nome == 'Motorista OMNI' && (telemetria?.nome.isNotEmpty ?? false))
              ? telemetria!.nome
              : m.nome);
      final novaFoto = sqlFoto.isNotEmpty ? sqlFoto : m.fotoUrl;
      final novoTel = sqlTel.isNotEmpty ? sqlTel : m.telefone;
      final novoModelo = sqlModelo.isNotEmpty
          ? sqlModelo
          : ((m.modeloVeiculo == 'Veículo OMNI' && (telemetria?.modeloVeiculo.isNotEmpty ?? false))
              ? telemetria!.modeloVeiculo
              : m.modeloVeiculo);
      final novaPlaca = sqlPlaca.isNotEmpty
          ? sqlPlaca
          : ((m.placaVeiculo == '---' && (telemetria?.placa.isNotEmpty ?? false))
              ? telemetria!.placa
              : m.placaVeiculo);
      final novaCor = sqlCor.isNotEmpty ? sqlCor : m.corVeiculo;

      if (novoNome != m.nome ||
          novaFoto != m.fotoUrl ||
          novoTel != m.telefone ||
          novoModelo != m.modeloVeiculo ||
          novaPlaca != m.placaVeiculo ||
          novaCor != m.corVeiculo) {
        _corridaAtiva = atual.copyWith(
          motorista: OmniMotoristaModel(
            id: m.id,
            nome: novoNome,
            fotoUrl: novaFoto,
            telefone: novoTel,
            avaliacao: m.avaliacao,
            totalViagens: m.totalViagens,
            modeloVeiculo: novoModelo,
            corVeiculo: novaCor,
            placaVeiculo: novaPlaca,
            categoria: m.categoria,
            lat: m.lat,
            lng: m.lng,
            distanciaMinutos: m.distanciaMinutos,
          ),
        );
        unawaited(_salvarEstadoCorridaAtivaLocal());
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> _snappearGpsMotoristaOsrmAsync(
    String rideId,
    double rawLat,
    double rawLng,
    double? bearing,
    int seq,
  ) async {
    try {
      final snapped = await OmniLocationService.alinharViaOsrmNearest(
        rawLat,
        rawLng,
        headingDeg: bearing,
      );
      if (seq != _gpsSnapSeq || _corridaAtiva?.id != rideId || _corridaAtiva?.motorista == null) {
        return;
      }
      final m = _corridaAtiva!.motorista!;
      if ((snapped.lat - m.lat).abs() < 0.00001 && (snapped.lng - m.lng).abs() < 0.00001) {
        return;
      }
      final distPickup = OmniMapasService.calcularDistanciaHaversine(
        _corridaAtiva!.origem,
        OmniCoordenada(lat: snapped.lat, lng: snapped.lng),
      );
      final etaPickup = math.max(1, ((distPickup / 25.0) * 60).round());
      _corridaAtiva = _corridaAtiva!.copyWith(
        motorista: OmniMotoristaModel(
          id: m.id,
          nome: m.nome,
          fotoUrl: m.fotoUrl,
          telefone: m.telefone,
          avaliacao: m.avaliacao,
          totalViagens: m.totalViagens,
          modeloVeiculo: m.modeloVeiculo,
          corVeiculo: m.corVeiculo,
          placaVeiculo: m.placaVeiculo,
          categoria: m.categoria,
          lat: snapped.lat,
          lng: snapped.lng,
          distanciaMinutos: etaPickup,
        ),
      );
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _aplicarSnapshotCorridaRtdb(String rideId, Map<String, dynamic>? dados) async {
    if (dados == null || _corridaAtiva?.id != rideId) return;

    bool mudou = false;

    // 1. Atualiza status canônico (`/trips/{trip_id}/status`) com atribuição precisa de cancelled_by
    final statusStr = dados[OmniRtdbFields.status]?.toString();
    if (statusStr != null) {
      var mapped = _mapearStatusCanonicoRtdb(statusStr);
      final cancelledBy =
          (dados[OmniRtdbFields.cancelledBy] ?? '').toString().trim().toLowerCase();
      if (mapped == OmniStatusCorrida.canceladaPassageiro &&
          statusStr.trim().toUpperCase() == OmniTripStatus.cancelled &&
          (cancelledBy == 'driver' || cancelledBy == 'motorista' || cancelledBy == 'admin')) {
        mapped = OmniStatusCorrida.canceladaMotorista;
      }
      if (mapped == OmniStatusCorrida.canceladaPassageiro ||
          mapped == OmniStatusCorrida.canceladaMotorista) {
        _activeRideSub?.cancel();
        _chatSub?.cancel();
        _driverBehaviorSub?.cancel();
        _assignedDriverSub?.cancel();
        _assignedDriverListeningId = null;
        _corridaAtiva = null;
        _mensagensChat.clear();
        _chatPushIdsVistos.clear();
        await _limparEstadoCorridaAtivaLocal();
        _adicionarNotificacao(
          titulo: cancelledBy == 'admin'
              ? 'Corrida encerrada pela administração'
              : (mapped == OmniStatusCorrida.canceladaMotorista
                  ? 'Corrida cancelada pelo motorista'
                  : 'Corrida cancelada'),
          mensagem: 'Sua solicitação foi encerrada. Você pode pedir um novo veículo quando desejar.',
        );
        notifyListeners();
        return;
      }

      if (mapped != null && mapped != _corridaAtiva!.status) {
        final agora = DateTime.now();
        DateTime? aceiteTs;
        DateTime? esperaTs;
        if ((mapped == OmniStatusCorrida.aceita || mapped == OmniStatusCorrida.aCaminhoEmbarque) &&
            _corridaAtiva!.motoristaAceitouEm == null) {
          aceiteTs = agora;
        }
        if (mapped == OmniStatusCorrida.aguardandoPassageiro && _corridaAtiva!.aguardandoDesde == null) {
          esperaTs = agora;
        }
        _corridaAtiva = _corridaAtiva!.copyWith(
          status: mapped,
          motoristaAceitouEm: aceiteTs,
          aguardandoDesde: esperaTs,
        );
        mudou = true;
        if (mapped == OmniStatusCorrida.aguardandoPassageiro) {
          final otpAtual = _corridaAtiva!.otpEmbarque;
          final nomeDrv = _corridaAtiva!.motorista?.nome ?? 'Motorista';
          _adicionarNotificacao(
            titulo: 'Motorista chegou ao embarque',
            mensagem: 'Informe seu OTP $otpAtual ao entrar no veículo.',
          );
          unawaited(
            OmniPassengerNotificationService.exibirNotificacaoHeadsUp(
              titulo: 'Seu motorista chegou ao embarque!',
              mensagem: '$nomeDrv aguarda no local · OTP: $otpAtual',
              campaignId: 'driver_arrived_$rideId',
              force: true,
            ),
          );
        }
      }
    }

    // 2. Vincula motorista imediatamente pelo snapshot RTDB sem bloquear em SQL/HTTP
    final rtdbDriverMap = dados['driver'] is Map
        ? Map<String, dynamic>.from(dados['driver'] as Map)
        : <String, dynamic>{};
    final rtdbVehicleMap = dados['vehicle'] is Map
        ? Map<String, dynamic>.from(dados['vehicle'] as Map)
        : (rtdbDriverMap['vehicle'] is Map
            ? Map<String, dynamic>.from(rtdbDriverMap['vehicle'] as Map)
            : <String, dynamic>{});
    final drvId = (dados[OmniRtdbFields.driverId] ??
            dados['motorista_id'] ??
            rtdbDriverMap['driver_id'] ??
            rtdbDriverMap['id'] ??
            '')
        .toString()
        .trim();

    if (drvId.isNotEmpty && _corridaAtiva?.motorista?.id != drvId) {
      final onlineMatch = _motoristasOnline.where((m) => m.id == drvId).toList();
      final fallbackOnline = onlineMatch.isNotEmpty ? onlineMatch.first : null;
      final nomeMotorista = (rtdbDriverMap['full_name'] ??
              rtdbDriverMap['name'] ??
              dados['driver_name'] ??
              fallbackOnline?.nome ??
              'Motorista OMNI')
          .toString();
      final modeloRtdb = '${rtdbVehicleMap['brand'] ?? ''} ${rtdbVehicleMap['model'] ?? ''}'.trim();
      final modelo = modeloRtdb.isNotEmpty
          ? modeloRtdb
          : (dados['vehicle_model'] ??
                  rtdbDriverMap['vehicle_model'] ??
                  fallbackOnline?.modeloVeiculo ??
                  'Veículo OMNI')
              .toString();
      final placa = (rtdbVehicleMap['plate'] ??
              dados['plate'] ??
              fallbackOnline?.placaVeiculo ??
              '---')
          .toString();
      final telefone = (rtdbDriverMap['phone'] ??
              rtdbDriverMap[OmniRtdbFields.phoneMasked] ??
              dados['driver_phone'] ??
              dados['driver_phone_masked'] ??
              fallbackOnline?.telefone ??
              '')
          .toString();
      final drvLocInit = dados[OmniRtdbFields.driverLocation] is Map
          ? Map<String, dynamic>.from(dados[OmniRtdbFields.driverLocation] as Map)
          : const <String, dynamic>{};
      final drvLat = (drvLocInit[OmniRtdbFields.lat] as num?)?.toDouble() ??
          (rtdbDriverMap['lat'] as num?)?.toDouble() ??
          fallbackOnline?.lat ??
          _posicaoAtual.lat;
      final drvLng = (drvLocInit[OmniRtdbFields.lng] as num?)?.toDouble() ??
          (rtdbDriverMap['lng'] as num?)?.toDouble() ??
          fallbackOnline?.lng ??
          _posicaoAtual.lng;

      final distPickup = OmniMapasService.calcularDistanciaHaversine(
        _posicaoAtual,
        OmniCoordenada(lat: drvLat, lng: drvLng),
      );
      final etaPickup = math.max(1, ((distPickup / 25.0) * 60).round());

      final drvModel = OmniMotoristaModel(
        id: drvId,
        nome: nomeMotorista,
        fotoUrl: (rtdbDriverMap['photo_url'] ?? '').toString(),
        telefone: telefone,
        avaliacao: (rtdbDriverMap['rating'] as num?)?.toDouble() ??
            fallbackOnline?.avaliacao ??
            4.95,
        totalViagens: (rtdbDriverMap['total_trips'] as num?)?.toInt() ??
            fallbackOnline?.totalViagens ??
            120,
        modeloVeiculo: modelo,
        corVeiculo: (rtdbVehicleMap['color'] ?? fallbackOnline?.corVeiculo ?? 'Preto').toString(),
        placaVeiculo: placa,
        categoria: (rtdbVehicleMap['category'] ?? _corridaAtiva!.categoria.id).toString(),
        lat: drvLat,
        lng: drvLng,
        distanciaMinutos: etaPickup,
      );

      _corridaAtiva = _corridaAtiva!.copyWith(
        motoristaId: drvId,
        motorista: drvModel,
        motoristaAceitouEm: _corridaAtiva!.motoristaAceitouEm ?? DateTime.now(),
        motoristaPosicaoAceite: _corridaAtiva!.motoristaPosicaoAceite ??
            ((drvLocInit['lat'] != null ||
                    rtdbDriverMap['lat'] != null ||
                    fallbackOnline != null)
                ? OmniCoordenada(lat: drvLat, lng: drvLng)
                : null),
        status: _corridaAtiva!.status == OmniStatusCorrida.buscandoMotorista
            ? OmniStatusCorrida.aceita
            : _corridaAtiva!.status,
      );
      mudou = true;
      unawaited(
        _enriquecerMotoristaCorridaAsync(
          rideId,
          drvId,
          fetchTelemetry: fallbackOnline == null,
        ),
      );
    }

    // 2b. Sincroniza corrida encadeada e comportamento em tempo real do snapshot `/trips/{trip_id}`
    if (_corridaAtiva?.id == rideId) {
      final behNode = dados['driver_behavior'] is Map
          ? Map<String, dynamic>.from(dados['driver_behavior'] as Map)
          : const <String, dynamic>{};
      final queueState = (dados[OmniRtdbFields.driverQueueState] ??
              behNode[OmniRtdbFields.driverQueueState])
          ?.toString();
      final bool finishingPrev = dados[OmniRtdbFields.finishingPreviousTrip] == true ||
          behNode[OmniRtdbFields.finishingPreviousTrip] == true ||
          queueState == 'FINISHING_PREVIOUS_TRIP';
      final bool chainedTrip =
          dados[OmniRtdbFields.chainedTrip] == true || finishingPrev;
      final String? prevTripId =
          (dados[OmniRtdbFields.previousTripId] ?? behNode[OmniRtdbFields.previousTripId])
              ?.toString();
      final double? prevKm = (dados[OmniRtdbFields.previousTripRemainingKm] as num?)?.toDouble() ??
          (behNode[OmniRtdbFields.previousTripRemainingKm] as num?)?.toDouble();
      final int? prevEta = (dados[OmniRtdbFields.previousTripEtaMinutes] as num?)?.toInt() ??
          (behNode[OmniRtdbFields.previousTripEtaMinutes] as num?)?.toInt();
      final String? behEvent = (dados[OmniRtdbFields.driverBehaviorEvent] ??
              behNode['event'] ??
              behNode[OmniRtdbFields.driverBehaviorEvent])
          ?.toString();
      final String? behMsg = (dados[OmniRtdbFields.driverStatusMessage] ??
              behNode['message'] ??
              behNode[OmniRtdbFields.driverStatusMessage])
          ?.toString();

      final atual = _corridaAtiva!;
      if (chainedTrip != atual.emCorridaEncadeada ||
          finishingPrev != atual.finalizandoCorridaAnterior ||
          (queueState != null && queueState != atual.estadoFilaMotorista) ||
          (prevTripId != null && prevTripId != atual.corridaAnteriorId) ||
          (prevKm != null && prevKm != atual.corridaAnteriorKmRestantes) ||
          (prevEta != null && prevEta != atual.corridaAnteriorEtaMinutos) ||
          (behEvent != null && behEvent != atual.eventoComportamentoMotorista) ||
          (behMsg != null && behMsg != atual.mensagemComportamentoMotorista)) {
        _corridaAtiva = atual.copyWith(
          emCorridaEncadeada: chainedTrip,
          finalizandoCorridaAnterior: finishingPrev,
          estadoFilaMotorista: queueState,
          corridaAnteriorId: prevTripId,
          corridaAnteriorKmRestantes: prevKm,
          corridaAnteriorEtaMinutos: prevEta,
          eventoComportamentoMotorista: behEvent,
          mensagemComportamentoMotorista: behMsg,
          comportamentoAtualizadoEm:
              (behEvent != null || behMsg != null) ? DateTime.now() : null,
        );
        mudou = true;
      }

      final effDrvId = _corridaAtiva?.motorista?.id ??
          _corridaAtiva?.motoristaId ??
          drvId;
      _escutarComportamentoEDriverAtivo(rideId, effDrvId);
    }

    final rtdbTraveledKm = (dados['driver_traveled_km'] as num?)?.toDouble() ??
        (dados['distancia_deslocada_km'] as num?)?.toDouble();
    if (rtdbTraveledKm != null &&
        _corridaAtiva != null &&
        rtdbTraveledKm > _corridaAtiva!.distanciaDeslocadaMotoristaKm) {
      _corridaAtiva = _corridaAtiva!.copyWith(
        distanciaDeslocadaMotoristaKm: double.parse(rtdbTraveledKm.toStringAsFixed(3)),
      );
      mudou = true;
    }

    // 3. Atualiza posição em tempo real imediatamente (`/trips/{trip_id}/driver_location`) e executa Snap OSRM em background sem bloquear
    final drvLoc = dados[OmniRtdbFields.driverLocation];
    if (drvLoc is Map && _corridaAtiva?.motorista != null) {
      final rawLat = (drvLoc[OmniRtdbFields.lat] as num?)?.toDouble();
      final rawLng = (drvLoc[OmniRtdbFields.lng] as num?)?.toDouble();
      final bearing = (drvLoc[OmniRtdbFields.bearing] as num?)?.toDouble();
      final speedKmh = (drvLoc[OmniRtdbFields.speedKmh] as num?)?.toDouble();
      if (rawLat != null && rawLng != null) {
        final atual = _corridaAtiva!;
        final m = atual.motorista!;
        final novaPos = OmniCoordenada(lat: rawLat, lng: rawLng);
        final posAnterior = OmniCoordenada(lat: m.lat, lng: m.lng);
        final bool ehFallbackOrigem =
            (m.lat - _posicaoAtual.lat).abs() < 0.00001 && (m.lng - _posicaoAtual.lng).abs() < 0.00001;
        OmniCoordenada? posAceite = atual.motoristaPosicaoAceite;
        double deslocamentoKm = atual.distanciaDeslocadaMotoristaKm;

        if (posAceite == null || (ehFallbackOrigem && OmniMapasService.calcularDistanciaHaversine(posAnterior, novaPos) > 1.5)) {
          posAceite = novaPos;
        } else if (atual.status == OmniStatusCorrida.aceita ||
            atual.status == OmniStatusCorrida.aCaminhoEmbarque ||
            atual.status == OmniStatusCorrida.aguardandoPassageiro) {
          final stepKm = OmniMapasService.calcularDistanciaHaversine(posAnterior, novaPos);
          if (stepKm >= 0.020 && stepKm <= 3.0) {
            deslocamentoKm += stepKm;
          }
          final diretoAceiteKm = OmniMapasService.calcularDistanciaHaversine(posAceite, novaPos);
          if (diretoAceiteKm <= 15.0 && diretoAceiteKm > deslocamentoKm) {
            deslocamentoKm = diretoAceiteKm;
          }
        }

        final distPickup = OmniMapasService.calcularDistanciaHaversine(
          atual.origem,
          novaPos,
        );
        final etaPickup = math.max(1, ((distPickup / 25.0) * 60).round());
        _corridaAtiva = atual.copyWith(
          distanciaDeslocadaMotoristaKm: double.parse(deslocamentoKm.toStringAsFixed(3)),
          motoristaPosicaoAceite: posAceite,
          velocidadeMotoristaKmh: speedKmh,
          direcaoMotoristaGraus: bearing,
          motorista: OmniMotoristaModel(
            id: m.id,
            nome: m.nome,
            fotoUrl: m.fotoUrl,
            telefone: m.telefone,
            avaliacao: m.avaliacao,
            totalViagens: m.totalViagens,
            modeloVeiculo: m.modeloVeiculo,
            corVeiculo: m.corVeiculo,
            placaVeiculo: m.placaVeiculo,
            categoria: m.categoria,
            lat: rawLat,
            lng: rawLng,
            distanciaMinutos: etaPickup,
          ),
        );
        mudou = true;
        final snapSeq = ++_gpsSnapSeq;
        unawaited(_snappearGpsMotoristaOsrmAsync(rideId, rawLat, rawLng, bearing, snapSeq));
      }
    }

    if (mudou) {
      unawaited(_salvarEstadoCorridaAtivaLocal());
      notifyListeners();
    }

    final ativaAtual = _corridaAtiva;
    if (ativaAtual != null && ativaAtual.id == rideId) {
      // Dispara compartilhamento automático uma única vez quando a corrida é aceita/em andamento
      final elegivelAutoShare = _settings.compartilharRotaAuto &&
          _ultimoShareAutoTripId != rideId &&
          (ativaAtual.status == OmniStatusCorrida.aceita ||
              ativaAtual.status == OmniStatusCorrida.aCaminhoEmbarque ||
              ativaAtual.status == OmniStatusCorrida.emAndamento);
      if (elegivelAutoShare) {
        _ultimoShareAutoTripId = rideId;
        unawaited(gerarOuObterLinkCompartilhamento(isAuto: true));
      } else if (mudou && ativaAtual.shareToken != null && ativaAtual.shareToken!.isNotEmpty) {
        unawaited(_sincronizarTelemetriaCompartilhada(ativaAtual));
      }
    }
  }

  void _escutarComportamentoEDriverAtivo(String rideId, String driverId) {
    final cleanDriverId = driverId.trim();

    if (_driverBehaviorSub == null) {
      _driverBehaviorSub =
          OmniFirebaseService.escutarComportamentoMotorista(rideId).listen((beh) {
        if (beh == null || _corridaAtiva?.id != rideId) return;
        final atual = _corridaAtiva!;
        final queueState = (beh[OmniRtdbFields.driverQueueState] ?? beh['queue_state'])?.toString();
        final finishingPrev = beh[OmniRtdbFields.finishingPreviousTrip] == true ||
            queueState == 'FINISHING_PREVIOUS_TRIP';
        final chained = beh[OmniRtdbFields.chainedTrip] == true || finishingPrev;
        final prevId = beh[OmniRtdbFields.previousTripId]?.toString();
        final prevKm = (beh[OmniRtdbFields.previousTripRemainingKm] as num?)?.toDouble();
        final prevEta = (beh[OmniRtdbFields.previousTripEtaMinutes] as num?)?.toInt();
        final event =
            (beh[OmniRtdbFields.driverBehaviorEvent] ?? beh['event'] ?? beh['type'])?.toString();
        final msg = (beh[OmniRtdbFields.driverStatusMessage] ?? beh['message'])?.toString();

        _corridaAtiva = atual.copyWith(
          emCorridaEncadeada: chained,
          finalizandoCorridaAnterior: finishingPrev,
          estadoFilaMotorista: queueState,
          corridaAnteriorId: prevId,
          corridaAnteriorKmRestantes: prevKm,
          corridaAnteriorEtaMinutos: prevEta,
          eventoComportamentoMotorista: event,
          mensagemComportamentoMotorista: msg,
          comportamentoAtualizadoEm: DateTime.now(),
        );
        unawaited(_salvarEstadoCorridaAtivaLocal());
        notifyListeners();
      });
    }

    if (cleanDriverId.isNotEmpty && _assignedDriverListeningId != cleanDriverId) {
      _assignedDriverSub?.cancel();
      _assignedDriverListeningId = cleanDriverId;
      _assignedDriverSub =
          OmniFirebaseService.escutarTelemetriaMotoristaAtivo(cleanDriverId).listen((tel) {
        if (tel == null || _corridaAtiva?.id != rideId) return;
        final atual = _corridaAtiva!;
        OmniMotoristaModel? updatedDriver = atual.motorista;
        if (updatedDriver != null && tel.lat != 0.0 && tel.lng != 0.0) {
          final distKm = OmniMapasService.calcularDistanciaHaversine(
            atual.origem,
            OmniCoordenada(lat: tel.lat, lng: tel.lng),
          );
          final etaMin = math.max(1, ((distKm / 25.0) * 60).round());
          updatedDriver = OmniMotoristaModel(
            id: updatedDriver.id,
            nome: updatedDriver.nome,
            fotoUrl: updatedDriver.fotoUrl,
            telefone: updatedDriver.telefone,
            avaliacao: updatedDriver.avaliacao,
            totalViagens: updatedDriver.totalViagens,
            modeloVeiculo: updatedDriver.modeloVeiculo,
            corVeiculo: updatedDriver.corVeiculo,
            placaVeiculo: updatedDriver.placaVeiculo,
            categoria: updatedDriver.categoria,
            lat: tel.lat,
            lng: tel.lng,
            distanciaMinutos: etaMin,
          );
        }
        _corridaAtiva = atual.copyWith(
          motorista: updatedDriver,
          velocidadeMotoristaKmh: tel.speedKmh,
          direcaoMotoristaGraus: tel.heading,
          motoristaOnlineAgora: tel.isOnline,
        );
        unawaited(_salvarEstadoCorridaAtivaLocal());
        notifyListeners();
      });
    }
  }

  void _escutarCorridaAtivaRtdb(String rideId) {
    _activeRideSub?.cancel();
    _chatSub?.cancel();
    _driverBehaviorSub?.cancel();
    _driverBehaviorSub = null;
    _assignedDriverSub?.cancel();
    _assignedDriverSub = null;
    _assignedDriverListeningId = null;

    _activeRideSub = OmniFirebaseService.escutarCorridaAtiva(rideId).listen((dados) async {
      _rtdbConectado = true;
      await _aplicarSnapshotCorridaRtdb(rideId, dados);
    });

    final knownDrvId = _corridaAtiva?.motorista?.id ?? _corridaAtiva?.motoristaId ?? '';
    _escutarComportamentoEDriverAtivo(rideId, knownDrvId);

    // 4. Escuta mensagens em tempo real (bidirecional motorista <-> passageiro) em `/trips/{trip_id}/chat`
    _chatSub = OmniFirebaseService.escutarChatCorrida(rideId).listen((msg) {
      if (_corridaAtiva?.id != rideId || msg.isEmpty) return;
      final pushId = msg['push_id']?.toString().trim();

      final role = (msg[OmniRtdbFields.senderRole] ?? '').toString().toLowerCase();
      final text = (msg[OmniRtdbFields.text] ?? '').toString().trim();
      if (text.isEmpty) return;

      final isPassengerMsg = role == 'passenger' || role == 'passageiro';
      final autor = isPassengerMsg ? 'passageiro' : 'motorista';
      final createdMs = (msg[OmniRtdbFields.createdAt] as num?)?.toInt();
      final dt = createdMs != null
          ? DateTime.fromMillisecondsSinceEpoch(createdMs)
          : DateTime.now();
      final isReadRemote = msg[OmniRtdbFields.isRead] == true;

      if (pushId != null && pushId.isNotEmpty) {
        if (_chatPushIdsVistos.contains(pushId)) return;
        _chatPushIdsVistos.add(pushId);
        final existingIdx = _mensagensChat.indexWhere((m) => m.id == pushId);
        if (existingIdx >= 0) {
          if (isReadRemote && !_mensagensChat[existingIdx].lida) {
            _mensagensChat[existingIdx] = _mensagensChat[existingIdx].copyWith(lida: true);
            unawaited(_salvarEstadoCorridaAtivaLocal());
            notifyListeners();
          }
          return;
        }
      }

      // Deduplicação defensiva contra bolhas otimistas ou fallback REST/SSE duplicados
      final dupIdx = _mensagensChat.indexWhere(
        (m) =>
            m.autor == autor &&
            m.texto == text &&
            (m.id == null ||
                m.id == pushId ||
                m.enviadaEm.difference(dt).inMilliseconds.abs() < 4000),
      );
      if (dupIdx >= 0) {
        final cur = _mensagensChat[dupIdx];
        bool alterado = false;
        if (cur.id == null && pushId != null && pushId.isNotEmpty) {
          _mensagensChat[dupIdx] = cur.copyWith(
            id: pushId,
            lida: cur.lida || isReadRemote,
          );
          alterado = true;
        } else if (isReadRemote && !cur.lida) {
          _mensagensChat[dupIdx] = cur.copyWith(lida: true);
          alterado = true;
        }
        if (alterado) {
          unawaited(_salvarEstadoCorridaAtivaLocal());
          notifyListeners();
        }
        return;
      }

      _mensagensChat.add(
        OmniMensagemChat(
          id: pushId,
          autor: autor,
          texto: text,
          enviadaEm: dt,
          lida: isReadRemote,
        ),
      );
      _mensagensChat.sort((a, b) => a.enviadaEm.compareTo(b.enviadaEm));
      unawaited(_salvarEstadoCorridaAtivaLocal());
      notifyListeners();
    });
  }

  /// Recupera corrida ativa no Firebase RTDB caso o app tenha sido fechado/interrompido
  Future<void> recuperarCorridaAtivaRemota({bool force = false}) async {
    if (_recuperandoCorridaRemota || !_loginConfirmado || _passageiro.id.trim().isEmpty) return;
    _recuperandoCorridaRemota = true;
    try {
      if (_corridaAtiva != null) {
        await sincronizarCorridaRtdb();
        if (!force || _corridaAtiva != null) return;
      }

      final found =
          await OmniFirebaseService.buscarUltimaCorridaAtivaPassageiroRtdb(_passageiro.id);
      if (found == null) return;

      final recovered = OmniCorridaModel.fromJson(found);
      if (recovered.id.isEmpty || !OmniCorridaModel.ehStatusAtivo(recovered.status)) {
        return;
      }

      _corridaAtiva = recovered;
      await _salvarEstadoCorridaAtivaLocal();
      _escutarCorridaAtivaRtdb(recovered.id);
      await _aplicarSnapshotCorridaRtdb(recovered.id, found);
      notifyListeners();
    } catch (_) {
    } finally {
      _recuperandoCorridaRemota = false;
    }
  }

  /// Reconcilia streams RTDB, corrida ativa e SQL ao retornar ao app ou reconectar rede
  Future<void> reconciliarConexaoECorrida() async {
    if (_sincronizandoReconciliacao || !_loginConfirmado) return;
    _sincronizandoReconciliacao = true;
    try {
      _iniciarEscutaCampanhasRtdb();
      _iniciarEscutaMotoristasRtdb();
      if (_corridaAtiva != null) {
        _escutarCorridaAtivaRtdb(_corridaAtiva!.id);
      }
      await recuperarCorridaAtivaRemota(force: true);
      unawaited(_sincronizarDadosIniciaisSql());
      unawaited(atualizarLocalizacaoGps(forceRefresh: false));
    } catch (_) {
    } finally {
      _sincronizandoReconciliacao = false;
    }
  }

  /// Sincroniza imediatamente com o Firebase RTDB (substitui qualquer avanço simulado local)
  Future<void> sincronizarCorridaRtdb() async {
    final id = _corridaAtiva?.id;
    if (id == null) return;
    final snap = await OmniFirebaseService.obterSnapshotCorrida(id);
    if (snap != null) {
      _rtdbConectado = true;
      await _aplicarSnapshotCorridaRtdb(id, snap);
    }
  }

  /// Alias mantido para compatibilidade de assinatura nos widgets: executa sincronia real no RTDB
  void avancarStatusCorrida() {
    unawaited(sincronizarCorridaRtdb());
  }

  /// Marca mensagens do motorista como lidas no estado e no RTDB
  Future<void> marcarChatMotoristaComoLido() async {
    final tripId = _corridaAtiva?.id;
    final idsParaMarcar = <String>[];
    bool mudou = false;

    for (int i = 0; i < _mensagensChat.length; i++) {
      final m = _mensagensChat[i];
      if (m.autor == 'motorista' && !m.lida) {
        _mensagensChat[i] = m.copyWith(lida: true);
        if (m.id != null && m.id!.isNotEmpty) {
          idsParaMarcar.add(m.id!);
        }
        mudou = true;
      }
    }

    if (mudou) {
      unawaited(_salvarEstadoCorridaAtivaLocal());
      notifyListeners();
    }
    if (tripId != null && idsParaMarcar.isNotEmpty) {
      await OmniFirebaseService.marcarMensagensChatLidas(tripId, idsParaMarcar);
    }
  }

  /// Altera destino durante a viagem com geocodificação real, recálculo OSRM e espelhamento no RTDB
  Future<void> alterarDestinoEmViagem(String novoDestino) async {
    final atual = _corridaAtiva;
    if (atual == null) return;
    await atualizarRotaEmViagem(
      novoDestino: novoDestino,
      novasParadas: atual.paradas.map((p) => p.endereco ?? '').where((e) => e.isNotEmpty).toList(),
      paradasCoordenadas: atual.paradas,
    );
  }

  /// Atualiza paradas intermediárias e/ou destino durante a viagem com recálculo OSRM, RTDB e Push
  Future<void> atualizarRotaEmViagem({
    required String novoDestino,
    OmniCoordenada? destinoCoordenada,
    required List<String> novasParadas,
    List<OmniCoordenada>? paradasCoordenadas,
  }) async {
    final corrida = _corridaAtiva;
    final limpo = novoDestino.trim();
    if (corrida == null || limpo.isEmpty) return;

    final OmniCoordenada coordDestino = destinoCoordenada != null
        ? OmniCoordenada(
            lat: destinoCoordenada.lat,
            lng: destinoCoordenada.lng,
            endereco: limpo,
          )
        : ((await OmniMapasService.geocodificarEnderecoPorTexto(
              query: limpo,
              latReferencia: corrida.origem.lat,
              lngReferencia: corrida.origem.lng,
            )) ??
            OmniCoordenada(lat: corrida.destino.lat, lng: corrida.destino.lng, endereco: limpo));

    final coordsParadas = <OmniCoordenada>[];
    for (int i = 0; i < novasParadas.length; i++) {
      final pText = novasParadas[i].trim();
      if (pText.isEmpty) continue;
      if (paradasCoordenadas != null && i < paradasCoordenadas.length) {
        coordsParadas.add(
          OmniCoordenada(
            lat: paradasCoordenadas[i].lat,
            lng: paradasCoordenadas[i].lng,
            endereco: pText,
          ),
        );
      } else {
        final geoParada = await OmniMapasService.geocodificarEnderecoPorTexto(
          query: pText,
          latReferencia: corrida.origem.lat,
          lngReferencia: corrida.origem.lng,
        );
        coordsParadas.add(
          geoParada ?? OmniCoordenada(lat: corrida.origem.lat, lng: corrida.origem.lng, endereco: pText),
        );
      }
    }

    final estimativa = await OmniMapasService.calcularRotaRealComParadas(
      origem: corrida.origem,
      destino: coordDestino,
      paradas: coordsParadas,
    );

    final novoValor = corrida.categoria.calcularValorEstimado(
      km: estimativa.distanciaKm,
      minutos: estimativa.duracaoMinutos,
      paradasCount: coordsParadas.length,
      descontoPercentual: corrida.descontoPercentual,
      descontoValorFixo: corrida.descontoValorFixo,
    );

    if (_corridaAtiva?.id != corrida.id) return;
    final novoValorCobrado =
        double.parse(math.max(0.0, novoValor - _corridaAtiva!.valorAbatidoCarteira).toStringAsFixed(2));
    _corridaAtiva = _corridaAtiva!.copyWith(
      destino: OmniCoordenada(
        lat: coordDestino.lat,
        lng: coordDestino.lng,
        endereco: limpo,
      ),
      paradas: coordsParadas,
      distanciaKm: estimativa.distanciaKm,
      tempoMinutos: estimativa.duracaoMinutos,
      valorFinal: novoValor,
      valorCobradoMetodo: novoValorCobrado,
    );
    unawaited(_salvarEstadoCorridaAtivaLocal());
    notifyListeners();

    final waypointsList = coordsParadas
        .map((p) => {
              OmniRtdbFields.address: p.endereco ?? '',
              OmniRtdbFields.lat: p.lat,
              OmniRtdbFields.lng: p.lng,
            })
        .toList();

    await OmniFirebaseService.registrarDadosCorridaRtdb(corrida.id, {
      OmniRtdbFields.destination: {
        OmniRtdbFields.address: limpo,
        OmniRtdbFields.lat: coordDestino.lat,
        OmniRtdbFields.lng: coordDestino.lng,
      },
      OmniRtdbFields.waypoints: waypointsList,
      OmniRtdbFields.distanceKm: estimativa.distanciaKm,
      OmniRtdbFields.etaMinutes: estimativa.duracaoMinutos,
      OmniRtdbFields.estimatedFare: novoValor,
      OmniRtdbFields.routeProvider: estimativa.routeProvider,
    });

    if (_corridaAtiva?.shareToken != null && _corridaAtiva!.shareToken!.isNotEmpty) {
      unawaited(_sincronizarTelemetriaCompartilhada(_corridaAtiva!));
    }

    unawaited(
      OmniBackendUniversal.executar(
        OmniBackendMethods.tripUpdateRoute,
        args: {
          'trip_id': corrida.id,
          'passenger_id': _passageiro.id,
          'destination': {
            'address': limpo,
            'lat': coordDestino.lat,
            'lng': coordDestino.lng,
          },
          'waypoints': waypointsList,
          'distance_km': estimativa.distanciaKm,
          'eta_minutes': estimativa.duracaoMinutos,
          'estimated_fare': novoValor,
        },
      ),
    );

    final drvId = _corridaAtiva?.motorista?.id ?? corrida.motorista?.id ?? '';
    if (drvId.isNotEmpty) {
      final stopsTxt = coordsParadas.isEmpty ? '' : ' · ${coordsParadas.length} parada(s)';
      unawaited(
        OmniPassengerNotificationService.notificarMotoristaPush(
          eventType: 'ROUTE_UPDATED',
          driverId: drvId,
          tripId: corrida.id,
          passengerId: _passageiro.id,
          title: 'Rota atualizada pelo passageiro',
          body: 'Destino: $limpo$stopsTxt · Valor: R\$ ${novoValor.toStringAsFixed(2)}',
          extraData: {
            'new_destination': limpo,
            'stops_count': coordsParadas.length.toString(),
            'estimated_fare': novoValor.toStringAsFixed(2),
          },
        ),
      );
    }
  }

  /// Gera ou reutiliza link real de rastreamento no Firebase RTDB (`/shared_tracks/{token}`)
  Future<({String token, String url, String mensagemResumo})> gerarOuObterLinkCompartilhamento({
    String? destinatario,
    bool isAuto = false,
  }) async {
    final corrida = _corridaAtiva;
    if (corrida == null) {
      return (token: '', url: '', mensagemResumo: '');
    }

    String token = (corrida.shareToken ?? '').trim();
    String url = (corrida.shareUrl ?? '').trim();

    if (token.isEmpty || url.isEmpty) {
      final rand = (100000 + math.Random.secure().nextInt(900000)).toString();
      token = 'shr_${corrida.id}_$rand';

      if (!OmniRouterConfig.isLocalOrIpHostConfigured) {
        final ajaxBase = OmniRouterConfig.candidateUrls.first;
        final wpIdx = ajaxBase.toLowerCase().indexOf('/wp-admin/');
        final siteRoot = wpIdx > 0 ? ajaxBase.substring(0, wpIdx) : 'https://omni.mobi';
        url = '$siteRoot/?omni_track=$token';
      } else {
        url = 'https://omni.mobi/track/$token';
      }

      _corridaAtiva = corrida.copyWith(shareToken: token, shareUrl: url);
      unawaited(_salvarEstadoCorridaAtivaLocal());
      notifyListeners();

      await OmniFirebaseService.registrarDadosCorridaRtdb(corrida.id, {
        OmniRtdbFields.shareToken: token,
        OmniRtdbFields.shareUrl: url,
      });

      unawaited(
        OmniBackendUniversal.executar(
          OmniBackendMethods.tripShareCreate,
          args: {
            'trip_id': corrida.id,
            'passenger_id': _passageiro.id,
            'share_token': token,
            'share_url': url,
            'recipient_name': destinatario ?? '',
          },
        ),
      );

      if (isAuto) {
        final contatosAuto = _settings.contatosEfetivos.where((c) => c.enviarAuto).toList();
        final nomes = contatosAuto.isNotEmpty
            ? contatosAuto.map((c) => c.nome).join(', ')
            : 'seus contatos';
        _adicionarNotificacao(
          titulo: 'Rastreamento ao vivo ativo',
          mensagem: 'Link de acompanhamento gerado automaticamente para $nomes.',
        );
        notifyListeners();
      }
    }

    final atual = _corridaAtiva ?? corrida;
    await _publicarSnapshotCompartilhado(atual, token, url);

    final drv = atual.motorista;
    final drvResumo = drv != null
        ? 'Motorista: ${drv.nome} (${drv.modeloVeiculo} ${drv.corVeiculo} · Placa ${drv.placaVeiculo})'
        : 'Aguardando motorista aceitar';
    final paradasResumo = atual.paradas.isEmpty
        ? ''
        : '\nParadas: ${atual.paradas.map((p) => p.endereco ?? '').where((e) => e.isNotEmpty).join(' -> ')}';

    final msg = 'Estou em uma viagem OMNI Mobilidade.\n'
        '$drvResumo\n'
        'Origem: ${atual.origem.endereco ?? "Origem"}$paradasResumo\n'
        'Destino: ${atual.destino.endereco ?? "Destino"}\n'
        'Acompanhe ao vivo: $url\n'
        'Código de rastreio: $token';

    return (token: token, url: url, mensagemResumo: msg);
  }

  Future<void> _publicarSnapshotCompartilhado(
    OmniCorridaModel corrida,
    String token,
    String url,
  ) async {
    final drv = corrida.motorista;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final expiresMs = nowMs + const Duration(hours: 6).inMilliseconds;
    await OmniFirebaseService.publicarRastreamentoCompartilhado(token, {
      'share_token': token,
      'share_url': url,
      OmniRtdbFields.tripId: corrida.id,
      OmniRtdbFields.passengerName: _passageiro.nome,
      OmniRtdbFields.status: corrida.status.name,
      OmniRtdbFields.origin: {
        OmniRtdbFields.address: corrida.origem.endereco ?? '',
        OmniRtdbFields.lat: corrida.origem.lat,
        OmniRtdbFields.lng: corrida.origem.lng,
      },
      OmniRtdbFields.destination: {
        OmniRtdbFields.address: corrida.destino.endereco ?? '',
        OmniRtdbFields.lat: corrida.destino.lat,
        OmniRtdbFields.lng: corrida.destino.lng,
      },
      if (corrida.paradas.isNotEmpty)
        OmniRtdbFields.waypoints: corrida.paradas
            .map((p) => {
                  OmniRtdbFields.address: p.endereco ?? '',
                  OmniRtdbFields.lat: p.lat,
                  OmniRtdbFields.lng: p.lng,
                })
            .toList(),
      if (drv != null) ...{
        'driver': {
          'id': drv.id,
          'name': drv.nome,
          'vehicle': '${drv.modeloVeiculo} · ${drv.corVeiculo}',
          'plate': drv.placaVeiculo,
          'rating': drv.avaliacao,
        },
        OmniRtdbFields.driverLocation: {
          OmniRtdbFields.lat: drv.lat,
          OmniRtdbFields.lng: drv.lng,
          'eta_minutes': drv.distanciaMinutos,
        },
      },
      'passenger_location': {
        OmniRtdbFields.lat: _posicaoAtual.lat,
        OmniRtdbFields.lng: _posicaoAtual.lng,
      },
      OmniRtdbFields.expiresAt: expiresMs,
    });
  }

  Future<void> _sincronizarTelemetriaCompartilhada(OmniCorridaModel corrida) async {
    final token = corrida.shareToken;
    if (token == null || token.isEmpty) return;
    final drv = corrida.motorista;
    await OmniFirebaseService.atualizarTelemetriaCompartilhada(token, {
      OmniRtdbFields.status: corrida.status.name,
      OmniRtdbFields.destination: {
        OmniRtdbFields.address: corrida.destino.endereco ?? '',
        OmniRtdbFields.lat: corrida.destino.lat,
        OmniRtdbFields.lng: corrida.destino.lng,
      },
      OmniRtdbFields.waypoints: corrida.paradas
          .map((p) => {
                OmniRtdbFields.address: p.endereco ?? '',
                OmniRtdbFields.lat: p.lat,
                OmniRtdbFields.lng: p.lng,
              })
          .toList(),
      if (drv != null) ...{
        'driver': {
          'id': drv.id,
          'name': drv.nome,
          'vehicle': '${drv.modeloVeiculo} · ${drv.corVeiculo}',
          'plate': drv.placaVeiculo,
          'rating': drv.avaliacao,
        },
        OmniRtdbFields.driverLocation: {
          OmniRtdbFields.lat: drv.lat,
          OmniRtdbFields.lng: drv.lng,
          'eta_minutes': drv.distanciaMinutos,
        },
      },
    });
  }

  /// Registra no RTDB a ativação do protocolo de proteção de áudio/segurança da viagem
  Future<void> atualizarMonitoramentoAudioSeguranca(bool ativo) async {
    final corrida = _corridaAtiva;
    if (corrida == null) return;
    await OmniFirebaseService.atualizarFlagSegurancaCorrida(corrida.id, {
      'audio_protection_enabled': ativo,
      'passenger_id': _passageiro.id,
    });
  }

  /// Envia mensagem no chat em tempo real em `/trips/{trip_id}/chat` com push_id determinístico e zero duplicação
  Future<void> enviarMensagemChat(String texto) async {
    final limpo = texto.trim();
    final corrida = _corridaAtiva;
    final tripId = corrida?.id;
    if (limpo.isEmpty || tripId == null) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final msgId = OmniFirebaseService.gerarPushIdChat(tripId);
    _chatPushIdsVistos.add(msgId);

    final otimista = OmniMensagemChat(
      id: msgId,
      autor: 'passageiro',
      texto: limpo,
      enviadaEm: DateTime.fromMillisecondsSinceEpoch(nowMs),
      lida: false,
    );
    _mensagensChat.add(otimista);
    unawaited(_salvarEstadoCorridaAtivaLocal());
    notifyListeners();

    unawaited(
      OmniFirebaseService.enviarMensagemChat(
        tripId: tripId,
        senderId: _passageiro.id,
        text: limpo,
        messageId: msgId,
        createdAtMs: nowMs,
      ),
    );

    final drvId = corrida?.motorista?.id ?? '';
    final ehAvisoEmbarque = limpo.toLowerCase().contains('indo para o ponto');
    unawaited(
      OmniPassengerNotificationService.notificarMotoristaPush(
        eventType: ehAvisoEmbarque ? 'PASSENGER_BOARDING_SOON' : 'CHAT_MESSAGE',
        driverId: drvId,
        tripId: tripId,
        passengerId: _passageiro.id,
        title: ehAvisoEmbarque
            ? '${_passageiro.nome} está indo embarcar'
            : 'Mensagem de ${_passageiro.nome}',
        body: limpo,
        extraData: {
          'sender_name': _passageiro.nome,
          'push_id': msgId,
        },
      ),
    );
  }

  /// Aciona alerta SOS de emergência (RTDB `/trips/{trip_id}/sos` + Backend PHP)
  Future<void> acionarSosCorrida() async {
    final corrida = _corridaAtiva;
    final tripId = corrida?.id ?? '';
    final driverId = corrida?.motorista?.id ?? '';
    if (tripId.isNotEmpty) {
      await OmniFirebaseService.enviarAlertaSos(
        tripId: tripId,
        passengerId: _passageiro.id,
        driverId: driverId,
        lat: _posicaoAtual.lat,
        lng: _posicaoAtual.lng,
      );
    }
    await OmniBackendUniversal.executar(
      OmniBackendMethods.tripSos,
      args: {
        'trip_id': tripId,
        'passenger_id': _passageiro.id,
        'driver_id': driverId,
        'lat': _posicaoAtual.lat,
        'lng': _posicaoAtual.lng,
      },
    );
  }

  /// Reenvia ofertas no radar para os motoristas online quando o tempo limite de busca expira
  Future<void> reenviarBuscaMotoristas() async {
    final corrida = _corridaAtiva;
    if (corrida == null || corrida.status != OmniStatusCorrida.buscandoMotorista) return;

    final novaRodada = corrida.rodadasBusca + 1;
    _corridaAtiva = corrida.copyWith(rodadasBusca: novaRodada);
    unawaited(_salvarEstadoCorridaAtivaLocal());
    notifyListeners();

    final catCode = _normalizarCodigoCategoria(corrida.categoria.id);
    final tripType = corrida.categoria.ehEnvio ? 'DELIVERY' : 'PASSENGER';
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    await OmniFirebaseService.registrarDadosCorridaRtdb(corrida.id, {
      'search_round': novaRodada,
      OmniRtdbFields.category: catCode,
      OmniRtdbFields.estimatedFare: corrida.valorEstimado,
    });

    final offerPayload = <String, dynamic>{
      OmniRtdbFields.tripId: corrida.id,
      OmniRtdbFields.passengerId: _passageiro.id,
      OmniRtdbFields.passengerName: _passageiro.nome,
      OmniRtdbFields.passengerRating: _passageiro.avaliacaoMedia,
      OmniRtdbFields.tripType: tripType,
      OmniRtdbFields.category: catCode,
      OmniRtdbFields.estimatedFare: corrida.valorEstimado,
      OmniRtdbFields.distanceKm: corrida.distanciaKm,
      OmniRtdbFields.etaMinutes: corrida.tempoMinutos,
      OmniRtdbFields.otpCode: corrida.otpEmbarque,
      OmniRtdbFields.origin: {
        OmniRtdbFields.address: corrida.origem.endereco ?? 'Origem',
        OmniRtdbFields.lat: corrida.origem.lat,
        OmniRtdbFields.lng: corrida.origem.lng,
      },
      OmniRtdbFields.destination: {
        OmniRtdbFields.address: corrida.destino.endereco ?? 'Destino',
        OmniRtdbFields.lat: corrida.destino.lat,
        OmniRtdbFields.lng: corrida.destino.lng,
      },
      if (corrida.paradas.isNotEmpty)
        OmniRtdbFields.waypoints: corrida.paradas
            .map((p) => {
                  OmniRtdbFields.address: p.endereco ?? '',
                  OmniRtdbFields.lat: p.lat,
                  OmniRtdbFields.lng: p.lng,
                })
            .toList(),
      'search_round': novaRodada,
      OmniRtdbFields.createdAt: nowIso,
      OmniRtdbFields.expiresAt: nowMs + 45000,
    };

    for (final drv in _motoristasOnline) {
      unawaited(
        OmniFirebaseService.enviarOfertaDespacho(
          driverId: drv.id,
          tripId: corrida.id,
          offerPayload: offerPayload,
        ),
      );
    }

    unawaited(
      OmniBackendUniversal.executar(
        OmniBackendMethods.tripRequest,
        args: {
          'trip': {
            ...corrida.toJson(),
            OmniRtdbFields.tripId: corrida.id,
            OmniRtdbFields.status: OmniTripStatus.searching,
            OmniRtdbFields.category: catCode,
            OmniRtdbFields.estimatedFare: corrida.valorEstimado,
            'search_round': novaRodada,
          },
        },
        chaveIdempotencia: '${corrida.id}_r$novaRodada',
      ),
    );
  }

  /// Troca a categoria durante a busca de motorista, recalcula a tarifa e re-despacha no radar
  Future<void> trocarCategoriaEmBusca(OmniCategoriaModel novaCategoria) async {
    final corrida = _corridaAtiva;
    if (corrida == null || corrida.status != OmniStatusCorrida.buscandoMotorista) return;

    final novoValor = novaCategoria.calcularValorEstimado(
      km: corrida.distanciaKm,
      minutos: corrida.tempoMinutos,
      paradasCount: corrida.paradas.length,
      descontoPercentual: corrida.descontoPercentual,
      descontoValorFixo: corrida.descontoValorFixo,
    );

    _corridaAtiva = corrida.copyWith(
      categoria: novaCategoria,
      valorEstimado: novoValor,
    );
    unawaited(_salvarEstadoCorridaAtivaLocal());
    notifyListeners();

    await reenviarBuscaMotoristas();
  }

  /// Cancela corrida ativa com motivo estruturado e taxa, atualiza `/trips/{trip_id}` e notifica backend PHP + Push do motorista
  Future<void> cancelarCorridaAtiva({
    String motivo = 'cancelada_passageiro',
    String? observacao,
    double taxaCancelamento = 0.0,
  }) async {
    final corrida = _corridaAtiva;
    final id = corrida?.id;
    final driverId = corrida?.motorista?.id ?? '';
    _activeRideSub?.cancel();
    _chatSub?.cancel();
    _driverBehaviorSub?.cancel();
    _assignedDriverSub?.cancel();
    _assignedDriverListeningId = null;
    _corridaAtiva = null;
    _mensagensChat.clear();
    _chatPushIdsVistos.clear();
    await _limparEstadoCorridaAtivaLocal();
    notifyListeners();

    if (id != null) {
      // Estorna saldo OMNI Cash abatido na criação (descontando eventual taxa de cancelamento)
      double estornoCarteira = 0.0;
      if (corrida != null && corrida.valorAbatidoCarteira > 0) {
        estornoCarteira = double.parse(
          math.max(0.0, corrida.valorAbatidoCarteira - taxaCancelamento).toStringAsFixed(2),
        );
        if (estornoCarteira > 0) {
          _passageiro = OmniPassageiroModel(
            id: _passageiro.id,
            nome: _passageiro.nome,
            email: _passageiro.email,
            telefone: _passageiro.telefone,
            cpf: _passageiro.cpf,
            fotoUrl: _passageiro.fotoUrl,
            nivelFidelidade: nivelFidelidadeAtual.nome,
            saldoPontos: _passageiro.saldoPontos,
            codigoIndicacao: _passageiro.codigoIndicacao,
            saldoCarteira: double.parse((_passageiro.saldoCarteira + estornoCarteira).toStringAsFixed(2)),
            avaliacaoMedia: _passageiro.avaliacaoMedia,
          );
          await _salvarPassageiro();
          notifyListeners();
        }
      }

      final nowIso = DateTime.now().toUtc().toIso8601String();
      unawaited(
        OmniFirebaseService.registrarDadosCorridaRtdb(id, {
          OmniRtdbFields.status: OmniTripStatus.cancelled,
          OmniRtdbFields.state: OmniTripStatus.cancelledByPassenger,
          OmniRtdbFields.cancelledBy: 'passenger',
          'cancelled_reason': motivo,
          if (observacao != null && observacao.trim().isNotEmpty) 'cancelled_note': observacao.trim(),
          'cancellation_fee': taxaCancelamento,
          'driver_traveled_km': corrida?.distanciaDeslocadaMotoristaKm ?? 0.0,
          if (estornoCarteira > 0) 'wallet_refunded': estornoCarteira,
          'cancelled_at': nowIso,
          OmniRtdbFields.updatedAt: nowIso,
        }),
      );

      if (driverId.isNotEmpty) {
        unawaited(
          OmniPassengerNotificationService.notificarMotoristaPush(
            eventType: 'TRIP_CANCELLED',
            driverId: driverId,
            tripId: id,
            passengerId: _passageiro.id,
            title: 'Corrida cancelada pelo passageiro',
            body: 'Motivo: $motivo',
            extraData: {
              'cancelled_reason': motivo,
              'cancellation_fee': taxaCancelamento.toStringAsFixed(2),
            },
          ),
        );
      }

      final estornoTxt = estornoCarteira > 0
          ? ' · Estorno OMNI Cash: R\$ ${estornoCarteira.toStringAsFixed(2)}.'
          : '';
      _adicionarNotificacao(
        titulo: 'Viagem cancelada',
        mensagem: taxaCancelamento > 0
            ? 'Motivo: $motivo · Taxa aplicada: R\$ ${taxaCancelamento.toStringAsFixed(2)}$estornoTxt'
            : 'Motivo: $motivo · Cancelamento sem custo$estornoTxt',
      );
      notifyListeners();

      unawaited(
        OmniBackendUniversal.executar(
          OmniBackendMethods.tripCancel,
          args: {
            'trip_id': id,
            'passenger_id': _passageiro.id,
            'driver_id': driverId,
            'motivo': motivo,
            if (observacao != null && observacao.trim().isNotEmpty) 'observacao': observacao.trim(),
            'taxa_cancelamento': taxaCancelamento,
            'driver_traveled_km': corrida?.distanciaDeslocadaMotoristaKm ?? 0.0,
            if (estornoCarteira > 0) 'wallet_refunded': estornoCarteira,
          },
        ),
      );
    }
  }

  /// Conclui a corrida, grava no histórico real com detalhamento completo do recibo,
  /// credita pontos proporcionais e atualiza perfil SQL.
  Future<int> finalizarCorridaComAvaliacao({
    required int estrelas,
    required double gorjeta,
    required List<String> elogios,
    double taxaEspera = 0.0,
  }) async {
    final corrida = _corridaAtiva;
    if (corrida == null) return 0;

    final valorCorrida = corrida.valorFinal ?? corrida.valorEstimado;
    final tarifaBase = corrida.categoria.tarifaBase;
    final valorDistancia =
        double.parse((corrida.distanciaKm * corrida.categoria.valorKm).toStringAsFixed(2));
    final valorTempo =
        double.parse((corrida.tempoMinutos * corrida.categoria.valorMinuto).toStringAsFixed(2));
    final taxaParadas = double.parse((corrida.paradas.length * 1.50).toStringAsFixed(2));
    final esperaRounded = double.parse(taxaEspera.toStringAsFixed(2));
    final brutoSemDesconto =
        math.max(corrida.categoria.tarifaMinima, tarifaBase + valorDistancia + valorTempo + taxaParadas);
    final descontoAplicado =
        double.parse(math.max(0.0, brutoSemDesconto - valorCorrida).toStringAsFixed(2));

    final totalPago = double.parse((valorCorrida + esperaRounded + gorjeta).toStringAsFixed(2));
    final valorCobradoMetodoFinal = double.parse(
      math.max(0.0, totalPago - corrida.valorAbatidoCarteira).toStringAsFixed(2),
    );
    final cashbackRate = nivelFidelidadeAtual.cashbackPorCorrida;
    final pontosGanhos = math.max(10, (totalPago * (1 + cashbackRate * 10)).round());

    final drv = corrida.motorista;
    final registro = OmniHistoricoCorrida(
      id: corrida.id,
      origem: corrida.origem.endereco ?? 'Origem',
      destino: corrida.destino.endereco ?? 'Destino',
      paradas: corrida.paradas.map((p) => p.endereco ?? '').where((s) => s.isNotEmpty).toList(),
      categoriaNome: corrida.categoria.nome,
      valorTotal: totalPago,
      gorjeta: gorjeta,
      distanciaKm: corrida.distanciaKm,
      tempoMinutos: corrida.tempoMinutos,
      avaliacao: estrelas,
      pontosGanhos: pontosGanhos,
      concluidaEm: DateTime.now(),
      metodoPagamento: corrida.metodoPagamento,
      perfilPagamento: corrida.perfilPagamento,
      cartaoResumo: corrida.cartaoResumo,
      valorAbatidoCarteira: corrida.valorAbatidoCarteira,
      valorCobradoMetodo: valorCobradoMetodoFinal,
      cupomAplicado: corrida.cupomAplicado,
      descontoAplicado: descontoAplicado,
      tarifaBase: tarifaBase,
      valorDistancia: valorDistancia,
      valorTempo: valorTempo,
      taxaParadas: taxaParadas,
      taxaEspera: esperaRounded,
      statusPagamento: corrida.statusPagamento,
      motoristaNome: drv?.nome,
      motoristaVeiculo: drv != null ? '${drv.modeloVeiculo} · ${drv.corVeiculo}' : null,
      motoristaPlaca: drv?.placaVeiculo,
      pixTransacaoId: corrida.pixCobranca?.idTransacao,
    );

    _historicoCorridas.insert(0, registro);
    await _prefs?.setString(
      _keyHistorico,
      jsonEncode(_historicoCorridas.map((h) => h.toJson()).toList()),
    );

    final novosPontos = _passageiro.saldoPontos + pontosGanhos;
    _passageiro = OmniPassageiroModel(
      id: _passageiro.id,
      nome: _passageiro.nome,
      email: _passageiro.email,
      telefone: _passageiro.telefone,
      cpf: _passageiro.cpf,
      fotoUrl: _passageiro.fotoUrl,
      nivelFidelidade: _calcularNomeNivel(novosPontos),
      saldoPontos: novosPontos,
      codigoIndicacao: _passageiro.codigoIndicacao,
      saldoCarteira: _passageiro.saldoCarteira,
      avaliacaoMedia: _passageiro.avaliacaoMedia,
    );
    await _salvarPassageiro();

    _adicionarNotificacao(
      titulo: 'Recibo disponível · +$pontosGanhos pts',
      mensagem: '${corrida.categoria.nome} para ${corrida.destino.endereco ?? "destino"} · Total R\$ ${totalPago.toStringAsFixed(2)}.',
    );

    await OmniBackendUniversal.executar(
      OmniBackendMethods.tripRate,
      args: {
        'trip_id': corrida.id,
        'passenger_id': _passageiro.id,
        'driver_id': corrida.motorista?.id ?? '',
        'estrelas': estrelas,
        'gorjeta': gorjeta,
        'wait_fee': esperaRounded,
        'total_paid': totalPago,
        'wallet_deducted': corrida.valorAbatidoCarteira,
        'method_charged': valorCobradoMetodoFinal,
        'elogios': elogios,
      },
    );

    unawaited(_sincronizarPerfilComSettingsSql());

    _activeRideSub?.cancel();
    _chatSub?.cancel();
    _driverBehaviorSub?.cancel();
    _assignedDriverSub?.cancel();
    _assignedDriverListeningId = null;
    _corridaAtiva = null;
    _mensagensChat.clear();
    _chatPushIdsVistos.clear();
    await _limparEstadoCorridaAtivaLocal();
    notifyListeners();
    return pontosGanhos;
  }

  String _calcularNomeNivel(int pontos) {
    String nome = OmniNivelFidelidade.niveis.first.nome;
    for (final niv in OmniNivelFidelidade.niveis) {
      if (pontos >= niv.pontosNecessarios) nome = niv.nome;
    }
    return nome;
  }

  /// Agenda o preenchimento automático da tela de corrida para repetir uma viagem do histórico
  void solicitarRepetirViagem(OmniHistoricoCorrida item) {
    _rebookPendente = OmniRebookDraft(
      origem: item.origem,
      destino: item.destino,
      paradas: List<String>.from(item.paradas),
      categoriaNome: item.categoriaNome,
    );
    notifyListeners();
  }

  /// Consome o rascunho de viagem repetida uma única vez na HomeScreen
  OmniRebookDraft? consumirRebookPendente() {
    final draft = _rebookPendente;
    _rebookPendente = null;
    return draft;
  }

  Future<void> _salvarChamadosLocais() async {
    await _prefs?.setString(
      _keySuporteTickets,
      jsonEncode(_chamadosSuporte.map((t) => t.toJson()).toList()),
    );
  }

  /// Registra protocolo real de item esquecido, contestação de tarifa ou suporte geral
  Future<OmniSupportTicket> registrarProtocoloSuporte(
    String assunto,
    String detalhes, {
    String categoria = 'atendimento',
    String? tripId,
    String? tripResumo,
    double? valorContestado,
  }) async {
    final now = DateTime.now();
    final effectiveTripId = (tripId != null && tripId.trim().isNotEmpty)
        ? tripId.trim()
        : (_corridaAtiva?.id ?? '');
    final localProtocol = 'OMNI-SUP-${1000 + math.Random().nextInt(9000)}';
    final localId = 'tkt_${now.millisecondsSinceEpoch}';

    var ticket = OmniSupportTicket(
      id: localId,
      protocolCode: localProtocol,
      categoria: categoria,
      assunto: assunto.trim(),
      detalhes: detalhes.trim(),
      status: 'aberto',
      tripId: effectiveTripId.isEmpty ? null : effectiveTripId,
      tripResumo: (tripResumo != null && tripResumo.trim().isNotEmpty) ? tripResumo.trim() : null,
      valorContestado: valorContestado,
      criadoEm: now,
      atualizadoEm: now,
    );

    _chamadosSuporte.insert(0, ticket);
    await _salvarChamadosLocais();
    _adicionarNotificacao(
      titulo: 'Protocolo ${ticket.protocolCode} aberto',
      mensagem: '$assunto — Nossa equipe está analisando seu chamado.',
    );
    notifyListeners();

    try {
      final resp = await OmniBackendUniversal.executar(
        OmniBackendMethods.supportOpenTicket,
        args: {
          'passageiro_id': _passageiro.id,
          'passenger_id': _passageiro.id,
          'assunto': assunto.trim(),
          'detalhes': detalhes.trim(),
          'trip_id': effectiveTripId,
          'categoria': categoria,
          if (tripResumo != null && tripResumo.trim().isNotEmpty) 'trip_summary': tripResumo.trim(),
          if (valorContestado != null) 'contested_amount': valorContestado,
        },
      );

      if (resp.sucesso && resp.dados is Map) {
        final map = Map<String, dynamic>.from(resp.dados as Map);
        final remoteProto = (map['ticket_uid'] ?? map['protocol_code'] ?? '').toString().trim();
        final remoteStatus = (map['status'] ?? '').toString().trim();
        final updated = ticket.copyWith(
          protocolCode: remoteProto.isNotEmpty ? remoteProto : ticket.protocolCode,
          status: remoteStatus.isNotEmpty
              ? OmniSupportTicket.normalizarStatus(remoteStatus)
              : ticket.status,
          atualizadoEm: DateTime.now(),
        );
        final idx = _chamadosSuporte.indexWhere((t) => t.id == localId);
        if (idx >= 0) {
          _chamadosSuporte[idx] = updated;
          await _salvarChamadosLocais();
          notifyListeners();
        }
        ticket = updated;
      }
    } catch (_) {}

    return ticket;
  }

  /// Sincroniza chamados do passageiro com o backend WordPress/MySQL sem descartar protocolos locais
  Future<void> sincronizarChamadosSuporte() async {
    try {
      final resp = await OmniBackendUniversal.executar(
        OmniBackendMethods.supportListTickets,
        args: {
          'passenger_id': _passageiro.id,
          'passageiro_id': _passageiro.id,
        },
      );
      if (!resp.sucesso || resp.dados == null) return;

      final List<dynamic>? rawList;
      if (resp.dados is Map && (resp.dados as Map)['tickets'] is List) {
        rawList = (resp.dados as Map)['tickets'] as List;
      } else if (resp.dados is List) {
        rawList = resp.dados as List;
      } else {
        rawList = null;
      }
      if (rawList == null) return;

      final mergedByProto = <String, OmniSupportTicket>{
        for (final t in _chamadosSuporte) t.protocolCode: t,
      };
      for (final item in rawList) {
        if (item is! Map) continue;
        final remote = OmniSupportTicket.fromJson(Map<String, dynamic>.from(item));
        final existing = mergedByProto[remote.protocolCode];
        if (existing == null) {
          mergedByProto[remote.protocolCode] = remote;
        } else {
          mergedByProto[remote.protocolCode] = existing.copyWith(
            status: remote.status,
            respostaSuporte: remote.respostaSuporte ?? existing.respostaSuporte,
            tripResumo: remote.tripResumo ?? existing.tripResumo,
            valorContestado: remote.valorContestado ?? existing.valorContestado,
            atualizadoEm: remote.atualizadoEm.isAfter(existing.atualizadoEm)
                ? remote.atualizadoEm
                : existing.atualizadoEm,
          );
        }
      }

      _chamadosSuporte = mergedByProto.values.toList()
        ..sort((a, b) => b.atualizadoEm.compareTo(a.atualizadoEm));
      await _salvarChamadosLocais();
      notifyListeners();
    } catch (_) {}
  }

  /// Permite ao passageiro marcar um protocolo aberto como resolvido localmente
  Future<void> encerrarChamadoLocal(String ticketId) async {
    final idx = _chamadosSuporte.indexWhere((t) => t.id == ticketId || t.protocolCode == ticketId);
    if (idx < 0) return;
    final atual = _chamadosSuporte[idx];
    _chamadosSuporte[idx] = atual.copyWith(
      status: 'resolvido',
      atualizadoEm: DateTime.now(),
    );
    await _salvarChamadosLocais();
    notifyListeners();
  }

  void _adicionarNotificacao({
    required String titulo,
    required String mensagem,
    String? cupomAcao,
  }) {
    _notificacoes.insert(
      0,
      OmniNotificacao(
        id: 'notif_${DateTime.now().millisecondsSinceEpoch}',
        titulo: titulo,
        mensagem: mensagem,
        criadaEm: DateTime.now(),
        cupomAcao: cupomAcao,
      ),
    );
  }

  void marcarTodasNotificacoesLidas() {
    for (int i = 0; i < _notificacoes.length; i++) {
      _notificacoes[i] = _notificacoes[i].copyWith(lida: true);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _driversSub?.cancel();
    _campanhasSub?.cancel();
    _activeRideSub?.cancel();
    _chatSub?.cancel();
    _driverBehaviorSub?.cancel();
    _assignedDriverSub?.cancel();
    super.dispose();
  }
}
