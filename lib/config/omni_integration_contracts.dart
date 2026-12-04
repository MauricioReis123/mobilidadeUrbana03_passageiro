/// ============================================================================
/// CONTRATOS CENTRALIZADOS DE INTEGRAÇÃO — OMNI PASSAGEIRO (FLUTTER / DART)
/// Single Source of Truth alinhado 100% ao App Motorista e ao functions.php
/// ============================================================================
import 'package:firebase_core/firebase_core.dart';

/// Configuração Dinâmica do Roteador WordPress (`omni_global_dynamic_router`)
/// Permite alterar em tempo de execução o IP/domínio (ex: 192.168.12.9, 192.168.12.10, servshop.com.br)
/// com persistência em cache local (SharedPreferences).
class OmniRouterConfig {
  static const String defaultBackendHost = '192.168.12.10';
  static const String defaultScheme = 'http';
  static const String cacheStorageKey = 'omni_custom_backend_domain_v2';
  static const String schemeStorageKey = 'omni_backend_scheme_v1';
  static const String cachedWorkingUrlKey = 'omni_cached_working_url_v2';
  static const String cachedWorkingDomainKey = 'omni_cached_working_domain_v2';

  static String _configuredInput = defaultBackendHost;
  static String _configuredScheme = defaultScheme;

  /// Valor bruto salvo/digitado pelo usuário (ex: 192.168.12.9, 192.168.12.10, servshop.com.br)
  static String get configuredInput => _configuredInput;

  /// Protocolo ativo exclusivo escolhido via Radio ('http' pré-selecionado ou 'https')
  static String get configuredScheme => _configuredScheme;

  static String normalizeScheme(String? rawScheme) {
    final s = (rawScheme ?? '').trim().toLowerCase();
    return s == 'https' ? 'https' : 'http';
  }

  static void setConfiguredScheme(String? rawScheme) {
    _configuredScheme = normalizeScheme(rawScheme);
  }

  /// Atualiza o host/domínio ativo em memória (chamado ao carregar cache ou clicar em Salvar)
  static void setConfiguredDomain(String rawValue, {String? explicitScheme}) {
    final trimmed = rawValue.trim();
    if (explicitScheme != null && explicitScheme.trim().isNotEmpty) {
      _configuredScheme = normalizeScheme(explicitScheme);
    } else if (trimmed.toLowerCase().startsWith('https://')) {
      _configuredScheme = 'https';
    } else if (trimmed.toLowerCase().startsWith('http://')) {
      _configuredScheme = 'http';
    }
    _configuredInput = normalizeInput(rawValue);
  }

  static String normalizeInput(String rawValue) {
    var v = rawValue.trim();
    if (v.isEmpty) return defaultBackendHost;
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    return v.isEmpty ? defaultBackendHost : v;
  }

  static String normalizeBackendDomain(String rawInput, {String? schemeOverride}) {
    final activeScheme = normalizeScheme(schemeOverride ?? _configuredScheme);
    var v = normalizeInput(rawInput);
    v = v.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    v = v
        .replaceFirst(
          RegExp(r'/wp-admin/admin-ajax\.php(\?.*)?$', caseSensitive: false),
          '',
        )
        .replaceFirst(RegExp(r'/wp-admin/?$', caseSensitive: false), '')
        .replaceAll(RegExp(r'/+$'), '');
    if (v.isEmpty) v = defaultBackendHost;
    return '$activeScheme://$v';
  }

  static String resolveAjaxEndpointFromDomain(String rawInput, {String? schemeOverride}) {
    final parsed = _parseTargetFor(rawInput, schemeOverride: schemeOverride);
    return '${parsed.scheme}://${parsed.cleanPath}';
  }

  static bool get isLocalOrIpHostConfigured => _isLocalOrIpHost(_parseTarget().hostOnly);

  static bool _isRawIpOrLocalhost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h == '127.0.0.1' || h == '10.0.2.2') {
      return true;
    }
    final ipv4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
    return ipv4.hasMatch(h);
  }

  static bool _isLocalOrIpHost(String host) {
    final h = host.toLowerCase();
    if (_isRawIpOrLocalhost(h) ||
        h.endsWith('.local') ||
        h.endsWith('.test') ||
        h.endsWith('.localhost')) {
      return true;
    }
    return false;
  }

  static ({
    String scheme,
    String cleanPath,
    String hostOnly,
    bool usedImplicitServshop,
    String firstSegment,
  }) _parseTargetFor(String input, {String? schemeOverride}) {
    final activeScheme = normalizeScheme(schemeOverride ?? _configuredScheme);
    var raw = input.trim();
    if (raw.toLowerCase().startsWith('https://')) {
      raw = raw.substring(8);
    } else if (raw.toLowerCase().startsWith('http://')) {
      raw = raw.substring(7);
    }
    while (raw.endsWith('/')) {
      raw = raw.substring(0, raw.length - 1);
    }
    if (raw.isEmpty) raw = defaultBackendHost;

    final firstSegment = raw.split('/').first;
    final hostOnly = firstSegment.split(':').first;

    String resolved;
    bool usedImplicitServshop = false;
    if (raw.toLowerCase().contains('admin-ajax.php')) {
      resolved = raw;
    } else if (raw.contains('/')) {
      resolved = '$raw/wp-admin/admin-ajax.php';
    } else if (_isRawIpOrLocalhost(hostOnly)) {
      resolved = '$raw/servshop/wp-admin/admin-ajax.php';
      usedImplicitServshop = true;
    } else {
      resolved = '$raw/wp-admin/admin-ajax.php';
    }

    return (
      scheme: activeScheme,
      cleanPath: resolved,
      hostOnly: hostOnly,
      usedImplicitServshop: usedImplicitServshop,
      firstSegment: firstSegment,
    );
  }

  static ({
    String scheme,
    String cleanPath,
    String hostOnly,
    bool usedImplicitServshop,
    String firstSegment,
  }) _parseTarget() => _parseTargetFor(_configuredInput);

  /// Host puro extraído do valor configurado (ex: 192.168.12.10 ou servshop.com.br)
  static String get backendHost => _parseTarget().hostOnly;

  /// URLs montadas dinamicamente respeitando exclusivamente o protocolo selecionado (`http` ou `https`)
  static String get baseUrl => '${_parseTarget().scheme}://${_parseTarget().cleanPath}';
  static String get baseUrlHttps => 'https://${_parseTarget().cleanPath}';

  /// Caso o WordPress esteja servido na raiz `/` (sem `/servshop/`), permite fallback dentro do MESMO protocolo escolhido
  static String? get rootFallbackHttpUrl {
    final parsed = _parseTarget();
    if (!parsed.usedImplicitServshop) return null;
    return '${parsed.scheme}://${parsed.firstSegment}/wp-admin/admin-ajax.php';
  }

  /// Lista estrita de URLs candidatas utilizando APENAS o protocolo escolhido via Radio (`http` ou `https`).
  /// Se HTTP estiver selecionado, NUNCA tenta HTTPS na porta 443 (e vice-versa).
  static List<String> get candidateUrls {
    final parsed = _parseTarget();
    final primaryUrl = '${parsed.scheme}://${parsed.cleanPath}';
    final urls = <String>[primaryUrl];
    if (parsed.usedImplicitServshop) {
      final rootUrl = '${parsed.scheme}://${parsed.firstSegment}/wp-admin/admin-ajax.php';
      if (!urls.contains(rootUrl)) {
        urls.add(rootUrl);
      }
    } else if (!parsed.cleanPath.contains('/servshop/') &&
        !_configuredInput.toLowerCase().contains('admin-ajax.php') &&
        !_configuredInput.contains('/')) {
      final servshopUrl = '${parsed.scheme}://${parsed.firstSegment}/servshop/wp-admin/admin-ajax.php';
      if (!urls.contains(servshopUrl)) {
        urls.add(servshopUrl);
      }
    }
    return urls;
  }

  /// URL estimada do Painel PHP+HTML unificado localizado na mesma pasta de `backend_ecossistema.php`
  static String get adminPanelFallbackUrl {
    final baseAjax = candidateUrls.first;
    final idx = baseAjax.toLowerCase().indexOf('/wp-admin/');
    final wpRoot = idx > 0 ? baseAjax.substring(0, idx) : baseAjax;
    return '$wpRoot/wp-content/plugins/omni-multidropshipping-core/includes/integrations/painel_admin_ecossistema.php';
  }

  /// Actions registradas no functions.php do WordPress
  static const String actionGetNonce = 'omni_get_router_nonce';
  static const String actionGlobalRouter = 'omni_global_router';

  /// Arquivo PHP e Classe unificada do Ecossistema OMNI (Motorista + Passageiro)
  /// Transferir para: C:\laragon\www\servshop\wp-content\plugins\omni-multidropshipping-core\includes\integrations\
  static const String backendFile = 'backend_ecossistema.php';
  static const String className = 'class_omni_ecossistema_backend';

  static const bool allowSelfSignedLocalCert = true;
  static const int connectTimeoutSeconds = 45;
  static const int timeoutSeconds = 75;
  static const int localTimeoutSeconds = 60;
  static const int diagnosticTimeoutSeconds = 60;
}

/// Nomes oficiais de todas as tabelas SQL (Compartilhadas + Específicas do Passageiro)
class OmniSqlTables {
  // === TABELAS COMPARTILHADAS (PONTE DIRETA COM APP MOTORISTA) ===
  static const String motoristas = 'omni_motoristas';
  static const String veiculos = 'omni_veiculos';
  static const String corridas = 'omni_corridas';
  static const String corridaLances = 'omni_corrida_lances';

  // === TABELAS ESPECÍFICAS DO APP PASSAGEIRO ===
  static const String passageiros = 'omni_passageiros';
  static const String passageiroFavoritos = 'omni_passageiro_favoritos';
  static const String avaliacoes = 'omni_avaliacoes';
  static const String pagamentosPix = 'omni_pagamentos_pix';
  static const String ofertasPrivadas = 'omni_ofertas_privadas';
  static const String suporteTickets = 'omni_suporte_tickets';
  static const String campanhasPassageiro = 'omni_campanhas_passageiro';
  static const String passageiroPushTokens = 'omni_passageiro_push_tokens';
  static const String adminConfig = 'omni_admin_config';
}

/// Catálogo oficial de métodos PHP (`target_method` sempre em snake_case minúsculo — exigência do sanitize_key())
class OmniBackendMethods {
  static const String systemPing = 'passenger_system_ping';
  static const String systemCheckVersion = 'passenger_system_check_version';
  static const String bootstrapTables = 'passenger_bootstrap_tables';

  // Perfil e favoritos do passageiro
  static const String profileUpsert = 'passenger_profile_upsert';
  static const String favoriteSave = 'passenger_favorite_save';
  static const String tripsHistory = 'passenger_trips_history';

  // Ciclo de vida da corrida (Ponte com Motorista)
  static const String tripRequest = 'passenger_trip_request';
  static const String tripUpdateRoute = 'passenger_trip_update_route';
  static const String tripShareCreate = 'passenger_trip_share_create';
  static const String tripCancel = 'passenger_trip_cancel';
  static const String tripRate = 'passenger_trip_rate';
  static const String tripSos = 'passenger_trip_sos';
  static const String getDriverPublicInfo = 'passenger_get_driver_public_info';

  // Financeiro / Mercado Pago Pix
  static const String walletGeneratePix = 'passenger_wallet_generate_pix';
  static const String walletCheckPix = 'passenger_wallet_check_pix';

  // Marketplace de viagens privadas / Concierge
  static const String privateOfferCreate = 'passenger_private_offer_create';

  // Suporte e protocolos
  static const String supportOpenTicket = 'passenger_support_open_ticket';
  static const String supportListTickets = 'passenger_support_list_tickets';

  // Motor de Notificações & Campanhas Promocionais (Passageiro + Dono + Motorista)
  static const String registerPushToken = 'passenger_register_push_token';
  static const String notifyDriverPush = 'passenger_notify_driver_push';
  static const String campaignsListActive = 'passenger_campaigns_list_active';
  static const String campaignsProcessScheduled = 'passenger_campaigns_process_scheduled';
  static const String adminVerifyOwner = 'passenger_admin_verify_owner';
  static const String adminClaimOwnerKey = 'passenger_admin_claim_key';
  static const String adminCampaignSave = 'passenger_admin_campaign_save';
  static const String adminCampaignList = 'passenger_admin_campaign_list';
  static const String adminCampaignCancel = 'passenger_admin_campaign_cancel';
  static const String adminCampaignDuplicate = 'passenger_admin_campaign_duplicate';
  static const String adminCampaignDispatchNow = 'passenger_admin_campaign_dispatch_now';
  static const String adminPushStatus = 'passenger_admin_push_status';

  // Autenticação WP Admin & Painel Administrativo Completo (Passageiro + Dono)
  static const String wpAdminLogin = 'passenger_wp_admin_login';
  static const String adminDashboardOverview = 'passenger_admin_dashboard_overview';
  static const String adminPassengersList = 'passenger_admin_passengers_list';
  static const String adminPassengerUpdate = 'passenger_admin_passenger_update';
  static const String adminTripsList = 'passenger_admin_trips_list';
  static const String adminTripForceCancel = 'passenger_admin_trip_force_cancel';
  static const String adminTicketsList = 'passenger_admin_tickets_list';
  static const String adminTicketUpdate = 'passenger_admin_ticket_update';
  static const String adminSendDirectPush = 'passenger_admin_send_direct_push';
}

/// Configuração completa do Firebase (Auth, Realtime Database & FCM)
class OmniRtdbConfig {
  static const String apiKey = 'AIzaSyDmkOA4qM-djOhha2_PoIaTGTp08VYpdaE';
  static const String authDomain = 'catalogo-dropshipping-b9546.firebaseapp.com';
  static const String databaseUrl = 'https://catalogo-dropshipping-b9546-default-rtdb.firebaseio.com';
  static const String projectId = 'catalogo-dropshipping-b9546';
  static const String storageBucket = 'catalogo-dropshipping-b9546.firebasestorage.app';
  static const String messagingSenderId = '687748267454';
  static const String appId = '1:687748267454:web:b0c8c2c85f639926f54def';
  static const String measurementId = 'G-ND6SRRNH4W';
  static const String notificationChannelId = 'omni_passenger_campaigns_high';
  static const String ownerEmail = 'ianzinhogb@gmail.com';

  static const FirebaseOptions firebaseOptions = FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: messagingSenderId,
    projectId: projectId,
    authDomain: authDomain,
    databaseURL: databaseUrl,
    storageBucket: storageBucket,
    measurementId: measurementId,
  );
}

/// Caminhos (`paths`) oficiais do Firebase RTDB — 100% compatíveis com o App Motorista
class OmniRtdbPaths {
  static const String driversOnlineRoot = 'drivers_online';
  static const String driversPushRoot = 'drivers_push';
  static const String dispatchQueueRoot = 'dispatch_queue';
  static const String tripsRoot = 'trips';
  static const String privateOffersRoot = 'private_offers';
  static const String privateBidsRoot = 'private_bids';
  static const String payoutsRoot = 'payouts';
  static const String campanhasPassageiroRoot = 'campanhas_passageiro';
  static const String passageirosPushRoot = 'passageiros_push';
  static const String passageiroDispositivosRoot = 'passageiro_dispositivos';
  static const String motoristaDispositivosRoot = 'motorista_dispositivos';
  static const String passengerDevicesRoot = 'passenger_devices';
  static const String chamadasVozRoot = 'chamadas_voz';
  static const String contatosVozCorridaRoot = 'contatos_voz_corrida';
  static const String sharedTracksRoot = 'shared_tracks';

  static String driverOnline(String driverId) => '$driversOnlineRoot/$driverId';
  static String driverPush(String driverId) => '$driversPushRoot/$driverId';
  static String dispatchOffer(String driverId, String tripId) => '$dispatchQueueRoot/$driverId/$tripId';
  static String trip(String tripId) => '$tripsRoot/$tripId';
  static String tripStatus(String tripId) => '$tripsRoot/$tripId/status';
  static String tripDriverId(String tripId) => '$tripsRoot/$tripId/driver_id';
  static String tripDriverLocation(String tripId) => '$tripsRoot/$tripId/driver_location';
  static String tripDriverBehavior(String tripId) => '$tripsRoot/$tripId/driver_behavior';
  static String tripChat(String tripId) => '$tripsRoot/$tripId/chat';
  static String tripSos(String driverOrTripId) => '$tripsRoot/$driverOrTripId/sos';
  static String tripSafety(String tripId) => '$tripsRoot/$tripId/safety';
  static String tripVoiceCall(String tripId) => '$tripsRoot/$tripId/voice_call';
  static String tripWebRtcCallsRoot(String tripId) => '$tripsRoot/$tripId/webrtc_calls';
  static String tripWebRtcCall(String tripId, String callId) => '$tripsRoot/$tripId/webrtc_calls/$callId';
  static String tripActiveCall(String tripId) => '$tripsRoot/$tripId/active_call';
  static String chamadaVozRoom(String callId) => '$chamadasVozRoot/$callId';
  static String chamadaVozOffer(String callId) => '$chamadasVozRoot/$callId/offer';
  static String chamadaVozAnswer(String callId) => '$chamadasVozRoot/$callId/answer';
  static String chamadaVozCallerCandidates(String callId) => '$chamadasVozRoot/$callId/caller_candidates';
  static String chamadaVozCalleeCandidates(String callId) => '$chamadasVozRoot/$callId/callee_candidates';
  static String passageiroDispositivo(String passengerId) => '$passageiroDispositivosRoot/$passengerId';
  static String passageiroIncomingCall(String passengerId) => '$passageiroDispositivosRoot/$passengerId/incoming_call';
  static String passengerDevice(String passengerId) => '$passengerDevicesRoot/$passengerId';
  static String passengerDeviceIncomingCall(String passengerId) => '$passengerDevicesRoot/$passengerId/incoming_call';
  static String motoristaDispositivo(String driverId) => '$motoristaDispositivosRoot/$driverId';
  static String motoristaIncomingCall(String driverId) => '$motoristaDispositivosRoot/$driverId/incoming_call';
  static String contatoVozBridge(String contactKey) => '$contatosVozCorridaRoot/$contactKey';
  static String privateOffer(String offerId) => '$privateOffersRoot/$offerId';
  static String privateBids(String offerId) => '$privateBidsRoot/$offerId';
  static String campanhaPassageiro(String campaignId) => '$campanhasPassageiroRoot/$campaignId';
  static String passageiroPush(String passengerId) => '$passageirosPushRoot/$passengerId';
  static String sharedTrack(String shareToken) => '$sharedTracksRoot/$shareToken';
}

/// Chaves JSON canônicas (snake_case) usadas no Firebase RTDB
class OmniRtdbFields {
  // drivers_online/{driver_id}
  static const String driverId = 'driver_id';
  static const String isOnline = 'is_online';
  static const String lat = 'lat';
  static const String lng = 'lng';
  static const String bearing = 'bearing';
  static const String speedKmh = 'speed_kmh';
  static const String updatedAt = 'updated_at';

  // dispatch_queue/{driver_id}/{trip_id}
  static const String tripId = 'trip_id';
  static const String passengerId = 'passenger_id';
  static const String passengerName = 'passenger_name';
  static const String passengerRating = 'passenger_rating';
  static const String tripType = 'trip_type';
  static const String category = 'category';
  static const String estimatedFare = 'estimated_fare';
  static const String distanceKm = 'distance_km';
  static const String etaMinutes = 'eta_minutes';
  static const String otpCode = 'otp_code';
  static const String origin = 'origin';
  static const String destination = 'destination';
  static const String waypoints = 'waypoints';
  static const String routeProvider = 'route_provider';
  static const String address = 'address';
  static const String createdAt = 'created_at';
  static const String expiresAt = 'expires_at';

  // trips/{trip_id}
  static const String status = 'status';
  static const String driverLocation = 'driver_location';
  static const String shareToken = 'share_token';
  static const String shareUrl = 'share_url';

  // trips/{trip_id}/chat/{push_id}
  static const String senderRole = 'sender_role';
  static const String senderId = 'sender_id';
  static const String text = 'text';
  static const String isRead = 'is_read';

  // trips/{trip_id}/sos
  static const String triggeredBy = 'triggered_by';

  // private_bids/{offer_id}/{bid_id}
  static const String bidId = 'bid_id';
  static const String bidAmount = 'bid_amount';
  static const String message = 'message';

  // calls / voice_call / incoming_call
  static const String callId = 'call_id';
  static const String callerRole = 'caller_role';
  static const String calleeRole = 'callee_role';
  static const String passengerPhoneMasked = 'passenger_phone_masked';
  static const String phoneMasked = 'phone_masked';
  static const String cancelledBy = 'cancelled_by';
  static const String contactBridgeKey = 'contact_bridge_key';
  static const String state = 'state';
  static const String rejectedBy = 'rejected_by';
  static const String rejectionReason = 'rejection_reason';
  static const String rejectionMessage = 'rejection_message';

  // Comportamento do motorista e corrida encadeada
  static const String driverQueueState = 'driver_queue_state';
  static const String finishingPreviousTrip = 'finishing_previous_trip';
  static const String chainedTrip = 'chained_trip';
  static const String previousTripId = 'previous_trip_id';
  static const String previousTripRemainingKm = 'previous_trip_remaining_km';
  static const String previousTripEtaMinutes = 'previous_trip_eta_minutes';
  static const String driverBehaviorEvent = 'driver_behavior_event';
  static const String driverStatusMessage = 'driver_status_message';
}

/// Máquina de estados canônica compartilhada (App Motorista <-> App Passageiro <-> SQL <-> RTDB)
class OmniTripStatus {
  static const String searching = 'SEARCHING';
  static const String searchingDriver = 'SEARCHING_DRIVER';
  static const String dispatching = 'DISPATCHING';
  static const String accepted = 'ACCEPTED';
  static const String driverEnRoute = 'DRIVER_EN_ROUTE';
  static const String driverArrived = 'DRIVER_ARRIVED';
  static const String boardingConfirmed = 'BOARDING_CONFIRMED';
  static const String inProgress = 'IN_PROGRESS';
  static const String tripInProgress = 'TRIP_IN_PROGRESS';
  static const String completed = 'COMPLETED';
  static const String cancelled = 'CANCELLED';
  static const String cancelledByDriver = 'CANCELLED_BY_DRIVER';
  static const String cancelledByPassenger = 'CANCELLED_BY_PASSENGER';
  static const String declined = 'DECLINED';
}
