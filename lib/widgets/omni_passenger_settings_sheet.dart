import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/omni_integration_contracts.dart';
import '../constants/omni_constants.dart';
import '../models/categoria_model.dart';
import '../models/corrida_model.dart';
import '../models/passenger_settings_model.dart';
import '../screens/admin_campanhas_passageiro_screen.dart';
import '../screens/admin_dashboard_screen.dart';
import '../screens/login_screen.dart';
import '../state/omni_app_state.dart';
import 'ride_flow/omni_support_tickets_sheet.dart';

/// Abre o formulário completo de Perfil & Configurações Definitivas do Passageiro
Future<void> showOmniPassengerSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _OmniPassengerSettingsSheet(),
  );
}

class _OmniPassengerSettingsSheet extends StatefulWidget {
  const _OmniPassengerSettingsSheet();

  @override
  State<_OmniPassengerSettingsSheet> createState() => _OmniPassengerSettingsSheetState();
}

class _OmniPassengerSettingsSheetState extends State<_OmniPassengerSettingsSheet> {
  late final TextEditingController _nomeCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _foneCtrl;
  late final TextEditingController _cpfCtrl;
  late final TextEditingController _casaCtrl;
  late final TextEditingController _trabalhoCtrl;
  late final TextEditingController _obsCtrl;
  final TextEditingController _novoCartaoNumCtrl = TextEditingController();
  final TextEditingController _novoCartaoTitCtrl = TextEditingController();
  final TextEditingController _novoContatoNomeCtrl = TextEditingController();
  final TextEditingController _novoContatoFoneCtrl = TextEditingController();

  late String _metodoPagamento;
  String? _cartaoPadraoId;
  late String _perfilPagamento;
  late bool _usarSaldoCarteira;
  late String _categoriaFavoritaId;
  late String _temperatura;
  late String _conversa;
  late bool _precisaPortaMalas;
  late bool _viajaComPet;
  late bool _embarqueAssistido;
  late bool _compartilharRotaAuto;
  late bool _notificacoesPush;
  late bool _receberPromocoes;
  late List<OmniContatoConfianca> _contatosConfianca;

  bool _mostrandoFormCartao = false;
  String? _erroCartao;
  bool _mostrandoFormContato = false;
  String? _erroContato;
  bool _salvando = false;

  @override
  void initState() {
    super.initState();
    final appState = context.read<OmniAppState>();
    final p = appState.passageiro;
    final s = appState.settings;

    _nomeCtrl = TextEditingController(text: p.nome);
    _emailCtrl = TextEditingController(text: p.email);
    _foneCtrl = TextEditingController(text: p.telefone);
    _cpfCtrl = TextEditingController(text: p.cpf);
    _casaCtrl = TextEditingController(text: appState.enderecoCasa);
    _trabalhoCtrl = TextEditingController(text: appState.enderecoTrabalho);
    _obsCtrl = TextEditingController(text: s.observacoesMotoristaPadrao);

    _metodoPagamento = s.metodoPagamentoPadrao;
    _cartaoPadraoId = s.cartaoPadraoId;
    _perfilPagamento = s.perfilPagamentoPadrao;
    _usarSaldoCarteira = s.usarSaldoCarteiraPadrao;
    _categoriaFavoritaId = s.categoriaFavoritaId;
    _temperatura = s.preferenciasViagem.temperatura;
    _conversa = s.preferenciasViagem.conversa;
    _precisaPortaMalas = s.preferenciasViagem.precisaPortaMalas;
    _viajaComPet = s.viajaComPet;
    _embarqueAssistido = s.embarqueAssistido;
    _compartilharRotaAuto = s.compartilharRotaAuto;
    _notificacoesPush = s.notificacoesPushAtivas;
    _receberPromocoes = s.receberPromocoes;
    _contatosConfianca = List<OmniContatoConfianca>.from(s.contatosEfetivos);
  }

  @override
  void dispose() {
    _nomeCtrl.dispose();
    _emailCtrl.dispose();
    _foneCtrl.dispose();
    _cpfCtrl.dispose();
    _casaCtrl.dispose();
    _trabalhoCtrl.dispose();
    _obsCtrl.dispose();
    _novoCartaoNumCtrl.dispose();
    _novoCartaoTitCtrl.dispose();
    _novoContatoNomeCtrl.dispose();
    _novoContatoFoneCtrl.dispose();
    super.dispose();
  }

  void _adicionarContatoConfianca() {
    final nome = _novoContatoNomeCtrl.text.trim();
    final fone = _novoContatoFoneCtrl.text.trim();
    if (nome.isEmpty || fone.replaceAll(RegExp(r'\D'), '').length < 8) {
      setState(() => _erroContato = 'Informe nome e WhatsApp/telefone válido (mínimo 8 dígitos).');
      return;
    }
    setState(() {
      _contatosConfianca.add(
        OmniContatoConfianca(
          id: 'ctc_${DateTime.now().millisecondsSinceEpoch}',
          nome: nome,
          telefone: fone,
          enviarAuto: true,
        ),
      );
      _novoContatoNomeCtrl.clear();
      _novoContatoFoneCtrl.clear();
      _mostrandoFormContato = false;
      _erroContato = null;
    });
  }

  Future<void> _adicionarCartaoRapido(OmniAppState appState) async {
    final digitos = _novoCartaoNumCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (digitos.length < 13) {
      setState(() => _erroCartao = 'Informe um número de cartão válido (mínimo 13 dígitos).');
      return;
    }
    final novo = await appState.adicionarCartao(
      numeroCompleto: digitos,
      titular: _novoCartaoTitCtrl.text.trim().isNotEmpty
          ? _novoCartaoTitCtrl.text.trim()
          : _nomeCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _metodoPagamento = 'cartao';
      _cartaoPadraoId = novo.id;
      _mostrandoFormCartao = false;
      _erroCartao = null;
      _novoCartaoNumCtrl.clear();
      _novoCartaoTitCtrl.clear();
    });
  }

  Future<void> _salvarTudo(OmniAppState appState) async {
    if (_salvando) return;
    setState(() => _salvando = true);
    try {
      await appState.atualizarPerfil(
        nome: _nomeCtrl.text,
        email: _emailCtrl.text,
        telefone: _foneCtrl.text,
        cpf: _cpfCtrl.text,
      );

      final casaLimpa = _casaCtrl.text.trim();
      if (casaLimpa.isNotEmpty && casaLimpa != appState.enderecoCasa) {
        await appState.salvarEnderecoFavorito(ehCasa: true, endereco: casaLimpa);
      }

      final trabLimpo = _trabalhoCtrl.text.trim();
      if (trabLimpo.isNotEmpty && trabLimpo != appState.enderecoTrabalho) {
        await appState.salvarEnderecoFavorito(ehCasa: false, endereco: trabLimpo);
      }

      String? cardIdFinal = _cartaoPadraoId;
      if (_metodoPagamento == 'cartao' &&
          (cardIdFinal == null || cardIdFinal.isEmpty) &&
          appState.cartoesSalvos.isNotEmpty) {
        cardIdFinal = appState.cartoesSalvos.first.id;
      }

      final contatoPrincipal = _contatosConfianca.isNotEmpty ? _contatosConfianca.first : null;
      final novoSettings = OmniPassengerSettings(
        metodoPagamentoPadrao: _metodoPagamento,
        cartaoPadraoId: _metodoPagamento == 'cartao' ? cardIdFinal : _cartaoPadraoId,
        perfilPagamentoPadrao: _perfilPagamento,
        usarSaldoCarteiraPadrao: _usarSaldoCarteira,
        categoriaFavoritaId: _categoriaFavoritaId,
        preferenciasViagem: OmniPreferenciasViagem(
          temperatura: _temperatura,
          conversa: _conversa,
          precisaPortaMalas: _precisaPortaMalas,
        ),
        notificacoesPushAtivas: _notificacoesPush,
        receberPromocoes: _receberPromocoes,
        viajaComPet: _viajaComPet,
        embarqueAssistido: _embarqueAssistido,
        compartilharRotaAuto: _compartilharRotaAuto,
        contatoEmergenciaNome: contatoPrincipal?.nome ?? '',
        contatoEmergenciaTelefone: contatoPrincipal?.telefone ?? '',
        contatosConfianca: List<OmniContatoConfianca>.from(_contatosConfianca),
        observacoesMotoristaPadrao: _obsCtrl.text.trim(),
      );

      await appState.atualizarConfiguracoesPassageiro(novoSettings);

      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Configurações salvas! Pagamento padrão: ${novoSettings.metodoPagamentoLegivel}.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  Future<void> _sair(OmniAppState appState) async {
    final nav = Navigator.of(context);
    nav.pop();
    await appState.sairDaConta();
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const OmniLoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<OmniAppState>();
    final p = appState.passageiro;
    final cartoes = appState.cartoesSalvos;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final ehDono = appState.ehProprietarioAutorizado ||
        _emailCtrl.text.trim().toLowerCase() == OmniRtdbConfig.ownerEmail;

    return SafeArea(
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
        padding: EdgeInsets.only(bottom: bottomInset),
        decoration: const BoxDecoration(
          color: OmniConstants.darkCard,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, color: OmniConstants.neonCyan, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Perfil & Configurações',
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                        Text(
                          'Suas preferências e pagamento padrão ficam salvos em cache',
                          style: TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: OmniConstants.textMuted, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Resumo Conta & Carteira
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: OmniConstants.darkBorder),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                appState.nivelFidelidadeAtual.nome,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: OmniConstants.goldAccent,
                                ),
                              ),
                              Text(
                                '${p.saldoPontos} pontos · ${appState.historicoCorridas.length} viagens',
                                style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                              ),
                            ],
                          ),
                          Text(
                            'R\$ ${p.saldoCarteira.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: OmniConstants.neonCyan,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // SEÇÃO 1: FORMA DE PAGAMENTO PADRÃO (DEFINITIVA EM CACHE)
                    const _SectionHeader(
                      icon: Icons.payments_rounded,
                      title: 'PAGAMENTO PADRÃO EM TODAS AS CORRIDAS',
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _DefaultPayTile(
                            icon: Icons.qr_code_2_rounded,
                            title: 'PIX Instantâneo',
                            subtitle: 'Aprovação imediata no pedido da corrida',
                            selected: _metodoPagamento == 'pix',
                            onTap: () => setState(() => _metodoPagamento = 'pix'),
                          ),
                          const SizedBox(height: 8),
                          _DefaultPayTile(
                            icon: Icons.credit_card_rounded,
                            title: 'Cartão de Crédito / Débito',
                            subtitle: cartoes.isEmpty
                                ? 'Cadastre um cartão abaixo para agilizar suas viagens'
                                : 'Pagar automaticamente com cartão salvo padrão',
                            selected: _metodoPagamento == 'cartao',
                            onTap: () => setState(() {
                              _metodoPagamento = 'cartao';
                              if ((_cartaoPadraoId == null || _cartaoPadraoId!.isEmpty) &&
                                  cartoes.isNotEmpty) {
                                _cartaoPadraoId = cartoes.first.id;
                              }
                            }),
                          ),
                          if (_metodoPagamento == 'cartao' || cartoes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            ...cartoes.map((card) {
                              final isCardDefault =
                                  _metodoPagamento == 'cartao' && _cartaoPadraoId == card.id;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                decoration: BoxDecoration(
                                  color: isCardDefault
                                      ? OmniConstants.neonCyan.withValues(alpha: 0.10)
                                      : OmniConstants.darkCard,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isCardDefault
                                        ? OmniConstants.neonCyan
                                        : OmniConstants.darkBorder,
                                  ),
                                ),
                                child: ListTile(
                                  dense: true,
                                  onTap: () => setState(() {
                                    _metodoPagamento = 'cartao';
                                    _cartaoPadraoId = card.id;
                                  }),
                                  leading: Icon(
                                    isCardDefault
                                        ? Icons.check_circle_rounded
                                        : Icons.credit_card_outlined,
                                    color: isCardDefault
                                        ? OmniConstants.neonCyan
                                        : OmniConstants.textMuted,
                                    size: 18,
                                  ),
                                  title: Text(
                                    '${card.bandeira} •••• ${card.ultimos4}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Titular: ${card.titular}',
                                    style: const TextStyle(fontSize: 10.5, color: OmniConstants.textMuted),
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: OmniConstants.textMuted,
                                    ),
                                    onPressed: () async {
                                      await appState.removerCartao(card.id);
                                      if (mounted && _cartaoPadraoId == card.id) {
                                        setState(() {
                                          _cartaoPadraoId = appState.cartoesSalvos.isNotEmpty
                                              ? appState.cartoesSalvos.first.id
                                              : null;
                                        });
                                      }
                                    },
                                  ),
                                ),
                              );
                            }),
                            TextButton.icon(
                              onPressed: () =>
                                  setState(() => _mostrandoFormCartao = !_mostrandoFormCartao),
                              icon: const Icon(Icons.add_card_rounded, size: 17, color: OmniConstants.neonCyan),
                              label: Text(
                                _mostrandoFormCartao ? 'Ocultar formulário' : 'Cadastrar novo cartão',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: OmniConstants.neonCyan,
                                ),
                              ),
                            ),
                            if (_mostrandoFormCartao) ...[
                              TextField(
                                controller: _novoCartaoNumCtrl,
                                keyboardType: TextInputType.number,
                                style: const TextStyle(fontSize: 12.5, color: Colors.white),
                                decoration: const InputDecoration(hintText: 'Número do cartão'),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _novoCartaoTitCtrl,
                                textCapitalization: TextCapitalization.words,
                                style: const TextStyle(fontSize: 12.5, color: Colors.white),
                                decoration: const InputDecoration(hintText: 'Nome do titular'),
                              ),
                              if (_erroCartao != null) ...[
                                const SizedBox(height: 6),
                                Text(
                                  _erroCartao!,
                                  style: const TextStyle(fontSize: 11, color: OmniConstants.rubyRedAlert),
                                ),
                              ],
                              const SizedBox(height: 8),
                              ElevatedButton(
                                onPressed: () => _adicionarCartaoRapido(appState),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: OmniConstants.neonCyan.withValues(alpha: 0.2),
                                  foregroundColor: OmniConstants.neonCyan,
                                  elevation: 0,
                                ),
                                child: const Text('SALVAR COMO CARTÃO PADRÃO', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ],
                          const SizedBox(height: 8),
                          _DefaultPayTile(
                            icon: Icons.payments_outlined,
                            title: 'Na hora (Dinheiro ou Pix direto)',
                            subtitle: 'Acerto direto com o motorista ao finalizar a viagem',
                            selected: _metodoPagamento == 'dinheiro',
                            onTap: () => setState(() => _metodoPagamento = 'dinheiro'),
                          ),
                          const Divider(height: 22, color: OmniConstants.darkBorder),
                          const Text(
                            'PERFIL DE COBRANÇA PADRÃO',
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: OmniConstants.textMuted),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('Pessoal'),
                                  selected: _perfilPagamento == 'pessoal',
                                  onSelected: (_) => setState(() => _perfilPagamento = 'pessoal'),
                                  selectedColor: OmniConstants.neonCyan,
                                  backgroundColor: OmniConstants.darkCard,
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: _perfilPagamento == 'pessoal' ? Colors.black : OmniConstants.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ChoiceChip(
                                  label: const Text('Corporativo'),
                                  selected: _perfilPagamento == 'corporativo',
                                  onSelected: (_) => setState(() => _perfilPagamento = 'corporativo'),
                                  selectedColor: OmniConstants.neonCyan,
                                  backgroundColor: OmniConstants.darkCard,
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: _perfilPagamento == 'corporativo' ? Colors.black : OmniConstants.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: _usarSaldoCarteira,
                            onChanged: (v) => setState(() => _usarSaldoCarteira = v),
                            activeThumbColor: OmniConstants.neonCyan,
                            title: const Text(
                              'Abater saldo OMNI Cash automaticamente',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                            subtitle: Text(
                              'Saldo atual: R\$ ${p.saldoCarteira.toStringAsFixed(2)}',
                              style: const TextStyle(fontSize: 11, color: OmniConstants.neonCyan),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),

                    // SEÇÃO 2: DADOS PESSOAIS
                    const _SectionHeader(
                      icon: Icons.person_outline_rounded,
                      title: 'DADOS DO PASSAGEIRO',
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _nomeCtrl,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'Nome completo'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'E-mail'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _foneCtrl,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'WhatsApp / Telefone'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _cpfCtrl,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'CPF (nota fiscal e Pix)'),
                    ),
                    const SizedBox(height: 18),

                    // SEÇÃO 3: ENDEREÇOS FAVORITOS
                    const _SectionHeader(
                      icon: Icons.bookmark_outline_rounded,
                      title: 'ENDEREÇOS FAVORITOS',
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _casaCtrl,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Endereço de Casa',
                        prefixIcon: Icon(Icons.home_rounded, size: 18, color: OmniConstants.neonCyan),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _trabalhoCtrl,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Endereço do Trabalho',
                        prefixIcon: Icon(Icons.work_outline_rounded, size: 18, color: OmniConstants.goldAccent),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // SEÇÃO 4: PREFERÊNCIAS DE VIAGEM & ACESSIBILIDADE
                    const _SectionHeader(
                      icon: Icons.directions_car_filled_outlined,
                      title: 'PREFERÊNCIAS DE VIAGEM',
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: OmniCategoriaModel.categoriasPadrao.any((c) => c.id == _categoriaFavoritaId)
                          ? _categoriaFavoritaId
                          : 'omni_pop',
                      dropdownColor: OmniConstants.darkCard,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'Categoria favorita de corrida'),
                      items: OmniCategoriaModel.categoriasPadrao
                          .map((c) => DropdownMenuItem(value: c.id, child: Text(c.nome)))
                          .toList(),
                      onChanged: (v) => setState(() => _categoriaFavoritaId = v ?? 'omni_pop'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: ['Frio', 'Ameno', 'Sem preferência'].contains(_temperatura)
                          ? _temperatura
                          : 'Sem preferência',
                      dropdownColor: OmniConstants.darkCard,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'Ar-condicionado preferido'),
                      items: const [
                        DropdownMenuItem(value: 'Sem preferência', child: Text('Sem preferência')),
                        DropdownMenuItem(value: 'Frio', child: Text('Frio')),
                        DropdownMenuItem(value: 'Ameno', child: Text('Ameno')),
                      ],
                      onChanged: (v) => setState(() => _temperatura = v ?? 'Sem preferência'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: ['Prefiro silêncio', 'Gosto de conversar', 'Sem preferência'].contains(_conversa)
                          ? _conversa
                          : 'Sem preferência',
                      dropdownColor: OmniConstants.darkCard,
                      style: const TextStyle(fontSize: 13, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'Estilo de conversa'),
                      items: const [
                        DropdownMenuItem(value: 'Sem preferência', child: Text('Sem preferência')),
                        DropdownMenuItem(value: 'Prefiro silêncio', child: Text('Prefiro silêncio')),
                        DropdownMenuItem(value: 'Gosto de conversar', child: Text('Gosto de conversar')),
                      ],
                      onChanged: (v) => setState(() => _conversa = v ?? 'Sem preferência'),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _precisaPortaMalas,
                      onChanged: (v) => setState(() => _precisaPortaMalas = v),
                      activeThumbColor: OmniConstants.neonCyan,
                      title: const Text('Sempre priorizar porta-malas amplo', style: TextStyle(fontSize: 12.5, color: Colors.white)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _viajaComPet,
                      onChanged: (v) => setState(() => _viajaComPet = v),
                      activeThumbColor: OmniConstants.neonCyan,
                      title: const Text('Costumo viajar com Pet (caixa/guia)', style: TextStyle(fontSize: 12.5, color: Colors.white)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _embarqueAssistido,
                      onChanged: (v) => setState(() => _embarqueAssistido = v),
                      activeThumbColor: OmniConstants.neonCyan,
                      title: const Text('Embarque assistido / acessibilidade', style: TextStyle(fontSize: 12.5, color: Colors.white)),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _obsCtrl,
                      maxLines: 2,
                      style: const TextStyle(fontSize: 12.5, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Recado padrão para o motorista',
                        hintText: 'Ex: Aguardando na portaria principal...',
                      ),
                    ),
                    const SizedBox(height: 18),

                    // SEÇÃO 5: SEGURANÇA & NOTIFICAÇÕES
                    const _SectionHeader(
                      icon: Icons.shield_outlined,
                      title: 'SEGURANÇA & NOTIFICAÇÕES',
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _compartilharRotaAuto,
                      onChanged: (v) => setState(() => _compartilharRotaAuto = v),
                      activeThumbColor: OmniConstants.neonCyan,
                      title: const Text(
                        'Ativar rastreamento compartilhado automaticamente ao iniciar corrida',
                        style: TextStyle(fontSize: 12.5, color: Colors.white),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: OmniConstants.darkBorderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Contatos de confiança (${_contatosConfianca.length})',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => setState(() => _mostrandoFormContato = !_mostrandoFormContato),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  minimumSize: const Size(0, 28),
                                ),
                                icon: Icon(
                                  _mostrandoFormContato ? Icons.close_rounded : Icons.person_add_alt_1_rounded,
                                  size: 16,
                                  color: OmniConstants.neonCyan,
                                ),
                                label: Text(
                                  _mostrandoFormContato ? 'Fechar' : 'Adicionar',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: OmniConstants.neonCyan,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_contatosConfianca.isEmpty)
                            const Padding(
                              padding: EdgeInsets.only(top: 4, bottom: 2),
                              child: Text(
                                'Cadastre familiares ou amigos para compartilhar viagens com 1 toque.',
                                style: TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                              ),
                            )
                          else
                            ..._contatosConfianca.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final c = entry.value;
                              return Container(
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: OmniConstants.darkCard,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(color: OmniConstants.darkBorderSubtle),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.verified_user_outlined, size: 17, color: OmniConstants.emeraldSuccess),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            c.nome,
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                          ),
                                          Text(
                                            c.telefone,
                                            style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline_rounded, size: 18, color: OmniConstants.textMuted),
                                      onPressed: () => setState(() => _contatosConfianca.removeAt(idx)),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          if (_mostrandoFormContato) ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _novoContatoNomeCtrl,
                              style: const TextStyle(fontSize: 12.5, color: Colors.white),
                              decoration: const InputDecoration(hintText: 'Nome do contato (ex: Maria)'),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _novoContatoFoneCtrl,
                              keyboardType: TextInputType.phone,
                              style: const TextStyle(fontSize: 12.5, color: Colors.white),
                              decoration: const InputDecoration(hintText: 'WhatsApp / Telefone (ex: 11999999999)'),
                            ),
                            if (_erroContato != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                _erroContato!,
                                style: const TextStyle(fontSize: 11, color: OmniConstants.rubyRedAlert),
                              ),
                            ],
                            const SizedBox(height: 8),
                            ElevatedButton(
                              onPressed: _adicionarContatoConfianca,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: OmniConstants.neonCyan.withValues(alpha: 0.2),
                                foregroundColor: OmniConstants.neonCyan,
                                elevation: 0,
                              ),
                              child: const Text(
                                'ADICIONAR CONTATO DE CONFIANÇA',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _notificacoesPush,
                      onChanged: (v) => setState(() => _notificacoesPush = v),
                      activeThumbColor: OmniConstants.neonCyan,
                      title: const Text('Notificações Push de status da corrida', style: TextStyle(fontSize: 12.5, color: Colors.white)),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _receberPromocoes,
                      onChanged: (v) => setState(() => _receberPromocoes = v),
                      activeThumbColor: OmniConstants.neonCyan,
                      title: const Text('Receber cupons e campanhas promocionais', style: TextStyle(fontSize: 12.5, color: Colors.white)),
                    ),

                    if (ehDono) ...[
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () {
                          final nav = Navigator.of(context);
                          nav.pop();
                          if (appState.isWpAdmin) {
                            appState.alternarModoTestePassageiro(false);
                            nav.pushReplacement(
                              MaterialPageRoute(builder: (_) => const OmniAdminDashboardScreen()),
                            );
                          } else {
                            nav.push(
                              MaterialPageRoute(
                                builder: (_) => AdminCampanhasPassageiroScreen(
                                  initialEmail: _emailCtrl.text.trim(),
                                ),
                              ),
                            );
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: OmniConstants.goldAccent,
                          side: const BorderSide(color: OmniConstants.goldAccent),
                          minimumSize: const Size(double.infinity, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.admin_panel_settings_rounded, size: 18),
                        label: Text(
                          appState.isWpAdmin
                              ? 'VOLTAR AO PAINEL ADMINISTRATIVO (DONO)'
                              : 'MOTOR DE CAMPANHAS & PUSH (DONO)',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () {
                        final navContext = Navigator.of(context).context;
                        Navigator.of(context).pop();
                        showOmniSupportTicketsSheet(navContext);
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OmniConstants.neonCyan,
                        side: BorderSide(color: OmniConstants.neonCyan.withValues(alpha: 0.45)),
                        minimumSize: const Size(double.infinity, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.support_agent_rounded, size: 18),
                      label: Text(
                        appState.chamadosAbertosCount > 0
                            ? 'CENTRAL DE AJUDA & MEUS CHAMADOS (${appState.chamadosAbertosCount})'
                            : 'CENTRAL DE AJUDA & MEUS CHAMADOS',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () => _sair(appState),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OmniConstants.rubyRedAlert,
                        side: BorderSide(color: OmniConstants.rubyRedAlert.withValues(alpha: 0.5)),
                        minimumSize: const Size(double.infinity, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: const Icon(Icons.logout_rounded, size: 17),
                      label: const Text(
                        'SAIR / TROCAR DE CONTA',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
              decoration: const BoxDecoration(
                color: OmniConstants.darkSurface,
                border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
              ),
              child: ElevatedButton(
                onPressed: _salvando ? null : () => _salvarTudo(appState),
                style: ElevatedButton.styleFrom(
                  backgroundColor: OmniConstants.neonCyan,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _salvando
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2.2),
                      )
                    : const Text(
                        'SALVAR CONFIGURAÇÕES E PAGAMENTO PADRÃO',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  const _SectionHeader({required this.icon, required this.title});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: OmniConstants.neonCyan),
        const SizedBox(width: 6),
        Text(
          title,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.9,
            color: OmniConstants.textMuted,
          ),
        ),
      ],
    );
  }
}

class _DefaultPayTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _DefaultPayTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? OmniConstants.neonCyan.withValues(alpha: 0.12) : OmniConstants.darkCard,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? OmniConstants.neonCyan : OmniConstants.darkBorder,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(icon, size: 19, color: selected ? OmniConstants.neonCyan : OmniConstants.textMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(fontSize: 10.5, color: OmniConstants.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 19,
                color: selected ? OmniConstants.neonCyan : OmniConstants.textDim,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
