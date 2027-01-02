import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum PremiumPlan {
  monthly('monthly', 'Monthly', 'month'),
  quarterly('three-months', '3 months', '3 months'),
  halfYearly('six-months', '6 months', '6 months'),
  yearly('annual', 'Annual', 'year');

  const PremiumPlan(this.id, this.label, this.period);
  final String id;
  final String label;
  final String period;

  static PremiumPlan? parse(Object? value) {
    for (final plan in values) {
      if (plan.id == value) return plan;
    }
    return null;
  }
}

typedef Viewer = ({String id, String displayName, String email});
typedef ViewerRequest = Future<Map<String, dynamic>> Function(
  String route, {
  String? token,
  Map<String, String>? body,
});

class ViewerError implements Exception {
  const ViewerError(this.status, this.message);
  final int status;
  final String message;
}

Future<Map<String, dynamic>> _request(
  String route, {
  String? token,
  Map<String, String>? body,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  Future<Map<String, dynamic>> send() async {
    final request = await client.openUrl(
      body == null ? 'GET' : 'POST',
      Uri.https('vidlooma.onrender.com', '/api/viewer/$route'),
    );
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    if (response.headers.contentType?.mimeType != 'application/json') {
      throw const ViewerError(
        503,
        'Viewer services are unavailable. Try again later.',
      );
    }
    final bytes = BytesBuilder();
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 32768) throw const FormatException();
      bytes.add(chunk);
    }
    final data =
        jsonDecode(utf8.decode(bytes.takeBytes())) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = data['error'];
      throw ViewerError(
        response.statusCode,
        error is String && error.length <= 300
            ? error
            : 'Please try again later.',
      );
    }
    return data;
  }

  try {
    return await send().timeout(const Duration(seconds: 30));
  } finally {
    client.close(force: true);
  }
}

/// One account per Android app session. Only the bearer token persists locally.
/// Play purchase callbacks can initiate verification but never grant access.
class ViewerAccount extends ChangeNotifier with WidgetsBindingObserver {
  ViewerAccount({ViewerRequest request = _request, DateTime Function()? now})
    : _requestApi = request,
      _now = now ?? DateTime.now;

  static const _play = MethodChannel('com.vidlooma.vidlooma/premium');
  final ViewerRequest _requestApi;
  final DateTime Function() _now;

  Viewer? viewer;
  DateTime? accessUntil;
  PremiumPlan? activePlan;
  Map<PremiumPlan, String> prices = {};
  String? message;
  bool busy = false;
  bool registrationOpen = false;
  bool billingAvailable = false;
  bool verificationAvailable = false;
  bool pending = false;
  bool connected = false;
  String? _token;
  Timer? _expiry;
  bool _initialized = false;
  bool _disposed = false;
  bool _syncAgain = false;
  bool _profileOpen = false;
  bool restoreRequired = false;

  bool get premium => viewer != null && (accessUntil?.isAfter(_now()) ?? false);
  bool get allowAds =>
      _initialized &&
      !busy &&
      !_syncAgain &&
      !pending &&
      !restoreRequired &&
      !premium &&
      (!hasSession || connected);
  bool get hasSession => _token != null;
  bool get sessionLoaded => _initialized;

  Future<void> start(VoidCallback showPremium) async {
    WidgetsBinding.instance.addObserver(this);
    Future<void> checkIntent() async {
      try {
        if (await _play.invokeMethod<bool>('consumeOpenPremium') == true &&
            !_disposed) {
          showPremium();
        }
      } on PlatformException {
        // The home screen always provides a second entry point.
      }
    }

    _play.setMethodCallHandler((call) async {
      if (call.method == 'purchasesUpdated') await refresh(restore: true);
      if (call.method == 'openPremium') await checkIntent();
    });
    unawaited(checkIntent());
    await refresh(restore: true);
  }

  void profileOpen(bool open) {
    _profileOpen = open;
    if (open) unawaited(refresh());
  }

  Future<void> returnFromPremium() async {
    try {
      await _play.invokeMethod<void>('returnFromPremium', {
        'allowAds': allowAds,
      });
    } on PlatformException {
      // If the original watch activity cannot reopen, stay on the home page.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && hasSession && !busy) {
      unawaited(refresh(restore: true));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _play.setMethodCallHandler(null);
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy || _disposed) return;
    busy = true;
    message = null;
    notifyListeners();
    try {
      await action();
    } on ViewerError catch (error) {
      message = error.message;
    } on PlatformException catch (error) {
      message = error.message ?? 'Google Play is unavailable. Try again.';
    } catch (_) {
      message = 'Could not connect. Check your network and try again.';
    } finally {
      busy = false;
      if (!_disposed) {
        notifyListeners();
        if (_syncAgain) {
          _syncAgain = false;
          unawaited(refresh(restore: true));
        }
      }
    }
  }

  Future<void> _clear() async {
    _expiry?.cancel();
    viewer = null;
    accessUntil = null;
    activePlan = null;
    pending = false;
    restoreRequired = false;
    prices = {};
    _token = null;
    await _play.invokeMethod<void>('clearSession');
  }

  void _benefits(Map<String, dynamic> data) {
    _expiry?.cancel();
    final ms = data['expiresAtMs'];
    accessUntil = data['premiumActive'] == true && ms is int && viewer != null
        ? DateTime.fromMillisecondsSinceEpoch(ms)
        : null;
    activePlan = premium ? PremiumPlan.parse(data['basePlanId']) : null;
    if (premium) {
      pending = false;
      restoreRequired = false;
      prices = {};
      if (!_disposed) {
        _expiry = Timer(accessUntil!.difference(_now()), () {
          accessUntil = null;
          activePlan = null;
          unawaited(refresh(restore: true));
        });
      }
    }
  }

  Future<void> _session(Map<String, dynamic> data, {bool login = false}) async {
    registrationOpen = data['registrationOpen'] == true;
    // Older servers advertised a single flag for sales and existing orders.
    verificationAvailable =
        (data['verificationAvailable'] ?? data['billingAvailable']) == true;
    billingAvailable =
        verificationAvailable && data['billingAvailable'] == true;
    final profile = data['viewer'];
    if (profile == null) {
      if (login || !data.containsKey('viewer')) throw const FormatException();
      if (hasSession) {
        await _clear();
        message = 'Session expired. Sign in again.';
      }
    } else {
      final next = (
        id: profile['id'] as String,
        displayName: profile['displayName'] as String,
        email: profile['email'] as String,
      );
      if (login) {
        final token = data['token'] as String;
        if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(token)) {
          throw const FormatException();
        }
        await _play.invokeMethod<void>('saveSession', {'token': token});
        _token = token;
      }
      if (!hasSession) throw const FormatException();
      viewer = next;
    }
    connected = true;
    _benefits(data);
    if (!billingAvailable) prices = {};
  }

  Future<void> _readSession() async {
    try {
      await _session(await _requestApi('session', token: _token));
    } catch (_) {
      connected = false;
      rethrow;
    }
  }

  Future<void> refresh({bool restore = false}) {
    if (busy) _syncAgain = true;
    return _run(() async {
      if (!_initialized) {
        _token = await _play.invokeMethod<String>('readSession');
        _initialized = true;
      }
      if (!hasSession && !_profileOpen) return;
      await _readSession();
      if (viewer == null || !verificationAvailable) return;
      if (restore && !premium) await _restore(automatic: true);
      if (_profileOpen) await _loadPrices();
    });
  }

  Future<void> authenticate({
    required String email,
    required String password,
    String? displayName,
  }) => _run(() async {
    final data = await _requestApi(
      displayName == null ? 'login' : 'register',
      body: {
        'email': email.trim(),
        'password': password,
        if (displayName != null) 'displayName': displayName.trim(),
      },
    );
    await _session(data, login: true);
    if (verificationAvailable && !premium) {
      await _restore(automatic: true);
      await _loadPrices();
    }
  });

  Future<void> signOut() => _run(() async {
    final token = _token;
    try {
      await _clear();
    } finally {
      // A local storage failure must never prevent revoking the bearer.
      try {
        if (token != null) await _requestApi('logout', token: token, body: {});
      } catch (_) {
        message = 'Signed out on this device. The server could not be reached.';
      }
    }
  });

  Future<void> delete(String password) => _run(() async {
    final result = await _requestApi(
      'delete',
      token: _token,
      body: {'password': password},
    );
    if (result['ok'] != true) throw const FormatException();
    await _clear();
    message = 'Viewer account deleted.';
  });

  Future<void> _loadPrices() async {
    if (!billingAvailable ||
        premium ||
        viewer == null ||
        pending ||
        restoreRequired) {
      return;
    }
    prices = {};
    final plans = await _play.invokeListMethod<Object?>('plans');
    for (final item in plans ?? const []) {
      if (item is! Map) continue;
      final plan = PremiumPlan.parse(item['basePlanId']);
      final price = item['price'];
      if (plan != null && price is String && price.trim().isNotEmpty) {
        prices[plan] = price;
      }
    }
    if (prices.isEmpty) {
      message ??= 'No plans are available for this Google Play account.';
    }
  }

  Future<void> _verify(String? purchaseToken) async {
    try {
      final result = await _requestApi(
        purchaseToken == null ? 'restore' : 'verify',
        token: _token,
        body: {'purchaseToken': ?purchaseToken},
      );
      if (result['premiumActive'] is! bool) throw const FormatException();
      _benefits(result);
      restoreRequired = false;
    } on ViewerError catch (error) {
      if (error.status == 401) {
        await _clear();
        throw const ViewerError(401, 'Sign in again to restore your purchase.');
      }
      if (error.status < 500 && error.status != 429) rethrow;
      restoreRequired = true;
      throw const ViewerError(503, _verificationFailed);
    } catch (_) {
      restoreRequired = true;
      throw const ViewerError(503, _verificationFailed);
    }
  }

  static const _verificationFailed =
      'Could not verify your purchase. Try Restore purchases before buying again.';

  Future<void> _restore({required bool automatic}) async {
    final alreadyActive = premium;
    List<Object?>? receipts;
    try {
      receipts = await _play.invokeListMethod<Object?>('restore');
    } on PlatformException {
      // A Play connection problem must not be mistaken for an empty order list.
      // Only an explicit request can trigger the server-side receipt sweep.
      prices = {};
      if (!automatic && verificationAvailable) {
        await _verify(null);
        if (premium) {
          message = alreadyActive
              ? 'Premium is already active.'
              : 'Premium restored.';
          return;
        }
      }
      restoreRequired = true;
      throw const ViewerError(
        503,
        'Google Play could not check this device. Reconnect and try Restore purchases.',
      );
    }
    var waiting = false;
    var verified = false;
    ViewerError? failure;
    final checked = <String>{};
    for (final receipt in receipts ?? const []) {
      if (receipt is! Map) continue;
      if (receipt['state'] == 'pending') waiting = true;
      final token = receipt['purchaseToken'];
      if (receipt['state'] != 'purchased' ||
          token is! String ||
          token.isEmpty ||
          !checked.add(token)) {
        continue;
      }
      try {
        await _verify(token);
        verified = true;
      } on ViewerError catch (error) {
        if (![400, 403, 409].contains(error.status)) rethrow;
        // A shared device may have purchases for another viewer.
        failure = error;
      }
    }
    if (!automatic && !verified && verificationAvailable) {
      // Play may have settled a pending payment or lifted a hold on another device.
      await _verify(null);
    }
    pending = waiting && !premium;
    if (premium) {
      if (!automatic) {
        message = alreadyActive && !verified
            ? 'Premium is already active.'
            : 'Premium restored.';
      }
    } else if (failure != null) {
      throw failure;
    } else if (!automatic && !pending) {
      restoreRequired = false;
      message = 'No active subscription found. Check your Google Play and VidLooma accounts.';
    }
  }

  Future<void> restore() => _run(() async {
    await _readSession();
    if (viewer == null || !verificationAvailable) return;
    await _restore(automatic: false);
    if (prices.isEmpty) await _loadPrices();
  });

  Future<void> purchase(PremiumPlan plan) => _run(() async {
    if (viewer == null ||
        !billingAvailable ||
        !connected ||
        premium ||
        pending ||
        restoreRequired ||
        !prices.containsKey(plan)) {
      return;
    }
    final viewerId = viewer!.id;
    await _readSession();
    if (viewer?.id != viewerId ||
        premium ||
        !billingAvailable ||
        !_profileOpen ||
        _disposed) {
      return;
    }
    Map<String, dynamic>? result;
    try {
      result = await _play.invokeMapMethod<String, dynamic>('purchase', {
        'viewerId': viewerId,
        'basePlanId': plan.id,
      });
    } on PlatformException {
      // The store may have created an order even when the callback timed out.
      restoreRequired = true;
      prices = {};
      rethrow;
    }
    switch (result?['state']) {
      case 'cancelled':
        message = 'Checkout cancelled.';
      case 'pending':
        pending = true;
      case 'owned':
        await _restore(automatic: false);
      case 'purchased':
        final token = result?['purchaseToken'];
        if (token is! String || token.isEmpty) {
          restoreRequired = true;
          throw const ViewerError(502, _verificationFailed);
        }
        await _verify(token);
        if (!premium) {
          message = 'No active subscription. Check your Google Play order.';
        }
      default:
        restoreRequired = true;
        throw const ViewerError(502, _verificationFailed);
    }
  });

  Future<void> manage() => _run(() => _play.invokeMethod<void>('manage'));
  Future<void> refundHelp() =>
      _run(() => _play.invokeMethod<void>('refundHelp'));
}
