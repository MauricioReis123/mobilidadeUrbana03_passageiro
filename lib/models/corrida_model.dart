import 'dart:math' as math;
import '../tools/mapas_service.dart';
import 'categoria_model.dart';
import 'motorista_model.dart';

/// Estados Oficiais da Corrida no Ecossistema OMNI
enum OmniStatusCorrida {
  solicitada,
  buscandoMotorista,
  aceita,
  aCaminhoEmbarque,
  aguardandoPassageiro,
  emAndamento,
  concluida,
  canceladaPassageiro,
  canceladaMotorista,
}

/// Preferências de Viagem (Conforto / Black / Particular)
class OmniPreferenciasViagem {
  final String temperatura; // 'Frio' | 'Ameno' | 'Sem preferência'
  final String conversa; // 'Prefiro silêncio' | 'Gosto de conversar' | 'Sem preferência'
  final bool precisaPortaMalas;

  const OmniPreferenciasViagem({
    this.temperatura = 'Sem preferência',
    this.conversa = 'Sem preferência',
    this.precisaPortaMalas = false,
  });

  bool get possuiCustomizacao =>
      temperatura != 'Sem preferência' || conversa != 'Sem preferência' || precisaPortaMalas;

  OmniPreferenciasViagem copyWith({
    String? temperatura,
    String? conversa,
    bool? precisaPortaMalas,
  }) {
    return OmniPreferenciasViagem(
      temperatura: temperatura ?? this.temperatura,
      conversa: conversa ?? this.conversa,
      precisaPortaMalas: precisaPortaMalas ?? this.precisaPortaMalas,
    );
  }

  Map<String, dynamic> toJson() => {
    'temperatura': temperatura,
    'conversa': conversa,
    'precisa_porta_malas': precisaPortaMalas,
  };

  factory OmniPreferenciasViagem.fromJson(Map<String, dynamic> json) {
    return OmniPreferenciasViagem(
      temperatura: (json['temperatura'] ?? 'Sem preferência').toString(),
      conversa: (json['conversa'] ?? 'Sem preferência').toString(),
      precisaPortaMalas: json['precisa_porta_malas'] == true,
    );
  }
}

/// Dados de Agendamento de Corrida (Ir agora vs. Mais tarde / Reserve)
class OmniAgendamentoCorrida {
  final DateTime dataHora;
  final bool porHorarioChegada; // false = Horário da partida, true = Horário de chegada

  const OmniAgendamentoCorrida({
    required this.dataHora,
    this.porHorarioChegada = false,
  });

  String get resumoCurto {
    final hh = dataHora.hour.toString().padLeft(2, '0');
    final mm = dataHora.minute.toString().padLeft(2, '0');
    final hoje = DateTime.now();
    final isHoje = dataHora.year == hoje.year && dataHora.month == hoje.month && dataHora.day == hoje.day;
    final diaStr = isHoje ? 'Hoje' : '${dataHora.day.toString().padLeft(2, '0')}/${dataHora.month.toString().padLeft(2, '0')}';
    return '$diaStr · $hh:$mm';
  }

  Map<String, dynamic> toJson() => {
    'data_hora': dataHora.toIso8601String(),
    'por_horario_chegada': porHorarioChegada,
  };

  factory OmniAgendamentoCorrida.fromJson(Map<String, dynamic> json) {
    final dt = DateTime.tryParse((json['data_hora'] ?? '').toString()) ??
        DateTime.now().add(const Duration(minutes: 30));
    return OmniAgendamentoCorrida(
      dataHora: dt,
      porHorarioChegada: json['por_horario_chegada'] == true,
    );
  }
}

/// Dados quando o passageiro solicita corrida para outra pessoa
class OmniPassageiroTerceiro {
  final String nome;
  final String telefone;

  const OmniPassageiroTerceiro({required this.nome, required this.telefone});

  Map<String, dynamic> toJson() => {
    'nome': nome,
    'telefone': telefone,
  };

  factory OmniPassageiroTerceiro.fromJson(Map<String, dynamic> json) {
    return OmniPassageiroTerceiro(
      nome: (json['nome'] ?? '').toString(),
      telefone: (json['telefone'] ?? '').toString(),
    );
  }
}

/// Item de Histórico / Destino Recente (Persistido em SharedPreferences)
class OmniDestinoRecente {
  final String titulo;
  final String subtitulo;
  final double distanciaKm;
  final bool precoAbaixoNormal;

  const OmniDestinoRecente({
    required this.titulo,
    required this.subtitulo,
    required this.distanciaKm,
    this.precoAbaixoNormal = false,
  });

  Map<String, dynamic> toJson() => {
    'titulo': titulo,
    'subtitulo': subtitulo,
    'distancia_km': distanciaKm,
    'preco_abaixo_normal': precoAbaixoNormal,
  };

  factory OmniDestinoRecente.fromJson(Map<String, dynamic> json) => OmniDestinoRecente(
    titulo: json['titulo'] ?? '',
    subtitulo: json['subtitulo'] ?? '',
    distanciaKm: (json['distancia_km'] as num?)?.toDouble() ?? 1.0,
    precoAbaixoNormal: json['preco_abaixo_normal'] == true,
  );
}

/// Dados da cobrança Pix associada
class OmniPixResumo {
  final String idTransacao;
  final String copiaECola;
  final String expiraEm;
  final String status; // 'pendente' | 'aprovado'

  const OmniPixResumo({
    required this.idTransacao,
    required this.copiaECola,
    required this.expiraEm,
    required this.status,
  });

  OmniPixResumo copyWith({String? status}) => OmniPixResumo(
    idTransacao: idTransacao,
    copiaECola: copiaECola,
    expiraEm: expiraEm,
    status: status ?? this.status,
  );

  Map<String, dynamic> toJson() => {
    'id_transacao': idTransacao,
    'copia_e_cola': copiaECola,
    'expira_em': expiraEm,
    'status': status,
  };

  factory OmniPixResumo.fromJson(Map<String, dynamic> json) => OmniPixResumo(
    idTransacao: (json['id_transacao'] ?? '').toString(),
    copiaECola: (json['copia_e_cola'] ?? '').toString(),
    expiraEm: (json['expira_em'] ?? '').toString(),
    status: (json['status'] ?? 'pendente').toString(),
  );
}

/// Modelo Completo de Corrida OMNI
class OmniCorridaModel {
  final String id;
  final String passageiroId;
  final String? motoristaId;
  final OmniMotoristaModel? motorista;
  final OmniCoordenada origem;
  final OmniCoordenada destino;
  final List<OmniCoordenada> paradas;
  final OmniCategoriaModel categoria;
  final double valorEstimado;
  final double? valorFinal;
  final String metodoPagamento; // 'pix', 'cartao', 'dinheiro'
  final String perfilPagamento; // 'pessoal' | 'corporativo'
  final bool usarSaldoCarteira;
  final String? cupomAplicado;
  final double descontoPercentual;
  final double descontoValorFixo;
  final OmniPreferenciasViagem preferencias;
  final OmniAgendamentoCorrida? agendamento;
  final OmniPassageiroTerceiro? passageiroTerceiro;
  final OmniStatusCorrida status;
  final String otpEmbarque;
  final double distanciaKm;
  final int tempoMinutos;
  final DateTime criadoEm;
  final DateTime? motoristaAceitouEm;
  final DateTime? aguardandoDesde;
  final int rodadasBusca;
  final String? shareToken;
  final String? shareUrl;
  final OmniPixResumo? pixCobranca;
  final String? cartaoId;
  final String? cartaoResumo;
  final double valorAbatidoCarteira;
  final double valorCobradoMetodo;
  final double taxaEspera;
  final String statusPagamento; // 'aprovado' | 'pendente' | 'parcial_carteira' | 'acerto_motorista'
  final double distanciaDeslocadaMotoristaKm;
  final OmniCoordenada? motoristaPosicaoAceite;
  final bool emCorridaEncadeada;
  final bool finalizandoCorridaAnterior;
  final String? estadoFilaMotorista;
  final String? corridaAnteriorId;
  final double? corridaAnteriorKmRestantes;
  final int? corridaAnteriorEtaMinutos;
  final String? eventoComportamentoMotorista;
  final String? mensagemComportamentoMotorista;
  final DateTime? comportamentoAtualizadoEm;
  final double? velocidadeMotoristaKmh;
  final double? direcaoMotoristaGraus;
  final bool? motoristaOnlineAgora;

  OmniCorridaModel({
    required this.id,
    required this.passageiroId,
    this.motoristaId,
    this.motorista,
    required this.origem,
    required this.destino,
    this.paradas = const [],
    required this.categoria,
    required this.valorEstimado,
    this.valorFinal,
    required this.metodoPagamento,
    this.perfilPagamento = 'pessoal',
    this.usarSaldoCarteira = false,
    this.cupomAplicado,
    this.descontoPercentual = 0.0,
    this.descontoValorFixo = 0.0,
    this.preferencias = const OmniPreferenciasViagem(),
    this.agendamento,
    this.passageiroTerceiro,
    required this.status,
    required this.otpEmbarque,
    required this.distanciaKm,
    required this.tempoMinutos,
    required this.criadoEm,
    this.motoristaAceitouEm,
    this.aguardandoDesde,
    this.rodadasBusca = 1,
    this.shareToken,
    this.shareUrl,
    this.pixCobranca,
    this.cartaoId,
    this.cartaoResumo,
    this.valorAbatidoCarteira = 0.0,
    double? valorCobradoMetodo,
    this.taxaEspera = 0.0,
    this.statusPagamento = 'pendente',
    this.distanciaDeslocadaMotoristaKm = 0.0,
    this.motoristaPosicaoAceite,
    this.emCorridaEncadeada = false,
    this.finalizandoCorridaAnterior = false,
    this.estadoFilaMotorista,
    this.corridaAnteriorId,
    this.corridaAnteriorKmRestantes,
    this.corridaAnteriorEtaMinutos,
    this.eventoComportamentoMotorista,
    this.mensagemComportamentoMotorista,
    this.comportamentoAtualizadoEm,
    this.velocidadeMotoristaKmh,
    this.direcaoMotoristaGraus,
    this.motoristaOnlineAgora,
  }) : valorCobradoMetodo = valorCobradoMetodo ??
            ((valorFinal ?? valorEstimado) - valorAbatidoCarteira)
                .clamp(0.0, double.infinity);

  double get taxaParadas => paradas.length * 1.50;

  static const double _kmDeslocamentoMinimoComCusto = 0.30;

  bool get motoristaJaTeveCustoDeslocamento =>
      distanciaDeslocadaMotoristaKm >= _kmDeslocamentoMinimoComCusto;

  double _calcularTaxaFlexivelDeslocamento(double baseValor) {
    final bool aguardando = status == OmniStatusCorrida.aguardandoPassageiro;
    final double minimo = aguardando ? 6.00 : 4.00;
    final double rawTeto = math.max(baseValor * 0.65, aguardando ? 18.0 : 15.0);
    final double teto = math.max(minimo, math.min(rawTeto, math.max(baseValor, minimo)));
    final double porDistancia = 3.50 + (distanciaDeslocadaMotoristaKm * 1.90);
    final double percentualBase = baseValor * (aguardando ? 0.25 : 0.20);
    final double taxa = math.max(porDistancia, percentualBase).clamp(minimo, teto);
    return double.parse(taxa.toStringAsFixed(2));
  }

  /// Calcula a taxa prevista de cancelamento de acordo com estágio, deslocamento real do motorista e motivo
  double calcularTaxaCancelamento({String? motivo, DateTime? referenciaAgora}) {
    final agora = referenciaAgora ?? DateTime.now();
    final normMotivo = (motivo ?? '').toLowerCase();

    if (status == OmniStatusCorrida.solicitada ||
        status == OmniStatusCorrida.buscandoMotorista ||
        status == OmniStatusCorrida.concluida ||
        status == OmniStatusCorrida.canceladaPassageiro ||
        status == OmniStatusCorrida.canceladaMotorista) {
      return 0.0;
    }

    final baseValor = valorFinal ?? valorEstimado;

    if (status == OmniStatusCorrida.emAndamento) {
      final taxa = (baseValor * 0.50).clamp(8.0, baseValor < 8.0 ? 8.0 : baseValor);
      return double.parse(taxa.toStringAsFixed(2));
    }

    final bool teveDeslocamento = motoristaJaTeveCustoDeslocamento;
    final bool motivoDemora = normMotivo.contains('demorando muito');
    final bool motivoMotoristaPediu = normMotivo.contains('motorista pediu');

    if (status == OmniStatusCorrida.aguardandoPassageiro) {
      if (motivoMotoristaPediu && !teveDeslocamento) {
        return 0.0;
      }
      return _calcularTaxaFlexivelDeslocamento(baseValor);
    }

    if (status == OmniStatusCorrida.aceita || status == OmniStatusCorrida.aCaminhoEmbarque) {
      final refAceite = motoristaAceitouEm ?? criadoEm;
      final segundosDesdeAceite = agora.difference(refAceite).inSeconds;

      if (motivoDemora) {
        // Se o motorista já se deslocou >= 300m dentro de um tempo razoável (<= 6 min), teve custo real
        if (teveDeslocamento && segundosDesdeAceite <= 360) {
          return _calcularTaxaFlexivelDeslocamento(baseValor);
        }
        return 0.0;
      }

      if (motivoMotoristaPediu) {
        // Evita prejuízo ao motorista caso já tenha rodado >= 300m até o passageiro
        if (teveDeslocamento) {
          return _calcularTaxaFlexivelDeslocamento(baseValor);
        }
        return 0.0;
      }

      if (segundosDesdeAceite <= 120 && !teveDeslocamento) {
        return 0.0;
      }
      return _calcularTaxaFlexivelDeslocamento(baseValor);
    }

    return 0.0;
  }

  /// Explica a regra de isenção ou cobrança de cancelamento para o passageiro
  String descreverRegraCancelamento({String? motivo, DateTime? referenciaAgora}) {
    final agora = referenciaAgora ?? DateTime.now();
    final normMotivo = (motivo ?? '').toLowerCase();
    final bool teveDeslocamento = motoristaJaTeveCustoDeslocamento;
    final String kmStr = distanciaDeslocadaMotoristaKm.toStringAsFixed(2);

    if (status == OmniStatusCorrida.solicitada || status == OmniStatusCorrida.buscandoMotorista) {
      return 'Cancelamento gratuito enquanto procuramos um motorista parceiro.';
    }

    if (status == OmniStatusCorrida.emAndamento) {
      return 'Viagem já iniciada: o cancelamento aplica cobrança proporcional pelo trajeto realizado.';
    }

    if (status == OmniStatusCorrida.aguardandoPassageiro) {
      if (normMotivo.contains('motorista pediu')) {
        if (!teveDeslocamento) {
          return 'Isenção aplicada mediante auditoria no pedido do motorista.';
        }
        return 'O motorista já se deslocou $kmStr km e chegou ao embarque; taxa protege o deslocamento (sujeita a estorno após auditoria).';
      }
      return teveDeslocamento
          ? 'Motorista já percorreu $kmStr km e chegou ao ponto de embarque; taxa flexível cobre o deslocamento.'
          : 'O motorista já chegou ao ponto de embarque; o cancelamento aplica taxa de deslocamento.';
    }

    if (status == OmniStatusCorrida.aceita || status == OmniStatusCorrida.aCaminhoEmbarque) {
      final refAceite = motoristaAceitouEm ?? criadoEm;
      final segundosDesdeAceite = agora.difference(refAceite).inSeconds;

      if (normMotivo.contains('demorando muito')) {
        if (teveDeslocamento && segundosDesdeAceite <= 360) {
          return 'O motorista já percorreu $kmStr km em direção ao embarque; taxa flexível compensa o deslocamento.';
        }
        return 'Isenção aplicada por demora ou falta de deslocamento do motorista até o momento.';
      }

      if (normMotivo.contains('motorista pediu')) {
        if (teveDeslocamento) {
          return 'O motorista já se deslocou $kmStr km até você; taxa flexível protege o custo de trajeto (sujeita a estorno em auditoria).';
        }
        return 'Isenção aplicada para solicitação do motorista sem deslocamento relevante.';
      }

      if (teveDeslocamento) {
        return 'O motorista já percorreu $kmStr km até você; taxa flexível proporcional cobre a despesa de deslocamento.';
      }

      final segundosRestantes = 120 - segundosDesdeAceite;
      if (segundosRestantes > 0) {
        return 'Você ainda tem ${segundosRestantes}s de tolerância gratuita enquanto o motorista não iniciou o deslocamento.';
      }
      return 'A tolerância gratuita de 2 min após o aceite expirou; taxa cobre o deslocamento do motorista.';
    }

    return 'Consulte os termos de cancelamento OMNI.';
  }

  OmniCorridaModel copyWith({
    OmniStatusCorrida? status,
    String? motoristaId,
    OmniMotoristaModel? motorista,
    OmniCategoriaModel? categoria,
    double? valorEstimado,
    double? valorFinal,
    OmniCoordenada? destino,
    List<OmniCoordenada>? paradas,
    double? distanciaKm,
    int? tempoMinutos,
    DateTime? motoristaAceitouEm,
    DateTime? aguardandoDesde,
    int? rodadasBusca,
    String? shareToken,
    String? shareUrl,
    OmniPixResumo? pixCobranca,
    String? cartaoId,
    String? cartaoResumo,
    double? valorAbatidoCarteira,
    double? valorCobradoMetodo,
    double? taxaEspera,
    String? statusPagamento,
    double? distanciaDeslocadaMotoristaKm,
    OmniCoordenada? motoristaPosicaoAceite,
    bool? emCorridaEncadeada,
    bool? finalizandoCorridaAnterior,
    String? estadoFilaMotorista,
    String? corridaAnteriorId,
    double? corridaAnteriorKmRestantes,
    int? corridaAnteriorEtaMinutos,
    String? eventoComportamentoMotorista,
    String? mensagemComportamentoMotorista,
    DateTime? comportamentoAtualizadoEm,
    double? velocidadeMotoristaKmh,
    double? direcaoMotoristaGraus,
    bool? motoristaOnlineAgora,
  }) {
    return OmniCorridaModel(
      id: id,
      passageiroId: passageiroId,
      motoristaId: motorista?.id ?? motoristaId ?? this.motoristaId,
      motorista: motorista ?? this.motorista,
      origem: origem,
      destino: destino ?? this.destino,
      paradas: paradas ?? this.paradas,
      categoria: categoria ?? this.categoria,
      valorEstimado: valorEstimado ?? this.valorEstimado,
      valorFinal: valorFinal ?? this.valorFinal,
      metodoPagamento: metodoPagamento,
      perfilPagamento: perfilPagamento,
      usarSaldoCarteira: usarSaldoCarteira,
      cupomAplicado: cupomAplicado,
      descontoPercentual: descontoPercentual,
      descontoValorFixo: descontoValorFixo,
      preferencias: preferencias,
      agendamento: agendamento,
      passageiroTerceiro: passageiroTerceiro,
      status: status ?? this.status,
      otpEmbarque: otpEmbarque,
      distanciaKm: distanciaKm ?? this.distanciaKm,
      tempoMinutos: tempoMinutos ?? this.tempoMinutos,
      criadoEm: criadoEm,
      motoristaAceitouEm: motoristaAceitouEm ?? this.motoristaAceitouEm,
      aguardandoDesde: aguardandoDesde ?? this.aguardandoDesde,
      rodadasBusca: rodadasBusca ?? this.rodadasBusca,
      shareToken: shareToken ?? this.shareToken,
      shareUrl: shareUrl ?? this.shareUrl,
      pixCobranca: pixCobranca ?? this.pixCobranca,
      cartaoId: cartaoId ?? this.cartaoId,
      cartaoResumo: cartaoResumo ?? this.cartaoResumo,
      valorAbatidoCarteira: valorAbatidoCarteira ?? this.valorAbatidoCarteira,
      valorCobradoMetodo: valorCobradoMetodo ?? this.valorCobradoMetodo,
      taxaEspera: taxaEspera ?? this.taxaEspera,
      statusPagamento: statusPagamento ?? this.statusPagamento,
      distanciaDeslocadaMotoristaKm:
          distanciaDeslocadaMotoristaKm ?? this.distanciaDeslocadaMotoristaKm,
      motoristaPosicaoAceite: motoristaPosicaoAceite ?? this.motoristaPosicaoAceite,
      emCorridaEncadeada: emCorridaEncadeada ?? this.emCorridaEncadeada,
      finalizandoCorridaAnterior:
          finalizandoCorridaAnterior ?? this.finalizandoCorridaAnterior,
      estadoFilaMotorista: estadoFilaMotorista ?? this.estadoFilaMotorista,
      corridaAnteriorId: corridaAnteriorId ?? this.corridaAnteriorId,
      corridaAnteriorKmRestantes:
          corridaAnteriorKmRestantes ?? this.corridaAnteriorKmRestantes,
      corridaAnteriorEtaMinutos:
          corridaAnteriorEtaMinutos ?? this.corridaAnteriorEtaMinutos,
      eventoComportamentoMotorista:
          eventoComportamentoMotorista ?? this.eventoComportamentoMotorista,
      mensagemComportamentoMotorista:
          mensagemComportamentoMotorista ?? this.mensagemComportamentoMotorista,
      comportamentoAtualizadoEm:
          comportamentoAtualizadoEm ?? this.comportamentoAtualizadoEm,
      velocidadeMotoristaKmh: velocidadeMotoristaKmh ?? this.velocidadeMotoristaKmh,
      direcaoMotoristaGraus: direcaoMotoristaGraus ?? this.direcaoMotoristaGraus,
      motoristaOnlineAgora: motoristaOnlineAgora ?? this.motoristaOnlineAgora,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'passageiro_id': passageiroId,
    'motorista_id': motoristaId,
    if (motorista != null) 'motorista': motorista!.toJson(),
    'origem': origem.toJson(),
    'destino': destino.toJson(),
    'paradas': paradas.map((p) => p.toJson()).toList(),
    'categoria_id': categoria.id,
    'valor_estimado': valorEstimado,
    'valor_final': valorFinal,
    'metodo_pagamento': metodoPagamento,
    'perfil_pagamento': perfilPagamento,
    'usar_saldo_carteira': usarSaldoCarteira,
    'cupom_aplicado': cupomAplicado,
    'desconto_percentual': descontoPercentual,
    'desconto_valor_fixo': descontoValorFixo,
    'preferencias': preferencias.toJson(),
    if (agendamento != null) 'agendamento': agendamento!.toJson(),
    if (passageiroTerceiro != null) 'passageiro_terceiro': passageiroTerceiro!.toJson(),
    'status': status.name,
    'otp_embarque': otpEmbarque,
    'distancia_km': distanciaKm,
    'tempo_minutos': tempoMinutos,
    'criado_em': criadoEm.toIso8601String(),
    if (motoristaAceitouEm != null) 'motorista_aceitou_em': motoristaAceitouEm!.toIso8601String(),
    if (aguardandoDesde != null) 'aguardando_desde': aguardandoDesde!.toIso8601String(),
    'rodadas_busca': rodadasBusca,
    if (shareToken != null) 'share_token': shareToken,
    if (shareUrl != null) 'share_url': shareUrl,
    if (pixCobranca != null) 'pix_cobranca': pixCobranca!.toJson(),
    if (cartaoId != null) 'cartao_id': cartaoId,
    if (cartaoResumo != null) 'cartao_resumo': cartaoResumo,
    'valor_abatido_carteira': valorAbatidoCarteira,
    'valor_cobrado_metodo': valorCobradoMetodo,
    'taxa_espera': taxaEspera,
    'status_pagamento': statusPagamento,
    'distancia_deslocada_motorista_km': distanciaDeslocadaMotoristaKm,
    if (motoristaPosicaoAceite != null)
      'motorista_posicao_aceite': motoristaPosicaoAceite!.toJson(),
    'em_corrida_encadeada': emCorridaEncadeada,
    'finalizando_corrida_anterior': finalizandoCorridaAnterior,
    if (estadoFilaMotorista != null) 'estado_fila_motorista': estadoFilaMotorista,
    if (corridaAnteriorId != null) 'corrida_anterior_id': corridaAnteriorId,
    if (corridaAnteriorKmRestantes != null)
      'corrida_anterior_km_restantes': corridaAnteriorKmRestantes,
    if (corridaAnteriorEtaMinutos != null)
      'corrida_anterior_eta_minutos': corridaAnteriorEtaMinutos,
    if (eventoComportamentoMotorista != null)
      'evento_comportamento_motorista': eventoComportamentoMotorista,
    if (mensagemComportamentoMotorista != null)
      'mensagem_comportamento_motorista': mensagemComportamentoMotorista,
    if (comportamentoAtualizadoEm != null)
      'comportamento_atualizado_em': comportamentoAtualizadoEm!.toIso8601String(),
    if (velocidadeMotoristaKmh != null) 'velocidade_motorista_kmh': velocidadeMotoristaKmh,
    if (direcaoMotoristaGraus != null) 'direcao_motorista_graus': direcaoMotoristaGraus,
    if (motoristaOnlineAgora != null) 'motorista_online_agora': motoristaOnlineAgora,
  };

  static bool ehStatusAtivo(OmniStatusCorrida s) =>
      s != OmniStatusCorrida.concluida &&
      s != OmniStatusCorrida.canceladaPassageiro &&
      s != OmniStatusCorrida.canceladaMotorista;

  static bool ehStatusBrutoAtivo(String raw) {
    final s = parseStatusCorrida(raw);
    return ehStatusAtivo(s);
  }

  static OmniStatusCorrida parseStatusCorrida(String? rawStatus) {
    final norm = (rawStatus ?? '').trim();
    if (norm.isEmpty) return OmniStatusCorrida.buscandoMotorista;
    final lower = norm.toLowerCase();
    for (final val in OmniStatusCorrida.values) {
      if (val.name.toLowerCase() == lower) return val;
    }
    switch (norm.toUpperCase()) {
      case 'ACCEPTED':
        return OmniStatusCorrida.aceita;
      case 'DRIVER_EN_ROUTE':
        return OmniStatusCorrida.aCaminhoEmbarque;
      case 'DRIVER_ARRIVED':
      case 'BOARDING_CONFIRMED':
        return OmniStatusCorrida.aguardandoPassageiro;
      case 'IN_PROGRESS':
      case 'TRIP_IN_PROGRESS':
        return OmniStatusCorrida.emAndamento;
      case 'COMPLETED':
        return OmniStatusCorrida.concluida;
      case 'CANCELLED_BY_PASSENGER':
      case 'CANCELLED':
        return OmniStatusCorrida.canceladaPassageiro;
      case 'CANCELLED_BY_DRIVER':
      case 'DECLINED':
        return OmniStatusCorrida.canceladaMotorista;
      case 'SEARCHING':
      case 'SEARCHING_DRIVER':
      case 'DISPATCHING':
      case 'REQUESTED':
      default:
        return OmniStatusCorrida.buscandoMotorista;
    }
  }

  static OmniCategoriaModel _resolverCategoria(dynamic rawCatId) {
    final str = (rawCatId ?? '').toString().trim();
    final lower = str.toLowerCase();
    for (final c in OmniCategoriaModel.categoriasPadrao) {
      if (c.id.toLowerCase() == lower || c.nome.toLowerCase() == lower) return c;
    }
    if (lower.contains('confort') || lower.contains('comfort')) {
      return OmniCategoriaModel.categoriasPadrao[1];
    }
    if (lower.contains('moto')) return OmniCategoriaModel.categoriasPadrao[2];
    if (lower.contains('envio') || lower.contains('delivery')) {
      return OmniCategoriaModel.categoriasPadrao[3];
    }
    if (lower.contains('black')) return OmniCategoriaModel.categoriasPadrao[4];
    if (lower.contains('partic')) return OmniCategoriaModel.categoriasPadrao[5];
    return OmniCategoriaModel.categoriasPadrao.first;
  }

  static DateTime? _parseDateAny(dynamic v) {
    if (v == null) return null;
    if (v is num) {
      final ms = v > 100000000000 ? v.toInt() : (v.toInt() * 1000);
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    final numVal = int.tryParse(s);
    if (numVal != null) {
      final ms = numVal > 100000000000 ? numVal : (numVal * 1000);
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }
    return DateTime.tryParse(s);
  }

  factory OmniCorridaModel.fromJson(Map<String, dynamic> json) {
    OmniCoordenada parseCoord(dynamic raw, {String fallbackAddr = ''}) {
      if (raw is Map) {
        final m = Map<String, dynamic>.from(raw);
        final lat = (m['lat'] as num?)?.toDouble() ?? 0.0;
        final lng = (m['lng'] as num?)?.toDouble() ?? 0.0;
        final addr = (m['endereco'] ?? m['address'] ?? fallbackAddr).toString();
        return OmniCoordenada(lat: lat, lng: lng, endereco: addr.isNotEmpty ? addr : null);
      }
      return OmniCoordenada(lat: 0.0, lng: 0.0, endereco: fallbackAddr.isNotEmpty ? fallbackAddr : null);
    }

    final rawOrigem = json['origem'] ?? json['origin'];
    final rawDestino = json['destino'] ?? json['destination'];
    final rawParadas = json['paradas'] ?? json['waypoints'];
    final paradasList = <OmniCoordenada>[];
    if (rawParadas is List) {
      for (final item in rawParadas) {
        if (item is Map) {
          paradasList.add(parseCoord(item));
        }
      }
    }

    OmniMotoristaModel? motoristaObj;
    if (json['motorista'] is Map) {
      motoristaObj = OmniMotoristaModel.fromJson(Map<String, dynamic>.from(json['motorista'] as Map));
    } else if (json['driver'] is Map || (json['driver_id'] ?? '').toString().isNotEmpty) {
      final drv = json['driver'] is Map
          ? Map<String, dynamic>.from(json['driver'] as Map)
          : <String, dynamic>{};
      final veh = json['vehicle'] is Map
          ? Map<String, dynamic>.from(json['vehicle'] as Map)
          : (drv['vehicle'] is Map ? Map<String, dynamic>.from(drv['vehicle'] as Map) : <String, dynamic>{});
      final drvLoc = json['driver_location'] is Map
          ? Map<String, dynamic>.from(json['driver_location'] as Map)
          : <String, dynamic>{};
      final did = (json['driver_id'] ?? json['motorista_id'] ?? drv['driver_id'] ?? drv['id'] ?? '').toString().trim();
      if (did.isNotEmpty) {
        motoristaObj = OmniMotoristaModel(
          id: did,
          nome: (drv['name'] ?? drv['full_name'] ?? drv['nome'] ?? json['driver_name'] ?? 'Motorista OMNI').toString(),
          fotoUrl: (drv['photo_url'] ?? drv['foto_url'] ?? '').toString(),
          telefone: (drv['phone'] ?? drv['phone_masked'] ?? drv['telefone'] ?? '').toString(),
          avaliacao: (drv['rating'] as num?)?.toDouble() ?? (drv['avaliacao'] as num?)?.toDouble() ?? 5.0,
          totalViagens: (drv['total_trips'] as num?)?.toInt() ?? 0,
          modeloVeiculo: (veh['model'] ?? veh['modelo'] ?? drv['vehicle_model'] ?? 'Veículo OMNI').toString(),
          corVeiculo: (veh['color'] ?? veh['cor'] ?? drv['vehicle_color'] ?? 'Padrão OMNI').toString(),
          placaVeiculo: (veh['plate'] ?? veh['placa'] ?? drv['plate'] ?? '---').toString(),
          categoria: (json['categoria_id'] ?? json['category'] ?? 'omni_pop').toString(),
          lat: (drvLoc['lat'] as num?)?.toDouble() ?? (drv['lat'] as num?)?.toDouble() ?? -23.562,
          lng: (drvLoc['lng'] as num?)?.toDouble() ?? (drv['lng'] as num?)?.toDouble() ?? -46.654,
          distanciaMinutos: (json['eta_minutes'] as num?)?.toInt() ?? 4,
        );
      }
    }

    final double estim = (json['valor_estimado'] as num?)?.toDouble() ??
        (json['estimated_fare'] as num?)?.toDouble() ??
        (json['fare'] as num?)?.toDouble() ??
        18.0;

    return OmniCorridaModel(
      id: (json['id'] ?? json['trip_id'] ?? '').toString(),
      passageiroId: (json['passageiro_id'] ?? json['passenger_id'] ?? '').toString(),
      motoristaId: (json['motorista_id'] ?? json['driver_id'] ?? motoristaObj?.id)?.toString(),
      motorista: motoristaObj,
      origem: parseCoord(rawOrigem, fallbackAddr: (json['origin_address'] ?? '').toString()),
      destino: parseCoord(rawDestino, fallbackAddr: (json['destination_address'] ?? '').toString()),
      paradas: paradasList,
      categoria: _resolverCategoria(json['categoria_id'] ?? json['category']),
      valorEstimado: estim,
      valorFinal: (json['valor_final'] as num?)?.toDouble() ?? (json['final_fare'] as num?)?.toDouble(),
      metodoPagamento: (json['metodo_pagamento'] ?? json['payment_method'] ?? 'pix').toString(),
      perfilPagamento: (json['perfil_pagamento'] ?? 'pessoal').toString(),
      usarSaldoCarteira: json['usar_saldo_carteira'] == true,
      cupomAplicado: json['cupom_aplicado']?.toString(),
      descontoPercentual: (json['desconto_percentual'] as num?)?.toDouble() ?? 0.0,
      descontoValorFixo: (json['desconto_valor_fixo'] as num?)?.toDouble() ?? 0.0,
      preferencias: json['preferencias'] is Map
          ? OmniPreferenciasViagem.fromJson(Map<String, dynamic>.from(json['preferencias'] as Map))
          : const OmniPreferenciasViagem(),
      agendamento: json['agendamento'] is Map
          ? OmniAgendamentoCorrida.fromJson(Map<String, dynamic>.from(json['agendamento'] as Map))
          : null,
      passageiroTerceiro: json['passageiro_terceiro'] is Map
          ? OmniPassageiroTerceiro.fromJson(Map<String, dynamic>.from(json['passageiro_terceiro'] as Map))
          : null,
      status: () {
        final rawSt = (json['status'] ?? '').toString();
        final parsed = parseStatusCorrida(rawSt);
        if (parsed == OmniStatusCorrida.canceladaPassageiro &&
            rawSt.trim().toUpperCase() == 'CANCELLED') {
          final cb = (json['cancelled_by'] ?? '').toString().trim().toLowerCase();
          if (cb == 'driver' || cb == 'motorista' || cb == 'admin') {
            return OmniStatusCorrida.canceladaMotorista;
          }
        }
        return parsed;
      }(),
      otpEmbarque: (json['otp_embarque'] ?? json['otp_code'] ?? '4829').toString(),
      distanciaKm: (json['distancia_km'] as num?)?.toDouble() ??
          (json['distance_km'] as num?)?.toDouble() ??
          0.0,
      tempoMinutos: (json['tempo_minutos'] as num?)?.toInt() ??
          (json['eta_minutes'] as num?)?.toInt() ??
          5,
      criadoEm: _parseDateAny(json['criado_em'] ?? json['created_at']) ?? DateTime.now(),
      motoristaAceitouEm: _parseDateAny(json['motorista_aceitou_em'] ?? json['accepted_at']),
      aguardandoDesde: _parseDateAny(json['aguardando_desde']),
      rodadasBusca: (json['rodadas_busca'] as num?)?.toInt() ?? 1,
      shareToken: json['share_token']?.toString(),
      shareUrl: json['share_url']?.toString(),
      pixCobranca: json['pix_cobranca'] is Map
          ? OmniPixResumo.fromJson(Map<String, dynamic>.from(json['pix_cobranca'] as Map))
          : null,
      cartaoId: json['cartao_id']?.toString(),
      cartaoResumo: json['cartao_resumo']?.toString(),
      valorAbatidoCarteira: (json['valor_abatido_carteira'] as num?)?.toDouble() ?? 0.0,
      valorCobradoMetodo: (json['valor_cobrado_metodo'] as num?)?.toDouble(),
      taxaEspera: (json['taxa_espera'] as num?)?.toDouble() ?? 0.0,
      statusPagamento: (json['status_pagamento'] ?? 'pendente').toString(),
      distanciaDeslocadaMotoristaKm:
          (json['distancia_deslocada_motorista_km'] as num?)?.toDouble() ?? 0.0,
      motoristaPosicaoAceite: json['motorista_posicao_aceite'] is Map
          ? parseCoord(json['motorista_posicao_aceite'])
          : null,
      emCorridaEncadeada:
          json['em_corrida_encadeada'] == true || json['chained_trip'] == true,
      finalizandoCorridaAnterior:
          json['finalizando_corrida_anterior'] == true || json['finishing_previous_trip'] == true,
      estadoFilaMotorista:
          (json['estado_fila_motorista'] ?? json['driver_queue_state'])?.toString(),
      corridaAnteriorId:
          (json['corrida_anterior_id'] ?? json['previous_trip_id'])?.toString(),
      corridaAnteriorKmRestantes:
          (json['corrida_anterior_km_restantes'] as num?)?.toDouble() ??
              (json['previous_trip_remaining_km'] as num?)?.toDouble(),
      corridaAnteriorEtaMinutos:
          (json['corrida_anterior_eta_minutes'] as num?)?.toInt() ??
              (json['corrida_anterior_eta_minutos'] as num?)?.toInt() ??
              (json['previous_trip_eta_minutes'] as num?)?.toInt(),
      eventoComportamentoMotorista:
          (json['evento_comportamento_motorista'] ?? json['driver_behavior_event'])?.toString(),
      mensagemComportamentoMotorista:
          (json['mensagem_comportamento_motorista'] ?? json['driver_status_message'])?.toString(),
      comportamentoAtualizadoEm:
          _parseDateAny(json['comportamento_atualizado_em']),
      velocidadeMotoristaKmh:
          (json['velocidade_motorista_kmh'] as num?)?.toDouble() ??
              (json['speed_kmh'] as num?)?.toDouble(),
      direcaoMotoristaGraus:
          (json['direcao_motorista_graus'] as num?)?.toDouble() ??
              (json['bearing'] as num?)?.toDouble(),
      motoristaOnlineAgora: json['motorista_online_agora'] as bool?,
    );
  }
}
