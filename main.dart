import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const TokenUnlockApp());
}

class AppConfig {
  // API KEY CONFIG
  static const String backendUrl = 'http://127.0.0.1:8000';

  // API KEY CONFIG
  static const String apiPrefix = '/api/v1';

  // API KEY CONFIG
  static const String coinsEndpoint = '/coins';

  // API KEY CONFIG
  static const String fearGreedEndpoint = '/fear-greed';

  // API KEY CONFIG
  static const String newsEndpoint = '/news';

  // API KEY CONFIG
  static const String unlocksSummaryEndpoint = '/unlocks-summary';

  // API KEY CONFIG
  static const String priceRefreshEndpoint = '/refresh/prices';

  // API KEY CONFIG
  // Connect Firebase Cloud Messaging, OneSignal, or your own push service here later.
  static const String pushNotificationServicePlaceholder = 'local-only-alerts-for-now';
}


class AppColors {
  // CoinMarketCap-inspired premium dark crypto palette.
  static const Color background = Color(0xFF07111F);
  static const Color primary = Color(0xFF3861FB);
  static const Color headerDark = Color(0xFF07111F);
  static const Color headerMid = Color(0xFF101B31);
  static const Color unlocked = Color(0xFF16C784);
  static const Color locked = Color(0xFFF0B90B);
  static const Color unclassified = Color(0xFFF59E0B);
  static const Color info = Color(0xFF3B82F6);
  static const Color greyText = Color(0xFF94A3B8);
  static const Color darkText = Color(0xFF111827);
  static const Color border = Color(0xFF1E293B);
  static const Color card = Color(0xFF111827);
  static const Color red = Color(0xFFEA3943);
}

class AppThemeController extends ChangeNotifier {
  AppThemeController._() {
    _load();
  }

  static final AppThemeController instance = AppThemeController._();

  bool _darkMode = true;

  bool get isDarkMode => _darkMode;
  ThemeMode get themeMode => _darkMode ? ThemeMode.dark : ThemeMode.light;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _darkMode = prefs.getBool('app_dark_mode') ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setDarkMode(bool value) async {
    if (_darkMode == value) return;
    _darkMode = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('app_dark_mode', value);
    } catch (_) {}
  }

  Future<void> toggle() => setDarkMode(!_darkMode);
}

bool appIsDarkMode() => AppThemeController.instance.isDarkMode;

Color dashboardBackgroundColor() => appIsDarkMode() ? AppColors.background : const Color(0xFFF5F7FB);
Color dashboardCardColor() => appIsDarkMode() ? AppColors.card : Colors.white;
Color dashboardSoftCardColor() => appIsDarkMode() ? const Color(0xFF0B1629) : const Color(0xFFF8FAFC);
Color dashboardTextColor() => appIsDarkMode() ? const Color(0xFFF8FAFC) : AppColors.darkText;
Color dashboardMutedTextColor() => appIsDarkMode() ? AppColors.greyText : const Color(0xFF6B7280);
Color dashboardBorderColor() => appIsDarkMode() ? AppColors.border : const Color(0xFFE5E7EB);
Color dashboardFieldColor() => appIsDarkMode() ? const Color(0xFF0B1629) : const Color(0xFFFFFFFF);


class TokenUnlockApp extends StatelessWidget {
  const TokenUnlockApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) {
        final dark = AppThemeController.instance.isDarkMode;
        return MaterialApp(
          title: 'Token Unlock Tracker',
          debugShowCheckedModeBanner: false,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          theme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFF5F7FB),
            cardColor: Colors.white,
            dividerColor: const Color(0xFFE5E7EB),
            textTheme: ThemeData.light().textTheme.apply(
                  bodyColor: AppColors.darkText,
                  displayColor: AppColors.darkText,
                ),
            iconTheme: const IconThemeData(color: AppColors.darkText),
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              brightness: Brightness.light,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: AppColors.background,
            cardColor: AppColors.card,
            dividerColor: AppColors.border,
            textTheme: ThemeData.dark().textTheme.apply(
                  bodyColor: const Color(0xFFF8FAFC),
                  displayColor: const Color(0xFFF8FAFC),
                ),
            iconTheme: const IconThemeData(color: Color(0xFFF8FAFC)),
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              brightness: Brightness.dark,
            ),
          ),
          home: const AppBootstrapper(),
        );
      },
    );
  }
}


class ApiService {
  static final http.Client _client = http.Client();
  static final Map<String, _MemoryCacheEntry> _memoryCache = {};
  static List<Map<String, dynamic>>? _topTokensCache;
  static DateTime? _topTokensCacheSavedAt;

  static const Duration apiTimeout = Duration(seconds: 8);

  static Uri uri(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Uri.parse(path);
    }
    if (path.startsWith('/api/')) {
      return Uri.parse('${AppConfig.backendUrl}$path');
    }
    return Uri.parse('${AppConfig.backendUrl}${AppConfig.apiPrefix}$path');
  }

  static String cacheKey(String path) => uri(path).toString();

  static void clearMemoryCache() {
    _memoryCache.clear();
    _topTokensCache = null;
    _topTokensCacheSavedAt = null;
  }

  static Duration requestTimeout(String path) => apiTimeout;

  static Future<Map<String, dynamic>> getJson(String path) async {
    final res = await _client.get(uri(path)).timeout(apiTimeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: $path');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {'data': decoded};
  }

  static Future<Map<String, dynamic>> getJsonCached(
    String path, {
    Duration ttl = const Duration(minutes: 3),
    bool force = false,
  }) async {
    final k = cacheKey(path);
    final now = DateTime.now();
    final cached = _memoryCache[k];
    if (!force && cached != null && now.difference(cached.savedAt) < ttl) {
      return cached.data;
    }
    final data = await getJson(path);
    _memoryCache[k] = _MemoryCacheEntry(savedAt: now, data: data);
    return data;
  }

  static Future<Map<String, dynamic>> getJsonOrEmpty(String path) async {
    try {
      return await getJson(path);
    } catch (e) {
      return {'_error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> getJsonCachedOrEmpty(
    String path, {
    Duration ttl = const Duration(minutes: 3),
    bool force = false,
  }) async {
    try {
      return await getJsonCached(path, ttl: ttl, force: force);
    } catch (e) {
      return {'_error': e.toString()};
    }
  }

  static Future<List<Map<String, dynamic>>> getTopTokensCached({
    int limit = 1000,
    Duration ttl = const Duration(minutes: 30),
    bool force = false,
  }) async {
    final target = math.max(1, math.min(limit, 1000)).toInt();
    final now = DateTime.now();
    final cached = _topTokensCache;
    final cachedAt = _topTokensCacheSavedAt;

    if (!force && cached != null && cachedAt != null && cached.length >= target && now.difference(cachedAt) < ttl) {
      return List<Map<String, dynamic>>.from(cached.take(target));
    }

    const pageSize = 100;
    final collected = <Map<String, dynamic>>[];
    final seen = <String>{};

    for (int page = 1; page <= 10 && collected.length < target; page++) {
      final data = await getJsonCachedOrEmpty(
        '${AppConfig.coinsEndpoint}?page=$page&limit=$pageSize&sort=rank',
        ttl: ttl,
        force: force,
      );
      final rows = tokensFromEnvelope(data);
      if (rows.isEmpty) break;
      for (final row in rows) {
        final id = tokenIdentifier(row).toLowerCase();
        final unique = id.isNotEmpty ? id : '${safeString(row['name'])}|${safeString(row['symbol'])}'.toLowerCase();
        if (seen.add(unique)) {
          collected.add(row);
          if (collected.length >= target) break;
        }
      }
      final hasNext = data['has_more'] == true || data['has_next'] == true;
      if (!hasNext && rows.length < pageSize) break;
    }

    if (collected.isEmpty) {
      final fallback = await getJsonCachedOrEmpty(
        '/search?q=&limit=1000',
        ttl: const Duration(minutes: 15),
        force: force,
      );
      for (final row in tokensFromEnvelope(fallback).take(target)) {
        final id = tokenIdentifier(row).toLowerCase();
        final unique = id.isNotEmpty ? id : '${safeString(row['name'])}|${safeString(row['symbol'])}'.toLowerCase();
        if (seen.add(unique)) collected.add(row);
      }
    }

    if (collected.isNotEmpty) {
      _topTokensCache = collected.take(target).toList();
      _topTokensCacheSavedAt = now;
    }

    return List<Map<String, dynamic>>.from((_topTokensCache ?? collected).take(target));
  }

  static Future<Map<String, dynamic>> getTokenPage({
    int page = 1,
    int pageSize = 10,
    Duration ttl = const Duration(minutes: 30),
    bool force = false,
    bool fast = true,
    Duration timeout = const Duration(seconds: 8),
    String sort = 'rank',
  }) async {
    final cleanPage = math.max(1, math.min(page, 100)).toInt();
    final cleanLimit = math.max(1, math.min(pageSize, 50)).toInt();
    final encodedSort = Uri.encodeQueryComponent(serverSortApiValue(sort));
    return getJsonCachedOrEmpty(
      '${AppConfig.coinsEndpoint}?page=$cleanPage&limit=$cleanLimit&sort=$encodedSort',
      ttl: ttl,
      force: force,
    ).timeout(timeout, onTimeout: () => {'_error': 'coin page timeout'});
  }

  static Future<Map<String, dynamic>> searchCoins(
    String query, {
    int limit = 50,
    Duration ttl = const Duration(minutes: 10),
    bool force = false,
  }) async {
    final q = Uri.encodeQueryComponent(query.trim());
    final cleanLimit = math.max(1, math.min(limit, 50)).toInt();
    if (q.isEmpty) return {'data': <Map<String, dynamic>>[]};
    return getJsonCachedOrEmpty(
      '${AppConfig.coinsEndpoint}?search=$q&limit=$cleanLimit',
      ttl: ttl,
      force: force,
    ).timeout(apiTimeout, onTimeout: () => {'_error': 'coin search timeout', 'data': <Map<String, dynamic>>[]});
  }

  static Future<Map<String, dynamic>> getFearGreed({bool force = false}) {
    return getJsonCachedOrEmpty(
      AppConfig.fearGreedEndpoint,
      ttl: const Duration(hours: 1),
      force: force,
    );
  }

  static Future<Map<String, dynamic>> getNews({
    String category = 'all',
    int limit = 20,
    bool force = false,
  }) {
    final cleanCategory = Uri.encodeQueryComponent(category);
    final cleanLimit = math.max(1, math.min(limit, 50)).toInt();
    return getJsonCachedOrEmpty(
      '${AppConfig.newsEndpoint}?category=$cleanCategory&limit=$cleanLimit',
      ttl: const Duration(minutes: 10),
      force: force,
    );
  }

  static Future<Map<String, dynamic>> getNewsDetail(String idOrEndpoint, {bool force = false}) {
    final clean = idOrEndpoint.trim();
    if (clean.isEmpty) return Future.value(<String, dynamic>{});
    final path = clean.startsWith('/') || clean.startsWith('http')
        ? clean
        : '${AppConfig.newsEndpoint}/${Uri.encodeComponent(clean)}';
    return getJsonCachedOrEmpty(
      path,
      ttl: const Duration(minutes: 10),
      force: force,
    );
  }

  static Future<Map<String, dynamic>> getUnlocksSummary({bool force = false}) {
    return getJsonCachedOrEmpty(
      AppConfig.unlocksSummaryEndpoint,
      ttl: const Duration(minutes: 30),
      force: force,
    );
  }

  static Future<void> forceWarmTop1000() async {
    try {
      await getJsonCachedOrEmpty(
        '${AppConfig.coinsEndpoint}?page=1&limit=10&sort=rank',
        ttl: Duration.zero,
        force: true,
      );
    } catch (_) {}
  }

  static Future<void> startBackendRefresh() async {
    try {
      await getJsonOrEmpty('/refresh');
    } catch (_) {}
  }

  static Future<void> startPriceRefresh({bool wait = false}) async {
    try {
      await postJson(AppConfig.priceRefreshEndpoint, wait ? {'wait': true} : <String, dynamic>{});
    } catch (_) {
      try {
        await getJsonOrEmpty('${AppConfig.priceRefreshEndpoint}${wait ? '?wait=true' : ''}');
      } catch (_) {}
    }
  }

  static Future<Map<String, dynamic>> invalidateUserCache(String userId) async {
    final encoded = Uri.encodeQueryComponent(userId);
    return deleteJson('/cache?user_id=$encoded');
  }

  static Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) async {
    final res = await _client
        .post(
          uri(path),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(apiTimeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: $path');
    }
    clearMemoryCache();
    final decoded = jsonDecode(res.body);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {'data': decoded};
  }

  static Future<Map<String, dynamic>> deleteJson(String path) async {
    final res = await _client.delete(uri(path)).timeout(apiTimeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: $path');
    }
    clearMemoryCache();
    final decoded = jsonDecode(res.body);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {'data': decoded};
  }
}


class _MemoryCacheEntry {
  final DateTime savedAt;
  final Map<String, dynamic> data;

  const _MemoryCacheEntry({required this.savedAt, required this.data});
}

Map<String, dynamic> asMap(dynamic value) {
  if (value == null) return <String, dynamic>{};
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> asList(dynamic value) {
  if (value is! List) return <Map<String, dynamic>>[];
  return value
      .where((e) => e != null)
      .map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{'value': e})
      .where((e) => e.isNotEmpty)
      .toList();
}

double safeNum(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();

  var s = value.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') return 0;

  s = s.replaceAll(',', '').replaceAll('\$', '').replaceAll('%', '').trim();

  // Handles strings like "8.50M SOL", "$1.27M", or "49.33B tokens".
  final leadingCompact = RegExp(r'^(-?\d+(?:\.\d+)?)\s*([kmbt])\b', caseSensitive: false).firstMatch(s);
  if (leadingCompact != null) {
    final number = double.tryParse(leadingCompact.group(1) ?? '') ?? 0;
    final suffix = (leadingCompact.group(2) ?? '').toLowerCase();
    final mult = suffix == 't'
        ? 1e12
        : suffix == 'b'
            ? 1e9
            : suffix == 'm'
                ? 1e6
                : suffix == 'k'
                    ? 1e3
                    : 1.0;
    return number * mult;
  }

  var multiplier = 1.0;
  final lower = s.toLowerCase();

  if (lower.endsWith('t')) {
    multiplier = 1e12;
    s = s.substring(0, s.length - 1);
  } else if (lower.endsWith('b')) {
    multiplier = 1e9;
    s = s.substring(0, s.length - 1);
  } else if (lower.endsWith('m')) {
    multiplier = 1e6;
    s = s.substring(0, s.length - 1);
  } else if (lower.endsWith('k')) {
    multiplier = 1e3;
    s = s.substring(0, s.length - 1);
  }

  return (double.tryParse(s) ?? 0) * multiplier;
}

String safeString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  final s = value.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return fallback;
  return s;
}

String formatMoney(dynamic value) {
  final n = safeNum(value);
  if (n == 0) return '\$0.00';
  final sign = n < 0 ? '-' : '';
  final v = n.abs();

  if (v >= 1e12) return '$sign\$${(v / 1e12).toStringAsFixed(2)}T';
  if (v >= 1e9) return '$sign\$${(v / 1e9).toStringAsFixed(2)}B';
  if (v >= 1e6) return '$sign\$${(v / 1e6).toStringAsFixed(2)}M';
  if (v >= 1e3) return '$sign\$${(v / 1e3).toStringAsFixed(2)}K';
  return '$sign\$${v.toStringAsFixed(2)}';
}

String formatPrice(dynamic value) {
  final n = safeNum(value);
  if (n == 0) return '\$0.00';
  if (n.abs() >= 1000) return formatMoney(n);
  if (n.abs() >= 1) return '\$${n.toStringAsFixed(2)}';
  if (n.abs() >= 0.01) return '\$${n.toStringAsFixed(4)}';
  if (n.abs() >= 0.0001) return '\$${n.toStringAsFixed(6)}';
  return '\$${n.toStringAsFixed(8)}';
}

String formatTokens(dynamic value, String symbol) {
  final n = safeNum(value);
  final sym = safeString(symbol).toUpperCase();
  final suffix = sym.isEmpty ? '' : ' $sym';
  final sign = n < 0 ? '-' : '';
  final v = n.abs();

  if (v >= 1e12) return '$sign${(v / 1e12).toStringAsFixed(2)}T$suffix';
  if (v >= 1e9) return '$sign${(v / 1e9).toStringAsFixed(2)}B$suffix';
  if (v >= 1e6) return '$sign${(v / 1e6).toStringAsFixed(2)}M$suffix';
  if (v >= 1e3) return '$sign${(v / 1e3).toStringAsFixed(2)}K$suffix';
  return '$sign${v.toStringAsFixed(2)}$suffix';
}

String formatPercent(dynamic value) {
  final n = safeNum(value);
  if (n == 0) return '0.00%';
  if (n.abs() >= 100) return '${n.toStringAsFixed(1)}%';
  if (n.abs() >= 1) return '${n.toStringAsFixed(2)}%';
  return '${n.toStringAsFixed(4)}%';
}

String formatDate(dynamic value) {
  final s = safeString(value);
  if (s.isEmpty) return 'N/A';
  if (s.length >= 10) return s.substring(0, 10);
  return s;
}


dynamic pickFirstValue(List<dynamic> values) {
  for (final v in values) {
    if (v == null) continue;
    if (v is num && v != 0) return v;
    final s = safeString(v);
    if (s.isNotEmpty && s.toLowerCase() != 'n/a' && s != '-' && s != '0' && s != '0.0') return v;
  }
  return null;
}

DateTime? parseAppDate(dynamic value) {
  final s = safeString(value);
  if (s.isEmpty) return null;
  try {
    final clean = s.length >= 10 ? s.substring(0, 10) : s;
    return DateTime.parse(clean);
  } catch (_) {
    return null;
  }
}

DateTime todayOnly() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

int daysFromToday(dynamic dateValue) {
  final dt = parseAppDate(dateValue);
  if (dt == null) return 999999;
  final d = DateTime(dt.year, dt.month, dt.day);
  return d.difference(todayOnly()).inDays;
}

String eventStableKey(Map<String, dynamic> e) {
  final parts = [
    safeString(e['date']),
    safeString(e['title']),
    safeString(e['event_type']),
    safeString(e['total_tokens'], safeString(e['amount'], safeString(e['tokens']))),
    safeString(e['token_id'], safeString(e['coingecko_id'], safeString(e['symbol']))),
  ];
  return parts.join('|').toLowerCase();
}

List<Map<String, dynamic>> normalizeEventsFromEnvelope(dynamic value) {
  if (value == null) return <Map<String, dynamic>>[];
  if (value is List) return asList(value);
  if (value is! Map) return <Map<String, dynamic>>[];

  final map = Map<String, dynamic>.from(value);

  final calendar = asList(map['calendar']);
  if (calendar.isNotEmpty) {
    final out = <Map<String, dynamic>>[];
    for (final day in calendar) {
      final date = safeString(day['date']);
      for (final e in asList(day['events'])) {
        final row = <String, dynamic>{...e};
        row.putIfAbsent('date', () => date);
        out.add(row);
      }
    }
    if (out.isNotEmpty) return out;
  }

  // Important: do not return the first empty list. Backend envelopes can contain
  // today=[], but seven_day_unlocks/thirty_day_unlocks still have data.
  for (final key in [
    'events',
    'top_unlocks',
    'top_events',
    'items',
    'results',
    'data',
    'today_unlocks',
    'top_today_unlocks',
    'today',
    'seven_day_unlocks',
    'seven_days',
    'top_7d_unlocks',
    'thirty_day_unlocks',
    'thirty_days',
    'top_30d_unlocks',
    'future_events',
    'past_events',
    'all_events',
  ]) {
    final raw = map[key];
    if (raw is List) {
      final rows = asList(raw);
      if (rows.isNotEmpty) return rows;
    }
    if (raw is Map) {
      final nested = normalizeEventsFromEnvelope(raw);
      if (nested.isNotEmpty) return nested;
    }
  }

  return <Map<String, dynamic>>[];
}

List<Map<String, dynamic>> eventsForKeys(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final raw = map[key];
    if (raw == null) continue;
    final rows = normalizeEventsFromEnvelope(raw is Map ? raw : {'events': raw});
    if (rows.isNotEmpty) return rows;
  }
  return <Map<String, dynamic>>[];
}

List<Map<String, dynamic>> tokensFromEnvelope(dynamic value) {
  if (value is List) return asList(value);
  if (value is! Map) return <Map<String, dynamic>>[];
  final map = Map<String, dynamic>.from(value);
  for (final key in ['tokens', 'results', 'items', 'data']) {
    final rows = asList(map[key]);
    if (rows.isNotEmpty) return rows;
  }
  return <Map<String, dynamic>>[];
}

List<Map<String, dynamic>> combineEventLists(List<List<Map<String, dynamic>>> lists) {
  final seen = <String>{};
  final out = <Map<String, dynamic>>[];
  for (final list in lists) {
    for (final e in list) {
      final key = eventStableKey(e);
      if (seen.add(key)) out.add(e);
    }
  }
  out.sort((a, b) => safeString(a['date']).compareTo(safeString(b['date'])));
  return out;
}

List<Map<String, dynamic>> eventsWithinDays(List<Map<String, dynamic>> events, int days) {
  final out = <Map<String, dynamic>>[];
  for (final e in events) {
    final diff = daysFromToday(e['date']);
    if (diff >= 0 && diff <= days) out.add(e);
  }
  out.sort((a, b) => safeString(a['date']).compareTo(safeString(b['date'])));
  return out;
}

double eventTokensValue(Map<String, dynamic> e) {
  return safeNum(
    pickFirstValue([
      e['total_tokens'],
      e['total_tokens_fmt'],
      e['tokens'],
      e['tokens_fmt'],
      e['amount'],
      e['amount_fmt'],
      e['amount_tokens'],
      e['amount_tokens_fmt'],
      e['unlock_amount'],
      e['unlock_amount_fmt'],
    ]),
  );
}

double eventUsdValue(Map<String, dynamic> e) {
  return safeNum(
    pickFirstValue([
      e['total_usd'],
      e['total_usd_fmt'],
      e['unlock_day_dollar_value'],
      e['unlock_day_dollar_value_fmt'],
      e['current_value_usd'],
      e['current_value_usd_fmt'],
      e['usd_value'],
      e['usd_value_fmt'],
      e['value_usd'],
      e['value_usd_fmt'],
      e['total_value_usd'],
      e['total_value_usd_fmt'],
    ]),
  );
}

String eventUsdFmt(Map<String, dynamic> e) {
  final direct = safeString(
    e['total_usd_fmt'],
    safeString(
      e['unlock_day_dollar_value_fmt'],
      safeString(e['current_value_usd_fmt'], safeString(e['usd_value_fmt'])),
    ),
  );
  if (direct.isNotEmpty) return direct;
  return formatMoney(eventUsdValue(e));
}

String eventsTotalUsdFmt(List<Map<String, dynamic>> events) {
  return formatMoney(events.fold<double>(0, (sum, e) => sum + eventUsdValue(e)));
}

String eventsTotalTokensFmt(List<Map<String, dynamic>> events, String symbol) {
  return formatTokens(events.fold<double>(0, (sum, e) => sum + eventTokensValue(e)), symbol);
}

List<Map<String, dynamic>> groupEventsByDate(List<Map<String, dynamic>> events) {
  final grouped = <String, List<Map<String, dynamic>>>{};
  for (final e in events) {
    final date = formatDate(e['date']);
    grouped.putIfAbsent(date, () => <Map<String, dynamic>>[]).add(e);
  }

  final rows = <Map<String, dynamic>>[];
  for (final entry in grouped.entries) {
    final rowsForDay = entry.value;
    rows.add({
      'date': entry.key,
      'count': rowsForDay.length,
      'events': rowsForDay,
      'total_tokens_usd_fmt': eventsTotalUsdFmt(rowsForDay),
    });
  }
  rows.sort((a, b) => safeString(a['date']).compareTo(safeString(b['date'])));
  return rows;
}

int dashboardWindowCount(Map<String, dynamic> source, List<String> keys, List<Map<String, dynamic>> fallbackEvents) {
  for (final key in keys) {
    final raw = source[key];
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      final count = safeNum(pickFirstValue([m['event_count'], m['count'], m['display']])).toInt();
      if (count > 0) return count;
    }
    if (raw is num || raw is String) {
      final count = safeNum(raw).toInt();
      if (count > 0) return count;
    }
  }
  return fallbackEvents.length;
}

String dashboardWindowValueFmt(Map<String, dynamic> source, List<String> keys, List<Map<String, dynamic>> fallbackEvents) {
  for (final key in keys) {
    final raw = source[key];
    if (raw is Map) {
      final m = Map<String, dynamic>.from(raw);
      final fmt = safeString(
        m['total_value_usd_fmt'],
        safeString(m['total_usd_fmt'], safeString(m['value_fmt'])),
      );
      if (fmt.isNotEmpty && fmt != r'$0.00') return fmt;
      final value = safeNum(pickFirstValue([m['total_value_usd'], m['total_usd'], m['value_usd']]));
      if (value > 0) return formatMoney(value);
    }
  }
  return eventsTotalUsdFmt(fallbackEvents);
}

Map<String, dynamic> buildDashboardFallback({
  required Map<String, dynamic> dashboard,
  required Map<String, dynamic> todayData,
  required Map<String, dynamic> sevenData,
  required Map<String, dynamic> thirtyData,
}) {
  final out = <String, dynamic>{...dashboard};

  final today = normalizeEventsFromEnvelope(todayData);
  final seven = normalizeEventsFromEnvelope(sevenData);
  final thirty = normalizeEventsFromEnvelope(thirtyData);

  if (today.isNotEmpty || asList(out['top_today_unlocks']).isEmpty) out['top_today_unlocks'] = today;
  if (seven.isNotEmpty || asList(out['top_7d_unlocks']).isEmpty) out['top_7d_unlocks'] = seven;
  if (thirty.isNotEmpty || asList(out['top_30d_unlocks']).isEmpty) out['top_30d_unlocks'] = thirty;

  // Critical fix: dashboard card counts come from backend full manual/master windows,
  // not from the number of top events displayed and not from loaded token cards.
  out['today_unlock_count'] = dashboardWindowCount(todayData, ['today', 'summary', 'data'], today);
  out['seven_day_unlock_count'] = dashboardWindowCount(sevenData, ['seven_days', 'seven_day', 'summary', 'data'], seven);
  out['thirty_day_unlock_count'] = dashboardWindowCount(thirtyData, ['thirty_days', 'thirty_day', 'summary', 'data'], thirty);

  out['today_unlock_value_fmt'] = dashboardWindowValueFmt(todayData, ['today', 'summary', 'data'], today);
  out['seven_day_unlock_value_fmt'] = dashboardWindowValueFmt(sevenData, ['seven_days', 'seven_day', 'summary', 'data'], seven);
  out['thirty_day_unlock_value_fmt'] = dashboardWindowValueFmt(thirtyData, ['thirty_days', 'thirty_day', 'summary', 'data'], thirty);

  return out;
}

String tokenIdentifier(Map<String, dynamic> token) {
  return safeString(
    token['identifier'],
    safeString(token['coingecko_id'], safeString(token['id'], safeString(token['slug'], safeString(token['symbol']).toLowerCase()))),
  );
}

String tokenSymbolFrom(Map<String, dynamic> token) {
  return safeString(token['symbol'], safeString(token['ticker'], '')).toUpperCase();
}

BoxDecoration appCardDecoration({double radius = 24}) {
  final dark = appIsDarkMode();
  return BoxDecoration(
    color: dashboardCardColor(),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: dashboardBorderColor()),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(dark ? 0.22 : 0.045),
        blurRadius: dark ? 28 : 20,
        offset: const Offset(0, 10),
      ),
    ],
  );
}
String sortApiValue(String sort) {
  switch (sort) {
    case 'price':
      return 'price';
    case 'unlock_value':
      return 'unlock_value';
    case 'next_unlock':
      return 'next_unlock';
    case 'change_24h':
      return 'change_24h';
    case 'pct_unlocking':
      return 'pct_unlocking';
    case 'rank':
    default:
      return 'rank';
  }
}

String serverSortApiValue(String sort) {
  // Backend supports rank, unlock_value, next_unlock, change_24h, pct_unlocking.
  // Price is a light client-side sort, so the server still sends rank pages.
  switch (sortApiValue(sort)) {
    case 'price':
      return 'rank';
    default:
      return sortApiValue(sort);
  }
}

String sortChipLabel(String sort) {
  switch (sort) {
    case 'price':
      return 'Price';
    case 'unlock_value':
      return 'Unlock Value ↓';
    case 'next_unlock':
      return 'Unlocks Soon';
    case 'change_24h':
      return '24h Change';
    case 'pct_unlocking':
      return '% Unlocking';
    case 'rank':
    default:
      return 'Rank';
  }
}

Map<String, dynamic> nestedMap(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

double coinUnlockUsd(Map<String, dynamic> token) {
  final next = nestedMap(token['next_unlock']);
  final today = nestedMap(token['today_unlock']);
  final unlock = nestedMap(token['unlock']);
  return safeNum(
    pickFirstValue([
      token['unlock_value'],
      token['unlock_value_usd'],
      token['upcoming_unlock_value'],
      token['upcoming_unlock_value_usd'],
      token['next_unlock_value'],
      token['next_unlock_value_usd'],
      token['next_unlock_usd'],
      token['total_usd'],
      next['usd_value'],
      next['total_usd'],
      next['unlock_value'],
      next['unlock_value_usd'],
      today['usd_value'],
      today['total_usd'],
      unlock['usd_value'],
      unlock['total_usd'],
    ]),
  );
}

String coinUnlockUsdFmt(Map<String, dynamic> token) {
  final next = nestedMap(token['next_unlock']);
  final today = nestedMap(token['today_unlock']);
  final unlock = nestedMap(token['unlock']);
  final direct = safeString(
    pickFirstValue([
      token['unlock_value_fmt'],
      token['unlock_value_usd_fmt'],
      token['upcoming_unlock_value_fmt'],
      token['next_unlock_value_fmt'],
      token['next_unlock_usd_fmt'],
      next['usd_value_fmt'],
      next['total_usd_fmt'],
      next['unlock_value_fmt'],
      today['usd_value_fmt'],
      today['total_usd_fmt'],
      unlock['usd_value_fmt'],
      unlock['total_usd_fmt'],
    ]),
  );
  if (direct.isNotEmpty && direct != r'$0.00') return direct;
  final value = coinUnlockUsd(token);
  return value > 0 ? formatMoney(value) : '—';
}

DateTime? coinNextUnlockDate(Map<String, dynamic> token) {
  final next = nestedMap(token['next_unlock']);
  final unlock = nestedMap(token['unlock']);
  return parseAppDate(
    pickFirstValue([
      token['next_unlock_date'],
      token['unlock_date'],
      token['date'],
      next['date'],
      next['unlock_date'],
      unlock['date'],
      unlock['unlock_date'],
    ]),
  );
}

bool coinHasUpcomingUnlock(Map<String, dynamic> token) {
  final date = coinNextUnlockDate(token);
  final value = coinUnlockUsd(token);
  if (date != null) {
    final only = DateTime(date.year, date.month, date.day);
    if (!only.isBefore(todayOnly())) return true;
  }
  return value > 0;
}

double coinPctUnlocking(Map<String, dynamic> token) {
  final next = nestedMap(token['next_unlock']);
  return safeNum(
    pickFirstValue([
      token['pct_unlocking'],
      token['unlock_pct'],
      token['unlock_percentage'],
      token['next_unlock_pct'],
      next['pct_unlocking'],
      next['unlock_pct'],
      next['percentage'],
    ]),
  );
}

int coinNextUnlockSortValue(Map<String, dynamic> token) {
  final date = coinNextUnlockDate(token);
  if (date == null) return 999999999;
  return DateTime(date.year, date.month, date.day).millisecondsSinceEpoch;
}

int coinRankValue(Map<String, dynamic> token, int fallback) {
  final rank = safeNum(token['rank']).toInt();
  return rank > 0 ? rank : fallback;
}


double coinPriceValue(Map<String, dynamic> token) {
  final live = nestedMap(token['live_market_data']);
  final market = nestedMap(token['market_data']);
  final data = nestedMap(token['data']);
  return safeNum(
    pickFirstValue([
      token['price_raw'],
      token['current_price'],
      token['price_usd'],
      token['live_price'],
      token['price'],
      live['price_raw'],
      live['current_price'],
      live['price'],
      market['price_raw'],
      market['current_price'],
      market['price'],
      data['price_raw'],
      data['current_price'],
      data['price'],
    ]),
  );
}

double coinChange24hValue(Map<String, dynamic> token) {
  final live = nestedMap(token['live_market_data']);
  final market = nestedMap(token['market_data']);
  return safeNum(
    pickFirstValue([
      token['change_24h'],
      token['price_change_percentage_24h'],
      token['change_24h_pct'],
      live['change_24h'],
      live['price_change_percentage_24h'],
      market['change_24h'],
      market['price_change_percentage_24h'],
    ]),
  );
}

List<Map<String, dynamic>> sortDashboardRows(List<Map<String, dynamic>> rows, String sort) {
  final sorted = List<Map<String, dynamic>>.from(rows);
  int cmpNumDesc(double a, double b) => b.compareTo(a);
  int cmpNumAsc(double a, double b) => a.compareTo(b);

  sorted.sort((a, b) {
    switch (sortApiValue(sort)) {
      case 'price':
        return cmpNumDesc(coinPriceValue(a), coinPriceValue(b));
      case 'unlock_value':
        return cmpNumDesc(coinUnlockUsd(a), coinUnlockUsd(b));
      case 'next_unlock':
        return cmpNumAsc(coinNextUnlockSortValue(a).toDouble(), coinNextUnlockSortValue(b).toDouble());
      case 'change_24h':
        return cmpNumDesc(safeNum(a['change_24h']), safeNum(b['change_24h']));
      case 'pct_unlocking':
        return cmpNumDesc(coinPctUnlocking(a), coinPctUnlocking(b));
      case 'rank':
      default:
        final ar = safeNum(a['rank']).toInt();
        final br = safeNum(b['rank']).toInt();
        return (ar <= 0 ? 999999 : ar).compareTo(br <= 0 ? 999999 : br);
    }
  });
  return sorted;
}

String timeAgoFrom(dynamic value) {
  DateTime? dt;
  if (value is num) {
    final raw = value.toInt();
    dt = DateTime.fromMillisecondsSinceEpoch(raw > 10000000000 ? raw : raw * 1000);
  } else {
    final s = safeString(value);
    if (s.isNotEmpty) {
      try {
        dt = DateTime.parse(s.replaceAll('Z', '+00:00')).toLocal();
      } catch (_) {
        dt = parseAppDate(s);
      }
    }
  }
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${(diff.inDays / 7).floor()}w ago';
}

String updatedAgo(DateTime? time) {
  if (time == null) return 'not updated';
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'Updated now';
  if (diff.inMinutes < 60) return 'Updated ${diff.inMinutes}m ago';
  if (diff.inHours < 24) return 'Updated ${diff.inHours}h ago';
  return 'Updated ${diff.inDays}d ago';
}

List<Map<String, dynamic>> newsFromEnvelope(Map<String, dynamic> data) {
  if (data['data'] is List) return asList(data['data']);
  if (data['articles'] is List) return asList(data['articles']);
  if (data['results'] is List) return asList(data['results']);
  return <Map<String, dynamic>>[];
}

String newsSentiment(Map<String, dynamic> article) {
  final s = safeString(article['sentiment']).toLowerCase();
  if (s.contains('bull')) return 'bullish';
  if (s.contains('bear')) return 'bearish';
  if (s.contains('neutral')) return 'neutral';
  final title = safeString(article['title']).toLowerCase();
  const bullish = ['surge', 'rally', 'bull', 'breakout', 'gain', 'green', 'record', 'approval', 'inflow', 'pump'];
  const bearish = ['crash', 'fall', 'bear', 'drop', 'red', 'hack', 'ban', 'lawsuit', 'outflow', 'liquidation'];
  if (bullish.any(title.contains)) return 'bullish';
  if (bearish.any(title.contains)) return 'bearish';
  return 'neutral';
}

String articleUrl(Map<String, dynamic> article) => safeString(article['source_url'], safeString(article['url'], safeString(article['link'])));

String articleSource(Map<String, dynamic> article) {
  final source = article['source'];
  String name = '';
  if (source is Map) {
    name = safeString(source['name']);
  } else {
    name = safeString(source, safeString(article['source_name']));
  }

  if (name.isNotEmpty && name.toLowerCase() != 'crypto') return name;

  final url = articleUrl(article);
  try {
    final host = Uri.parse(url).host.toLowerCase().replaceFirst('www.', '');
    if (host.contains('coindesk')) return 'CoinDesk';
    if (host.contains('cointelegraph')) return 'Cointelegraph';
    if (host.contains('decrypt')) return 'Decrypt';
    if (host.contains('theblock')) return 'The Block';
    if (host.contains('cryptoslate')) return 'CryptoSlate';
    if (host.contains('bitcoinmagazine')) return 'Bitcoin Magazine';
    if (host.isNotEmpty) {
      final first = host.split('.').first;
      return first.isEmpty ? 'Crypto' : '${first[0].toUpperCase()}${first.substring(1)}';
    }
  } catch (_) {}

  return 'Crypto';
}

String articleFavicon(Map<String, dynamic> article) {
  final direct = safeString(article['source_logo'], safeString(article['image_url']));
  if (direct.isNotEmpty) return direct;
  final url = articleUrl(article);
  try {
    final host = Uri.parse(url).host;
    if (host.isNotEmpty) return 'https://www.google.com/s2/favicons?domain=$host&sz=64';
  } catch (_) {}
  return '';
}

String articleCategory(Map<String, dynamic> article) => safeString(article['category'], 'all').toLowerCase();

List<Map<String, dynamic>> fearHistoryFromEnvelope(Map<String, dynamic> data) {
  final raw = data['history'] ?? data['data'];
  final rows = asList(raw);
  if (rows.isNotEmpty) return rows;
  return <Map<String, dynamic>>[];
}

int fearScore(Map<String, dynamic> data) {
  final value = pickFirstValue([data['value'], data['score'], nestedMap(data['data'])['value']]);
  return safeNum(value).round().clamp(0, 100).toInt();
}

String fearClassification(Map<String, dynamic> data) {
  final label = safeString(data['classification'], safeString(data['value_classification']));
  if (label.isNotEmpty) return label;
  final score = fearScore(data);
  return fearLabelFromScore(score);
}

String fearLabelFromScore(int score) {
  if (score <= 24) return 'Extreme Fear';
  if (score <= 44) return 'Fear';
  if (score <= 55) return 'Neutral';
  if (score <= 74) return 'Greed';
  return 'Extreme Greed';
}

int fearHistoryScore(Map<String, dynamic> row) {
  return safeNum(pickFirstValue([row['value'], row['score']])).round().clamp(0, 100).toInt();
}

int fearDelta(Map<String, dynamic> data, int daysBack) {
  final current = fearScore(data);
  final history = fearHistoryFromEnvelope(data);
  if (history.length <= daysBack) return 0;
  final previous = fearHistoryScore(history[daysBack]);
  return current - previous;
}

List<Map<String, dynamic>> topTodayUnlocksFromSummary(Map<String, dynamic> summary) {
  return asList(summary['top_today'] ?? summary['top_today_unlocks'] ?? nestedMap(summary['data'])['top_today']).take(5).toList();
}

double unlockSummaryUsd(Map<String, dynamic> summary, String key) {
  final data = nestedMap(summary['data']);
  return safeNum(pickFirstValue([summary[key], summary['${key}_usd'], data[key], data['${key}_usd']]));
}

String unlockTypeLabel(Map<String, dynamic> row) {
  final type = safeString(row['type'], safeString(row['unlock_type'], 'unlock')).toLowerCase();
  if (type.contains('cliff')) return 'Cliff';
  if (type.contains('linear')) return 'Linear';
  return type.isEmpty ? 'Unlock' : '${type[0].toUpperCase()}${type.substring(1)}';
}

Color unlockTypeColor(String type) {
  final t = type.toLowerCase();
  if (t.contains('cliff')) return AppColors.locked;
  if (t.contains('linear')) return AppColors.info;
  return AppColors.primary;
}

class AlertRule {
  final String id;
  final String symbol;
  final String tokenId;
  final String kind;
  final double threshold;

  const AlertRule({
    required this.id,
    required this.symbol,
    required this.tokenId,
    required this.kind,
    required this.threshold,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'symbol': symbol,
        'tokenId': tokenId,
        'kind': kind,
        'threshold': threshold,
      };

  static AlertRule fromJson(Map<String, dynamic> json) {
    return AlertRule(
      id: safeString(json['id'], DateTime.now().microsecondsSinceEpoch.toString()),
      symbol: safeString(json['symbol']).toUpperCase(),
      tokenId: safeString(json['tokenId']),
      kind: safeString(json['kind'], 'price'),
      threshold: safeNum(json['threshold']),
    );
  }
}

class DashboardController extends ChangeNotifier {
  DashboardController._() {
    searchController.addListener(_onSearchTextChanged);
    _loadAlerts();
  }

  static final DashboardController instance = DashboardController._();

  static const int pageSize = 10;
  static const int expectedTokenTotal = 1000;

  final ScrollController scrollController = ScrollController();
  final TextEditingController searchController = TextEditingController();

  bool loading = false;
  bool refreshing = false;
  bool loadingMoreTokens = false;
  bool hasMoreTokens = true;
  bool searching = false;
  bool fearGreedLoading = false;
  bool newsLoading = false;
  bool unlockSummaryLoading = false;
  String error = '';

  int currentPage = 0;
  int knownTokenTotal = expectedTokenTotal;
  String sort = 'rank';
  String query = '';
  String selectedNewsCategory = 'all';
  int visibleNewsCount = 5;

  DateTime? lastFetchAt;
  DateTime? fearGreedFetchedAt;
  DateTime? newsFetchedAt;
  DateTime? unlockSummaryFetchedAt;

  List<Map<String, dynamic>> tokens = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> searchResults = <Map<String, dynamic>>[];
  Map<String, dynamic> fearGreed = <String, dynamic>{};
  List<Map<String, dynamic>> news = <Map<String, dynamic>>[];
  Map<String, dynamic> unlockSummary = <String, dynamic>{};
  List<Map<String, dynamic>> topToday = <Map<String, dynamic>>[];
  List<AlertRule> alerts = <AlertRule>[];

  Timer? _searchDebounce;
  int _searchSerial = 0;
  int _pageSerial = 0;

  bool get isSearchingActive => query.trim().isNotEmpty;

  List<Map<String, dynamic>> get visibleTokens {
    final rows = isSearchingActive ? searchResults : tokens;

    if (sortApiValue(sort) == 'next_unlock') {
      final out = <Map<String, dynamic>>[];
      final seen = <String>{};
      for (final row in rows) {
        if (!coinHasUpcomingUnlock(row)) continue;
        final unique = _uniqueTokenKey(row);
        if (seen.add(unique)) out.add(row);
      }
      return sortDashboardRows(out, sort);
    }

    return sortDashboardRows(rows.toList(), sort);
  }

  Future<void> ensureLoaded() async {
    final stale = lastFetchAt == null || DateTime.now().difference(lastFetchAt!) >= const Duration(minutes: 30);
    if (tokens.isEmpty || stale) {
      await loadInitial(force: false);
    } else {
      unawaited(loadSidePanels(force: false));
      notifyListeners();
    }
  }

  Future<void> loadInitial({bool force = false}) async {
    if (loadingMoreTokens && !force) return;
    loading = tokens.isEmpty;
    error = '';
    currentPage = 0;
    hasMoreTokens = true;
    notifyListeners();

    await loadTokenPage(reset: true, force: force);
    unawaited(loadSidePanels(force: force));

    loading = false;
    lastFetchAt = DateTime.now();
    notifyListeners();
  }

  Future<void> loadSidePanels({bool force = false}) async {
    await loadFearGreed(force: force);
    unawaited(loadNews(category: selectedNewsCategory, force: force));
    unawaited(loadUnlockSummary(force: force));
  }

  Future<void> loadTokenPage({bool reset = false, bool force = false}) async {
    if (loadingMoreTokens) return;
    if (!reset && (!hasMoreTokens || currentPage >= 100 || tokens.length >= expectedTokenTotal)) return;

    final nextPage = reset ? 1 : currentPage + 1;
    final localSerial = ++_pageSerial;
    loadingMoreTokens = true;
    notifyListeners();

    final data = await ApiService.getTokenPage(
      page: nextPage,
      pageSize: pageSize,
      sort: sort,
      ttl: const Duration(minutes: 30),
      force: force,
    );

    if (localSerial != _pageSerial) return;

    final newRows = tokensFromEnvelope(data);
    final backendTotal = safeNum(pickFirstValue([data['total'], data['total_count'], data['target_total']])).toInt();

    if (newRows.isEmpty && nextPage == 1 && tokens.isEmpty) {
      error = safeString(data['_error']);
    } else {
      error = '';
    }

    final merged = <Map<String, dynamic>>[];
    final seen = <String>{};

    if (!reset) {
      for (final row in tokens) {
        final unique = _uniqueTokenKey(row);
        if (seen.add(unique)) merged.add(row);
      }
    }

    for (final row in newRows) {
      final unique = _uniqueTokenKey(row);
      if (seen.add(unique)) merged.add(row);
      if (merged.length >= expectedTokenTotal) break;
    }

    if (newRows.isNotEmpty || reset) {
      tokens = sortDashboardRows(merged.take(expectedTokenTotal).toList(), sort);
      currentPage = nextPage;
      knownTokenTotal = math.max(knownTokenTotal, math.max(backendTotal, tokens.length));
      final backendHasNext = data['has_more'] == true || data['has_next'] == true;
      hasMoreTokens = currentPage < 100 && tokens.length < expectedTokenTotal && (backendHasNext || newRows.length >= pageSize);
    }

    loadingMoreTokens = false;
    loading = false;
    notifyListeners();
  }

  String _uniqueTokenKey(Map<String, dynamic> row) {
    final id = tokenIdentifier(row).toLowerCase();
    if (id.isNotEmpty) return id;
    return '${safeString(row['name'])}|${safeString(row['symbol'])}'.toLowerCase();
  }

  Map<String, dynamic> _dashboardRowFromTopUnlock(Map<String, dynamic> row, int index) {
    final symbol = safeString(row['symbol']).toUpperCase();
    final name = safeString(row['name'], symbol.isEmpty ? 'Token' : symbol);
    final value = safeNum(pickFirstValue([row['usd_value'], row['total_usd'], row['unlock_value']]));
    final valueFmt = safeString(
      pickFirstValue([row['usd_value_fmt'], row['total_usd_fmt'], row['unlock_value_fmt']]),
      value > 0 ? formatMoney(value) : '—',
    );
    final dateText = safeString(
      pickFirstValue([row['date'], row['unlock_date'], row['next_unlock_date']]),
      todayOnly().toIso8601String().substring(0, 10),
    );

    Map<String, dynamic> base = <String, dynamic>{};
    for (final token in tokens) {
      final tokenSymbol = tokenSymbolFrom(token).toUpperCase();
      if (symbol.isNotEmpty && tokenSymbol == symbol) {
        base = Map<String, dynamic>.from(token);
        break;
      }
    }

    return <String, dynamic>{
      ...base,
      ...row,
      'id': safeString(row['id'], safeString(base['id'], safeString(row['coingecko_id'], symbol.toLowerCase()))),
      'identifier': safeString(row['identifier'], safeString(base['identifier'], safeString(row['coingecko_id'], safeString(base['coingecko_id'], symbol.toLowerCase())))),
      'coingecko_id': safeString(row['coingecko_id'], safeString(base['coingecko_id'], symbol.toLowerCase())),
      'symbol': symbol.isNotEmpty ? symbol : tokenSymbolFrom(base),
      'name': name,
      'logo': safeString(row['logo_url'], safeString(row['logo'], safeString(row['image'], safeString(base['logo'], safeString(base['image']))))),
      'image': safeString(row['logo_url'], safeString(row['image'], safeString(row['logo'], safeString(base['image'], safeString(base['logo']))))),
      'rank': safeNum(base['rank']).toInt() > 0 ? base['rank'] : index + 1,
      'next_unlock_date': dateText,
      'unlock_date': dateText,
      'next_unlock_usd': value,
      'next_unlock_usd_fmt': valueFmt,
      'unlock_value': value,
      'unlock_value_fmt': valueFmt,
      'next_unlock': <String, dynamic>{
        'date': dateText,
        'usd_value': value,
        'usd_value_fmt': valueFmt,
        'type': unlockTypeLabel(row),
      },
    };
  }

  void onScrollNearBottom() {
    if (isSearchingActive) return;
    if (!scrollController.hasClients) return;
    if (scrollController.position.extentAfter <= 180) {
      unawaited(loadTokenPage());
    }
  }

  void _onSearchTextChanged() {
    final next = searchController.text.trim();
    if (next == query) return;
    query = next;
    _searchDebounce?.cancel();

    if (query.isEmpty) {
      searchResults = <Map<String, dynamic>>[];
      searching = false;
      notifyListeners();
      return;
    }

    searching = true;
    notifyListeners();
    _searchDebounce = Timer(const Duration(milliseconds: 260), () => _fetchSearch(query));
  }

  Future<void> _fetchSearch(String q) async {
    final serial = ++_searchSerial;
    final data = await ApiService.searchCoins(q, limit: 50);
    if (serial != _searchSerial || q != query) return;
    searchResults = sortDashboardRows(tokensFromEnvelope(data).take(50).toList(), sort);
    searching = false;
    notifyListeners();
  }

  Future<void> setSort(String nextSort) async {
    final clean = sortApiValue(nextSort);
    if (sort == clean) return;
    sort = clean;

    tokens = sortDashboardRows(tokens, sort);
    if (searchResults.isNotEmpty) searchResults = sortDashboardRows(searchResults, sort);
    notifyListeners();

    if (isSearchingActive) {
      unawaited(_fetchSearch(query));
      return;
    }

    currentPage = 0;
    hasMoreTokens = true;
    await loadTokenPage(reset: true, force: true);
  }

  Future<void> refresh() async {
    refreshing = true;
    error = '';
    notifyListeners();
    ApiService.clearMemoryCache();

    try {
      unawaited(ApiService.startPriceRefresh(wait: false));
      await loadInitial(force: true);
    } finally {
      refreshing = false;
      notifyListeners();
    }
  }

  Future<void> loadFearGreed({bool force = false}) async {
    if (!force && fearGreedFetchedAt != null && DateTime.now().difference(fearGreedFetchedAt!) < const Duration(hours: 1) && fearGreed.isNotEmpty) {
      return;
    }
    fearGreedLoading = true;
    notifyListeners();
    final data = await ApiService.getFearGreed(force: force);
    if (data['_error'] == null && data['error'] != true) {
      fearGreed = data;
      fearGreedFetchedAt = DateTime.now();
    }
    fearGreedLoading = false;
    notifyListeners();
  }

  Future<void> loadNews({String category = 'all', bool force = false}) async {
    selectedNewsCategory = category;
    visibleNewsCount = 5;

    if (!force && newsFetchedAt != null && DateTime.now().difference(newsFetchedAt!) < const Duration(minutes: 10) && news.isNotEmpty) {
      notifyListeners();
      return;
    }

    newsLoading = true;
    notifyListeners();

    final data = await ApiService.getNews(category: category, limit: 20, force: force);
    if (data['_error'] == null && data['error'] != true) {
      news = newsFromEnvelope(data);
      newsFetchedAt = DateTime.now();
    }

    newsLoading = false;
    notifyListeners();
  }

  void loadMoreNews() {
    visibleNewsCount = math.min(visibleNewsCount + 5, news.length);
    notifyListeners();
  }

  Future<void> loadUnlockSummary({bool force = false}) async {
    if (!force && unlockSummaryFetchedAt != null && DateTime.now().difference(unlockSummaryFetchedAt!) < const Duration(minutes: 30) && unlockSummary.isNotEmpty) {
      return;
    }

    unlockSummaryLoading = true;
    notifyListeners();

    final data = await ApiService.getUnlocksSummary(force: force);
    if (data['_error'] == null && data['error'] != true) {
      unlockSummary = data;
      topToday = topTodayUnlocksFromSummary(data);
      unlockSummaryFetchedAt = DateTime.now();
    }

    unlockSummaryLoading = false;
    notifyListeners();
  }

  Future<void> _loadAlerts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList('dashboard_alert_rules') ?? <String>[];
      alerts = raw.map((e) => AlertRule.fromJson(Map<String, dynamic>.from(jsonDecode(e) as Map))).toList();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveAlerts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('dashboard_alert_rules', alerts.map((e) => jsonEncode(e.toJson())).toList());
    } catch (_) {}
  }

  Future<void> addAlert({
    required String symbol,
    required String tokenId,
    required String kind,
    required double threshold,
  }) async {
    if (symbol.trim().isEmpty || threshold <= 0) return;
    alerts = [
      ...alerts,
      AlertRule(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        symbol: symbol.trim().toUpperCase(),
        tokenId: tokenId,
        kind: kind,
        threshold: threshold,
      ),
    ];
    notifyListeners();
    await _saveAlerts();
  }

  Future<void> deleteAlert(String id) async {
    alerts = alerts.where((e) => e.id != id).toList();
    notifyListeners();
    await _saveAlerts();
  }
}





class _SkeletonBox extends StatefulWidget {
  final double height;
  final double? width;

  const _SkeletonBox({required this.height, this.width});

  @override
  State<_SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<_SkeletonBox> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            height: widget.height,
            width: widget.width ?? double.infinity,
            decoration: BoxDecoration(
              color: AppColors.border.withOpacity(0.45),
              borderRadius: BorderRadius.circular(18),
            ),
            child: FractionallySizedBox(
              widthFactor: 1.8,
              alignment: Alignment(-1.2 + (_controller.value * 2.4), 0),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      AppColors.border.withOpacity(0.10),
                      Colors.white.withOpacity(0.55),
                      AppColors.border.withOpacity(0.10),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FadeSlideIn extends StatefulWidget {
  final Widget child;
  final int delayMs;
  final double dy;

  const _FadeSlideIn({
    required this.child,
    this.delayMs = 0,
    this.dy = 18,
  });

  @override
  State<_FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<_FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    final curved = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    _opacity = Tween<double>(begin: 0, end: 1).animate(curved);
    _offset = Tween<Offset>(begin: Offset(0, widget.dy), end: Offset.zero).animate(curved);

    Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity.value,
          child: Transform.translate(offset: _offset.value, child: child),
        );
      },
    );
  }
}

class _CountUp extends StatelessWidget {
  final String value;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;

  const _CountUp({
    Key? key,
    required this.value,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  }) : super(key: key);

  String _formatAnimated(double n) {
    final lower = value.toLowerCase();
    if (value.contains(r'$')) return formatMoney(n);
    if (value.contains('%')) return formatPercent(n);

    final tokenMatch = RegExp(r'\s([A-Z0-9]{2,12})$').firstMatch(value.trim());
    if (tokenMatch != null) return formatTokens(n, tokenMatch.group(1) ?? '');

    if (lower == 'n/a' || lower == 'na' || value.trim().isEmpty) return value;
    if (n >= 1000) return formatTokens(n, '');
    return n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2);
  }

  @override
  Widget build(BuildContext context) {
    final target = safeNum(value);
    if (target == 0 && !RegExp(r'[0-9]').hasMatch(value)) {
      return Text(value, maxLines: maxLines, overflow: overflow, style: style);
    }

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) {
        return Text(_formatAnimated(animated), maxLines: maxLines, overflow: overflow, style: style);
      },
    );
  }
}

class _PriceFlashText extends StatefulWidget {
  final dynamic value;
  final TextStyle style;
  final bool onDark;
  final int maxLines;
  final TextOverflow overflow;

  const _PriceFlashText({
    Key? key,
    required this.value,
    required this.style,
    this.onDark = false,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  }) : super(key: key);

  @override
  State<_PriceFlashText> createState() => _PriceFlashTextState();
}

class _PriceFlashTextState extends State<_PriceFlashText> {
  double? _oldPrice;
  Color? _flashColor;

  @override
  void initState() {
    super.initState();
    _oldPrice = safeNum(widget.value);
  }

  @override
  void didUpdateWidget(covariant _PriceFlashText oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = safeNum(widget.value);
    if (_oldPrice != null && next > 0 && _oldPrice! > 0 && next != _oldPrice) {
      _flashColor = next > _oldPrice! ? AppColors.unlocked : AppColors.red;
      Future<void>.delayed(const Duration(milliseconds: 520), () {
        if (mounted) setState(() => _flashColor = null);
      });
    }
    _oldPrice = next;
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.style.color ?? (widget.onDark ? Colors.white : AppColors.darkText);
    return AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      style: widget.style.copyWith(color: _flashColor ?? baseColor),
      child: Text(
        formatPrice(widget.value),
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      ),
    );
  }
}


class _PulseIcon extends StatefulWidget {
  final IconData icon;
  final Color color;
  final double size;
  final Duration duration;

  const _PulseIcon({
    required this.icon,
    required this.color,
    this.size = 24,
    this.duration = const Duration(milliseconds: 1400),
  });

  @override
  State<_PulseIcon> createState() => _PulseIconState();
}

class _PulseIconState extends State<_PulseIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)..repeat(reverse: true);
    _scale = Tween<double>(begin: 0.96, end: 1.08).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: Icon(widget.icon, color: widget.color, size: widget.size),
    );
  }
}

class _SpinRefreshIcon extends StatefulWidget {
  final bool spinning;
  final Color color;
  final double size;

  const _SpinRefreshIcon({
    required this.spinning,
    this.color = Colors.white,
    this.size = 22,
  });

  @override
  State<_SpinRefreshIcon> createState() => _SpinRefreshIconState();
}

class _SpinRefreshIconState extends State<_SpinRefreshIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 850));
    if (widget.spinning) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant _SpinRefreshIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.spinning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.spinning && _controller.isAnimating) {
      _controller.stop();
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: Icon(Icons.refresh_rounded, color: widget.color, size: widget.size),
    );
  }
}

class _HoverLift extends StatefulWidget {
  final Widget child;
  final double lift;
  final double scale;

  const _HoverLift({required this.child, this.lift = 6, this.scale = 1.012});

  @override
  State<_HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<_HoverLift> {
  bool hovering = false;
  bool pressing = false;

  void _setHover(bool v) {
    if (hovering != v) setState(() => hovering = v);
  }

  void _setPress(bool v) {
    if (pressing != v) setState(() => pressing = v);
  }

  @override
  Widget build(BuildContext context) {
    final active = hovering || pressing;
    final scale = pressing ? 0.985 : (hovering ? widget.scale : 1.0);
    return MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: Listener(
        onPointerDown: (_) => _setPress(true),
        onPointerUp: (_) => _setPress(false),
        onPointerCancel: (_) => _setPress(false),
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedSlide(
            offset: active && !pressing ? Offset(0, -widget.lift / 240) : Offset.zero,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _AnimatedNumberOrText extends StatelessWidget {
  final String value;
  final TextStyle? style;
  final bool price;
  final int maxLines;
  final TextOverflow overflow;

  const _AnimatedNumberOrText({
    required this.value,
    this.style,
    this.price = false,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.18), end: Offset.zero).animate(animation),
            child: child,
          ),
        );
      },
      child: price
          ? _PriceFlashText(key: ValueKey(value), value: value, style: style ?? const TextStyle(), maxLines: maxLines, overflow: overflow)
          : _CountUp(key: ValueKey(value), value: value, style: style, maxLines: maxLines, overflow: overflow),
    );
  }
}

class AppBootstrapper extends StatefulWidget {
  const AppBootstrapper({super.key});

  @override
  State<AppBootstrapper> createState() => _AppBootstrapperState();
}

class _AppBootstrapperState extends State<AppBootstrapper> {
  bool showOnboarding = false;

  @override
  void initState() {
    super.initState();
    _warmBackendCache();
  }

  Future<void> _warmBackendCache() async {
    // Do not start heavy API calls before the dashboard appears.
    // The first screen opens immediately; DashboardPage loads cache-only data after paint.
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      ApiService.getJsonCachedOrEmpty('/health', ttl: const Duration(minutes: 2));
    });
  }

  void _openApp() {
    if (!mounted) return;
    setState(() => showOnboarding = false);
  }

  @override
  Widget build(BuildContext context) {
    if (showOnboarding) return IntroOnboardingScreen(onDone: _openApp);
    return const MainShell();
  }
}

class IntroOnboardingScreen extends StatefulWidget {
  final VoidCallback onDone;

  const IntroOnboardingScreen({super.key, required this.onDone});

  @override
  State<IntroOnboardingScreen> createState() => _IntroOnboardingScreenState();
}

class _IntroOnboardingScreenState extends State<IntroOnboardingScreen> {
  final PageController _controller = PageController();
  int currentIndex = 0;

  final List<Map<String, dynamic>> pages = const [
    {
      'icon': Icons.lock_open_rounded,
      'title': 'Track Token Unlocks',
      'subtitle': 'Stay ahead of vesting schedules and never miss a major unlock event.',
      'color': Color(0xFF4F6BED),
      'bg': Color(0xFFE8ECFF),
    },
    {
      'icon': Icons.calendar_month_rounded,
      'title': 'Calendar View',
      'subtitle': 'See upcoming unlocks 7, 30, or 90 days ahead at a glance.',
      'color': Color(0xFF1296B8),
      'bg': Color(0xFFDFF2F8),
    },
    {
      'icon': Icons.star_rounded,
      'title': 'Build Your Watchlist',
      'subtitle': 'Star your favorite tokens and track them in one place.',
      'color': Color(0xFFC58A00),
      'bg': Color(0xFFF5EFD9),
    },
    {
      'icon': Icons.account_balance_wallet_rounded,
      'title': 'Portfolio Tracking',
      'subtitle': 'Add your holdings and see live USD value of your bags.',
      'color': Color(0xFF1FA64A),
      'bg': Color(0xFFE3F3E8),
    },
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void nextPage() {
    if (currentIndex >= pages.length - 1) {
      widget.onDone();
      return;
    }
    _controller.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeInOut);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F8),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: widget.onDone,
                    child: const Text(
                      'Skip',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Color(0xFF64748B)),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: pages.length,
                onPageChanged: (i) => setState(() => currentIndex = i),
                itemBuilder: (context, i) {
                  final item = pages[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 178,
                          height: 178,
                          decoration: BoxDecoration(
                            color: item['bg'] as Color,
                            borderRadius: BorderRadius.circular(42),
                          ),
                          child: Icon(item['icon'] as IconData, size: 76, color: item['color'] as Color),
                        ),
                        const SizedBox(height: 42),
                        Text(
                          item['title'] as String,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Color(0xFF17181F)),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          item['subtitle'] as String,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16, height: 1.45, color: Color(0xFF718096), fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                pages.length,
                (i) => AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  width: currentIndex == i ? 34 : 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: currentIndex == i ? const Color(0xFF4F6BED) : const Color(0xFFE0E3EA),
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 30),
              child: SizedBox(
                width: double.infinity,
                height: 58,
                child: ElevatedButton(
                  onPressed: nextPage,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F6BED),
                    foregroundColor: Colors.white,
                    elevation: 4,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  child: Text(
                    currentIndex >= pages.length - 1 ? 'Get Started' : 'Next',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class StartupChoicePage extends StatefulWidget {
  const StartupChoicePage({super.key});

  @override
  State<StartupChoicePage> createState() => _StartupChoicePageState();
}

class _StartupChoicePageState extends State<StartupChoicePage> {
  bool busy = false;
  String status = '';

  void openApp({int initialIndex = 0}) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => MainShell(initialIndex: initialIndex)),
    );
  }

  Future<void> refreshAndOpen() async {
    setState(() {
      busy = true;
      status = 'Refresh requested. The backend will keep fetching top 1000 coins in the background.';
    });
    await ApiService.startBackendRefresh();
    if (!mounted) return;
    openApp();
  }

  Future<void> checkAndOpen() async {
    setState(() {
      busy = true;
      status = 'Checking backend health...';
    });
    final health = await ApiService.getJsonOrEmpty('/health');
    if (!mounted) return;
    if (health['_error'] != null) {
      setState(() {
        busy = false;
        status = 'Backend not connected: ${health['_error']}';
      });
      return;
    }
    openApp();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: appCardDecoration(radius: 30),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(colors: [AppColors.headerDark, AppColors.primary]),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const _PulseIcon(icon: Icons.lock_clock_rounded, color: Colors.white, size: 31),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Token Unlock Tracker', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
                              SizedBox(height: 4),
                              Text('Choose fast start mode. Nothing heavy loads until you open the app.', style: TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        TextButton(onPressed: busy ? null : () => openApp(), child: const Text('Skip')),
                      ],
                    ),
                    const SizedBox(height: 22),
                    StartupOptionCard(
                      title: 'Open Fast App',
                      subtitle: 'Use backend cache and load only the Dashboard tab first.',
                      icon: Icons.flash_on_rounded,
                      color: AppColors.primary,
                      onTap: busy ? null : () => openApp(),
                    ),
                    const SizedBox(height: 10),
                    StartupOptionCard(
                      title: 'Refresh 1000 Coins in Background',
                      subtitle: 'Tell backend to refresh CoinGecko top 1000, then open the app without waiting.',
                      icon: Icons.sync_rounded,
                      color: AppColors.info,
                      onTap: busy ? null : refreshAndOpen,
                    ),
                    const SizedBox(height: 10),
                    StartupOptionCard(
                      title: 'Check Backend then Open',
                      subtitle: 'Quick health check first. Good when localhost was restarted.',
                      icon: Icons.health_and_safety_rounded,
                      color: AppColors.unlocked,
                      onTap: busy ? null : checkAndOpen,
                    ),
                    if (status.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(status, style: TextStyle(color: status.startsWith('Backend not') ? AppColors.red : AppColors.greyText, fontWeight: FontWeight.w800)),
                    ],
                    if (busy) ...[
                      const SizedBox(height: 14),
                      const LinearProgressIndicator(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StartupOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const StartupOptionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(16)),
              child: _PulseIcon(icon: icon, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right_rounded, color: AppColors.greyText),
          ],
        ),
      ),
    );
  }
}


class _NavLetter extends StatelessWidget {
  final String text;
  final bool selected;

  const _NavLetter(this.text, {this.selected = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? AppColors.primary.withOpacity(0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: selected ? AppColors.primary : dashboardMutedTextColor(),
          fontSize: 13,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  final int initialIndex;

  const MainShell({super.key, this.initialIndex = 0});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late int index;
  late final Set<int> loadedTabs;

  @override
  void initState() {
    super.initState();
    index = widget.initialIndex;
    loadedTabs = {index};
  }

  Widget pageFor(int i) {
    switch (i) {
      case 0:
        return const DashboardPage();
      case 1:
        return const CalendarPage();
      case 2:
        return const WatchlistPage();
      case 3:
        return const PortfolioPage();
      case 4:
        return const NewsPage();
      case 5:
        return const SettingsPage();
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) {
        final dark = appIsDarkMode();
        final navBg = dark ? const Color(0xFF07111F) : Colors.white;
        final selectedColor = AppColors.primary;
        final unselectedColor = dark ? const Color(0xFF94A3B8) : AppColors.greyText;

        return Scaffold(
      body: IndexedStack(
        index: index,
        children: List.generate(6, (i) {
          return loadedTabs.contains(i) ? pageFor(i) : const SizedBox.shrink();
        }),
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          iconTheme: MaterialStateProperty.resolveWith((states) {
            final selected = states.contains(MaterialState.selected);
            return IconThemeData(color: selected ? selectedColor : unselectedColor);
          }),
          labelTextStyle: MaterialStateProperty.resolveWith((states) {
            final selected = states.contains(MaterialState.selected);
            return TextStyle(color: selected ? selectedColor : unselectedColor, fontWeight: FontWeight.w800, fontSize: 11.5);
          }),
        ),
        child: NavigationBar(
          selectedIndex: index,
          onDestinationSelected: (v) {
            if (v == index) return;
            setState(() {
              loadedTabs.add(v);
              index = v;
            });
          },
          backgroundColor: navBg,
          surfaceTintColor: navBg,
          indicatorColor: selectedColor.withOpacity(dark ? 0.16 : 0.12),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard_rounded), label: 'Dashboard'),
            NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month_rounded), label: 'Calendar'),
            NavigationDestination(icon: Icon(Icons.star_border_rounded), selectedIcon: Icon(Icons.star_rounded), label: 'Watchlist'),
            NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet_rounded), label: 'Portfolio'),
            NavigationDestination(icon: Icon(Icons.article_outlined), selectedIcon: Icon(Icons.article_rounded), label: 'News'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Settings'),
          ],
        ),
      ),
    );
      },
    );
  }
}


class FearGreedWidget extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool loading;
  final DateTime? updatedAt;

  const FearGreedWidget({
    super.key,
    required this.data,
    required this.loading,
    required this.updatedAt,
  });

  @override
  Widget build(BuildContext context) {
    final dark = appIsDarkMode();
    final score = fearScore(data);
    final label = fearClassification(data);
    final history = fearHistoryFromEnvelope(data).take(7).toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 2, 20, 14),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: dashboardCardColor(),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: dashboardBorderColor()),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.045),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: loading && data.isEmpty
          ? const _SkeletonBox(height: 126)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                          Text(
                      'Fear & Greed Index',
                      style: TextStyle(color: dashboardTextColor(), fontSize: 17, fontWeight: FontWeight.w900),
                    ),
                    const Spacer(),
                    Text(
                      updatedAgo(updatedAt),
                      style: TextStyle(color: dashboardMutedTextColor(), fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: SizedBox(
                      height: 118,
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: FearGaugePainter(score: score),
                            ),
                          ),
                          Positioned(
                            bottom: 0,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('$score', style: TextStyle(color: dashboardTextColor(), fontSize: 30, fontWeight: FontWeight.w900)),
                                Text(label, style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w900)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 60,
                  child: CustomPaint(
                    size: const Size(double.infinity, 60),
                    painter: FearSparkBarsPainter(values: history.map(fearHistoryScore).toList().reversed.toList()),
                  ),
                ),
              ],
            ),
    );
  }
}

class _DeltaPill extends StatelessWidget {
  final String label;
  final int value;

  const _DeltaPill({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final positive = value >= 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: positive ? AppColors.unlocked.withOpacity(0.12) : AppColors.red.withOpacity(0.12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        '$label: ${positive ? '+' : ''}$value',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: positive ? AppColors.unlocked : AppColors.red, fontSize: 12, fontWeight: FontWeight.w900),
      ),
    );
  }
}


class _FearComparePill extends StatelessWidget {
  final String label;
  final Map<String, dynamic> row;
  final int delta;

  const _FearComparePill({required this.label, required this.row, required this.delta});

  @override
  Widget build(BuildContext context) {
    final score = fearHistoryScore(row);
    final text = score > 0 ? '$label: $score ${fearLabelFromScore(score)} (${delta >= 0 ? '+' : ''}$delta)' : '$label: N/A';
    final positive = delta >= 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: positive ? AppColors.unlocked.withOpacity(0.12) : AppColors.red.withOpacity(0.12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: positive ? AppColors.unlocked : AppColors.red, fontSize: 11.5, fontWeight: FontWeight.w900),
      ),
    );
  }
}

class FearGaugePainter extends CustomPainter {
  final int score;

  FearGaugePainter({required this.score});

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;
    final center = Offset(width / 2, height - 10);
    final radius = math.max(10.0, math.min((width / 2) - 18, height - 28));
    final rect = Rect.fromCircle(center: center, radius: radius);

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;

    final starts = [0.00, 0.25, 0.45, 0.56, 0.75];
    final ends = [0.24, 0.44, 0.55, 0.74, 1.00];
    final colors = [
      const Color(0xFFEF4444),
      const Color(0xFFFFA502),
      const Color(0xFFEAB308),
      const Color(0xFF2ED573),
      const Color(0xFF0B7A3B),
    ];

    for (int i = 0; i < colors.length; i++) {
      stroke.color = colors[i];
      final start = math.pi + (math.pi * starts[i]);
      final sweep = math.pi * (ends[i] - starts[i]);
      canvas.drawArc(rect, start, sweep, false, stroke);
    }

    final clampedScore = score.clamp(0, 100).toDouble();
    final angle = math.pi + (math.pi * (clampedScore / 100));
    final needleEnd = Offset(
      center.dx + math.cos(angle) * (radius - 14),
      center.dy + math.sin(angle) * (radius - 14),
    );
    final needlePaint = Paint()
      ..color = appIsDarkMode() ? Colors.white : AppColors.darkText
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(center, needleEnd, needlePaint);
    canvas.drawCircle(center, 5, Paint()..color = AppColors.primary);
  }

  @override
  bool shouldRepaint(covariant FearGaugePainter oldDelegate) => oldDelegate.score != score;
}

class FearSparkBarsPainter extends CustomPainter {
  final List<int> values;

  FearSparkBarsPainter({required this.values});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final gap = 5.0;
    final barWidth = (size.width - gap * (values.length - 1)) / values.length;
    final bg = Paint()..color = appIsDarkMode() ? Colors.white.withOpacity(0.08) : AppColors.border;
    final fg = Paint()..color = AppColors.primary;

    for (int i = 0; i < values.length; i++) {
      final x = i * (barWidth + gap);
      final full = RRect.fromRectAndRadius(Rect.fromLTWH(x, 0, barWidth, size.height), const Radius.circular(8));
      canvas.drawRRect(full, bg);
      final h = (values[i].clamp(0, 100) / 100) * size.height;
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, barWidth, h), const Radius.circular(8));
      canvas.drawRRect(rect, fg);
    }
  }

  @override
  bool shouldRepaint(covariant FearSparkBarsPainter oldDelegate) => oldDelegate.values.join(',') != values.join(',');
}

class CryptoNewsFeed extends StatelessWidget {
  final List<Map<String, dynamic>> articles;
  final bool loading;
  final String selectedCategory;
  final int visibleCount;
  final DateTime? updatedAt;
  final ValueChanged<String> onCategoryChanged;
  final VoidCallback onLoadMore;

  const CryptoNewsFeed({
    super.key,
    required this.articles,
    required this.loading,
    required this.selectedCategory,
    required this.visibleCount,
    required this.updatedAt,
    required this.onCategoryChanged,
    required this.onLoadMore,
  });

  @override
  Widget build(BuildContext context) {
    final dark = appIsDarkMode();
    final visible = articles.take(visibleCount).toList();
    const tabs = ['all', 'btc', 'eth', 'defi', 'unlocks'];

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dashboardCardColor(),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: dashboardBorderColor()),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Crypto News', style: TextStyle(color: dashboardTextColor(), fontSize: 17, fontWeight: FontWeight.w900)),
              const Spacer(),
              Text(updatedAgo(updatedAt), style: TextStyle(color: dashboardMutedTextColor(), fontSize: 11.5, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tab in tabs) ...[
                  TinyTab(
                    label: tab == 'defi' ? 'DeFi' : tab == 'btc' ? 'BTC' : tab == 'eth' ? 'ETH' : tab == 'all' ? 'All' : 'Unlocks',
                    active: selectedCategory == tab,
                    onTap: () => onCategoryChanged(tab),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (loading && articles.isEmpty)
            const _SkeletonBox(height: 178)
          else if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text('News source unavailable.', style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w800)),
            )
          else
            Column(
              children: [
                for (final article in visible)
                  CryptoNewsItem(article: article),
                if (visibleCount < articles.length)
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: onLoadMore,
                      child: const Text('Load more'),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class CryptoNewsItem extends StatelessWidget {
  final Map<String, dynamic> article;

  const CryptoNewsItem({super.key, required this.article});

  @override
  Widget build(BuildContext context) {
    final sentiment = newsSentiment(article);
    final color = sentiment == 'bullish'
        ? AppColors.unlocked
        : sentiment == 'bearish'
            ? AppColors.red
            : AppColors.greyText;
    final url = articleUrl(article);
    final sourceName = articleSource(article);
    final timeAgo = timeAgoFrom(pickFirstValue([article['published_at'], article['pubDate'], article['date']]));

    return InkWell(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => NewsDetailPage(initialArticle: article)),
        );
      },
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TokenLogo(url: articleFavicon(article), symbol: sourceName, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withOpacity(0.10),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.primary.withOpacity(0.16)),
                        ),
                        child: Text(
                          sourceName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.primary, fontSize: 10.5, fontWeight: FontWeight.w900),
                        ),
                      ),
                      const SizedBox(width: 7),
                      if (timeAgo.isNotEmpty)
                        Flexible(
                          child: Text(
                            timeAgo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: dashboardMutedTextColor(), fontSize: 11, fontWeight: FontWeight.w800),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    safeString(article['title'], 'Untitled crypto update'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: dashboardTextColor(), fontSize: 14.5, fontWeight: FontWeight.w900, height: 1.25),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(color: color.withOpacity(0.13), borderRadius: BorderRadius.circular(999)),
              child: Text(
                sentiment[0].toUpperCase() + sentiment.substring(1),
                style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TopUnlocksTodayStrip extends StatelessWidget {
  final List<Map<String, dynamic>> rows;
  final ValueChanged<Map<String, dynamic>>? onTokenTap;

  const TopUnlocksTodayStrip({super.key, required this.rows, this.onTokenTap});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Top Unlocks Today', style: TextStyle(color: dashboardTextColor(), fontSize: 17, fontWeight: FontWeight.w900)),
          const SizedBox(height: 9),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, i) {
                final row = rows[i];
                final symbol = safeString(row['symbol']).toUpperCase();
                final type = unlockTypeLabel(row);
                final color = unlockTypeColor(type);
                final value = safeNum(pickFirstValue([row['usd_value'], row['total_usd'], row['unlock_value']]));
                final valueFmt = safeString(pickFirstValue([row['usd_value_fmt'], row['total_usd_fmt'], row['unlock_value_fmt']]), value > 0 ? formatMoney(value) : '—');

                return InkWell(
                  onTap: onTokenTap == null ? null : () => onTokenTap!(row),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: 156,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: dashboardCardColor(),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: dashboardBorderColor()),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                      Row(
                        children: [
                          TokenLogo(url: safeString(row['logo_url'], safeString(row['logo'], safeString(row['image']))), symbol: symbol, size: 34),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: color.withOpacity(0.13), borderRadius: BorderRadius.circular(999)),
                            child: Text(type, style: TextStyle(color: color, fontSize: 10.5, fontWeight: FontWeight.w900)),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Text(symbol.isEmpty ? safeString(row['name'], 'Token') : symbol, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: dashboardTextColor(), fontSize: 18, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 3),
                      Text(valueFmt, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.unlocked, fontSize: 15, fontWeight: FontWeight.w900)),
                    ],
                  ),
                ),
              );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class DashboardAlertsSheet extends StatefulWidget {
  final DashboardController controller;

  const DashboardAlertsSheet({super.key, required this.controller});

  @override
  State<DashboardAlertsSheet> createState() => _DashboardAlertsSheetState();
}

class _DashboardAlertsSheetState extends State<DashboardAlertsSheet> {
  final TextEditingController thresholdController = TextEditingController();
  String kind = 'price';
  Map<String, dynamic>? selectedToken;

  @override
  void dispose() {
    thresholdController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = appIsDarkMode();
    final bg = dark ? const Color(0xFF111217) : Colors.white;
    final tokens = widget.controller.tokens.take(100).toList();

    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
          padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + MediaQuery.of(context).viewInsets.bottom),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: SingleChildScrollView(
            child: Column(
              children: [
                Container(width: 42, height: 5, decoration: BoxDecoration(color: dashboardBorderColor(), borderRadius: BorderRadius.circular(999))),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.notifications_none_rounded, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Text('Alert Rules', style: TextStyle(color: dashboardTextColor(), fontSize: 21, fontWeight: FontWeight.w900)),
                    const Spacer(),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xFF181A21) : AppColors.background,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: dashboardBorderColor()),
                  ),
                  child: Column(
                    children: [
                      DropdownButtonFormField<String>(
                        value: selectedToken == null ? null : _tokenDropdownValue(selectedToken!),
                        decoration: const InputDecoration(labelText: 'Token', border: OutlineInputBorder()),
                        items: [
                          for (final token in tokens)
                            DropdownMenuItem(
                              value: _tokenDropdownValue(token),
                              child: Text('${tokenSymbolFrom(token)} · ${safeString(token['name'], tokenIdentifier(token))}', overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) {
                          final token = tokens.firstWhere((e) => _tokenDropdownValue(e) == v, orElse: () => <String, dynamic>{});
                          setState(() => selectedToken = token.isEmpty ? null : token);
                        },
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: kind,
                        decoration: const InputDecoration(labelText: 'Alert type', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'price', child: Text('Price threshold')),
                          DropdownMenuItem(value: 'unlock', child: Text('Unlock value threshold')),
                        ],
                        onChanged: (v) => setState(() => kind = v ?? 'price'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: thresholdController,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: kind == 'price' ? 'Price threshold USD' : 'Unlock value threshold USD',
                          border: const OutlineInputBorder(),
                          prefixText: r'$',
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () async {
                            final token = selectedToken;
                            final threshold = safeNum(thresholdController.text);
                            if (token == null || threshold <= 0) return;
                            await widget.controller.addAlert(
                              symbol: tokenSymbolFrom(token),
                              tokenId: tokenIdentifier(token),
                              kind: kind,
                              threshold: threshold,
                            );
                            thresholdController.clear();
                          },
                          icon: const Icon(Icons.add_alert_rounded),
                          label: const Text('Add alert'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.controller.alerts.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(18),
                    child: Text('No saved alerts yet.', style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w800)),
                  )
                else
                  Column(
                    children: [
                      for (final alert in widget.controller.alerts)
                        Container(
                          margin: const EdgeInsets.only(bottom: 9),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(
                            color: dark ? const Color(0xFF181A21) : AppColors.background,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: dashboardBorderColor()),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${alert.symbol} · ${alert.kind == 'price' ? 'Price' : 'Unlock'} ≥ ${formatMoney(alert.threshold)}',
                                  style: TextStyle(color: dashboardTextColor(), fontWeight: FontWeight.w900),
                                ),
                              ),
                              IconButton(
                                onPressed: () => widget.controller.deleteAlert(alert.id),
                                icon: const Icon(Icons.delete_outline_rounded, color: AppColors.red),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _tokenDropdownValue(Map<String, dynamic> token) {
    final id = tokenIdentifier(token);
    final symbol = tokenSymbolFrom(token);
    return '$id|$symbol';
  }
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with AutomaticKeepAliveClientMixin {
  final DashboardController controller = DashboardController.instance;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    controller.scrollController.addListener(controller.onScrollNearBottom);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.ensureLoaded();
    });
  }

  @override
  void dispose() {
    controller.scrollController.removeListener(controller.onScrollNearBottom);
    super.dispose();
  }

  void _openAlerts() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DashboardAlertsSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return AnimatedBuilder(
      animation: Listenable.merge([controller, AppThemeController.instance]),
      builder: (context, _) {
        final visible = controller.visibleTokens;
        final dark = appIsDarkMode();

        if (controller.loading && controller.tokens.isEmpty) {
          return Scaffold(
            backgroundColor: dashboardBackgroundColor(),
            body: const LoadingState(message: 'Loading first 10 coins...'),
          );
        }

        if (controller.error.isNotEmpty && controller.tokens.isEmpty) {
          return Scaffold(
            backgroundColor: dashboardBackgroundColor(),
            body: ErrorState(
              title: 'Backend connection failed',
              message: controller.error,
              onRetry: () => controller.loadInitial(force: true),
            ),
          );
        }

        return Scaffold(
          backgroundColor: dashboardBackgroundColor(),
          body: RefreshIndicator(
            onRefresh: controller.refresh,
            color: AppColors.primary,
            backgroundColor: dark ? const Color(0xFF1B1C22) : Colors.white,
            child: CustomScrollView(
              controller: controller.scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: DashboardTopBarDark(
                    refreshing: controller.refreshing,
                    onRefresh: controller.refreshing ? null : controller.refresh,
                    onAlerts: _openAlerts,
                    onThemeToggle: AppThemeController.instance.toggle,
                    isDarkMode: dark,
                  ),
                ),
                SliverToBoxAdapter(
                  child: DashboardMarketStripDark(
                    tokens: controller.tokens,
                    loadedCount: controller.tokens.length,
                    totalCount: DashboardController.expectedTokenTotal,
                  ),
                ),
                if (controller.tokens.isNotEmpty)
                  SliverToBoxAdapter(
                    child: DashboardPriceCardsDark(tokens: controller.tokens.take(4).toList()),
                  ),
                SliverToBoxAdapter(
                  child: FearGreedWidget(
                    data: controller.fearGreed,
                    loading: controller.fearGreedLoading,
                    updatedAt: controller.fearGreedFetchedAt,
                  ),
                ),
                SliverToBoxAdapter(
                  child: CryptoNewsFeed(
                    articles: controller.news,
                    loading: controller.newsLoading,
                    selectedCategory: controller.selectedNewsCategory,
                    visibleCount: controller.visibleNewsCount,
                    updatedAt: controller.newsFetchedAt,
                    onCategoryChanged: (category) => controller.loadNews(category: category),
                    onLoadMore: controller.loadMoreNews,
                  ),
                ),
                if (controller.topToday.isNotEmpty)
                  SliverToBoxAdapter(
                    child: TopUnlocksTodayStrip(
                      rows: controller.topToday,
                      onTokenTap: (row) => openTokenDetail(context, row),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: DashboardSearchDark(
                    controller: controller.searchController,
                    resultCount: visible.length,
                    searching: controller.searching,
                  ),
                ),
                SliverToBoxAdapter(
                  child: DashboardMarketToolbarDark(
                    loadedCount: controller.tokens.length,
                    totalCount: DashboardController.expectedTokenTotal,
                    selectedSort: controller.sort,
                    onSortTap: controller.setSort,
                  ),
                ),
                const SliverToBoxAdapter(child: DashboardTableHeaderDark()),
                if (visible.isEmpty && controller.loadingMoreTokens)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(22),
                      child: LoadingState(message: 'Loading first 10 coins...', compact: true),
                    ),
                  )
                else if (visible.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(22),
                      child: EmptyState(message: 'No tokens found.'),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          final token = visible[i];
                          return RepaintBoundary(
                            child: DashboardTokenRowDark(
                              token: token,
                              rankFallback: i + 1,
                              onTap: () => openTokenDetail(context, token),
                            ),
                          );
                        },
                        childCount: visible.length,
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 34),
                    child: controller.loadingMoreTokens && visible.isNotEmpty && !controller.isSearchingActive
                        ? Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: dark ? Colors.white : AppColors.primary,
                              ),
                            ),
                          )
                        : const SizedBox(height: 18),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

void openTokenDetail(BuildContext context, Map<String, dynamic> token) {
  final id = tokenIdentifier(token);
  if (id.isEmpty) return;
  Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) => TokenDetailPage(identifier: id, initialToken: token),
      transitionsBuilder: (_, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class AppHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;

  const AppHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [AppColors.headerDark, AppColors.headerMid, AppColors.primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withOpacity(0.28),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withOpacity(0.22)),
            ),
            child: const Icon(Icons.lock_clock_rounded, color: Colors.white, size: 31),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 7),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xDDEDF0FF), fontSize: 13.5, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}


class DashboardTopBarDark extends StatelessWidget {
  final bool refreshing;
  final VoidCallback? onRefresh;
  final VoidCallback onAlerts;
  final VoidCallback onThemeToggle;
  final bool isDarkMode;

  const DashboardTopBarDark({
    super.key,
    required this.refreshing,
    required this.onRefresh,
    required this.onAlerts,
    required this.onThemeToggle,
    required this.isDarkMode,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = dashboardTextColor();
    final muted = dashboardMutedTextColor();

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: dashboardCardColor(),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: dashboardBorderColor()),
              ),
              child: Center(child: Text('TU', style: TextStyle(color: textColor, fontWeight: FontWeight.w900, fontSize: 12))),
            ),
            const Spacer(),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF11A8FF), Color(0xFF6D5EF6)]),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Center(child: Text('U', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18))),
            ),
            const SizedBox(width: 10),
            Text(
              'Token Unlocks',
              style: TextStyle(color: textColor, fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: -0.5),
            ),
            const Spacer(),
            TextButton(
              onPressed: onAlerts,
              child: Text('Alerts', style: TextStyle(color: textColor, fontWeight: FontWeight.w900)),
            ),
            TextButton(
              onPressed: onThemeToggle,
              child: Text(isDarkMode ? 'Light' : 'Dark', style: TextStyle(color: muted, fontWeight: FontWeight.w900)),
            ),
            TextButton(
              onPressed: onRefresh,
              child: Text(refreshing ? 'Refreshing' : 'Refresh', style: TextStyle(color: textColor, fontWeight: FontWeight.w900)),
            ),
          ],
        ),
      ),
    );
  }
}


class DashboardMarketStripDark extends StatelessWidget {
  final List<Map<String, dynamic>> tokens;
  final int loadedCount;
  final int totalCount;

  const DashboardMarketStripDark({
    super.key,
    required this.tokens,
    required this.loadedCount,
    required this.totalCount,
  });

  double get _loadedMarketCap => tokens.fold<double>(0, (sum, t) => sum + safeNum(t['market_cap_raw'] ?? t['market_cap']));
  double get _loadedVolume => tokens.fold<double>(0, (sum, t) => sum + safeNum(t['volume_24h_raw'] ?? t['volume_24h']));

  @override
  Widget build(BuildContext context) {
    final cap = _loadedMarketCap;
    final vol = _loadedVolume;
    final positive = tokens.where((t) => safeNum(t['change_24h']) >= 0).length;
    final breadth = tokens.isEmpty ? 0.0 : positive / tokens.length * 100;

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: BoxDecoration(
        color: dashboardCardColor(),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: dashboardBorderColor()),
      ),
      child: Row(
        children: [
          Expanded(child: _DarkMetric(label: 'Top List', value: '$totalCount', sub: '$loadedCount loaded', positive: true)),
          Expanded(child: _DarkMetric(label: 'Loaded Cap', value: cap > 0 ? formatMoney(cap) : 'Ready', sub: 'fast cache', positive: true)),
          Expanded(child: _DarkMetric(label: '24h Vol', value: vol > 0 ? formatMoney(vol) : 'Cache', sub: 'prices only', positive: true)),
          Expanded(child: _DarkMetric(label: 'Breadth', value: '${breadth.toStringAsFixed(0)}%', sub: 'green coins', positive: breadth >= 50)),
        ],
      ),
    );
  }
}


class _DarkMetric extends StatelessWidget {
  final String label;
  final String value;
  final String sub;
  final bool positive;

  const _DarkMetric({required this.label, required this.value, required this.sub, required this.positive});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: dashboardMutedTextColor(), fontSize: 12, fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: dashboardTextColor(), fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 4),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: positive ? AppColors.unlocked : AppColors.red, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}


class DashboardPriceCardsDark extends StatelessWidget {
  final List<Map<String, dynamic>> tokens;

  const DashboardPriceCardsDark({super.key, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: LayoutBuilder(
        builder: (context, c) {
          final twoColumns = c.maxWidth >= 420;
          if (!twoColumns) {
            return Column(
              children: [
                for (final token in tokens) ...[
                  _DarkPriceTile(token: token),
                  const SizedBox(height: 8),
                ],
              ],
            );
          }
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final token in tokens)
                SizedBox(
                  width: (c.maxWidth - 8) / 2,
                  child: _DarkPriceTile(token: token),
                ),
            ],
          );
        },
      ),
    );
  }
}


class _DarkPriceTile extends StatelessWidget {
  final Map<String, dynamic> token;

  const _DarkPriceTile({required this.token});

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final price = coinPriceValue(token);
    final change = coinChange24hValue(token);
    final positive = change >= 0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: dashboardSoftCardColor(),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: dashboardBorderColor()),
      ),
      child: Row(
        children: [
          TokenLogo(url: safeString(token['logo'], safeString(token['image'])), symbol: symbol, size: 31),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              safeNum(price) > 0 ? formatPrice(price) : symbol,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: dashboardTextColor(), fontSize: 18, fontWeight: FontWeight.w900),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: positive ? AppColors.unlocked.withOpacity(0.13) : AppColors.red.withOpacity(0.13),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${change.toStringAsFixed(2)}%',
              style: TextStyle(color: positive ? AppColors.unlocked : AppColors.red, fontSize: 13, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}


class DashboardSearchDark extends StatelessWidget {
  final TextEditingController controller;
  final int resultCount;
  final bool searching;

  const DashboardSearchDark({
    super.key,
    required this.controller,
    required this.resultCount,
    this.searching = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: TextField(
        controller: controller,
        style: TextStyle(color: dashboardTextColor(), fontWeight: FontWeight.w800),
        cursorColor: AppColors.primary,
        decoration: InputDecoration(
          hintText: 'Search BTC, ETH, SOL...',
          hintStyle: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w700),
          prefixText: 'Search  ',
          prefixStyle: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w900),
          suffixIcon: searching
              ? const Padding(
                  padding: EdgeInsets.all(13),
                  child: SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : controller.text.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(right: 13),
                      child: Center(
                        widthFactor: 1,
                        child: Text('$resultCount', style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w900)),
                      ),
                    )
                  : TextButton(
                      onPressed: controller.clear,
                      child: Text('Clear', style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w900)),
                    ),
          filled: true,
          fillColor: dashboardFieldColor(),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(17), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(17), borderSide: BorderSide(color: dashboardBorderColor())),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(17), borderSide: const BorderSide(color: AppColors.primary, width: 1.4)),
        ),
      ),
    );
  }
}


class DashboardMarketToolbarDark extends StatelessWidget {
  final int loadedCount;
  final int totalCount;
  final String selectedSort;
  final ValueChanged<String> onSortTap;

  const DashboardMarketToolbarDark({
    super.key,
    required this.loadedCount,
    required this.totalCount,
    required this.selectedSort,
    required this.onSortTap,
  });

  @override
  Widget build(BuildContext context) {
    const sorts = ['rank', 'price', 'change_24h', 'unlock_value', 'next_unlock', 'pct_unlocking'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final s in sorts) ...[
                  _DarkToolbarChip(
                    label: sortChipLabel(s),
                    active: selectedSort == s,
                    onTap: () => onSortTap(s),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Text(
                '$loadedCount/$totalCount coins loaded',
                style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w900, fontSize: 12.5),
              ),
              const Spacer(),
              Text('Top 1000 only', style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w800, fontSize: 12)),
            ],
          ),
        ],
      ),
    );
  }
}


class _DarkToolbarChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _DarkToolbarChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = active ? AppColors.primary : dashboardCardColor();
    final fg = active ? Colors.white : dashboardTextColor();
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: active ? AppColors.primary : dashboardBorderColor()),
        ),
        child: Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 13.5)),
      ),
    );
  }
}



class DashboardTableHeaderDark extends StatelessWidget {
  const DashboardTableHeaderDark({super.key});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w900);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
      child: Row(
        children: [
          SizedBox(width: 30, child: Text('#', style: style)),
          Expanded(flex: 42, child: Text('Asset / M.Cap', style: style)),
          Expanded(flex: 28, child: Text('Price', textAlign: TextAlign.right, style: style)),
          Expanded(flex: 24, child: Text('24h %', textAlign: TextAlign.right, style: style)),
        ],
      ),
    );
  }
}


class DashboardTokenRowDark extends StatelessWidget {
  final Map<String, dynamic> token;
  final int rankFallback;
  final VoidCallback onTap;

  const DashboardTokenRowDark({super.key, required this.token, required this.rankFallback, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final name = safeString(token['name'], symbol.isEmpty ? 'Unknown' : symbol);
    final rank = coinRankValue(token, rankFallback);
    final price = coinPriceValue(token);
    final change = coinChange24hValue(token);
    final marketCap = token['market_cap_raw'] ?? token['market_cap'];
    final positive = change >= 0;
    final hasUnlock = coinHasUpcomingUnlock(token);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: hasUnlock ? AppColors.unlocked.withOpacity(appIsDarkMode() ? 0.045 : 0.055) : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: hasUnlock
              ? const Border(left: BorderSide(color: Color(0xFF2ED573), width: 3))
              : null,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Text('$rank', style: TextStyle(color: dashboardMutedTextColor(), fontSize: 13.5, fontWeight: FontWeight.w900)),
            ),
            Expanded(
              flex: 42,
              child: Row(
                children: [
                  TokenLogo(
                    url: safeString(token['logo'], safeString(token['image'])),
                    symbol: symbol,
                    size: 40,
                    heroTag: 'token-${tokenIdentifier(token)}',
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          symbol.isNotEmpty ? symbol : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: dashboardTextColor(), fontSize: 17, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          hasUnlock ? 'Next unlock ${coinUnlockUsdFmt(token)}' : (safeNum(marketCap) > 0 ? formatMoney(marketCap) : name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: hasUnlock ? AppColors.unlocked : dashboardMutedTextColor(), fontSize: 13.5, fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 28,
              child: Text(
                price > 0 ? formatPrice(price) : '—',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: dashboardTextColor(), fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            Expanded(
              flex: 24,
              child: Text(
                '${change.toStringAsFixed(2)}%',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: positive ? AppColors.unlocked : AppColors.red, fontSize: 15.5, fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class FastDashboardNotice extends StatelessWidget {
  final int loadedCount;
  final int totalCount;

  const FastDashboardNotice({
    super.key,
    required this.loadedCount,
    required this.totalCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dashboardCardColor(),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: dashboardBorderColor()),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.flash_on_rounded, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Fast market view',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: dashboardTextColor()),
                ),
                const SizedBox(height: 2),
                Text(
                  'Showing lightweight price cards. Unlock data loads in Calendar or token detail.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.greyText, fontSize: 12.2, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$loadedCount/$totalCount',
            style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

class DashboardStatsGrid extends StatelessWidget {
  final Map<String, dynamic> dashboard;
  final int tokenCount;
  final int knownTokenTotal;
  final int expectedTokenTotal;
  final bool unlockWindowsLoading;
  final bool tokenTotalLoading;

  const DashboardStatsGrid({
    super.key,
    required this.dashboard,
    required this.tokenCount,
    required this.knownTokenTotal,
    required this.expectedTokenTotal,
    required this.unlockWindowsLoading,
    required this.tokenTotalLoading,
  });

  @override
  Widget build(BuildContext context) {
    final backendCount = safeNum(dashboard['tokens_count']).toInt();
    final displayTokenCount = math.max(backendCount, math.max(knownTokenTotal, tokenCount));
    final showTokenLoading = tokenTotalLoading && displayTokenCount < expectedTokenTotal;

    final todayCount = safeNum(dashboard['today_unlock_count']).toInt() > 0
        ? safeNum(dashboard['today_unlock_count']).toInt()
        : asList(dashboard['top_today_unlocks']).length;
    final sevenCount = safeNum(dashboard['seven_day_unlock_count']).toInt() > 0
        ? safeNum(dashboard['seven_day_unlock_count']).toInt()
        : asList(dashboard['top_7d_unlocks']).length;
    final thirtyCount = safeNum(dashboard['thirty_day_unlock_count']).toInt() > 0
        ? safeNum(dashboard['thirty_day_unlock_count']).toInt()
        : asList(dashboard['top_30d_unlocks']).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: LayoutBuilder(
        builder: (context, c) {
          final columns = c.maxWidth >= 1150
              ? 5
              : c.maxWidth >= 760
                  ? 3
                  : 2;

          return GridView.count(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: c.maxWidth >= 760 ? 2.25 : 1.55,
            children: [
              StatCard(
                title: 'Top Tokens',
                value: '${displayTokenCount > 0 ? displayTokenCount : expectedTokenTotal}',
                icon: Icons.apps_rounded,
                color: AppColors.primary,
                loading: showTokenLoading,
              ),
              StatCard(
                title: 'Today Unlock Coins',
                value: '$todayCount',
                icon: Icons.today_rounded,
                color: AppColors.unclassified,
                loading: unlockWindowsLoading,
              ),
              StatCard(
                title: '7D Unlock Coins',
                value: '$sevenCount',
                icon: Icons.date_range_rounded,
                color: AppColors.info,
                loading: unlockWindowsLoading,
              ),
              StatCard(
                title: '30D Unlock Coins',
                value: '$thirtyCount',
                icon: Icons.calendar_month_rounded,
                color: AppColors.locked,
                loading: unlockWindowsLoading,
              ),
              StatCard(
                title: 'Future Unlock Value',
                value: safeString(dashboard['total_future_unlock_value_fmt'], '\$0.00'),
                icon: Icons.lock_open_rounded,
                color: AppColors.unlocked,
                loading: unlockWindowsLoading,
              ),
            ],
          );
        },
      ),
    );
  }
}

class TopUnlockSections extends StatelessWidget {
  final Map<String, dynamic> dashboard;
  final bool loading;

  const TopUnlockSections({super.key, required this.dashboard, this.loading = false});

  @override
  Widget build(BuildContext context) {
    final today = asList(dashboard['top_today_unlocks']);
    final seven = asList(dashboard['top_7d_unlocks']);
    final thirty = asList(dashboard['top_30d_unlocks']);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 1000;

          final children = [
            TopUnlockCard(title: 'Top Today Unlocks', events: today, icon: Icons.today_rounded, color: AppColors.unclassified, loading: loading),
            TopUnlockCard(title: 'Top 7D Unlocks', events: seven, icon: Icons.date_range_rounded, color: AppColors.info, loading: loading),
            TopUnlockCard(title: 'Top 30D Unlocks', events: thirty, icon: Icons.calendar_month_rounded, color: AppColors.locked, loading: loading),
          ];

          if (!wide) {
            return Column(
              children: [
                for (int i = 0; i < children.length; i++) ...[
                  children[i],
                  if (i != children.length - 1) const SizedBox(height: 12),
                ],
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: children[0]),
              const SizedBox(width: 12),
              Expanded(child: children[1]),
              const SizedBox(width: 12),
              Expanded(child: children[2]),
            ],
          );
        },
      ),
    );
  }
}

class TopUnlockCard extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> events;
  final IconData icon;
  final Color color;
  final bool loading;

  const TopUnlockCard({
    super.key,
    required this.title,
    required this.events,
    required this.icon,
    required this.color,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(15)),
                child: _PulseIcon(icon: icon, color: color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(color: dashboardTextColor(), fontWeight: FontWeight.w900, fontSize: 17),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (loading)
            const Column(
              children: [
                _SkeletonBox(height: 28),
                SizedBox(height: 8),
                _SkeletonBox(height: 28),
                SizedBox(height: 8),
                _SkeletonBox(height: 28),
                SizedBox(height: 8),
                _SkeletonBox(height: 28),
              ],
            )
          else if (events.isEmpty)
            const Text('No unlocks available.', style: TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700))
          else
            Column(
              children: [
                for (final e in events.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: MiniEventRow(event: e),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class MiniEventRow extends StatelessWidget {
  final Map<String, dynamic> event;

  const MiniEventRow({super.key, required this.event});

  @override
  Widget build(BuildContext context) {
    final token = asMap(event['token']);
    final symbol = safeString(tokenSymbolFrom(token), safeString(event['symbol'], safeString(event['ticker']))).toUpperCase();
    final name = safeString(token['name'], safeString(event['name'], safeString(event['token_name'], symbol)));
    final eventToken = <String, dynamic>{
      ...token,
      ...event,
      'id': safeString(event['coin_id'], safeString(event['coingecko_id'], safeString(event['token_id'], safeString(token['id'], symbol.toLowerCase())))),
      'identifier': safeString(event['coingecko_id'], safeString(event['coin_id'], safeString(event['token_id'], safeString(token['coingecko_id'], symbol.toLowerCase())))),
      'coingecko_id': safeString(event['coingecko_id'], safeString(token['coingecko_id'], safeString(event['coin_id']))),
      'symbol': symbol,
      'name': name,
      'logo': safeString(event['logo'], safeString(event['logo_url'], safeString(token['logo'], safeString(token['image'])))),
      'image': safeString(event['image'], safeString(event['logo_url'], safeString(token['image'], safeString(token['logo'])))),
    };

    return InkWell(
      onTap: () => openTokenDetail(context, eventToken),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: dashboardSoftCardColor(),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: dashboardBorderColor()),
        ),
        child: Row(
          children: [
            TokenLogo(url: safeString(eventToken['logo'], safeString(eventToken['image'])), symbol: symbol, size: 30),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: dashboardTextColor(), fontWeight: FontWeight.w900, fontSize: 12.8),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatDate(event['date'])} • ${safeString(event['total_tokens_fmt'], formatTokens(eventTokensValue(event), symbol))}',
                    maxLines: 2,
                    overflow: TextOverflow.visible,
                    style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700, fontSize: 11.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(eventUsdFmt(event), style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.w900, fontSize: 12.5)),
                const SizedBox(height: 2),
                const Icon(Icons.chevron_right_rounded, color: AppColors.greyText, size: 18),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class TokenSearchAndFilters extends StatelessWidget {
  final TextEditingController controller;
  final String selectedFilter;
  final int resultCount;
  final ValueChanged<String> onFilterChanged;

  const TokenSearchAndFilters({
    super.key,
    required this.controller,
    required this.selectedFilter,
    required this.resultCount,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final filters = const [
      ['all', 'Top 1000'],
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: Column(
        children: [
          TextField(
            controller: controller,
            decoration: InputDecoration(
              hintText: 'Search top 1000 tokens...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: controller.clear,
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: AppColors.background,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final f in filters)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: selectedFilter == f[0],
                            label: Text(f[1]),
                            onSelected: (_) => onFilterChanged(f[0]),
                            selectedColor: AppColors.primary.withOpacity(0.14),
                            checkmarkColor: AppColors.primary,
                            side: BorderSide(color: selectedFilter == f[0] ? AppColors.primary.withOpacity(0.35) : AppColors.border),
                            labelStyle: TextStyle(
                              color: selectedFilter == f[0] ? AppColors.primary : dashboardTextColor(),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text('$resultCount shown', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );
  }
}

class TokenListCard extends StatelessWidget {
  final Map<String, dynamic> token;
  final VoidCallback onTap;
  final int animationDelayMs;

  const TokenListCard({
    super.key,
    required this.token,
    required this.onTap,
    this.animationDelayMs = 0,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final name = safeString(token['name'], symbol.isEmpty ? 'Unknown Token' : symbol);
    final rank = safeNum(token['rank']).toInt();
    final price = coinPriceValue(token);
    final change = coinChange24hValue(token);
    final marketCap = token['market_cap_raw'] ?? token['market_cap'];

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: appCardDecoration(radius: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TokenLogo(
                  url: safeString(token['logo'], safeString(token['image'])),
                  symbol: symbol,
                  size: 44,
                  heroTag: 'token-${tokenIdentifier(token)}',
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              symbol,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (rank > 0) ...[
                            const SizedBox(width: 8),
                            Text('#$rank', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                ChangePill(change: change),
              ],
            ),
            const Spacer(),
            safeNum(price) > 0
                ? _PriceFlashText(
                    value: price,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: dashboardTextColor()),
                  )
                : Text(
                    'Price unavailable',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: dashboardTextColor()),
                  ),
            const SizedBox(height: 5),
            Text(
              safeNum(marketCap) > 0 ? 'Market cap ${formatMoney(marketCap)}' : 'Tap for unlock details',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class TokenDetailPage extends StatefulWidget {
  final String identifier;
  final Map<String, dynamic> initialToken;

  const TokenDetailPage({
    super.key,
    required this.identifier,
    this.initialToken = const {},
  });

  @override
  State<TokenDetailPage> createState() => _TokenDetailPageState();
}

class _TokenDetailPageState extends State<TokenDetailPage> {
  bool loading = true;
  bool refreshing = false;
  bool chartLoading = false;
  bool eventsLoading = false;
  String error = '';

  String selectedChartRange = '7d';
  String selectedEventFilter = 'future';

  static const int eventsPageSize = 10;
  int futurePage = 1;
  int pastPage = 0;
  bool futureHasMore = true;
  bool pastHasMore = true;
  bool futureLoadingMore = false;
  bool pastLoadingMore = false;
  bool pastLoaded = false;
  bool detailPriceRefreshBusy = false;
  Timer? detailPriceRefreshTimer;

  bool stage1Done = false;
  bool stage2Done = false;
  bool stage3Done = false;
  bool stage4Done = false;
  bool stage5Done = false;

  Map<String, dynamic> detail = {};
  Map<String, dynamic> allocationsData = {};
  Map<String, dynamic> chartData = {};
  Map<String, List<Map<String, dynamic>>> eventsByFilter = {
    'today': [],
    '7d': [],
    '30d': [],
    'future': [],
    'past': [],
    'all': [],
  };

  @override
  void initState() {
    super.initState();
    loadDetail();
    detailPriceRefreshTimer = Timer.periodic(const Duration(minutes: 5), (_) => refreshDetailPriceQuietly());
  }

  @override
  void dispose() {
    detailPriceRefreshTimer?.cancel();
    super.dispose();
  }

  String get encodedId => Uri.encodeComponent(widget.identifier);

  Map<String, dynamic> get token {
    final t = asMap(detail['token']);
    if (t.isNotEmpty) return {...widget.initialToken, ...t};
    return widget.initialToken;
  }

  String get symbol => tokenSymbolFrom(token);

  Map<String, dynamic> get liveMarketData {
    final live = asMap(detail['live_market_data']);
    if (live.isNotEmpty) return live;
    final market = asMap(detail['market_data']);
    if (market.isNotEmpty) return market;
    return token;
  }

  Map<String, dynamic> get supplyStatus {
    final s = asMap(detail['supply_status']);
    if (s.isNotEmpty) return s;
    final a = asMap(allocationsData['supply_status']);
    if (a.isNotEmpty) return a;
    return asMap(detail['global_metrics']);
  }


  Map<String, dynamic> get tgeData {
    final base = <String, dynamic>{};

    for (final source in [
      asMap(detail['tge']),
      asMap(detail['tge_info']),
      asMap(detail['tge_section']),
      asMap(token['tge']),
      asMap(allocationsData['tge']),
      asMap(allocationsData['tge_info']),
      asMap(asMap(detail['raw_master_data'])['tge']),
      asMap(asMap(asMap(detail['app_views'])['detail'])['tge']),
    ]) {
      if (source.isNotEmpty && source['_error'] == null) base.addAll(source);
    }

    // New backend sends app-ready TGE fields. Prefer these over event fallback so
    // TGE price/value comes from manual/master data, not the current live price.
    final hasBackendTge = base['available'] == true ||
        pickFirstValue([
          base['date'],
          base['date_formatted'],
          base['tge_date'],
          base['launch_date'],
          base['genesis_date'],
          base['tge_total_unlocked'],
          base['tge_total_unlocked_fmt'],
          base['tge_price_used'],
          base['tge_price_used_fmt'],
          base['tge_total_usd'],
          base['tge_total_usd_fmt'],
          base['allocation_rows'],
        ]) != null;

    if (hasBackendTge) {
      base.putIfAbsent('tokens_unlocked_at_tge', () => base['tge_total_unlocked']);
      base.putIfAbsent('tokens_unlocked_at_tge_fmt', () => base['tge_total_unlocked_fmt']);
      base.putIfAbsent('tge_unlocked_pct', () => base['tge_total_unlocked_pct_of_supply']);
      base.putIfAbsent('tge_unlock_usd', () => base['tge_total_usd']);
      base.putIfAbsent('tge_unlock_usd_fmt', () => base['tge_total_usd_fmt']);
      base.putIfAbsent('price_at_tge', () => base['tge_price_used']);
      base.putIfAbsent('price_at_tge_fmt', () => base['tge_price_used_fmt']);
      base.putIfAbsent('allocations', () => base['allocation_rows']);
      base.putIfAbsent('notes', () => base['source_note']);
      return base;
    }

    final possibleEvents = combineEventLists([
      asList(detail['past_events']),
      asList(detail['all_events']),
      asList(detail['events']),
      asList(asMap(detail['raw_master_data'])['past_events']),
      asList(asMap(detail['raw_master_data'])['all_events']),
      asList(allocationsData['past_events']),
      asList(allocationsData['all_events']),
      eventsByFilter['past'] ?? <Map<String, dynamic>>[],
      eventsByFilter['all'] ?? <Map<String, dynamic>>[],
      eventsByFilter['future'] ?? <Map<String, dynamic>>[],
      eventsByFilter['today'] ?? <Map<String, dynamic>>[],
    ]);

    Map<String, dynamic> tgeEvent = <String, dynamic>{};
    for (final e in possibleEvents) {
      final eventType = safeString(e['event_type']).toLowerCase();
      final title = safeString(e['title'], safeString(e['name'])).toLowerCase();
      if (e['is_tge'] == true || eventType == 'tge' || title.contains('token generation event') || title.contains('tge')) {
        tgeEvent = e;
        break;
      }
    }

    if (tgeEvent.isNotEmpty) {
      final out = <String, dynamic>{...base};
      final date = pickFirstValue([tgeEvent['date'], tgeEvent['tge_date'], token['tge_date'], detail['tge_date']]);
      final tokens = pickFirstValue([tgeEvent['total_tokens'], tgeEvent['tokens'], tgeEvent['amount'], tgeEvent['amount_tokens']]);
      final tokensFmt = pickFirstValue([tgeEvent['total_tokens_fmt'], tgeEvent['tokens_fmt'], tgeEvent['amount_fmt'], tgeEvent['amount_tokens_fmt']]);
      final pct = pickFirstValue([tgeEvent['supply_pct'], tgeEvent['tge_unlocked_pct'], tgeEvent['percentage_of_max_supply'], tgeEvent['pct']]);
      final pctFmt = pickFirstValue([tgeEvent['supply_pct_fmt'], tgeEvent['tge_unlocked_pct_fmt'], tgeEvent['percentage_of_max_supply_fmt'], tgeEvent['pct_fmt']]);
      final usd = pickFirstValue([tgeEvent['total_usd'], tgeEvent['unlock_day_dollar_value'], tgeEvent['usd_value']]);
      final usdFmt = pickFirstValue([tgeEvent['total_usd_fmt'], tgeEvent['unlock_day_dollar_value_fmt'], tgeEvent['usd_value_fmt']]);

      if (date != null) out['date'] = date;
      if (tokens != null) out['tokens_unlocked_at_tge'] = tokens;
      if (tokensFmt != null) {
        out['tokens_unlocked_at_tge_fmt'] = tokensFmt;
      } else if (tokens != null) {
        out['tokens_unlocked_at_tge_fmt'] = formatTokens(tokens, symbol);
      }
      if (pct != null) out['tge_unlocked_pct'] = pct;
      if (pctFmt != null) {
        out['tge_unlocked_pct_fmt'] = pctFmt;
      } else if (pct != null) {
        out['tge_unlocked_pct_fmt'] = formatPercent(pct);
      }
      if (usd != null) out['tge_unlock_usd'] = usd;
      if (usdFmt != null) {
        out['tge_unlock_usd_fmt'] = usdFmt;
      } else {
        out['tge_unlock_usd_fmt'] = eventUsdFmt(tgeEvent);
      }
      if (asList(tgeEvent['allocations']).isNotEmpty) out['allocations'] = asList(tgeEvent['allocations']);
      out.putIfAbsent('title', () => safeString(tgeEvent['title'], 'Token Generation Event'));
      out.putIfAbsent('source', () => 'TGE event from unlock timeline');
      out.putIfAbsent('notes', () => 'Initial unlock event found from past/all unlock events.');
      return out;
    }

    final date = pickFirstValue([base['date'], base['tge_date'], token['tge_date'], detail['tge_date']]);
    if (date != null) base['date'] = date;

    final amount = pickFirstValue([
      base['tokens_unlocked_at_tge'],
      base['tokens_at_tge'],
      base['tge_tokens'],
      base['tge_unlock_amount'],
      token['tge_unlock_amount'],
      token['tokens_unlocked_at_tge'],
      detail['tge_unlock_amount'],
      detail['tokens_unlocked_at_tge'],
    ]);
    if (amount != null) base['tokens_unlocked_at_tge'] = amount;

    final pct = pickFirstValue([
      base['tge_unlocked_pct'],
      base['tge_unlock_pct'],
      base['initial_unlock_pct'],
      token['tge_unlocked_pct'],
      token['tge_unlock_pct'],
      detail['tge_unlocked_pct'],
      detail['tge_unlock_pct'],
    ]);
    if (pct != null) base['tge_unlocked_pct'] = pct;

    return base;
  }

  List<Map<String, dynamic>> get allocations => asList(allocationsData['allocations']);

  List<Map<String, dynamic>> get pieBreakdown {
    final p = asList(detail['pie_chart_breakdown']);
    if (p.isNotEmpty) return p;
    return [
      {'label': 'Unlocked', 'value_pct': supplyStatus['unlocked_pct'], 'value_amt': supplyStatus['unlocked_total'], 'value_amt_fmt': supplyStatus['unlocked_total_fmt']},
      {'label': 'Locked', 'value_pct': supplyStatus['locked_pct'], 'value_amt': supplyStatus['locked_total'], 'value_amt_fmt': supplyStatus['locked_total_fmt']},
      {'label': 'Unclassified', 'value_pct': supplyStatus['unclassified_pct'], 'value_amt': supplyStatus['unclassified_total'], 'value_amt_fmt': supplyStatus['unclassified_total_fmt']},
    ];
  }

  Map<String, dynamic> _tokenFromHeader(Map<String, dynamic> data) {
    return <String, dynamic>{
      ...widget.initialToken,
      if (safeString(data['id']).isNotEmpty) 'id': data['id'],
      if (safeString(data['coingecko_id']).isNotEmpty) 'coingecko_id': data['coingecko_id'],
      if (safeString(data['symbol']).isNotEmpty) 'symbol': data['symbol'],
      if (safeString(data['name']).isNotEmpty) 'name': data['name'],
      if (safeString(data['logo']).isNotEmpty) 'logo': data['logo'],
      if (safeString(data['image']).isNotEmpty) 'image': data['image'],
      if (data['rank'] != null) 'rank': data['rank'],
    };
  }

  Future<void> loadDetail({bool force = false}) async {
    try {
      setState(() {
        loading = widget.initialToken.isEmpty;
        refreshing = force;
        error = '';
        selectedChartRange = '7d';
        selectedEventFilter = 'future';
        allocationsData = <String, dynamic>{};
        chartData = <String, dynamic>{};
        eventsByFilter = {
          'today': [],
          '7d': [],
          '30d': [],
          'future': [],
          'past': [],
          'all': [],
        };
        futurePage = 1;
        pastPage = 0;
        futureHasMore = true;
        pastHasMore = true;
        futureLoadingMore = false;
        pastLoadingMore = false;
        pastLoaded = false;
        stage1Done = false;
        stage2Done = false;
        stage3Done = false;
        stage4Done = false;
        stage5Done = false;
        if (widget.initialToken.isNotEmpty) {
          detail = {
            'token': widget.initialToken,
            'live_market_data': widget.initialToken,
            'market_data': widget.initialToken,
          };
        }
      });

      final header = await ApiService.getJsonCachedOrEmpty(
        '/tokens/$encodedId/header',
        ttl: const Duration(minutes: 3),
        force: force,
      ).timeout(const Duration(seconds: 8), onTimeout: () => {'_error': 'header timeout'});

      if (!mounted) return;

      if (header['_error'] != null && widget.initialToken.isEmpty) {
        setState(() {
          error = safeString(header['_error'], 'Token header could not be loaded.');
          loading = false;
          refreshing = false;
        });
        return;
      }

      final headerToken = _tokenFromHeader(header);
      setState(() {
        detail = {
          ...detail,
          'token': headerToken,
          'live_market_data': header['_error'] == null ? header : headerToken,
          'market_data': header['_error'] == null ? header : headerToken,
        };
        loading = false;
        refreshing = false;
        stage1Done = true;
      });

      Future.microtask(_loadStage2Chart);
    } catch (e) {
      if (!mounted) return;
      if (widget.initialToken.isNotEmpty) {
        setState(() {
          detail = {
            'token': widget.initialToken,
            'live_market_data': widget.initialToken,
            'market_data': widget.initialToken,
            '_warning': e.toString(),
          };
          loading = false;
          refreshing = false;
          stage1Done = true;
          error = '';
        });
        Future.microtask(_loadStage2Chart);
        return;
      }
      setState(() {
        error = e.toString();
        loading = false;
        refreshing = false;
      });
    }
  }

  Future<void> _loadStage2Chart() async {
    if (!mounted) return;
    setState(() => chartLoading = true);
    final data = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/chart?range=7d',
      ttl: const Duration(minutes: 5),
    );
    if (!mounted) return;
    setState(() {
      chartData = data;
      selectedChartRange = '7d';
      chartLoading = false;
      stage2Done = true;
    });
    Future.microtask(_loadStage3Supply);
  }

  Future<void> _loadStage3Supply() async {
    final data = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/supply',
      ttl: const Duration(minutes: 5),
    );
    if (!mounted) return;

    final incomingToken = asMap(data['token']);
    final mergedToken = incomingToken.isNotEmpty ? {...token, ...incomingToken} : token;
    setState(() {
      if (data['_error'] == null) {
        detail = {
          ...detail,
          ...data,
          'token': mergedToken,
          'live_market_data': asMap(data['live_market_data']).isNotEmpty ? data['live_market_data'] : liveMarketData,
          'market_data': asMap(data['market_data']).isNotEmpty ? data['market_data'] : asMap(detail['market_data']),
        };
      }
      stage3Done = true;
    });
    Future.microtask(_loadStage4Allocations);
  }

  Future<void> _loadStage4Allocations() async {
    final data = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/allocations',
      ttl: const Duration(minutes: 5),
    );
    if (!mounted) return;
    setState(() {
      if (data['_error'] == null) allocationsData = data;
      stage4Done = true;
    });
    Future.microtask(_loadStage5Events);
  }

  Future<void> _loadStage5Events() async {
    final todayRes = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/events?filter=today&page=1&limit=$eventsPageSize',
      ttl: const Duration(minutes: 3),
    );
    final futureRes = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/events?filter=future&page=1&limit=$eventsPageSize',
      ttl: const Duration(minutes: 3),
    );

    if (!mounted) return;
    final todayEvents = normalizeEventsFromEnvelope(todayRes);
    final futureEvents = normalizeEventsFromEnvelope(futureRes);
    final windowBase = combineEventLists([todayEvents, futureEvents]);

    setState(() {
      eventsByFilter['today'] = todayEvents;
      eventsByFilter['future'] = futureEvents;
      eventsByFilter['7d'] = eventsWithinDays(windowBase, 7);
      eventsByFilter['30d'] = eventsWithinDays(windowBase, 30);
      eventsByFilter['all'] = windowBase;
      futurePage = 1;
      futureHasMore = (futureRes['has_next'] == true) || futureEvents.length >= eventsPageSize;
      stage5Done = true;
    });
  }

  Future<void> refreshDetailPriceQuietly() async {
    if (detailPriceRefreshBusy) return;
    detailPriceRefreshBusy = true;
    try {
      // Cache-only refresh: backend updates prices; user devices only re-read cached header.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final header = await ApiService.getJsonCachedOrEmpty(
        '/tokens/$encodedId/header',
        ttl: Duration.zero,
        force: true,
      );
      if (!mounted || header['_error'] != null) return;
      final headerToken = _tokenFromHeader(header);
      setState(() {
        detail = {
          ...detail,
          'token': headerToken,
          'live_market_data': header,
          'market_data': header,
        };
      });

      // Refresh visible today/future unlock USD values because those use live price.
      if (stage5Done) {
        final todayRes = await ApiService.getJsonCachedOrEmpty(
          '/tokens/$encodedId/events?filter=today&page=1&limit=$eventsPageSize',
          ttl: const Duration(minutes: 2),
          force: false,
        );
        final futureRes = await ApiService.getJsonCachedOrEmpty(
          '/tokens/$encodedId/events?filter=future&page=1&limit=$eventsPageSize',
          ttl: const Duration(minutes: 2),
          force: false,
        );
        if (!mounted) return;
        final todayEvents = normalizeEventsFromEnvelope(todayRes);
        final futureEvents = normalizeEventsFromEnvelope(futureRes);
        setState(() {
          eventsByFilter['today'] = todayEvents;
          eventsByFilter['future'] = futureEvents;
          eventsByFilter['7d'] = eventsWithinDays(combineEventLists([todayEvents, futureEvents]), 7);
          eventsByFilter['30d'] = eventsWithinDays(combineEventLists([todayEvents, futureEvents]), 30);
          _rebuildAllEvents();
        });
      }
    } finally {
      detailPriceRefreshBusy = false;
    }
  }

  Future<void> refreshDetail() async {
    setState(() => refreshing = true);
    await loadDetail(force: true);
  }

  Future<void> loadChartRange(String range) async {
    if (range == selectedChartRange && chartData.isNotEmpty) return;

    setState(() {
      selectedChartRange = range;
      chartLoading = true;
    });

    final data = await ApiService.getJsonCachedOrEmpty('/tokens/$encodedId/chart?range=$range');

    if (!mounted) return;
    setState(() {
      chartData = data;
      chartLoading = false;
    });
  }

  void _rebuildAllEvents() {
    eventsByFilter['all'] = combineEventLists([
      eventsByFilter['today'] ?? <Map<String, dynamic>>[],
      eventsByFilter['7d'] ?? <Map<String, dynamic>>[],
      eventsByFilter['30d'] ?? <Map<String, dynamic>>[],
      eventsByFilter['future'] ?? <Map<String, dynamic>>[],
      eventsByFilter['past'] ?? <Map<String, dynamic>>[],
    ]);
  }

  Future<void> loadEventsFilter(String filter) async {
    setState(() => selectedEventFilter = filter);

    if (filter == 'past') {
      if (!pastLoaded && !pastLoadingMore) await loadPastEvents();
      return;
    }

    if (filter == 'all') {
      setState(_rebuildAllEvents);
      return;
    }

    if ((eventsByFilter[filter] ?? <Map<String, dynamic>>[]).isNotEmpty) return;

    setState(() => eventsLoading = true);

    if (filter == '7d' || filter == '30d') {
      final direct = await ApiService.getJsonCachedOrEmpty('/tokens/$encodedId/events?filter=$filter&page=1&limit=$eventsPageSize');
      var directEvents = normalizeEventsFromEnvelope(direct);
      if (directEvents.isEmpty) {
        final days = filter == '7d' ? 7 : 30;
        directEvents = eventsWithinDays(combineEventLists([
          eventsByFilter['today'] ?? <Map<String, dynamic>>[],
          eventsByFilter['future'] ?? <Map<String, dynamic>>[],
        ]), days);
      }
      if (!mounted) return;
      setState(() {
        eventsByFilter[filter] = directEvents;
        eventsLoading = false;
      });
      return;
    }

    final data = await ApiService.getJsonCachedOrEmpty('/tokens/$encodedId/events?filter=$filter&page=1&limit=$eventsPageSize');
    if (!mounted) return;
    setState(() {
      eventsByFilter[filter] = normalizeEventsFromEnvelope(data);
      eventsLoading = false;
      if (filter == 'future') {
        futurePage = 1;
        futureHasMore = (data['has_next'] == true) || (eventsByFilter[filter]?.length ?? 0) >= eventsPageSize;
      }
      _rebuildAllEvents();
    });
  }

  Future<void> loadMoreFuture() async {
    if (futureLoadingMore || !futureHasMore) return;
    setState(() => futureLoadingMore = true);
    final nextPage = futurePage + 1;
    final data = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/events?filter=future&page=$nextPage&limit=$eventsPageSize',
      ttl: const Duration(minutes: 3),
    );
    final newEvents = normalizeEventsFromEnvelope(data);
    if (!mounted) return;
    setState(() {
      eventsByFilter['future'] = [...(eventsByFilter['future'] ?? <Map<String, dynamic>>[]), ...newEvents];
      futurePage = nextPage;
      futureHasMore = (data['has_next'] == true) || newEvents.length >= eventsPageSize;
      futureLoadingMore = false;
      eventsByFilter['7d'] = eventsWithinDays(combineEventLists([eventsByFilter['today'] ?? [], eventsByFilter['future'] ?? []]), 7);
      eventsByFilter['30d'] = eventsWithinDays(combineEventLists([eventsByFilter['today'] ?? [], eventsByFilter['future'] ?? []]), 30);
      _rebuildAllEvents();
    });
  }

  Future<void> loadPastEvents() async {
    if (pastLoaded || pastLoadingMore) return;
    setState(() => pastLoadingMore = true);
    final data = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/events?filter=past&page=1&limit=$eventsPageSize',
      ttl: const Duration(minutes: 5),
    );
    final events = normalizeEventsFromEnvelope(data);
    if (!mounted) return;
    setState(() {
      eventsByFilter['past'] = events;
      pastLoaded = true;
      pastPage = 1;
      pastHasMore = (data['has_next'] == true) || events.length >= eventsPageSize;
      pastLoadingMore = false;
      _rebuildAllEvents();
    });
  }

  Future<void> loadMorePast() async {
    if (pastLoadingMore || !pastHasMore) return;
    setState(() => pastLoadingMore = true);
    final nextPage = pastPage + 1;
    final data = await ApiService.getJsonCachedOrEmpty(
      '/tokens/$encodedId/events?filter=past&page=$nextPage&limit=$eventsPageSize',
      ttl: const Duration(minutes: 5),
    );
    final newEvents = normalizeEventsFromEnvelope(data);
    if (!mounted) return;
    setState(() {
      eventsByFilter['past'] = [...(eventsByFilter['past'] ?? <Map<String, dynamic>>[]), ...newEvents];
      pastPage = nextPage;
      pastHasMore = (data['has_next'] == true) || newEvents.length >= eventsPageSize;
      pastLoadingMore = false;
      _rebuildAllEvents();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: LoadingState(message: 'Loading token detail...'));

    if (error.isNotEmpty && detail.isEmpty) {
      return Scaffold(
        body: ErrorState(
          title: 'Token not found or backend connection failed',
          message: error,
          onRetry: loadDetail,
        ),
      );
    }

    final unclassifiedInfo = asMap(detail['unclassified_info']);

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: refreshDetail,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: TokenHeaderCard(
                  token: token,
                  liveMarketData: liveMarketData,
                  refreshing: refreshing,
                  onBack: () => Navigator.of(context).maybePop(),
                  onRefresh: refreshDetail,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: MarketStatsGrid(token: token, liveMarketData: liveMarketData),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final wide = c.maxWidth >= 1000;

                    final chart = stage2Done
                        ? PriceChartCard(
                            symbol: symbol,
                            chartData: chartData,
                            selectedRange: selectedChartRange,
                            loading: chartLoading,
                            onRangeChanged: loadChartRange,
                          )
                        : const _SkeletonBox(height: 260);

                    final supply = stage3Done
                        ? SupplyBreakdownCard(
                            symbol: symbol,
                            supplyStatus: supplyStatus,
                            pieBreakdown: pieBreakdown,
                            unclassifiedInfo: unclassifiedInfo,
                          )
                        : const _SkeletonBox(height: 260);

                    if (!wide) {
                      return Column(children: [chart, const SizedBox(height: 12), supply]);
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: chart),
                        const SizedBox(width: 12),
                        Expanded(flex: 5, child: supply),
                      ],
                    );
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: stage3Done
                    ? TgeUnlockSection(
                        symbol: symbol,
                        tgeData: tgeData,
                        supplyStatus: supplyStatus,
                      )
                    : const _SkeletonBox(height: 150),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: stage5Done
                    ? DetailUnlockWindowSection(
                        symbol: symbol,
                        todayEvents: eventsByFilter['today'] ?? [],
                        sevenDayEvents: eventsByFilter['7d'] ?? [],
                        thirtyDayEvents: eventsByFilter['30d'] ?? [],
                      )
                    : const _SkeletonBox(height: 180),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: stage4Done
                    ? AllocationBreakdownSection(symbol: symbol, allocations: allocations)
                    : const _SkeletonBox(height: 220),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: EventsSection(
                  symbol: symbol,
                  selectedFilter: selectedEventFilter,
                  loading: selectedEventFilter == 'past' ? false : (eventsLoading || !stage5Done),
                  events: eventsByFilter[selectedEventFilter] ?? [],
                  pastLoaded: pastLoaded,
                  pastLoadingMore: pastLoadingMore,
                  futureLoadingMore: futureLoadingMore,
                  futureHasMore: futureHasMore,
                  pastHasMore: pastHasMore,
                  onFilterChanged: loadEventsFilter,
                  onLoadPast: loadPastEvents,
                  onLoadMoreFuture: loadMoreFuture,
                  onLoadMorePast: loadMorePast,
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 42)),
          ],
        ),
      ),
    );
  }
}

class TokenHeaderCard extends StatelessWidget {
  final Map<String, dynamic> token;
  final Map<String, dynamic> liveMarketData;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onBack;

  const TokenHeaderCard({
    super.key,
    required this.token,
    required this.liveMarketData,
    required this.refreshing,
    required this.onRefresh,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final name = safeString(token['name'], symbol);
    final rank = safeNum(token['rank']).toInt();
    final price = liveMarketData['price_raw'] ?? liveMarketData['price'] ?? token['price_raw'] ?? token['price'];
    final change = liveMarketData['change_24h'] ?? token['change_24h'];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [AppColors.headerDark, AppColors.headerMid, AppColors.primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(color: AppColors.primary.withOpacity(0.28), blurRadius: 28, offset: const Offset(0, 14)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                style: IconButton.styleFrom(backgroundColor: Colors.white.withOpacity(0.13)),
              ),
              const SizedBox(width: 10),
              TokenLogo(url: safeString(token['logo']), symbol: symbol, size: 56, heroTag: 'token-${tokenIdentifier(token)}'),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 5),
                    Text(
                      rank > 0 ? '$symbol • Rank #$rank' : symbol,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xDDEDF0FF), fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh detail',
                onPressed: refreshing ? null : onRefresh,
                style: IconButton.styleFrom(backgroundColor: Colors.white.withOpacity(0.14)),
                icon: _SpinRefreshIcon(spinning: refreshing, color: Colors.white, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _PriceFlashText(
            value: price,
            onDark: true,
            style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 5),
          ChangePill(change: safeNum(change), onDark: true),
        ],
      ),
    );
  }
}

class MarketStatsGrid extends StatelessWidget {
  final Map<String, dynamic> token;
  final Map<String, dynamic> liveMarketData;

  const MarketStatsGrid({
    super.key,
    required this.token,
    required this.liveMarketData,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);

    final marketCap = liveMarketData['market_cap_raw'] ?? liveMarketData['market_cap'] ?? token['market_cap_raw'] ?? token['market_cap'];
    final fdv = liveMarketData['fdv_raw'] ?? liveMarketData['fdv'];
    final volume = liveMarketData['volume_24h_raw'] ?? liveMarketData['volume_24h'];
    final circulating = liveMarketData['circulating_supply_raw'] ?? liveMarketData['circulating_supply'] ?? token['circulating_supply'];
    final total = liveMarketData['total_supply_raw'] ?? liveMarketData['total_supply'] ?? token['total_supply'];
    final maxSupply = liveMarketData['max_supply_raw'] ?? liveMarketData['max_supply'] ?? token['max_supply'];

    return LayoutBuilder(
      builder: (context, c) {
        final columns = c.maxWidth >= 1150
            ? 6
            : c.maxWidth >= 900
                ? 3
                : 2;

        return GridView.count(
          crossAxisCount: columns,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: c.maxWidth >= 900 ? 1.9 : 1.25,
          children: [
            StatCard(title: 'Market Cap', value: safeNum(marketCap) > 0 ? formatMoney(marketCap) : 'N/A', icon: Icons.account_balance_wallet_rounded, color: AppColors.primary),
            StatCard(title: 'FDV', value: safeNum(fdv) > 0 ? formatMoney(fdv) : 'N/A', icon: Icons.public_rounded, color: AppColors.info),
            StatCard(title: '24h Volume', value: safeNum(volume) > 0 ? formatMoney(volume) : 'N/A', icon: Icons.bar_chart_rounded, color: AppColors.primary),
            StatCard(title: 'Circulating', value: safeNum(circulating) > 0 ? formatTokens(circulating, symbol) : 'N/A', icon: Icons.sync_alt_rounded, color: AppColors.info),
            StatCard(title: 'Total Supply', value: safeNum(total) > 0 ? formatTokens(total, symbol) : 'N/A', icon: Icons.bubble_chart_rounded, color: AppColors.unlocked),
            StatCard(title: 'Max Supply', value: safeNum(maxSupply) > 0 ? formatTokens(maxSupply, symbol) : 'N/A', icon: Icons.all_inclusive_rounded, color: AppColors.locked),
          ],
        );
      },
    );
  }
}


class DetailUnlockWindowSection extends StatelessWidget {
  final String symbol;
  final List<Map<String, dynamic>> todayEvents;
  final List<Map<String, dynamic>> sevenDayEvents;
  final List<Map<String, dynamic>> thirtyDayEvents;

  const DetailUnlockWindowSection({
    super.key,
    required this.symbol,
    required this.todayEvents,
    required this.sevenDayEvents,
    required this.thirtyDayEvents,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Upcoming Unlock Summary', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          const Text(
            'Today, next 7 days, and next 30 days for this token only.',
            style: TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final columns = c.maxWidth >= 900 ? 3 : 1;
              return GridView.count(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: c.maxWidth >= 900 ? 2.1 : 1.6,
                children: [
                  UnlockWindowMetricCard(
                    title: 'Today Unlock',
                    events: todayEvents,
                    symbol: symbol,
                    icon: Icons.today_rounded,
                    color: AppColors.unclassified,
                  ),
                  UnlockWindowMetricCard(
                    title: 'Next 7D Unlock',
                    events: sevenDayEvents,
                    symbol: symbol,
                    icon: Icons.date_range_rounded,
                    color: AppColors.info,
                  ),
                  UnlockWindowMetricCard(
                    title: 'Next 30D Unlock',
                    events: thirtyDayEvents,
                    symbol: symbol,
                    icon: Icons.calendar_month_rounded,
                    color: AppColors.locked,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class UnlockWindowMetricCard extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> events;
  final String symbol;
  final IconData icon;
  final Color color;

  const UnlockWindowMetricCard({
    super.key,
    required this.title,
    required this.events,
    required this.symbol,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = eventsTotalTokensFmt(events, symbol);
    final usd = eventsTotalUsdFmt(events);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: appIsDarkMode() ? const Color(0xFF0B1629) : const Color(0xFF0B1629),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: appIsDarkMode() ? AppColors.border : const Color(0xFF1E293B)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(15)),
            child: _PulseIcon(icon: icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800, fontSize: 12.5)),
                const SizedBox(height: 4),
                Text(usd, maxLines: 3, overflow: TextOverflow.visible, softWrap: true, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17)),
                const SizedBox(height: 2),
                Text('${events.length} events • $tokens', maxLines: 3, overflow: TextOverflow.visible, softWrap: true, style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class TgeUnlockSection extends StatelessWidget {
  final String symbol;
  final Map<String, dynamic> tgeData;
  final Map<String, dynamic> supplyStatus;

  const TgeUnlockSection({
    super.key,
    required this.symbol,
    required this.tgeData,
    required this.supplyStatus,
  });

  dynamic _pick(List<dynamic> values) {
    for (final v in values) {
      if (v == null) continue;
      if (v is num && v != 0) return v;
      final s = safeString(v);
      if (s.isNotEmpty && s.toLowerCase() != 'n/a' && s != '-' && s != '0' && s != '0.0') return v;
    }
    return null;
  }

  String _tokenAmount(dynamic raw, dynamic formatted) {
    final f = safeString(formatted);
    if (f.isNotEmpty) return f;
    if (raw == null || safeNum(raw) <= 0) return 'N/A';
    return formatTokens(raw, symbol);
  }

  String _moneyAmount(dynamic raw, dynamic formatted) {
    final f = safeString(formatted);
    if (f.isNotEmpty) return f;
    if (raw == null || safeNum(raw) <= 0) return 'N/A';
    return formatMoney(raw);
  }

  String _priceAmount(dynamic raw, dynamic formatted) {
    final f = safeString(formatted);
    if (f.isNotEmpty) return f;
    if (raw == null || safeNum(raw) <= 0) return 'N/A';
    return formatPrice(raw);
  }

  String _pctAmount(dynamic raw, dynamic formatted) {
    final f = safeString(formatted);
    if (f.isNotEmpty) return f;
    if (raw == null) return 'N/A';
    final n = safeNum(raw);
    if (n <= 0) return 'N/A';
    return formatPercent(n);
  }

  List<Map<String, dynamic>> get tgeBreakdown {
    // Hidden by request: do not show TGE allocation background rows on every token.
    return <Map<String, dynamic>>[];
  }

  @override
  Widget build(BuildContext context) {
    final hasData = tgeData.isNotEmpty && tgeData['_error'] == null;

    final date = _pick([
      tgeData['date'],
      tgeData['tge_date'],
      tgeData['launch_date'],
      tgeData['genesis_date'],
      tgeData['date_formatted'],
    ]);
    final dateFmt = _pick([
      tgeData['date_formatted'],
      tgeData['tge_date_formatted'],
      tgeData['launch_date_formatted'],
      tgeData['genesis_date_formatted'],
    ]);

    final tokensAtTge = _pick([
      tgeData['tge_total_unlocked'],
      tgeData['tokens_unlocked_at_tge'],
      tgeData['tokens_at_tge'],
      tgeData['tge_tokens'],
      tgeData['tge_unlock_tokens'],
      tgeData['tge_unlock_amount'],
      tgeData['unlocked_at_tge'],
      tgeData['tge_unlocked_tokens'],
      tgeData['initial_unlock_tokens'],
      tgeData['initial_unlock_amount'],
      tgeData['initial_circulating_supply'],
      tgeData['amount_tokens'],
    ]);

    final tokensAtTgeFmt = _pick([
      tgeData['tge_total_unlocked_fmt'],
      tgeData['tokens_unlocked_at_tge_fmt'],
      tgeData['tokens_at_tge_fmt'],
      tgeData['tge_tokens_fmt'],
      tgeData['tge_unlock_tokens_fmt'],
      tgeData['tge_unlock_amount_fmt'],
      tgeData['unlocked_at_tge_fmt'],
      tgeData['tge_unlocked_tokens_fmt'],
      tgeData['initial_unlock_tokens_fmt'],
      tgeData['initial_unlock_amount_fmt'],
      tgeData['initial_circulating_supply_fmt'],
      tgeData['amount_tokens_fmt'],
    ]);

    final pctAtTge = _pick([
      tgeData['tge_total_unlocked_pct_of_supply'],
      tgeData['percentage_of_max_supply'],
      tgeData['pct_of_max_supply'],
      tgeData['tge_unlocked_pct'],
      tgeData['tge_unlock_pct'],
      tgeData['initial_unlock_pct'],
      tgeData['initial_unlock_percent'],
      tgeData['unlocked_pct_at_tge'],
      tgeData['unlock_pct_at_tge'],
      tgeData['percent_unlocked_at_tge'],
    ]);

    final pctAtTgeFmt = _pick([
      tgeData['percentage_of_max_supply_fmt'],
      tgeData['pct_of_max_supply_fmt'],
      tgeData['tge_unlocked_pct_fmt'],
      tgeData['tge_unlock_pct_fmt'],
      tgeData['initial_unlock_pct_fmt'],
      tgeData['initial_unlock_percent_fmt'],
      tgeData['unlocked_pct_at_tge_fmt'],
      tgeData['unlock_pct_at_tge_fmt'],
      tgeData['percent_unlocked_at_tge_fmt'],
    ]);

    final usdAtTge = _pick([
      tgeData['tge_total_usd'],
      tgeData['usd_value_at_tge'],
      tgeData['tge_unlock_usd'],
      tgeData['tge_usd_value'],
      tgeData['initial_unlock_usd'],
      tgeData['value_usd'],
      tgeData['market_cap_at_tge'],
    ]);

    final usdAtTgeFmt = _pick([
      tgeData['tge_total_usd_fmt'],
      tgeData['usd_value_at_tge_fmt'],
      tgeData['tge_unlock_usd_fmt'],
      tgeData['tge_usd_value_fmt'],
      tgeData['initial_unlock_usd_fmt'],
      tgeData['value_usd_fmt'],
      tgeData['market_cap_at_tge_fmt'],
    ]);

    final priceAtTge = _pick([
      tgeData['tge_price_used'],
      tgeData['price_at_tge'],
      tgeData['tge_price'],
      tgeData['launch_price'],
      tgeData['public_sale_price'],
    ]);

    final priceAtTgeFmt = _pick([
      tgeData['tge_price_used_fmt'],
      tgeData['price_at_tge_fmt'],
      tgeData['tge_price_fmt'],
      tgeData['launch_price_fmt'],
      tgeData['public_sale_price_fmt'],
    ]);

    final source = safeString(tgeData['source'], safeString(tgeData['official_source']));
    final notes = safeString(
      tgeData['notes'],
      safeString(
        tgeData['source_note'],
        safeString(
          tgeData['reason'],
          safeString(tgeData['description'], safeString(tgeData['unlock_mechanism'])),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.unlocked.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.rocket_launch_rounded, color: AppColors.unlocked),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Token Unlock at TGE',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
              ),
              AppChip(label: 'TGE', color: AppColors.unlocked, icon: Icons.lock_open_rounded, compact: true),
            ],
          ),
          const SizedBox(height: 16),
          if (!hasData)
            const EmptyState(message: 'No TGE unlock data available for this token.')
          else ...[
            LayoutBuilder(
              builder: (context, c) {
                final columns = c.maxWidth >= 1050
                    ? 5
                    : c.maxWidth >= 760
                        ? 3
                        : 2;

                return GridView.count(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  childAspectRatio: c.maxWidth >= 760 ? 1.95 : 1.25,
                  children: [
                    TgeMetricBox(
                      title: 'TGE Date',
                      value: safeString(dateFmt, date == null ? 'N/A' : formatDate(date)),
                      icon: Icons.event_available_rounded,
                      color: AppColors.primary,
                    ),
                    TgeMetricBox(
                      title: 'Unlocked at TGE',
                      value: _tokenAmount(tokensAtTge, tokensAtTgeFmt),
                      icon: Icons.lock_open_rounded,
                      color: AppColors.unlocked,
                    ),
                    TgeMetricBox(
                      title: '% at TGE',
                      value: _pctAmount(pctAtTge, pctAtTgeFmt),
                      icon: Icons.percent_rounded,
                      color: AppColors.info,
                    ),
                    TgeMetricBox(
                      title: 'TGE Value',
                      value: _moneyAmount(usdAtTge, usdAtTgeFmt),
                      icon: Icons.attach_money_rounded,
                      color: AppColors.locked,
                    ),
                    TgeMetricBox(
                      title: 'TGE Price',
                      value: _priceAmount(priceAtTge, priceAtTgeFmt),
                      icon: Icons.sell_rounded,
                      color: AppColors.unclassified,
                    ),
                  ],
                );
              },
            ),
            if (notes.isNotEmpty || source.isNotEmpty) ...[
              const SizedBox(height: 10),
              InkWell(
                onTap: () {
                  final body = [
                    if (notes.isNotEmpty) notes,
                    if (source.isNotEmpty) 'Source: $source',
                  ].join('\n\n');
                  showInfoBottomSheet(context, title: 'TGE Unlock Details', body: body);
                },
                child: const Text(
                  'View TGE notes / source',
                  style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w900, fontSize: 13),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class TgeMetricBox extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const TgeMetricBox({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cleanValue = value.trim().isEmpty ? 'N/A' : value;

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: appIsDarkMode() ? const Color(0xFF0B1629) : const Color(0xFF0B1629),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: appIsDarkMode() ? AppColors.border : const Color(0xFF1E293B)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.greyText, fontSize: 11.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(cleanValue, maxLines: 4, overflow: TextOverflow.visible, softWrap: true, style: TextStyle(color: Colors.white, fontSize: 13.2, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class PriceChartCard extends StatelessWidget {
  final String symbol;
  final Map<String, dynamic> chartData;
  final String selectedRange;
  final bool loading;
  final ValueChanged<String> onRangeChanged;

  const PriceChartCard({
    super.key,
    required this.symbol,
    required this.chartData,
    required this.selectedRange,
    required this.loading,
    required this.onRangeChanged,
  });

  List<Offset> get points {
    final raw = chartData['prices'];
    if (raw is! List) return [];

    final out = <Offset>[];
    for (final item in raw) {
      if (item is List && item.length >= 2) {
        out.add(Offset(safeNum(item[0]), safeNum(item[1])));
      }
    }
    return out.where((p) => p.dy > 0).toList();
  }

  double get firstPrice => safeNum(chartData['first_price']) > 0 ? safeNum(chartData['first_price']) : (points.isNotEmpty ? points.first.dy : 0);
  double get lastPrice => safeNum(chartData['last_price']) > 0 ? safeNum(chartData['last_price']) : (points.isNotEmpty ? points.last.dy : 0);
  double get highPrice => safeNum(chartData['high']) > 0 ? safeNum(chartData['high']) : (points.isNotEmpty ? points.map((p) => p.dy).reduce(math.max) : 0);
  double get lowPrice => safeNum(chartData['low']) > 0 ? safeNum(chartData['low']) : (points.isNotEmpty ? points.map((p) => p.dy).reduce(math.min) : 0);
  double get changePercent {
    final backend = safeNum(chartData['change_percent']);
    if (backend != 0) return backend;
    return firstPrice > 0 ? ((lastPrice - firstPrice) / firstPrice) * 100 : 0;
  }

  Color get chartColor {
    if (changePercent > 0.05) return AppColors.unlocked;
    if (changePercent < -0.05) return AppColors.red;
    return AppColors.primary;
  }

  Widget _metric(String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: dashboardSoftCardColor(),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: dashboardBorderColor()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.greyText, fontSize: 10.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 3),
          Text(value, maxLines: 2, overflow: TextOverflow.visible, style: TextStyle(color: color ?? dashboardTextColor(), fontSize: 12.5, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ranges = [
      ['1d', '1D'],
      ['7d', '7D'],
      ['30d', '30D'],
      ['90d', '90D'],
      ['1y', '1Y'],
      ['all', 'ALL'],
    ];

    final source = safeString(chartData['source']);
    final hasData = points.length >= 2 && !source.toLowerCase().contains('fallback') && source.toLowerCase() != 'empty';
    final lastUpdated = safeString(chartData['last_updated'], safeString(chartData['last_updated_at']));

    return Container(
      height: 430,
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Price Chart', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
              Flexible(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    children: [
                      for (final r in ranges)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: TinyTab(
                            label: r[1],
                            active: selectedRange == r[0],
                            onTap: () => onRangeChanged(r[0]),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${selectedRange.toUpperCase()} range • $symbol${source.isNotEmpty ? ' • $source' : ''}',
            style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          if (hasData)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _metric('First', formatPrice(firstPrice)),
                  const SizedBox(width: 8),
                  _metric('Last', formatPrice(lastPrice)),
                  const SizedBox(width: 8),
                  _metric('High', formatPrice(highPrice)),
                  const SizedBox(width: 8),
                  _metric('Low', formatPrice(lowPrice)),
                  const SizedBox(width: 8),
                  _metric('Change', formatPercent(changePercent), color: chartColor),
                ],
              ),
            ),
          if (hasData) const SizedBox(height: 12),
          Expanded(
            child: loading
                ? const LoadingState(message: 'Loading real chart...', compact: true)
                : hasData
                    ? TweenAnimationBuilder<double>(
                        key: ValueKey(selectedRange),
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, _) => CustomPaint(
                          painter: PriceLinePainter(points: points, progress: progress, lineColor: chartColor),
                          child: Container(),
                        ),
                      )
                    : const Center(
                        child: Text('Real historical chart data is not available for this token yet.', style: TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
                      ),
          ),
          if (lastUpdated.isNotEmpty)
            Text('Last updated: $lastUpdated', style: const TextStyle(color: AppColors.greyText, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class SupplyBreakdownCard extends StatelessWidget {
  final String symbol;
  final Map<String, dynamic> supplyStatus;
  final List<Map<String, dynamic>> pieBreakdown;
  final Map<String, dynamic> unclassifiedInfo;

  const SupplyBreakdownCard({
    super.key,
    required this.symbol,
    required this.supplyStatus,
    required this.pieBreakdown,
    required this.unclassifiedInfo,
  });

  bool get hasUnlockMath {
    return safeNum(supplyStatus['unlocked_total']) > 0 ||
        safeNum(supplyStatus['locked_total']) > 0 ||
        safeNum(supplyStatus['unclassified_total']) > 0 ||
        safeNum(supplyStatus['unlocked_pct']) > 0 ||
        safeNum(supplyStatus['locked_pct']) > 0 ||
        safeNum(supplyStatus['unclassified_pct']) > 0;
  }

  bool get hasUnclassified {
    return safeNum(supplyStatus['unclassified_total']) > 0 ||
        safeNum(supplyStatus['unclassified_pct']) > 0 ||
        safeNum(unclassifiedInfo['amount_tokens']) > 0 ||
        unclassifiedInfo['has_unclassified'] == true;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Supply Breakdown',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 620;

              final chart = SupplyDonutChart(
                symbol: symbol,
                pieBreakdown: pieBreakdown,
                supplyStatus: supplyStatus,
              );

              final rows = _rows();

              if (!wide) {
                return Column(
                  children: [
                    chart,
                    const SizedBox(height: 18),
                    rows,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(width: 230, height: 285, child: chart),
                  const SizedBox(width: 18),
                  Expanded(child: rows),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _rows() {
    return Column(
      children: [
        SupplyInfoRow(
          title: 'Max Supply',
          value: safeString(
            supplyStatus['max_supply_fmt'],
            formatTokens(supplyStatus['max_supply'], symbol),
          ),
        ),
        SupplyInfoRow(
          title: 'Total Supply',
          value: safeString(
            supplyStatus['total_supply_fmt'],
            formatTokens(supplyStatus['total_supply'], symbol),
          ),
        ),
        SupplyInfoRow(
          title: 'Circulating Supply',
          value: safeString(
            supplyStatus['circulating_supply_fmt'],
            formatTokens(supplyStatus['circulating_supply'], symbol),
          ),
        ),
        if (hasUnlockMath)
          SupplyInfoRow(
            title: 'Unlocked Supply',
            value: safeString(
              supplyStatus['unlocked_total_fmt'],
              formatTokens(supplyStatus['unlocked_total'], symbol),
            ),
            percent: supplyStatus['unlocked_pct'],
            color: AppColors.unlocked,
          ),
        if (hasUnlockMath)
          SupplyInfoRow(
            title: 'Locked Supply',
            value: safeString(
              supplyStatus['locked_total_fmt'],
              formatTokens(supplyStatus['locked_total'], symbol),
            ),
            percent: supplyStatus['locked_pct'],
            color: AppColors.locked,
          ),
        if (hasUnclassified)
          SupplyInfoRow(
            title: 'Unclassified Supply',
            value: safeString(
              supplyStatus['unclassified_total_fmt'],
              formatTokens(supplyStatus['unclassified_total'], symbol),
            ),
            percent: supplyStatus['unclassified_pct'],
            color: AppColors.unclassified,
            trailing: UnclassifiedInfoButton(
              info: unclassifiedInfo,
              symbol: symbol,
            ),
          ),
      ],
    );
  }
}

class SupplyInfoRow extends StatelessWidget {
  final String title;
  final String value;
  final dynamic percent;
  final Color color;
  final Widget? trailing;

  const SupplyInfoRow({
    super.key,
    required this.title,
    required this.value,
    this.percent,
    this.color = AppColors.primary,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final cleanValue = value.trim().isEmpty ? 'N/A' : value;

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$title\n$cleanValue',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                height: 1.35,
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
          if (percent != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                formatPercent(percent),
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class SupplyDonutChart extends StatelessWidget {
  final String symbol;
  final List<Map<String, dynamic>> pieBreakdown;
  final Map<String, dynamic> supplyStatus;

  const SupplyDonutChart({
    super.key,
    required this.symbol,
    required this.pieBreakdown,
    required this.supplyStatus,
  });

  Map<String, dynamic> pieItem(String label) {
    final target = label.toLowerCase().trim();

    for (final item in pieBreakdown) {
      final itemLabel = safeString(item['label']).toLowerCase().trim();

      // IMPORTANT:
      // Exact match only.
      // Do not use contains(), because "unlocked" contains "locked".
      if (itemLabel == target) return item;
    }

    if (target == 'unlocked') {
      return {
        'label': 'Unlocked',
        'value_pct': supplyStatus['unlocked_pct'],
        'value_amt': supplyStatus['unlocked_total'],
        'value_amt_fmt': supplyStatus['unlocked_total_fmt'],
      };
    }

    if (target == 'locked') {
      return {
        'label': 'Locked',
        'value_pct': supplyStatus['locked_pct'],
        'value_amt': supplyStatus['locked_total'],
        'value_amt_fmt': supplyStatus['locked_total_fmt'],
      };
    }

    return {
      'label': 'Unclassified',
      'value_pct': supplyStatus['unclassified_pct'],
      'value_amt': supplyStatus['unclassified_total'],
      'value_amt_fmt': supplyStatus['unclassified_total_fmt'],
    };
  }

  bool get hasUnclassified {
    return safeNum(pieItem('Unclassified')['value_pct']) > 0 ||
        safeNum(pieItem('Unclassified')['value_amt']) > 0;
  }

  List<PieSegment> segments() {
    final list = <PieSegment>[
      PieSegment(
        label: 'Unlocked',
        pct: safeNum(pieItem('Unlocked')['value_pct']),
        color: AppColors.unlocked,
      ),
      PieSegment(
        label: 'Locked',
        pct: safeNum(pieItem('Locked')['value_pct']),
        color: AppColors.locked,
      ),
    ];

    if (hasUnclassified) {
      list.add(
        PieSegment(
          label: 'Unclassified',
          pct: safeNum(pieItem('Unclassified')['value_pct']),
          color: AppColors.unclassified,
        ),
      );
    }

    return list;
  }

  @override
  Widget build(BuildContext context) {
    final unlockedPct = safeNum(pieItem('Unlocked')['value_pct']);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 188,
          height: 188,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, progress, child) => CustomPaint(
              painter: SupplyDonutPainter(segments: segments(), progress: progress),
              child: child,
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    unlockedPct > 0 ? '${unlockedPct.toStringAsFixed(1)}%' : 'Supply',
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    unlockedPct > 0 ? 'Unlocked' : 'Status',
                    style: const TextStyle(
                      color: AppColors.greyText,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _legend('Unlocked', AppColors.unlocked),
        _legend('Locked', AppColors.locked),
        if (hasUnclassified) _legend('Unclassified', AppColors.unclassified),
      ],
    );
  }

  Widget _legend(String label, Color color) {
    final item = pieItem(label);
    final amount = safeString(
      item['value_amt_fmt'],
      formatTokens(item['value_amt'], symbol),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          SizedBox(
            width: 82,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: Text(
              amount,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.greyText,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            formatPercent(item['value_pct']),
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class UnclassifiedInfoButton extends StatelessWidget {
  final Map<String, dynamic> info;
  final String symbol;

  const UnclassifiedInfoButton({
    super.key,
    required this.info,
    required this.symbol,
  });

  @override
  Widget build(BuildContext context) {
    final reason = safeString(
      info['reason'],
      'This supply is currently unclassified because available schedules do not clearly map it to locked or unlocked supply.',
    );

    final amount = safeString(
      info['amount_tokens_fmt'],
      formatTokens(info['amount_tokens'], symbol),
    );

    final pct = formatPercent(info['percentage_of_max_supply']);

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        showInfoBottomSheet(context, title: 'Unclassified Supply', body: '$reason\n\nAmount: $amount\nPercentage: $pct');
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.unclassified.withOpacity(0.10),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.unclassified.withOpacity(0.20)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: AppColors.unclassified),
            SizedBox(width: 4),
            Text(
              'Info',
              style: TextStyle(
                color: AppColors.unclassified,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CirculatingVsUnlockedWarningCard extends StatelessWidget {
  final String symbol;
  final Map<String, dynamic> supplyStatus;

  const CirculatingVsUnlockedWarningCard({
    super.key,
    required this.symbol,
    required this.supplyStatus,
  });

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class AllocationBreakdownSection extends StatefulWidget {
  final String symbol;
  final List<Map<String, dynamic>> allocations;

  const AllocationBreakdownSection({
    super.key,
    required this.symbol,
    required this.allocations,
  });

  @override
  State<AllocationBreakdownSection> createState() => _AllocationBreakdownSectionState();
}

class _AllocationBreakdownSectionState extends State<AllocationBreakdownSection> {
  final ScrollController controller = ScrollController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void scroll(double offset) {
    if (!controller.hasClients) return;
    final target = (controller.offset + offset).clamp(0.0, controller.position.maxScrollExtent).toDouble();
    controller.animateTo(target, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Allocation Breakdown', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
              AppChip(label: '${widget.allocations.length} rows', color: AppColors.primary, icon: Icons.list_alt_rounded),
              const SizedBox(width: 8),
              SmallArrow(icon: Icons.arrow_back_ios_new_rounded, onTap: () => scroll(-360)),
              const SizedBox(width: 8),
              SmallArrow(icon: Icons.arrow_forward_ios_rounded, onTap: () => scroll(360)),
            ],
          ),
          const SizedBox(height: 12),
          if (widget.allocations.isEmpty)
            const EmptyState(message: 'No allocation data available.')
          else
            LayoutBuilder(
              builder: (context, c) {
                final mobile = c.maxWidth < 760;

                if (mobile) {
                  return Column(
                    children: [
                      for (final a in widget.allocations) ...[
                        AllocationCard(allocation: a, symbol: widget.symbol, animationDelayMs: (widget.allocations.indexOf(a) % 12) * 45),
                        const SizedBox(height: 12),
                      ],
                    ],
                  );
                }

                return SizedBox(
                  height: 350,
                  child: ListView.separated(
                    controller: controller,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 4, right: 8),
                    itemCount: widget.allocations.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      return SizedBox(
                        width: c.maxWidth >= 1200 ? 360 : 330,
                        child: AllocationCard(allocation: widget.allocations[index], symbol: widget.symbol, animationDelayMs: (index % 12) * 45),
                      );
                    },
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class SmallArrow extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const SmallArrow({
    super.key,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: dashboardSoftCardColor(),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: dashboardBorderColor()),
        ),
        child: Icon(icon, size: 17, color: AppColors.primary),
      ),
    );
  }
}

class AllocationCard extends StatelessWidget {
  final Map<String, dynamic> allocation;
  final String symbol;
  final int animationDelayMs;

  const AllocationCard({
    super.key,
    required this.allocation,
    required this.symbol,
    this.animationDelayMs = 0,
  });

  @override
  Widget build(BuildContext context) {
    final name = safeString(allocation['name'], 'Allocation');
    final status = safeString(allocation['display_status'], safeString(allocation['status'], 'status'));
    final reason = safeString(allocation['reason']);

    return _FadeSlideIn(
      delayMs: animationDelayMs,
      child: Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: dashboardCardColor(),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: dashboardBorderColor()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, maxLines: 2, overflow: TextOverflow.visible, softWrap: true, style: TextStyle(color: dashboardTextColor(), fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          AppChip(label: status, color: statusColor(status), icon: Icons.circle, compact: true),
          const SizedBox(height: 12),
          _line('Allocated', safeString(allocation['allocated_amt_fmt'], formatTokens(allocation['allocated_amt'], symbol)), formatPercent(allocation['allocated_pct'])),
          if (safeNum(allocation['unlocked_amt']) > 0 || safeNum(allocation['unlocked_pct']) > 0)
            _line('Unlocked', safeString(allocation['unlocked_amt_fmt'], formatTokens(allocation['unlocked_amt'], symbol)), formatPercent(allocation['unlocked_pct']), AppColors.unlocked),
          if (safeNum(allocation['locked_amt']) > 0 || safeNum(allocation['locked_pct']) > 0)
            _line('Locked', safeString(allocation['locked_amt_fmt'], formatTokens(allocation['locked_amt'], symbol)), formatPercent(allocation['locked_pct']), AppColors.locked),
          if (safeNum(allocation['unclassified_amt']) > 0 || safeNum(allocation['unclassified_pct']) > 0)
            _line('Unclassified', safeString(allocation['unclassified_amt_fmt'], formatTokens(allocation['unclassified_amt'], symbol)), formatPercent(allocation['unclassified_pct']), AppColors.unclassified),
          const SizedBox(height: 8),
          SupplyMiniBars(
            unlockedPct: safeNum(allocation['unlocked_pct']),
            lockedPct: safeNum(allocation['locked_pct']),
            unclassifiedPct: safeNum(allocation['unclassified_pct']),
            labels: false,
          ),
          const Spacer(),
          SelectableText(
            safeString(allocation['allocated_usd_fmt'], safeNum(allocation['allocated_usd']) > 0 ? formatMoney(allocation['allocated_usd']) : 'USD value unavailable'),
            style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.w900),
          ),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 5),
            InkWell(
              onTap: () => showInfoBottomSheet(context, title: name, body: reason),
              child: const Text('View reason', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w900, fontSize: 12.5)),
            ),
          ],
        ],
      ),
    ));
  }

  Color statusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('unlocked')) return AppColors.unlocked;
    if (s.contains('locked')) return AppColors.locked;
    if (s.contains('unclassified')) return AppColors.unclassified;
    if (s.contains('reference')) return AppColors.greyText;
    return AppColors.primary;
  }

  Widget _line(String label, String value, String pct, [Color color = AppColors.primary]) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(color: dashboardMutedTextColor(), fontSize: 12.5, fontWeight: FontWeight.w700))),
          Flexible(
            flex: 2,
            child: Text(value, maxLines: 4, overflow: TextOverflow.visible, softWrap: true, textAlign: TextAlign.right, style: TextStyle(color: dashboardTextColor(), fontSize: 12.5, fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 7),
          SizedBox(width: 62, child: Text(pct, textAlign: TextAlign.right, style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w900))),
        ],
      ),
    );
  }
}

class EventsSection extends StatelessWidget {
  final String symbol;
  final String selectedFilter;
  final bool loading;
  final List<Map<String, dynamic>> events;
  final bool pastLoaded;
  final bool pastLoadingMore;
  final bool futureLoadingMore;
  final bool futureHasMore;
  final bool pastHasMore;
  final ValueChanged<String> onFilterChanged;
  final VoidCallback onLoadPast;
  final VoidCallback onLoadMoreFuture;
  final VoidCallback onLoadMorePast;

  const EventsSection({
    super.key,
    required this.symbol,
    required this.selectedFilter,
    required this.loading,
    required this.events,
    required this.pastLoaded,
    required this.pastLoadingMore,
    required this.futureLoadingMore,
    required this.futureHasMore,
    required this.pastHasMore,
    required this.onFilterChanged,
    required this.onLoadPast,
    required this.onLoadMoreFuture,
    required this.onLoadMorePast,
  });

  @override
  Widget build(BuildContext context) {
    final tabs = [
      ['today', 'Today'],
      ['7d', '7D'],
      ['30d', '30D'],
      ['future', 'Future'],
      ['past', 'Past'],
      ['all', 'All'],
    ];

    final showFutureLoadMore = selectedFilter == 'future' && futureHasMore;
    final showPastLoadMore = selectedFilter == 'past' && pastLoaded && pastHasMore;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Unlock Events', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
              Flexible(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: Row(
                    children: [
                      for (final t in tabs)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: TinyTab(label: t[1], active: selectedFilter == t[0], onTap: () => onFilterChanged(t[0])),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Today/future USD values use backend live price. Past/TGE values use historical/manual data when available.',
            style: TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          if (selectedFilter == 'past' && !pastLoaded)
            InkWell(
              onTap: pastLoadingMore ? null : onLoadPast,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    pastLoadingMore
                        ? const SizedBox(width: 34, height: 34, child: CircularProgressIndicator(strokeWidth: 2.4))
                        : const Icon(Icons.history_rounded, size: 38, color: AppColors.greyText),
                    const SizedBox(height: 10),
                    Text(
                      pastLoadingMore ? 'Loading past unlocks...' : 'Tap to load past unlocks',
                      style: const TextStyle(color: Color(0xFFCBD5E1), fontWeight: FontWeight.w900),
                    ),
                  ],
                ),
              ),
            )
          else if (loading)
            const Column(
              children: [
                _SkeletonBox(height: 72),
                SizedBox(height: 8),
                _SkeletonBox(height: 72),
                SizedBox(height: 8),
                _SkeletonBox(height: 72),
              ],
            )
          else if (events.isEmpty)
            const EmptyState(message: 'No events available for this tab.')
          else
            Column(
              children: [
                for (final e in events) EventCard(event: e, symbol: symbol),
              ],
            ),
          if (showFutureLoadMore)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: futureLoadingMore ? null : onLoadMoreFuture,
                  icon: futureLoadingMore
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.expand_more_rounded),
                  label: const Text('Load more future unlocks'),
                ),
              ),
            ),
          if (showPastLoadMore)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: pastLoadingMore ? null : onLoadMorePast,
                  icon: pastLoadingMore
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.expand_more_rounded),
                  label: const Text('Load more past unlocks'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class EventCard extends StatelessWidget {
  final Map<String, dynamic> event;
  final String symbol;

  const EventCard({
    super.key,
    required this.event,
    required this.symbol,
  });

  @override
  Widget build(BuildContext context) {
    final allocations = asList(event['allocations']);
    final totalTokens = event['total_tokens'] ?? event['amount'] ?? event['tokens'];
    final totalUsd = safeString(
      event['total_usd_fmt'],
      safeString(event['unlock_day_dollar_value_fmt'], safeString(event['current_value_usd_fmt'], '\$0.00')),
    );
    final livePrice = safeString(event['live_price_used_fmt'], safeNum(event['live_price_used']) > 0 ? formatPrice(event['live_price_used']) : '');
    final names = event['allocation_names'] is List ? (event['allocation_names'] as List).join(', ') : safeString(event['allocation_names']);
    final days = safeString(event['days_left']);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: appIsDarkMode() ? const Color(0xFF0B1629) : const Color(0xFF0B1629),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: appIsDarkMode() ? AppColors.border : const Color(0xFF1E293B)),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.10), borderRadius: BorderRadius.circular(15)),
          child: const Icon(Icons.event_rounded, color: AppColors.primary),
        ),
        title: Text(
          '${formatDate(event['date'])} • ${safeString(event['total_tokens_fmt'], formatTokens(totalTokens, symbol))}',
          maxLines: 3,
          overflow: TextOverflow.visible,
          softWrap: true,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
        ),
        subtitle: Text(
          '$totalUsd${days.isNotEmpty ? ' • $days days' : ''}${livePrice.isNotEmpty ? ' • price $livePrice' : ''}',
          maxLines: 4,
          overflow: TextOverflow.visible,
          softWrap: true,
          style: const TextStyle(color: Color(0xFFCBD5E1), fontWeight: FontWeight.w700),
        ),
        children: [
          if (names.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Allocations: $names', style: const TextStyle(color: Color(0xFFCBD5E1), fontWeight: FontWeight.w700)),
            ),
          if (allocations.isEmpty)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('No allocation detail.', style: TextStyle(color: AppColors.greyText)),
              ),
            ),
          for (final a in allocations)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: appIsDarkMode() ? const Color(0xFF111827) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: appIsDarkMode() ? AppColors.border : const Color(0xFFE5E7EB)),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(safeString(a['name'], 'Allocation'), style: TextStyle(color: dashboardTextColor(), fontWeight: FontWeight.w800))),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${safeString(a['tokens_fmt'], formatTokens(a['tokens'], symbol))} • ${safeString(a['usd_value_fmt'], formatMoney(a['usd_value']))}',
                      textAlign: TextAlign.right,
                      maxLines: 3,
                      overflow: TextOverflow.visible,
                      softWrap: true,
                      style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.w900),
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


class _TopTokensLoadingBanner extends StatelessWidget {
  final int loaded;
  final int total;
  final bool loading;

  const _TopTokensLoadingBanner({
    required this.loaded,
    required this.total,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final safeTotal = total <= 0 ? 1000 : total;
    final progress = safeTotal == 0 ? 0.0 : (loaded / safeTotal).clamp(0.0, 1.0).toDouble();
    return _FadeSlideIn(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: appCardDecoration(radius: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: loading
                      ? const Padding(
                          padding: EdgeInsets.all(11),
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        )
                      : const Icon(Icons.check_circle_rounded, color: AppColors.unlocked),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loading ? 'Loading top tokens' : 'Top tokens loaded',
                        style: TextStyle(fontWeight: FontWeight.w900, color: dashboardTextColor()),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$loaded of $safeTotal loaded. The app stays usable while the rest load in the background.',
                        style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress <= 0 ? null : progress,
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _SkeletonBox(height: 16)),
                const SizedBox(width: 10),
                Expanded(child: _SkeletonBox(height: 16)),
                const SizedBox(width: 10),
                Expanded(child: _SkeletonBox(height: 16)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CalendarLoadingCard extends StatelessWidget {
  const _CalendarLoadingCard();

  @override
  Widget build(BuildContext context) {
    return _FadeSlideIn(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: appCardDecoration(),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _SkeletonBox(height: 28, width: 28),
                SizedBox(width: 10),
                Expanded(child: _SkeletonBox(height: 22)),
                SizedBox(width: 10),
                _SkeletonBox(height: 28, width: 92),
              ],
            ),
            SizedBox(height: 16),
            _SkeletonBox(height: 28),
            SizedBox(height: 8),
            _SkeletonBox(height: 28),
            SizedBox(height: 8),
            _SkeletonBox(height: 28),
            SizedBox(height: 8),
            _SkeletonBox(height: 28),
          ],
        ),
      ),
    );
  }
}


class NewsPage extends StatefulWidget {
  const NewsPage({super.key});

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> with AutomaticKeepAliveClientMixin {
  final DashboardController controller = DashboardController.instance;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.loadNews(force: false));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: dashboardBackgroundColor(),
          body: RefreshIndicator(
            onRefresh: () => controller.loadNews(category: controller.selectedNewsCategory, force: true),
            child: CustomScrollView(
              slivers: [
                const SliverToBoxAdapter(child: AppHeader(title: 'News', subtitle: 'Read inside the app first, then open source')),
                SliverToBoxAdapter(
                  child: CryptoNewsFeed(
                    articles: controller.news,
                    loading: controller.newsLoading,
                    selectedCategory: controller.selectedNewsCategory,
                    visibleCount: controller.visibleNewsCount,
                    updatedAt: controller.newsFetchedAt,
                    onCategoryChanged: (category) => controller.loadNews(category: category, force: true),
                    onLoadMore: controller.loadMoreNews,
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 80)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) {
        final dark = AppThemeController.instance.isDarkMode;
        return Scaffold(
          backgroundColor: dashboardBackgroundColor(),
          body: CustomScrollView(
            slivers: [
              const SliverToBoxAdapter(child: AppHeader(title: 'Settings', subtitle: 'App display, cache, and backend')),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: appCardDecoration(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: Text('Premium dark mode', style: TextStyle(color: dashboardTextColor(), fontWeight: FontWeight.w900)),
                          subtitle: const Text('CoinMarketCap-style dark crypto dashboard', style: TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
                          value: dark,
                          onChanged: AppThemeController.instance.setDarkMode,
                        ),
                        const Divider(color: AppColors.border),
                        const Text('Backend', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 6),
                        SelectableText('${AppConfig.backendUrl}${AppConfig.apiPrefix}', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              ApiService.clearMemoryCache();
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Local API cache cleared')));
                            },
                            icon: const Icon(Icons.cleaning_services_rounded),
                            label: const Text('Clear local API cache'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class NewsDetailPage extends StatefulWidget {
  final Map<String, dynamic> initialArticle;

  const NewsDetailPage({super.key, required this.initialArticle});

  @override
  State<NewsDetailPage> createState() => _NewsDetailPageState();
}

class _NewsDetailPageState extends State<NewsDetailPage> {
  bool loading = false;
  Map<String, dynamic> article = <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    article = widget.initialArticle;
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    final endpoint = safeString(article['detail_endpoint']);
    final id = safeString(article['id']);
    final target = endpoint.isNotEmpty ? endpoint : id;
    if (target.isEmpty) return;
    setState(() => loading = true);
    final data = await ApiService.getNewsDetail(target);
    if (!mounted) return;
    setState(() {
      if (data['_error'] == null && data.isNotEmpty) {
        article = {...article, ...data, ...asMap(data['article'])};
      }
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = safeString(article['title'], 'Untitled crypto update');
    final summary = safeString(article['summary'], safeString(article['description']));
    final body = safeString(article['body'], safeString(article['content'], summary));
    final sourceName = articleSource(article);
    final image = safeString(article['image'], safeString(article['image_url']));
    final url = articleUrl(article);
    final related = asList(article['related_coins']);

    return Scaffold(
      backgroundColor: dashboardBackgroundColor(),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: AppHeader(
              title: 'News Detail',
              subtitle: sourceName,
              trailing: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded, color: Colors.white)),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: appCardDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (image.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: CachedNetworkImage(imageUrl: image, height: 190, width: double.infinity, fit: BoxFit.cover, errorWidget: (_, __, ___) => const SizedBox.shrink()),
                      ),
                    if (image.isNotEmpty) const SizedBox(height: 16),
                    Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, height: 1.16)),
                    const SizedBox(height: 10),
                    Text(
                      '${sourceName}${timeAgoFrom(pickFirstValue([article['published_at'], article['pubDate'], article['date']])).isNotEmpty ? ' • ${timeAgoFrom(pickFirstValue([article['published_at'], article['pubDate'], article['date']]))}' : ''}',
                      style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800),
                    ),
                    if (loading) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(minHeight: 2),
                    ],
                    const SizedBox(height: 18),
                    SelectableText(
                      body.isEmpty ? 'No full article body was provided by the backend. Use the source button below for the full article.' : body,
                      style: TextStyle(fontSize: 15.5, height: 1.55, color: dashboardTextColor(), fontWeight: FontWeight.w600),
                    ),
                    if (related.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      const Text('Related coins', style: TextStyle(fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final coin in related)
                            AppChip(label: safeString(coin['symbol'], safeString(coin['name'], 'Coin')).toUpperCase(), color: AppColors.primary, icon: Icons.currency_bitcoin_rounded, compact: true),
                        ],
                      ),
                    ],
                    const SizedBox(height: 22),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: url.isEmpty ? null : () => launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView),
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: const Text('Open original source'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  int days = 0;
  bool loading = true;
  String error = '';
  Map<String, dynamic> data = {};
  int visibleDayCount = 1;
  final ScrollController _calendarScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _calendarScrollController.addListener(_onCalendarScroll);
    load();
  }

  @override
  void dispose() {
    _calendarScrollController.dispose();
    super.dispose();
  }

  void _onCalendarScroll() {
    if (!_calendarScrollController.hasClients) return;
    final allRows = asList(data['calendar']);
    if (allRows.length <= visibleDayCount) return;
    if (_calendarScrollController.position.extentAfter <= 260) {
      setState(() => visibleDayCount = math.min(visibleDayCount + 1, allRows.length));
    }
  }

  void _selectDays(int value) {
    if (days == value && !loading) return;
    setState(() {
      days = value;
      visibleDayCount = 1;
    });
    load();
  }

  Future<void> load() async {
    try {
      setState(() {
        loading = true;
        error = '';
        visibleDayCount = 1;
      });

      final endpoint = days == 0 ? '/today' : '/top-unlocks?days=$days';
      final topData = await ApiService.getJsonCachedOrEmpty(endpoint);
      final topEvents = normalizeEventsFromEnvelope(topData);

      if (topEvents.isNotEmpty) {
        setState(() {
          data = {'calendar': groupEventsByDate(topEvents), 'source': endpoint};
          loading = false;
        });
        return;
      }

      final calendarDays = days == 0 ? 1 : days;
      final calendarData = await ApiService.getJsonCachedOrEmpty('/calendar?days=$calendarDays');
      final calendarRows = asList(calendarData['calendar']);
      final calendarEvents = days == 0
          ? eventsForKeys(calendarData, ['today_unlocks', 'top_today_unlocks', 'today'])
          : normalizeEventsFromEnvelope(calendarData);

      setState(() {
        if (calendarRows.isNotEmpty && days != 0) {
          data = calendarData;
        } else if (calendarEvents.isNotEmpty) {
          data = {'calendar': groupEventsByDate(days == 0 ? eventsWithinDays(calendarEvents, 0) : calendarEvents), 'source': 'calendar-events'};
        } else {
          data = {'calendar': <Map<String, dynamic>>[]};
        }
        error = '';
        loading = false;
      });
    } catch (e) {
      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keep the Calendar header and 1D/7D/30D/90D buttons visible while loading.
    // The selected window shows shimmer cards inside the page instead of replacing
    // the whole screen with a blocking loader.
    if (error.isNotEmpty) {
      return Scaffold(body: ErrorState(title: 'Calendar failed', message: error, onRetry: load));
    }

    final allRows = asList(data['calendar']);
    final rows = allRows.take(visibleDayCount).toList();

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: load,
        child: CustomScrollView(
          controller: _calendarScrollController,
          slivers: [
            SliverToBoxAdapter(
              child: AppHeader(
                title: 'Unlock Calendar',
                subtitle: 'Upcoming unlocks grouped by date',
                trailing: IconButton(onPressed: load, icon: const Icon(Icons.refresh_rounded, color: Colors.white)),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      TinyTab(label: 'Today', active: days == 0, onTap: () => _selectDays(0)),
                      const SizedBox(width: 8),
                      TinyTab(label: 'Tomorrow', active: days == 1, onTap: () => _selectDays(1)),
                      const SizedBox(width: 8),
                      TinyTab(label: 'This Week', active: days == 7, onTap: () => _selectDays(7)),
                      const SizedBox(width: 8),
                      TinyTab(label: 'This Month', active: days == 30, onTap: () => _selectDays(30)),
                      const SizedBox(width: 8),
                      TinyTab(label: '90D', active: days == 90, onTap: () => _selectDays(90)),
                    ],
                  ),
                ),
              ),
            ),
            if (loading)
              SliverList.builder(
                itemCount: days == 0 ? 1 : 2,
                itemBuilder: (context, i) => const Padding(
                  padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _CalendarLoadingCard(),
                ),
              )
            else if (rows.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: EmptyState(message: 'No calendar events found.'),
                ),
              )
            else
              SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: CalendarDayCard(day: rows[i]),
                ),
              ),
            if (!loading && allRows.length > visibleDayCount)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: OutlinedButton(
                    onPressed: () => setState(() => visibleDayCount = math.min(visibleDayCount + 1, allRows.length)),
                    child: Text('Load more unlocks (${allRows.length - visibleDayCount} left)'),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 34)),
          ],
        ),
      ),
    );
  }
}

class CalendarDayCard extends StatelessWidget {
  final Map<String, dynamic> day;

  const CalendarDayCard({super.key, required this.day});

  @override
  Widget build(BuildContext context) {
    final events = asList(day['events']);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(formatDate(day['date']), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(color: AppColors.primary.withOpacity(0.10), borderRadius: BorderRadius.circular(999)),
                child: Text('${safeNum(day['count']).toInt()} events', style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w900, fontSize: 12)),
              ),
              const SizedBox(width: 8),
              Text(safeString(day['total_tokens_usd_fmt'], '\$0.00'), style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 12),
          for (final e in events)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: MiniEventRow(event: e),
            ),
        ],
      ),
    );
  }
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController controller = TextEditingController();
  Timer? debounce;
  bool loading = true;
  String error = '';
  List<Map<String, dynamic>> tokens = [];
  List<Map<String, dynamic>> allTokens = [];

  @override
  void initState() {
    super.initState();
    loadTokens();
    controller.addListener(search);
  }

  @override
  void dispose() {
    debounce?.cancel();
    controller.dispose();
    super.dispose();
  }

  Future<void> loadTokens() async {
    setState(() {
      loading = true;
      error = '';
    });

    final data = await ApiService.getTokenPage(page: 1, pageSize: 10, ttl: const Duration(hours: 1));
    var rows = asList(data['tokens'] ?? data['items']);

    if (rows.isEmpty) {
      final searchData = await ApiService.getJsonCachedOrEmpty('/search?q=&limit=10', ttl: const Duration(minutes: 15));
      rows = tokensFromEnvelope(searchData);
    }

    if (!mounted) return;
    setState(() {
      allTokens = rows;
      tokens = rows;
      loading = false;
      error = '';
    });
  }

  void search() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 180), () async {
      final q = controller.text.trim().toLowerCase();
      if (q.isEmpty) {
        if (!mounted) return;
        setState(() => tokens = allTokens);
        return;
      }

      final local = allTokens.where((t) {
        final text = [
          t['name'],
          t['symbol'],
          t['slug'],
          t['coingecko_id'],
          t['identifier'],
          t['id'],
        ].map((e) => safeString(e).toLowerCase()).join(' ');
        return text.contains(q);
      }).toList();

      if (mounted) setState(() => tokens = local);

      // Remote search only after local first paint; keeps the search page fast.
      if (q.length >= 2) {
        final remote = await ApiService.getJsonCachedOrEmpty(
          '/search?q=${Uri.encodeComponent(q)}&limit=20',
          ttl: const Duration(minutes: 5),
        );
        final remoteRows = tokensFromEnvelope(remote);
        if (!mounted || controller.text.trim().toLowerCase() != q) return;
        if (remoteRows.isNotEmpty) setState(() => tokens = remoteRows);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: LoadingState(message: 'Loading search...'));
    if (error.isNotEmpty) return Scaffold(body: ErrorState(title: 'Search failed', message: error, onRetry: loadTokens));

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: AppHeader(title: 'Search', subtitle: 'Find tokens by name, symbol, or CoinGecko ID')),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: TextField(
                controller: controller,
                decoration: InputDecoration(
                  hintText: 'Search token...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
                ),
              ),
            ),
          ),
          if (tokens.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: EmptyState(message: 'No tokens found. If this is first launch, choose background refresh on the start screen and try again.'),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 34),
              sliver: SliverLayoutBuilder(
                builder: (context, c) {
                  final width = c.crossAxisExtent;
                  final columns = width >= 1320
                      ? 4
                      : width >= 980
                          ? 3
                          : width >= 650
                              ? 2
                              : 1;

                  return SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      mainAxisExtent: width < 650 ? 188 : 178,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => RepaintBoundary(
                        key: ValueKey(tokenIdentifier(tokens[i])),
                        child: TokenListCard(token: tokens[i], animationDelayMs: (i % 20) * 40, onTap: () => openTokenDetail(context, tokens[i])),
                      ),
                      childCount: tokens.length,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class PortfolioPage extends StatefulWidget {
  const PortfolioPage({super.key});

  @override
  State<PortfolioPage> createState() => _PortfolioPageState();
}

class _PortfolioPageState extends State<PortfolioPage> {
  bool loading = true;
  String error = '';
  Map<String, dynamic> data = {};

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      setState(() {
        loading = true;
        error = '';
      });
      final res = await ApiService.getJson('/portfolio');
      setState(() {
        data = res;
        loading = false;
      });
    } catch (e) {
      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  Future<void> addHolding() async {
    final idController = TextEditingController();
    final amountController = TextEditingController();
    final avgController = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Holding'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: idController, decoration: const InputDecoration(labelText: 'Token identifier, e.g. bitcoin')),
            TextField(controller: amountController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount')),
            TextField(controller: avgController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Average buy price')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
        ],
      ),
    );

    if (ok != true) return;

    await ApiService.postJson('/portfolio', {
      'identifier': idController.text.trim(),
      'amount': safeNum(amountController.text),
      'average_buy_price': safeNum(avgController.text),
    });

    await load();
  }

  Future<void> remove(String id) async {
    await ApiService.deleteJson('/portfolio/${Uri.encodeComponent(id)}');
    await load();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: LoadingState(message: 'Loading portfolio...'));
    if (error.isNotEmpty) return Scaffold(body: ErrorState(title: 'Portfolio failed', message: error, onRetry: load));

    final items = asList(data['items']);

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addHolding,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add'),
      ),
      body: RefreshIndicator(
        onRefresh: load,
        child: CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: AppHeader(title: 'Portfolio', subtitle: 'Track holdings, value, and PnL')),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final columns = c.maxWidth >= 900 ? 3 : 1;
                    return GridView.count(
                      crossAxisCount: columns,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: c.maxWidth >= 900 ? 2.4 : 2.8,
                      children: [
                        StatCard(title: 'Total Value', value: safeString(data['total_value_usd_fmt'], '\$0.00'), icon: Icons.account_balance_wallet_rounded, color: AppColors.primary),
                        StatCard(title: 'Total Cost', value: safeString(data['total_cost_usd_fmt'], '\$0.00'), icon: Icons.receipt_long_rounded, color: AppColors.info),
                        StatCard(title: 'Total PnL', value: safeString(data['total_pnl_usd_fmt'], '\$0.00'), icon: Icons.trending_up_rounded, color: safeNum(data['total_pnl_usd']) >= 0 ? AppColors.unlocked : AppColors.red),
                      ],
                    );
                  },
                ),
              ),
            ),
            if (items.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: EmptyState(message: 'No portfolio holdings yet.'),
                ),
              )
            else
              SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) => PortfolioHoldingCard(item: items[i], onRemove: remove),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ),
      ),
    );
  }
}

class PortfolioHoldingCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final ValueChanged<String> onRemove;

  const PortfolioHoldingCard({
    super.key,
    required this.item,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final token = asMap(item['token']);
    final symbol = tokenSymbolFrom(token);
    final id = safeString(item['identifier'], safeString(token['coingecko_id']));

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: appCardDecoration(),
        child: Row(
          children: [
            TokenLogo(url: safeString(token['logo']), symbol: symbol, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(safeString(token['name'], id), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  Text('${safeNum(item['amount']).toStringAsFixed(4)} $symbol • ${safeString(item['price_fmt'], '\$0.00')}', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(safeString(item['value_usd_fmt'], '\$0.00'), style: TextStyle(fontWeight: FontWeight.w900, color: dashboardTextColor())),
                Text(safeString(item['pnl_usd_fmt'], '\$0.00'), style: TextStyle(fontWeight: FontWeight.w900, color: safeNum(item['pnl_usd']) >= 0 ? AppColors.unlocked : AppColors.red)),
              ],
            ),
            IconButton(onPressed: () => onRemove(id), icon: const Icon(Icons.delete_outline_rounded, color: AppColors.red)),
          ],
        ),
      ),
    );
  }
}

class WatchlistPage extends StatefulWidget {
  const WatchlistPage({super.key});

  @override
  State<WatchlistPage> createState() => _WatchlistPageState();
}

class _WatchlistPageState extends State<WatchlistPage> {
  bool loading = true;
  String error = '';
  List<Map<String, dynamic>> tokens = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      setState(() {
        loading = true;
        error = '';
      });
      final res = await ApiService.getJson('/watchlist');
      final raw = asList(res['tokens']);
      final list = raw.map((e) {
        final t = asMap(e['token']);
        if (t.isNotEmpty) return {...t, 'identifier': t['coingecko_id'], 'price_raw': asMap(e['live_market_data'])['price_raw'], 'price': asMap(e['live_market_data'])['price']};
        return e;
      }).toList();

      setState(() {
        tokens = list;
        loading = false;
      });
    } catch (e) {
      setState(() {
        error = e.toString();
        loading = false;
      });
    }
  }

  Future<void> add() async {
    final c = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add to Watchlist'),
        content: TextField(controller: c, decoration: const InputDecoration(labelText: 'Token identifier, e.g. bitcoin')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
        ],
      ),
    );

    if (ok != true || c.text.trim().isEmpty) return;
    await ApiService.postJson('/watchlist', {'identifier': c.text.trim()});
    await load();
  }

  Future<void> remove(String id) async {
    await ApiService.deleteJson('/watchlist/${Uri.encodeComponent(id)}');
    await load();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: LoadingState(message: 'Loading watchlist...'));
    if (error.isNotEmpty) return Scaffold(body: ErrorState(title: 'Watchlist failed', message: error, onRetry: load));

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: add, icon: const Icon(Icons.add_rounded), label: const Text('Add')),
      body: RefreshIndicator(
        onRefresh: load,
        child: CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: AppHeader(title: 'Watchlist', subtitle: 'Track coins you care about')),
            if (tokens.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: EmptyState(message: 'No watchlist tokens yet.'),
                ),
              )
            else
              SliverList.builder(
                itemCount: tokens.length,
                itemBuilder: (context, i) {
                  final token = tokens[i];
                  final id = tokenIdentifier(token);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: appCardDecoration(),
                      child: Row(
                        children: [
                          TokenLogo(url: safeString(token['logo']), symbol: tokenSymbolFrom(token), size: 44),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(safeString(token['name'], id), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                                Text('${tokenSymbolFrom(token)} • ${formatPrice(token['price_raw'] ?? token['price'])}', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                          IconButton(onPressed: () => openTokenDetail(context, token), icon: const Icon(Icons.open_in_new_rounded)),
                          IconButton(onPressed: () => remove(id), icon: const Icon(Icons.delete_outline_rounded, color: AppColors.red)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final int animationDelayMs;
  final bool loading;

  const StatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.animationDelayMs = 0,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return _FadeSlideIn(
      delayMs: animationDelayMs,
      child: Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: Row(
        children: [
          Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(color: color.withOpacity(0.12), borderRadius: BorderRadius.circular(16)),
            child: _PulseIcon(icon: icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: dashboardMutedTextColor(), fontSize: 12.5, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                loading
                    ? const _SkeletonBox(height: 19, width: 84)
                    : _CountUp(value: value, maxLines: 4, overflow: TextOverflow.visible, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: dashboardTextColor())),
              ],
            ),
          ),
        ],
      ),
    ));
  }
}

class AppChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  final bool compact;

  const AppChip({
    super.key,
    required this.label,
    required this.color,
    required this.icon,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 5 : 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.11),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 9 : 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: compact ? 10.5 : 12, fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}

class ChangePill extends StatelessWidget {
  final double change;
  final bool onDark;

  const ChangePill({
    super.key,
    required this.change,
    this.onDark = false,
  });

  @override
  Widget build(BuildContext context) {
    final positive = change >= 0;
    final color = positive ? AppColors.unlocked : AppColors.red;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withOpacity(0.12) : color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(positive ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, color: onDark ? Colors.white : color, size: 13),
          const SizedBox(width: 3),
          Text('${change.toStringAsFixed(2)}%', style: TextStyle(color: onDark ? Colors.white : color, fontWeight: FontWeight.w900, fontSize: 12)),
        ],
      ),
    );
  }
}

class SupplyMiniBars extends StatelessWidget {
  final double unlockedPct;
  final double lockedPct;
  final double unclassifiedPct;
  final bool labels;

  const SupplyMiniBars({
    super.key,
    required this.unlockedPct,
    required this.lockedPct,
    required this.unclassifiedPct,
    this.labels = true,
  });

  @override
  Widget build(BuildContext context) {
    final unlockedFlex = math.max(0, (unlockedPct * 100).round());
    final lockedFlex = math.max(0, (lockedPct * 100).round());
    final unclassifiedFlex = math.max(0, (unclassifiedPct * 100).round());
    final hasAny = unlockedFlex + lockedFlex + unclassifiedFlex > 0;
    if (!hasAny) return const SizedBox.shrink();

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 9,
            child: Row(
              children: [
                if (unlockedFlex > 0) Expanded(flex: unlockedFlex, child: Container(color: AppColors.unlocked)),
                if (lockedFlex > 0) Expanded(flex: lockedFlex, child: Container(color: AppColors.locked)),
                if (unclassifiedFlex > 0) Expanded(flex: unclassifiedFlex, child: Container(color: AppColors.unclassified)),
              ],
            ),
          ),
        ),
        if (labels) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(child: Text('Unlocked ${formatPercent(unlockedPct)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.unlocked, fontSize: 11.5, fontWeight: FontWeight.w800))),
              Expanded(child: Text('Locked ${formatPercent(lockedPct)}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.locked, fontSize: 11.5, fontWeight: FontWeight.w800))),
              if (unclassifiedPct > 0)
                Expanded(child: Text('Unclass ${formatPercent(unclassifiedPct)}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: const TextStyle(color: AppColors.unclassified, fontSize: 11.5, fontWeight: FontWeight.w800))),
            ],
          ),
        ],
      ],
    );
  }
}

class TokenLogo extends StatelessWidget {
  final String url;
  final String symbol;
  final double size;
  final String heroTag;

  const TokenLogo({
    super.key,
    required this.url,
    required this.symbol,
    required this.size,
    this.heroTag = '',
  });

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppColors.headerMid, AppColors.primary], begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(size * 0.35),
      ),
      child: Center(
        child: Text(
          symbol.isEmpty ? '?' : symbol.substring(0, math.min(symbol.length, 2)).toUpperCase(),
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: size * 0.32),
        ),
      ),
    );

    Widget logo;
    if (url.isEmpty) {
      logo = fallback;
    } else {
      logo = ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.35),
        child: CachedNetworkImage(
          imageUrl: url,
          width: size,
          height: size,
          fit: BoxFit.cover,
          placeholder: (_, __) => _SkeletonBox(height: size, width: size),
          errorWidget: (_, __, ___) => fallback,
          memCacheWidth: (size * 3).round(),
          memCacheHeight: (size * 3).round(),
        ),
      );
    }

    if (heroTag.isEmpty) return logo;
    return Hero(
      tag: heroTag,
      flightShuttleBuilder: (context, animation, direction, fromContext, toContext) {
        return ScaleTransition(scale: animation.drive(Tween<double>(begin: 0.92, end: 1.0)), child: logo);
      },
      child: logo,
    );
  }
}


class TinyTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const TinyTab({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : dashboardSoftCardColor(),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? AppColors.primary : dashboardBorderColor()),
        ),
        child: Text(label, style: TextStyle(color: active ? Colors.white : dashboardTextColor(), fontSize: 12, fontWeight: FontWeight.w900)),
      ),
    );
  }
}

class LoadingState extends StatelessWidget {
  final String message;
  final bool compact;

  const LoadingState({
    super.key,
    required this.message,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final child = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 14),
        Text(message, textAlign: TextAlign.center, style: TextStyle(color: dashboardTextColor(), fontWeight: FontWeight.w900)),
      ],
    );

    if (compact) return Center(child: child);

    return Center(
      child: Container(width: 420, margin: const EdgeInsets.all(16), padding: const EdgeInsets.all(24), decoration: appCardDecoration(), child: child),
    );
  }
}

class ErrorState extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onRetry;

  const ErrorState({
    super.key,
    required this.title,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 560,
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        decoration: appCardDecoration(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 50, color: AppColors.red),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.greyText, height: 1.4)),
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('Try Again')),
          ],
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final String message;

  const EmptyState({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: dashboardSoftCardColor(), borderRadius: BorderRadius.circular(18), border: Border.all(color: dashboardBorderColor())),
      child: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800)),
    );
  }
}

class PieSegment {
  final String label;
  final double pct;
  final Color color;

  PieSegment({required this.label, required this.pct, required this.color});
}

class SupplyDonutPainter extends CustomPainter {
  final List<PieSegment> segments;
  final double progress;

  SupplyDonutPainter({required this.segments, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.min(size.width, size.height) * 0.11;
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final bg = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, bg);

    final total = segments.fold<double>(0, (sum, s) => sum + math.max(0, s.pct));
    if (total <= 0) return;

    var start = -math.pi / 2;

    for (final segment in segments) {
      if (segment.pct <= 0) continue;
      final sweep = 2 * math.pi * (segment.pct / total) * progress;

      final paint = Paint()
        ..color = segment.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(rect, start, math.max(0, sweep - 0.035), false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant SupplyDonutPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.segments != segments;
  }
}

class SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final double progress;

  SparklinePainter({required this.values, required this.color, this.progress = 1});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    final clampedProgress = progress.clamp(0.0, 1.0).toDouble();
    final drawCount = math.max(2, (values.length * clampedProgress).ceil());
    final drawValues = values.take(drawCount).toList();

    final minY = values.reduce(math.min);
    final maxY = values.reduce(math.max);
    final range = maxY - minY == 0 ? 1 : maxY - minY;

    Offset map(int i, double y) {
      final x = i / (values.length - 1) * size.width;
      final yy = size.height - ((y - minY) / range) * size.height;
      return Offset(x, yy);
    }

    final path = Path();
    path.moveTo(map(0, drawValues.first).dx, map(0, drawValues.first).dy);

    for (int i = 1; i < drawValues.length; i++) {
      final p = map(i, drawValues[i]);
      path.lineTo(p.dx, p.dy);
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withOpacity(0.18), color.withOpacity(0.02)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant SparklinePainter oldDelegate) {
    return oldDelegate.values != values || oldDelegate.color != color || oldDelegate.progress != progress;
  }
}

class EmptySparklinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), paint);
  }

  @override
  bool shouldRepaint(covariant EmptySparklinePainter oldDelegate) => false;
}

class PriceLinePainter extends CustomPainter {
  final List<Offset> points;
  final double progress;
  final Color lineColor;

  PriceLinePainter({required this.points, this.progress = 1, this.lineColor = AppColors.primary});

  @override
  void paint(Canvas canvas, Size size) {
    final padding = const EdgeInsets.fromLTRB(8, 16, 12, 28);
    final chart = Rect.fromLTWH(padding.left, padding.top, size.width - padding.horizontal, size.height - padding.vertical);

    if (points.length < 2 || chart.width <= 0 || chart.height <= 0) return;

    final clampedProgress = progress.clamp(0.0, 1.0).toDouble();
    final drawCount = math.max(2, (points.length * clampedProgress).ceil());
    final visiblePoints = points.take(drawCount).toList();

    final gridPaint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1;

    for (var i = 0; i <= 4; i++) {
      final y = chart.top + chart.height * i / 4;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
    }

    final minX = points.map((p) => p.dx).reduce(math.min);
    final maxX = points.map((p) => p.dx).reduce(math.max);
    final minY = points.map((p) => p.dy).reduce(math.min);
    final maxY = points.map((p) => p.dy).reduce(math.max);

    final yRange = maxY - minY == 0 ? 1 : maxY - minY;
    final xRange = maxX - minX == 0 ? 1 : maxX - minX;

    Offset mapPoint(Offset p) {
      final x = chart.left + ((p.dx - minX) / xRange) * chart.width;
      final y = chart.bottom - ((p.dy - minY) / yRange) * chart.height;
      return Offset(x, y);
    }

    final path = Path();
    final first = mapPoint(visiblePoints.first);
    path.moveTo(first.dx, first.dy);

    for (final p in visiblePoints.skip(1)) {
      final mp = mapPoint(p);
      path.lineTo(mp.dx, mp.dy);
    }

    final fillPath = Path.from(path)
      ..lineTo(chart.right, chart.bottom)
      ..lineTo(chart.left, chart.bottom)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [lineColor.withOpacity(0.22), lineColor.withOpacity(0.02)],
        ).createShader(chart),
    );

    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(colors: [lineColor.withOpacity(0.75), lineColor]).createShader(chart)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(mapPoint(visiblePoints.last), 4, Paint()..color = lineColor);

    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    void label(String text, Offset position) {
      textPainter.text = TextSpan(
        text: text,
        style: const TextStyle(color: AppColors.greyText, fontSize: 11, fontWeight: FontWeight.w700),
      );
      textPainter.layout();
      textPainter.paint(canvas, position);
    }

    label(formatPrice(maxY), Offset(chart.left, chart.top - 14));
    label(formatPrice(minY), Offset(chart.left, chart.bottom + 6));
    label(formatPrice(points.last.dy), Offset(math.max(chart.left, chart.right - 86), chart.top - 14));
  }

  @override
  bool shouldRepaint(covariant PriceLinePainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.progress != progress || oldDelegate.lineColor != lineColor;
  }
}

void showInfoBottomSheet(BuildContext context, {required String title, required String body}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return Container(
        margin: const EdgeInsets.all(12),
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        decoration: appCardDecoration(radius: 28),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900))),
                    IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                  ],
                ),
                const SizedBox(height: 10),
                Text(body, style: const TextStyle(color: AppColors.greyText, height: 1.5, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      );
    },
  );
}