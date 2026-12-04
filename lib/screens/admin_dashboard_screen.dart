import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/omni_integration_contracts.dart';
import '../constants/omni_constants.dart';
import '../state/omni_app_state.dart';
import '../theme/omni_theme.dart';
import '../tools/backends_service.dart';
import 'admin_campanhas_passageiro_screen.dart';
import 'home_screen.dart';
import 'login_screen.dart';

/// Central Administrativa Completa do Dono OMNI (Autenticado como WordPress Admin)
/// Gerencia KPIs, Passageiros, Corridas, Tickets/SOS, Notificações Push/FCM e Acesso ao Painel Web PHP.
class OmniAdminDashboardScreen extends StatefulWidget {
  const OmniAdminDashboardScreen({super.key});

  @override
  State<OmniAdminDashboardScreen> createState() => _OmniAdminDashboardScreenState();
}

class _OmniAdminDashboardScreenState extends State<OmniAdminDashboardScreen> {
  int _tabIndex = 0; // 0: Visão Geral | 1: Passageiros | 2: Corridas | 3: Suporte/SOS
  bool _carregando = false;
  String? _erro;

  Map<String, dynamic> _overview = {};
  List<Map<String, dynamic>> _passageiros = [];
  List<Map<String, dynamic>> _corridas = [];
  List<Map<String, dynamic>> _tickets = [];

  final TextEditingController _buscaPassageiroCtrl = TextEditingController();
  final TextEditingController _pushTituloCtrl = TextEditingController();
  final TextEditingController _pushMsgCtrl = TextEditingController();
  final TextEditingController _pushCupomCtrl = TextEditingController();
  final TextEditingController _pushPassengerIdCtrl = TextEditingController();
  String _pushCidadeAlvo = 'todas';
  bool _enviandoPush = false;

  String _filtroCorrida = '';
  String _filtroTicket = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _carregarTudo();
    });
  }

  @override
  void dispose() {
    _buscaPassageiroCtrl.dispose();
    _pushTituloCtrl.dispose();
    _pushMsgCtrl.dispose();
    _pushCupomCtrl.dispose();
    _pushPassengerIdCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _authArgs(OmniAppState appState, [Map<String, dynamic>? extra]) {
    return {
      'admin_email': appState.passageiro.email.isNotEmpty
          ? appState.passageiro.email
          : OmniRtdbConfig.ownerEmail,
      'admin_token': appState.adminSessionToken,
      if (extra != null) ...extra,
    };
  }

  Future<void> _carregarTudo() async {
    if (_carregando) return;
    final appState = context.read<OmniAppState>();
    setState(() {
      _carregando = true;
      _erro = null;
    });

    try {
      final results = await Future.wait([
        OmniBackendUniversal.executar(
          OmniBackendMethods.adminDashboardOverview,
          args: _authArgs(appState),
        ),
        OmniBackendUniversal.executar(
          OmniBackendMethods.adminPassengersList,
          args: _authArgs(appState, {'search': _buscaPassageiroCtrl.text.trim()}),
        ),
        OmniBackendUniversal.executar(
          OmniBackendMethods.adminTripsList,
          args: _authArgs(appState, {'status': _filtroCorrida}),
        ),
        OmniBackendUniversal.executar(
          OmniBackendMethods.adminTicketsList,
          args: _authArgs(appState, {'status': _filtroTicket}),
        ),
      ]);

      if (!mounted) return;
      final ovResp = results[0];
      final pasResp = results[1];
      final tripResp = results[2];
      final tktResp = results[3];

      setState(() {
        if (ovResp.sucesso && ovResp.dados is Map) {
          _overview = Map<String, dynamic>.from(ovResp.dados as Map);
        } else if (!ovResp.sucesso) {
          _erro = ovResp.mensagem;
        }
        if (pasResp.sucesso && pasResp.dados is List) {
          _passageiros = (pasResp.dados as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (tripResp.sucesso && tripResp.dados is List) {
          _corridas = (tripResp.dados as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (tktResp.sucesso && tktResp.dados is List) {
          _tickets = (tktResp.dados as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _erro = 'Falha ao carregar painel administrativo: $e');
      }
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _abrirPainelWebPhp(OmniAppState appState) async {
    final urlStr = appState.adminHandoffUrl;
    final uri = Uri.tryParse(urlStr);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível abrir o navegador em $urlStr')),
      );
    }
  }

  void _entrarModoPassageiro(OmniAppState appState) {
    appState.alternarModoTestePassageiro(true);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const OmniHomeScreen()),
    );
  }

  Future<void> _encerrarSessao(OmniAppState appState) async {
    await appState.sairDaConta();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const OmniLoginScreen()),
      (_) => false,
    );
  }

  Future<void> _enviarPushDiretoOuBroadcast(OmniAppState appState) async {
    final titulo = _pushTituloCtrl.text.trim();
    final msg = _pushMsgCtrl.text.trim();
    if (titulo.isEmpty || msg.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe título e mensagem do push.')),
      );
      return;
    }

    setState(() => _enviandoPush = true);
    try {
      final resp = await OmniBackendUniversal.executar(
        OmniBackendMethods.adminSendDirectPush,
        args: _authArgs(appState, {
          'titulo': titulo,
          'mensagem': msg,
          'passenger_id': _pushPassengerIdCtrl.text.trim(),
          'codigo_cupom': _pushCupomCtrl.text.trim().toUpperCase(),
          'cidade_alvo': _pushCidadeAlvo,
        }),
      );
      if (!mounted) return;
      final warn = resp.dados is Map ? (resp.dados['fcm_warning'] ?? '').toString() : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            resp.sucesso
                ? '${resp.mensagem}${warn.isNotEmpty ? ' ($warn)' : ''}'
                : 'Erro: ${resp.mensagem}',
          ),
        ),
      );
      if (resp.sucesso) {
        _pushTituloCtrl.clear();
        _pushMsgCtrl.clear();
        _pushCupomCtrl.clear();
        _pushPassengerIdCtrl.clear();
        unawaited(_carregarTudo());
      }
    } finally {
      if (mounted) setState(() => _enviandoPush = false);
    }
  }

  Future<void> _abrirDialogEditarPassageiro(
    OmniAppState appState,
    Map<String, dynamic> p,
  ) async {
    final saldoCtrl = TextEditingController(text: (p['wallet_balance'] ?? '0').toString());
    final pontosCtrl = TextEditingController(text: (p['loyalty_points'] ?? '0').toString());
    String tier = (p['loyalty_tier'] ?? 'OMNI Start').toString();
    const tiers = ['OMNI Start', 'OMNI Silver', 'OMNI Gold', 'OMNI Black'];
    if (!tiers.contains(tier)) tier = tiers.first;

    final salvar = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: OmniConstants.darkCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: OmniConstants.darkBorder),
          ),
          title: Text(
            'Editar · ${p['full_name'] ?? p['passenger_id']}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: saldoCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Saldo OMNI Cash (R\$)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pontosCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Pontos de Fidelidade'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: tier,
                dropdownColor: OmniConstants.darkCard,
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Nível Fidelidade'),
                items: tiers.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                onChanged: (v) => setDlgState(() => tier = v ?? tier),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan,
                foregroundColor: Colors.black,
              ),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );

    final saldo = double.tryParse(saldoCtrl.text.replaceAll(',', '.'));
    final pontos = int.tryParse(pontosCtrl.text.trim());
    saldoCtrl.dispose();
    pontosCtrl.dispose();

    if (salvar != true || !mounted) return;
    final resp = await OmniBackendUniversal.executar(
      OmniBackendMethods.adminPassengerUpdate,
      args: _authArgs(appState, {
        'passenger_id': (p['passenger_id'] ?? '').toString(),
        if (saldo != null) 'wallet_balance': saldo,
        if (pontos != null) 'loyalty_points': pontos,
        'loyalty_tier': tier,
      }),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(resp.mensagem.isNotEmpty ? resp.mensagem : 'Passageiro atualizado!')),
    );
    await _carregarTudo();
  }

  Future<void> _forcarCancelamentoCorrida(OmniAppState appState, String tripId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: OmniConstants.darkCard,
        title: const Text('Cancelar Corrida?', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Text(
          'Deseja encerrar administrativamente a corrida $tripId no MySQL e no Firebase RTDB?',
          style: const TextStyle(color: OmniConstants.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Voltar')),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: OmniConstants.rubyRedAlert,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirmar Cancelamento'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final resp = await OmniBackendUniversal.executar(
      OmniBackendMethods.adminTripForceCancel,
      args: _authArgs(appState, {
        'trip_id': tripId,
        'reason': 'cancelada_administracao_app',
      }),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(resp.mensagem.isNotEmpty ? resp.mensagem : 'Corrida cancelada.')),
    );
    await _carregarTudo();
  }

  Future<void> _atualizarStatusTicket(OmniAppState appState, String uid, String status) async {
    final resp = await OmniBackendUniversal.executar(
      OmniBackendMethods.adminTicketUpdate,
      args: _authArgs(appState, {
        'ticket_uid': uid,
        'status': status,
      }),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(resp.mensagem.isNotEmpty ? resp.mensagem : 'Ticket atualizado.')),
    );
    await _carregarTudo();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<OmniAppState>();

    return Scaffold(
      backgroundColor: OmniConstants.darkBackground,
      appBar: AppBar(
        backgroundColor: OmniConstants.darkSurface,
        titleSpacing: 14,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Central do Dono · OMNI Admin',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white),
            ),
            Text(
              'WP Admin: ${appState.wpAdminLogin.isNotEmpty ? appState.wpAdminLogin : appState.passageiro.email}',
              style: const TextStyle(fontSize: 10.5, color: OmniConstants.neonCyan),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Atualizar dados',
            onPressed: _carregando ? null : _carregarTudo,
            icon: _carregando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: OmniConstants.neonCyan),
                  )
                : const Icon(Icons.refresh_rounded, color: OmniConstants.neonCyan),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: TextButton.icon(
              onPressed: () => _entrarModoPassageiro(appState),
              style: TextButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan.withValues(alpha: 0.16),
                foregroundColor: OmniConstants.neonCyan,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: OmniConstants.neonCyan.withValues(alpha: 0.45)),
                ),
              ),
              icon: const Icon(Icons.directions_car_rounded, size: 16),
              label: const Text(
                'App Passageiro',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Sair da conta',
            onPressed: () => _encerrarSessao(appState),
            icon: const Icon(Icons.logout_rounded, color: OmniConstants.rubyRedAlert),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Barra de ações rápidas de alto nível (Modo Passageiro + Painel Web + Campanhas)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: const BoxDecoration(
                color: OmniConstants.darkSurface,
                border: Border(bottom: BorderSide(color: OmniConstants.darkBorder)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ElevatedButton.icon(
                      onPressed: () => _entrarModoPassageiro(appState),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: OmniConstants.neonCyan,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.directions_car_rounded, size: 16),
                      label: const Text(
                        'Modo Passageiro (Testar App)',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AdminCampanhasPassageiroScreen(
                              initialEmail: appState.passageiro.email,
                            ),
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OmniConstants.goldAccent,
                        side: const BorderSide(color: OmniConstants.goldAccent),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.campaign_rounded, size: 16),
                      label: const Text(
                        'Motor de Campanhas',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _abrirPainelWebPhp(appState),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: OmniConstants.darkBorder),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15, color: OmniConstants.neonCyan),
                      label: const Text(
                        'Painel Web PHP',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Navegação das 4 abas nativas
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: OmniConstants.darkBackground,
              child: Row(
                children: [
                  _AdminTabPill(
                    label: 'Visão Geral',
                    icon: Icons.dashboard_rounded,
                    selected: _tabIndex == 0,
                    onTap: () => setState(() => _tabIndex = 0),
                  ),
                  const SizedBox(width: 6),
                  _AdminTabPill(
                    label: 'Passageiros',
                    icon: Icons.people_alt_rounded,
                    selected: _tabIndex == 1,
                    onTap: () => setState(() => _tabIndex = 1),
                  ),
                  const SizedBox(width: 6),
                  _AdminTabPill(
                    label: 'Corridas',
                    icon: Icons.route_rounded,
                    selected: _tabIndex == 2,
                    onTap: () => setState(() => _tabIndex = 2),
                  ),
                  const SizedBox(width: 6),
                  _AdminTabPill(
                    label: 'SOS / Suporte',
                    icon: Icons.support_agent_rounded,
                    selected: _tabIndex == 3,
                    onTap: () => setState(() => _tabIndex = 3),
                  ),
                ],
              ),
            ),

            if (_erro != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: OmniConstants.rubyRedAlert.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: OmniConstants.rubyRedAlert.withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    _erro!,
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFFFCA5A5)),
                  ),
                ),
              ),

            Expanded(
              child: RefreshIndicator(
                color: OmniConstants.neonCyan,
                onRefresh: _carregarTudo,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                  child: _buildTabBody(appState),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabBody(OmniAppState appState) {
    switch (_tabIndex) {
      case 1:
        return _buildTabPassageiros(appState);
      case 2:
        return _buildTabCorridas(appState);
      case 3:
        return _buildTabTickets(appState);
      default:
        return _buildTabOverview(appState);
    }
  }

  Widget _buildTabOverview(OmniAppState appState) {
    final saFound = _overview['service_account_found'] == true;
    final oauthOk = _overview['oauth_token_ok'] == true;
    final revenue = (_overview['revenue_total'] as num?)?.toDouble() ?? 0.0;
    final sqlTokens = (_overview['sql_tokens_count'] as num?)?.toInt() ?? 0;
    final rtdbTokens = (_overview['rtdb_tokens_count'] as num?)?.toInt() ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Grid 2x3 de KPIs reais
        GridView.count(
          crossAxisCount: MediaQuery.of(context).size.width >= 680 ? 3 : 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.65,
          children: [
            _KpiCard(
              title: 'Passageiros',
              value: '${_overview['passengers_count'] ?? _passageiros.length}',
              icon: Icons.people_rounded,
              color: OmniConstants.neonCyan,
            ),
            _KpiCard(
              title: 'Corridas Ativas',
              value: '${_overview['trips_active'] ?? 0} / ${_overview['trips_total'] ?? _corridas.length}',
              icon: Icons.local_taxi_rounded,
              color: OmniConstants.goldAccent,
            ),
            _KpiCard(
              title: 'Receita Concluída',
              value: 'R\$ ${revenue.toStringAsFixed(2)}',
              icon: Icons.payments_rounded,
              color: const Color(0xFF34D399),
            ),
            _KpiCard(
              title: 'Motoristas Online',
              value: '${_overview['drivers_online_count'] ?? appState.motoristasOnline.length}',
              icon: Icons.wifi_tethering_rounded,
              color: OmniConstants.neonCyan,
            ),
            _KpiCard(
              title: 'Chamados / SOS',
              value: '${_overview['tickets_open'] ?? 0} abertos',
              icon: Icons.warning_amber_rounded,
              color: OmniConstants.rubyRedAlert,
            ),
            _KpiCard(
              title: 'Tokens Push FCM',
              value: '${sqlTokens > rtdbTokens ? sqlTokens : rtdbTokens} ativos',
              icon: Icons.notifications_active_rounded,
              color: OmniConstants.goldAccent,
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Status FCM / Firebase
        Container(
          padding: const EdgeInsets.all(14),
          decoration: OmniTheme.cardDecoration(
            backgroundColor: OmniConstants.darkCard,
            borderColor: (saFound && oauthOk)
                ? OmniConstants.emeraldSuccess.withValues(alpha: 0.45)
                : OmniConstants.amberWarning.withValues(alpha: 0.45),
            borderRadius: 16,
          ),
          child: Row(
            children: [
              Icon(
                (saFound && oauthOk) ? Icons.verified_rounded : Icons.info_outline_rounded,
                color: (saFound && oauthOk) ? const Color(0xFF34D399) : OmniConstants.amberWarning,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (saFound && oauthOk)
                          ? 'Firebase FCM HTTP v1 + RTDB Ativos'
                          : 'RTDB Ao Vivo · Service Account FCM pendente no PHP',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                    Text(
                      'Projeto Firebase: ${_overview['project_id'] ?? OmniRtdbConfig.projectId} · Domínio: ${appState.backendDominio}',
                      style: const TextStyle(fontSize: 10.5, color: OmniConstants.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Envio Rápido de Push Direto ou Broadcast
        Container(
          padding: const EdgeInsets.all(16),
          decoration: OmniTheme.cardDecoration(
            backgroundColor: OmniConstants.darkCard,
            borderColor: OmniConstants.darkBorder,
            borderRadius: 18,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.send_to_mobile_rounded, color: OmniConstants.neonCyan, size: 19),
                  SizedBox(width: 8),
                  Text(
                    'Disparo Rápido de Push (FCM + RTDB)',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pushTituloCtrl,
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Título da Notificação'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pushMsgCtrl,
                maxLines: 2,
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Mensagem para os Passageiros'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _pushCupomCtrl,
                      textCapitalization: TextCapitalization.characters,
                      style: const TextStyle(fontSize: 12.5, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'Cupom (opcional)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _pushPassengerIdCtrl,
                      style: const TextStyle(fontSize: 12.5, color: Colors.white),
                      decoration: const InputDecoration(labelText: 'ID Passageiro (vazio = todos)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _pushCidadeAlvo,
                dropdownColor: OmniConstants.darkCard,
                style: const TextStyle(fontSize: 12.5, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Cidade Alvo (quando broadcast)'),
                items: const [
                  DropdownMenuItem(value: 'todas', child: Text('Todas as Cidades')),
                  DropdownMenuItem(value: 'Camboriú', child: Text('Camboriú')),
                  DropdownMenuItem(value: 'Balneário Camboriú', child: Text('Balneário Camboriú')),
                  DropdownMenuItem(value: 'Itajaí', child: Text('Itajaí')),
                ],
                onChanged: (v) => setState(() => _pushCidadeAlvo = v ?? 'todas'),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: _enviandoPush ? null : () => _enviarPushDiretoOuBroadcast(appState),
                style: ElevatedButton.styleFrom(
                  backgroundColor: OmniConstants.neonCyan,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(double.infinity, 46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: _enviandoPush
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : const Icon(Icons.campaign_rounded, size: 18),
                label: Text(
                  _enviandoPush ? 'ENVIANDO PUSH...' : 'DISPARAR NOTIFICAÇÃO AGORA',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTabPassageiros(OmniAppState appState) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _buscaPassageiroCtrl,
                onSubmitted: (_) => _carregarTudo(),
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(
                  hintText: 'Buscar nome, e-mail ou telefone...',
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: OmniConstants.neonCyan),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _carregarTudo,
              style: ElevatedButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan,
                foregroundColor: Colors.black,
                minimumSize: const Size(56, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Icon(Icons.search_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_passageiros.isEmpty)
          const _EmptyAdminBox(text: 'Nenhum passageiro sincronizado no MySQL ainda.')
        else
          ..._passageiros.map((p) {
            final pid = (p['passenger_id'] ?? '').toString();
            final settingsMap = p['settings'] is Map ? Map<String, dynamic>.from(p['settings']) : null;
            final pagPadrao = settingsMap?['metodo_pagamento_padrao']?.toString().toUpperCase() ?? 'PIX';
            final wallet = (p['wallet_balance'] as num?)?.toDouble() ?? 0.0;
            final pts = (p['loyalty_points'] as num?)?.toInt() ?? 0;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: OmniTheme.cardDecoration(
                backgroundColor: OmniConstants.darkCard,
                borderColor: OmniConstants.darkBorder,
                borderRadius: 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          (p['full_name'] ?? 'Passageiro OMNI').toString(),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: (p['has_push_token'] == true
                                  ? OmniConstants.emeraldSuccess
                                  : OmniConstants.textDim)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          p['has_push_token'] == true ? 'FCM ATIVO' : 'SEM PUSH',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: p['has_push_token'] == true
                                ? const Color(0xFF34D399)
                                : OmniConstants.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${p['email'] ?? '—'} · ${p['phone'] ?? 'Sem fone'}',
                    style: const TextStyle(fontSize: 11.5, color: OmniConstants.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Saldo: R\$ ${wallet.toStringAsFixed(2)} · $pts pts (${p['loyalty_tier'] ?? 'OMNI Start'}) · Pgto Padrão: $pagPadrao',
                    style: const TextStyle(fontSize: 11, color: OmniConstants.neonCyan),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _abrirDialogEditarPassageiro(appState, p),
                        icon: const Icon(Icons.edit_rounded, size: 15),
                        label: const Text('Saldo / Pontos', style: TextStyle(fontSize: 11)),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          _pushPassengerIdCtrl.text = pid;
                          setState(() => _tabIndex = 0);
                        },
                        icon: const Icon(Icons.notifications_active_outlined, size: 15),
                        label: const Text('Push Direto', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildTabCorridas(OmniAppState appState) {
    const filtros = [
      ('', 'Todas'),
      ('SEARCHING', 'Buscando'),
      ('IN_PROGRESS', 'Em Viagem'),
      ('COMPLETED', 'Concluídas'),
      ('CANCELLED', 'Canceladas'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: filtros.map((f) {
              final active = _filtroCorrida == f.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f.$2),
                  selected: active,
                  onSelected: (_) {
                    setState(() => _filtroCorrida = f.$1);
                    _carregarTudo();
                  },
                  selectedColor: OmniConstants.neonCyan,
                  backgroundColor: OmniConstants.darkCard,
                  labelStyle: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.black : OmniConstants.textSecondary,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (_corridas.isEmpty)
          const _EmptyAdminBox(text: 'Nenhuma corrida encontrada para este filtro.')
        else
          ..._corridas.map((c) {
            final status = (c['status'] ?? '').toString().toUpperCase();
            final tripId = (c['trip_id'] ?? '').toString();
            final fare = (c['fare_amount'] as num?)?.toDouble() ?? 0.0;
            final podeCancelar = status != 'COMPLETED' && status != 'CANCELLED';

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: OmniTheme.cardDecoration(
                backgroundColor: OmniConstants.darkCard,
                borderColor: OmniConstants.darkBorder,
                borderRadius: 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${c['passenger_name'] ?? 'Passageiro'} · ${c['category'] ?? 'POP'}',
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: OmniConstants.neonCyan.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          status,
                          style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: OmniConstants.neonCyan),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'De: ${c['origin'] ?? '—'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: OmniConstants.textSecondary),
                  ),
                  Text(
                    'Para: ${c['destination'] ?? '—'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: OmniConstants.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'R\$ ${fare.toStringAsFixed(2)} · ID: $tripId',
                        style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: OmniConstants.goldAccent),
                      ),
                      if (podeCancelar)
                        TextButton(
                          onPressed: () => _forcarCancelamentoCorrida(appState, tripId),
                          style: TextButton.styleFrom(foregroundColor: OmniConstants.rubyRedAlert),
                          child: const Text('Cancelar Admin', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildTabTickets(OmniAppState appState) {
    const filtros = [
      ('', 'Todos'),
      ('OPEN', 'Abertos'),
      ('IN_PROGRESS', 'Em Análise'),
      ('RESOLVED', 'Resolvidos'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: filtros.map((f) {
              final active = _filtroTicket == f.$1;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(f.$2),
                  selected: active,
                  onSelected: (_) {
                    setState(() => _filtroTicket = f.$1);
                    _carregarTudo();
                  },
                  selectedColor: OmniConstants.neonCyan,
                  backgroundColor: OmniConstants.darkCard,
                  labelStyle: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.black : OmniConstants.textSecondary,
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (_tickets.isEmpty)
          const _EmptyAdminBox(text: 'Nenhum protocolo de suporte ou SOS encontrado.')
        else
          ..._tickets.map((t) {
            final uid = (t['ticket_uid'] ?? '').toString();
            final subject = (t['subject'] ?? '').toString();
            final status = (t['status'] ?? 'OPEN').toString().toUpperCase();
            final isSos = subject.toUpperCase().contains('SOS');

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: OmniTheme.cardDecoration(
                backgroundColor: OmniConstants.darkCard,
                borderColor: isSos
                    ? OmniConstants.rubyRedAlert.withValues(alpha: 0.6)
                    : OmniConstants.darkBorder,
                borderRadius: 16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isSos)
                        const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: Icon(Icons.sos_rounded, color: OmniConstants.rubyRedAlert, size: 18),
                        ),
                      Expanded(
                        child: Text(
                          subject,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: isSos ? const Color(0xFFFCA5A5) : Colors.white,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: (status == 'RESOLVED'
                                  ? OmniConstants.emeraldSuccess
                                  : OmniConstants.amberWarning)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                            color: status == 'RESOLVED'
                                ? const Color(0xFF34D399)
                                : OmniConstants.amberWarning,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (t['details'] ?? '').toString(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: OmniConstants.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (status != 'IN_PROGRESS')
                        OutlinedButton(
                          onPressed: () => _atualizarStatusTicket(appState, uid, 'IN_PROGRESS'),
                          child: const Text('Em Análise', style: TextStyle(fontSize: 11)),
                        ),
                      if (status != 'RESOLVED')
                        ElevatedButton(
                          onPressed: () => _atualizarStatusTicket(appState, uid, 'RESOLVED'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: OmniConstants.emeraldSuccess,
                            foregroundColor: Colors.black,
                          ),
                          child: const Text('Marcar Resolvido', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _AdminTabPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _AdminTabPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? OmniConstants.neonCyan : OmniConstants.darkCard,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? OmniConstants.neonCyan : OmniConstants.darkBorder,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: selected ? Colors.black : OmniConstants.neonCyan),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.black : OmniConstants.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _KpiCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: OmniTheme.cardDecoration(
        backgroundColor: OmniConstants.darkCard,
        borderColor: color.withValues(alpha: 0.35),
        borderRadius: 16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 17,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyAdminBox extends StatelessWidget {
  final String text;
  const _EmptyAdminBox({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: OmniTheme.cardDecoration(
        backgroundColor: OmniConstants.darkCard,
        borderColor: OmniConstants.darkBorder,
        borderRadius: 16,
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12.5, color: OmniConstants.textMuted),
      ),
    );
  }
}
