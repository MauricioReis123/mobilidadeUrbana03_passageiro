import 'corrida_model.dart';

/// Contato de confiança cadastrado pelo passageiro para compartilhamento de rota e emergências
class OmniContatoConfianca {
  final String id;
  final String nome;
  final String telefone;
  final bool enviarAuto;

  const OmniContatoConfianca({
    required this.id,
    required this.nome,
    required this.telefone,
    this.enviarAuto = true,
  });

  String get telefoneLimpo => telefone.replaceAll(RegExp(r'\D'), '');

  String get telefoneWhatsapp {
    final digits = telefoneLimpo;
    if (digits.isEmpty) return '';
    if (digits.startsWith('55') && digits.length >= 12) return digits;
    if (digits.length == 10 || digits.length == 11) return '55$digits';
    return digits;
  }

  OmniContatoConfianca copyWith({
    String? id,
    String? nome,
    String? telefone,
    bool? enviarAuto,
  }) {
    return OmniContatoConfianca(
      id: id ?? this.id,
      nome: nome ?? this.nome,
      telefone: telefone ?? this.telefone,
      enviarAuto: enviarAuto ?? this.enviarAuto,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'nome': nome,
    'telefone': telefone,
    'enviar_auto': enviarAuto,
  };

  factory OmniContatoConfianca.fromJson(Map<String, dynamic> json) => OmniContatoConfianca(
    id: (json['id'] ?? 'ctc_${DateTime.now().millisecondsSinceEpoch}').toString(),
    nome: (json['nome'] ?? '').toString(),
    telefone: (json['telefone'] ?? '').toString(),
    enviarAuto: json['enviar_auto'] != false,
  );
}

/// Configurações e Preferências Definitivas do Passageiro OMNI (persistidas em cache + MySQL)
class OmniPassengerSettings {
  final String metodoPagamentoPadrao; // 'pix' | 'cartao' | 'dinheiro'
  final String? cartaoPadraoId;
  final String perfilPagamentoPadrao; // 'pessoal' | 'corporativo'
  final bool usarSaldoCarteiraPadrao;
  final String categoriaFavoritaId; // 'omni_pop' | 'omni_conforto' | 'omni_black' | 'omni_moto' | 'omni_envios'
  final OmniPreferenciasViagem preferenciasViagem;
  final bool notificacoesPushAtivas;
  final bool receberPromocoes;
  final bool viajaComPet;
  final bool embarqueAssistido;
  final bool compartilharRotaAuto;
  final String contatoEmergenciaNome;
  final String contatoEmergenciaTelefone;
  final List<OmniContatoConfianca> contatosConfianca;
  final String observacoesMotoristaPadrao;

  const OmniPassengerSettings({
    this.metodoPagamentoPadrao = 'pix',
    this.cartaoPadraoId,
    this.perfilPagamentoPadrao = 'pessoal',
    this.usarSaldoCarteiraPadrao = false,
    this.categoriaFavoritaId = 'omni_pop',
    this.preferenciasViagem = const OmniPreferenciasViagem(),
    this.notificacoesPushAtivas = true,
    this.receberPromocoes = true,
    this.viajaComPet = false,
    this.embarqueAssistido = false,
    this.compartilharRotaAuto = false,
    this.contatoEmergenciaNome = '',
    this.contatoEmergenciaTelefone = '',
    this.contatosConfianca = const [],
    this.observacoesMotoristaPadrao = '',
  });

  /// Retorna a lista efetiva de contatos de confiança, mantendo compatibilidade com o campo legado
  List<OmniContatoConfianca> get contatosEfetivos {
    if (contatosConfianca.isNotEmpty) {
      return contatosConfianca;
    }
    if (contatoEmergenciaNome.trim().isNotEmpty || contatoEmergenciaTelefone.trim().isNotEmpty) {
      return [
        OmniContatoConfianca(
          id: 'ctc_legacy_1',
          nome: contatoEmergenciaNome.trim().isNotEmpty
              ? contatoEmergenciaNome.trim()
              : 'Contato de confiança',
          telefone: contatoEmergenciaTelefone.trim(),
          enviarAuto: true,
        ),
      ];
    }
    return const [];
  }

  String get metodoPagamentoLegivel {
    switch (metodoPagamentoPadrao) {
      case 'cartao':
        return 'Cartão de Crédito/Débito';
      case 'dinheiro':
        return 'Na hora (Dinheiro/Pix)';
      default:
        return 'PIX Instantâneo';
    }
  }

  OmniPassengerSettings copyWith({
    String? metodoPagamentoPadrao,
    String? cartaoPadraoId,
    bool clearCartaoPadrao = false,
    String? perfilPagamentoPadrao,
    bool? usarSaldoCarteiraPadrao,
    String? categoriaFavoritaId,
    OmniPreferenciasViagem? preferenciasViagem,
    bool? notificacoesPushAtivas,
    bool? receberPromocoes,
    bool? viajaComPet,
    bool? embarqueAssistido,
    bool? compartilharRotaAuto,
    String? contatoEmergenciaNome,
    String? contatoEmergenciaTelefone,
    List<OmniContatoConfianca>? contatosConfianca,
    String? observacoesMotoristaPadrao,
  }) {
    return OmniPassengerSettings(
      metodoPagamentoPadrao: metodoPagamentoPadrao ?? this.metodoPagamentoPadrao,
      cartaoPadraoId: clearCartaoPadrao ? null : (cartaoPadraoId ?? this.cartaoPadraoId),
      perfilPagamentoPadrao: perfilPagamentoPadrao ?? this.perfilPagamentoPadrao,
      usarSaldoCarteiraPadrao: usarSaldoCarteiraPadrao ?? this.usarSaldoCarteiraPadrao,
      categoriaFavoritaId: categoriaFavoritaId ?? this.categoriaFavoritaId,
      preferenciasViagem: preferenciasViagem ?? this.preferenciasViagem,
      notificacoesPushAtivas: notificacoesPushAtivas ?? this.notificacoesPushAtivas,
      receberPromocoes: receberPromocoes ?? this.receberPromocoes,
      viajaComPet: viajaComPet ?? this.viajaComPet,
      embarqueAssistido: embarqueAssistido ?? this.embarqueAssistido,
      compartilharRotaAuto: compartilharRotaAuto ?? this.compartilharRotaAuto,
      contatoEmergenciaNome: contatoEmergenciaNome ?? this.contatoEmergenciaNome,
      contatoEmergenciaTelefone: contatoEmergenciaTelefone ?? this.contatoEmergenciaTelefone,
      contatosConfianca: contatosConfianca ?? this.contatosConfianca,
      observacoesMotoristaPadrao: observacoesMotoristaPadrao ?? this.observacoesMotoristaPadrao,
    );
  }

  Map<String, dynamic> toJson() => {
    'metodo_pagamento_padrao': metodoPagamentoPadrao,
    'cartao_padrao_id': cartaoPadraoId,
    'perfil_pagamento_padrao': perfilPagamentoPadrao,
    'usar_saldo_carteira_padrao': usarSaldoCarteiraPadrao,
    'categoria_favorita_id': categoriaFavoritaId,
    'preferencias_viagem': preferenciasViagem.toJson(),
    'notificacoes_push_ativas': notificacoesPushAtivas,
    'receber_promocoes': receberPromocoes,
    'viaja_com_pet': viajaComPet,
    'embarque_assistido': embarqueAssistido,
    'compartilhar_rota_auto': compartilharRotaAuto,
    'contato_emergencia_nome': contatoEmergenciaNome,
    'contato_emergencia_telefone': contatoEmergenciaTelefone,
    'contatos_confianca': contatosConfianca.map((c) => c.toJson()).toList(),
    'observacoes_motorista_padrao': observacoesMotoristaPadrao,
  };

  factory OmniPassengerSettings.fromJson(Map<String, dynamic> json) {
    final rawMethod = (json['metodo_pagamento_padrao'] ?? 'pix').toString();
    final metodo = (rawMethod == 'pix' || rawMethod == 'cartao' || rawMethod == 'dinheiro')
        ? rawMethod
        : 'pix';
    final rawProfile = (json['perfil_pagamento_padrao'] ?? 'pessoal').toString();
    final perfil = rawProfile == 'corporativo' ? 'corporativo' : 'pessoal';
    final rawPrefs = json['preferencias_viagem'];
    final rawContatos = json['contatos_confianca'];
    final parsedContatos = <OmniContatoConfianca>[];
    if (rawContatos is List) {
      for (final item in rawContatos) {
        if (item is Map) {
          parsedContatos.add(OmniContatoConfianca.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    final legacyNome = (json['contato_emergencia_nome'] ?? '').toString();
    final legacyFone = (json['contato_emergencia_telefone'] ?? '').toString();
    if (parsedContatos.isEmpty && (legacyNome.trim().isNotEmpty || legacyFone.trim().isNotEmpty)) {
      parsedContatos.add(
        OmniContatoConfianca(
          id: 'ctc_legacy_1',
          nome: legacyNome.trim().isNotEmpty ? legacyNome.trim() : 'Contato de confiança',
          telefone: legacyFone.trim(),
          enviarAuto: true,
        ),
      );
    }

    return OmniPassengerSettings(
      metodoPagamentoPadrao: metodo,
      cartaoPadraoId: json['cartao_padrao_id']?.toString(),
      perfilPagamentoPadrao: perfil,
      usarSaldoCarteiraPadrao: json['usar_saldo_carteira_padrao'] == true,
      categoriaFavoritaId: (json['categoria_favorita_id'] ?? 'omni_pop').toString(),
      preferenciasViagem: rawPrefs is Map
          ? OmniPreferenciasViagem.fromJson(Map<String, dynamic>.from(rawPrefs))
          : const OmniPreferenciasViagem(),
      notificacoesPushAtivas: json['notificacoes_push_ativas'] != false,
      receberPromocoes: json['receber_promocoes'] != false,
      viajaComPet: json['viaja_com_pet'] == true,
      embarqueAssistido: json['embarque_assistido'] == true,
      compartilharRotaAuto: json['compartilhar_rota_auto'] == true,
      contatoEmergenciaNome: legacyNome,
      contatoEmergenciaTelefone: legacyFone,
      contatosConfianca: parsedContatos,
      observacoesMotoristaPadrao: (json['observacoes_motorista_padrao'] ?? '').toString(),
    );
  }
}
