import 'package:flutter/material.dart';
import '../../constants/omni_constants.dart';
import '../../models/corrida_model.dart';
import '../../tools/mapas_service.dart';
import '../omni_address_autocomplete_field.dart';

/// Resultado confirmado da edição de paradas intermediárias e destino em viagem
class OmniEditRouteResult {
  final String novoDestino;
  final OmniCoordenada? destinoCoordenada;
  final List<String> novasParadas;
  final List<OmniCoordenada> paradasCoordenadas;

  const OmniEditRouteResult({
    required this.novoDestino,
    this.destinoCoordenada,
    required this.novasParadas,
    required this.paradasCoordenadas,
  });
}

/// Modal completo de edição de rota durante a viagem: adicionar/remover até 3 paradas + alterar destino + preview de tarifa OSRM
Future<OmniEditRouteResult?> showOmniEditRouteInRideSheet(
  BuildContext context, {
  required OmniCorridaModel corrida,
  required double latRef,
  required double lngRef,
}) {
  return showModalBottomSheet<OmniEditRouteResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _OmniEditRouteInRideSheet(
      corrida: corrida,
      latRef: latRef,
      lngRef: lngRef,
    ),
  );
}

class _OmniEditRouteInRideSheet extends StatefulWidget {
  final OmniCorridaModel corrida;
  final double latRef;
  final double lngRef;

  const _OmniEditRouteInRideSheet({
    required this.corrida,
    required this.latRef,
    required this.lngRef,
  });

  @override
  State<_OmniEditRouteInRideSheet> createState() => _OmniEditRouteInRideSheetState();
}

class _OmniEditRouteInRideSheetState extends State<_OmniEditRouteInRideSheet> {
  static const int _maxParadas = 3;

  final List<TextEditingController> _paradasCtrls = [];
  final List<OmniCoordenada?> _paradasCoords = [];
  late final TextEditingController _destinoCtrl;
  OmniCoordenada? _destinoCoord;

  bool _calculandoPreview = false;
  double _distanciaPreviewKm = 0.0;
  int _tempoPreviewMin = 0;
  double _valorPreview = 0.0;
  int _calcSeq = 0;

  @override
  void initState() {
    super.initState();
    _destinoCoord = widget.corrida.destino;
    _destinoCtrl = TextEditingController(text: widget.corrida.destino.endereco ?? '');
    for (final p in widget.corrida.paradas.take(_maxParadas)) {
      _paradasCtrls.add(TextEditingController(text: p.endereco ?? ''));
      _paradasCoords.add(p);
    }
    _distanciaPreviewKm = widget.corrida.distanciaKm;
    _tempoPreviewMin = widget.corrida.tempoMinutos;
    _valorPreview = widget.corrida.valorFinal ?? widget.corrida.valorEstimado;
  }

  @override
  void dispose() {
    for (final c in _paradasCtrls) {
      c.dispose();
    }
    _destinoCtrl.dispose();
    super.dispose();
  }

  void _adicionarParada() {
    if (_paradasCtrls.length >= _maxParadas) return;
    setState(() {
      _paradasCtrls.add(TextEditingController());
      _paradasCoords.add(null);
    });
  }

  void _removerParada(int idx) {
    if (idx < 0 || idx >= _paradasCtrls.length) return;
    setState(() {
      final ctrl = _paradasCtrls.removeAt(idx);
      ctrl.dispose();
      _paradasCoords.removeAt(idx);
    });
    _recalcularPreview();
  }

  Future<void> _recalcularPreview() async {
    final destTxt = _destinoCtrl.text.trim();
    if (destTxt.isEmpty) return;

    final seq = ++_calcSeq;
    setState(() => _calculandoPreview = true);

    try {
      final coordDest = _destinoCoord ??
          (await OmniMapasService.geocodificarEnderecoPorTexto(
                query: destTxt,
                latReferencia: widget.latRef,
                lngReferencia: widget.lngRef,
              )) ??
          widget.corrida.destino;

      final coordsParadas = <OmniCoordenada>[];
      for (int i = 0; i < _paradasCtrls.length; i++) {
        final txt = _paradasCtrls[i].text.trim();
        if (txt.isEmpty) continue;
        final existing = _paradasCoords[i];
        if (existing != null && (existing.endereco ?? '').trim() == txt) {
          coordsParadas.add(existing);
        } else {
          final geo = await OmniMapasService.geocodificarEnderecoPorTexto(
            query: txt,
            latReferencia: widget.latRef,
            lngReferencia: widget.lngRef,
          );
          if (geo != null) {
            _paradasCoords[i] = geo;
            coordsParadas.add(geo);
          } else {
            coordsParadas.add(
              OmniCoordenada(lat: widget.corrida.origem.lat, lng: widget.corrida.origem.lng, endereco: txt),
            );
          }
        }
      }

      final estimativa = await OmniMapasService.calcularRotaRealComParadas(
        origem: widget.corrida.origem,
        destino: coordDest,
        paradas: coordsParadas,
      );

      final novoValor = widget.corrida.categoria.calcularValorEstimado(
        km: estimativa.distanciaKm,
        minutos: estimativa.duracaoMinutos,
        paradasCount: coordsParadas.length,
        descontoPercentual: widget.corrida.descontoPercentual,
        descontoValorFixo: widget.corrida.descontoValorFixo,
      );

      if (!mounted || seq != _calcSeq) return;
      setState(() {
        _destinoCoord = coordDest;
        _distanciaPreviewKm = estimativa.distanciaKm;
        _tempoPreviewMin = estimativa.duracaoMinutos;
        _valorPreview = novoValor;
        _calculandoPreview = false;
      });
    } catch (_) {
      if (mounted && seq == _calcSeq) {
        setState(() => _calculandoPreview = false);
      }
    }
  }

  void _confirmarAlteracao() {
    final destTxt = _destinoCtrl.text.trim();
    if (destTxt.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe um endereço de destino válido.')),
      );
      return;
    }

    final paradasTxt = <String>[];
    final paradasCoords = <OmniCoordenada>[];
    for (int i = 0; i < _paradasCtrls.length; i++) {
      final t = _paradasCtrls[i].text.trim();
      if (t.isEmpty) continue;
      paradasTxt.add(t);
      final c = _paradasCoords[i];
      paradasCoords.add(
        c != null
            ? OmniCoordenada(lat: c.lat, lng: c.lng, endereco: t)
            : OmniCoordenada(lat: widget.corrida.origem.lat, lng: widget.corrida.origem.lng, endereco: t),
      );
    }

    Navigator.of(context).pop(
      OmniEditRouteResult(
        novoDestino: destTxt,
        destinoCoordenada: _destinoCoord != null
            ? OmniCoordenada(lat: _destinoCoord!.lat, lng: _destinoCoord!.lng, endereco: destTxt)
            : null,
        novasParadas: paradasTxt,
        paradasCoordenadas: paradasCoords,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final valorAtual = widget.corrida.valorFinal ?? widget.corrida.valorEstimado;
    final diferenca = double.parse((_valorPreview - valorAtual).toStringAsFixed(2));
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.90),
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
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 6),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: OmniConstants.neonCyan.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.alt_route_rounded, color: OmniConstants.neonCyan, size: 20),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Editar rota & paradas',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: Colors.white),
                      ),
                      Text(
                        'Adicione até 3 paradas ou ajuste seu destino final',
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
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: OmniConstants.darkSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: OmniConstants.darkBorderSubtle),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: const BoxDecoration(
                            color: OmniConstants.emeraldSuccess,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.corrida.origem.endereco ?? 'Origem atual',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, color: OmniConstants.textSecondary),
                          ),
                        ),
                        const Text(
                          'PARTIDA',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: OmniConstants.textDim,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (int i = 0; i < _paradasCtrls.length; i++) ...[
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                      decoration: BoxDecoration(
                        color: OmniConstants.darkSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: OmniConstants.amberWarning.withValues(alpha: 0.45)),
                      ),
                      child: OmniAddressAutocompleteField(
                        controller: _paradasCtrls[i],
                        hint: 'Parada ${i + 1} (ex: Farmácia, Escola...)',
                        latReferencia: widget.latRef,
                        lngReferencia: widget.lngRef,
                        dotColor: OmniConstants.amberWarning,
                        onSelectCoordenada: (coord) {
                          _paradasCoords[i] = coord;
                          _recalcularPreview();
                        },
                        onChangedTexto: () => _paradasCoords[i] = null,
                        onSubmitted: (_) => _recalcularPreview(),
                        trailing: IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18, color: OmniConstants.textMuted),
                          onPressed: () => _removerParada(i),
                          tooltip: 'Remover parada',
                        ),
                      ),
                    ),
                  ],
                  if (_paradasCtrls.length < _maxParadas)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _adicionarParada,
                        icon: const Icon(Icons.add_location_alt_outlined, size: 17, color: OmniConstants.neonCyan),
                        label: Text(
                          'Adicionar parada (${_paradasCtrls.length}/$_maxParadas)',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: OmniConstants.neonCyan,
                          ),
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
                    decoration: BoxDecoration(
                      color: OmniConstants.darkSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.55)),
                    ),
                    child: OmniAddressAutocompleteField(
                      controller: _destinoCtrl,
                      hint: 'Destino final',
                      latReferencia: widget.latRef,
                      lngReferencia: widget.lngRef,
                      dotColor: OmniConstants.neonCyan,
                      isSquare: true,
                      onSelectCoordenada: (coord) {
                        _destinoCoord = coord;
                        _recalcularPreview();
                      },
                      onChangedTexto: () => _destinoCoord = null,
                      onSubmitted: (_) => _recalcularPreview(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: OmniConstants.neonCyan.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: OmniConstants.neonCyan.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _calculandoPreview
                                  ? 'Recalculando rota OSRM...'
                                  : '${_distanciaPreviewKm.toStringAsFixed(1)} km · ~$_tempoPreviewMin min',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: OmniConstants.textSecondary,
                              ),
                            ),
                            if (_calculandoPreview)
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: OmniConstants.neonCyan,
                                ),
                              )
                            else
                              GestureDetector(
                                onTap: _recalcularPreview,
                                child: const Text(
                                  'Recalcular',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: OmniConstants.neonCyan,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const Divider(height: 16, color: OmniConstants.darkBorder),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Novo valor estimado',
                                  style: TextStyle(fontSize: 11.5, color: OmniConstants.textMuted),
                                ),
                                Text(
                                  'Atual: R\$ ${valorAtual.toStringAsFixed(2)}',
                                  style: const TextStyle(fontSize: 10.5, color: OmniConstants.textDim),
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'R\$ ${_valorPreview.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: OmniConstants.neonCyan,
                                  ),
                                ),
                                if (diferenca != 0)
                                  Text(
                                    diferenca > 0
                                        ? '+R\$ ${diferenca.toStringAsFixed(2)}'
                                        : '-R\$ ${diferenca.abs().toStringAsFixed(2)}',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: diferenca > 0
                                          ? OmniConstants.amberWarning
                                          : OmniConstants.emeraldSuccess,
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ],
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
            child: ElevatedButton(
              onPressed: _calculandoPreview ? null : _confirmarAlteracao,
              style: ElevatedButton.styleFrom(
                backgroundColor: OmniConstants.neonCyan,
                foregroundColor: Colors.black,
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text(
                'CONFIRMAR NOVA ROTA E NOTIFICAR MOTORISTA',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
