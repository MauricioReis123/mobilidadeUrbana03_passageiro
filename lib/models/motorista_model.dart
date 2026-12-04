import '../tools/firebase_service.dart';

/// Modelo de Motorista Parceiro OMNI
class OmniMotoristaModel {
  final String id;
  final String nome;
  final String fotoUrl;
  final String telefone;
  final double avaliacao;
  final int totalViagens;
  final String modeloVeiculo;
  final String corVeiculo;
  final String placaVeiculo;
  final String categoria;
  final double lat;
  final double lng;
  final int distanciaMinutos;

  const OmniMotoristaModel({
    required this.id,
    required this.nome,
    this.fotoUrl = '',
    required this.telefone,
    required this.avaliacao,
    required this.totalViagens,
    required this.modeloVeiculo,
    required this.corVeiculo,
    required this.placaVeiculo,
    required this.categoria,
    this.lat = -23.562,
    this.lng = -46.654,
    this.distanciaMinutos = 3,
  });

  String get iniciais {
    final parts = nome.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'OM';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  factory OmniMotoristaModel.fromTelemetria(
    OmniMotoristaTelemetria t, {
    int distanciaMinutos = 4,
  }) {
    return OmniMotoristaModel(
      id: t.driverId,
      nome: t.nome,
      telefone: '',
      avaliacao: t.avaliacao,
      totalViagens: 0,
      modeloVeiculo: t.modeloVeiculo,
      corVeiculo: 'Padrão OMNI',
      placaVeiculo: t.placa,
      categoria: 'omni_pop',
      lat: t.lat,
      lng: t.lng,
      distanciaMinutos: distanciaMinutos,
    );
  }

  factory OmniMotoristaModel.fromJson(Map<String, dynamic> json) => OmniMotoristaModel(
    id: (json['id'] ?? json['driver_id'] ?? '').toString(),
    nome: (json['nome'] ?? json['name'] ?? json['full_name'] ?? 'Motorista OMNI').toString(),
    fotoUrl: (json['foto_url'] ?? json['photo_url'] ?? '').toString(),
    telefone: (json['telefone'] ?? json['phone'] ?? '').toString(),
    avaliacao: (json['avaliacao'] as num?)?.toDouble() ??
        (json['rating'] as num?)?.toDouble() ??
        5.0,
    totalViagens: (json['total_viagens'] as num?)?.toInt() ?? 0,
    modeloVeiculo: (json['modelo_veiculo'] ?? json['vehicle_model'] ?? '').toString(),
    corVeiculo: (json['cor_veiculo'] ?? json['vehicle_color'] ?? '').toString(),
    placaVeiculo: (json['placa_veiculo'] ?? json['plate'] ?? '').toString(),
    categoria: (json['categoria'] ?? json['category'] ?? 'omni_pop').toString(),
    lat: (json['lat'] as num?)?.toDouble() ?? -23.562,
    lng: (json['lng'] as num?)?.toDouble() ?? -46.654,
    distanciaMinutos: (json['distancia_minutos'] as num?)?.toInt() ?? 3,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'nome': nome,
    'foto_url': fotoUrl,
    'telefone': telefone,
    'avaliacao': avaliacao,
    'total_viagens': totalViagens,
    'modelo_veiculo': modeloVeiculo,
    'cor_veiculo': corVeiculo,
    'placa_veiculo': placaVeiculo,
    'categoria': categoria,
    'lat': lat,
    'lng': lng,
    'distancia_minutos': distanciaMinutos,
  };
}
