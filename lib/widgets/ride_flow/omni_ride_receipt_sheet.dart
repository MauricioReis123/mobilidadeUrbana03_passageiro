import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../constants/omni_constants.dart';
import '../../models/corrida_model.dart';
import '../../state/omni_app_state.dart';
import 'omni_support_tickets_sheet.dart';

/// Modal Executivo de Recibo Detalhado OMNI — unifica visualização para
/// corrida recém-concluída (`OmniCorridaModel`) ou item do histórico (`OmniHistoricoCorrida`).
Future<void> showOmniRideReceiptSheet(
  BuildContext context, {
  OmniHistoricoCorrida? historico,
  OmniCorridaModel? corrida,
  double gorjeta = 0.0,
  double taxaEspera = 0.0,
}) {
  assert(historico != null || corrida != null);
  final data = historico != null
      ? _OmniReceiptData.fromHistorico(historico)
      : _OmniReceiptData.fromCorrida(
          corrida!,
          gorjeta: gorjeta,
          taxaEspera: taxaEspera,
        );

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _OmniRideReceiptSheet(data: data, historico: historico),
  );
}

class _OmniReceiptData {
  final String id;
  final DateTime dataHora;
  final String categoriaNome;
  final String origem;
  final String destino;
  final List<String> paradas;
  final double distanciaKm;
  final int tempoMinutos;
  final int? avaliacao;
  final int? pontosGanhos;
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
  final double gorjeta;
  final double valorTotal;
  final String statusPagamento;
  final String? motoristaNome;
  final String? motoristaVeiculo;
  final String? motoristaPlaca;
  final String? pixTransacaoId;

  const _OmniReceiptData({
    required this.id,
    required this.dataHora,
    required this.categoriaNome,
    required this.origem,
    required this.destino,
    required this.paradas,
    required this.distanciaKm,
    required this.tempoMinutos,
    this.avaliacao,
    this.pontosGanhos,
    required this.metodoPagamento,
    required this.perfilPagamento,
    this.cartaoResumo,
    required this.valorAbatidoCarteira,
    required this.valorCobradoMetodo,
    this.cupomAplicado,
    required this.descontoAplicado,
    required this.tarifaBase,
    required this.valorDistancia,
    required this.valorTempo,
    required this.taxaParadas,
    required this.taxaEspera,
    required this.gorjeta,
    required this.valorTotal,
    required this.statusPagamento,
    this.motoristaNome,
    this.motoristaVeiculo,
    this.motoristaPlaca,
    this.pixTransacaoId,
  });

  factory _OmniReceiptData.fromHistorico(OmniHistoricoCorrida h) {
    return _OmniReceiptData(
      id: h.id,
      dataHora: h.concluidaEm,
      categoriaNome: h.categoriaNome,
      origem: h.origem,
      destino: h.destino,
      paradas: h.paradas,
      distanciaKm: h.distanciaKm,
      tempoMinutos: h.tempoMinutos,
      avaliacao: h.avaliacao,
      pontosGanhos: h.pontosGanhos,
      metodoPagamento: h.metodoPagamento,
      perfilPagamento: h.perfilPagamento,
      cartaoResumo: h.cartaoResumo,
      valorAbatidoCarteira: h.valorAbatidoCarteira,
      valorCobradoMetodo: h.valorCobradoMetodo,
      cupomAplicado: h.cupomAplicado,
      descontoAplicado: h.descontoAplicado,
      tarifaBase: h.tarifaBase,
      valorDistancia: h.valorDistancia,
      valorTempo: h.valorTempo,
      taxaParadas: h.taxaParadas,
      taxaEspera: h.taxaEspera,
      gorjeta: h.gorjeta,
      valorTotal: h.valorTotal,
      statusPagamento: h.statusPagamento,
      motoristaNome: h.motoristaNome,
      motoristaVeiculo: h.motoristaVeiculo,
      motoristaPlaca: h.motoristaPlaca,
      pixTransacaoId: h.pixTransacaoId,
    );
  }

  factory _OmniReceiptData.fromCorrida(
    OmniCorridaModel c, {
    double gorjeta = 0.0,
    double taxaEspera = 0.0,
  }) {
    final valorCorrida = c.valorFinal ?? c.valorEstimado;
    final tarifaBase = c.categoria.tarifaBase;
    final valorDistancia =
        double.parse((c.distanciaKm * c.categoria.valorKm).toStringAsFixed(2));
    final valorTempo =
        double.parse((c.tempoMinutos * c.categoria.valorMinuto).toStringAsFixed(2));
    final taxaParadas = double.parse((c.paradas.length * 1.50).toStringAsFixed(2));
    final esperaVal = double.parse((taxaEspera > 0 ? taxaEspera : c.taxaEspera).toStringAsFixed(2));
    final bruto = math.max(
      c.categoria.tarifaMinima,
      tarifaBase + valorDistancia + valorTempo + taxaParadas,
    );
    final desconto = double.parse(math.max(0.0, bruto - valorCorrida).toStringAsFixed(2));
    final total = double.parse((valorCorrida + esperaVal + gorjeta).toStringAsFixed(2));
    final cobradoMetodo =
        double.parse(math.max(0.0, total - c.valorAbatidoCarteira).toStringAsFixed(2));
    final drv = c.motorista;

    return _OmniReceiptData(
      id: c.id,
      dataHora: c.criadoEm,
      categoriaNome: c.categoria.nome,
      origem: c.origem.endereco ?? 'Origem',
      destino: c.destino.endereco ?? 'Destino',
      paradas: c.paradas.map((p) => p.endereco ?? '').where((s) => s.isNotEmpty).toList(),
      distanciaKm: c.distanciaKm,
      tempoMinutos: c.tempoMinutos,
      metodoPagamento: c.metodoPagamento,
      perfilPagamento: c.perfilPagamento,
      cartaoResumo: c.cartaoResumo,
      valorAbatidoCarteira: c.valorAbatidoCarteira,
      valorCobradoMetodo: cobradoMetodo,
      cupomAplicado: c.cupomAplicado,
      descontoAplicado: desconto,
      tarifaBase: tarifaBase,
      valorDistancia: valorDistancia,
      valorTempo: valorTempo,
      taxaParadas: taxaParadas,
      taxaEspera: esperaVal,
      gorjeta: gorjeta,
      valorTotal: total,
      statusPagamento: c.statusPagamento,
      motoristaNome: drv?.nome,
      motoristaVeiculo: drv != null ? '${drv.modeloVeiculo} · ${drv.corVeiculo}' : null,
      motoristaPlaca: drv?.placaVeiculo,
      pixTransacaoId: c.pixCobranca?.idTransacao,
    );
  }

  bool get possuiDetalhamentoTarifario =>
      tarifaBase > 0 || valorDistancia > 0 || valorTempo > 0;

  String get metodoLegivel {
    if (valorAbatidoCarteira > 0 && valorCobradoMetodo <= 0.0) {
      return '100% Saldo OMNI Cash';
    }
    switch (metodoPagamento) {
      case 'pix':
        return 'PIX Instantâneo';
      case 'cartao':
        return cartaoResumo ?? 'Cartão de Crédito/Débito';
      default:
        return 'Na hora (Dinheiro / Pix com motorista)';
    }
  }

  String get badgeStatusTexto {
    if (valorAbatidoCarteira > 0 && valorCobradoMetodo <= 0.0) {
      return 'PAGO COM OMNI CASH';
    }
    if (statusPagamento == 'acerto_motorista' || metodoPagamento == 'dinheiro') {
      return 'ACERTO COM MOTORISTA';
    }
    if (statusPagamento == 'pendente') {
      return 'PAGAMENTO PENDENTE';
    }
    return metodoPagamento == 'pix' ? 'PAGO VIA PIX' : 'PAGO NO CARTÃO';
  }

  String gerarTextoCopia() {
    final dd = dataHora.day.toString().padLeft(2, '0');
    final mm = dataHora.month.toString().padLeft(2, '0');
    final yyyy = dataHora.year.toString();
    final hh = dataHora.hour.toString().padLeft(2, '0');
    final min = dataHora.minute.toString().padLeft(2, '0');

    final buf = StringBuffer()
      ..writeln('RECIBO OMNI MOBILIDADE URBANA')
      ..writeln('Corrida: $id')
      ..writeln('Data: $dd/$mm/$yyyy às $hh:$min · $categoriaNome')
      ..writeln('Origem: $origem');
    for (int i = 0; i < paradas.length; i++) {
      buf.writeln('Parada ${i + 1}: ${paradas[i]}');
    }
    buf
      ..writeln('Destino: $destino')
      ..writeln(
        'Trajeto: ${distanciaKm.toStringAsFixed(1)} km${tempoMinutos > 0 ? ' · $tempoMinutos min' : ''}',
      );
    if (motoristaNome != null && motoristaNome!.isNotEmpty) {
      buf.writeln(
        'Motorista: $motoristaNome${motoristaPlaca != null ? ' · Placa $motoristaPlaca' : ''}',
      );
    }
    buf.writeln('--- VALORES ---');
    if (possuiDetalhamentoTarifario) {
      buf
        ..writeln('Tarifa base: R\$ ${tarifaBase.toStringAsFixed(2)}')
        ..writeln('Distância: R\$ ${valorDistancia.toStringAsFixed(2)}')
        ..writeln('Tempo: R\$ ${valorTempo.toStringAsFixed(2)}');
      if (taxaParadas > 0) {
        buf.writeln('Paradas: R\$ ${taxaParadas.toStringAsFixed(2)}');
      }
    }
    if (taxaEspera > 0) {
      buf.writeln('Espera adicional: R\$ ${taxaEspera.toStringAsFixed(2)}');
    }
    if (descontoAplicado > 0) {
      buf.writeln(
        'Desconto${cupomAplicado != null ? ' ($cupomAplicado)' : ''}: -R\$ ${descontoAplicado.toStringAsFixed(2)}',
      );
    }
    if (gorjeta > 0) {
      buf.writeln('Gorjeta ao motorista: R\$ ${gorjeta.toStringAsFixed(2)}');
    }
    buf.writeln('Total da viagem: R\$ ${valorTotal.toStringAsFixed(2)}');
    if (valorAbatidoCarteira > 0) {
      buf.writeln('Abatido OMNI Cash: -R\$ ${valorAbatidoCarteira.toStringAsFixed(2)}');
    }
    buf.writeln(
      'Cobrado ($metodoLegivel · ${perfilPagamento == 'corporativo' ? 'Corporativo' : 'Pessoal'}): R\$ ${valorCobradoMetodo.toStringAsFixed(2)}',
    );
    return buf.toString().trim();
  }
}

class _OmniRideReceiptSheet extends StatefulWidget {
  final _OmniReceiptData data;
  final OmniHistoricoCorrida? historico;

  const _OmniRideReceiptSheet({required this.data, this.historico});

  @override
  State<_OmniRideReceiptSheet> createState() => _OmniRideReceiptSheetState();
}

class _OmniRideReceiptSheetState extends State<_OmniRideReceiptSheet> {
  bool _copiado = false;

  Future<void> _copiarRecibo() async {
    await Clipboard.setData(ClipboardData(text: widget.data.gerarTextoCopia()));
    if (!mounted) return;
    setState(() => _copiado = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Resumo do recibo copiado para a área de transferência!')),
    );
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiado = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final dd = d.dataHora.day.toString().padLeft(2, '0');
    final mm = d.dataHora.month.toString().padLeft(2, '0');
    final yyyy = d.dataHora.year.toString();
    final hh = d.dataHora.hour.toString().padLeft(2, '0');
    final min = d.dataHora.minute.toString().padLeft(2, '0');

    final bool isAcertoMotorista =
        d.statusPagamento == 'acerto_motorista' || (d.metodoPagamento == 'dinheiro' && d.valorCobradoMetodo > 0);
    final Color statusColor = isAcertoMotorista
        ? OmniConstants.amberWarning
        : (d.statusPagamento == 'pendente' ? OmniConstants.rubyRedAlert : OmniConstants.emeraldSuccess);

    final double tarifaCorridaLiquida = math.max(0.0, d.valorTotal - d.gorjeta - d.taxaEspera);

    return SafeArea(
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
                    child: const Icon(Icons.receipt_long_rounded, color: OmniConstants.neonCyan, size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Recibo da Viagem',
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                        Text(
                          '$dd/$mm/$yyyy às $hh:$min · ${d.categoriaNome}',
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
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Cabeçalho de Status + Total
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: statusColor.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    d.badgeStatusTexto,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: statusColor,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'ID: ${d.id}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    color: OmniConstants.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text(
                                'TOTAL DA VIAGEM',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: OmniConstants.textMuted),
                              ),
                              Text(
                                'R\$ ${d.valorTotal.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: OmniConstants.neonCyan,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Itinerário completo
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: OmniConstants.darkBorderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ITINERÁRIO PERCORRIDO',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: OmniConstants.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _RouteRow(
                            icon: Icons.radio_button_checked_rounded,
                            color: OmniConstants.neonCyan,
                            label: 'Partida',
                            address: d.origem,
                          ),
                          ...d.paradas.asMap().entries.map(
                                (e) => Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: _RouteRow(
                                    icon: Icons.pin_drop_outlined,
                                    color: OmniConstants.amberWarning,
                                    label: 'Parada ${e.key + 1}',
                                    address: e.value,
                                  ),
                                ),
                              ),
                          const SizedBox(height: 8),
                          _RouteRow(
                            icon: Icons.flag_rounded,
                            color: OmniConstants.emeraldSuccess,
                            label: 'Destino',
                            address: d.destino,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Distância: ${d.distanciaKm.toStringAsFixed(1)} km${d.tempoMinutos > 0 ? ' · Duração: ${d.tempoMinutos} min' : ''}',
                            style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                          ),
                        ],
                      ),
                    ),

                    // Motorista e Veículo (quando disponível)
                    if (d.motoristaNome != null && d.motoristaNome!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: OmniConstants.darkSurface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: OmniConstants.darkBorderSubtle),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(Icons.directions_car_filled_rounded, size: 19, color: OmniConstants.neonCyan),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.motoristaNome!,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white),
                                  ),
                                  if (d.motoristaVeiculo != null)
                                    Text(
                                      d.motoristaVeiculo!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11, color: OmniConstants.textMuted),
                                    ),
                                ],
                              ),
                            ),
                            if (d.motoristaPlaca != null && d.motoristaPlaca!.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: OmniConstants.darkBorder),
                                ),
                                child: Text(
                                  d.motoristaPlaca!,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Discriminação Financeira & Acerto
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: OmniConstants.darkBorderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'DETALHAMENTO DE VALORES',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: OmniConstants.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          if (d.possuiDetalhamentoTarifario) ...[
                            _ReceiptValueRow(
                              label: 'Tarifa Base',
                              value: 'R\$ ${d.tarifaBase.toStringAsFixed(2)}',
                            ),
                            const SizedBox(height: 6),
                            _ReceiptValueRow(
                              label: 'Distância (${d.distanciaKm.toStringAsFixed(1)} km)',
                              value: 'R\$ ${d.valorDistancia.toStringAsFixed(2)}',
                            ),
                            const SizedBox(height: 6),
                            _ReceiptValueRow(
                              label: 'Tempo (${d.tempoMinutos} min)',
                              value: 'R\$ ${d.valorTempo.toStringAsFixed(2)}',
                            ),
                            if (d.taxaParadas > 0) ...[
                              const SizedBox(height: 6),
                              _ReceiptValueRow(
                                label: 'Paradas (${d.paradas.length})',
                                value: 'R\$ ${d.taxaParadas.toStringAsFixed(2)}',
                              ),
                            ],
                          ] else ...[
                            _ReceiptValueRow(
                              label: 'Tarifa da Corrida',
                              value: 'R\$ ${tarifaCorridaLiquida.toStringAsFixed(2)}',
                            ),
                          ],
                          if (d.taxaEspera > 0) ...[
                            const SizedBox(height: 6),
                            _ReceiptValueRow(
                              label: 'Espera adicional no embarque',
                              value: 'R\$ ${d.taxaEspera.toStringAsFixed(2)}',
                              valueColor: OmniConstants.amberWarning,
                            ),
                          ],
                          if (d.descontoAplicado > 0) ...[
                            const SizedBox(height: 6),
                            _ReceiptValueRow(
                              label: d.cupomAplicado != null
                                  ? 'Cupom (${d.cupomAplicado})'
                                  : 'Desconto aplicado',
                              value: '-R\$ ${d.descontoAplicado.toStringAsFixed(2)}',
                              valueColor: const Color(0xFF34D399),
                            ),
                          ],
                          if (d.gorjeta > 0) ...[
                            const SizedBox(height: 6),
                            _ReceiptValueRow(
                              label: 'Gorjeta ao motorista (100%)',
                              value: 'R\$ ${d.gorjeta.toStringAsFixed(2)}',
                            ),
                          ],
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Divider(height: 1, color: OmniConstants.darkBorder),
                          ),
                          _ReceiptValueRow(
                            label: 'Total da Viagem',
                            value: 'R\$ ${d.valorTotal.toStringAsFixed(2)}',
                            bold: true,
                            valueColor: Colors.white,
                          ),
                          if (d.valorAbatidoCarteira > 0) ...[
                            const SizedBox(height: 6),
                            _ReceiptValueRow(
                              label: 'Abatido com Saldo OMNI Cash',
                              value: '-R\$ ${d.valorAbatidoCarteira.toStringAsFixed(2)}',
                              valueColor: OmniConstants.goldAccent,
                            ),
                          ],
                          const SizedBox(height: 6),
                          _ReceiptValueRow(
                            label: d.valorAbatidoCarteira > 0 && d.valorCobradoMetodo <= 0
                                ? 'Acerto restante no método'
                                : 'Cobrado em ${d.metodoLegivel}',
                            value: 'R\$ ${d.valorCobradoMetodo.toStringAsFixed(2)}',
                            bold: true,
                            valueColor: OmniConstants.neonCyan,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Perfil: ${d.perfilPagamento == 'corporativo' ? 'Corporativo' : 'Pessoal'}'
                            '${d.pixTransacaoId != null && d.pixTransacaoId!.isNotEmpty ? ' · Transação ${d.pixTransacaoId}' : ''}',
                            style: const TextStyle(fontSize: 10.5, color: OmniConstants.textDim),
                          ),
                        ],
                      ),
                    ),

                    if (d.pontosGanhos != null || d.avaliacao != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: OmniConstants.goldAccent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: OmniConstants.goldAccent.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            if (d.avaliacao != null)
                              Row(
                                children: [
                                  const Icon(Icons.star_rounded, size: 16, color: OmniConstants.goldAccent),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Avaliação: ${d.avaliacao}/5',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            if (d.pontosGanhos != null)
                              Text(
                                '+${d.pontosGanhos} pts OMNI Club',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: OmniConstants.goldAccent,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],

                    if (widget.historico != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: OmniConstants.darkSurface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: OmniConstants.darkBorderSubtle),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'AÇÕES DESTA VIAGEM',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: OmniConstants.textMuted,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: _ReceiptQuickActionBtn(
                                    icon: Icons.replay_rounded,
                                    label: 'Repetir',
                                    color: OmniConstants.neonCyan,
                                    onTap: () {
                                      final item = widget.historico!;
                                      context.read<OmniAppState>().solicitarRepetirViagem(item);
                                      final messenger = ScaffoldMessenger.of(context);
                                      Navigator.of(context).pop();
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text('Trajeto carregado! Escolha sua categoria.'),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ReceiptQuickActionBtn(
                                    icon: Icons.inventory_2_outlined,
                                    label: 'Item esquecido',
                                    color: OmniConstants.amberWarning,
                                    onTap: () {
                                      final item = widget.historico!;
                                      final navContext = Navigator.of(context).context;
                                      Navigator.of(context).pop();
                                      showOmniOpenRideDisputeSheet(
                                        navContext,
                                        historico: item,
                                        tipoInicial: 'item_esquecido',
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _ReceiptQuickActionBtn(
                                    icon: Icons.gavel_rounded,
                                    label: 'Contestar',
                                    color: OmniConstants.rubyRedAlert,
                                    onTap: () {
                                      final item = widget.historico!;
                                      final navContext = Navigator.of(context).context;
                                      Navigator.of(context).pop();
                                      showOmniOpenRideDisputeSheet(
                                        navContext,
                                        historico: item,
                                        tipoInicial: 'revisao_tarifa',
                                      );
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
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
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _copiarRecibo,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: OmniConstants.neonCyan,
                        side: BorderSide(color: OmniConstants.neonCyan.withValues(alpha: 0.45)),
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: Icon(_copiado ? Icons.check_rounded : Icons.copy_rounded, size: 17),
                      label: Text(
                        _copiado ? 'Copiado!' : 'Copiar Resumo',
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: OmniConstants.neonCyan,
                        foregroundColor: Colors.black,
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text(
                        'FECHAR',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900),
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
  }
}

class _RouteRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String address;

  const _RouteRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.address,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 15, color: color),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: OmniConstants.textDim),
              ),
              Text(
                address,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReceiptValueRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  const _ReceiptValueRow({
    required this.label,
    required this.value,
    this.bold = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: bold ? 13 : 12,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
              color: bold ? Colors.white : OmniConstants.textMuted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: bold ? 13.5 : 12,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
            color: valueColor ?? OmniConstants.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _ReceiptQuickActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ReceiptQuickActionBtn({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
