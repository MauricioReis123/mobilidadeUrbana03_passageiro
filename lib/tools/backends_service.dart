import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/omni_integration_contracts.dart';
import '../constants/omni_constants.dart';
import 'local_http_overrides.dart';

/// Registro individual de cada tentativa (HTTP ou HTTPS) na comunicação híbrida
class OmniTentativaComunicacao {
  final String protocolo;
  final String url;
  final bool sucesso;
  final bool servidorRespondeu;
  final int statusCode;
  final int latenciaMs;
  final bool nonceObtido;
  final String mensagem;
  final dynamic dados;

  const OmniTentativaComunicacao({
    required this.protocolo,
    required this.url,
    required this.sucesso,
    this.servidorRespondeu = false,
    required this.statusCode,
    required this.latenciaMs,
    this.nonceObtido = false,
    required this.mensagem,
    this.dados,
  });
}

/// Resultado padronizado de chamadas ao backend
class OmniBackendResponse {
  final bool sucesso;
  final String mensagem;
  final dynamic dados;
  final int statusCode;
  final String? codigoErro;
  final String? urlUtilizada;
  final List<OmniTentativaComunicacao> tentativas;

  OmniBackendResponse({
    required this.sucesso,
    required this.mensagem,
    this.dados,
    required this.statusCode,
    this.codigoErro,
    this.urlUtilizada,
    this.tentativas = const [],
  });

  factory OmniBackendResponse.fromJson(
    Map<String, dynamic> json,
    int statusCode, {
    String? urlUtilizada,
    List<OmniTentativaComunicacao> tentativas = const [],
  }) {
    final bool ok = json['success'] == true ||
        json['sucesso'] == true ||
        json['status'] == 'ok' ||
        json['status'] == 'success';
    final dynamic rawData = json['data'] ?? json['dados'];
    String msg = (json['message'] ?? json['mensagem'] ?? json['error'] ?? '').toString();
    if (msg.isEmpty && rawData is Map && rawData['message'] != null) {
      msg = rawData['message'].toString();
    }
    return OmniBackendResponse(
      sucesso: ok,
      mensagem: msg,
      dados: rawData ?? json,
      statusCode: statusCode,
      codigoErro: (json['code'] ?? json['codigo_erro'] ?? json['error_code'])?.toString(),
      urlUtilizada: urlUtilizada,
      tentativas: tentativas,
    );
  }

  factory OmniBackendResponse.erro(
    String mensagem, {
    int statusCode = 500,
    String? codigoErro,
    String? urlUtilizada,
    List<OmniTentativaComunicacao> tentativas = const [],
  }) {
    return OmniBackendResponse(
      sucesso: false,
      mensagem: mensagem,
      statusCode: statusCode,
      codigoErro: codigoErro,
      urlUtilizada: urlUtilizada,
      tentativas: tentativas,
    );
  }
}

/// Serviço Centralizado de Comunicação Híbrida: Flutter <-> WordPress PHP
/// Integrado 100% ao roteador dinâmico `omni_global_dynamic_router` do functions.php:
///   1) GET  ?action=omni_get_router_nonce -> obtém e armazena em cache o nonce
///   2) POST action=omni_global_router + nonce + payload JSON:
///      { backend_file, class_name, target_method (snake_case), args }
///   3) Renovação automática de nonce em caso de HTTP 403 + corrida Happy-Eyeballs HTTP/HTTPS + cache persistente.
class OmniBackendUniversal {
  static String get baseUrl => OmniRouterConfig.baseUrl;
  static String get dominioAtual => OmniRouterConfig.configuredInput;

  static String? _tokenAutenticacao;
  static String? _ultimaUrlFuncionando;
  static bool _overridesConfigurados = false;
  static bool _dominioCacheCarregado = false;
  static int _dominioVersion = 0;
  static Future<void>? _warmupInFlight;
  static final Map<String, String> _nonceCache = {};

  static void _garantirOverridesLocais() {
    if (!_overridesConfigurados) {
      configurarHttpLocalOverrides();
      _overridesConfigurados = true;
    }
  }

  /// Carrega do cache local (SharedPreferences) o protocolo ativo, domínio/IP e última URL funcional salva pelo usuário
  static Future<String> carregarDominioDoCache() async {
    if (!_dominioCacheCarregado) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final savedScheme = prefs.getString(OmniRouterConfig.schemeStorageKey);
        if (savedScheme != null && savedScheme.trim().isNotEmpty) {
          OmniRouterConfig.setConfiguredScheme(savedScheme);
        } else {
          OmniRouterConfig.setConfiguredScheme(OmniRouterConfig.defaultScheme);
        }
        final saved = prefs.getString(OmniRouterConfig.cacheStorageKey);
        if (saved != null && saved.trim().isNotEmpty) {
          OmniRouterConfig.setConfiguredDomain(
            saved,
            explicitScheme: savedScheme,
          );
        }
        final cachedWorkingDomain = prefs.getString(OmniRouterConfig.cachedWorkingDomainKey);
        final cachedWorkingUrl = prefs.getString(OmniRouterConfig.cachedWorkingUrlKey);
        final activeSchemePrefix = '${OmniRouterConfig.configuredScheme}://';
        if (cachedWorkingDomain == OmniRouterConfig.configuredInput &&
            cachedWorkingUrl != null &&
            cachedWorkingUrl.isNotEmpty &&
            cachedWorkingUrl.toLowerCase().startsWith(activeSchemePrefix)) {
          _ultimaUrlFuncionando = cachedWorkingUrl;
        } else {
          _ultimaUrlFuncionando = null;
        }
      } catch (_) {}
      _dominioCacheCarregado = true;
      configurarHttpLocalOverrides();
      _overridesConfigurados = true;
    }
    return OmniRouterConfig.configuredInput;
  }

  static Future<void> _registrarUrlFuncionando(String url, int versionSnapshot) async {
    if (versionSnapshot != _dominioVersion) return;
    final activePrefix = '${OmniRouterConfig.configuredScheme}://';
    if (!url.toLowerCase().startsWith(activePrefix)) return;
    final mudou = _ultimaUrlFuncionando != url;
    _ultimaUrlFuncionando = url;
    if (!mudou) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (versionSnapshot != _dominioVersion) return;
      await prefs.setString(OmniRouterConfig.cachedWorkingDomainKey, OmniRouterConfig.configuredInput);
      await prefs.setString(OmniRouterConfig.cachedWorkingUrlKey, url);
    } catch (_) {}
  }

  static Future<void> _limparUrlFuncionando(String url, int versionSnapshot) async {
    if (versionSnapshot != _dominioVersion) return;
    if (_ultimaUrlFuncionando == url) {
      _ultimaUrlFuncionando = null;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(OmniRouterConfig.cachedWorkingUrlKey);
      } catch (_) {}
    }
  }

  /// Salva o protocolo selecionado via Radio ('http' pré-selecionado ou 'https') em cache
  static Future<String> salvarProtocoloEmCache(
    String scheme, {
    bool aquecer = true,
  }) async {
    final normalizedScheme = OmniRouterConfig.normalizeScheme(scheme);
    _dominioVersion++;
    OmniRouterConfig.setConfiguredScheme(normalizedScheme);
    _dominioCacheCarregado = true;
    _nonceCache.clear();
    _ultimaUrlFuncionando = null;
    _warmupInFlight = null;
    configurarHttpLocalOverrides();
    _overridesConfigurados = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(OmniRouterConfig.schemeStorageKey, normalizedScheme);
      await prefs.remove(OmniRouterConfig.cachedWorkingUrlKey);
      await prefs.remove(OmniRouterConfig.cachedWorkingDomainKey);
    } catch (_) {}
    if (aquecer) {
      unawaited(aquecerConexaoRapida());
    }
    return normalizedScheme;
  }

  /// Salva o novo domínio/IP e protocolo no cache (SharedPreferences), limpa caches antigos e pré-aquece a conexão
  static Future<String> salvarDominioEmCache(
    String rawValue, {
    String? preferredScheme,
    bool aquecer = true,
  }) async {
    final normalized = OmniRouterConfig.normalizeInput(rawValue);
    _dominioVersion++;
    OmniRouterConfig.setConfiguredDomain(
      normalized,
      explicitScheme: preferredScheme,
    );
    _dominioCacheCarregado = true;
    _nonceCache.clear();
    _ultimaUrlFuncionando = null;
    _warmupInFlight = null;
    configurarHttpLocalOverrides();
    _overridesConfigurados = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(OmniRouterConfig.cacheStorageKey, normalized);
      await prefs.setString(OmniRouterConfig.schemeStorageKey, OmniRouterConfig.configuredScheme);
      await prefs.remove(OmniRouterConfig.cachedWorkingUrlKey);
      await prefs.remove(OmniRouterConfig.cachedWorkingDomainKey);
    } catch (_) {}
    if (aquecer) {
      unawaited(aquecerConexaoRapida());
    }
    return normalized;
  }

  /// Pré-aquece a rota ativa (URL funcional + nonce) em background sem competir com testes explícitos
  static Future<void> aquecerConexaoRapida() {
    if (_warmupInFlight != null) return _warmupInFlight!;
    final int versionSnapshot = _dominioVersion;
    final urls = OmniRouterConfig.candidateUrls;
    if (urls.isEmpty) return Future.value();

    final future = () async {
      try {
        final int timeoutSeg = OmniRouterConfig.isLocalOrIpHostConfigured
            ? OmniRouterConfig.localTimeoutSeconds
            : OmniRouterConfig.timeoutSeconds;
        final winner = await _correrStaggeredHappyEyeballs(
          urls,
          OmniBackendMethods.systemPing,
          args: const {'origem': 'warmup_cache', 'app_version': OmniConstants.appVersion},
          timeoutSegundos: timeoutSeg,
        );
        if (winner != null &&
            (winner.sucesso || winner.servidorRespondeu) &&
            versionSnapshot == _dominioVersion) {
          await _registrarUrlFuncionando(winner.url, versionSnapshot);
        }
      } catch (_) {
      } finally {
        _warmupInFlight = null;
      }
    }();

    _warmupInFlight = future;
    return future;
  }

  static void setToken(String token) {
    _tokenAutenticacao = token;
  }

  static void limparSessao() {
    _tokenAutenticacao = null;
    _nonceCache.clear();
  }

  static String? get ultimaUrlFuncionando => _ultimaUrlFuncionando;

  /// Envia requisição HTTP controlando redirects manualmente para evitar saltos silenciosos
  /// para `localhost` ou portas bloqueadas sem visibilidade no diagnóstico.
  static Future<http.Response> _enviarComControleRedirect(
    http.Client client,
    String method,
    Uri initialUri, {
    Map<String, String>? headers,
    String? encodedBody,
    required int timeoutSegundos,
  }) async {
    Uri currentUri = initialUri;
    for (int hop = 0; hop < 3; hop++) {
      final req = http.Request(method, currentUri)..followRedirects = false;
      if (headers != null) {
        req.headers.addAll(headers);
      }
      if (encodedBody != null) {
        req.body = encodedBody;
      }

      final streamed = await client.send(req).timeout(Duration(seconds: timeoutSegundos));
      final resp = await http.Response.fromStream(streamed).timeout(Duration(seconds: timeoutSegundos));

      final isRedirect = resp.statusCode == 301 ||
          resp.statusCode == 302 ||
          resp.statusCode == 303 ||
          resp.statusCode == 307 ||
          resp.statusCode == 308;
      if (!isRedirect) {
        return resp;
      }

      final location = resp.headers['location'];
      if (location == null || location.trim().isEmpty) {
        return resp;
      }

      Uri nextUri = currentUri.resolve(location.trim());

      // Se WordPress em Laragon redirecionou para localhost/127.0.0.1 enquanto o celular
      // acessa por IP LAN (ex: 192.168.12.6), preserva o host/esquema acessível pelo celular.
      final nextHost = nextUri.host.toLowerCase();
      if ((nextHost == 'localhost' || nextHost == '127.0.0.1') &&
          currentUri.host.toLowerCase() != nextHost) {
        nextUri = nextUri.replace(
          scheme: currentUri.scheme,
          host: currentUri.host,
          port: currentUri.hasPort ? currentUri.port : null,
        );
      }

      // Evita salto silencioso HTTP -> HTTPS em IP local quando o chamador pediu HTTP;
      // se ocorrer, sinaliza claramente no erro ou segue apenas se já estiver testando o destino.
      if (currentUri.scheme == 'http' &&
          nextUri.scheme == 'https' &&
          OmniRouterConfig.isLocalOrIpHostConfigured) {
        throw Exception(
          'Servidor redirecionou HTTP -> ${nextUri.toString()} (HTTP ${resp.statusCode}). '
          'Verifique URL do WordPress ou SSL local.',
        );
      }

      currentUri = nextUri;
    }

    throw Exception('Muitos redirecionamentos HTTP em ${initialUri.toString()}');
  }

  /// Obtém e guarda em cache o nonce do roteador (`omni_get_router_nonce`)
  static Future<String> _obterNonce(
    http.Client client,
    String targetUrl, {
    bool forcarRenovacao = false,
    int timeoutSegundos = OmniRouterConfig.timeoutSeconds,
  }) async {
    if (!forcarRenovacao && _nonceCache.containsKey(targetUrl)) {
      return _nonceCache[targetUrl]!;
    }

    final uri = Uri.parse('$targetUrl?action=${OmniRouterConfig.actionGetNonce}');
    final resp = await _enviarComControleRedirect(
      client,
      'GET',
      uri,
      headers: const {'Accept': 'application/json'},
      timeoutSegundos: timeoutSegundos,
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw _HttpStatusException(resp.statusCode, 'Falha ao obter nonce (HTTP ${resp.statusCode})');
    }

    final trimmed = resp.body.trim();
    if (trimmed == '0' || trimmed == '-1') {
      throw _HttpStatusException(
        404,
        'Endpoint ${OmniRouterConfig.actionGetNonce} não registrado no WordPress (retorno "$trimmed").',
      );
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw Exception('Resposta não-JSON ao obter nonce de $targetUrl');
    }

    String? nonce;
    if (decoded is Map<String, dynamic>) {
      if (decoded['data'] is Map && decoded['data']['nonce'] != null) {
        nonce = decoded['data']['nonce'].toString();
      } else if (decoded['nonce'] != null) {
        nonce = decoded['nonce'].toString();
      }
    }

    if (nonce == null || nonce.isEmpty) {
      throw Exception('Nonce ausente na resposta de omni_get_router_nonce');
    }

    _nonceCache[targetUrl] = nonce;
    return nonce;
  }

  static String _formatarErroRede(Object error, String protocolo, String url, int timeoutSegundos) {
    if (error is _HttpStatusException) {
      return error.mensagem;
    }
    final raw = error.toString();
    final lower = raw.toLowerCase();
    if (error is TimeoutException || lower.contains('timeoutexception') || lower.contains('timed out')) {
      final is443 = url.toLowerCase().startsWith('https://') || lower.contains('port: 443');
      if (is443) {
        return 'Timeout via HTTPS (${timeoutSegundos}s) — porta 443 fechada, sem SSL ou bloqueada no firewall.';
      }
      return 'Timeout via $protocolo (${timeoutSegundos}s) — host inacessível ou PHP demorou para responder.';
    }
    if (lower.contains('connection refused') || lower.contains('econnrefused')) {
      return 'Conexão recusada via $protocolo (serviço não está escutando nesta porta).';
    }
    if (lower.contains('network is unreachable') || lower.contains('no route to host') || lower.contains('ehostunreach')) {
      return 'Rede/Host inacessível via $protocolo ($url). Confira se o celular e o PC estão no mesmo Wi-Fi.';
    }
    if (lower.contains('handshake') || lower.contains('certificate') || lower.contains('tls')) {
      return 'Falha de certificado SSL/TLS via $protocolo: $raw';
    }
    return 'Falha via $protocolo: $raw';
  }

  /// Executa a chamada completa (Nonce + POST omni_global_router) em uma URL específica
  static Future<OmniTentativaComunicacao> _executarNaUrl(
    String url,
    String targetMethod, {
    Map<String, dynamic>? args,
    String backendFile = OmniRouterConfig.backendFile,
    String className = OmniRouterConfig.className,
    String? chaveIdempotencia,
    int timeoutSegundos = OmniRouterConfig.timeoutSeconds,
  }) async {
    _garantirOverridesLocais();
    final protocolo = url.toLowerCase().startsWith('https://') ? 'HTTPS' : 'HTTP';
    final sw = Stopwatch()..start();
    final client = http.Client();
    bool nonceObtido = false;

    Future<http.Response> enviarPost(String nonce) {
      final uri = Uri.parse(url);
      final payloadJson = jsonEncode({
        'backend_file': backendFile,
        'class_name': className,
        'target_method': targetMethod.toLowerCase(),
        'args': args ?? <String, dynamic>{},
      });

      final corpoEnvio = <String, String>{
        'action': OmniRouterConfig.actionGlobalRouter,
        'nonce': nonce,
        'payload': payloadJson,
      };

      final headers = <String, String>{
        'Accept': 'application/json, text/plain, */*',
        'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
        if (_tokenAutenticacao != null) 'Authorization': 'Bearer $_tokenAutenticacao',
        if (chaveIdempotencia != null) 'X-Idempotency-Key': chaveIdempotencia,
      };

      final encodedBody = Uri(queryParameters: corpoEnvio).query;
      return _enviarComControleRedirect(
        client,
        'POST',
        uri,
        headers: headers,
        encodedBody: encodedBody,
        timeoutSegundos: timeoutSegundos,
      );
    }

    // Orçamento total cobre GET nonce + POST + eventual retry de 403 sem cortar requisições válidas do Laragon
    final int outerCeilingSeconds = (timeoutSegundos * 3) + 20;

    try {
      return await Future<OmniTentativaComunicacao>(() async {
        String nonce = await _obterNonce(client, url, timeoutSegundos: timeoutSegundos);
        nonceObtido = true;

        http.Response response = await enviarPost(nonce);

        // Se o nonce expirou (HTTP 403 ou retorno '-1' do admin-ajax), renova uma vez e reenvia
        if (response.statusCode == 403 || response.body.trim() == '-1') {
          _nonceCache.remove(url);
          nonce = await _obterNonce(
            client,
            url,
            forcarRenovacao: true,
            timeoutSegundos: timeoutSegundos,
          );
          response = await enviarPost(nonce);
        }

        sw.stop();
        final bodyText = response.body.trim();

        if (response.statusCode >= 200 && response.statusCode < 300) {
          if (bodyText == '0' || bodyText == '-1') {
            return OmniTentativaComunicacao(
              protocolo: protocolo,
              url: url,
              sucesso: false,
              servidorRespondeu: true,
              statusCode: response.statusCode,
              latenciaMs: sw.elapsedMilliseconds,
              nonceObtido: nonceObtido,
              mensagem:
                  'WordPress admin-ajax alcançado via $protocolo, mas a action "${OmniRouterConfig.actionGlobalRouter}" retornou "$bodyText".',
            );
          }

          if (bodyText.isEmpty) {
            return OmniTentativaComunicacao(
              protocolo: protocolo,
              url: url,
              sucesso: true,
              servidorRespondeu: true,
              statusCode: response.statusCode,
              latenciaMs: sw.elapsedMilliseconds,
              nonceObtido: nonceObtido,
              mensagem: 'Servidor alcançado via $protocolo (HTTP ${response.statusCode}).',
            );
          }

          try {
            final decoded = jsonDecode(bodyText);
            if (decoded is Map<String, dynamic>) {
              final parsed = OmniBackendResponse.fromJson(decoded, response.statusCode, urlUtilizada: url);
              return OmniTentativaComunicacao(
                protocolo: protocolo,
                url: url,
                sucesso: parsed.sucesso,
                servidorRespondeu: true,
                statusCode: response.statusCode,
                latenciaMs: sw.elapsedMilliseconds,
                nonceObtido: nonceObtido,
                mensagem: parsed.mensagem.isNotEmpty
                    ? parsed.mensagem
                    : 'Resposta JSON recebida via $protocolo (HTTP ${response.statusCode}).',
                dados: parsed.dados ?? decoded,
              );
            }
            return OmniTentativaComunicacao(
              protocolo: protocolo,
              url: url,
              sucesso: true,
              servidorRespondeu: true,
              statusCode: response.statusCode,
              latenciaMs: sw.elapsedMilliseconds,
              nonceObtido: nonceObtido,
              mensagem: 'Resposta recebida via $protocolo (HTTP ${response.statusCode}).',
              dados: decoded,
            );
          } catch (_) {
            final preview = bodyText.length > 350 ? '${bodyText.substring(0, 350)}...' : bodyText;
            return OmniTentativaComunicacao(
              protocolo: protocolo,
              url: url,
              sucesso: true,
              servidorRespondeu: true,
              statusCode: response.statusCode,
              latenciaMs: sw.elapsedMilliseconds,
              nonceObtido: nonceObtido,
              mensagem: 'Servidor alcançado via $protocolo (HTTP ${response.statusCode}, retorno texto/HTML).',
              dados: preview,
            );
          }
        }

        final previewErro = bodyText.length > 260 ? '${bodyText.substring(0, 260)}...' : bodyText;
        return OmniTentativaComunicacao(
          protocolo: protocolo,
          url: url,
          sucesso: false,
          servidorRespondeu: response.statusCode >= 400 && response.statusCode != 404,
          statusCode: response.statusCode,
          latenciaMs: sw.elapsedMilliseconds,
          nonceObtido: nonceObtido,
          mensagem: 'Servidor respondeu HTTP ${response.statusCode} via $protocolo.',
          dados: previewErro.isEmpty ? null : previewErro,
        );
      }).timeout(Duration(seconds: outerCeilingSeconds));
    } catch (e) {
      sw.stop();
      final int statusErr = e is _HttpStatusException ? e.statusCode : 0;
      return OmniTentativaComunicacao(
        protocolo: protocolo,
        url: url,
        sucesso: false,
        servidorRespondeu: false,
        statusCode: statusErr,
        latenciaMs: sw.elapsedMilliseconds,
        nonceObtido: nonceObtido,
        mensagem: _formatarErroRede(e, protocolo, url, timeoutSegundos),
      );
    } finally {
      client.close();
    }
  }

  /// Corrida Happy-Eyeballs escalonada:
  /// - Inicia imediatamente a URL primária (HTTP para IP LAN / HTTPS para domínio público).
  /// - Só dispara a URL secundária após 600ms (ou imediatamente se a primária falhar de rede/404).
  /// - Retorna imediatamente assim que o servidor responder (`sucesso` OU `servidorRespondeu` JSON 200),
  ///   evitando esperar uma porta 443 fechada dar timeout quando HTTP já respondeu!
  static Future<OmniTentativaComunicacao?> _correrStaggeredHappyEyeballs(
    List<String> urls,
    String targetMethod, {
    Map<String, dynamic>? args,
    String backendFile = OmniRouterConfig.backendFile,
    String className = OmniRouterConfig.className,
    String? chaveIdempotencia,
    required int timeoutSegundos,
    List<OmniTentativaComunicacao>? coletorTentativas,
  }) async {
    if (urls.isEmpty) return null;

    if (urls.length == 1) {
      final t = await _executarNaUrl(
        urls.first,
        targetMethod,
        args: args,
        backendFile: backendFile,
        className: className,
        chaveIdempotencia: chaveIdempotencia,
        timeoutSegundos: timeoutSegundos,
      );
      coletorTentativas?.add(t);
      return (t.sucesso || t.servidorRespondeu) ? t : null;
    }

    final completer = Completer<OmniTentativaComunicacao?>();
    int pendentes = 0;
    int nextIndex = 0;
    bool allDispatched = false;
    Timer? staggerTimer;
    OmniTentativaComunicacao? melhorRespostaServidor;

    void finishIfDone() {
      if (!completer.isCompleted && allDispatched && pendentes <= 0) {
        completer.complete(melhorRespostaServidor);
      }
    }

    void dispatchNext() {
      if (completer.isCompleted || nextIndex >= urls.length) {
        allDispatched = true;
        finishIfDone();
        return;
      }

      final url = urls[nextIndex++];
      if (nextIndex >= urls.length) {
        allDispatched = true;
      }

      pendentes++;
      _executarNaUrl(
        url,
        targetMethod,
        args: args,
        backendFile: backendFile,
        className: className,
        chaveIdempotencia: chaveIdempotencia,
        timeoutSegundos: timeoutSegundos,
      ).then((tentativa) {
        coletorTentativas?.add(tentativa);
        pendentes--;

        if (tentativa.sucesso) {
          staggerTimer?.cancel();
          if (!completer.isCompleted) {
            completer.complete(tentativa);
          }
          return;
        }

        if (tentativa.servidorRespondeu) {
          melhorRespostaServidor ??= tentativa;
          // O servidor OMNI já respondeu (ex: JSON {success:false} no WP Admin check):
          // encerra imediatamente sem esperar timeout da porta fallback!
          staggerTimer?.cancel();
          if (!completer.isCompleted) {
            completer.complete(tentativa);
          }
          return;
        }

        // Falhou na rede ou 404: dispara imediatamente a próxima candidata sem esperar stagger
        if (!allDispatched) {
          staggerTimer?.cancel();
          dispatchNext();
        } else {
          finishIfDone();
        }
      }).catchError((_) {
        pendentes--;
        if (!allDispatched) {
          staggerTimer?.cancel();
          dispatchNext();
        } else {
          finishIfDone();
        }
      });

      if (!allDispatched && !completer.isCompleted) {
        staggerTimer = Timer(const Duration(milliseconds: 600), () {
          if (!completer.isCompleted && !allDispatched) {
            dispatchNext();
          }
        });
      }
    }

    dispatchNext();
    return completer.future;
  }

  static OmniTentativaComunicacao? _escolherMelhorFalha(List<OmniTentativaComunicacao> tentativas) {
    if (tentativas.isEmpty) return null;
    for (final t in tentativas) {
      if (t.servidorRespondeu) return t;
    }
    for (final t in tentativas) {
      if (t.statusCode > 0) return t;
    }
    return tentativas.first;
  }

  static String _montarMensagemFalha(List<OmniTentativaComunicacao> tentativas) {
    final activeProtocol = OmniRouterConfig.configuredScheme.toUpperCase();
    final melhor = _escolherMelhorFalha(tentativas);
    if (melhor == null) {
      return 'Não foi possível conectar ao servidor OMNI via $activeProtocol.';
    }
    if (melhor.servidorRespondeu || tentativas.length <= 1) {
      return melhor.mensagem;
    }

    final partes = <String>[];
    final vistos = <String>{};
    for (final t in tentativas) {
      if (vistos.add('${t.protocolo}:${t.url}')) {
        partes.add('${t.protocolo}: ${t.mensagem}');
      }
    }
    return partes.join('\n');
  }

  /// Executa operações remotas via `omni_global_dynamic_router` respeitando estritamente o protocolo escolhido (HTTP ou HTTPS).
  /// Aceita `args` (padrão do roteador) ou `payload` (alias de compatibilidade).
  static Future<OmniBackendResponse> executar(
    String targetMethod, {
    Map<String, dynamic>? args,
    Map<String, dynamic>? payload,
    String backendFile = OmniRouterConfig.backendFile,
    String className = OmniRouterConfig.className,
    String? chaveIdempotencia,
    bool testarTodosOsProtocolos = false,
  }) async {
    await carregarDominioDoCache();
    final int versionSnapshot = _dominioVersion;
    final effectiveArgs = args ?? payload ?? <String, dynamic>{};
    final activePrefix = '${OmniRouterConfig.configuredScheme}://';
    final List<String> urlsOrdenadas = [];

    if (!testarTodosOsProtocolos &&
        _ultimaUrlFuncionando != null &&
        _ultimaUrlFuncionando!.toLowerCase().startsWith(activePrefix)) {
      urlsOrdenadas.add(_ultimaUrlFuncionando!);
    }
    for (final u in OmniRouterConfig.candidateUrls) {
      if (u.toLowerCase().startsWith(activePrefix) && !urlsOrdenadas.contains(u)) {
        urlsOrdenadas.add(u);
      }
    }

    final int effectiveTimeout = testarTodosOsProtocolos
        ? (OmniRouterConfig.isLocalOrIpHostConfigured
            ? OmniRouterConfig.diagnosticTimeoutSeconds
            : OmniRouterConfig.timeoutSeconds)
        : (OmniRouterConfig.isLocalOrIpHostConfigured
            ? OmniRouterConfig.localTimeoutSeconds
            : OmniRouterConfig.timeoutSeconds);

    final List<OmniTentativaComunicacao> tentativas = [];
    OmniTentativaComunicacao? primeiraComSucesso;
    OmniTentativaComunicacao? respostaServidor;

    if (testarTodosOsProtocolos && urlsOrdenadas.length > 1) {
      // Modo diagnóstico (Testar Ping): testa HTTP e HTTPS em paralelo.
      // Assim que um protocolo responde OK, concede curta janela (1200ms) para o segundo fechar.
      final List<OmniTentativaComunicacao?> slots =
          List<OmniTentativaComunicacao?>.filled(urlsOrdenadas.length, null);
      final done = Completer<void>();
      Timer? graceTimer;
      int finished = 0;

      for (int i = 0; i < urlsOrdenadas.length; i++) {
        final idx = i;
        final url = urlsOrdenadas[idx];
        _executarNaUrl(
          url,
          targetMethod,
          args: effectiveArgs,
          backendFile: backendFile,
          className: className,
          chaveIdempotencia: chaveIdempotencia,
          timeoutSegundos: effectiveTimeout,
        ).then((tentativa) {
          slots[idx] = tentativa;
          finished++;
          if ((tentativa.sucesso || tentativa.servidorRespondeu) && !done.isCompleted) {
            graceTimer ??= Timer(const Duration(milliseconds: 1200), () {
              if (!done.isCompleted) done.complete();
            });
          }
          if (finished >= urlsOrdenadas.length && !done.isCompleted) {
            done.complete();
          }
        }).catchError((_) {
          finished++;
          if (finished >= urlsOrdenadas.length && !done.isCompleted) {
            done.complete();
          }
        });
      }

      await done.future.timeout(
        Duration(seconds: (effectiveTimeout * 3) + 20),
        onTimeout: () {},
      );
      graceTimer?.cancel();

      for (int i = 0; i < urlsOrdenadas.length; i++) {
        final t = slots[i] ??
            OmniTentativaComunicacao(
              protocolo: urlsOrdenadas[i].toLowerCase().startsWith('https://') ? 'HTTPS' : 'HTTP',
              url: urlsOrdenadas[i],
              sucesso: false,
              statusCode: 0,
              latenciaMs: effectiveTimeout * 1000,
              mensagem: 'Porta/protocolo sem resposta dentro do tempo limite neste host.',
            );
        tentativas.add(t);
        if (t.sucesso && primeiraComSucesso == null) {
          primeiraComSucesso = t;
          unawaited(_registrarUrlFuncionando(t.url, versionSnapshot));
        } else if (t.servidorRespondeu && respostaServidor == null) {
          respostaServidor = t;
        }
      }
    } else if (!testarTodosOsProtocolos && _ultimaUrlFuncionando != null) {
      // Caminho ultra-rápido: já sabemos a URL exata que funciona para este domínio/IP!
      final cachedUrl = _ultimaUrlFuncionando!;
      final tentativa = await _executarNaUrl(
        cachedUrl,
        targetMethod,
        args: effectiveArgs,
        backendFile: backendFile,
        className: className,
        chaveIdempotencia: chaveIdempotencia,
        timeoutSegundos: effectiveTimeout,
      );
      tentativas.add(tentativa);

      if (tentativa.sucesso) {
        primeiraComSucesso = tentativa;
      } else if (tentativa.servidorRespondeu) {
        respostaServidor = tentativa;
      } else {
        // Cache ficou obsoleto (ex: IP/Apache mudou): limpa cache e faz corrida nas restantes
        await _limparUrlFuncionando(cachedUrl, versionSnapshot);
        final restantes = urlsOrdenadas.where((u) => u != cachedUrl).toList();
        if (restantes.isNotEmpty) {
          final vencedora = await _correrStaggeredHappyEyeballs(
            restantes,
            targetMethod,
            args: effectiveArgs,
            backendFile: backendFile,
            className: className,
            chaveIdempotencia: chaveIdempotencia,
            timeoutSegundos: effectiveTimeout,
            coletorTentativas: tentativas,
          );
          if (vencedora != null) {
            unawaited(_registrarUrlFuncionando(vencedora.url, versionSnapshot));
            if (vencedora.sucesso) {
              primeiraComSucesso = vencedora;
            } else {
              respostaServidor = vencedora;
            }
          }
        }
      }
    } else {
      // Primeira chamada ou cache limpo: corrida Happy-Eyeballs escalonada (HTTP primeiro em LAN)
      final vencedora = await _correrStaggeredHappyEyeballs(
        urlsOrdenadas,
        targetMethod,
        args: effectiveArgs,
        backendFile: backendFile,
        className: className,
        chaveIdempotencia: chaveIdempotencia,
        timeoutSegundos: effectiveTimeout,
        coletorTentativas: tentativas,
      );
      if (vencedora != null) {
        unawaited(_registrarUrlFuncionando(vencedora.url, versionSnapshot));
        if (vencedora.sucesso) {
          primeiraComSucesso = vencedora;
        } else {
          respostaServidor = vencedora;
        }
      }
    }

    // Fallback automático caso o IP LAN sirva o WordPress direto na raiz `/` ao invés de `/servshop/` (HTTP 404)
    if (primeiraComSucesso == null && respostaServidor == null) {
      final has404 = tentativas.any((t) => t.statusCode == 404);
      final rootFallback = OmniRouterConfig.rootFallbackHttpUrl;
      if (has404 && rootFallback != null && !urlsOrdenadas.contains(rootFallback)) {
        final fb = await _executarNaUrl(
          rootFallback,
          targetMethod,
          args: effectiveArgs,
          backendFile: backendFile,
          className: className,
          chaveIdempotencia: chaveIdempotencia,
          timeoutSegundos: effectiveTimeout,
        );
        tentativas.add(fb);
        if (fb.sucesso) {
          primeiraComSucesso = fb;
          unawaited(_registrarUrlFuncionando(fb.url, versionSnapshot));
        } else if (fb.servidorRespondeu) {
          respostaServidor = fb;
          unawaited(_registrarUrlFuncionando(fb.url, versionSnapshot));
        }
      }
    }

    if (primeiraComSucesso != null) {
      return OmniBackendResponse(
        sucesso: true,
        mensagem: primeiraComSucesso.mensagem,
        dados: primeiraComSucesso.dados,
        statusCode: primeiraComSucesso.statusCode,
        urlUtilizada: primeiraComSucesso.url,
        tentativas: tentativas,
      );
    }

    if (respostaServidor != null) {
      return OmniBackendResponse(
        sucesso: false,
        mensagem: respostaServidor.mensagem,
        dados: respostaServidor.dados,
        statusCode: respostaServidor.statusCode,
        urlUtilizada: respostaServidor.url,
        tentativas: tentativas,
      );
    }

    final melhorFalha = _escolherMelhorFalha(tentativas);
    return OmniBackendResponse.erro(
      _montarMensagemFalha(tentativas),
      statusCode: melhorFalha?.statusCode ?? 0,
      urlUtilizada: melhorFalha?.url,
      tentativas: tentativas,
    );
  }

  /// Executa o teste diagnóstico completo (Nonce + POST omni_global_router) usando APENAS o protocolo escolhido (HTTP ou HTTPS)
  static Future<OmniBackendResponse> testarComunicacaoHibrida({
    String targetMethod = OmniBackendMethods.systemPing,
    Map<String, dynamic>? args,
  }) {
    final activeProtocol = OmniRouterConfig.configuredScheme;
    return executar(
      targetMethod,
      args: args ??
          {
            'origem': 'app_passageiro_flutter',
            'modo': 'protocolo_selecionado_$activeProtocol',
            'protocolo': activeProtocol,
            'app_version': OmniConstants.appVersion,
          },
      testarTodosOsProtocolos: true,
    );
  }
}

class _HttpStatusException implements Exception {
  final int statusCode;
  final String mensagem;
  const _HttpStatusException(this.statusCode, this.mensagem);

  @override
  String toString() => mensagem;
}
