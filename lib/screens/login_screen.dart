import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config/omni_integration_contracts.dart';
import '../constants/omni_constants.dart';
import '../state/omni_app_state.dart';
import '../theme/omni_theme.dart';
import '../tools/auth_service.dart';
import '../tools/backends_service.dart';
import 'admin_dashboard_screen.dart';
import 'home_screen.dart';

/// Tela de Login / Cadastro em Primeiro Plano (antes de acessar o ecossistema OMNI)
/// - Passageiros validam via Firebase Auth e entram no fluxo normal de corridas.
/// - Administradores WordPress (Dono do App) entram automaticamente no Cenário Admin em Dart.
/// - Após autenticado, a sessão fica persistida em cache e os próximos acessos entram direto.
class OmniLoginScreen extends StatefulWidget {
  const OmniLoginScreen({super.key});

  @override
  State<OmniLoginScreen> createState() => _OmniLoginScreenState();
}

class _OmniLoginScreenState extends State<OmniLoginScreen> {
  bool _modoCadastro = false;
  bool _ocultarSenha = true;
  bool _carregando = false;
  String? _mensagemErro;
  String? _mensagemSucesso;

  final TextEditingController _nomeCtrl = TextEditingController();
  final TextEditingController _loginEmailCtrl = TextEditingController();
  final TextEditingController _telefoneCtrl = TextEditingController();
  final TextEditingController _cpfCtrl = TextEditingController();
  final TextEditingController _senhaCtrl = TextEditingController();

  @override
  void dispose() {
    _nomeCtrl.dispose();
    _loginEmailCtrl.dispose();
    _telefoneCtrl.dispose();
    _cpfCtrl.dispose();
    _senhaCtrl.dispose();
    super.dispose();
  }

  Future<void> _abrirConfigServidor(OmniAppState appState) async {
    final domainCtrl = TextEditingController(text: OmniRouterConfig.configuredInput);
    String protocoloSelecionado = OmniRouterConfig.configuredScheme;
    String? pingStatus;
    OmniBackendResponse? ultimaRespostaPing;
    bool testando = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: OmniConstants.darkCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: OmniConstants.darkBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.dns_rounded, color: OmniConstants.neonCyan, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Servidor / Domínio OMNI',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380, maxHeight: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Escolha o protocolo e informe o IP local ou domínio WordPress onde o backend PHP está instalado:',
                    style: TextStyle(fontSize: 12, color: OmniConstants.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            setDlgState(() => protocoloSelecionado = 'http');
                            appState.salvarBackendProtocolo('http', aquecer: false);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: protocoloSelecionado == 'http'
                                  ? OmniConstants.neonCyan.withValues(alpha: 0.14)
                                  : OmniConstants.darkSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: protocoloSelecionado == 'http'
                                    ? OmniConstants.neonCyan
                                    : OmniConstants.darkBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                Radio<String>(
                                  value: 'http',
                                  groupValue: protocoloSelecionado,
                                  activeColor: OmniConstants.neonCyan,
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  onChanged: (val) {
                                    if (val == null) return;
                                    setDlgState(() => protocoloSelecionado = val);
                                    appState.salvarBackendProtocolo(val, aquecer: false);
                                  },
                                ),
                                const SizedBox(width: 2),
                                const Expanded(
                                  child: Text(
                                    'HTTP',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            setDlgState(() => protocoloSelecionado = 'https');
                            appState.salvarBackendProtocolo('https', aquecer: false);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                            decoration: BoxDecoration(
                              color: protocoloSelecionado == 'https'
                                  ? OmniConstants.neonCyan.withValues(alpha: 0.14)
                                  : OmniConstants.darkSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: protocoloSelecionado == 'https'
                                    ? OmniConstants.neonCyan
                                    : OmniConstants.darkBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                Radio<String>(
                                  value: 'https',
                                  groupValue: protocoloSelecionado,
                                  activeColor: OmniConstants.neonCyan,
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  onChanged: (val) {
                                    if (val == null) return;
                                    setDlgState(() => protocoloSelecionado = val);
                                    appState.salvarBackendProtocolo(val, aquecer: false);
                                  },
                                ),
                                const SizedBox(width: 2),
                                const Expanded(
                                  child: Text(
                                    'HTTPS',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: domainCtrl,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Domínio ou IP',
                      hintText: 'Ex: 192.168.12.6 ou seusite.com.br',
                    ),
                  ),
                  if (pingStatus != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (pingStatus!.startsWith('OK')
                                  ? const Color(0xFF34D399)
                                  : OmniConstants.amberWarning)
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pingStatus!,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: pingStatus!.startsWith('OK')
                                  ? const Color(0xFF34D399)
                                  : OmniConstants.amberWarning,
                            ),
                          ),
                          if (ultimaRespostaPing != null &&
                              ultimaRespostaPing!.tentativas.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            ...ultimaRespostaPing!.tentativas.map((t) {
                              final cor = t.sucesso
                                  ? const Color(0xFF34D399)
                                  : OmniConstants.textMuted;
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '• ${t.protocolo} (${t.latenciaMs} ms · HTTP ${t.statusCode}): ${t.mensagem}',
                                  style: TextStyle(fontSize: 10.5, color: cor),
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: testando
                  ? null
                  : () async {
                      setDlgState(() {
                        testando = true;
                        ultimaRespostaPing = null;
                        pingStatus =
                            'Testando conexão ${protocoloSelecionado.toUpperCase()} (aguarde, tempo limite ampliado)...';
                      });
                      await appState.salvarBackendDominio(
                        domainCtrl.text.trim(),
                        preferredScheme: protocoloSelecionado,
                        aquecer: false,
                      );
                      final resp = await OmniBackendUniversal.testarComunicacaoHibrida(
                        targetMethod: OmniBackendMethods.systemPing,
                      );
                      if (ctx.mounted) {
                        setDlgState(() {
                          testando = false;
                          ultimaRespostaPing = resp;
                          pingStatus = resp.sucesso
                              ? 'OK · Conectado em ${resp.urlUtilizada ?? OmniRouterConfig.baseUrl}'
                              : 'Falha via ${protocoloSelecionado.toUpperCase()} ao conectar ao backend OMNI';
                        });
                      }
                    },
              child: const Text('Testar Ping', style: TextStyle(color: OmniConstants.neonCyan)),
            ),
            ElevatedButton(
              onPressed: testando
                  ? null
                  : () async {
                      await appState.salvarBackendDominio(
                        domainCtrl.text.trim(),
                        preferredScheme: protocoloSelecionado,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan,
                foregroundColor: Colors.black,
              ),
              child: const Text('Salvar', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );

    domainCtrl.dispose();
  }

  Future<void> _abrirRecuperarSenha() async {
    final resetCtrl = TextEditingController(
      text: _loginEmailCtrl.text.contains('@') ? _loginEmailCtrl.text.trim() : '',
    );
    bool enviando = false;
    String? feedback;
    bool sucesso = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: OmniConstants.darkCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: OmniConstants.darkBorder),
          ),
          title: const Text(
            'Redefinir senha',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Enviaremos um link de redefinição para o e-mail cadastrado na sua conta de passageiro:',
                style: TextStyle(fontSize: 12, color: OmniConstants.textSecondary),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: resetCtrl,
                keyboardType: TextInputType.emailAddress,
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Seu e-mail'),
              ),
              if (feedback != null) ...[
                const SizedBox(height: 10),
                Text(
                  feedback!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: sucesso ? const Color(0xFF34D399) : const Color(0xFFFCA5A5),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fechar'),
            ),
            ElevatedButton(
              onPressed: enviando
                  ? null
                  : () async {
                      setDlgState(() {
                        enviando = true;
                        feedback = null;
                      });
                      final res = await OmniAuthService.sendPasswordResetFirebase(resetCtrl.text);
                      if (ctx.mounted) {
                        setDlgState(() {
                          enviando = false;
                          sucesso = res.sucesso;
                          feedback = res.sucesso
                              ? 'E-mail de redefinição enviado! Verifique sua caixa de entrada e spam.'
                              : (res.erro ?? 'Não foi possível enviar.');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan,
                foregroundColor: Colors.black,
              ),
              child: Text(
                enviando ? 'Enviando...' : 'Enviar Link',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );

    resetCtrl.dispose();
  }

  Future<void> _entrarComGoogle() async {
    if (_carregando) return;
    FocusScope.of(context).unfocus();
    final appState = context.read<OmniAppState>();

    setState(() {
      _carregando = true;
      _mensagemErro = null;
      _mensagemSucesso = null;
    });

    try {
      final fbRes = await OmniAuthService.signInWithGoogleFirebase();
      if (!mounted) return;
      if (!fbRes.sucesso) {
        setState(() => _mensagemErro = fbRes.erro ?? 'Não foi possível entrar com Google.');
        return;
      }

      await appState.concluirLoginPassageiro(
        uid: fbRes.uid,
        nome: fbRes.displayName,
        email: fbRes.email,
        telefone: fbRes.phone,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const OmniHomeScreen()),
        (_) => false,
      );
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _abrirLoginTelefoneSms() async {
    final phoneCtrl = TextEditingController(text: _telefoneCtrl.text.trim());
    final nameCtrl = TextEditingController(text: _nomeCtrl.text.trim());
    final codeCtrl = TextEditingController();
    String verificationId = '';
    bool aguardandoCodigo = false;
    bool processando = false;
    String? feedback;
    final appState = context.read<OmniAppState>();

    await showDialog<void>(
      context: context,
      barrierDismissible: !processando,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: OmniConstants.darkCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: OmniConstants.darkBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.sms_outlined, color: OmniConstants.neonCyan, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Entrar com Celular (SMS)',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                aguardandoCodigo
                    ? 'Digite o código de 6 dígitos enviado por SMS para ${phoneCtrl.text.trim()}:'
                    : 'Igual aos grandes apps de mobilidade: receba um código SMS para entrar ou criar sua conta na hora.',
                style: const TextStyle(fontSize: 12, color: OmniConstants.textSecondary),
              ),
              const SizedBox(height: 12),
              if (!aguardandoCodigo) ...[
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(fontSize: 13, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Seu nome (se for novo acesso)',
                    prefixIcon: Icon(Icons.person_outline_rounded, size: 18, color: OmniConstants.neonCyan),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  style: const TextStyle(fontSize: 13.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'DDD + Celular',
                    hintText: '(47) 99999-9999',
                    prefixIcon: Icon(Icons.phone_android_rounded, size: 18, color: OmniConstants.neonCyan),
                  ),
                ),
              ] else ...[
                TextField(
                  controller: codeCtrl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                    color: OmniConstants.neonCyan,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Código SMS (6 dígitos)',
                    counterText: '',
                  ),
                ),
              ],
              if (feedback != null) ...[
                const SizedBox(height: 10),
                Text(
                  feedback!,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFFFCA5A5)),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: processando ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: processando
                  ? null
                  : () async {
                      if (!aguardandoCodigo) {
                        setDlgState(() {
                          processando = true;
                          feedback = null;
                        });
                        final res = await OmniAuthService.sendPhoneOtpFirebase(
                          rawPhone: phoneCtrl.text,
                        );
                        if (!ctx.mounted) return;
                        if (res.sucesso && res.autoVerified && res.autoAuthResult != null) {
                          final a = res.autoAuthResult!;
                          await appState.concluirLoginPassageiro(
                            uid: a.uid,
                            nome: a.displayName.isNotEmpty ? a.displayName : nameCtrl.text,
                            email: a.email,
                            telefone: a.phone.isNotEmpty ? a.phone : phoneCtrl.text,
                          );
                          if (!mounted) return;
                          Navigator.of(ctx).pop();
                          Navigator.of(context).pushAndRemoveUntil(
                            MaterialPageRoute(builder: (_) => const OmniHomeScreen()),
                            (_) => false,
                          );
                          return;
                        }
                        setDlgState(() {
                          processando = false;
                          if (res.sucesso && res.verificationId.isNotEmpty) {
                            verificationId = res.verificationId;
                            aguardandoCodigo = true;
                            feedback = null;
                          } else {
                            feedback = res.erro ?? 'Não foi possível enviar o SMS.';
                          }
                        });
                      } else {
                        setDlgState(() {
                          processando = true;
                          feedback = null;
                        });
                        final authRes = await OmniAuthService.verifyPhoneOtpFirebase(
                          verificationId: verificationId,
                          smsCode: codeCtrl.text,
                          rawPhone: phoneCtrl.text,
                          fallbackName: nameCtrl.text,
                        );
                        if (!ctx.mounted) return;
                        if (!authRes.sucesso) {
                          setDlgState(() {
                            processando = false;
                            feedback = authRes.erro ?? 'Código inválido.';
                          });
                          return;
                        }
                        await appState.concluirLoginPassageiro(
                          uid: authRes.uid,
                          nome: authRes.displayName,
                          email: authRes.email,
                          telefone: authRes.phone,
                        );
                        if (!mounted) return;
                        Navigator.of(ctx).pop();
                        Navigator.of(context).pushAndRemoveUntil(
                          MaterialPageRoute(builder: (_) => const OmniHomeScreen()),
                          (_) => false,
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan,
                foregroundColor: Colors.black,
              ),
              child: Text(
                processando
                    ? 'Validando...'
                    : (aguardandoCodigo ? 'Confirmar SMS' : 'Enviar SMS'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );

    phoneCtrl.dispose();
    nameCtrl.dispose();
    codeCtrl.dispose();
  }

  Future<void> _abrirLoginLinkEmail() async {
    final linkEmailCtrl = TextEditingController(
      text: _loginEmailCtrl.text.contains('@') ? _loginEmailCtrl.text.trim() : '',
    );
    bool enviando = false;
    String? feedback;
    bool sucesso = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: OmniConstants.darkCard,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: OmniConstants.darkBorder),
          ),
          title: const Row(
            children: [
              Icon(Icons.mark_email_read_outlined, color: OmniConstants.neonCyan, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Acesso Sem Senha por E-mail',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Enviamos um link mágico de acesso único para o seu e-mail cadastrado:',
                style: TextStyle(fontSize: 12, color: OmniConstants.textSecondary),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: linkEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                style: const TextStyle(fontSize: 13, color: Colors.white),
                decoration: const InputDecoration(labelText: 'Seu e-mail'),
              ),
              if (feedback != null) ...[
                const SizedBox(height: 10),
                Text(
                  feedback!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: sucesso ? const Color(0xFF34D399) : const Color(0xFFFCA5A5),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Fechar'),
            ),
            ElevatedButton(
              onPressed: enviando
                  ? null
                  : () async {
                      setDlgState(() {
                        enviando = true;
                        feedback = null;
                      });
                      final res = await OmniAuthService.sendEmailSignInLinkFirebase(linkEmailCtrl.text);
                      if (ctx.mounted) {
                        setDlgState(() {
                          enviando = false;
                          sucesso = res.sucesso;
                          feedback = res.sucesso
                              ? 'Link mágico enviado! Abra o link recebido no seu e-mail.'
                              : (res.erro ?? 'Falha ao enviar link.');
                        });
                      }
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan,
                foregroundColor: Colors.black,
              ),
              child: Text(
                enviando ? 'Enviando...' : 'Enviar Link',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );

    linkEmailCtrl.dispose();
  }

  Future<void> _submeter() async {
    if (_carregando) return;
    FocusScope.of(context).unfocus();

    final appState = context.read<OmniAppState>();
    final identifier = _loginEmailCtrl.text.trim();
    final senha = _senhaCtrl.text;

    setState(() {
      _carregando = true;
      _mensagemErro = null;
      _mensagemSucesso = null;
    });

    try {
      if (_modoCadastro) {
        final fbRes = await OmniAuthService.registerPassengerFirebase(
          name: _nomeCtrl.text,
          email: identifier,
          password: senha,
        );
        if (!mounted) return;
        if (!fbRes.sucesso) {
          setState(() => _mensagemErro = fbRes.erro ?? 'Falha ao cadastrar passageiro.');
          return;
        }

        await appState.concluirLoginPassageiro(
          uid: fbRes.uid,
          nome: _nomeCtrl.text.trim(),
          email: fbRes.email,
          telefone: _telefoneCtrl.text.trim(),
          cpf: _cpfCtrl.text.trim(),
        );
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const OmniHomeScreen()),
          (_) => false,
        );
        return;
      }

      // Fluxo Entrar:
      // 1) Verifica primeiro se é Administrador WordPress (Dono do App) no backend PHP
      if (identifier.isEmpty || senha.isEmpty) {
        setState(() => _mensagemErro = 'Informe seu e-mail (ou usuário WP Admin) e sua senha.');
        return;
      }

      final wpRes = await OmniAuthService.tryWpAdminLogin(
        login: identifier,
        password: senha,
      );

      if (!mounted) return;
      if (wpRes.sucesso && wpRes.isWpAdmin) {
        await appState.concluirLoginWpAdmin(
          wpLogin: wpRes.wpLogin,
          email: wpRes.wpEmail,
          displayName: wpRes.displayName,
          adminToken: wpRes.adminToken,
          panelUrl: wpRes.panelUrl,
          handoffUrl: wpRes.panelHandoffUrl,
        );
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const OmniAdminDashboardScreen()),
          (_) => false,
        );
        return;
      }

      // 2) Se não for WP Admin e não parecer e-mail, exibe orientação específica
      if (!identifier.contains('@')) {
        setState(() {
          _mensagemErro = wpRes.erroConexao
              ? 'Não foi possível conectar ao servidor WordPress (${appState.backendDominio}). Verifique o domínio no ícone de servidor acima ou entre com seu e-mail de passageiro.'
              : '${wpRes.erro ?? 'Usuário administrador não reconhecido.'} Para entrar como passageiro, informe seu e-mail completo.';
        });
        return;
      }

      // 3) Valida como Passageiro no Firebase Auth
      final fbRes = await OmniAuthService.signInPassengerFirebase(
        email: identifier,
        password: senha,
      );
      if (!mounted) return;
      if (!fbRes.sucesso) {
        setState(() => _mensagemErro = fbRes.erro ?? 'Falha ao entrar.');
        return;
      }

      await appState.concluirLoginPassageiro(
        uid: fbRes.uid,
        nome: fbRes.displayName,
        email: fbRes.email,
      );
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const OmniHomeScreen()),
        (_) => false,
      );
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<OmniAppState>();

    return Scaffold(
      backgroundColor: OmniConstants.darkBackground,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Barra superior discreta com configuração de servidor/domínio
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      InkWell(
                        onTap: () => _abrirConfigServidor(appState),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                          decoration: BoxDecoration(
                            color: OmniConstants.darkSurface,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: OmniConstants.darkBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.dns_rounded, size: 14, color: OmniConstants.neonCyan),
                              const SizedBox(width: 6),
                              Text(
                                appState.backendDominio,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: OmniConstants.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Identidade Visual OMNI Passageiro
                  Center(
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        shape: BoxShape.circle,
                        border: Border.all(color: OmniConstants.neonCyan, width: 1.8),
                        boxShadow: [
                          BoxShadow(
                            color: OmniConstants.neonCyan.withValues(alpha: 0.28),
                            blurRadius: 22,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.navigation_rounded,
                        size: 36,
                        color: OmniConstants.neonCyan,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'OMNI MOBILIDADE',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2.2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _modoCadastro
                        ? 'Crie sua conta de passageiro para viajar com segurança'
                        : 'Entre na sua conta para solicitar corridas e benefícios',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12.5, color: OmniConstants.textMuted),
                  ),
                  const SizedBox(height: 22),

                  // Card principal de autenticação
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: OmniTheme.cardDecoration(
                      backgroundColor: OmniConstants.darkCard,
                      borderColor: OmniConstants.darkBorder,
                      borderRadius: 24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Seletor Entrar | Criar Conta
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: OmniConstants.darkSurface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: OmniConstants.darkBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _LoginModeTab(
                                  label: 'Entrar',
                                  selected: !_modoCadastro,
                                  onTap: () => setState(() {
                                    _modoCadastro = false;
                                    _mensagemErro = null;
                                  }),
                                ),
                              ),
                              Expanded(
                                child: _LoginModeTab(
                                  label: 'Criar Conta',
                                  selected: _modoCadastro,
                                  onTap: () => setState(() {
                                    _modoCadastro = true;
                                    _mensagemErro = null;
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        if (_modoCadastro) ...[
                          TextField(
                            controller: _nomeCtrl,
                            textCapitalization: TextCapitalization.words,
                            style: const TextStyle(fontSize: 13.5, color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'Nome completo',
                              prefixIcon: Icon(Icons.person_outline_rounded, size: 19, color: OmniConstants.neonCyan),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        TextField(
                          controller: _loginEmailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          enableSuggestions: false,
                          style: const TextStyle(fontSize: 13.5, color: Colors.white),
                          decoration: InputDecoration(
                            labelText: _modoCadastro ? 'E-mail' : 'E-mail ou Usuário Admin',
                            hintText: _modoCadastro
                                ? 'seuemail@exemplo.com'
                                : 'E-mail de passageiro ou login WP Admin',
                            prefixIcon: const Icon(Icons.alternate_email_rounded, size: 19, color: OmniConstants.neonCyan),
                          ),
                        ),
                        const SizedBox(height: 12),

                        if (_modoCadastro) ...[
                          TextField(
                            controller: _telefoneCtrl,
                            keyboardType: TextInputType.phone,
                            style: const TextStyle(fontSize: 13.5, color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'WhatsApp / Celular',
                              hintText: '(47) 99999-9999',
                              prefixIcon: Icon(Icons.phone_outlined, size: 19, color: OmniConstants.neonCyan),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _cpfCtrl,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(fontSize: 13.5, color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'CPF (opcional · usado para Pix e recibos)',
                              prefixIcon: Icon(Icons.badge_outlined, size: 19, color: OmniConstants.neonCyan),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        TextField(
                          controller: _senhaCtrl,
                          obscureText: _ocultarSenha,
                          onSubmitted: (_) => _submeter(),
                          style: const TextStyle(fontSize: 13.5, color: Colors.white),
                          decoration: InputDecoration(
                            labelText: 'Senha',
                            prefixIcon: const Icon(Icons.lock_outline_rounded, size: 19, color: OmniConstants.neonCyan),
                            suffixIcon: IconButton(
                              onPressed: () => setState(() => _ocultarSenha = !_ocultarSenha),
                              icon: Icon(
                                _ocultarSenha ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                size: 19,
                                color: OmniConstants.textMuted,
                              ),
                            ),
                          ),
                        ),

                        if (!_modoCadastro) ...[
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _abrirRecuperarSenha,
                              style: TextButton.styleFrom(
                                foregroundColor: OmniConstants.neonCyan,
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Esqueci minha senha',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],

                        if (_mensagemErro != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: OmniConstants.rubyRedAlert.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: OmniConstants.rubyRedAlert.withValues(alpha: 0.45)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.error_outline_rounded, size: 17, color: Color(0xFFFCA5A5)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _mensagemErro!,
                                    style: const TextStyle(fontSize: 12, color: Color(0xFFFCA5A5)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        if (_mensagemSucesso != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: OmniConstants.emeraldSuccess.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              _mensagemSucesso!,
                              style: const TextStyle(fontSize: 12, color: Color(0xFF6EE7B7)),
                            ),
                          ),
                        ],

                        const SizedBox(height: 16),
                        Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: OmniConstants.neonCyan.withValues(alpha: 0.35),
                                blurRadius: 18,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            onPressed: _carregando ? null : _submeter,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: OmniConstants.neonCyan,
                              foregroundColor: Colors.black,
                              disabledBackgroundColor: OmniConstants.neonCyan.withValues(alpha: 0.6),
                              minimumSize: const Size(double.infinity, 52),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              elevation: 0,
                            ),
                            child: _carregando
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2.5),
                                  )
                                : Text(
                                    _modoCadastro ? 'CRIAR CONTA DE PASSAGEIRO' : 'ENTRAR NO OMNI',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        const Row(
                          children: [
                            Expanded(child: Divider(color: OmniConstants.darkBorder)),
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                'ou continue com',
                                style: TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
                              ),
                            ),
                            Expanded(child: Divider(color: OmniConstants.darkBorder)),
                          ],
                        ),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: _carregando ? null : _entrarComGoogle,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: OmniConstants.darkSurface,
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: OmniConstants.darkBorder),
                            minimumSize: const Size(double.infinity, 48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Text(
                              'G',
                              style: TextStyle(
                                color: Color(0xFFEA4335),
                                fontWeight: FontWeight.w900,
                                fontSize: 13.5,
                              ),
                            ),
                          ),
                          label: const Text(
                            'Continuar com Google',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _carregando ? null : _abrirLoginTelefoneSms,
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: OmniConstants.darkSurface,
                                  foregroundColor: OmniConstants.textSecondary,
                                  side: const BorderSide(color: OmniConstants.darkBorder),
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.sms_outlined, size: 16, color: OmniConstants.neonCyan),
                                label: const Text(
                                  'Celular (SMS)',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _carregando ? null : _abrirLoginLinkEmail,
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: OmniConstants.darkSurface,
                                  foregroundColor: OmniConstants.textSecondary,
                                  side: const BorderSide(color: OmniConstants.darkBorder),
                                  minimumSize: const Size(0, 44),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const Icon(Icons.bolt_rounded, size: 16, color: OmniConstants.goldAccent),
                                label: const Text(
                                  'Link Mágico',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Seu acesso fica salvo com segurança neste aparelho para que você entre direto nas próximas viagens.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: OmniConstants.textDim),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoginModeTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LoginModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? OmniConstants.neonCyan : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: selected ? Colors.black : OmniConstants.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
