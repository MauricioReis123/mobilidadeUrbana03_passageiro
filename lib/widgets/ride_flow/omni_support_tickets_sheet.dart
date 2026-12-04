import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../constants/omni_constants.dart';
import '../../state/omni_app_state.dart';

/// Abre o formulário contextual para registrar Item Esquecido ou Contestação de Tarifa de uma corrida específica
Future<void> showOmniOpenRideDisputeSheet(
  BuildContext context, {
  required OmniHistoricoCorrida historico,
  String tipoInicial = 'item_esquecido',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _OmniOpenRideDisputeSheet(
      historico: historico,
      tipoInicial: tipoInicial,
    ),
  );
}

/// Abre a Central & Rastreador de Chamados de Suporte do Passageiro
Future<void> showOmniSupportTicketsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _OmniSupportTicketsSheet(),
  );
}

class _OmniOpenRideDisputeSheet extends StatefulWidget {
  final OmniHistoricoCorrida historico;
  final String tipoInicial;

  const _OmniOpenRideDisputeSheet({
    required this.historico,
    required this.tipoInicial,
  });

  @override
  State<_OmniOpenRideDisputeSheet> createState() => _OmniOpenRideDisputeSheetState();
}

class _OmniOpenRideDisputeSheetState extends State<_OmniOpenRideDisputeSheet> {
  late String _tipo; // 'item_esquecido' | 'revisao_tarifa'
  String? _motivoSelecionado;
  final TextEditingController _detalhesCtrl = TextEditingController();
  final TextEditingController _valorEsperadoCtrl = TextEditingController();
  bool _enviando = false;
  OmniSupportTicket? _ticketCriado;

  static const List<String> _presetsItemEsquecido = [
    'Celular ou fone de ouvido',
    'Carteira ou documentos',
    'Chaves',
    'Mochila ou sacola',
  ];

  static const List<String> _presetsTarifa = [
    'Valor cobrado acima da estimativa',
    'Trajeto maior que o necessário',
    'Taxa de espera indevida',
    'Cupom ou desconto não aplicado',
  ];

  @override
  void initState() {
    super.initState();
    _tipo = widget.tipoInicial == 'revisao_tarifa' ? 'revisao_tarifa' : 'item_esquecido';
  }

  @override
  void dispose() {
    _detalhesCtrl.dispose();
    _valorEsperadoCtrl.dispose();
    super.dispose();
  }

  List<String> get _presetsAtuais =>
      _tipo == 'item_esquecido' ? _presetsItemEsquecido : _presetsTarifa;

  Future<void> _enviarChamado(OmniAppState appState) async {
    final motivo = (_motivoSelecionado ?? '').trim();
    final detalhes = _detalhesCtrl.text.trim();
    if (motivo.isEmpty && detalhes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecione um motivo ou descreva o ocorrido.')),
      );
      return;
    }

    double? valorContestado;
    if (_tipo == 'revisao_tarifa' && _valorEsperadoCtrl.text.trim().isNotEmpty) {
      valorContestado = double.tryParse(
        _valorEsperadoCtrl.text.trim().replaceAll(',', '.'),
      );
    }

    final h = widget.historico;
    final prefixo = _tipo == 'item_esquecido' ? 'Item esquecido' : 'Contestação de tarifa';
    final assunto = '$prefixo · ${motivo.isNotEmpty ? motivo : h.destino}';
    final tripResumo = '${h.origem} -> ${h.destino} · R\$ ${h.valorTotal.toStringAsFixed(2)} (${h.categoriaNome})';

    final buffer = StringBuffer();
    if (motivo.isNotEmpty) buffer.writeln('Motivo: $motivo');
    if (h.motoristaNome != null && h.motoristaNome!.isNotEmpty) {
      buffer.writeln('Motorista: ${h.motoristaNome}${h.motoristaPlaca != null ? ' (${h.motoristaPlaca})' : ''}');
    }
    if (valorContestado != null) {
      buffer.writeln(
        'Valor contestado/esperado: R\$ ${valorContestado.toStringAsFixed(2)} (Cobrado: R\$ ${h.valorTotal.toStringAsFixed(2)})',
      );
    }
    if (detalhes.isNotEmpty) {
      buffer.writeln('Relato: $detalhes');
    }

    setState(() => _enviando = true);
    final criado = await appState.registrarProtocoloSuporte(
      assunto,
      buffer.toString().trim(),
      categoria: _tipo,
      tripId: h.id,
      tripResumo: tripResumo,
      valorContestado: valorContestado,
    );
    if (!mounted) return;
    setState(() {
      _enviando = false;
      _ticketCriado = criado;
    });
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.read<OmniAppState>();
    final h = widget.historico;
    final dd = h.concluidaEm.day.toString().padLeft(2, '0');
    final mm = h.concluidaEm.month.toString().padLeft(2, '0');

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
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
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: OmniConstants.neonCyan.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        _tipo == 'item_esquecido'
                            ? Icons.inventory_2_outlined
                            : Icons.gavel_rounded,
                        color: OmniConstants.neonCyan,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _ticketCriado != null
                                ? 'Protocolo Registrado'
                                : (_tipo == 'item_esquecido'
                                    ? 'Reportar Item Esquecido'
                                    : 'Contestar Tarifa da Viagem'),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          Text(
                            'Corrida $dd/$mm · R\$ ${h.valorTotal.toStringAsFixed(2)}',
                            style: const TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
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
              const Divider(height: 1, color: OmniConstants.darkBorder),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
                  child: _ticketCriado != null
                      ? _buildConfirmacaoView(context, _ticketCriado!)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Seletor entre Item Esquecido / Contestar Tarifa
                            Row(
                              children: [
                                Expanded(
                                  child: _ModeTabButton(
                                    label: 'Item Esquecido',
                                    icon: Icons.inventory_2_outlined,
                                    selected: _tipo == 'item_esquecido',
                                    onTap: () => setState(() {
                                      _tipo = 'item_esquecido';
                                      _motivoSelecionado = null;
                                    }),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ModeTabButton(
                                    label: 'Contestar Tarifa',
                                    icon: Icons.gavel_rounded,
                                    selected: _tipo == 'revisao_tarifa',
                                    onTap: () => setState(() {
                                      _tipo = 'revisao_tarifa';
                                      _motivoSelecionado = null;
                                    }),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Resumo da corrida
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: OmniConstants.darkSurface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: OmniConstants.darkBorderSubtle),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${h.origem} -> ${h.destino}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${h.categoriaNome} · ${h.resumoPagamentoCurto}${h.motoristaNome != null ? ' · Motorista: ${h.motoristaNome}' : ''}',
                                    style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),

                            const Text(
                              'SELECIONE O MOTIVO PRINCIPAL',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: OmniConstants.textMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _presetsAtuais.map((preset) {
                                final selected = _motivoSelecionado == preset;
                                return InkWell(
                                  onTap: () => setState(() => _motivoSelecionado = preset),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? OmniConstants.neonCyan.withValues(alpha: 0.16)
                                          : OmniConstants.darkSurface,
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: selected
                                            ? OmniConstants.neonCyan
                                            : OmniConstants.darkBorder,
                                      ),
                                    ),
                                    child: Text(
                                      preset,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                        color: selected ? OmniConstants.neonCyan : Colors.white,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),

                            if (_tipo == 'revisao_tarifa') ...[
                              const SizedBox(height: 14),
                              TextField(
                                controller: _valorEsperadoCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                style: const TextStyle(color: Colors.white, fontSize: 13.5),
                                decoration: InputDecoration(
                                  labelText: 'Valor que você esperava pagar (R\$) — opcional',
                                  labelStyle: const TextStyle(color: OmniConstants.textMuted, fontSize: 12),
                                  hintText: 'Ex: ${h.valorTotal.toStringAsFixed(2)}',
                                  hintStyle: const TextStyle(color: OmniConstants.textDim),
                                  filled: true,
                                  fillColor: OmniConstants.darkSurface,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(color: OmniConstants.darkBorder),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                    borderSide: const BorderSide(color: OmniConstants.darkBorder),
                                  ),
                                ),
                              ),
                            ],

                            const SizedBox(height: 14),
                            TextField(
                              controller: _detalhesCtrl,
                              maxLines: 3,
                              style: const TextStyle(color: Colors.white, fontSize: 13.5),
                              decoration: InputDecoration(
                                labelText: _tipo == 'item_esquecido'
                                    ? 'Descreva o item e onde ele pode estar no veículo'
                                    : 'Explique a divergência na cobrança ou rota',
                                labelStyle: const TextStyle(color: OmniConstants.textMuted, fontSize: 12),
                                filled: true,
                                fillColor: OmniConstants.darkSurface,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: OmniConstants.darkBorder),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(color: OmniConstants.darkBorder),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: _enviando ? null : () => _enviarChamado(appState),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: OmniConstants.neonCyan,
                                foregroundColor: Colors.black,
                                minimumSize: const Size(double.infinity, 48),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              child: _enviando
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2.2),
                                    )
                                  : const Text(
                                      'REGISTRAR PROTOCOLO NO SUPORTE',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                                    ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmacaoView(BuildContext context, OmniSupportTicket ticket) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OmniConstants.darkSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.verified_rounded, color: OmniConstants.emeraldSuccess, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Chamado aberto com sucesso!',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                    Text(
                      'Protocolo ${ticket.protocolCode}',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: OmniConstants.neonCyan,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            ticket.assunto,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
          ),
          if (ticket.detalhes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              ticket.detalhes,
              style: const TextStyle(fontSize: 12, color: OmniConstants.textMuted),
            ),
          ],
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () {
              final navContext = Navigator.of(context).context;
              Navigator.of(context).pop();
              showOmniSupportTicketsSheet(navContext);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: OmniConstants.neonCyan,
              foregroundColor: Colors.black,
              minimumSize: const Size(double.infinity, 46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.support_agent_rounded, size: 18),
            label: const Text(
              'ACOMPANHAR MEUS CHAMADOS',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? OmniConstants.neonCyan.withValues(alpha: 0.16) : OmniConstants.darkSurface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? OmniConstants.neonCyan : OmniConstants.darkBorder,
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: selected ? OmniConstants.neonCyan : OmniConstants.textMuted),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: selected ? OmniConstants.neonCyan : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OmniSupportTicketsSheet extends StatefulWidget {
  const _OmniSupportTicketsSheet();

  @override
  State<_OmniSupportTicketsSheet> createState() => _OmniSupportTicketsSheetState();
}

class _OmniSupportTicketsSheetState extends State<_OmniSupportTicketsSheet> {
  String _filtroStatus = 'todos'; // 'todos' | 'abertos' | 'resolvidos'
  bool _sincronizando = false;
  bool _exibirNovoForm = false;
  String _novaCategoria = 'atendimento';
  final TextEditingController _novoAssuntoCtrl = TextEditingController();
  final TextEditingController _novosDetalhesCtrl = TextEditingController();
  bool _enviandoNovo = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_atualizarRemoto());
    });
  }

  @override
  void dispose() {
    _novoAssuntoCtrl.dispose();
    _novosDetalhesCtrl.dispose();
    super.dispose();
  }

  Future<void> _atualizarRemoto() async {
    setState(() => _sincronizando = true);
    await context.read<OmniAppState>().sincronizarChamadosSuporte();
    if (mounted) setState(() => _sincronizando = false);
  }

  Future<void> _enviarNovoChamado(OmniAppState appState) async {
    final assunto = _novoAssuntoCtrl.text.trim();
    final detalhes = _novosDetalhesCtrl.text.trim();
    if (assunto.isEmpty || detalhes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe o assunto e os detalhes do chamado.')),
      );
      return;
    }

    setState(() => _enviandoNovo = true);
    final criado = await appState.registrarProtocoloSuporte(
      assunto,
      detalhes,
      categoria: _novaCategoria,
    );
    if (!mounted) return;
    _novoAssuntoCtrl.clear();
    _novosDetalhesCtrl.clear();
    setState(() {
      _enviandoNovo = false;
      _exibirNovoForm = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Chamado ${criado.protocolCode} registrado!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<OmniAppState>();
    final todos = appState.chamadosSuporte;
    final filtrados = todos.where((t) {
      if (_filtroStatus == 'abertos') return t.estaAberto;
      if (_filtroStatus == 'resolvidos') return !t.estaAberto;
      return true;
    }).toList();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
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
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: OmniConstants.neonCyan.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: const Icon(Icons.support_agent_rounded, color: OmniConstants.neonCyan, size: 19),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Central de Chamados OMNI',
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                          Text(
                            '${appState.chamadosAbertosCount} em aberto · ${todos.length} no total',
                            style: const TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Sincronizar chamados',
                      icon: _sincronizando
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: OmniConstants.neonCyan),
                            )
                          : const Icon(Icons.refresh_rounded, color: OmniConstants.neonCyan, size: 20),
                      onPressed: _sincronizando ? null : _atualizarRemoto,
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: OmniConstants.textMuted, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: OmniConstants.darkBorder),

              // Barra de filtros + Novo Chamado
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _FilterChipButton(
                            label: 'Todos (${todos.length})',
                            selected: _filtroStatus == 'todos',
                            onTap: () => setState(() => _filtroStatus = 'todos'),
                          ),
                          _FilterChipButton(
                            label: 'Abertos (${appState.chamadosAbertosCount})',
                            selected: _filtroStatus == 'abertos',
                            onTap: () => setState(() => _filtroStatus = 'abertos'),
                          ),
                          _FilterChipButton(
                            label: 'Resolvidos (${todos.length - appState.chamadosAbertosCount})',
                            selected: _filtroStatus == 'resolvidos',
                            onTap: () => setState(() => _filtroStatus = 'resolvidos'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () => setState(() => _exibirNovoForm = !_exibirNovoForm),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.black,
                        backgroundColor: OmniConstants.neonCyan,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: Icon(_exibirNovoForm ? Icons.close_rounded : Icons.add_rounded, size: 15),
                      label: Text(
                        _exibirNovoForm ? 'Cancelar' : 'Novo',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
              ),

              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_exibirNovoForm) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: OmniConstants.darkSurface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.4)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'ABRIR NOVO CHAMADO',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w900,
                                  color: OmniConstants.neonCyan,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: const [
                                  ('atendimento', 'Atendimento'),
                                  ('item_esquecido', 'Item esquecido'),
                                  ('revisao_tarifa', 'Tarifa'),
                                  ('seguranca', 'Segurança'),
                                ].map((entry) {
                                  final selected = _novaCategoria == entry.$1;
                                  return InkWell(
                                    onTap: () => setState(() => _novaCategoria = entry.$1),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? OmniConstants.neonCyan.withValues(alpha: 0.16)
                                            : OmniConstants.darkCard,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: selected
                                              ? OmniConstants.neonCyan
                                              : OmniConstants.darkBorder,
                                        ),
                                      ),
                                      child: Text(
                                        entry.$2,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: selected ? OmniConstants.neonCyan : Colors.white,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _novoAssuntoCtrl,
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                                decoration: InputDecoration(
                                  labelText: 'Assunto',
                                  labelStyle: const TextStyle(color: OmniConstants.textMuted, fontSize: 12),
                                  filled: true,
                                  fillColor: OmniConstants.darkCard,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _novosDetalhesCtrl,
                                maxLines: 3,
                                style: const TextStyle(color: Colors.white, fontSize: 13),
                                decoration: InputDecoration(
                                  labelText: 'Detalhes da solicitação',
                                  labelStyle: const TextStyle(color: OmniConstants.textMuted, fontSize: 12),
                                  filled: true,
                                  fillColor: OmniConstants.darkCard,
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                              const SizedBox(height: 10),
                              ElevatedButton(
                                onPressed: _enviandoNovo ? null : () => _enviarNovoChamado(appState),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: OmniConstants.neonCyan,
                                  foregroundColor: Colors.black,
                                  minimumSize: const Size(double.infinity, 44),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                child: _enviandoNovo
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2),
                                      )
                                    : const Text(
                                        'ENVIAR CHAMADO',
                                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                                      ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (filtrados.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: OmniConstants.darkSurface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: OmniConstants.darkBorderSubtle),
                          ),
                          child: const Column(
                            children: [
                              Icon(Icons.forum_outlined, size: 34, color: OmniConstants.textMuted),
                              SizedBox(height: 10),
                              Text(
                                'Nenhum chamado encontrado',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Protocolos de item esquecido, revisão de tarifa e atendimento geral aparecem aqui.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: OmniConstants.textMuted),
                              ),
                            ],
                          ),
                        )
                      else
                        ...filtrados.map((ticket) => _TicketCard(ticket: ticket)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? OmniConstants.neonCyan.withValues(alpha: 0.16) : OmniConstants.darkSurface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? OmniConstants.neonCyan : OmniConstants.darkBorder,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? OmniConstants.neonCyan : OmniConstants.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _TicketCard extends StatelessWidget {
  final OmniSupportTicket ticket;

  const _TicketCard({required this.ticket});

  @override
  Widget build(BuildContext context) {
    final appState = context.read<OmniAppState>();
    final Color statusColor = ticket.status == 'resolvido'
        ? OmniConstants.emeraldSuccess
        : (ticket.status == 'em_analise' ? OmniConstants.amberWarning : OmniConstants.neonCyan);

    final dd = ticket.criadoEm.day.toString().padLeft(2, '0');
    final mm = ticket.criadoEm.month.toString().padLeft(2, '0');
    final hh = ticket.criadoEm.hour.toString().padLeft(2, '0');
    final min = ticket.criadoEm.minute.toString().padLeft(2, '0');

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: OmniConstants.darkSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: OmniConstants.darkBorderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ticket.protocolCode,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: OmniConstants.neonCyan,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  ticket.statusLabel.toUpperCase(),
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${ticket.categoriaLabel} · $dd/$mm às $hh:$min',
            style: const TextStyle(fontSize: 10.5, color: OmniConstants.textMuted),
          ),
          const SizedBox(height: 6),
          Text(
            ticket.assunto,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white),
          ),
          if (ticket.tripResumo != null) ...[
            const SizedBox(height: 4),
            Text(
              ticket.tripResumo!,
              style: const TextStyle(fontSize: 11, color: OmniConstants.textSecondary),
            ),
          ],
          if (ticket.valorContestado != null) ...[
            const SizedBox(height: 4),
            Text(
              'Valor contestado: R\$ ${ticket.valorContestado!.toStringAsFixed(2)}',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: OmniConstants.amberWarning,
              ),
            ),
          ],
          if (ticket.detalhes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              ticket.detalhes,
              style: const TextStyle(fontSize: 12, color: OmniConstants.textMuted),
            ),
          ],
          if (ticket.respostaSuporte != null && ticket.respostaSuporte!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: OmniConstants.emeraldSuccess.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'RESPOSTA DO SUPORTE OMNI',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w900,
                      color: OmniConstants.emeraldSuccess,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ticket.respostaSuporte!,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
          if (ticket.estaAberto) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => appState.encerrarChamadoLocal(ticket.id),
                style: TextButton.styleFrom(
                  foregroundColor: OmniConstants.emeraldSuccess,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.check_circle_outline_rounded, size: 15),
                label: const Text(
                  'Marcar como resolvido',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
