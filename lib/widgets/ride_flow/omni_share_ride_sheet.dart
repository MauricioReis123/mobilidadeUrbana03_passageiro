import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../constants/omni_constants.dart';
import '../../models/corrida_model.dart';
import '../../models/passenger_settings_model.dart';
import '../../state/omni_app_state.dart';
import '../omni_passenger_settings_sheet.dart';

/// Abre o painel de compartilhamento real de segurança da viagem (Firebase RTDB + WhatsApp/SMS/Copy)
Future<void> showOmniShareRideSheet(
  BuildContext context, {
  required OmniCorridaModel corrida,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _OmniShareRideSheet(corrida: corrida),
  );
}

class _OmniShareRideSheet extends StatefulWidget {
  final OmniCorridaModel corrida;

  const _OmniShareRideSheet({required this.corrida});

  @override
  State<_OmniShareRideSheet> createState() => _OmniShareRideSheetState();
}

class _OmniShareRideSheetState extends State<_OmniShareRideSheet> {
  bool _gerando = true;
  bool _copiado = false;
  String _token = '';
  String _url = '';
  String _mensagem = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepararLink());
  }

  Future<void> _prepararLink() async {
    final appState = context.read<OmniAppState>();
    final res = await appState.gerarOuObterLinkCompartilhamento();
    if (!mounted) return;
    setState(() {
      _token = res.token;
      _url = res.url;
      _mensagem = res.mensagemResumo;
      _gerando = false;
    });
  }

  Future<void> _copiarResumo() async {
    final texto = _mensagem.isNotEmpty ? _mensagem : _url;
    if (texto.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: texto));
    if (!mounted) return;
    setState(() => _copiado = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Link e resumo da corrida copiados!')),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiado = false);
    });
  }

  Future<void> _enviarWhatsApp({OmniContatoConfianca? contato}) async {
    final textoEncoded = Uri.encodeComponent(_mensagem);
    final phone = contato?.telefoneWhatsapp ?? '';
    final uri = Uri.parse(
      phone.isNotEmpty
          ? 'https://wa.me/$phone?text=$textoEncoded'
          : 'https://wa.me/?text=$textoEncoded',
    );
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        await _copiarResumo();
      }
    } catch (_) {
      if (mounted) await _copiarResumo();
    }
  }

  Future<void> _enviarSms(OmniContatoConfianca contato) async {
    final phone = contato.telefoneLimpo;
    if (phone.isEmpty) {
      await _copiarResumo();
      return;
    }
    final uri = Uri(
      scheme: 'sms',
      path: phone,
      queryParameters: {'body': _mensagem},
    );
    try {
      final launched = await launchUrl(uri);
      if (!launched && mounted) {
        await _copiarResumo();
      }
    } catch (_) {
      if (mounted) await _copiarResumo();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<OmniAppState>();
    final contatos = appState.settings.contatosEfetivos;
    final drv = widget.corrida.motorista;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      decoration: const BoxDecoration(
        color: OmniConstants.darkCard,
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(999)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: OmniConstants.emeraldSuccess.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.share_location_rounded, color: OmniConstants.emeraldSuccess, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Compartilhar viagem ao vivo',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                      Text(
                        'Rastreamento sincronizado no Firebase RTDB',
                        style: TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: OmniConstants.textMuted, size: 20),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: OmniConstants.darkSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: OmniConstants.emeraldSuccess.withValues(alpha: 0.45)),
                    ),
                    child: _gerando
                        ? const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: OmniConstants.emeraldSuccess,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Text(
                                  'Gerando link de rastreamento em tempo real...',
                                  style: TextStyle(fontSize: 12, color: OmniConstants.textSecondary),
                                ),
                              ],
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'LINK AO VIVO ATIVO',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.9,
                                      color: OmniConstants.emeraldSuccess,
                                    ),
                                  ),
                                  Text(
                                    _token,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10,
                                      color: OmniConstants.textDim,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _url,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  color: OmniConstants.neonCyan,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                drv != null
                                    ? 'Inclui motorista (${drv.nome} · ${drv.placaVeiculo}), rota e posição GPS atualizada.'
                                    : 'Inclui origem, destino, paradas e atualiza assim que o motorista aceitar.',
                                style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'CONTATOS DE CONFIANÇA',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: OmniConstants.textMuted,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final nav = Navigator.of(context);
                          nav.pop();
                          await showOmniPassengerSettingsSheet(nav.context);
                        },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: const Size(0, 28),
                        ),
                        child: const Text(
                          'Gerenciar contatos',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: OmniConstants.neonCyan),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (contatos.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: OmniConstants.darkBorderSubtle),
                      ),
                      child: const Text(
                        'Nenhum contato de confiança cadastrado ainda. Você pode enviar para qualquer contato pelo WhatsApp abaixo ou cadastrar em Perfil & Configurações.',
                        style: TextStyle(fontSize: 11.5, height: 1.4, color: OmniConstants.textMuted),
                      ),
                    )
                  else
                    ...contatos.map(
                      (c) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: OmniConstants.darkSurface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: OmniConstants.darkBorderSubtle),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 17,
                              backgroundColor: OmniConstants.neonCyan.withValues(alpha: 0.14),
                              child: Text(
                                c.nome.isNotEmpty ? c.nome[0].toUpperCase() : 'C',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: OmniConstants.neonCyan,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.nome,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    c.telefone.isNotEmpty ? c.telefone : 'Sem telefone',
                                    style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: _gerando ? null : () => _enviarWhatsApp(contato: c),
                              tooltip: 'Enviar via WhatsApp',
                              icon: const Icon(Icons.chat_rounded, color: OmniConstants.emeraldSuccess, size: 20),
                            ),
                            IconButton(
                              onPressed: _gerando ? null : () => _enviarSms(c),
                              tooltip: 'Enviar via SMS',
                              icon: const Icon(Icons.sms_outlined, color: OmniConstants.neonCyan, size: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
            decoration: const BoxDecoration(
              color: OmniConstants.darkSurface,
              border: Border(top: BorderSide(color: OmniConstants.darkBorder)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  onPressed: _gerando ? null : () => _enviarWhatsApp(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: OmniConstants.emeraldSuccess,
                    foregroundColor: Colors.black,
                    minimumSize: const Size(double.infinity, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: const Icon(Icons.send_rounded, size: 17),
                  label: const Text(
                    'ENVIAR VIA WHATSAPP',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _gerando ? null : _copiarResumo,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: OmniConstants.neonCyan,
                    side: BorderSide(color: OmniConstants.neonCyan.withValues(alpha: 0.5)),
                    minimumSize: const Size(double.infinity, 42),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  icon: Icon(_copiado ? Icons.check_rounded : Icons.copy_rounded, size: 16),
                  label: Text(
                    _copiado ? 'LINK E RESUMO COPIADOS!' : 'COPIAR LINK E DADOS DA VIAGEM',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
