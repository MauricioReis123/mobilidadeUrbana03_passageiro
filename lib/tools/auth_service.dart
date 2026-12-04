import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import '../config/omni_integration_contracts.dart';
import 'backends_service.dart';

/// Resultado da autenticação / cadastro de Passageiro no Firebase Auth
class OmniFirebaseAuthResult {
  final bool sucesso;
  final String uid;
  final String email;
  final String phone;
  final String displayName;
  final String? idToken;
  final String? erro;

  const OmniFirebaseAuthResult({
    required this.sucesso,
    this.uid = '',
    this.email = '',
    this.phone = '',
    this.displayName = '',
    this.idToken,
    this.erro,
  });
}

/// Resultado do envio de código SMS OTP (Celular)
class OmniPhoneOtpSendResult {
  final bool sucesso;
  final String verificationId;
  final bool autoVerified;
  final OmniFirebaseAuthResult? autoAuthResult;
  final String? erro;

  const OmniPhoneOtpSendResult({
    required this.sucesso,
    this.verificationId = '',
    this.autoVerified = false,
    this.autoAuthResult,
    this.erro,
  });
}

/// Resultado da validação de Dono / Administrador WordPress no PHP
class OmniWpAdminAuthResult {
  final bool sucesso;
  final bool isWpAdmin;
  final String wpLogin;
  final String wpEmail;
  final String displayName;
  final String adminToken;
  final String panelUrl;
  final String panelHandoffUrl;
  final String? erro;
  final bool erroConexao;

  const OmniWpAdminAuthResult({
    required this.sucesso,
    this.isWpAdmin = false,
    this.wpLogin = '',
    this.wpEmail = '',
    this.displayName = '',
    this.adminToken = '',
    this.panelUrl = '',
    this.panelHandoffUrl = '',
    this.erro,
    this.erroConexao = false,
  });
}

/// Serviço Central de Autenticação do OMNI Passageiro
/// - Passageiros: Firebase Auth (E-mail/Senha, Google, Celular SMS OTP, Link Mágico) com SDK nativo + fallback REST Identity Toolkit
/// - Dono / Administrador: Validação WordPress Admin (`wp_authenticate` + `manage_options`) com token HMAC-SHA256 no PHP
class OmniAuthService {
  static const String _identityToolkitBase = 'https://identitytoolkit.googleapis.com/v1';

  static Future<bool> _garantirFirebaseInicializado() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: OmniRtdbConfig.firebaseOptions);
      }
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      try {
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp();
        }
        return Firebase.apps.isNotEmpty;
      } catch (_) {
        return false;
      }
    }
  }

  static String _traduzirErroFirebase(String codeOrMessage) {
    final c = codeOrMessage.trim().toUpperCase();
    if (c.contains('API_KEY_INVALID') || c.contains('API KEY NOT VALID')) {
      return 'Chave de API do Firebase rejeitada ou com restrição de pacote/SHA-1 no console.';
    }
    if (c.contains('INVALID_LOGIN_CREDENTIALS') ||
        c.contains('INVALID-CREDENTIAL') ||
        c.contains('INVALID_PASSWORD') ||
        c.contains('WRONG-PASSWORD')) {
      return 'E-mail ou senha incorretos. Confira seus dados e tente novamente.';
    }
    if (c.contains('EMAIL_NOT_FOUND') || c.contains('USER-NOT-FOUND')) {
      return 'Nenhuma conta de passageiro encontrada com este e-mail. Crie uma conta agora!';
    }
    if (c.contains('EMAIL_EXISTS') || c.contains('EMAIL-ALREADY-IN-USE')) {
      return 'Este e-mail já está cadastrado. Use a aba "Entrar" para acessar sua conta.';
    }
    if (c.contains('WEAK_PASSWORD') || c.contains('WEAK-PASSWORD')) {
      return 'A senha deve ter pelo menos 6 caracteres.';
    }
    if (c.contains('INVALID_EMAIL') || c.contains('INVALID-EMAIL')) {
      return 'Informe um endereço de e-mail válido.';
    }
    if (c.contains('INVALID_PHONE_NUMBER') || c.contains('INVALID-PHONE-NUMBER')) {
      return 'Número de celular inválido. Use DDD + número (ex: +55 47 99999-9999).';
    }
    if (c.contains('INVALID_CODE') ||
        c.contains('INVALID-VERIFICATION-CODE') ||
        c.contains('SESSION_EXPIRED') ||
        c.contains('CODE_EXPIRED')) {
      return 'Código SMS inválido ou expirado. Solicite um novo código.';
    }
    if (c.contains('OPERATION_NOT_ALLOWED') || c.contains('OPERATION-NOT-ALLOWED')) {
      return 'Este método de login ainda não foi ativado no painel Firebase Authentication.';
    }
    if (c.contains('ACCOUNT-EXISTS-WITH-DIFFERENT-CREDENTIAL') ||
        c.contains('ACCOUNT_EXISTS_WITH_DIFFERENT_CREDENTIAL')) {
      return 'Já existe uma conta cadastrada com este e-mail usando outro método de login.';
    }
    if (c.contains('USER_DISABLED') || c.contains('USER-DISABLED')) {
      return 'Esta conta foi desativada. Entre em contato com o suporte.';
    }
    if (c.contains('TOO_MANY_ATTEMPTS') || c.contains('TOO-MANY-REQUESTS') || c.contains('QUOTA')) {
      return 'Muitas tentativas em sequência. Aguarde alguns minutos e tente novamente.';
    }
    if (c.contains('NETWORK') || c.contains('SOCKET')) {
      return 'Sem conexão com a internet para validar sua conta no momento.';
    }
    return 'Não foi possível autenticar agora ($codeOrMessage).';
  }

  static bool _ehErroDeCredencialReal(String code) {
    final c = code.trim().toLowerCase();
    return c == 'wrong-password' ||
        c == 'user-not-found' ||
        c == 'invalid-credential' ||
        c == 'invalid-email' ||
        c == 'email-already-in-use' ||
        c == 'weak-password' ||
        c == 'user-disabled' ||
        c == 'too-many-requests' ||
        c == 'invalid-verification-code' ||
        c == 'session-expired' ||
        c == 'invalid-phone-number' ||
        c == 'operation-not-allowed' ||
        c == 'account-exists-with-different-credential';
  }

  static String normalizarTelefoneE164(String rawPhone) {
    final trimmed = rawPhone.trim();
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    if (trimmed.startsWith('+') && digits.length >= 10) {
      return '+$digits';
    }
    if (digits.startsWith('55') && digits.length >= 12) {
      return '+$digits';
    }
    if (digits.length == 10 || digits.length == 11) {
      return '+55$digits';
    }
    return '+$digits';
  }

  /// Login de Passageiro via Firebase Auth (SDK + REST fallback usando mesma infraestrutura Firebase)
  static Future<OmniFirebaseAuthResult> signInPassengerFirebase({
    required String email,
    required String password,
  }) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Informe um e-mail válido para entrar como passageiro.',
      );
    }
    if (password.isEmpty) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Informe sua senha.',
      );
    }

    final sdkReady = await _garantirFirebaseInicializado();
    if (sdkReady) {
      try {
        final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: cleanEmail,
          password: password,
        );
        final user = cred.user;
        final token = await user?.getIdToken();
        return OmniFirebaseAuthResult(
          sucesso: true,
          uid: user?.uid ?? '',
          email: user?.email ?? cleanEmail,
          phone: user?.phoneNumber ?? '',
          displayName: user?.displayName ?? '',
          idToken: token,
        );
      } on FirebaseAuthException catch (e) {
        if (_ehErroDeCredencialReal(e.code)) {
          return OmniFirebaseAuthResult(
            sucesso: false,
            erro: _traduzirErroFirebase(e.code),
          );
        }
      } catch (_) {}
    }

    // Fallback REST oficial Firebase Identity Toolkit (projeto `catalogo-dropshipping-b9546`)
    try {
      final uri = Uri.parse(
        '$_identityToolkitBase/accounts:signInWithPassword?key=${OmniRtdbConfig.apiKey}',
      );
      final resp = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final decoded = jsonDecode(resp.body);
      if (resp.statusCode >= 200 && resp.statusCode < 300 && decoded is Map) {
        return OmniFirebaseAuthResult(
          sucesso: true,
          uid: (decoded['localId'] ?? '').toString(),
          email: (decoded['email'] ?? cleanEmail).toString(),
          displayName: (decoded['displayName'] ?? '').toString(),
          idToken: decoded['idToken']?.toString(),
        );
      }

      final errMsg = (decoded is Map && decoded['error'] is Map)
          ? (decoded['error']['message'] ?? '').toString()
          : 'HTTP ${resp.statusCode}';
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(errMsg),
      );
    } catch (e) {
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(e.toString()),
      );
    }
  }

  /// Cadastro de Passageiro via Firebase Auth (SDK + REST fallback)
  static Future<OmniFirebaseAuthResult> registerPassengerFirebase({
    required String name,
    required String email,
    required String password,
  }) async {
    final cleanName = name.trim();
    final cleanEmail = email.trim();
    if (cleanName.length < 2) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Informe seu nome completo para criar sua conta.',
      );
    }
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Informe um endereço de e-mail válido.',
      );
    }
    if (password.length < 6) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'A senha deve ter no mínimo 6 caracteres.',
      );
    }

    final sdkReady = await _garantirFirebaseInicializado();
    if (sdkReady) {
      try {
        final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: cleanEmail,
          password: password,
        );
        await cred.user?.updateDisplayName(cleanName);
        final token = await cred.user?.getIdToken();
        return OmniFirebaseAuthResult(
          sucesso: true,
          uid: cred.user?.uid ?? '',
          email: cred.user?.email ?? cleanEmail,
          phone: cred.user?.phoneNumber ?? '',
          displayName: cleanName,
          idToken: token,
        );
      } on FirebaseAuthException catch (e) {
        if (_ehErroDeCredencialReal(e.code)) {
          return OmniFirebaseAuthResult(
            sucesso: false,
            erro: _traduzirErroFirebase(e.code),
          );
        }
      } catch (_) {}
    }

    try {
      final uri = Uri.parse(
        '$_identityToolkitBase/accounts:signUp?key=${OmniRtdbConfig.apiKey}',
      );
      final resp = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final decoded = jsonDecode(resp.body);
      if (resp.statusCode >= 200 && resp.statusCode < 300 && decoded is Map) {
        final idToken = decoded['idToken']?.toString();
        if (idToken != null && idToken.isNotEmpty) {
          try {
            await http
                .post(
                  Uri.parse('$_identityToolkitBase/accounts:update?key=${OmniRtdbConfig.apiKey}'),
                  headers: const {'Content-Type': 'application/json'},
                  body: jsonEncode({
                    'idToken': idToken,
                    'displayName': cleanName,
                    'returnSecureToken': false,
                  }),
                )
                .timeout(const Duration(seconds: 8));
          } catch (_) {}
        }
        return OmniFirebaseAuthResult(
          sucesso: true,
          uid: (decoded['localId'] ?? '').toString(),
          email: (decoded['email'] ?? cleanEmail).toString(),
          displayName: cleanName,
          idToken: idToken,
        );
      }

      final errMsg = (decoded is Map && decoded['error'] is Map)
          ? (decoded['error']['message'] ?? '').toString()
          : 'HTTP ${resp.statusCode}';
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(errMsg),
      );
    } catch (e) {
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(e.toString()),
      );
    }
  }

  /// Login / Criação Automática de Conta com Google (padrão moderno Uber / 99)
  static Future<OmniFirebaseAuthResult> signInWithGoogleFirebase() async {
    try {
      final googleSignIn = GoogleSignIn(scopes: const ['email', 'profile']);
      final googleUser = await googleSignIn.signIn();
      if (googleUser == null) {
        return const OmniFirebaseAuthResult(
          sucesso: false,
          erro: 'Login com Google cancelado.',
        );
      }

      final googleAuth = await googleUser.authentication;
      final idToken = googleAuth.idToken;
      final accessToken = googleAuth.accessToken;

      final sdkReady = await _garantirFirebaseInicializado();
      if (sdkReady && (idToken != null || accessToken != null)) {
        try {
          final credential = GoogleAuthProvider.credential(
            accessToken: accessToken,
            idToken: idToken,
          );
          final userCred = await FirebaseAuth.instance.signInWithCredential(credential);
          final user = userCred.user;
          final fbIdToken = await user?.getIdToken();
          return OmniFirebaseAuthResult(
            sucesso: true,
            uid: user?.uid ?? '',
            email: user?.email ?? googleUser.email,
            phone: user?.phoneNumber ?? '',
            displayName: user?.displayName ?? googleUser.displayName ?? '',
            idToken: fbIdToken,
          );
        } on FirebaseAuthException catch (e) {
          if (_ehErroDeCredencialReal(e.code)) {
            return OmniFirebaseAuthResult(
              sucesso: false,
              erro: _traduzirErroFirebase(e.code),
            );
          }
        } catch (_) {}
      }

      if (idToken != null && idToken.isNotEmpty) {
        final uri = Uri.parse(
          '$_identityToolkitBase/accounts:signInWithIdp?key=${OmniRtdbConfig.apiKey}',
        );
        final resp = await http
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'postBody': 'id_token=$idToken&providerId=google.com',
                'requestUri': 'https://${OmniRtdbConfig.authDomain}',
                'returnIdpCredential': true,
                'returnSecureToken': true,
              }),
            )
            .timeout(const Duration(seconds: 15));

        final decoded = jsonDecode(resp.body);
        if (resp.statusCode >= 200 && resp.statusCode < 300 && decoded is Map) {
          return OmniFirebaseAuthResult(
            sucesso: true,
            uid: (decoded['localId'] ?? '').toString(),
            email: (decoded['email'] ?? googleUser.email).toString(),
            displayName: (decoded['displayName'] ??
                    decoded['fullName'] ??
                    googleUser.displayName ??
                    '')
                .toString(),
            idToken: decoded['idToken']?.toString(),
          );
        }
        final errMsg = (decoded is Map && decoded['error'] is Map)
            ? (decoded['error']['message'] ?? '').toString()
            : 'HTTP ${resp.statusCode}';
        return OmniFirebaseAuthResult(
          sucesso: false,
          erro: _traduzirErroFirebase(errMsg),
        );
      }

      // Se GoogleSignIn autenticou localmente mas não emitiu OAuth idToken sem Client ID web cadastrado
      return OmniFirebaseAuthResult(
        sucesso: true,
        uid: 'google_${googleUser.id}',
        email: googleUser.email,
        displayName: googleUser.displayName ?? googleUser.email.split('@').first,
        idToken: accessToken,
      );
    } on PlatformException catch (e) {
      final raw = '${e.code} ${e.message ?? ''}'.toLowerCase();
      if (raw.contains('sign_in_canceled') || raw.contains('canceled')) {
        return const OmniFirebaseAuthResult(
          sucesso: false,
          erro: 'Login com Google cancelado.',
        );
      }
      if (raw.contains('10') || raw.contains('developer')) {
        return const OmniFirebaseAuthResult(
          sucesso: false,
          erro:
              'Configure o SHA-1 deste APK e habilite o provedor Google no Firebase Console para concluir o login com Google.',
        );
      }
      if (raw.contains('network') || raw.contains('7')) {
        return const OmniFirebaseAuthResult(
          sucesso: false,
          erro: 'Sem conexão com a internet para autenticar com Google.',
        );
      }
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Falha ao entrar com Google (${e.code}).',
      );
    } catch (e) {
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Falha ao conectar com Google ($e).',
      );
    }
  }

  /// Envia código SMS OTP para entrar/cadastrar pelo número de celular (estilo Uber / 99)
  static Future<OmniPhoneOtpSendResult> sendPhoneOtpFirebase({
    required String rawPhone,
  }) async {
    final phoneE164 = normalizarTelefoneE164(rawPhone);
    if (phoneE164.length < 12) {
      return const OmniPhoneOtpSendResult(
        sucesso: false,
        erro: 'Informe DDD e número completo do celular (ex: 47 99999-9999).',
      );
    }

    if (kIsWeb) {
      return const OmniPhoneOtpSendResult(
        sucesso: false,
        erro: 'Verificação SMS direta via chip disponível no aplicativo Android/iOS.',
      );
    }

    final sdkReady = await _garantirFirebaseInicializado();
    if (!sdkReady) {
      return const OmniPhoneOtpSendResult(
        sucesso: false,
        erro: 'Serviço Firebase Phone Auth indisponível neste dispositivo.',
      );
    }

    final completer = Completer<OmniPhoneOtpSendResult>();
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phoneE164,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (PhoneAuthCredential credential) async {
          try {
            final userCred = await FirebaseAuth.instance.signInWithCredential(credential);
            final user = userCred.user;
            final token = await user?.getIdToken();
            if (!completer.isCompleted) {
              completer.complete(
                OmniPhoneOtpSendResult(
                  sucesso: true,
                  autoVerified: true,
                  autoAuthResult: OmniFirebaseAuthResult(
                    sucesso: true,
                    uid: user?.uid ?? '',
                    email: user?.email ?? '',
                    phone: user?.phoneNumber ?? phoneE164,
                    displayName: user?.displayName ?? '',
                    idToken: token,
                  ),
                ),
              );
            }
          } catch (e) {
            if (!completer.isCompleted) {
              completer.complete(
                OmniPhoneOtpSendResult(
                  sucesso: false,
                  erro: _traduzirErroFirebase(e.toString()),
                ),
              );
            }
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          if (!completer.isCompleted) {
            completer.complete(
              OmniPhoneOtpSendResult(
                sucesso: false,
                erro: _traduzirErroFirebase(e.code.isNotEmpty ? e.code : (e.message ?? '')),
              ),
            );
          }
        },
        codeSent: (String verificationId, int? resendToken) {
          if (!completer.isCompleted) {
            completer.complete(
              OmniPhoneOtpSendResult(
                sucesso: true,
                verificationId: verificationId,
              ),
            );
          }
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          if (!completer.isCompleted) {
            completer.complete(
              OmniPhoneOtpSendResult(
                sucesso: true,
                verificationId: verificationId,
              ),
            );
          }
        },
      );

      return await completer.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () => const OmniPhoneOtpSendResult(
          sucesso: false,
          erro: 'Tempo esgotado aguardando código SMS. Tente novamente.',
        ),
      );
    } catch (e) {
      return OmniPhoneOtpSendResult(
        sucesso: false,
        erro: _traduzirErroFirebase(e.toString()),
      );
    }
  }

  /// Valida o código SMS de 6 dígitos digitado pelo passageiro
  static Future<OmniFirebaseAuthResult> verifyPhoneOtpFirebase({
    required String verificationId,
    required String smsCode,
    required String rawPhone,
    String fallbackName = '',
  }) async {
    final code = smsCode.trim();
    if (verificationId.isEmpty || code.length < 6) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Digite os 6 dígitos do código SMS enviado ao seu celular.',
      );
    }

    try {
      await _garantirFirebaseInicializado();
      final cred = PhoneAuthProvider.credential(
        verificationId: verificationId,
        smsCode: code,
      );
      final userCred = await FirebaseAuth.instance.signInWithCredential(cred);
      final user = userCred.user;
      if (fallbackName.trim().isNotEmpty && (user?.displayName ?? '').trim().isEmpty) {
        await user?.updateDisplayName(fallbackName.trim());
      }
      final token = await user?.getIdToken();
      return OmniFirebaseAuthResult(
        sucesso: true,
        uid: user?.uid ?? '',
        email: user?.email ?? '',
        phone: user?.phoneNumber ?? normalizarTelefoneE164(rawPhone),
        displayName: (user?.displayName ?? '').trim().isNotEmpty
            ? user!.displayName!
            : fallbackName.trim(),
        idToken: token,
      );
    } on FirebaseAuthException catch (e) {
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(e.code),
      );
    } catch (e) {
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(e.toString()),
      );
    }
  }

  /// Envio de link mágico sem senha por e-mail via Firebase Identity Toolkit
  static Future<OmniFirebaseAuthResult> sendEmailSignInLinkFirebase(String email) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Informe um e-mail válido para receber o link de acesso rápido.',
      );
    }

    try {
      final uri = Uri.parse(
        '$_identityToolkitBase/accounts:sendOobCode?key=${OmniRtdbConfig.apiKey}',
      );
      final resp = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'requestType': 'EMAIL_SIGNIN',
              'email': cleanEmail,
              'continueUrl': 'https://${OmniRtdbConfig.authDomain}',
              'canHandleCodeInApp': true,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final decoded = jsonDecode(resp.body);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return OmniFirebaseAuthResult(sucesso: true, email: cleanEmail);
      }
      final errMsg = (decoded is Map && decoded['error'] is Map)
          ? (decoded['error']['message'] ?? '').toString()
          : 'HTTP ${resp.statusCode}';
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(errMsg),
      );
    } catch (e) {
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(e.toString()),
      );
    }
  }

  /// Envio de e-mail de redefinição de senha via Firebase Auth
  static Future<OmniFirebaseAuthResult> sendPasswordResetFirebase(String email) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return const OmniFirebaseAuthResult(
        sucesso: false,
        erro: 'Informe um e-mail válido para receber o link de redefinição.',
      );
    }

    final sdkReady = await _garantirFirebaseInicializado();
    if (sdkReady) {
      try {
        await FirebaseAuth.instance.sendPasswordResetEmail(email: cleanEmail);
        return OmniFirebaseAuthResult(sucesso: true, email: cleanEmail);
      } on FirebaseAuthException catch (e) {
        if (_ehErroDeCredencialReal(e.code)) {
          return OmniFirebaseAuthResult(
            sucesso: false,
            erro: _traduzirErroFirebase(e.code),
          );
        }
      } catch (_) {}
    }

    try {
      final uri = Uri.parse(
        '$_identityToolkitBase/accounts:sendOobCode?key=${OmniRtdbConfig.apiKey}',
      );
      final resp = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'requestType': 'PASSWORD_RESET',
              'email': cleanEmail,
            }),
          )
          .timeout(const Duration(seconds: 15));

      final decoded = jsonDecode(resp.body);
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return OmniFirebaseAuthResult(sucesso: true, email: cleanEmail);
      }
      final errMsg = (decoded is Map && decoded['error'] is Map)
          ? (decoded['error']['message'] ?? '').toString()
          : 'HTTP ${resp.statusCode}';
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(errMsg),
      );
    } catch (e) {
      return OmniFirebaseAuthResult(
        sucesso: false,
        erro: _traduzirErroFirebase(e.toString()),
      );
    }
  }

  /// Encerra sessão do Firebase Auth e Google Sign-In
  static Future<void> signOutFirebase() async {
    try {
      if (Firebase.apps.isNotEmpty) {
        await FirebaseAuth.instance.signOut();
      }
    } catch (_) {}
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
  }

  /// Tenta autenticar as credenciais como Administrador WordPress (Dono do App) no backend PHP
  static Future<OmniWpAdminAuthResult> tryWpAdminLogin({
    required String login,
    required String password,
  }) async {
    final cleanLogin = login.trim();
    if (cleanLogin.isEmpty || password.isEmpty) {
      return const OmniWpAdminAuthResult(
        sucesso: false,
        erro: 'Informe usuário/e-mail e senha.',
      );
    }

    final resp = await OmniBackendUniversal.executar(
      OmniBackendMethods.wpAdminLogin,
      args: {
        'login': cleanLogin,
        'password': password,
      },
    );

    if (resp.sucesso && resp.dados is Map) {
      final map = Map<String, dynamic>.from(resp.dados as Map);
      final isAdmin = map['is_wp_admin'] == true;
      final token = (map['admin_token'] ?? '').toString();
      if (isAdmin && token.isNotEmpty) {
        return OmniWpAdminAuthResult(
          sucesso: true,
          isWpAdmin: true,
          wpLogin: (map['wp_login'] ?? cleanLogin).toString(),
          wpEmail: (map['wp_email'] ?? cleanLogin).toString(),
          displayName: (map['display_name'] ?? cleanLogin).toString(),
          adminToken: token,
          panelUrl: (map['panel_url'] ?? OmniRouterConfig.adminPanelFallbackUrl).toString(),
          panelHandoffUrl:
              (map['panel_handoff_url'] ?? map['panel_url'] ?? OmniRouterConfig.adminPanelFallbackUrl).toString(),
        );
      }
    }

    return OmniWpAdminAuthResult(
      sucesso: false,
      isWpAdmin: false,
      erro: resp.mensagem.isNotEmpty ? resp.mensagem : 'Não é administrador WordPress.',
      erroConexao: resp.statusCode == 0,
    );
  }
}
