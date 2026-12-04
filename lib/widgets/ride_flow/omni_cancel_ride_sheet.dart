import 'package:flutter/material.dart';
import '../../constants/omni_constants.dart';
import '../../models/corrida_model.dart';

/// Resultado confirmado pelo passageiro ao cancelar a corrida
class OmniCancelConfirmation {
  final String motivo;
  final String? observacao;
  final double taxaPrevista;

  const OmniCancelConfirmation({
    required this.motivo,
    this.observacao,
    this.taxaPrevista = 0.0,
  });
}

/// Modal estruturado de cancelamento com seleção de motivo e regra transparente de taxa
Future<OmniCancelConfirmation?> showOmniCancelRideSheet(
  BuildContext context, {
  required OmniCorridaModel corrida,
}) {
  return showModalBottomSheet<OmniCancelConfirmation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _OmniCancelRideSheet(corrida: corrida),
  );
}

class _OmniCancelRideSheet extends StatefulWidget {
  final OmniCorridaModel corrida;

  const _OmniCancelRideSheet({required this.corrida});

  @override
  State<_OmniCancelRideSheet> createState() => _OmniCancelRideSheetState();
}

class _OmniCancelRideSheetState extends State<_OmniCancelRideSheet> {
  final TextEditingController _obsCtrl = TextEditingController();
  late String _motivoSelecionado;

  List<String> get _motivosDisponiveis {
    final s = widget.corrida.status;
    if (s == OmniStatusCorrida.buscandoMotorista || s == OmniStatusCorrida.solicitada) {
      return const [
        'Demorou para encontrar motorista',
        'Vou escolher outra categoria',
        'Endereço de partida ou destino incorreto',
        'Mudei de ideia / Não preciso mais',
      ];
    }
    if (s == OmniStatusCorrida.aguardandoPassageiro) {
      return const [
        'Não encontrei o motorista no ponto',
        'Motorista pediu para cancelar',
        'Imprevisto pessoal / não vou mais viajar',
        'Endereço de embarque incorreto',
      ];
    }
    return const [
      'Motorista está demorando muito / parado',
      'Motorista pediu para cancelar',
      'Endereço de embarque incorreto',
      'Imprevisto pessoal / não vou mais viajar',
    ];
  }

  @override
  void initState() {
    super.initState();
    _motivoSelecionado = _motivosDisponiveis.first;
  }

  @override
  void dispose() {
    _obsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final agora = DateTime.now();
    final taxa = widget.corrida.calcularTaxaCancelamento(
      motivo: _motivoSelecionado,
      referenciaAgora: agora,
    );
    final regra = widget.corrida.descreverRegraCancelamento(
      motivo: _motivoSelecionado,
      referenciaAgora: agora,
    );
    final bool isento = taxa <= 0.0;
    final Color corBanner = isento ? OmniConstants.emeraldSuccess : OmniConstants.rubyRedAlert;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
      padding: EdgeInsets.only(bottom: bottomInset),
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
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: OmniConstants.rubyRedAlert.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.cancel_outlined, color: OmniConstants.rubyRedAlert, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Cancelar viagem',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                      Text(
                        'Selecione o motivo para concluir o cancelamento',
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
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: corBanner.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: corBanner.withValues(alpha: 0.45)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              isento ? 'ISENTO DE TAXA' : 'TAXA DE CANCELAMENTO',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.9,
                                color: corBanner,
                              ),
                            ),
                            Text(
                              isento ? 'R\$ 0,00' : 'R\$ ${taxa.toStringAsFixed(2)}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: corBanner,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          regra,
                          style: const TextStyle(fontSize: 11.5, height: 1.4, color: OmniConstants.textSecondary),
                        ),
                        if (widget.corrida.distanciaDeslocadaMotoristaKm > 0) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Deslocamento real do motorista até você: ${widget.corrida.distanciaDeslocadaMotoristaKm.toStringAsFixed(2)} km',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: OmniConstants.neonCyan,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'POR QUE DESEJA CANCELAR?',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: OmniConstants.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ..._motivosDisponiveis.map((motivo) {
                    final active = _motivoSelecionado == motivo;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: active
                            ? OmniConstants.neonCyan.withValues(alpha: 0.10)
                            : OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: () => setState(() => _motivoSelecionado = motivo),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: active ? OmniConstants.neonCyan : OmniConstants.darkBorderSubtle,
                                width: active ? 1.4 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  active ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                                  size: 18,
                                  color: active ? OmniConstants.neonCyan : OmniConstants.textMuted,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    motivo,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 4),
                  TextField(
                    controller: _obsCtrl,
                    maxLines: 2,
                    style: const TextStyle(fontSize: 12.5, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Observação adicional (opcional)',
                      hintText: 'Ex.: motorista parou em outra rua',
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
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: OmniConstants.neonCyan,
                    foregroundColor: Colors.black,
                    minimumSize: const Size(double.infinity, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text(
                    'MANTER VIAGEM',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () {
                    final obs = _obsCtrl.text.trim();
                    Navigator.of(context).pop(
                      OmniCancelConfirmation(
                        motivo: _motivoSelecionado,
                        observacao: obs.isEmpty ? null : obs,
                        taxaPrevista: taxa,
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: OmniConstants.rubyRedAlert,
                    side: BorderSide(color: OmniConstants.rubyRedAlert.withValues(alpha: 0.55)),
                    minimumSize: const Size(double.infinity, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                    isento
                        ? 'CONFIRMAR CANCELAMENTO GRÁTIS'
                        : 'CONFIRMAR CANCELAMENTO (R\$ ${taxa.toStringAsFixed(2)})',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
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
