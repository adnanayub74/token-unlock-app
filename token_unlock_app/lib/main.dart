// =====================================================
// TOKEN UNLOCK — COMPLETE FIXED MAIN.DART
// Generated from your uploaded draft. All imports are kept at the top,
// duplicate pasted sections are removed, and missing shared helpers are added.
// =====================================================

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
// =====================================================
// SECTION 00 — APP ENTRY POINT
// Purpose: Complete main.dart launcher for Token Unlock.
// =====================================================

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TokenUnlockApp());
}


// Compatibility alias for older Flutter widget tests that still call MyApp.
class MyApp extends TokenUnlockApp {
  const MyApp({super.key});
}

class TokenUnlockApp extends StatelessWidget {
  const TokenUnlockApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Token Unlock',
          themeMode: AppThemeController.instance.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.light,
            colorSchemeSeed: AppColors.primary,
            scaffoldBackgroundColor: const Color(0xFFF5F7FB),
            fontFamily: 'Roboto',
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorSchemeSeed: AppColors.primary,
            scaffoldBackgroundColor: AppColors.background,
            fontFamily: 'Roboto',
          ),
          home: const MainShell(),
        );
      },
    );
  }
}
// It can also be pasted below imports in lib/main.dart if your project is still monolithic.


// =====================================================
// SECTION A1 — GLOBAL SAFE DATA HELPERS
// Purpose: These helpers are used across Dashboard, Unlock Data, News,
// and Calendar screens. They fix the missing-method errors such as
// safeString(), safeNum(), pickFirstValue(), asList(), and asMap().
// =====================================================

dynamic pickFirstValue(
  Iterable<dynamic> values, [
  dynamic fallback,
]) {
  for (final value in values) {
    if (value == null) continue;

    if (value is String) {
      final s = value.trim();
      if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') continue;
      return value;
    }

    if (value is Iterable && value.isEmpty) continue;
    if (value is Map && value.isEmpty) continue;

    return value;
  }

  return fallback;
}

String safeString(
  dynamic value, [
  String fallback = '',
]) {
  if (value == null) return fallback;

  final s = value.toString().trim();

  if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') {
    return fallback;
  }

  return s;
}

double safeNum(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();

  var s = value.toString().trim();

  if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') return 0;

  var negative = false;
  if (s.startsWith('(') && s.endsWith(')')) {
    negative = true;
    s = s.substring(1, s.length - 1);
  }

  s = s
      .replaceAll(',', '')
      .replaceAll('\$', '')
      .replaceAll('%', '')
      .trim();

  final leadingCompact = RegExp(
    r'^(-?\d+(?:\.\d+)?)\s*([kmbt])\b',
    caseSensitive: false,
  ).firstMatch(s);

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

    final out = number * mult;
    return negative ? -out : out;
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

  final out = (double.tryParse(s) ?? 0) * multiplier;
  return negative ? -out : out;
}

Map<String, dynamic> asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

Map<String, dynamic> nestedMap(dynamic value) => asMap(value);

List<Map<String, dynamic>> asList(dynamic value) {
  if (value is! List) return <Map<String, dynamic>>[];

  return value
      .where((item) => item != null)
      .map(
        (item) => item is Map
            ? Map<String, dynamic>.from(item)
            : <String, dynamic>{'value': item},
      )
      .where((item) => item.isNotEmpty)
      .toList();
}

// =====================================================
// SECTION A2 — TOKEN / COIN NORMALIZATION HELPERS
// Purpose: Stable token IDs, prices, unlock values, percentages,
// sort labels, and display strings used by Dashboard and Unlock Data.
// =====================================================

String tokenIdentifier(Map<String, dynamic> token) {
  return safeString(
    token['identifier'],
    safeString(
      token['coingecko_id'],
      safeString(
        token['coin_id'],
        safeString(
          token['token_id'],
          safeString(
            token['id'],
            safeString(
              token['slug'],
              safeString(token['symbol']).toLowerCase(),
            ),
          ),
        ),
      ),
    ),
  );
}

String tokenSymbolFrom(Map<String, dynamic> token) {
  return safeString(
    token['symbol'],
    safeString(
      token['ticker'],
      safeString(token['token_symbol']),
    ),
  ).toUpperCase();
}

String sortApiValue(String sort) {
  switch (sort) {
    case 'price':
      return 'price';
    case 'unlock_value':
    case 'unlockValue':
      return 'unlock_value';
    case 'next_unlock':
    case 'nextUnlock':
      return 'next_unlock';
    case 'change_24h':
    case 'change24h':
      return 'change_24h';
    case 'pct_unlocking':
    case 'percent_unlocking':
      return 'pct_unlocking';
    case 'rank':
    default:
      return 'rank';
  }
}

String sortChipLabel(String sort) {
  switch (sortApiValue(sort)) {
    case 'price':
      return 'Price';
    case 'unlock_value':
      return 'Unlock Value';
    case 'next_unlock':
      return 'Next Unlock';
    case 'change_24h':
      return '24h Change';
    case 'pct_unlocking':
      return '% Unlocking';
    case 'rank':
    default:
      return 'Rank';
  }
}

double coinPriceValue(Map<String, dynamic> coin) {
  return safeNum(
    pickFirstValue([
      coin['price_raw'],
      coin['current_price'],
      coin['price'],
      coin['price_usd'],
      coin['market_price'],
      coin['last_price'],
    ]),
  );
}

double coinChange24hValue(Map<String, dynamic> coin) {
  return safeNum(
    pickFirstValue([
      coin['change_24h'],
      coin['price_change_percentage_24h'],
      coin['price_change_24h'],
      coin['percent_change_24h'],
      coin['changePercent24Hr'],
      coin['change'],
    ]),
  );
}

double coinUnlockUsd(Map<String, dynamic> coin) {
  return safeNum(
    pickFirstValue([
      coin['unlock_value'],
      coin['unlock_value_usd'],
      coin['unlock_usd'],
      coin['total_usd'],
      coin['total_usd_fmt'],
      coin['unlock_day_dollar_value'],
      coin['unlock_day_dollar_value_fmt'],
      coin['current_value_usd'],
      coin['current_value_usd_fmt'],
      coin['usd_value'],
      coin['usd_value_fmt'],
      coin['value_usd'],
      coin['value_usd_fmt'],
      coin['total_value_usd'],
      coin['total_value_usd_fmt'],
    ]),
  );
}

String coinUnlockUsdFmt(Map<String, dynamic> coin) {
  final direct = safeString(
    pickFirstValue([
      coin['unlock_value_fmt'],
      coin['unlock_usd_fmt'],
      coin['total_usd_fmt'],
      coin['unlock_day_dollar_value_fmt'],
      coin['current_value_usd_fmt'],
      coin['usd_value_fmt'],
      coin['value_usd_fmt'],
      coin['total_value_usd_fmt'],
    ]),
  );

  if (direct.isNotEmpty && direct != '0') return direct;

  return formatMoney(coinUnlockUsd(coin));
}

DateTime? coinNextUnlockDate(Map<String, dynamic> coin) {
  return _parseDateTime(
    pickFirstValue([
      coin['next_unlock_date'],
      coin['nextUnlockDate'],
      coin['next_unlock'],
      coin['unlock_date'],
      coin['date'],
      coin['timestamp'],
      coin['time'],
    ]),
  );
}

int coinNextUnlockSortValue(Map<String, dynamic> coin) {
  final date = coinNextUnlockDate(coin);

  if (date == null) {
    return DateTime(2999).millisecondsSinceEpoch;
  }

  return date.millisecondsSinceEpoch;
}

double coinPctUnlocking(Map<String, dynamic> coin) {
  return safeNum(
    pickFirstValue([
      coin['pct_unlocking'],
      coin['percent_unlocking'],
      coin['percentage_unlocking'],
      coin['unlock_percent'],
      coin['unlock_percentage'],
      coin['percentage_unlocked'],
      coin['unlocked_percent'],
      coin['tokens_unlock_percent'],
    ]),
  );
}

// =====================================================
// SECTION A2B — DASHBOARD / FORMAT / FEAR HELPERS
// Purpose: Extra global helpers required by dashboard widgets.
// These fix formatPercent, formatTokens, rank, unlock summary,
// Fear & Greed, and dashboard sorting compile errors.
// =====================================================

String formatPercent(
  dynamic value, {
  int decimals = 2,
}) {
  var n = safeNum(value);

  // Most UI bars store percentages as 0.0-1.0 fractions.
  // Alert thresholds and backend fields may already be 0-100.
  if (n.abs() <= 1 && n != 0) {
    n *= 100;
  }

  final abs = n.abs();
  final precision = abs >= 100 || abs == 0 ? 0 : decimals;
  return '${_trimFixed(n, precision)}%';
}

String formatTokens(
  dynamic value, [
  String symbol = '',
]) {
  final n = safeNum(value);
  final sign = n < 0 ? '-' : '';
  final abs = n.abs();

  String number;
  if (abs >= 1e12) {
    number = '${_trimFixed(abs / 1e12, 2)}T';
  } else if (abs >= 1e9) {
    number = '${_trimFixed(abs / 1e9, 2)}B';
  } else if (abs >= 1e6) {
    number = '${_trimFixed(abs / 1e6, 2)}M';
  } else if (abs >= 1e3) {
    number = '${_trimFixed(abs / 1e3, 2)}K';
  } else if (abs >= 1) {
    number = _trimFixed(abs, 2);
  } else if (abs > 0) {
    number = _trimFixed(abs, 6);
  } else {
    number = '0';
  }

  final cleanSymbol = symbol.trim().toUpperCase();
  return cleanSymbol.isEmpty ? '$sign$number' : '$sign$number $cleanSymbol';
}

int coinRankValue(
  Map<String, dynamic> coin, [
  int fallback = 0,
]) {
  final parsed = safeNum(
    pickFirstValue([
      coin['rank'],
      coin['cmc_rank'],
      coin['market_cap_rank'],
      coin['marketCapRank'],
      coin['ranking'],
    ]),
  ).toInt();

  if (parsed > 0) return parsed;
  return fallback > 0 ? fallback : 0;
}

bool coinHasUpcomingUnlock(Map<String, dynamic> coin) {
  final date = coinNextUnlockDate(coin);

  if (date != null) {
    final local = date.toLocal();
    if (local.isAfter(DateTime.now().subtract(const Duration(days: 1)))) {
      return true;
    }
  }

  return coinUnlockUsd(coin) > 0 || coinPctUnlocking(coin) > 0;
}

double unlockSummaryUsd(
  Map<String, dynamic> summary,
  String key,
) {
  final normalized = key.toLowerCase();
  final aliases = <String>{
    normalized,
    normalized.replaceAll('_', ''),
    normalized.replaceAll('_', '-'),
  };

  if (normalized == 'today') {
    aliases.addAll(['today_usd', 'today_unlocks', 'today_unlocks_usd', 'today_value', 'today_value_usd']);
  } else if (normalized == 'seven_day' || normalized == '7d') {
    aliases.addAll(['7d', 'sevenDay', 'seven_day_usd', 'seven_day_unlocks', 'seven_day_unlocks_usd', 'week', 'week_usd']);
  } else if (normalized == 'thirty_day' || normalized == '30d') {
    aliases.addAll(['30d', 'thirtyDay', 'thirty_day_usd', 'thirty_day_unlocks', 'thirty_day_unlocks_usd', 'month', 'month_usd']);
  }

  for (final alias in aliases) {
    final value = summary[alias];

    if (value is Map) {
      final n = safeNum(
        pickFirstValue([
          value['unlock_value_usd'],
          value['unlock_value'],
          value['usd_value'],
          value['value_usd'],
          value['total_usd'],
          value['total'],
          value['value'],
          value['amount'],
        ]),
      );
      if (n != 0) return n;
    } else {
      final n = safeNum(value);
      if (n != 0) return n;
    }
  }

  // Some APIs return summary under a nested object.
  for (final containerKey in ['summary', 'data', 'totals', 'unlock_summary']) {
    final nested = asMap(summary[containerKey]);
    if (nested.isNotEmpty) {
      final n = unlockSummaryUsd(nested, key);
      if (n != 0) return n;
    }
  }

  return 0;
}

int fearScore(Map<String, dynamic> data) {
  final direct = safeNum(
    pickFirstValue([
      data['value'],
      data['score'],
      data['fear_greed_score'],
      data['fearGreedScore'],
      data['fng_value'],
      data['current'],
    ]),
  ).round();

  if (direct > 0) return direct.clamp(0, 100).toInt();

  final nested = asMap(
    pickFirstValue([
      data['fear_greed'],
      data['fearGreed'],
      data['latest'],
      data['now'],
    ]),
  );
  if (nested.isNotEmpty) return fearScore(nested);

  final history = fearHistoryFromEnvelope(data);
  if (history.isNotEmpty) return fearHistoryScore(history.first);

  return 0;
}

String fearLabelFromScore(dynamic value) {
  final score = safeNum(value).round();

  if (score <= 0) return 'N/A';
  if (score <= 24) return 'Extreme Fear';
  if (score <= 49) return 'Fear';
  if (score <= 54) return 'Neutral';
  if (score <= 74) return 'Greed';
  return 'Extreme Greed';
}

String fearClassification(Map<String, dynamic> data) {
  final direct = safeString(
    pickFirstValue([
      data['classification'],
      data['value_classification'],
      data['label'],
      data['sentiment'],
      data['status'],
    ]),
  );

  if (direct.isNotEmpty) return direct;

  final nested = asMap(
    pickFirstValue([
      data['fear_greed'],
      data['fearGreed'],
      data['latest'],
      data['now'],
    ]),
  );

  if (nested.isNotEmpty) {
    final nestedLabel = fearClassification(nested);
    if (nestedLabel != 'N/A') return nestedLabel;
  }

  return fearLabelFromScore(fearScore(data));
}

List<Map<String, dynamic>> fearHistoryFromEnvelope(Map<String, dynamic> data) {
  for (final key in ['history', 'data', 'values', 'items', 'results']) {
    final rows = asList(data[key]);
    if (rows.isNotEmpty) return rows;
  }

  final nested = asMap(
    pickFirstValue([
      data['fear_greed'],
      data['fearGreed'],
      data['index'],
    ]),
  );

  if (nested.isNotEmpty) {
    for (final key in ['history', 'data', 'values', 'items', 'results']) {
      final rows = asList(nested[key]);
      if (rows.isNotEmpty) return rows;
    }
  }

  return <Map<String, dynamic>>[];
}

int fearHistoryScore(Map<String, dynamic> row) {
  return safeNum(
    pickFirstValue([
      row['value'],
      row['score'],
      row['fear_greed_score'],
      row['fng_value'],
      row['index'],
    ]),
  ).round().clamp(0, 100).toInt();
}

List<Map<String, dynamic>> sortDashboardRows(
  List<Map<String, dynamic>> rows,
  String sort,
) {
  final sorted = List<Map<String, dynamic>>.from(rows);

  int compareDesc(double a, double b) => b.compareTo(a);

  sorted.sort((a, b) {
    switch (sortApiValue(sort)) {
      case 'price':
        return compareDesc(coinPriceValue(a), coinPriceValue(b));
      case 'unlock_value':
        return compareDesc(coinUnlockUsd(a), coinUnlockUsd(b));
      case 'next_unlock':
        return coinNextUnlockSortValue(a).compareTo(coinNextUnlockSortValue(b));
      case 'change_24h':
        return compareDesc(coinChange24hValue(a), coinChange24hValue(b));
      case 'pct_unlocking':
        return compareDesc(coinPctUnlocking(a), coinPctUnlocking(b));
      case 'rank':
      default:
        final ar = coinRankValue(a);
        final br = coinRankValue(b);
        if (ar == 0 && br == 0) {
          return safeString(a['name']).compareTo(safeString(b['name']));
        }
        if (ar == 0) return 1;
        if (br == 0) return -1;
        return ar.compareTo(br);
    }
  });

  return sorted;
}

// =====================================================
// SECTION A3 — FORMAT HELPERS
// Purpose: Money, price, date, and relative time labels.
// =====================================================

String formatPrice(dynamic value) {
  final n = safeNum(value);

  if (n == 0) return '\$0.00';

  final abs = n.abs();

  if (abs >= 1000) return '\$${_trimFixed(n, 2)}';
  if (abs >= 1) return '\$${_trimFixed(n, 2)}';
  if (abs >= 0.01) return '\$${_trimFixed(n, 4)}';
  if (abs >= 0.0001) return '\$${_trimFixed(n, 6)}';

  return '\$${_trimFixed(n, 8)}';
}

String formatMoney(dynamic value) {
  final n = safeNum(value);
  final sign = n < 0 ? '-' : '';
  final abs = n.abs();

  if (abs >= 1e12) return '$sign\$${_trimFixed(abs / 1e12, 2)}T';
  if (abs >= 1e9) return '$sign\$${_trimFixed(abs / 1e9, 2)}B';
  if (abs >= 1e6) return '$sign\$${_trimFixed(abs / 1e6, 2)}M';
  if (abs >= 1e3) return '$sign\$${_trimFixed(abs / 1e3, 2)}K';

  return '$sign\$${_trimFixed(abs, 2)}';
}

String formatDate(dynamic value) {
  final date = _parseDateTime(value);

  if (date == null) return safeString(value, '—');

  final local = date.toLocal();
  final y = local.year.toString().padLeft(4, '0');
  final m = local.month.toString().padLeft(2, '0');
  final d = local.day.toString().padLeft(2, '0');

  return '$y-$m-$d';
}

String updatedAgo(DateTime? time) {
  if (time == null) return 'Not updated';
  return 'Updated ${timeAgoFrom(time)}';
}

String timeAgoFrom(dynamic value) {
  final date = _parseDateTime(value);

  if (date == null) return safeString(value);

  final diff = DateTime.now().difference(date.toLocal());

  if (diff.inSeconds < 45) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';

  final weeks = diff.inDays ~/ 7;
  if (weeks < 5) return '${weeks}w ago';

  return formatDate(date);
}

String _trimFixed(double value, int decimals) {
  var out = value.toStringAsFixed(decimals);

  while (out.contains('.') && out.endsWith('0')) {
    out = out.substring(0, out.length - 1);
  }

  if (out.endsWith('.')) {
    out = out.substring(0, out.length - 1);
  }

  return out;
}

DateTime? _parseDateTime(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;

  if (value is num) {
    final raw = value.toInt();

    if (raw <= 0) return null;

    // Backend can send seconds or milliseconds.
    if (raw > 100000000000) {
      return DateTime.fromMillisecondsSinceEpoch(raw, isUtc: true);
    }

    if (raw > 1000000000) {
      return DateTime.fromMillisecondsSinceEpoch(raw * 1000, isUtc: true);
    }

    return null;
  }

  final s = value.toString().trim();

  if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') return null;

  return DateTime.tryParse(s);
}

// =====================================================
// SECTION A4 — UNLOCK EVENT HELPERS
// Purpose: Consistent unlock labels and colors across Today, 7D, 30D,
// Calendar, and token-event rows.
// =====================================================

String unlockTypeLabel(dynamic value) {
  final map = asMap(value);

  final raw = map.isEmpty
      ? safeString(value)
      : safeString(
          pickFirstValue([
            map['unlock_type'],
            map['event_type'],
            map['type'],
            map['category'],
            map['label'],
            map['name'],
          ]),
        );

  final normalized = raw.toLowerCase().replaceAll('_', ' ').trim();

  if (normalized.isEmpty) return 'Unlock';
  if (normalized.contains('cliff')) return 'Cliff Unlock';
  if (normalized.contains('linear')) return 'Linear Unlock';
  if (normalized.contains('team')) return 'Team';
  if (normalized.contains('investor')) return 'Investors';
  if (normalized.contains('private')) return 'Private Sale';
  if (normalized.contains('public')) return 'Public Sale';
  if (normalized.contains('ecosystem')) return 'Ecosystem';
  if (normalized.contains('airdrop')) return 'Airdrop';

  return normalized
      .split(' ')
      .where((part) => part.trim().isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
      .join(' ');
}

Color unlockTypeColor(dynamic value) {
  final label = unlockTypeLabel(value).toLowerCase();

  if (label.contains('cliff')) return AppColors.red;
  if (label.contains('linear')) return AppColors.primary;
  if (label.contains('team')) return AppColors.locked;
  if (label.contains('investor') || label.contains('private')) {
    return AppColors.unclassified;
  }
  if (label.contains('airdrop') || label.contains('ecosystem')) {
    return AppColors.unlocked;
  }

  return AppColors.info;
}

// =====================================================
// SECTION A5 — NEWS ARTICLE HELPERS
// Purpose: Safe source, URL, favicon, category, and sentiment parsing.
// =====================================================

String articleSource(Map<String, dynamic> article) {
  final source = article['source'];

  if (source is Map) {
    final fromMap = safeString(
      pickFirstValue([
        source['name'],
        source['title'],
        source['domain'],
        source['id'],
      ]),
    );

    if (fromMap.isNotEmpty) return fromMap;
  }

  return safeString(
    pickFirstValue([
      article['source_name'],
      article['sourceName'],
      article['source'],
      article['publisher'],
      article['site'],
      article['domain'],
      article['author'],
    ]),
    'Crypto News',
  );
}

String articleUrl(Map<String, dynamic> article) {
  return safeString(
    pickFirstValue([
      article['url'],
      article['link'],
      article['article_url'],
      article['source_url'],
      article['guid'],
    ]),
  );
}

String articleFavicon(Map<String, dynamic> article) {
  final direct = safeString(
    pickFirstValue([
      article['favicon'],
      article['favicon_url'],
      article['source_icon'],
      article['image'],
      article['thumbnail'],
      article['urlToImage'],
    ]),
  );

  if (direct.isNotEmpty) return direct;

  final url = articleUrl(article);
  final uri = Uri.tryParse(url);

  if (uri != null && uri.host.isNotEmpty) {
    return 'https://www.google.com/s2/favicons?domain=${uri.host}&sz=64';
  }

  return '';
}

String articleCategory(Map<String, dynamic> article) {
  final category = safeString(
    pickFirstValue([
      article['category'],
      article['topic'],
      article['tag'],
      article['section'],
      article['coin'],
    ]),
    'all',
  ).toLowerCase();

  if (category.contains('bitcoin')) return 'btc';
  if (category.contains('ethereum')) return 'eth';
  if (category.contains('defi')) return 'defi';
  if (category.contains('unlock')) return 'unlocks';

  return category;
}

String newsSentiment(Map<String, dynamic> article) {
  final direct = safeString(article['sentiment']).toLowerCase();

  if (direct.contains('bull')) return 'bullish';
  if (direct.contains('bear')) return 'bearish';
  if (direct.contains('neutral')) return 'neutral';

  final text = '${safeString(article['title'])} ${safeString(article['summary'])}'
      .toLowerCase();

  const bullishWords = [
    'surge',
    'rally',
    'gain',
    'jump',
    'record',
    'approval',
    'inflow',
    'partnership',
  ];

  const bearishWords = [
    'crash',
    'drop',
    'fall',
    'hack',
    'lawsuit',
    'outflow',
    'ban',
    'decline',
  ];

  if (bullishWords.any(text.contains)) return 'bullish';
  if (bearishWords.any(text.contains)) return 'bearish';

  return 'neutral';
}
class AppConfig {
  // API KEY CONFIG
  static const String backendUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'http://93.127.216.106:8000',
  );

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

Color dashboardBackgroundColor() {
  return appIsDarkMode() ? AppColors.background : const Color(0xFFF5F7FB);
}

Color dashboardCardColor() {
  return appIsDarkMode() ? AppColors.card : Colors.white;
}

Color dashboardSoftCardColor() {
  return appIsDarkMode() ? const Color(0xFF0B1629) : const Color(0xFFF8FAFC);
}

Color dashboardTextColor() {
  return appIsDarkMode() ? const Color(0xFFF8FAFC) : AppColors.darkText;
}

Color dashboardMutedTextColor() {
  return appIsDarkMode() ? AppColors.greyText : const Color(0xFF6B7280);
}

Color dashboardBorderColor() {
  return appIsDarkMode() ? AppColors.border : const Color(0xFFE5E7EB);
}

Color dashboardFieldColor() {
  return appIsDarkMode() ? const Color(0xFF0B1629) : const Color(0xFFFFFFFF);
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
      id: _safeString(json['id'], DateTime.now().microsecondsSinceEpoch.toString()),
      symbol: _safeString(json['symbol']).toUpperCase(),
      tokenId: _safeString(json['tokenId']),
      kind: _safeString(json['kind'], 'price'),
      threshold: _safeNum(json['threshold']),
    );
  }
}

double _safeNum(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();

  var s = value.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') return 0;

  s = s.replaceAll(',', '').replaceAll('\$', '').replaceAll('%', '').trim();

  final leadingCompact = RegExp(
    r'^(-?\d+(?:\.\d+)?)\s*([kmbt])\b',
    caseSensitive: false,
  ).firstMatch(s);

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

String _safeString(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;

  final s = value.toString().trim();

  if (s.isEmpty || s.toLowerCase() == 'null') return fallback;

  return s;
}


class ApiService {
  static final http.Client _client = http.Client();

  static final Map<String, _MemoryCacheEntry> _memoryCache = {};
  static final Map<String, Future<Map<String, dynamic>>> _inFlightJson = {};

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

  static void dispose() => _client.close();

  static Duration requestTimeout(String path) => apiTimeout;

  static Future<Map<String, dynamic>> getJson(String path) async {
    final res = await _client.get(uri(path)).timeout(apiTimeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: $path');
    }

    final decoded = jsonDecode(res.body);

    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }

    return {'data': decoded};
  }

  static Future<Map<String, dynamic>> getJsonNoCache(String path) async {
    final res = await _client.get(uri(path)).timeout(apiTimeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: $path');
    }

    final decoded = jsonDecode(res.body);

    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }

    return {'data': decoded};
  }

  static Future<Map<String, dynamic>> getJsonNoCacheOrEmpty(String path) async {
    try {
      return await getJsonNoCache(path);
    } catch (e) {
      return {'_error': e.toString()};
    }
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

    final existingRequest = _inFlightJson[k];

    if (existingRequest != null) {
      return existingRequest;
    }

    late final Future<Map<String, dynamic>> request;

    request = getJson(path);
    _inFlightJson[k] = request;

    try {
      final data = await request;
      _memoryCache[k] = _MemoryCacheEntry(
        savedAt: DateTime.now(),
        data: data,
      );
      return data;
    } finally {
      if (identical(_inFlightJson[k], request)) {
        _inFlightJson.remove(k);
      }
    }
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

    if (!force &&
        cached != null &&
        cachedAt != null &&
        cached.length >= target &&
        now.difference(cachedAt) < ttl) {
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

      final rows = _tokensFromEnvelope(data);

      if (rows.isEmpty) break;

      for (final row in rows) {
        final id = _tokenIdentifier(row).toLowerCase();
        final unique = id.isNotEmpty
            ? id
            : '${_safeString(row['name'])}|${_safeString(row['symbol'])}'.toLowerCase();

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

      for (final row in _tokensFromEnvelope(fallback).take(target)) {
        final id = _tokenIdentifier(row).toLowerCase();
        final unique = id.isNotEmpty
            ? id
            : '${_safeString(row['name'])}|${_safeString(row['symbol'])}'.toLowerCase();

        if (seen.add(unique)) {
          collected.add(row);
        }
      }
    }

    if (collected.isNotEmpty) {
      _topTokensCache = collected.take(target).toList();
      _topTokensCacheSavedAt = now;
    }

    return List<Map<String, dynamic>>.from(
      (_topTokensCache ?? collected).take(target),
    );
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
    final encodedSort = Uri.encodeQueryComponent(_serverSortApiValue(sort));
    final forceQuery = force ? '&force=true' : '';

    return getJsonCachedOrEmpty(
      '${AppConfig.coinsEndpoint}?page=$cleanPage&limit=$cleanLimit&sort=$encodedSort$forceQuery',
      ttl: ttl,
      force: force,
    ).timeout(
      timeout,
      onTimeout: () => {'_error': 'coin page timeout'},
    );
  }

  static Future<Map<String, dynamic>> searchCoins(
    String query, {
    int limit = 50,
    Duration ttl = const Duration(minutes: 10),
    bool force = false,
  }) async {
    final q = Uri.encodeQueryComponent(query.trim());
    final cleanLimit = math.max(1, math.min(limit, 50)).toInt();

    if (q.isEmpty) {
      return {'data': <Map<String, dynamic>>[]};
    }

    return getJsonCachedOrEmpty(
      '${AppConfig.coinsEndpoint}?search=$q&limit=$cleanLimit',
      ttl: ttl,
      force: force,
    ).timeout(
      apiTimeout,
      onTimeout: () => {
        '_error': 'coin search timeout',
        'data': <Map<String, dynamic>>[],
      },
    );
  }

  static Future<Map<String, dynamic>> searchUnlockCoins(
    String query, {
    int limit = 50,
  }) async {
    final q = Uri.encodeQueryComponent(query.trim());
    if (q.isEmpty) return {'data': <Map<String, dynamic>>[]};

    // Try unlock-specific search first
    final unlockResult = await getJsonCachedOrEmpty(
      '/unlocks-coins?search=$q&limit=$limit',
      ttl: const Duration(minutes: 5),
      force: false,
    ).timeout(apiTimeout, onTimeout: () => <String, dynamic>{});

    if (envelopeHasRows(unlockResult)) return unlockResult;

    // Fallback: with-unlocks filtered by name
    final withUnlocks = await getJsonCachedOrEmpty(
      '/with-unlocks?search=$q&limit=$limit',
      ttl: const Duration(minutes: 5),
      force: false,
    ).timeout(apiTimeout, onTimeout: () => <String, dynamic>{});

    if (envelopeHasRows(withUnlocks)) return withUnlocks;

    // Last resort: general coin search
    return searchCoins(query, limit: limit);
  }

  static Future<Map<String, dynamic>> getFearGreed({bool force = false}) {
    return getJsonCachedOrEmpty(
      force ? '${AppConfig.fearGreedEndpoint}?force=true' : AppConfig.fearGreedEndpoint,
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

  static Future<Map<String, dynamic>> getNewsDetail(
    String idOrEndpoint, {
    bool force = false,
  }) {
    final clean = idOrEndpoint.trim();

    if (clean.isEmpty) {
      return Future.value(<String, dynamic>{});
    }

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
    unawaited(ApiService.getUnlockCoinsPage(page: 1, limit: 10, force: false));

    try {
      const warmPageSize = 100;

      for (int page = 1; page <= 10; page++) {
        final data = await getJsonCachedOrEmpty(
          '${AppConfig.coinsEndpoint}?page=$page&limit=$warmPageSize&sort=rank',
          ttl: const Duration(minutes: 30),
          force: page == 1,
        );

        final rows = _tokensFromEnvelope(data);
        final hasNext = data['has_more'] == true || data['has_next'] == true;

        if (rows.isEmpty || !hasNext) break;
      }
    } catch (_) {}

    try {
      await getJsonCachedOrEmpty(
        '/unlocks?range=today&page=1&limit=10',
        ttl: Duration.zero,
        force: true,
      );
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> refreshDashboard() async {
    return postJson('/dashboard/refresh', <String, dynamic>{});
  }

  static Future<Map<String, dynamic>> refreshToken(String tokenId) async {
    final encoded = Uri.encodeComponent(tokenId);

    return getJsonCachedOrEmpty(
      '/token/$encoded/refresh',
      ttl: Duration.zero,
      force: true,
    );
  }

  static Future<Map<String, dynamic>> getTokenChart(
    String tokenId, {
    String range = '7d',
    bool force = false,
  }) {
    final encoded = Uri.encodeComponent(tokenId);
    final cleanRange = {'1d', '7d', '30d', '90d'}.contains(range) ? range : '7d';
    final forceParam = force ? '&force=true' : '';

    return getJsonCachedOrEmpty(
      '/tokens/$encoded/chart?range=$cleanRange$forceParam',
      ttl: const Duration(seconds: 30),
      force: force,
    );
  }

  static Future<Map<String, dynamic>> getTokenChartNoCache(
    String tokenId, {
    String range = '7d',
  }) {
    final encoded = Uri.encodeComponent(tokenId);
    final cleanRange = {'1d', '7d', '30d', '90d'}.contains(range) ? range : '7d';

    return getJsonNoCacheOrEmpty(
      '/tokens/$encoded/chart?range=$cleanRange',
    );
  }

  static Future<Map<String, dynamic>> getTokenChartWithRetry(
    String tokenId, {
    String range = '7d',
    bool force = false,
    int maxAttempts = 5,
  }) async {
    final cleanAttempts = math.max(1, math.min(maxAttempts, 6)).toInt();

    const retryBackoffMs = [500, 900, 1500, 2400, 3600];

    Map<String, dynamic> last = <String, dynamic>{};

    for (int attempt = 0; attempt < cleanAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(
          Duration(
            milliseconds: retryBackoffMs[
                attempt - 1 < retryBackoffMs.length ? attempt - 1 : retryBackoffMs.length - 1],
          ),
        );
      }

      Map<String, dynamic> data;

      if (attempt == 0) {
        data = await getTokenChart(
          tokenId,
          range: range,
          force: force,
        );
      } else {
        final encoded = Uri.encodeComponent(tokenId);
        final cleanRange = {'1d', '7d', '30d', '90d'}.contains(range) ? range : '7d';

        try {
          final res = await _client
              .get(uri('/tokens/$encoded/chart?range=$cleanRange'))
              .timeout(apiTimeout);

          if (res.statusCode < 200 || res.statusCode >= 300) {
            data = <String, dynamic>{
              '_error': 'HTTP ${res.statusCode}: chart retry',
            };
          } else {
            final decoded = jsonDecode(res.body);

            if (decoded is Map) {
              data = Map<String, dynamic>.from(decoded);
            } else {
              data = <String, dynamic>{'data': decoded};
            }
          }
        } catch (e) {
          data = <String, dynamic>{
            '_error': e.toString(),
          };
        }
      }

      last = data;

      if (_chartIsRealCoinGecko(data) ||
          (_chartDataHasUsablePrices(data) && !_chartIsTemporaryFallback(data))) {
        return data;
      }
    }

    return <String, dynamic>{
      ...last,
      '_chart_retry_exhausted': true,
      '_chart_retry_attempts': cleanAttempts,
    };
  }

  static Future<Map<String, dynamic>> getUnlocksRange({
    required String range,
    int page = 1,
    int limit = 10,
    bool force = false,
  }) {
    final cleanRange = {'today', '7d', '30d'}.contains(range) ? range : 'today';
    final cleanPage = math.max(1, page).toInt();
    final cleanLimit = math.max(1, math.min(limit, 100)).toInt();
    final path = '/unlocks?range=$cleanRange&page=$cleanPage&limit=$cleanLimit';

    return getJsonCachedWithLegacyFallback(
      path,
      legacyPath: path,
      ttl: const Duration(minutes: 5),
      force: force,
    );
  }

  static Future<void> startBackendRefresh() async {
    try {
      await getJsonOrEmpty('/refresh');
    } catch (_) {}
  }

  static Future<void> startPriceRefresh({bool wait = false}) async {
    try {
      await postJson(
        AppConfig.priceRefreshEndpoint,
        wait ? {'wait': true} : <String, dynamic>{},
      );
    } catch (_) {
      try {
        await getJsonOrEmpty(
          '${AppConfig.priceRefreshEndpoint}${wait ? '?wait=true' : ''}',
        );
      } catch (_) {}
    }
  }

  static bool envelopeHasRows(Map<String, dynamic> data) {
    for (final key in [
      'tokens',
      'items',
      'data',
      'coins',
      'results',
      'events',
    ]) {
      if (data[key] is List && (data[key] as List).isNotEmpty) {
        return true;
      }
    }

    if (data['calendar'] is List && (data['calendar'] as List).isNotEmpty) {
      return true;
    }

    return false;
  }

  static bool envelopeLooksSuccessful(Map<String, dynamic> data) {
    return data['_error'] == null && data['error'] != true;
  }

  static Future<Map<String, dynamic>> getJsonCachedWithLegacyFallback(
    String apiPath, {
    String? legacyPath,
    Duration ttl = const Duration(minutes: 3),
    bool force = false,
  }) async {
    final apiData = await getJsonCachedOrEmpty(
      apiPath,
      ttl: ttl,
      force: force,
    );

    if (envelopeHasRows(apiData)) {
      return apiData;
    }

    final rawLegacyPath = legacyPath ?? apiPath;
    final cleanLegacyPath = rawLegacyPath.startsWith('/') ? rawLegacyPath : '/$rawLegacyPath';
    final legacyUrl = '${AppConfig.backendUrl}$cleanLegacyPath';

    final legacyData = await getJsonCachedOrEmpty(
      legacyUrl,
      ttl: ttl,
      force: force,
    );

    if (envelopeHasRows(legacyData) || envelopeLooksSuccessful(legacyData)) {
      return legacyData;
    }

    return apiData;
  }

  static Future<Map<String, dynamic>> getWithUnlocks({
    bool force = false,
    int limit = 200,
  }) {
    final cleanLimit = math.max(1, math.min(limit, 1000)).toInt();

    return getJsonCachedWithLegacyFallback(
      '/with-unlocks?limit=$cleanLimit',
      legacyPath: '/with-unlocks?limit=$cleanLimit',
      ttl: const Duration(minutes: 10),
      force: force,
    );
  }

  static Future<Map<String, dynamic>> getUnlockCoinsPage({
    int page = 1,
    int limit = 10,
    bool force = false,
  }) async {
    final cleanPage = math.max(1, page).toInt();
    final cleanLimit = math.max(1, math.min(limit, 50)).toInt();
    final forceQuery = force ? '&force=true' : '';

    final primary = await getJsonCachedOrEmpty(
      '/unlocks-coins?page=$cleanPage&limit=$cleanLimit$forceQuery',
      ttl: const Duration(minutes: 10),
      force: force,
    );

    if (envelopeHasRows(primary)) {
      return primary;
    }

    final fallback = await getJsonCachedOrEmpty(
      '/with-unlocks?limit=200${force ? '&force=true' : ''}',
      ttl: const Duration(minutes: 10),
      force: force,
    );

    if (envelopeHasRows(fallback) || envelopeLooksSuccessful(fallback)) {
      return fallback;
    }

    return primary;
  }

  static Future<Map<String, dynamic>> getLongCalendar({
    bool force = false,
    int days = 3650,
    int limit = 3000,
  }) {
    final cleanDays = math.max(1, days).toInt();
    final cleanLimit = math.max(1, math.min(limit, 5000)).toInt();

    final path = '/calendar?days=$cleanDays&page=1&page_size=$cleanLimit&limit=$cleanLimit';

    return getJsonCachedWithLegacyFallback(
      path,
      legacyPath: path,
      ttl: const Duration(minutes: 10),
      force: force,
    );
  }

  static Future<Map<String, dynamic>> invalidateUserCache(String userId) async {
    final encoded = Uri.encodeQueryComponent(userId);

    return deleteJson('/cache?user_id=$encoded');
  }

  static Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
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

    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }

    return {'data': decoded};
  }

  static Future<Map<String, dynamic>> deleteJson(String path) async {
    final res = await _client.delete(uri(path)).timeout(apiTimeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: $path');
    }

    clearMemoryCache();

    final decoded = jsonDecode(res.body);

    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }

    return {'data': decoded};
  }

  static List<Map<String, dynamic>> _asList(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];

    return value
        .where((e) => e != null)
        .map(
          (e) => e is Map
              ? Map<String, dynamic>.from(e)
              : <String, dynamic>{'value': e},
        )
        .where((e) => e.isNotEmpty)
        .toList();
  }

  static List<Map<String, dynamic>> _tokensFromEnvelope(dynamic value) {
    if (value is List) return _asList(value);

    if (value is! Map) return <Map<String, dynamic>>[];

    final map = Map<String, dynamic>.from(value);

    for (final key in [
      'tokens',
      'results',
      'items',
      'data',
      'coins',
    ]) {
      final rows = _asList(map[key]);

      if (rows.isNotEmpty) return rows;
    }

    return <Map<String, dynamic>>[];
  }

  static String _tokenIdentifier(Map<String, dynamic> token) {
    return _safeString(
      token['identifier'],
      _safeString(
        token['coingecko_id'],
        _safeString(
          token['id'],
          _safeString(
            token['slug'],
            _safeString(token['symbol']).toLowerCase(),
          ),
        ),
      ),
    );
  }

  static String _safeString(dynamic value, [String fallback = '']) {
    if (value == null) return fallback;

    final s = value.toString().trim();

    if (s.isEmpty || s.toLowerCase() == 'null') {
      return fallback;
    }

    return s;
  }

  static double _safeNum(dynamic value) {
    if (value == null) return 0;

    if (value is num) return value.toDouble();

    var s = value.toString().trim();

    if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') {
      return 0;
    }

    s = s.replaceAll(',', '').replaceAll('\$', '').replaceAll('%', '').trim();

    final leadingCompact = RegExp(
      r'^(-?\d+(?:\.\d+)?)\s*([kmbt])\b',
      caseSensitive: false,
    ).firstMatch(s);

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

  static String _sortApiValue(String sort) {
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

  static String _serverSortApiValue(String sort) {
    switch (_sortApiValue(sort)) {
      case 'price':
        return 'rank';
      default:
        return _sortApiValue(sort);
    }
  }

  static bool _chartIsRealCoinGecko(Map<String, dynamic> data) {
    final source = _safeString(
      data['source'],
      _safeString(data['provider'], _safeString(data['chart_source'])),
    ).toLowerCase();

    if (source.contains('coingecko')) return true;

    final meta = data['meta'];

    if (meta is Map) {
      final metaSource = _safeString(
        meta['source'],
        _safeString(meta['provider'], _safeString(meta['chart_source'])),
      ).toLowerCase();

      if (metaSource.contains('coingecko')) return true;
    }

    return false;
  }

  static bool _chartIsTemporaryFallback(Map<String, dynamic> data) {
    if (data['_chart_retry_exhausted'] == true) return true;
    if (data['temporary'] == true) return true;
    if (data['fallback'] == true) return true;
    if (data['is_fallback'] == true) return true;

    final source = _safeString(
      data['source'],
      _safeString(data['provider'], _safeString(data['chart_source'])),
    ).toLowerCase();

    if (source.contains('fallback')) return true;
    if (source.contains('sparkline')) return true;
    if (source.contains('temporary')) return true;

    final meta = data['meta'];

    if (meta is Map) {
      if (meta['temporary'] == true) return true;
      if (meta['fallback'] == true) return true;
      if (meta['is_fallback'] == true) return true;

      final metaSource = _safeString(
        meta['source'],
        _safeString(meta['provider'], _safeString(meta['chart_source'])),
      ).toLowerCase();

      if (metaSource.contains('fallback')) return true;
      if (metaSource.contains('sparkline')) return true;
      if (metaSource.contains('temporary')) return true;
    }

    return false;
  }

  static bool _chartDataHasUsablePrices(Map<String, dynamic> data) {
    final candidates = <dynamic>[
      data['prices'],
      data['data'],
      data['points'],
      data['chart'],
      data['market_chart'],
    ];

    for (final candidate in candidates) {
      if (_priceRowsHaveUsableData(candidate)) {
        return true;
      }

      if (candidate is Map) {
        for (final value in candidate.values) {
          if (_priceRowsHaveUsableData(value)) {
            return true;
          }
        }
      }
    }

    return false;
  }

  static bool _priceRowsHaveUsableData(dynamic value) {
    if (value is! List || value.length < 2) return false;

    int usable = 0;

    for (final row in value) {
      double price = 0;

      if (row is List && row.length >= 2) {
        price = _safeNum(row[1]);
      } else if (row is Map) {
        price = _safeNum(
          row['price'] ??
              row['value'] ??
              row['y'] ??
              row['close'] ??
              row['current_price'],
        );
      } else if (row is num) {
        price = row.toDouble();
      }

      if (price > 0) usable++;

      if (usable >= 2) return true;
    }

    return false;
  }
}

class _MemoryCacheEntry {
  final DateTime savedAt;
  final Map<String, dynamic> data;

  const _MemoryCacheEntry({
    required this.savedAt,
    required this.data,
  });
}


// =====================================================
// SECTION A — SKELETON LOADING BOX
// Purpose: Reusable shimmer-style loading placeholder.
// Original monolithic name: _SkeletonBox
// New public split-file name: SkeletonBox
// =====================================================

class SkeletonBox extends StatefulWidget {
  final double height;
  final double? width;

  const SkeletonBox({
    super.key,
    required this.height,
    this.width,
  });

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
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
              color: AppColors.border.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(18),
            ),
            child: FractionallySizedBox(
              widthFactor: 1.8,
              alignment: Alignment(
                -1.2 + (_controller.value * 2.4),
                0,
              ),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      AppColors.border.withValues(alpha: 0.10),
                      Colors.white.withValues(alpha: 0.55),
                      AppColors.border.withValues(alpha: 0.10),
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

// =====================================================
// SECTION B — FADE + SLIDE ENTRANCE ANIMATION
// Purpose: Smooth entrance animation for cards/rows.
// Original monolithic name: _FadeSlideIn
// New public split-file name: FadeSlide
// =====================================================

class FadeSlide extends StatefulWidget {
  final Widget child;
  final int delayMs;
  final double dy;

  const FadeSlide({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.dy = 18,
  });

  @override
  State<FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<FadeSlide>
    with SingleTickerProviderStateMixin {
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

    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );

    _opacity = Tween<double>(
      begin: 0,
      end: 1,
    ).animate(curved);

    _offset = Tween<Offset>(
      begin: Offset(0, widget.dy),
      end: Offset.zero,
    ).animate(curved);

    Future<void>.delayed(
      Duration(milliseconds: widget.delayMs),
      () {
        if (mounted) _controller.forward();
      },
    );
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
          child: Transform.translate(
            offset: _offset.value,
            child: child,
          ),
        );
      },
    );
  }
}

// =====================================================
// SECTION C — COUNT-UP TEXT ANIMATION
// Purpose: Animates numeric text from 0 to target.
// Original monolithic name: _CountUp
// New public split-file name: CountUp
// =====================================================

class CountUp extends StatelessWidget {
  final String value;
  final TextStyle? style;
  final int maxLines;
  final TextOverflow overflow;

  const CountUp({
    super.key,
    required this.value,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  String _formatAnimated(double n) {
    final lower = value.toLowerCase();

    if (value.contains(r'$')) return formatMoney(n);
    if (value.contains('%')) return formatPercent(n);

    final tokenMatch = RegExp(
      r'\s([A-Z0-9]{2,12})$',
    ).firstMatch(value.trim());

    if (tokenMatch != null) {
      return formatTokens(n, tokenMatch.group(1) ?? '');
    }

    if (lower == 'n/a' || lower == 'na' || value.trim().isEmpty) {
      return value;
    }

    if (n >= 1000) return formatTokens(n, '');

    return n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2);
  }

  @override
  Widget build(BuildContext context) {
    final target = safeNum(value);

    if (target == 0 && !RegExp(r'[0-9]').hasMatch(value)) {
      return Text(
        value,
        maxLines: maxLines,
        overflow: overflow,
        style: style,
      );
    }

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) {
        return Text(
          _formatAnimated(animated),
          maxLines: maxLines,
          overflow: overflow,
          style: style,
        );
      },
    );
  }
}

// =====================================================
// SECTION D — PRICE FLASH TEXT
// Purpose: Shows price and briefly flashes green/red on change.
// Original monolithic name: _PriceFlashText
// New public split-file name: PriceFlash
// =====================================================

class PriceFlash extends StatefulWidget {
  final dynamic value;
  final TextStyle style;
  final bool onDark;
  final int maxLines;
  final TextOverflow overflow;

  const PriceFlash({
    super.key,
    required this.value,
    required this.style,
    this.onDark = false,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  @override
  State<PriceFlash> createState() => _PriceFlashState();
}

class _PriceFlashState extends State<PriceFlash> {
  double? _oldPrice;
  Color? _flashColor;

  @override
  void initState() {
    super.initState();

    _oldPrice = safeNum(widget.value);
  }

  @override
  void didUpdateWidget(covariant PriceFlash oldWidget) {
    super.didUpdateWidget(oldWidget);

    final next = safeNum(widget.value);

    if (_oldPrice != null &&
        next > 0 &&
        _oldPrice! > 0 &&
        next != _oldPrice) {
      _flashColor = next > _oldPrice! ? AppColors.unlocked : AppColors.red;

      Future<void>.delayed(
        const Duration(milliseconds: 520),
        () {
          if (mounted) {
            setState(() => _flashColor = null);
          }
        },
      );
    }

    _oldPrice = next;
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = widget.style.color ??
        (widget.onDark ? Colors.white : AppColors.darkText);

    return AnimatedDefaultTextStyle(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      style: widget.style.copyWith(
        color: _flashColor ?? baseColor,
      ),
      child: Text(
        formatPrice(widget.value),
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      ),
    );
  }
}

// =====================================================
// SECTION E — PULSE ICON
// Purpose: Reusable pulsing icon animation.
// Original monolithic name: _PulseIcon
// New public split-file name: Pulse
// =====================================================

class Pulse extends StatefulWidget {
  final IconData icon;
  final Color color;
  final double size;
  final Duration duration;

  const Pulse({
    super.key,
    required this.icon,
    required this.color,
    this.size = 24,
    this.duration = const Duration(milliseconds: 1400),
  });

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    )..repeat(reverse: true);

    _scale = Tween<double>(
      begin: 0.96,
      end: 1.08,
    ).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeInOut,
      ),
    );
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
      child: Icon(
        widget.icon,
        color: widget.color,
        size: widget.size,
      ),
    );
  }
}

// =====================================================
// SECTION F — SPINNING REFRESH ICON
// Purpose: Rotates refresh icon while refreshing.
// Original monolithic name: _SpinRefreshIcon
// New public split-file name: SpinRefresh
// =====================================================

class SpinRefresh extends StatefulWidget {
  final bool spinning;
  final Color color;
  final double size;

  const SpinRefresh({
    super.key,
    required this.spinning,
    this.color = Colors.white,
    this.size = 22,
  });

  @override
  State<SpinRefresh> createState() => _SpinRefreshState();
}

class _SpinRefreshState extends State<SpinRefresh>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );

    if (widget.spinning) _controller.repeat();
  }

  @override
  void didUpdateWidget(covariant SpinRefresh oldWidget) {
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
      child: Icon(
        Icons.refresh_rounded,
        color: widget.color,
        size: widget.size,
      ),
    );
  }
}

// =====================================================
// SECTION G — HOVER LIFT WRAPPER
// Purpose: Gives cards/buttons hover lift and press scale effect.
// Original monolithic name: _HoverLift
// New public split-file name: HoverLift
// =====================================================

class HoverLift extends StatefulWidget {
  final Widget child;
  final double lift;
  final double scale;

  const HoverLift({
    super.key,
    required this.child,
    this.lift = 6,
    this.scale = 1.012,
  });

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  bool hovering = false;
  bool pressing = false;

  void _setHover(bool value) {
    if (hovering != value) {
      setState(() => hovering = value);
    }
  }

  void _setPress(bool value) {
    if (pressing != value) {
      setState(() => pressing = value);
    }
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
            offset: active && !pressing
                ? Offset(0, -widget.lift / 240)
                : Offset.zero,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION H — ANIMATED NUMBER OR PRICE TEXT
// Purpose: Switches between CountUp and PriceFlash with transition.
// Original monolithic name: _AnimatedNumberOrText
// New public split-file name: AnimatedNumberOrText
// =====================================================

class AnimatedNumberOrText extends StatelessWidget {
  final String value;
  final TextStyle? style;
  final bool price;
  final int maxLines;
  final TextOverflow overflow;

  const AnimatedNumberOrText({
    super.key,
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
            position: Tween<Offset>(
              begin: const Offset(0, 0.18),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: price
          ? PriceFlash(
              key: ValueKey(value),
              value: value,
              style: style ?? const TextStyle(),
              maxLines: maxLines,
              overflow: overflow,
            )
          : CountUp(
              key: ValueKey(value),
              value: value,
              style: style,
              maxLines: maxLines,
              overflow: overflow,
            ),
    );
  }
}
// =====================================================
// SECTION A — IMPORTS
// Purpose: Required Flutter, math, theme, colors, and formatter helpers.
// =====================================================


// =====================================================
// SECTION B — PAINTER HELPER MODEL: PieSegment
// Purpose: Used by SupplyDonutPainter to draw unlocked / locked / unclassified arcs.
// Note: Keep this here because SupplyDonutPainter directly depends on it.
// =====================================================

class PieSegment {
  final String label;
  final double pct;
  final Color color;

  PieSegment({
    required this.label,
    required this.pct,
    required this.color,
  });
}

// =====================================================
// SECTION C — PAINTER HELPER MODEL: ChartPoint
// Purpose: Used by InteractivePriceLinePainter for timestamp, price, and volume.
// Note: Token detail chart will import this file and reuse ChartPoint.
// =====================================================

class ChartPoint {
  final int timestampMs;
  final double price;
  final double volume;

  const ChartPoint({
    required this.timestampMs,
    required this.price,
    required this.volume,
  });
}

// =====================================================
// SECTION D — FEAR GAUGE PAINTER
// Purpose: Draws the semicircle Fear & Greed gauge with colored zones and needle.
// Original class name: FearGaugePainter
// =====================================================

class FearGaugePainter extends CustomPainter {
  final int score;

  FearGaugePainter({
    required this.score,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;
    final center = Offset(width / 2, height - 10);
    final radius = math.max(
      10.0,
      math.min((width / 2) - 18, height - 28),
    );
    final rect = Rect.fromCircle(
      center: center,
      radius: radius,
    );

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

      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        stroke,
      );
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
  bool shouldRepaint(covariant FearGaugePainter oldDelegate) {
    return oldDelegate.score != score;
  }
}

// =====================================================
// SECTION E — FEAR SPARK BARS PAINTER
// Purpose: Draws small vertical bars for Fear & Greed history.
// Original class name: FearSparkBarsPainter
// =====================================================

class FearSparkBarsPainter extends CustomPainter {
  final List<int> values;

  FearSparkBarsPainter({
    required this.values,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    const gap = 5.0;

    final barWidth = (size.width - gap * (values.length - 1)) / values.length;

    final bg = Paint()
      ..color = appIsDarkMode()
          ? Colors.white.withValues(alpha: 0.08)
          : AppColors.border;

    final fg = Paint()..color = AppColors.primary;

    for (int i = 0; i < values.length; i++) {
      final x = i * (barWidth + gap);

      final full = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 0, barWidth, size.height),
        const Radius.circular(8),
      );

      canvas.drawRRect(full, bg);

      final h = (values[i].clamp(0, 100) / 100) * size.height;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, size.height - h, barWidth, h),
        const Radius.circular(8),
      );

      canvas.drawRRect(rect, fg);
    }
  }

  @override
  bool shouldRepaint(covariant FearSparkBarsPainter oldDelegate) {
    return oldDelegate.values.join(',') != values.join(',');
  }
}

// =====================================================
// SECTION F — SUPPLY DONUT PAINTER
// Purpose: Draws token supply donut chart using PieSegment list.
// Original class name: SupplyDonutPainter
// =====================================================

class SupplyDonutPainter extends CustomPainter {
  final List<PieSegment> segments;
  final double progress;

  SupplyDonutPainter({
    required this.segments,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.min(size.width, size.height) * 0.11;
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - stroke) / 2;

    final rect = Rect.fromCircle(
      center: center,
      radius: radius,
    );

    final bg = Paint()
      ..color = AppColors.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, bg);

    final total = segments.fold<double>(
      0,
      (sum, s) => sum + math.max(0, s.pct),
    );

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

      canvas.drawArc(
        rect,
        start,
        math.max(0, sweep - 0.035),
        false,
        paint,
      );

      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant SupplyDonutPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.segments != segments;
  }
}

// =====================================================
// SECTION G — SPARKLINE PAINTER
// Purpose: Draws small token row sparkline with area fill.
// Original class name: SparklinePainter
// =====================================================

class SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final double progress;

  SparklinePainter({
    required this.values,
    required this.color,
    this.progress = 1,
  });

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

    path.moveTo(
      map(0, drawValues.first).dx,
      map(0, drawValues.first).dy,
    );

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
          colors: [
            color.withValues(alpha: 0.18),
            color.withValues(alpha: 0.02),
          ],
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
    return oldDelegate.values != values ||
        oldDelegate.color != color ||
        oldDelegate.progress != progress;
  }
}

// =====================================================
// SECTION H — EMPTY SPARKLINE PAINTER
// Purpose: Draws flat placeholder line when sparkline data is missing.
// Original class name: EmptySparklinePainter
// =====================================================

class EmptySparklinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant EmptySparklinePainter oldDelegate) {
    return false;
  }
}

// =====================================================
// SECTION I — BASIC PRICE LINE PAINTER
// Purpose: Draws non-interactive price chart line with grid, fill, and labels.
// Original class name: PriceLinePainter
// =====================================================

class PriceLinePainter extends CustomPainter {
  final List<Offset> points;
  final double progress;
  final Color lineColor;

  PriceLinePainter({
    required this.points,
    this.progress = 1,
    this.lineColor = AppColors.primary,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padding = EdgeInsets.fromLTRB(8, 16, 12, 28);

    final chart = Rect.fromLTWH(
      padding.left,
      padding.top,
      size.width - padding.horizontal,
      size.height - padding.vertical,
    );

    if (points.length < 2 || chart.width <= 0 || chart.height <= 0) return;

    final clampedProgress = progress.clamp(0.0, 1.0).toDouble();
    final drawCount = math.max(2, (points.length * clampedProgress).ceil());
    final visiblePoints = points.take(drawCount).toList();

    final gridPaint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1;

    for (var i = 0; i <= 4; i++) {
      final y = chart.top + chart.height * i / 4;

      canvas.drawLine(
        Offset(chart.left, y),
        Offset(chart.right, y),
        gridPaint,
      );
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
          colors: [
            lineColor.withValues(alpha: 0.22),
            lineColor.withValues(alpha: 0.02),
          ],
        ).createShader(chart),
    );

    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          colors: [
            lineColor.withValues(alpha: 0.75),
            lineColor,
          ],
        ).createShader(chart)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      mapPoint(visiblePoints.last),
      4,
      Paint()..color = lineColor,
    );

    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
    );

    void label(String text, Offset position) {
      textPainter.text = TextSpan(
        text: text,
        style: const TextStyle(
          color: AppColors.greyText,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      );

      textPainter.layout();
      textPainter.paint(canvas, position);
    }

    label(formatPrice(maxY), Offset(chart.left, chart.top - 14));
    label(formatPrice(minY), Offset(chart.left, chart.bottom + 6));
    label(
      formatPrice(points.last.dy),
      Offset(math.max(chart.left, chart.right - 86), chart.top - 14),
    );
  }

  @override
  bool shouldRepaint(covariant PriceLinePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.progress != progress ||
        oldDelegate.lineColor != lineColor;
  }
}

// =====================================================
// SECTION J — INTERACTIVE PRICE LINE PAINTER
// Purpose: Draws interactive price chart with hover crosshair, price label,
// time label, and tooltip.
// Original class name: InteractivePriceLinePainter
// =====================================================

class InteractivePriceLinePainter extends CustomPainter {
  final List<ChartPoint> points;
  final Offset? hoverPosition;
  final Color lineColor;

  InteractivePriceLinePainter({
    required this.points,
    required this.hoverPosition,
    required this.lineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padding = EdgeInsets.fromLTRB(10, 20, 64, 36);

    final chart = Rect.fromLTWH(
      padding.left,
      padding.top,
      size.width - padding.horizontal,
      size.height - padding.vertical,
    );

    if (points.length < 2 || chart.width <= 0 || chart.height <= 0) return;

    final values = points.map((e) => e.price).toList();

    var minPrice = values.reduce(math.min);
    var maxPrice = values.reduce(math.max);

    if (minPrice == maxPrice) {
      minPrice *= 0.98;
      maxPrice *= 1.02;
    }

    final pad = (maxPrice - minPrice) * 0.06;

    minPrice = math.max(0, minPrice - pad);
    maxPrice = maxPrice + pad;

    final range = maxPrice - minPrice == 0 ? 1 : maxPrice - minPrice;

    double xAt(int index) {
      return chart.left + (index / (points.length - 1)) * chart.width;
    }

    double yAt(double price) {
      return chart.bottom - ((price - minPrice) / range) * chart.height;
    }

    final gridPaint = Paint()
      ..color = dashboardBorderColor().withValues(alpha: 0.75)
      ..strokeWidth = 1;

    for (int i = 0; i <= 4; i++) {
      final y = chart.top + chart.height * i / 4;

      canvas.drawLine(
        Offset(chart.left, y),
        Offset(chart.right, y),
        gridPaint,
      );

      final labelPrice = maxPrice - (range * i / 4);

      _drawText(
        canvas,
        formatPrice(labelPrice),
        Offset(chart.right + 8, y - 8),
        TextStyle(
          color: dashboardMutedTextColor(),
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
        ),
      );
    }

    final path = Path();

    for (int i = 0; i < points.length; i++) {
      final x = xAt(i);
      final y = yAt(points[i].price);

      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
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
          colors: [
            lineColor.withValues(alpha: 0.24),
            lineColor.withValues(alpha: 0.03),
          ],
        ).createShader(chart),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (hoverPosition != null) {
      final clampedX = hoverPosition!.dx.clamp(chart.left, chart.right).toDouble();
      final ratio = ((clampedX - chart.left) / chart.width).clamp(0.0, 1.0).toDouble();

      final index = (ratio * (points.length - 1))
          .round()
          .clamp(0, points.length - 1)
          .toInt();

      final point = points[index];
      final x = xAt(index);
      final y = yAt(point.price);

      _drawDashedLine(
        canvas,
        Offset(x, chart.top),
        Offset(x, chart.bottom),
        Colors.white.withValues(alpha: 0.42),
      );

      _drawDashedLine(
        canvas,
        Offset(chart.left, y),
        Offset(chart.right, y),
        Colors.white.withValues(alpha: 0.18),
      );

      canvas.drawCircle(
        Offset(x, y),
        6,
        Paint()..color = dashboardCardColor(),
      );

      canvas.drawCircle(
        Offset(x, y),
        4.5,
        Paint()..color = lineColor,
      );

      _rightPriceLabel(canvas, chart, y, point.price);
      _bottomTimeLabel(canvas, size, x, point.timestampMs);
      _tooltip(canvas, size, chart, x, y, point);
    } else {
      canvas.drawCircle(
        Offset(chart.right, yAt(points.last.price)),
        4,
        Paint()..color = lineColor,
      );
    }
  }

  // =====================================================
  // SECTION J1 — RIGHT PRICE LABEL
  // Purpose: Shows current hover price on the right side of chart.
  // =====================================================

  void _rightPriceLabel(
    Canvas canvas,
    Rect chart,
    double y,
    double price,
  ) {
    final text = formatPrice(price);

    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final w = math.max(54.0, painter.width + 14);

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(chart.right + 5, y - 14, w, 28),
      const Radius.circular(7),
    );

    canvas.drawRRect(rect, Paint()..color = lineColor);

    painter.paint(
      canvas,
      Offset(
        chart.right + 5 + (w - painter.width) / 2,
        y - painter.height / 2,
      ),
    );
  }

  // =====================================================
  // SECTION J2 — BOTTOM TIME LABEL
  // Purpose: Shows hover timestamp at bottom of chart.
  // =====================================================

  void _bottomTimeLabel(
    Canvas canvas,
    Size size,
    double x,
    int timestampMs,
  ) {
    final text = _shortDateTime(timestampMs);

    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final w = painter.width + 18;

    var left = x - w / 2;
    left = left.clamp(6.0, size.width - w - 6).toDouble();

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, size.height - 27, w, 23),
      const Radius.circular(7),
    );

    canvas.drawRRect(
      rect,
      Paint()..color = const Color(0xFF334155),
    );

    painter.paint(
      canvas,
      Offset(left + 9, size.height - 21),
    );
  }

  // =====================================================
  // SECTION J3 — TOOLTIP
  // Purpose: Draws hover tooltip with date, time, price, and 24h volume.
  // =====================================================

  void _tooltip(
    Canvas canvas,
    Size size,
    Rect chart,
    double x,
    double y,
    ChartPoint point,
  ) {
    const w = 218.0;
    const h = 94.0;

    var left = x + 16;
    var top = y - h - 12;

    if (left + w > size.width - 8) left = x - w - 16;
    if (left < 8) left = 8;
    if (top < 8) top = y + 18;
    if (top + h > size.height - 8) top = size.height - h - 8;

    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, w, h),
      const Radius.circular(13),
    );

    canvas.drawRRect(
      rect,
      Paint()..color = const Color(0xFFF8FAFC),
    );

    canvas.drawRRect(
      rect,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke,
    );

    final dt = DateTime.fromMillisecondsSinceEpoch(point.timestampMs).toLocal();

    _drawText(
      canvas,
      _dateLabel(dt),
      Offset(left + 14, top + 12),
      const TextStyle(
        color: Color(0xFF111827),
        fontSize: 13,
        fontWeight: FontWeight.w900,
      ),
    );

    _drawText(
      canvas,
      _timeLabel(dt),
      Offset(left + 142, top + 13),
      const TextStyle(
        color: Color(0xFF475569),
        fontSize: 12,
        fontWeight: FontWeight.w800,
      ),
    );

    canvas.drawCircle(
      Offset(left + 19, top + 48),
      5,
      Paint()..color = lineColor,
    );

    _drawText(
      canvas,
      'Price: ${formatPrice(point.price)}',
      Offset(left + 32, top + 39),
      const TextStyle(
        color: Color(0xFF111827),
        fontSize: 13,
        fontWeight: FontWeight.w900,
      ),
    );

    _drawText(
      canvas,
      'Vol 24h: ${point.volume > 0 ? formatMoney(point.volume) : "N/A"}',
      Offset(left + 32, top + 66),
      const TextStyle(
        color: Color(0xFF111827),
        fontSize: 13,
        fontWeight: FontWeight.w900,
      ),
    );
  }

  // =====================================================
  // SECTION J4 — DASHED LINE HELPER
  // Purpose: Draws vertical and horizontal hover crosshair lines.
  // =====================================================

  void _drawDashedLine(
    Canvas canvas,
    Offset from,
    Offset to,
    Color color,
  ) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;

    const dash = 4.0;
    const gap = 4.0;

    final delta = to - from;
    final distance = delta.distance;

    if (distance == 0) return;

    final unit = delta / distance;

    double current = 0;

    while (current < distance) {
      final start = from + unit * current;
      final end = from + unit * math.min(current + dash, distance);

      canvas.drawLine(start, end, paint);

      current += dash + gap;
    }
  }

  // =====================================================
  // SECTION J5 — TEXT DRAWING HELPER
  // Purpose: Draws canvas text with TextPainter.
  // =====================================================

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style,
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    painter.paint(canvas, offset);
  }

  // =====================================================
  // SECTION J6 — DATE / TIME HELPERS
  // Purpose: Formats chart tooltip date/time labels.
  // =====================================================

  String _shortDateTime(int timestampMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs).toLocal();

    return '${dt.day} ${_month(dt.month)} ${_timeLabel(dt)}';
  }

  String _dateLabel(DateTime dt) {
    return '${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}/${dt.year}';
  }

  String _timeLabel(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  String _month(int month) {
    return const [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ][month - 1];
  }

  @override
  bool shouldRepaint(covariant InteractivePriceLinePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.hoverPosition != hoverPosition ||
        oldDelegate.lineColor != lineColor;
  }
}
// =====================================================
// SECTION A — IMPORTS
// Purpose: Shared UI widgets, image loading, math, app colors, theme helpers,
// formatter helpers, and common animation/loading widgets.
// =====================================================


// =====================================================
// SECTION B — CARD DECORATION HELPER
// Purpose: Reusable premium card style used across Dashboard, Detail,
// Watchlist, Portfolio, Search, Calendar, and Settings screens.
// Original helper name: appCardDecoration
// =====================================================

BoxDecoration appCardDecoration({
  double radius = 24,
}) {
  final dark = appIsDarkMode();

  return BoxDecoration(
    color: dashboardCardColor(),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: dashboardBorderColor(),
    ),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(
          alpha: dark ? 0.22 : 0.045,
        ),
        blurRadius: dark ? 28 : 20,
        offset: const Offset(0, 10),
      ),
    ],
  );
}

// =====================================================
// SECTION C — STAT CARD
// Purpose: Reusable dashboard-style metric card with animated icon and value.
// Original class name: StatCard
// =====================================================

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
    return FadeSlide(
      delayMs: animationDelayMs,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: appCardDecoration(),
        child: Row(
          children: [
            Container(
              width: 43,
              height: 43,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Pulse(
                icon: icon,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dashboardMutedTextColor(),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  loading
                      ? const SkeletonBox(
                          height: 19,
                          width: 84,
                        )
                      : CountUp(
                          value: value,
                          maxLines: 4,
                          overflow: TextOverflow.visible,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w900,
                            color: dashboardTextColor(),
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

// =====================================================
// SECTION D — APP CHIP
// Purpose: Small colored status chip used for tags, unlock types,
// allocation status, and filters.
// Original class name: AppChip
// =====================================================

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
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: color.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: compact ? 9 : 14,
            color: color,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: compact ? 10.5 : 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION E — CHANGE PILL
// Purpose: Green/red 24h percentage movement pill.
// Original class name: ChangePill
// =====================================================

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
      padding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: onDark
            ? Colors.white.withValues(alpha: 0.12)
            : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            positive
                ? Icons.arrow_upward_rounded
                : Icons.arrow_downward_rounded,
            color: onDark ? Colors.white : color,
            size: 13,
          ),
          const SizedBox(width: 3),
          Text(
            '${change.toStringAsFixed(2)}%',
            style: TextStyle(
              color: onDark ? Colors.white : color,
              fontWeight: FontWeight.w900,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION F — TOKEN LOGO
// Purpose: Loads token logo image with fallback initials and optional Hero.
// Original class name: TokenLogo
// =====================================================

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
        gradient: const LinearGradient(
          colors: [
            AppColors.headerMid,
            AppColors.primary,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.35),
      ),
      child: Center(
        child: Text(
          symbol.isEmpty
              ? '?'
              : symbol.substring(
                  0,
                  math.min(symbol.length, 2),
                ).toUpperCase(),
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: size * 0.32,
          ),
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
          placeholder: (_, __) => SkeletonBox(
            height: size,
            width: size,
          ),
          errorWidget: (_, __, ___) => fallback,
          memCacheWidth: (size * 3).round(),
          memCacheHeight: (size * 3).round(),
        ),
      );
    }

    if (heroTag.isEmpty) return logo;

    return Hero(
      tag: heroTag,
      flightShuttleBuilder: (
        context,
        animation,
        direction,
        fromContext,
        toContext,
      ) {
        return ScaleTransition(
          scale: animation.drive(
            Tween<double>(
              begin: 0.92,
              end: 1.0,
            ),
          ),
          child: logo,
        );
      },
      child: logo,
    );
  }
}

// =====================================================
// SECTION G — TINY TAB
// Purpose: Small rounded tab button used inside token detail event filters.
// Original class name: TinyTab
// =====================================================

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
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : dashboardSoftCardColor(),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? AppColors.primary : dashboardBorderColor(),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? Colors.white : dashboardTextColor(),
            fontSize: 12,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION H — LOADING STATE
// Purpose: Center loading card used by Search, Portfolio, Watchlist,
// chart section, and other screens.
// Original class name: LoadingState
// =====================================================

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
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: dashboardTextColor(),
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );

    if (compact) {
      return Center(
        child: child,
      );
    }

    return Center(
      child: Container(
        width: 420,
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(24),
        decoration: appCardDecoration(),
        child: child,
      ),
    );
  }
}

// =====================================================
// SECTION I — ERROR STATE
// Purpose: Reusable full-screen/card error state with retry button.
// Original class name: ErrorState
// =====================================================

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
            const Icon(
              Icons.error_outline_rounded,
              size: 50,
              color: AppColors.red,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: dashboardTextColor(),
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.greyText,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION J — EMPTY STATE
// Purpose: Reusable no-data state for empty search, watchlist, portfolio,
// events, calendar sections, and unlock lists.
// Original class name: EmptyState
// =====================================================

class EmptyState extends StatelessWidget {
  final String message;

  const EmptyState({
    super.key,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: appCardDecoration(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.inbox_rounded,
            size: 46,
            color: dashboardMutedTextColor(),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: dashboardMutedTextColor(),
              fontWeight: FontWeight.w800,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION K — PIE SEGMENT NOTE
// Purpose: PieSegment helper model.
// Important: PieSegment was already placed in file 7: widgets/painters.dart
// because SupplyDonutPainter directly depends on it.
// Do not duplicate it here, otherwise files that import both painters.dart
// and shared_ui.dart can get class-name conflicts.
// =====================================================

// class PieSegment is in widgets/painters.dart.

// =====================================================
// SECTION L — SUPPLY MINI BARS
// Purpose: Horizontal supply breakdown bar showing unlocked, locked,
// and unclassified percentages.
// Original class name: SupplyMiniBars
// =====================================================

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
    final unlockedFlex = math.max(
      0,
      (unlockedPct * 100).round(),
    );

    final lockedFlex = math.max(
      0,
      (lockedPct * 100).round(),
    );

    final unclassifiedFlex = math.max(
      0,
      (unclassifiedPct * 100).round(),
    );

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
                if (unlockedFlex > 0)
                  Expanded(
                    flex: unlockedFlex,
                    child: Container(
                      color: AppColors.unlocked,
                    ),
                  ),
                if (lockedFlex > 0)
                  Expanded(
                    flex: lockedFlex,
                    child: Container(
                      color: AppColors.locked,
                    ),
                  ),
                if (unclassifiedFlex > 0)
                  Expanded(
                    flex: unclassifiedFlex,
                    child: Container(
                      color: AppColors.unclassified,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (labels) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Unlocked ${formatPercent(unlockedPct)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.unlocked,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  'Locked ${formatPercent(lockedPct)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.locked,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (unclassifiedPct > 0)
                Expanded(
                  child: Text(
                    'Unclass ${formatPercent(unclassifiedPct)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: AppColors.unclassified,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// =====================================================
// SECTION M — INFO BOTTOM SHEET
// Purpose: Reusable explanation/details bottom sheet for allocation reasons,
// unlock descriptions, and other info sections.
// Original function name: showInfoBottomSheet
// =====================================================

void showInfoBottomSheet(
  BuildContext context, {
  required String title,
  required String body,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return Container(
        margin: const EdgeInsets.all(12),
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.of(context).viewInsets.bottom,
        ),
        decoration: appCardDecoration(
          radius: 28,
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: dashboardTextColor(),
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  body,
                  style: const TextStyle(
                    color: AppColors.greyText,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
// =====================================================
// SECTION A — IMPORTS
// Purpose: Flutter UI, app colors/theme helpers, and all tab screens.
// Note: Some screen files will be created in the next steps.
// =====================================================


// =====================================================
// SECTION B — MAIN SHELL WIDGET
// Purpose: Root app shell after onboarding/startup.
// It holds the bottom navigation and keeps already-opened tabs alive.
// Original class name: MainShell
// =====================================================

class MainShell extends StatefulWidget {
  final int initialIndex;

  const MainShell({
    super.key,
    this.initialIndex = 0,
  });

  @override
  State<MainShell> createState() => _MainShellState();
}

// =====================================================
// SECTION C — MAIN SHELL STATE
// Purpose: Stores selected tab index and lazy-loaded tabs.
// loadedTabs prevents every tab from loading at app startup.
// =====================================================

class _MainShellState extends State<MainShell> {
  late int index;
  late final Set<int> loadedTabs;

  @override
  void initState() {
    super.initState();

    index = widget.initialIndex;
    loadedTabs = {index};

    Future.delayed(const Duration(seconds: 2), () {
      ApiService.getUnlockCoinsPage(page: 1, limit: 10, force: false).ignore();
    });
  }

  // =====================================================
  // SECTION D — TAB PAGE ROUTER
  // Purpose: Returns the correct screen for each bottom nav item.
  // Tab order:
  // 0 Dashboard
  // 1 Unlocks
  // 2 Watchlist
  // 3 Portfolio
  // 4 News
  // 5 Settings
  // =====================================================

  Widget pageFor(int i) {
    switch (i) {
      case 0:
        return const DashboardPage();

      case 1:
        return const UnlockDataDashboardPage();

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

  // =====================================================
  // SECTION E — BUILD METHOD
  // Purpose: Builds IndexedStack + NavigationBar with dark/light theme support.
  // IndexedStack keeps opened tabs alive when switching.
  // =====================================================

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppThemeController.instance,
      builder: (context, _) {
        final dark = appIsDarkMode();

        final navBg = dark ? const Color(0xFF07111F) : Colors.white;
        const selectedColor = AppColors.primary;
        final unselectedColor = dark
            ? const Color(0xFF94A3B8)
            : AppColors.greyText;

        return Scaffold(
          body: IndexedStack(
            index: index,
            children: List.generate(
              6,
              (i) {
                return loadedTabs.contains(i)
                    ? pageFor(i)
                    : const SizedBox.shrink();
              },
            ),
          ),
          bottomNavigationBar: NavigationBarTheme(
            data: NavigationBarThemeData(
              iconTheme: WidgetStateProperty.resolveWith<IconThemeData>(
                (states) {
                  final selected = states.contains(WidgetState.selected);

                  return IconThemeData(
                    color: selected ? selectedColor : unselectedColor,
                  );
                },
              ),
              labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
                (states) {
                  final selected = states.contains(WidgetState.selected);

                  return TextStyle(
                    color: selected ? selectedColor : unselectedColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 11.5,
                  );
                },
              ),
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
              indicatorColor: selectedColor.withValues(
                alpha: dark ? 0.16 : 0.12,
              ),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard_rounded),
                  label: 'Dashboard',
                ),
                NavigationDestination(
                  icon: Icon(Icons.lock_open_outlined),
                  selectedIcon: Icon(Icons.lock_open_rounded),
                  label: 'Unlocks',
                ),
                NavigationDestination(
                  icon: Icon(Icons.star_border_rounded),
                  selectedIcon: Icon(Icons.star_rounded),
                  label: 'Watchlist',
                ),
                NavigationDestination(
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  selectedIcon: Icon(Icons.account_balance_wallet_rounded),
                  label: 'Portfolio',
                ),
                NavigationDestination(
                  icon: Icon(Icons.article_outlined),
                  selectedIcon: Icon(Icons.article_rounded),
                  label: 'News',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings_rounded),
                  label: 'Settings',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
// =====================================================
// SECTION A — IMPORTS
// Purpose: Dashboard UI, theme helpers, controller helpers,
// custom painters, shared widgets, URL launcher, and token detail navigation.
// =====================================================


// =====================================================
// SECTION B — DASHBOARD PAGE
// Purpose: Main dashboard screen with live token list, market widgets,
// Fear & Greed, news, alerts, search, sorting, and token rows.
// Original class name: DashboardPage
// =====================================================

class DashboardPage extends StatefulWidget {
  const DashboardPage({
    super.key,
  });

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

// =====================================================
// SECTION C — DASHBOARD PAGE STATE
// Purpose: Keeps dashboard alive, starts loading, attaches infinite scroll,
// and opens the alert bottom sheet.
// =====================================================

class _DashboardPageState extends State<DashboardPage>
    with AutomaticKeepAliveClientMixin {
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
      builder: (_) {
        return DashboardAlertsSheet(
          controller: controller,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return AnimatedBuilder(
      animation: Listenable.merge([
        controller,
        AppThemeController.instance,
      ]),
      builder: (context, _) {
        final visible = controller.visibleTokens;
        final dark = appIsDarkMode();

        if (controller.error.isNotEmpty && controller.tokens.isEmpty) {
          return Scaffold(
            backgroundColor: dashboardBackgroundColor(),
            body: ErrorState(
              title: 'Backend connection failed',
              message: controller.error,
              onRetry: () => controller.loadInitial(
                force: true,
              ),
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
                    totalCount: controller.knownTokenTotal,
                    loading: controller.tokens.isEmpty &&
                        (controller.loading || controller.loadingMoreTokens),
                  ),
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
                    onCategoryChanged: (category) {
                      unawaited(
                        controller.loadNews(
                          category: category,
                          force: true,
                        ),
                      );
                    },
                    onLoadMore: controller.loadMoreNews,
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
                    totalCount: controller.knownTokenTotal,
                    selectedSort: controller.sort,
                    onSortTap: controller.setSort,
                  ),
                ),

                const SliverToBoxAdapter(
                  child: DashboardTableHeaderDark(),
                ),

                if (visible.isEmpty &&
                    (controller.loadingMoreTokens || controller.searching))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: LoadingState(
                        message: controller.isSearchingActive
                            ? 'Searching coins...'
                            : 'Loading first 10 coins...',
                        compact: true,
                      ),
                    ),
                  )
                else if (visible.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: EmptyState(
                        message: controller.isSearchingActive
                            ? "No coins found for '${controller.query}'"
                            : 'No tokens found.',
                      ),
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
                              onTap: () {
                                openTokenDetail(context, token);
                              },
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
                    child: controller.loadingMoreTokens &&
                            visible.isNotEmpty &&
                            !controller.isSearchingActive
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
                        : (!controller.isSearchingActive &&
                                controller.tokens.isNotEmpty &&
                                (!controller.hasMoreTokens ||
                                    controller.currentPage >= 100))
                            ? Center(
                                child: Text(
                                  "You've reached the end",
                                  style: TextStyle(
                                    color: dashboardMutedTextColor(),
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              )
                            : const SizedBox(
                                height: 18,
                              ),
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

// =====================================================
// SECTION D — TOKEN DETAIL NAVIGATION
// Purpose: Opens TokenDetailPage with smooth fade/slide transition.
// Original function name: openTokenDetail
// =====================================================

void openTokenDetail(
  BuildContext context,
  Map<String, dynamic> token,
) {
  final id = tokenIdentifier(token);

  if (id.isEmpty) return;

  Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 360),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, __, ___) {
        return TokenDetailPage(
          identifier: id,
          initialToken: token,
        );
      },
      transitionsBuilder: (_, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );

        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

// =====================================================
// SECTION E — APP HEADER
// Purpose: Reusable gradient header used by dashboard-related pages.
// Original class name: AppHeader
// =====================================================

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
          colors: [
            AppColors.headerDark,
            AppColors.headerMid,
            AppColors.primary,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.28),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Icon(
              Icons.lock_open_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            trailing!,
          ],
        ],
      ),
    );
  }
}

// =====================================================
// SECTION F — DASHBOARD TOP BAR
// Purpose: Premium top dashboard header with refresh, alerts,
// theme toggle, and page title.
// Original class name: DashboardTopBarDark
// =====================================================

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
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.of(context).padding.top + 18,
        20,
        20,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppColors.headerDark,
            AppColors.headerMid,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
            child: const Icon(
              Icons.lock_open_rounded,
              color: Colors.white,
              size: 25,
            ),
          ),
          const SizedBox(width: 13),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Token Unlock',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'Live unlock tracking for crypto markets',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.greyText,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _TopIconButton(
            icon: isDarkMode
                ? Icons.light_mode_rounded
                : Icons.dark_mode_rounded,
            onTap: onThemeToggle,
          ),
          const SizedBox(width: 8),
          _TopIconButton(
            icon: Icons.notifications_none_rounded,
            onTap: onAlerts,
          ),
          const SizedBox(width: 8),
          _TopIconButton(
            icon: Icons.refresh_rounded,
            onTap: onRefresh,
            spinning: refreshing,
          ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION F1 — TOP ICON BUTTON
// Purpose: Small circular icon button used inside dashboard top bar.
// =====================================================

class _TopIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final bool spinning;

  const _TopIconButton({
    required this.icon,
    required this.onTap,
    this.spinning = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.10),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
          ),
        ),
        child: Center(
          child: spinning
              ? const SizedBox(
                  width: 19,
                  height: 19,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  icon,
                  color: Colors.white,
                  size: 21,
                ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION G — DASHBOARD MARKET STRIP
// Purpose: Shows quick summary for loaded tokens, avg 24h change,
// top gainer, and unlock-ready count.
// Original class name: DashboardMarketStripDark
// =====================================================

class DashboardMarketStripDark extends StatelessWidget {
  final List<Map<String, dynamic>> tokens;
  final int loadedCount;
  final int totalCount;
  final bool loading;

  const DashboardMarketStripDark({
    super.key,
    required this.tokens,
    required this.loadedCount,
    required this.totalCount,
    required this.loading,
  });

  // =====================================================
  // SECTION F1 — MARKET STRIP METRIC HELPERS
  // Purpose: Dashboard top row now shows only the four metrics requested:
  // Loaded, Market Cap, 24h Vol, and Breadth.
  // =====================================================

  double _marketCap(Map<String, dynamic> token) {
    return safeNum(
      pickFirstValue([
        token['market_cap'],
        token['marketCap'],
        token['market_cap_usd'],
        token['marketCapUsd'],
        token['circulating_market_cap'],
        token['fdv'],
        token['fully_diluted_valuation'],
      ]),
    );
  }

  double _volume24h(Map<String, dynamic> token) {
    return safeNum(
      pickFirstValue([
        token['total_volume'],
        token['volume_24h'],
        token['volume24h'],
        token['volume'],
        token['quote_volume'],
        token['trading_volume_24h'],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeTotal = totalCount <= 0 ? 1000 : totalCount;
    final loaded = loadedCount.clamp(0, safeTotal).toInt();

    final marketCap = tokens.fold<double>(
      0,
      (sum, token) => sum + _marketCap(token),
    );

    final volume24h = tokens.fold<double>(
      0,
      (sum, token) => sum + _volume24h(token),
    );

    final greenCount = tokens.where((token) => coinChange24hValue(token) >= 0).length;
    final breadthPct = tokens.isEmpty ? 0.0 : (greenCount / tokens.length) * 100;
    final breadthText = tokens.isEmpty ? '0%' : '${breadthPct.toStringAsFixed(0)}% Up';

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 16, 20, 14),
      child: Row(
        children: [
          Expanded(
            child: _DarkMetric(
              title: 'Loaded',
              value: loading ? 'Loading' : '$loaded/$safeTotal',
              icon: Icons.dataset_rounded,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _DarkMetric(
              title: 'Market Cap',
              value: marketCap > 0 ? formatMoney(marketCap) : 'Loading',
              icon: Icons.pie_chart_rounded,
              color: AppColors.info,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _DarkMetric(
              title: '24h Vol',
              value: volume24h > 0 ? formatMoney(volume24h) : 'Loading',
              icon: Icons.bar_chart_rounded,
              color: AppColors.locked,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _DarkMetric(
              title: 'Breadth',
              value: breadthText,
              icon: breadthPct >= 50
                  ? Icons.trending_up_rounded
                  : Icons.trending_down_rounded,
              color: breadthPct >= 50 ? AppColors.unlocked : AppColors.red,
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION G1 — DARK METRIC TILE
// Purpose: Small compact metric box used by market strip.
// Original class name: _DarkMetric
// =====================================================

class _DarkMetric extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const _DarkMetric({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return HoverLift(
      lift: 3,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: appCardDecoration(
          radius: 18,
        ),
        child: Column(
          children: [
            Icon(
              icon,
              color: color,
              size: 20,
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: dashboardTextColor(),
                fontSize: 13.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: dashboardMutedTextColor(),
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION H — DASHBOARD PRICE CARDS
// Purpose: Shows top 4 loaded token cards with price and 24h movement.
// Original class name: DashboardPriceCardsDark
// =====================================================

class DashboardPriceCardsDark extends StatelessWidget {
  final List<Map<String, dynamic>> tokens;

  const DashboardPriceCardsDark({
    super.key,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    if (tokens.isEmpty) return const SizedBox.shrink();

    return Container(
      height: 104,
      margin: const EdgeInsets.fromLTRB(20, 0, 0, 14),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: 20),
        itemCount: tokens.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          return _DarkPriceTile(
            token: tokens[index],
            onTap: () {
              openTokenDetail(context, tokens[index]);
            },
          );
        },
      ),
    );
  }
}

// =====================================================
// SECTION H1 — DARK PRICE TILE
// Purpose: One token price card inside horizontal price cards list.
// Original class name: _DarkPriceTile
// =====================================================

class _DarkPriceTile extends StatelessWidget {
  final Map<String, dynamic> token;
  final VoidCallback onTap;

  const _DarkPriceTile({
    required this.token,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final name = safeString(token['name'], symbol);
    final logo = safeString(
      token['logo'],
      safeString(token['image']),
    );
    final price = coinPriceValue(token);
    final change = coinChange24hValue(token);

    return SizedBox(
      width: 214,
      child: HoverLift(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: appCardDecoration(
              radius: 22,
            ),
            child: Row(
              children: [
                TokenLogo(
                  url: logo,
                  symbol: symbol,
                  size: 42,
                  heroTag: 'token-logo-${tokenIdentifier(token)}',
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        symbol.isEmpty ? name : symbol,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: dashboardTextColor(),
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      PriceFlash(
                        value: price,
                        style: TextStyle(
                          color: dashboardTextColor(),
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const Spacer(),
                      ChangePill(
                        change: change,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION I — DASHBOARD SEARCH
// Purpose: Search field for token list with result count and searching state.
// Original class name: DashboardSearchDark
// =====================================================

class DashboardSearchDark extends StatelessWidget {
  final TextEditingController controller;
  final int resultCount;
  final bool searching;

  const DashboardSearchDark({
    super.key,
    required this.controller,
    required this.resultCount,
    required this.searching,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 2, 20, 12),
      padding: const EdgeInsets.all(14),
      decoration: appCardDecoration(
        radius: 22,
      ),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            color: dashboardMutedTextColor(),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              style: TextStyle(
                color: dashboardTextColor(),
                fontWeight: FontWeight.w800,
              ),
              decoration: InputDecoration(
                hintText: 'Search coins...',
                hintStyle: TextStyle(
                  color: dashboardMutedTextColor(),
                ),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (searching)
            const SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                strokeWidth: 2,
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$resultCount',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION J — DASHBOARD MARKET TOOLBAR
// Purpose: Shows loaded count and sort chips.
// Original class name: DashboardMarketToolbarDark
// =====================================================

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
    // Clean sort options requested by user: Rank, 24h Change, and Price only.
    const sorts = [
      'rank',
      'change_24h',
      'price',
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.table_rows_rounded,
                color: AppColors.primary,
                size: 18,
              ),
              const SizedBox(width: 7),
              Text(
                'Market Table',
                style: TextStyle(
                  color: dashboardTextColor(),
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Text(
                '$loadedCount/$totalCount',
                style: TextStyle(
                  color: dashboardMutedTextColor(),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final sort in sorts) ...[
                  _DarkToolbarChip(
                    label: sortChipLabel(sort),
                    selected: selectedSort == sort,
                    onTap: () {
                      onSortTap(sort);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION J1 — DARK TOOLBAR CHIP
// Purpose: Sort chip used inside dashboard toolbar.
// Original class name: _DarkToolbarChip
// =====================================================

class _DarkToolbarChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DarkToolbarChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : dashboardSoftCardColor(),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? AppColors.primary : dashboardBorderColor(),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : dashboardTextColor(),
            fontSize: 12,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION K — DASHBOARD TABLE HEADER
// Purpose: Header above token list rows.
// Original class name: DashboardTableHeaderDark
// =====================================================

class DashboardTableHeaderDark extends StatelessWidget {
  const DashboardTableHeaderDark({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Text(
              'Rank',
              style: _headerStyle(),
            ),
          ),
          Expanded(
            flex: 5,
            child: Text(
              'Coin',
              style: _headerStyle(),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              '24h Change',
              textAlign: TextAlign.right,
              style: _headerStyle(),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              'Price',
              textAlign: TextAlign.right,
              style: _headerStyle(),
            ),
          ),
        ],
      ),
    );
  }

  TextStyle _headerStyle() {
    return TextStyle(
      color: dashboardMutedTextColor(),
      fontSize: 11.5,
      fontWeight: FontWeight.w900,
    );
  }
}

// =====================================================
// SECTION L — DASHBOARD TOKEN ROW
// Purpose: One row in the dashboard token table.
// Original class name: DashboardTokenRowDark
// =====================================================

class DashboardTokenRowDark extends StatelessWidget {
  final Map<String, dynamic> token;
  final int rankFallback;
  final VoidCallback onTap;

  const DashboardTokenRowDark({
    super.key,
    required this.token,
    required this.rankFallback,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final name = safeString(token['name'], symbol);
    final logo = safeString(
      token['logo'],
      safeString(token['image']),
    );

    final rank = coinRankValue(token, rankFallback);
    final price = coinPriceValue(token);
    final change = coinChange24hValue(token);

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: HoverLift(
        lift: 3,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 13,
              vertical: 13,
            ),
            decoration: appCardDecoration(
              radius: 20,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 46,
                  child: Text(
                    '$rank',
                    style: TextStyle(
                      color: dashboardMutedTextColor(),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Expanded(
                  flex: 5,
                  child: Row(
                    children: [
                      TokenLogo(
                        url: logo,
                        symbol: symbol,
                        size: 38,
                        heroTag: 'token-logo-${tokenIdentifier(token)}',
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              symbol.isEmpty ? name : symbol,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: dashboardTextColor(),
                                fontSize: 14.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: dashboardMutedTextColor(),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ChangePill(
                      change: change,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: PriceFlash(
                      value: price,
                      style: TextStyle(
                        color: dashboardTextColor(),
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION M — FAST DASHBOARD NOTICE
// Purpose: Optional informational notice card for fast-loading dashboard.
// Original class name: FastDashboardNotice
// =====================================================

class FastDashboardNotice extends StatelessWidget {
  final VoidCallback? onDismiss;

  const FastDashboardNotice({
    super.key,
    this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.20),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.speed_rounded,
            color: AppColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Dashboard loads the first 10 coins first, then more coins load as you scroll.',
              style: TextStyle(
                color: dashboardTextColor(),
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                height: 1.35,
              ),
            ),
          ),
          if (onDismiss != null)
            IconButton(
              onPressed: onDismiss,
              icon: const Icon(
                Icons.close_rounded,
              ),
            ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION N — DASHBOARD STATS GRID
// Purpose: Reusable grid of dashboard stat cards.
// Original class name: DashboardStatsGrid
// =====================================================

class DashboardStatsGrid extends StatelessWidget {
  final Map<String, dynamic> summary;
  final bool loading;

  const DashboardStatsGrid({
    super.key,
    required this.summary,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final today = unlockSummaryUsd(summary, 'today');
    final seven = unlockSummaryUsd(summary, 'seven_day');
    final thirty = unlockSummaryUsd(summary, 'thirty_day');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: GridView.count(
        crossAxisCount: MediaQuery.of(context).size.width > 720 ? 3 : 1,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: MediaQuery.of(context).size.width > 720 ? 2.5 : 3.5,
        children: [
          StatCard(
            title: 'Today Unlocks',
            value: formatMoney(today),
            icon: Icons.today_rounded,
            color: AppColors.unlocked,
            loading: loading,
          ),
          StatCard(
            title: '7D Unlocks',
            value: formatMoney(seven),
            icon: Icons.calendar_view_week_rounded,
            color: AppColors.locked,
            loading: loading,
          ),
          StatCard(
            title: '30D Unlocks',
            value: formatMoney(thirty),
            icon: Icons.calendar_month_rounded,
            color: AppColors.primary,
            loading: loading,
          ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION O — TOP UNLOCK SECTIONS
// Purpose: Optional grouped unlock section cards for dashboard summary.
// Original class name: TopUnlockSections
// =====================================================

class TopUnlockSections extends StatelessWidget {
  final List<Map<String, dynamic>> rows;
  final ValueChanged<Map<String, dynamic>> onTokenTap;

  const TopUnlockSections({
    super.key,
    required this.rows,
    required this.onTokenTap,
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Top Unlocks',
            style: TextStyle(
              color: dashboardTextColor(),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < rows.take(5).length; i++)
            TopUnlockCard(
              row: rows[i],
              index: i,
              onTap: () {
                onTokenTap(rows[i]);
              },
            ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION O1 — TOP UNLOCK CARD
// Purpose: One top unlock card row.
// Original class name: TopUnlockCard
// =====================================================

class TopUnlockCard extends StatelessWidget {
  final Map<String, dynamic> row;
  final int index;
  final VoidCallback onTap;

  const TopUnlockCard({
    super.key,
    required this.row,
    required this.index,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = safeString(row['symbol']).toUpperCase();
    final name = safeString(row['name'], symbol.isEmpty ? 'Token' : symbol);
    final logo = safeString(
      row['logo_url'],
      safeString(row['logo'], safeString(row['image'])),
    );
    final value = safeString(
      row['usd_value_fmt'],
      safeString(
        row['total_usd_fmt'],
        formatMoney(
          pickFirstValue([
            row['usd_value'],
            row['total_usd'],
            row['unlock_value'],
          ]),
        ),
      ),
    );
    final date = formatDate(
      pickFirstValue([
        row['date'],
        row['unlock_date'],
        row['next_unlock_date'],
      ]),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: appCardDecoration(
            radius: 20,
          ),
          child: Row(
            children: [
              TokenLogo(
                url: logo,
                symbol: symbol,
                size: 40,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$name ${symbol.isNotEmpty ? "($symbol)" : ""}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: dashboardTextColor(),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      date,
                      style: TextStyle(
                        color: dashboardMutedTextColor(),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                value,
                style: const TextStyle(
                  color: AppColors.unlocked,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION O2 — MINI EVENT ROW
// Purpose: Small event row used in compact top unlock sections.
// Original class name: MiniEventRow
// =====================================================

class MiniEventRow extends StatelessWidget {
  final Map<String, dynamic> event;
  final VoidCallback onTap;

  const MiniEventRow({
    super.key,
    required this.event,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = safeString(event['symbol']).toUpperCase();
    final name = safeString(event['name'], symbol);
    final date = formatDate(event['date']);
    final value = safeString(
      event['usd_value_fmt'],
      safeString(event['total_usd_fmt'], formatMoney(event['usd_value'])),
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: 8,
          horizontal: 4,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                symbol.isEmpty ? name : symbol,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: dashboardTextColor(),
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              date,
              style: TextStyle(
                color: dashboardMutedTextColor(),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: const TextStyle(
                color: AppColors.unlocked,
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

// =====================================================
// SECTION P — FEAR & GREED WIDGET
// Purpose: Shows current Fear & Greed score with gauge painter.
// Original class name: FearGreedWidget
// =====================================================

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
    final history = fearHistoryFromEnvelope(data);
    final historyScores = history.map(fearHistoryScore).where((e) => e > 0).toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 2, 20, 14),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: dashboardCardColor(),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: dashboardBorderColor(),
        ),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.045),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: loading && data.isEmpty
          ? const SkeletonBox(
              height: 126,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Fear & Greed Index',
                      style: TextStyle(
                        color: dashboardTextColor(),
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      updatedAgo(updatedAt),
                      style: TextStyle(
                        color: dashboardMutedTextColor(),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 430,
                    ),
                    child: SizedBox(
                      height: 128,
                      child: Stack(
                        alignment: Alignment.bottomCenter,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: FearGaugePainter(
                                score: score,
                              ),
                            ),
                          ),
                          Positioned(
                            bottom: 2,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$score',
                                  style: TextStyle(
                                    color: dashboardTextColor(),
                                    fontSize: 32,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  label,
                                  style: TextStyle(
                                    color: dashboardMutedTextColor(),
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (historyScores.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 42,
                    child: CustomPaint(
                      painter: FearSparkBarsPainter(
                        values: historyScores.take(24).toList(),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

// =====================================================
// SECTION P1 — FEAR DELTA PILL
// Purpose: Small comparison pill for fear-greed changes.
// Original class name: _DeltaPill
// =====================================================

class _DeltaPill extends StatelessWidget {
  final String label;
  final int value;

  const _DeltaPill({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final positive = value >= 0;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 9,
      ),
      decoration: BoxDecoration(
        color: positive
            ? AppColors.unlocked.withValues(alpha: 0.12)
            : AppColors.red.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        '$label: ${positive ? '+' : ''}$value',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: positive ? AppColors.unlocked : AppColors.red,
          fontSize: 12,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

// =====================================================
// SECTION P2 — FEAR COMPARE PILL
// Purpose: Detailed historical fear-greed comparison pill.
// Original class name: _FearComparePill
// =====================================================

class _FearComparePill extends StatelessWidget {
  final String label;
  final Map<String, dynamic> row;
  final int delta;

  const _FearComparePill({
    required this.label,
    required this.row,
    required this.delta,
  });

  @override
  Widget build(BuildContext context) {
    final score = fearHistoryScore(row);
    final text = score > 0
        ? '$label: $score ${fearLabelFromScore(score)} (${delta >= 0 ? '+' : ''}$delta)'
        : '$label: N/A';

    final positive = delta >= 0;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 9,
      ),
      decoration: BoxDecoration(
        color: positive
            ? AppColors.unlocked.withValues(alpha: 0.12)
            : AppColors.red.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: positive ? AppColors.unlocked : AppColors.red,
          fontSize: 11.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

// =====================================================
// SECTION Q — CRYPTO NEWS FEED
// Purpose: Dashboard news feed with category filter and load more.
// Original class name: CryptoNewsFeed
// =====================================================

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
    final categories = [
      'all',
      'bitcoin',
      'ethereum',
      'defi',
      'market',
    ];

    final visibleArticles = articles.take(visibleCount).toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(
        radius: 22,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.article_rounded,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'Crypto News',
                style: TextStyle(
                  color: dashboardTextColor(),
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Text(
                updatedAgo(updatedAt),
                style: TextStyle(
                  color: dashboardMutedTextColor(),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final category in categories) ...[
                  TinyTab(
                    label: category == 'all'
                        ? 'All'
                        : '${category[0].toUpperCase()}${category.substring(1)}',
                    active: selectedCategory == category,
                    onTap: () {
                      onCategoryChanged(category);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (loading && articles.isEmpty)
            const SkeletonBox(
              height: 190,
            )
          else if (articles.isEmpty)
            const EmptyState(
              message: 'No news found right now.',
            )
          else ...[
            for (final article in visibleArticles)
              CryptoNewsItem(
                article: article,
              ),
            if (visibleCount < articles.length)
              Center(
                child: TextButton.icon(
                  onPressed: onLoadMore,
                  icon: const Icon(Icons.expand_more_rounded),
                  label: const Text('Load more news'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

// =====================================================
// SECTION Q1 — CRYPTO NEWS ITEM
// Purpose: One news card inside dashboard news feed.
// Original class name: CryptoNewsItem
// =====================================================

class CryptoNewsItem extends StatelessWidget {
  final Map<String, dynamic> article;

  const CryptoNewsItem({
    super.key,
    required this.article,
  });

  @override
  Widget build(BuildContext context) {
    final title = safeString(article['title'], 'Untitled');
    final source = articleSource(article);
    final url = articleUrl(article);
    final favicon = articleFavicon(article);
    final sentiment = newsSentiment(article);
    final published = timeAgoFrom(
      pickFirstValue([
        article['published_at'],
        article['created_at'],
        article['date'],
        article['timestamp'],
      ]),
    );

    final sentimentColor = sentiment == 'bullish'
        ? AppColors.unlocked
        : sentiment == 'bearish'
            ? AppColors.red
            : AppColors.greyText;

    return InkWell(
      onTap: url.isEmpty
          ? null
          : () async {
              final uri = Uri.tryParse(url);

              if (uri != null) {
                await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                );
              }
            },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: dashboardSoftCardColor(),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: dashboardBorderColor(),
          ),
        ),
        child: Row(
          children: [
            if (favicon.isNotEmpty)
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  favicon,
                  width: 34,
                  height: 34,
                  errorBuilder: (_, __, ___) {
                    return _newsFallbackIcon();
                  },
                ),
              )
            else
              _newsFallbackIcon(),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dashboardTextColor(),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: dashboardMutedTextColor(),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (published.isNotEmpty) ...[
                        Text(
                          ' · ',
                          style: TextStyle(
                            color: dashboardMutedTextColor(),
                          ),
                        ),
                        Text(
                          published,
                          style: TextStyle(
                            color: dashboardMutedTextColor(),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: sentimentColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          sentiment,
                          style: TextStyle(
                            color: sentimentColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.open_in_new_rounded,
              color: dashboardMutedTextColor(),
              size: 17,
            ),
          ],
        ),
      ),
    );
  }

  Widget _newsFallbackIcon() {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        Icons.article_rounded,
        color: AppColors.primary,
        size: 18,
      ),
    );
  }
}

// =====================================================
// SECTION R — TOP UNLOCKS TODAY STRIP
// Purpose: Horizontal dashboard strip for today's top unlocks.
// Original class name: TopUnlocksTodayStrip
// =====================================================

class TopUnlocksTodayStrip extends StatelessWidget {
  final List<Map<String, dynamic>> rows;
  final ValueChanged<Map<String, dynamic>> onTokenTap;

  const TopUnlocksTodayStrip({
    super.key,
    required this.rows,
    required this.onTokenTap,
  });

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 0, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: Row(
              children: [
                const Icon(
                  Icons.lock_clock_rounded,
                  color: AppColors.locked,
                  size: 19,
                ),
                const SizedBox(width: 8),
                Text(
                  'Top Unlocks Today',
                  style: TextStyle(
                    color: dashboardTextColor(),
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 112,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.only(right: 20),
              itemCount: rows.take(10).length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final row = rows[index];
                final symbol = safeString(row['symbol']).toUpperCase();
                final name = safeString(
                  row['name'],
                  symbol.isEmpty ? 'Token' : symbol,
                );
                final logo = safeString(
                  row['logo_url'],
                  safeString(row['logo'], safeString(row['image'])),
                );

                final valueFmt = safeString(
                  pickFirstValue([
                    row['usd_value_fmt'],
                    row['total_usd_fmt'],
                    row['unlock_value_fmt'],
                  ]),
                  formatMoney(
                    pickFirstValue([
                      row['usd_value'],
                      row['total_usd'],
                      row['unlock_value'],
                    ]),
                  ),
                );

                return SizedBox(
                  width: 180,
                  child: InkWell(
                    onTap: () {
                      onTokenTap(row);
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.all(13),
                      decoration: appCardDecoration(
                        radius: 20,
                      ),
                      child: Row(
                        children: [
                          TokenLogo(
                            url: logo,
                            symbol: symbol,
                            size: 40,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  symbol.isEmpty ? name : symbol,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: dashboardTextColor(),
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  valueFmt,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppColors.unlocked,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                const Spacer(),
                                AppChip(
                                  label: unlockTypeLabel(row),
                                  color: unlockTypeColor(unlockTypeLabel(row)),
                                  icon: Icons.lock_open_rounded,
                                  compact: true,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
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

// =====================================================
// SECTION S — DASHBOARD ALERTS SHEET
// Purpose: Local alert rules bottom sheet. Stores alert rules through
// DashboardController using SharedPreferences.
// Original class name: DashboardAlertsSheet
// =====================================================

class DashboardAlertsSheet extends StatefulWidget {
  final DashboardController controller;

  const DashboardAlertsSheet({
    super.key,
    required this.controller,
  });

  @override
  State<DashboardAlertsSheet> createState() => _DashboardAlertsSheetState();
}

// =====================================================
// SECTION S1 — DASHBOARD ALERTS SHEET STATE
// Purpose: Handles token selection, alert type, threshold input,
// alert creation, and deleting saved rules.
// =====================================================

class _DashboardAlertsSheetState extends State<DashboardAlertsSheet> {
  final TextEditingController thresholdController = TextEditingController();

  String kind = 'price';
  Map<String, dynamic>? selectedToken;

  @override
  void dispose() {
    thresholdController.dispose();
    super.dispose();
  }

  String _tokenDropdownValue(Map<String, dynamic> token) {
    final id = tokenIdentifier(token);
    final symbol = tokenSymbolFrom(token);
    final name = safeString(token['name']);

    return '$id|$symbol|$name';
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
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          padding: EdgeInsets.fromLTRB(
            18,
            14,
            18,
            18 + MediaQuery.of(context).viewInsets.bottom,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(28),
            ),
          ),
          child: SingleChildScrollView(
            child: Column(
              children: [
                Container(
                  width: 42,
                  height: 5,
                  decoration: BoxDecoration(
                    color: dashboardBorderColor(),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(
                      Icons.notifications_none_rounded,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Alert Rules',
                      style: TextStyle(
                        color: dashboardTextColor(),
                        fontSize: 21,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () {
                        Navigator.pop(context);
                      },
                      icon: const Icon(
                        Icons.close_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xFF181A21) : AppColors.background,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: dashboardBorderColor(),
                    ),
                  ),
                  child: Column(
                    children: [
                      DropdownButtonFormField<String>(
                        value: selectedToken == null
                            ? null
                            : _tokenDropdownValue(selectedToken!),
                        decoration: const InputDecoration(
                          labelText: 'Token',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final token in tokens)
                            DropdownMenuItem(
                              value: _tokenDropdownValue(token),
                              child: Text(
                                '${tokenSymbolFrom(token)} · ${safeString(token['name'], tokenIdentifier(token))}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          final token = tokens.firstWhere(
                            (e) => _tokenDropdownValue(e) == value,
                            orElse: () => <String, dynamic>{},
                          );

                          setState(() {
                            selectedToken = token.isEmpty ? null : token;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        value: kind,
                        decoration: const InputDecoration(
                          labelText: 'Alert Type',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'price',
                            child: Text('Price above'),
                          ),
                          DropdownMenuItem(
                            value: 'unlock_value',
                            child: Text('Unlock value above'),
                          ),
                          DropdownMenuItem(
                            value: 'pct_unlocking',
                            child: Text('% unlocking above'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;

                          setState(() {
                            kind = value;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: thresholdController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Threshold',
                          hintText: 'Example: 1000000',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: selectedToken == null
                              ? null
                              : () async {
                                  final threshold =
                                      safeNum(thresholdController.text);

                                  if (threshold <= 0) return;

                                  await widget.controller.addAlert(
                                    symbol: tokenSymbolFrom(selectedToken!),
                                    tokenId: tokenIdentifier(selectedToken!),
                                    kind: kind,
                                    threshold: threshold,
                                  );

                                  thresholdController.clear();

                                  if (mounted) {
                                    setState(() {
                                      selectedToken = null;
                                      kind = 'price';
                                    });
                                  }
                                },
                          icon: const Icon(
                            Icons.add_alert_rounded,
                          ),
                          label: const Text(
                            'Add Alert',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Saved Alerts',
                    style: TextStyle(
                      color: dashboardTextColor(),
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                if (widget.controller.alerts.isEmpty)
                  EmptyState(
                    message: 'No alert rules yet.',
                  )
                else
                  for (final alert in widget.controller.alerts)
                    _AlertRuleTile(
                      alertId: alert.id,
                      symbol: alert.symbol,
                      kind: alert.kind,
                      threshold: alert.threshold,
                      onDelete: () {
                        widget.controller.deleteAlert(alert.id);
                      },
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// =====================================================
// SECTION S2 — ALERT RULE TILE
// Purpose: One saved alert rule row inside DashboardAlertsSheet.
// =====================================================

class _AlertRuleTile extends StatelessWidget {
  final String alertId;
  final String symbol;
  final String kind;
  final double threshold;
  final VoidCallback onDelete;

  const _AlertRuleTile({
    required this.alertId,
    required this.symbol,
    required this.kind,
    required this.threshold,
    required this.onDelete,
  });

  String get _kindLabel {
    switch (kind) {
      case 'unlock_value':
        return 'Unlock value above';
      case 'pct_unlocking':
        return '% unlocking above';
      case 'price':
      default:
        return 'Price above';
    }
  }

  @override
  Widget build(BuildContext context) {
    final valueText = kind == 'pct_unlocking'
        ? formatPercent(threshold)
        : formatMoney(threshold);

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(13),
      decoration: appCardDecoration(
        radius: 18,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.notifications_active_rounded,
              color: AppColors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  symbol,
                  style: TextStyle(
                    color: dashboardTextColor(),
                    fontSize: 14.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '$_kindLabel $valueText',
                  style: TextStyle(
                    color: dashboardMutedTextColor(),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onDelete,
            icon: const Icon(
              Icons.delete_outline_rounded,
              color: AppColors.red,
            ),
          ),
        ],
      ),
    );
  }
}
// =====================================================
// SECTION A — IMPORTS
// Purpose: Flutter UI, async helpers, math helpers, app theme/colors,
// API service, dashboard helper functions, shared widgets, and token navigation.
// =====================================================


// =====================================================
// SECTION B — UNLOCK DATA DASHBOARD PAGE
// Purpose: Main Unlock Data screen with 4 sections:
// Coins, Today, 7D, and 30D.
// Original class name: UnlockDataDashboardPage
// =====================================================

class UnlockDataDashboardPage extends StatefulWidget {
  const UnlockDataDashboardPage({
    super.key,
  });

  @override
  State<UnlockDataDashboardPage> createState() =>
      _UnlockDataDashboardPageState();
}

// =====================================================
// SECTION C — PAGE STATE VARIABLES
// Purpose: Stores coins, events, pagination, loading flags, search, sorting,
// and lazy-load state.
// =====================================================

class _UnlockDataDashboardPageState extends State<UnlockDataDashboardPage>
    with AutomaticKeepAliveClientMixin {
  static const int _pageSize = 10;

  List<Map<String, dynamic>> _coins = <Map<String, dynamic>>[];
  int _coinsPage = 0;
  int _coinsTotal = 0;
  int _coinsVisibleCount = _pageSize;

  bool _coinsLoading = false;
  bool _coinsRefreshing = false;
  bool _coinsLoadingMore = false;
  bool _coinsHasMore = true;
  String _coinsError = '';

  bool _todayLoading = false;
  bool _todayRefreshing = false;
  bool _todayLoadingMore = false;
  List<Map<String, dynamic>> _todayEvents = <Map<String, dynamic>>[];
  int _todayPage = 0;
  int _todayTotal = 0;
  bool _todayHasMore = true;

  bool _sevenLoading = false;
  bool _sevenRefreshing = false;
  bool _sevenLoadingMore = false;
  List<Map<String, dynamic>> _sevenEvents = <Map<String, dynamic>>[];
  int _sevenPage = 0;
  int _sevenTotal = 0;
  bool _sevenHasMore = true;

  bool _thirtyLoading = false;
  bool _thirtyRefreshing = false;
  bool _thirtyLoadingMore = false;
  List<Map<String, dynamic>> _thirtyEvents = <Map<String, dynamic>>[];
  int _thirtyPage = 0;
  int _thirtyTotal = 0;
  bool _thirtyHasMore = true;

  String _selectedSection = 'coins';
  String _sort = 'rank';
  String _query = '';

  final TextEditingController _searchCtrl = TextEditingController();

  Timer? _searchDebounce;

  DateTime? _coinsLoadedAt;
  DateTime? _todayLoadedAt;
  DateTime? _sevenLoadedAt;
  DateTime? _thirtyLoadedAt;

  @override
  bool get wantKeepAlive => true;

  // =====================================================
  // SECTION D — LIFECYCLE
  // Purpose: Load coins first. Today/7D/30D load lazily when tapped.
  // =====================================================

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    unawaited(_loadCoins());
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      _loadCoins(force: true),
      _loadToday(force: true),
      _loadSeven(force: true),
      _loadThirty(force: true),
    ]);
  }

  // =====================================================
  // SECTION E — LOAD COINS
  // Purpose: Loads first unlock coins page.
  // Bug fix 1:
  // - Uses ApiService.getUnlockCoinsPage(), which now falls back to /with-unlocks.
  // - Adds a second-chance fallback to ApiService.getWithUnlocks() if the first
  //   response still returns empty.
  // =====================================================

  Future<void> _loadCoins({
    bool force = false,
  }) async {
    if (!mounted) return;

    if (!force &&
        _coinsLoadedAt != null &&
        _coins.isNotEmpty &&
        DateTime.now().difference(_coinsLoadedAt!) <
            const Duration(minutes: 10)) {
      _coinsVisibleCount = _coins.length;
      _coinsHasMore = _query.isEmpty && (_coinsTotal > _coins.length);
      return;
    }

    setState(() {
      _coinsLoading = _coins.isEmpty;
      _coinsRefreshing = _coins.isNotEmpty;
      _coinsLoadingMore = false;
      _coinsError = '';
      _coinsPage = 1;
      _coinsVisibleCount = _pageSize;
      _coinsHasMore = false;
    });

    Map<String, dynamic> sourceData = <String, dynamic>{};

    try {
      final seen = <String>{};
      final coins = <Map<String, dynamic>>[];

      void addCoin(Map<String, dynamic> row) {
        final id = _coinStableKey(row);

        if (id.isEmpty || !seen.add(id)) return;

        coins.add(
          <String, dynamic>{
            ...row,
            'has_unlock_data': row['has_unlock_data'] ?? true,
          },
        );
      }

      sourceData = await ApiService.getUnlockCoinsPage(
        page: 1,
        limit: _pageSize,
        force: force,
      ).timeout(
        const Duration(seconds: 12),
        onTimeout: () => <String, dynamic>{
          '_error': 'unlock data timeout',
        },
      );

      for (final row in _extractCoins(sourceData)) {
        addCoin(row);
      }

      // Second-chance fallback required for the backend bug where
      // /unlocks-coins can return empty even when /with-unlocks has data.
      if (coins.isEmpty) {
        final fallback = await ApiService.getWithUnlocks(
          force: force,
          limit: 200,
        ).timeout(
          const Duration(seconds: 12),
          onTimeout: () => <String, dynamic>{
            '_error': 'with-unlocks timeout',
          },
        );

        if (_extractCoins(fallback).isNotEmpty) {
          sourceData = fallback;

          for (final row in _extractCoins(fallback)) {
            addCoin(row);
          }
        }
      }

      final backendTotal = safeNum(
        pickFirstValue([
          sourceData['total'],
          sourceData['tokens_with_unlock_data'],
          sourceData['total_tokens'],
          sourceData['tokens_count'],
          sourceData['total_count'],
          sourceData['count'],
        ]),
      ).toInt();

      final backendHasMore = sourceData['has_more'] == true ||
          sourceData['has_next'] == true ||
          sourceData['next_page'] != null;

      final sorted = sortDashboardRows(coins, 'rank');

      if (!mounted) return;

      setState(() {
        _coins = sorted;
        _coinsPage = 1;
        _coinsVisibleCount = _coins.length;
        _coinsTotal =
            backendTotal > 0 ? math.max(backendTotal, _coins.length) : _coins.length;
        _coinsHasMore =
            _query.isEmpty && (backendHasMore || (_coinsTotal > _coins.length));
        _coinsLoading = false;
        _coinsRefreshing = false;
        _coinsLoadingMore = false;
        _coinsLoadedAt = DateTime.now();
        _coinsError = _coins.isEmpty
            ? safeString(sourceData['_error'], 'No unlock coins returned')
            : '';
      });

      // Enrich in the background after first rows are visible.
      unawaited(_enrichCoinsWithMarket(force: force));
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _coinsLoading = false;
        _coinsRefreshing = false;
        _coinsLoadingMore = false;
        _coinsError = e.toString();
      });
    }
  }

  // =====================================================
  // SECTION F — ENRICH COINS WITH MARKET DATA
  // Purpose: Merges unlock rows with already-loaded dashboard market data.
  // Bug fix 3:
  // - Reuses DashboardController.instance.tokens if available.
  // - Only fetches top 1000 from API if dashboard tokens are empty.
  // =====================================================

  Future<void> _enrichCoinsWithMarket({
    bool force = false,
  }) async {
    if (_coins.isEmpty) return;

    try {
      List<Map<String, dynamic>> marketRows = DashboardController.instance.tokens;

      if (marketRows.isEmpty) {
        marketRows = await ApiService.getTopTokensCached(
          limit: 200,
          ttl: const Duration(minutes: 30),
          force: force,
        ).timeout(
          const Duration(seconds: 12),
          onTimeout: () => <Map<String, dynamic>>[],
        );
      }

      if (!mounted || marketRows.isEmpty || _coins.isEmpty) return;

      final marketIndex = _buildCoinMarketIndex(marketRows);

      final enriched = _coins
          .map(
            (row) => _mergeUnlockCoinWithMarket(
              row,
              marketIndex,
            ),
          )
          .toList();

      setState(() {
        _coins = _sortUnlockCoins(enriched, _sort);
      });
    } catch (_) {}
  }

  // =====================================================
  // SECTION G — LOAD MORE COINS
  // Purpose: Loads next unlock coin page using stable button pagination.
  // Includes fallback again if next page returns empty.
  // =====================================================

  Future<void> _loadMoreCoins() async {
    if (!mounted) return;
    if (_query.isNotEmpty ||
        _coinsLoading ||
        _coinsRefreshing ||
        _coinsLoadingMore) {
      return;
    }

    if (!_coinsHasMore) return;

    final nextPage = _coinsPage + 1;

    setState(() {
      _coinsLoadingMore = true;
    });

    try {
      Map<String, dynamic> data = await ApiService.getUnlockCoinsPage(
        page: nextPage,
        limit: _pageSize,
      ).timeout(
        const Duration(seconds: 12),
        onTimeout: () => <String, dynamic>{
          '_error': 'unlock data timeout',
        },
      );

      var newRows = _extractCoins(data);

      if (newRows.isEmpty && _coins.isEmpty) {
        data = await ApiService.getWithUnlocks(
          limit: 200,
        ).timeout(
          const Duration(seconds: 12),
          onTimeout: () => <String, dynamic>{
            '_error': 'with-unlocks timeout',
          },
        );

        newRows = _extractCoins(data);
      }

      final total = safeNum(
        pickFirstValue([
          data['total'],
          data['total_count'],
          data['tokens_with_unlock_data'],
          data['count'],
        ]),
      ).toInt();

      final backendHasMore = data['has_more'] == true ||
          data['has_next'] == true ||
          data['next_page'] != null;

      if (!mounted) return;

      setState(() {
        final merged = <Map<String, dynamic>>[];
        final seen = <String>{};

        for (final row in _coins) {
          final id = _coinStableKey(row);

          if (id.isEmpty || !seen.add(id)) continue;

          merged.add(row);
        }

        for (final row in newRows) {
          final id = _coinStableKey(row);

          if (id.isEmpty || !seen.add(id)) continue;

          merged.add(
            <String, dynamic>{
              ...row,
              'has_unlock_data': row['has_unlock_data'] ?? true,
            },
          );
        }

        _coins = _sortUnlockCoins(merged, _sort);
        _coinsPage = nextPage;
        _coinsVisibleCount = _coins.length;
        _coinsTotal =
            total > 0 ? math.max(total, _coins.length) : math.max(_coinsTotal, _coins.length);
        _coinsHasMore =
            _query.isEmpty && (backendHasMore || (_coinsTotal > _coins.length));
        _coinsLoadingMore = false;
        _coinsLoadedAt = DateTime.now();

        if (newRows.isEmpty && !backendHasMore && _coinsTotal <= _coins.length) {
          _coinsHasMore = false;
        }
      });

      unawaited(_enrichCoinsWithMarket(force: false));
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _coinsLoadingMore = false;
        _coinsError = e.toString();
      });
    }
  }

  // =====================================================
  // SECTION H — EVENT LOADERS
  // Purpose: Today, 7D, and 30D event loading.
  // These are lazy-loaded only when their tab is selected.
  // =====================================================

  Future<void> _loadToday({
    bool force = false,
  }) {
    return _loadEventsPage(
      range: 'today',
      reset: true,
      force: force,
    );
  }

  Future<void> _loadSeven({
    bool force = false,
  }) {
    return _loadEventsPage(
      range: '7d',
      reset: true,
      force: force,
    );
  }

  Future<void> _loadThirty({
    bool force = false,
  }) {
    return _loadEventsPage(
      range: '30d',
      reset: true,
      force: force,
    );
  }

  Future<void> _loadMoreToday() {
    return _loadEventsPage(
      range: 'today',
      reset: false,
      force: false,
    );
  }

  Future<void> _loadMoreSeven() {
    return _loadEventsPage(
      range: '7d',
      reset: false,
      force: false,
    );
  }

  Future<void> _loadMoreThirty() {
    return _loadEventsPage(
      range: '30d',
      reset: false,
      force: false,
    );
  }

  // =====================================================
  // SECTION I — LOAD EVENTS PAGE
  // Purpose: General paginated loader for Today, 7D, and 30D events.
  // =====================================================

  Future<void> _loadEventsPage({
    required String range,
    required bool reset,
    bool force = false,
  }) async {
    if (!mounted) return;

    bool loadingMore;
    bool hasMore;
    int currentPage;
    DateTime? loadedAt;
    List<Map<String, dynamic>> currentEvents;

    switch (range) {
      case '7d':
        loadingMore = _sevenLoadingMore;
        hasMore = _sevenHasMore;
        currentPage = _sevenPage;
        loadedAt = _sevenLoadedAt;
        currentEvents = _sevenEvents;
        break;

      case '30d':
        loadingMore = _thirtyLoadingMore;
        hasMore = _thirtyHasMore;
        currentPage = _thirtyPage;
        loadedAt = _thirtyLoadedAt;
        currentEvents = _thirtyEvents;
        break;

      case 'today':
      default:
        loadingMore = _todayLoadingMore;
        hasMore = _todayHasMore;
        currentPage = _todayPage;
        loadedAt = _todayLoadedAt;
        currentEvents = _todayEvents;
        break;
    }

    if (loadingMore && !reset) return;
    if (!reset && !hasMore) return;

    if (reset &&
        !force &&
        loadedAt != null &&
        currentEvents.isNotEmpty &&
        DateTime.now().difference(loadedAt) < const Duration(minutes: 5)) {
      return;
    }

    final nextPage = reset ? 1 : currentPage + 1;

    _setEventsLoading(
      range: range,
      reset: reset,
      loading: true,
    );

    try {
      final data = await ApiService.getUnlocksRange(
        range: range,
        page: nextPage,
        limit: _pageSize,
        force: force,
      ).timeout(
        const Duration(seconds: 12),
        onTimeout: () => <String, dynamic>{
          '_error': 'unlock events timeout',
        },
      );

      final events = _extractEvents(data);
      final total = _eventTotalFromEnvelope(data, events.length);
      final backendHasMore = _eventsHasMoreFromEnvelope(data, events.length);

      if (!mounted) return;

      _applyEventsResult(
        range: range,
        reset: reset,
        page: nextPage,
        events: events,
        total: total,
        hasMore: backendHasMore,
      );
    } catch (_) {
      if (!mounted) return;

      _setEventsLoading(
        range: range,
        reset: reset,
        loading: false,
      );
    }
  }

  // =====================================================
  // SECTION J — EVENT STATE HELPERS
  // Purpose: Updates correct event tab flags and lists.
  // =====================================================

  void _setEventsLoading({
    required String range,
    required bool reset,
    required bool loading,
  }) {
    if (!mounted) return;

    setState(() {
      switch (range) {
        case '7d':
          if (reset) {
            _sevenLoading = loading && _sevenEvents.isEmpty;
            _sevenRefreshing = loading && _sevenEvents.isNotEmpty;
          } else {
            _sevenLoadingMore = loading;
          }
          break;

        case '30d':
          if (reset) {
            _thirtyLoading = loading && _thirtyEvents.isEmpty;
            _thirtyRefreshing = loading && _thirtyEvents.isNotEmpty;
          } else {
            _thirtyLoadingMore = loading;
          }
          break;

        case 'today':
        default:
          if (reset) {
            _todayLoading = loading && _todayEvents.isEmpty;
            _todayRefreshing = loading && _todayEvents.isNotEmpty;
          } else {
            _todayLoadingMore = loading;
          }
          break;
      }
    });
  }

  void _applyEventsResult({
    required String range,
    required bool reset,
    required int page,
    required List<Map<String, dynamic>> events,
    required int total,
    required bool hasMore,
  }) {
    setState(() {
      switch (range) {
        case '7d':
          _sevenEvents = reset
              ? events
              : _mergeEvents(
                  _sevenEvents,
                  events,
                );
          _sevenPage = page;
          _sevenTotal = total > 0
              ? math.max(
                  total,
                  _sevenEvents.length,
                )
              : _sevenEvents.length;
          _sevenHasMore =
              hasMore || (_sevenTotal > _sevenEvents.length && events.isNotEmpty);
          _sevenLoading = false;
          _sevenRefreshing = false;
          _sevenLoadingMore = false;
          _sevenLoadedAt = DateTime.now();
          break;

        case '30d':
          _thirtyEvents = reset
              ? events
              : _mergeEvents(
                  _thirtyEvents,
                  events,
                );
          _thirtyPage = page;
          _thirtyTotal = total > 0
              ? math.max(
                  total,
                  _thirtyEvents.length,
                )
              : _thirtyEvents.length;
          _thirtyHasMore =
              hasMore || (_thirtyTotal > _thirtyEvents.length && events.isNotEmpty);
          _thirtyLoading = false;
          _thirtyRefreshing = false;
          _thirtyLoadingMore = false;
          _thirtyLoadedAt = DateTime.now();
          break;

        case 'today':
        default:
          _todayEvents = reset
              ? events
              : _mergeEvents(
                  _todayEvents,
                  events,
                );
          _todayPage = page;
          _todayTotal = total > 0
              ? math.max(
                  total,
                  _todayEvents.length,
                )
              : _todayEvents.length;
          _todayHasMore =
              hasMore || (_todayTotal > _todayEvents.length && events.isNotEmpty);
          _todayLoading = false;
          _todayRefreshing = false;
          _todayLoadingMore = false;
          _todayLoadedAt = DateTime.now();
          break;
      }
    });
  }

  // =====================================================
  // SECTION K — DATA EXTRACTORS
  // Purpose: Robustly normalizes different backend response shapes.
  // =====================================================

  List<Map<String, dynamic>> _extractCoins(dynamic value) {
    if (value is List) return asList(value);
    if (value is! Map) return <Map<String, dynamic>>[];

    final map = Map<String, dynamic>.from(value);

    for (final key in [
      'tokens',
      'coins',
      'items',
      'results',
      'data',
      'with_unlocks',
      'unlock_coins',
      'tokens_with_unlock_data',
    ]) {
      final raw = map[key];

      if (raw is List) {
        final rows = asList(raw);

        if (rows.isNotEmpty) return rows;
      }

      if (raw is Map) {
        final nested = _extractCoins(raw);

        if (nested.isNotEmpty) return nested;
      }
    }

    return <Map<String, dynamic>>[];
  }

  List<Map<String, dynamic>> _extractEvents(dynamic value) {
    if (value is List) return asList(value);
    if (value is! Map) return <Map<String, dynamic>>[];

    final map = Map<String, dynamic>.from(value);

    final calendar = asList(map['calendar']);

    if (calendar.isNotEmpty) {
      final out = <Map<String, dynamic>>[];

      for (final day in calendar) {
        final date = safeString(day['date']);

        for (final event in asList(day['events'])) {
          out.add(
            <String, dynamic>{
              ...event,
              if (safeString(event['date']).isEmpty) 'date': date,
            },
          );
        }
      }

      if (out.isNotEmpty) return out;
    }

    for (final key in [
      'events',
      'items',
      'results',
      'data',
      'today_unlocks',
      'seven_day_unlocks',
      'seven_days',
      'thirty_day_unlocks',
      'thirty_days',
      'top_unlocks',
      'all_events',
    ]) {
      final raw = map[key];

      if (raw is List) {
        final rows = asList(raw);

        if (rows.isNotEmpty) return rows;
      }

      if (raw is Map) {
        final nested = _extractEvents(raw);

        if (nested.isNotEmpty) return nested;
      }
    }

    return <Map<String, dynamic>>[];
  }

  int _eventTotalFromEnvelope(
    Map<String, dynamic> data,
    int fallback,
  ) {
    return safeNum(
      pickFirstValue([
        data['total'],
        data['total_count'],
        data['event_count'],
        data['events_count'],
        data['count'],
        nestedMap(data['summary'])['count'],
        nestedMap(data['data'])['count'],
      ]),
    ).toInt().clamp(0, 999999);
  }

  bool _eventsHasMoreFromEnvelope(
    Map<String, dynamic> data,
    int returnedCount,
  ) {
    return data['has_more'] == true ||
        data['has_next'] == true ||
        data['next_page'] != null ||
        returnedCount >= _pageSize;
  }

  // =====================================================
  // SECTION L — MERGE / KEY HELPERS
  // Purpose: Stable IDs prevent duplicate coins/events after pagination.
  // =====================================================

  String _coinStableKey(Map<String, dynamic> row) {
    return safeString(
      row['identifier'],
      safeString(
        row['coingecko_id'],
        safeString(
          row['id'],
          safeString(
            row['slug'],
            safeString(row['symbol']).toLowerCase(),
          ),
        ),
      ),
    ).toLowerCase();
  }

  String _eventStableKey(Map<String, dynamic> event) {
    final parts = [
      safeString(event['date']),
      safeString(event['title']),
      safeString(event['event_type']),
      safeString(
        event['total_tokens'],
        safeString(
          event['amount'],
          safeString(event['tokens']),
        ),
      ),
      safeString(
        event['token_id'],
        safeString(
          event['coingecko_id'],
          safeString(event['symbol']),
        ),
      ),
    ];

    return parts.join('|').toLowerCase();
  }

  List<Map<String, dynamic>> _mergeEvents(
    List<Map<String, dynamic>> oldEvents,
    List<Map<String, dynamic>> newEvents,
  ) {
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];

    for (final event in [
      ...oldEvents,
      ...newEvents,
    ]) {
      final key = _eventStableKey(event);

      if (key.isEmpty || !seen.add(key)) continue;

      out.add(event);
    }

    out.sort(
      (a, b) => safeString(a['date']).compareTo(
        safeString(b['date']),
      ),
    );

    return out;
  }

  // =====================================================
  // SECTION M — MARKET ENRICH HELPERS
  // Purpose: Match unlock coin rows with dashboard market rows by id/symbol/name.
  // =====================================================

  Map<String, Map<String, dynamic>> _buildCoinMarketIndex(
    List<Map<String, dynamic>> rows,
  ) {
    final index = <String, Map<String, dynamic>>{};

    for (final row in rows) {
      final keys = <String>[
        tokenIdentifier(row),
        safeString(row['coingecko_id']),
        safeString(row['id']),
        safeString(row['slug']),
        safeString(row['symbol']).toLowerCase(),
        safeString(row['name']).toLowerCase(),
      ];

      for (final key in keys) {
        final clean = key.trim().toLowerCase();

        if (clean.isNotEmpty) {
          index.putIfAbsent(clean, () => row);
        }
      }
    }

    return index;
  }

  Map<String, dynamic> _mergeUnlockCoinWithMarket(
    Map<String, dynamic> row,
    Map<String, Map<String, dynamic>> marketIndex,
  ) {
    final keys = <String>[
      tokenIdentifier(row),
      safeString(row['coingecko_id']),
      safeString(row['id']),
      safeString(row['slug']),
      safeString(row['symbol']).toLowerCase(),
      safeString(row['name']).toLowerCase(),
    ];

    Map<String, dynamic> market = <String, dynamic>{};

    for (final key in keys) {
      final clean = key.trim().toLowerCase();

      if (clean.isEmpty) continue;

      final found = marketIndex[clean];

      if (found != null) {
        market = found;
        break;
      }
    }

    if (market.isEmpty) return row;

    return <String, dynamic>{
      ...market,
      ...row,
      'price_raw': pickFirstValue([
        row['price_raw'],
        row['current_price'],
        market['price_raw'],
        market['current_price'],
        market['price'],
      ]),
      'change_24h': pickFirstValue([
        row['change_24h'],
        row['price_change_percentage_24h'],
        market['change_24h'],
        market['price_change_percentage_24h'],
      ]),
      'rank': pickFirstValue([
        row['rank'],
        market['rank'],
      ]),
      'logo': safeString(
        row['logo'],
        safeString(
          row['logo_url'],
          safeString(
            row['image'],
            safeString(
              market['logo'],
              safeString(market['image']),
            ),
          ),
        ),
      ),
      'image': safeString(
        row['image'],
        safeString(
          row['logo_url'],
          safeString(
            row['logo'],
            safeString(
              market['image'],
              safeString(market['logo']),
            ),
          ),
        ),
      ),
    };
  }

  // =====================================================
  // SECTION N — SEARCH / SORT HELPERS
  // Purpose: Filters and sorts unlock coins by selected sort chip.
  // =====================================================

  List<Map<String, dynamic>> get _filteredCoinsAll {
    final query = _query.trim().toLowerCase();
    var list = List<Map<String, dynamic>>.from(_coins);

    if (query.isNotEmpty) {
      list = list.where((row) {
        return _coinSearchText(row).contains(query);
      }).toList();
    }

    return _sortUnlockCoins(list, _sort);
  }

  List<Map<String, dynamic>> get _filteredCoins {
    final list = _filteredCoinsAll;

    if (_query.isNotEmpty) return list;

    return list.take(_coinsVisibleCount).toList();
  }

  String _coinSearchText(Map<String, dynamic> row) {
    return [
      safeString(row['name']),
      safeString(row['symbol']),
      safeString(row['id']),
      safeString(row['identifier']),
      safeString(row['coingecko_id']),
      safeString(row['slug']),
    ].join(' ').toLowerCase();
  }

  List<Map<String, dynamic>> _sortUnlockCoins(
    List<Map<String, dynamic>> rows,
    String sort,
  ) {
    final list = List<Map<String, dynamic>>.from(rows);

    int cmpDesc(double a, double b) => b.compareTo(a);
    int cmpAsc(double a, double b) => a.compareTo(b);

    list.sort((a, b) {
      switch (sortApiValue(sort)) {
        case 'price':
          return cmpDesc(
            coinPriceValue(a),
            coinPriceValue(b),
          );

        case 'unlock_value':
          return cmpDesc(
            coinUnlockUsd(a),
            coinUnlockUsd(b),
          );

        case 'next_unlock':
          return cmpAsc(
            coinNextUnlockSortValue(a).toDouble(),
            coinNextUnlockSortValue(b).toDouble(),
          );

        case 'change_24h':
          return cmpDesc(
            coinChange24hValue(a),
            coinChange24hValue(b),
          );

        case 'pct_unlocking':
          return cmpDesc(
            coinPctUnlocking(a),
            coinPctUnlocking(b),
          );

        case 'rank':
        default:
          final ra = safeNum(a['rank']);
          final rb = safeNum(b['rank']);

          if (ra <= 0 && rb <= 0) return 0;
          if (ra <= 0) return 1;
          if (rb <= 0) return -1;

          return ra.compareTo(rb);
      }
    });

    return list;
  }

  void _onSearchChanged(String q) {
    final nextQuery = q.trim();

    _searchDebounce?.cancel();

    if (!mounted) return;

    setState(() {
      _query = nextQuery;
      _coinsHasMore = _query.isEmpty &&
          (_coinsVisibleCount < _coins.length || (_coinsTotal > _coins.length));
    });

    if (nextQuery.isEmpty) {
      return;
    }

    _searchDebounce = Timer(
      const Duration(milliseconds: 300),
      () async {
        final activeQuery = nextQuery;

        try {
          final data = await ApiService.searchUnlockCoins(
            activeQuery,
            limit: 50,
          );

          if (!mounted || _query.trim() != activeQuery) return;

          final backendRows = _extractCoins(data);

          if (backendRows.isEmpty) return;

          setState(() {
            final merged = <Map<String, dynamic>>[];
            final seen = <String>{};

            for (final row in _coins) {
              final key = _coinStableKey(row);

              if (key.isEmpty || !seen.add(key)) continue;

              merged.add(row);
            }

            for (final row in backendRows) {
              final key = _coinStableKey(row);

              if (key.isEmpty || !seen.add(key)) continue;

              merged.add(row);
            }

            _coins = _sortUnlockCoins(merged, _sort);
            _coinsTotal = math.max(_coinsTotal, _coins.length);
            _coinsHasMore = false;
            _coinsLoadedAt = DateTime.now();
          });
        } catch (_) {}
      },
    );
  }

  bool _handleAutoLoadMore(ScrollNotification notification) {
    // Stable mode: only the Load More button advances pagination.
    // Auto-scroll loading caused race conditions in Chrome when the first page
    // did not fill the full viewport.
    return false;
  }

  // =====================================================
  // SECTION O — TIME HELPER
  // Purpose: Simple "updated x minutes ago" label for footer.
  // =====================================================

  String _timeAgo(DateTime time) {
    final diff = DateTime.now().difference(time);

    if (diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';

    return '${diff.inDays}d ago';
  }

  // =====================================================
  // SECTION P — MAIN BUILD
  // Purpose: Builds the page header, section tabs, and active section.
  // =====================================================

  @override
  Widget build(BuildContext context) {
    super.build(context);

    final dark = appIsDarkMode();
    final bg = dashboardBackgroundColor();
    final card = dashboardCardColor();
    final text = dashboardTextColor();
    final muted = dashboardMutedTextColor();
    final border = dashboardBorderColor();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(
                20,
                14,
                16,
                10,
              ),
              color: bg,
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_open_rounded,
                    color: AppColors.unlocked,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Unlock Data',
                    style: TextStyle(
                      color: text,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: (_coinsRefreshing ||
                            _todayRefreshing ||
                            _sevenRefreshing ||
                            _thirtyRefreshing)
                        ? null
                        : _refreshAll,
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: (_coinsRefreshing ||
                              _todayRefreshing ||
                              _sevenRefreshing ||
                              _thirtyRefreshing)
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            )
                          : Icon(
                              Icons.refresh_rounded,
                              color: muted,
                              size: 22,
                            ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              color: bg,
              padding: const EdgeInsets.fromLTRB(
                16,
                0,
                16,
                8,
              ),
              child: Row(
                children: [
                  _SectionTab(
                    label: 'Coins',
                    icon: Icons.monetization_on_outlined,
                    selected: _selectedSection == 'coins',
                    count: _coinsTotal > 0 ? _coinsTotal : _coins.length,
                    onTap: () {
                      setState(() {
                        _selectedSection = 'coins';
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                  _SectionTab(
                    label: 'Today',
                    icon: Icons.today_outlined,
                    selected: _selectedSection == 'today',
                    count: _todayTotal > 0 ? _todayTotal : _todayEvents.length,
                    onTap: () {
                      setState(() {
                        _selectedSection = 'today';
                      });

                      if (_todayLoadedAt == null && !_todayLoading) {
                        unawaited(_loadToday());
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  _SectionTab(
                    label: '7D',
                    icon: Icons.date_range_outlined,
                    selected: _selectedSection == '7d',
                    count: _sevenTotal > 0 ? _sevenTotal : _sevenEvents.length,
                    onTap: () {
                      setState(() {
                        _selectedSection = '7d';
                      });

                      if (_sevenLoadedAt == null && !_sevenLoading) {
                        unawaited(_loadSeven());
                      }
                    },
                  ),
                  const SizedBox(width: 8),
                  _SectionTab(
                    label: '30D',
                    icon: Icons.calendar_view_month_outlined,
                    selected: _selectedSection == '30d',
                    count: _thirtyTotal > 0 ? _thirtyTotal : _thirtyEvents.length,
                    onTap: () {
                      setState(() {
                        _selectedSection = '30d';
                      });

                      if (_thirtyLoadedAt == null && !_thirtyLoading) {
                        unawaited(_loadThirty());
                      }
                    },
                  ),
                ],
              ),
            ),
            Divider(
              color: border,
              height: 1,
              thickness: 1,
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: _buildSection(
                  dark,
                  bg,
                  card,
                  text,
                  muted,
                  border,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =====================================================
  // SECTION Q — ACTIVE SECTION ROUTER
  // Purpose: Shows Coins, Today, 7D, or 30D tab content.
  // =====================================================

  Widget _buildSection(
    bool dark,
    Color bg,
    Color card,
    Color text,
    Color muted,
    Color border,
  ) {
    switch (_selectedSection) {
      case 'coins':
        return _buildCoinsSection(
          dark,
          bg,
          card,
          text,
          muted,
          border,
        );

      case 'today':
        return _buildEventsSection(
          'today',
          _todayLoading,
          _todayRefreshing,
          _todayLoadingMore,
          _todayHasMore,
          _todayTotal,
          _todayEvents,
          dark,
          bg,
          card,
          text,
          muted,
          border,
          onRefresh: () => _loadToday(force: true),
          onLoadMore: _loadMoreToday,
        );

      case '7d':
        return _buildEventsSection(
          '7d',
          _sevenLoading,
          _sevenRefreshing,
          _sevenLoadingMore,
          _sevenHasMore,
          _sevenTotal,
          _sevenEvents,
          dark,
          bg,
          card,
          text,
          muted,
          border,
          onRefresh: () => _loadSeven(force: true),
          onLoadMore: _loadMoreSeven,
        );

      case '30d':
        return _buildEventsSection(
          '30d',
          _thirtyLoading,
          _thirtyRefreshing,
          _thirtyLoadingMore,
          _thirtyHasMore,
          _thirtyTotal,
          _thirtyEvents,
          dark,
          bg,
          card,
          text,
          muted,
          border,
          onRefresh: () => _loadThirty(force: true),
          onLoadMore: _loadMoreThirty,
        );

      default:
        return const SizedBox.shrink();
    }
  }

  // =====================================================
  // SECTION R — COINS SECTION UI
  // Purpose: Search bar, sort button, coin count, coin rows, load more footer,
  // and clean pull-to-refresh empty/error UI.
  // =====================================================

  Widget _buildCoinsSection(
    bool dark,
    Color bg,
    Color card,
    Color text,
    Color muted,
    Color border,
  ) {
    final coins = _filteredCoins;

    return NotificationListener<ScrollNotification>(
      onNotification: _handleAutoLoadMore,
      child: RefreshIndicator(
        onRefresh: () => _loadCoins(force: true),
        color: AppColors.primary,
        backgroundColor: dark ? const Color(0xFF1B1C22) : Colors.white,
        child: CustomScrollView(
          key: const PageStorageKey<String>('unlock-coins-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          color: dashboardFieldColor(),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: border,
                          ),
                        ),
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: _onSearchChanged,
                          style: TextStyle(
                            color: text,
                            fontSize: 13.5,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Search unlock coins…',
                            hintStyle: TextStyle(
                              color: muted,
                              fontSize: 13.5,
                            ),
                            prefixIcon: Icon(
                              Icons.search,
                              color: muted,
                              size: 18,
                            ),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _SortButton(
                      sort: _sort,
                      muted: muted,
                      text: text,
                      border: border,
                      onChanged: (sort) {
                        setState(() {
                          _sort = sort;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ),
            if (_query.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    8,
                  ),
                  child: Text(
                    _coinsLoading
                        ? 'Loading coins…'
                        : 'Loaded ${_coins.length} of ${_coinsTotal > 0 ? _coinsTotal : _coins.length} coins',
                    style: TextStyle(
                      color: muted,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (_coinsLoading)
              const SliverToBoxAdapter(
                child: _LoadingSection(
                  label: 'Loading first 10 unlock coins…',
                ),
              )
            else if (_coinsError.isNotEmpty && coins.isEmpty)
              SliverToBoxAdapter(
                child: _CleanUnlockEmptyState(
                  icon: Icons.lock_outline_rounded,
                  title: 'Could not load unlock data.',
                  message: 'Pull down to refresh or check your connection.',
                  muted: muted,
                ),
              )
            else if (coins.isEmpty)
              SliverToBoxAdapter(
                child: _CleanUnlockEmptyState(
                  icon: _query.isNotEmpty ? Icons.search_off_rounded : Icons.inbox_rounded,
                  title: _query.isNotEmpty
                      ? 'No coins found for $_query'
                      : 'No coins with unlock data found.',
                  message: _query.isNotEmpty
                      ? 'Try another coin name or symbol.'
                      : 'Pull down to refresh or check again later.',
                  muted: muted,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  0,
                  16,
                  8,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      return _UnlockCoinRow(
                        coin: coins[index],
                        rank: index + 1,
                        onTap: () {
                          openTokenDetail(
                            context,
                            coins[index],
                          );
                        },
                      );
                    },
                    childCount: coins.length,
                  ),
                ),
              ),
            if (!_coinsLoading &&
                _query.isEmpty &&
                (_coinsHasMore || _coinsLoadingMore))
              SliverToBoxAdapter(
                child: _LoadMoreFooter(
                  loading: _coinsLoadingMore,
                  hasMore: _coinsHasMore,
                  onTap: _loadMoreCoins,
                  text: text,
                  muted: muted,
                  border: border,
                ),
              )
            else if (!_coinsLoading && _coinsLoadedAt != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(
                    bottom: 20,
                    top: 8,
                  ),
                  child: Center(
                    child: Text(
                      '${coins.length} coins · Updated ${_timeAgo(_coinsLoadedAt!)}',
                      style: TextStyle(
                        color: muted,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // =====================================================
  // SECTION S — EVENTS SECTION UI
  // Purpose: Shared UI for Today, 7D, and 30D event sections.
  // =====================================================

  Widget _buildEventsSection(
    String range,
    bool loading,
    bool refreshing,
    bool loadingMore,
    bool hasMore,
    int total,
    List<Map<String, dynamic>> events,
    bool dark,
    Color bg,
    Color card,
    Color text,
    Color muted,
    Color border, {
    required Future<void> Function() onRefresh,
    required Future<void> Function() onLoadMore,
  }) {
    final title = range == 'today'
        ? 'Today Unlocks'
        : range == '7d'
            ? 'Next 7 Days'
            : 'Next 30 Days';

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.primary,
      backgroundColor: dark ? const Color(0xFF1B1C22) : Colors.white,
      child: CustomScrollView(
        key: PageStorageKey<String>('unlock-events-$range-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                16,
                12,
                16,
                8,
              ),
              child: Row(
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: text,
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const Spacer(),
                  if (refreshing)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  else
                    Text(
                      total > 0 ? '$total events' : '${events.length} events',
                      style: TextStyle(
                        color: muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (loading)
            SliverToBoxAdapter(
              child: _LoadingSection(
                label: 'Loading $title…',
              ),
            )
          else if (events.isEmpty)
            SliverToBoxAdapter(
              child: _CleanUnlockEmptyState(
                icon: Icons.event_busy_rounded,
                title: 'No events found',
                message: 'Pull down to refresh.',
                muted: muted,
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                16,
                0,
                16,
                8,
              ),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    return _UnlockEventRow(
                      event: events[index],
                      onTap: () {
                        openTokenDetail(
                          context,
                          events[index],
                        );
                      },
                    );
                  },
                  childCount: events.length,
                ),
              ),
            ),
          if (!loading && (hasMore || loadingMore))
            SliverToBoxAdapter(
              child: _LoadMoreFooter(
                loading: loadingMore,
                hasMore: hasMore,
                onTap: onLoadMore,
                text: text,
                muted: muted,
                border: border,
              ),
            )
          else if (!loading && events.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(
                  bottom: 20,
                  top: 8,
                ),
                child: Center(
                  child: Text(
                    '${events.length} events loaded',
                    style: TextStyle(
                      color: muted,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION T — CLEAN EMPTY / ERROR STATE
// Purpose: Replaces scary backend/Chrome error message with simple UI.
// Bug fix 1 UI requirement:
// - Shows icon + "Pull down to refresh".
// =====================================================

class _CleanUnlockEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Color muted;

  const _CleanUnlockEmptyState({
    required this.icon,
    required this.title,
    required this.message,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          children: [
            Icon(
              icon,
              size: 42,
              color: muted,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: dashboardTextColor(),
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: muted,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION U — LOAD MORE FOOTER
// Purpose: Button/footer for loading more coins/events.
// Original class name: _LoadMoreFooter
// =====================================================

class _LoadMoreFooter extends StatelessWidget {
  final bool loading;
  final bool hasMore;
  final Future<void> Function() onTap;
  final Color text;
  final Color muted;
  final Color border;

  const _LoadMoreFooter({
    required this.loading,
    required this.hasMore,
    required this.onTap,
    required this.text,
    required this.muted,
    required this.border,
  });

  @override
  Widget build(BuildContext context) {
    if (!hasMore && !loading) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        16,
        8,
        16,
        22,
      ),
      child: InkWell(
        onTap: loading ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: dashboardCardColor(),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: border,
            ),
          ),
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  )
                : Text(
                    'Load More',
                    style: TextStyle(
                      color: text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION V — SECTION TAB
// Purpose: Top tabs for Coins, Today, 7D, and 30D.
// Original class name: _SectionTab
// =====================================================

class _SectionTab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final int count;
  final VoidCallback onTap;

  const _SectionTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? AppColors.primary.withValues(alpha: 0.14)
        : dashboardCardColor();

    final border = selected
        ? AppColors.primary.withValues(alpha: 0.30)
        : dashboardBorderColor();

    final color = selected ? AppColors.primary : dashboardMutedTextColor();

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 9,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: border,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: color,
                size: 17,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                count > 999 ? '999+' : '$count',
                style: TextStyle(
                  color: color.withValues(alpha: 0.85),
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION W — SORT BUTTON
// Purpose: Opens bottom sheet to select coin sorting.
// Original class name: _SortButton
// =====================================================

class _SortButton extends StatelessWidget {
  final String sort;
  final Color muted;
  final Color text;
  final Color border;
  final ValueChanged<String> onChanged;

  const _SortButton({
    required this.sort,
    required this.muted,
    required this.text,
    required this.border,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () {
        showModalBottomSheet<void>(
          context: context,
          backgroundColor: Colors.transparent,
          builder: (_) {
            return _SortSheet(
              sort: sort,
              onChanged: onChanged,
            );
          },
        );
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(
          horizontal: 11,
        ),
        decoration: BoxDecoration(
          color: dashboardFieldColor(),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: border,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.sort_rounded,
              color: muted,
              size: 18,
            ),
            const SizedBox(width: 5),
            Text(
              'Sort',
              style: TextStyle(
                color: text,
                fontSize: 12.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION X — SORT SHEET
// Purpose: Bottom sheet with available sort options.
// Original class name: _SortSheet
// =====================================================

class _SortSheet extends StatelessWidget {
  final String sort;
  final ValueChanged<String> onChanged;

  const _SortSheet({
    required this.sort,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const options = [
      'rank',
      'unlock_value',
      'next_unlock',
      'change_24h',
      'pct_unlocking',
      'price',
    ];

    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(
        radius: 26,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 5,
              decoration: BoxDecoration(
                color: dashboardBorderColor(),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Sort Unlock Coins',
                style: TextStyle(
                  color: dashboardTextColor(),
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final option in options)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                onTap: () {
                  onChanged(option);
                  Navigator.pop(context);
                },
                leading: Icon(
                  sort == option
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: sort == option
                      ? AppColors.primary
                      : dashboardMutedTextColor(),
                ),
                title: Text(
                  sortChipLabel(option),
                  style: TextStyle(
                    color: dashboardTextColor(),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION Y — LOADING SECTION
// Purpose: Center loading state inside unlock data tabs.
// Original class name: _LoadingSection
// =====================================================

class _LoadingSection extends StatelessWidget {
  final String label;

  const _LoadingSection({
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: dashboardMutedTextColor(),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION Z — UNLOCK COIN ROW
// Purpose: One coin row in Unlock Data > Coins tab.
// Original class name: _UnlockCoinRow
// =====================================================

class _UnlockCoinRow extends StatelessWidget {
  final Map<String, dynamic> coin;
  final int rank;
  final VoidCallback onTap;

  const _UnlockCoinRow({
    required this.coin,
    required this.rank,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(coin);
    final name = safeString(
      coin['name'],
      symbol.isEmpty ? 'Token' : symbol,
    );

    final logo = safeString(
      coin['logo'],
      safeString(
        coin['logo_url'],
        safeString(coin['image']),
      ),
    );

    final unlockUsd = coinUnlockUsd(coin);
    final unlockValue = unlockUsd > 0 ? coinUnlockUsdFmt(coin) : '';
    final price = coinPriceValue(coin);
    final change = coinChange24hValue(coin);
    final nextDate = coinNextUnlockDate(coin);

    final dateText = nextDate == null
        ? safeString(
            pickFirstValue([
              coin['next_unlock_date'],
              coin['unlock_date'],
              coin['date'],
            ]),
            'No date',
          )
        : nextDate.toIso8601String().substring(0, 10);

    return Padding(
      padding: const EdgeInsets.only(
        bottom: 8,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: appCardDecoration(
            radius: 18,
          ),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: Text(
                  '$rank',
                  style: TextStyle(
                    color: dashboardMutedTextColor(),
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              TokenLogo(
                url: logo,
                symbol: symbol,
                size: 38,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      symbol.isEmpty ? name : symbol,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: dashboardTextColor(),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: dashboardMutedTextColor(),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (unlockValue.isNotEmpty) ...[
                    Text(
                      unlockValue,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.unlocked,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                  ],
                  Text(
                    dateText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dashboardMutedTextColor(),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (price > 0) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formatPrice(price),
                          style: TextStyle(
                            color: dashboardTextColor(),
                            fontSize: 10.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${change >= 0 ? '+' : ''}${change.toStringAsFixed(2)}%',
                          style: TextStyle(
                            color: change >= 0
                                ? AppColors.unlocked
                                : AppColors.red,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================
// SECTION AA — UNLOCK EVENT ROW
// Purpose: One event row in Today, 7D, or 30D tab.
// Original class name: _UnlockEventRow
// =====================================================

class _UnlockEventRow extends StatelessWidget {
  final Map<String, dynamic> event;
  final VoidCallback onTap;

  const _UnlockEventRow({
    required this.event,
    required this.onTap,
  });

  double _eventUsdValue(Map<String, dynamic> e) {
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

  String _eventUsdFmt(Map<String, dynamic> e) {
    final direct = safeString(
      e['total_usd_fmt'],
      safeString(
        e['unlock_day_dollar_value_fmt'],
        safeString(
          e['current_value_usd_fmt'],
          safeString(e['usd_value_fmt']),
        ),
      ),
    );

    if (direct.isNotEmpty) return direct;

    return formatMoney(_eventUsdValue(e));
  }

  @override
  Widget build(BuildContext context) {
    final symbol = safeString(event['symbol']).toUpperCase();
    final name = safeString(
      event['name'],
      symbol.isEmpty ? 'Token' : symbol,
    );

    final logo = safeString(
      event['logo_url'],
      safeString(
        event['logo'],
        safeString(event['image']),
      ),
    );

    final date = formatDate(
      pickFirstValue([
        event['date'],
        event['unlock_date'],
        event['next_unlock_date'],
      ]),
    );

    final valueFmt = _eventUsdFmt(event);
    final type = unlockTypeLabel(event);

    return Padding(
      padding: const EdgeInsets.only(
        bottom: 8,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: appCardDecoration(
            radius: 18,
          ),
          child: Row(
            children: [
              TokenLogo(
                url: logo,
                symbol: symbol,
                size: 38,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      symbol.isEmpty ? name : symbol,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: dashboardTextColor(),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$name · $date',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: dashboardMutedTextColor(),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    valueFmt,
                    style: const TextStyle(
                      color: AppColors.unlocked,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  AppChip(
                    label: type,
                    color: unlockTypeColor(type),
                    icon: Icons.lock_open_rounded,
                    compact: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
// =====================================================
// SECTION A — IMPORTS
// Purpose: News screen, news detail screen, image loading,
// URL launcher, controller/API helpers, dashboard header, and shared UI.
// =====================================================


// =====================================================
// SECTION B — NEWS PAGE
// Purpose: Main News tab screen.
// It loads crypto news through DashboardController and opens articles
// inside NewsDetailPage first.
// Original class name: NewsPage
// =====================================================

class NewsPage extends StatefulWidget {
  const NewsPage({
    super.key,
  });

  @override
  State<NewsPage> createState() => _NewsPageState();
}

// =====================================================
// SECTION C — NEWS PAGE STATE
// Purpose: Keeps News tab alive, loads news after first frame,
// supports pull-to-refresh, categories, and load more.
// =====================================================

class _NewsPageState extends State<NewsPage>
    with AutomaticKeepAliveClientMixin {
  final DashboardController controller = DashboardController.instance;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.loadNews(
        force: false,
      );
    });
  }

  Future<void> _refreshNews() {
    return controller.loadNews(
      category: controller.selectedNewsCategory,
      force: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return AnimatedBuilder(
      animation: Listenable.merge([
        controller,
        AppThemeController.instance,
      ]),
      builder: (context, _) {
        return Scaffold(
          backgroundColor: dashboardBackgroundColor(),
          body: RefreshIndicator(
            onRefresh: _refreshNews,
            color: AppColors.primary,
            backgroundColor:
                appIsDarkMode() ? const Color(0xFF1B1C22) : Colors.white,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                const SliverToBoxAdapter(
                  child: AppHeader(
                    title: 'News',
                    subtitle: 'Read inside the app first, then open source',
                  ),
                ),
                SliverToBoxAdapter(
                  child: NewsFeedPanel(
                    articles: controller.news,
                    loading: controller.newsLoading,
                    selectedCategory: controller.selectedNewsCategory,
                    visibleCount: controller.visibleNewsCount,
                    updatedAt: controller.newsFetchedAt,
                    onCategoryChanged: (category) {
                      controller.loadNews(
                        category: category,
                        force: true,
                      );
                    },
                    onLoadMore: controller.loadMoreNews,
                  ),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(
                    height: 80,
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

// =====================================================
// SECTION D — NEWS FEED PANEL
// Purpose: News list panel with category tabs and article rows.
// This is local to NewsPage so tapping a row opens NewsDetailPage
// instead of opening the source link directly.
// =====================================================

class NewsFeedPanel extends StatelessWidget {
  final List<Map<String, dynamic>> articles;
  final bool loading;
  final String selectedCategory;
  final int visibleCount;
  final DateTime? updatedAt;
  final ValueChanged<String> onCategoryChanged;
  final VoidCallback onLoadMore;

  const NewsFeedPanel({
    super.key,
    required this.articles,
    required this.loading,
    required this.selectedCategory,
    required this.visibleCount,
    required this.updatedAt,
    required this.onCategoryChanged,
    required this.onLoadMore,
  });

  List<Map<String, dynamic>> _filteredArticles() {
    if (selectedCategory == 'all') {
      return articles;
    }

    return articles.where((article) {
      final category = articleCategory(article);
      final title = safeString(article['title']).toLowerCase();
      final source = articleSource(article).toLowerCase();
      final needle = selectedCategory.toLowerCase();

      if (category == needle || category.contains(needle)) return true;

      if (needle == 'btc') {
        return title.contains('bitcoin') ||
            title.contains('btc') ||
            source.contains('bitcoin');
      }

      if (needle == 'eth') {
        return title.contains('ethereum') || title.contains('eth');
      }

      if (needle == 'defi') {
        return title.contains('defi') ||
            title.contains('decentralized finance');
      }

      if (needle == 'unlocks') {
        return title.contains('unlock') || title.contains('vesting');
      }

      return title.contains(needle);
    }).toList();
  }

  String _tabLabel(String tab) {
    switch (tab) {
      case 'btc':
        return 'BTC';
      case 'eth':
        return 'ETH';
      case 'defi':
        return 'DeFi';
      case 'unlocks':
        return 'Unlocks';
      case 'all':
      default:
        return 'All';
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = appIsDarkMode();
    final filtered = _filteredArticles();
    final visible = filtered.take(visibleCount).toList();

    const tabs = [
      'all',
      'btc',
      'eth',
      'defi',
      'unlocks',
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(
        20,
        0,
        20,
        14,
      ),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dashboardCardColor(),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: dashboardBorderColor(),
        ),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // =====================================================
          // SECTION D1 — NEWS PANEL HEADER
          // Purpose: Title and last updated label.
          // =====================================================

          Row(
            children: [
              Text(
                'Crypto News',
                style: TextStyle(
                  color: dashboardTextColor(),
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              Text(
                updatedAgo(updatedAt),
                style: TextStyle(
                  color: dashboardMutedTextColor(),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // =====================================================
          // SECTION D2 — CATEGORY TABS
          // Purpose: Filter news by all, BTC, ETH, DeFi, and unlocks.
          // =====================================================

          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final tab in tabs) ...[
                  TinyTab(
                    label: _tabLabel(tab),
                    active: selectedCategory == tab,
                    onTap: () {
                      onCategoryChanged(tab);
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),

          const SizedBox(height: 10),

          // =====================================================
          // SECTION D3 — NEWS LIST BODY
          // Purpose: Loading skeleton, empty message, article rows, load more.
          // =====================================================

          if (loading && articles.isEmpty)
            const SkeletonBox(
              height: 178,
            )
          else if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: 16,
              ),
              child: Text(
                'News source unavailable.',
                style: TextStyle(
                  color: dashboardMutedTextColor(),
                  fontWeight: FontWeight.w800,
                ),
              ),
            )
          else
            Column(
              children: [
                for (final article in visible)
                  NewsArticleRow(
                    article: article,
                  ),
                if (visibleCount < filtered.length)
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: onLoadMore,
                      child: const Text(
                        'Load more',
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION E — NEWS ARTICLE ROW
// Purpose: One article row in the NewsPage list.
// On tap, opens NewsDetailPage inside the app.
// Original class name in monolithic file: CryptoNewsItem
// New local split-file name: NewsArticleRow
// =====================================================

class NewsArticleRow extends StatelessWidget {
  final Map<String, dynamic> article;

  const NewsArticleRow({
    super.key,
    required this.article,
  });

  void _openDetail(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NewsDetailPage(
          initialArticle: article,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sentiment = newsSentiment(article);

    final color = sentiment == 'bullish'
        ? AppColors.unlocked
        : sentiment == 'bearish'
            ? AppColors.red
            : AppColors.greyText;

    final sourceName = articleSource(article);

    final timeAgo = timeAgoFrom(
      pickFirstValue([
        article['published_at'],
        article['pubDate'],
        article['date'],
      ]),
    );

    final title = safeString(
      article['title'],
      'Untitled crypto update',
    );

    final summary = safeString(
      article['summary'],
      safeString(article['description']),
    );

    return InkWell(
      onTap: () => _openDetail(context),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: 9,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TokenLogo(
              url: articleFavicon(article),
              symbol: sourceName,
              size: 34,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // =====================================================
                  // SECTION E1 — SOURCE / TIME / SENTIMENT ROW
                  // Purpose: Shows article source, age, and sentiment badge.
                  // =====================================================

                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color:
                                  AppColors.primary.withValues(alpha: 0.16),
                            ),
                          ),
                          child: Text(
                            sourceName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      if (timeAgo.isNotEmpty)
                        Text(
                          timeAgo,
                          style: TextStyle(
                            color: dashboardMutedTextColor(),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          sentiment,
                          style: TextStyle(
                            color: color,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 7),

                  // =====================================================
                  // SECTION E2 — ARTICLE TITLE
                  // Purpose: Main headline.
                  // =====================================================

                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dashboardTextColor(),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w900,
                      height: 1.25,
                    ),
                  ),

                  // =====================================================
                  // SECTION E3 — ARTICLE SUMMARY
                  // Purpose: Optional short preview text.
                  // =====================================================

                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: dashboardMutedTextColor(),
                        fontSize: 12.2,
                        fontWeight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: dashboardMutedTextColor(),
              size: 22,
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION F — NEWS DETAIL PAGE
// Purpose: Reads article detail inside the app first.
// Then user can open original source from the button.
// Original class name: NewsDetailPage
// =====================================================

class NewsDetailPage extends StatefulWidget {
  final Map<String, dynamic> initialArticle;

  const NewsDetailPage({
    super.key,
    required this.initialArticle,
  });

  @override
  State<NewsDetailPage> createState() => _NewsDetailPageState();
}

// =====================================================
// SECTION G — NEWS DETAIL STATE
// Purpose: Loads full article body using detail_endpoint or id,
// then merges backend article detail into initial article.
// =====================================================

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

    setState(() {
      loading = true;
    });

    final data = await ApiService.getNewsDetail(target);

    if (!mounted) return;

    setState(() {
      if (data['_error'] == null && data.isNotEmpty) {
        article = {
          ...article,
          ...data,
          ...asMap(data['article']),
        };
      }

      loading = false;
    });
  }

  // =====================================================
  // SECTION G1 — OPEN ORIGINAL SOURCE
  // Purpose: Opens article source link in in-app browser view.
  // =====================================================

  Future<void> _openOriginalSource(String url) async {
    if (url.isEmpty) return;

    final uri = Uri.tryParse(url);

    if (uri == null) return;

    await launchUrl(
      uri,
      mode: LaunchMode.inAppBrowserView,
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = safeString(
      article['title'],
      'Untitled crypto update',
    );

    final summary = safeString(
      article['summary'],
      safeString(article['description']),
    );

    final body = safeString(
      article['body'],
      safeString(
        article['content'],
        summary,
      ),
    );

    final sourceName = articleSource(article);

    final image = safeString(
      article['image'],
      safeString(article['image_url']),
    );

    final url = articleUrl(article);
    final related = asList(article['related_coins']);

    final articleTime = timeAgoFrom(
      pickFirstValue([
        article['published_at'],
        article['pubDate'],
        article['date'],
      ]),
    );

    return Scaffold(
      backgroundColor: dashboardBackgroundColor(),
      body: CustomScrollView(
        slivers: [
          // =====================================================
          // SECTION H — DETAIL HEADER
          // Purpose: News detail header with close button.
          // =====================================================

          SliverToBoxAdapter(
            child: AppHeader(
              title: 'News Detail',
              subtitle: sourceName,
              trailing: IconButton(
                onPressed: () {
                  Navigator.of(context).maybePop();
                },
                icon: const Icon(
                  Icons.close_rounded,
                  color: Colors.white,
                ),
              ),
            ),
          ),

          // =====================================================
          // SECTION I — ARTICLE CONTENT CARD
          // Purpose: Image, title, source, body, related coins, source button.
          // =====================================================

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                16,
                4,
                16,
                20,
              ),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: appCardDecoration(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // =====================================================
                    // SECTION I1 — ARTICLE IMAGE
                    // Purpose: Optional article image from backend.
                    // =====================================================

                    if (image.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: CachedNetworkImage(
                          imageUrl: image,
                          height: 190,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          placeholder: (_, __) {
                            return const SkeletonBox(
                              height: 190,
                            );
                          },
                          errorWidget: (_, __, ___) {
                            return const SizedBox.shrink();
                          },
                        ),
                      ),

                    if (image.isNotEmpty) const SizedBox(height: 16),

                    // =====================================================
                    // SECTION I2 — TITLE
                    // Purpose: Main article headline.
                    // =====================================================

                    Text(
                      title,
                      style: TextStyle(
                        color: dashboardTextColor(),
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        height: 1.16,
                      ),
                    ),

                    const SizedBox(height: 10),

                    // =====================================================
                    // SECTION I3 — SOURCE AND TIME
                    // Purpose: Article source and published time label.
                    // =====================================================

                    Text(
                      '$sourceName${articleTime.isNotEmpty ? ' • $articleTime' : ''}',
                      style: const TextStyle(
                        color: AppColors.greyText,
                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    if (loading) ...[
                      const SizedBox(height: 16),
                      const LinearProgressIndicator(
                        minHeight: 2,
                      ),
                    ],

                    const SizedBox(height: 18),

                    // =====================================================
                    // SECTION I4 — BODY
                    // Purpose: Full article body if backend provides it,
                    // otherwise fallback message.
                    // =====================================================

                    SelectableText(
                      body.isEmpty
                          ? 'No full article body was provided by the backend. Use the source button below for the full article.'
                          : body,
                      style: TextStyle(
                        fontSize: 15.5,
                        height: 1.55,
                        color: dashboardTextColor(),
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    // =====================================================
                    // SECTION I5 — RELATED COINS
                    // Purpose: Optional related coin chips.
                    // Bug fix: original snippet had ".[" here; corrected to "...[".
                    // =====================================================

                    if (related.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text(
                        'Related coins',
                        style: TextStyle(
                          color: dashboardTextColor(),
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final coin in related)
                            AppChip(
                              label: safeString(
                                coin['symbol'],
                                safeString(
                                  coin['name'],
                                  'Coin',
                                ),
                              ).toUpperCase(),
                              color: AppColors.primary,
                              icon: Icons.currency_bitcoin_rounded,
                              compact: true,
                            ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 22),

                    // =====================================================
                    // SECTION I6 — OPEN SOURCE BUTTON
                    // Purpose: Opens original article source link.
                    // =====================================================

                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: url.isEmpty
                            ? null
                            : () {
                                _openOriginalSource(url);
                              },
                        icon: const Icon(
                          Icons.open_in_new_rounded,
                        ),
                        label: const Text(
                          'Open original source',
                        ),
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
// =====================================================
// SECTION A — IMPORTS
// Purpose: Flutter UI, app theme/colors, API service,
// formatter helpers, shared UI widgets, and token-detail navigation.
// =====================================================


// =====================================================
// SECTION B — CALENDAR LOCAL HELPERS
// Purpose: These helpers are local to CalendarPage so this file does not
// depend on TokenDetailPage helper functions.
// =====================================================

List<Map<String, dynamic>> calendarNormalizeEventsFromEnvelope(dynamic value) {
  if (value == null) return <Map<String, dynamic>>[];
  if (value is List) return asList(value);
  if (value is! Map) return <Map<String, dynamic>>[];

  final map = Map<String, dynamic>.from(value);

  final calendar = asList(map['calendar']);

  if (calendar.isNotEmpty) {
    final out = <Map<String, dynamic>>[];

    for (final day in calendar) {
      final date = safeString(day['date']);

      for (final event in asList(day['events'])) {
        out.add(
          <String, dynamic>{
            ...event,
            if (safeString(event['date']).isEmpty) 'date': date,
          },
        );
      }
    }

    if (out.isNotEmpty) return out;
  }

  for (final key in [
    'events',
    'items',
    'results',
    'data',
    'today_unlocks',
    'top_today_unlocks',
    'seven_day_unlocks',
    'seven_days',
    'top_7d_unlocks',
    'thirty_day_unlocks',
    'thirty_days',
    'top_30d_unlocks',
    'top_unlocks',
    'future_events',
    'all_events',
  ]) {
    final raw = map[key];

    if (raw is List) {
      final rows = asList(raw);

      if (rows.isNotEmpty) return rows;
    }

    if (raw is Map) {
      final nested = calendarNormalizeEventsFromEnvelope(raw);

      if (nested.isNotEmpty) return nested;
    }
  }

  return <Map<String, dynamic>>[];
}

String calendarEventStableKey(Map<String, dynamic> event) {
  final parts = [
    safeString(event['date']),
    safeString(event['title']),
    safeString(event['event_type']),
    safeString(
      event['total_tokens'],
      safeString(
        event['amount'],
        safeString(event['tokens']),
      ),
    ),
    safeString(
      event['token_id'],
      safeString(
        event['coingecko_id'],
        safeString(event['symbol']),
      ),
    ),
  ];

  return parts.join('|').toLowerCase();
}

double calendarEventTokensValue(Map<String, dynamic> event) {
  return safeNum(
    pickFirstValue([
      event['total_tokens'],
      event['total_tokens_fmt'],
      event['tokens'],
      event['tokens_fmt'],
      event['amount'],
      event['amount_fmt'],
      event['amount_tokens'],
      event['amount_tokens_fmt'],
      event['unlock_amount'],
      event['unlock_amount_fmt'],
    ]),
  );
}

double calendarEventUsdValue(Map<String, dynamic> event) {
  return safeNum(
    pickFirstValue([
      event['total_usd'],
      event['total_usd_fmt'],
      event['unlock_day_dollar_value'],
      event['unlock_day_dollar_value_fmt'],
      event['current_value_usd'],
      event['current_value_usd_fmt'],
      event['usd_value'],
      event['usd_value_fmt'],
      event['value_usd'],
      event['value_usd_fmt'],
      event['total_value_usd'],
      event['total_value_usd_fmt'],
    ]),
  );
}

String calendarEventUsdFmt(Map<String, dynamic> event) {
  final direct = safeString(
    event['total_usd_fmt'],
    safeString(
      event['unlock_day_dollar_value_fmt'],
      safeString(
        event['current_value_usd_fmt'],
        safeString(event['usd_value_fmt']),
      ),
    ),
  );

  if (direct.isNotEmpty) return direct;

  return formatMoney(calendarEventUsdValue(event));
}

String calendarEventsTotalUsdFmt(List<Map<String, dynamic>> events) {
  return formatMoney(
    events.fold<double>(
      0,
      (sum, event) => sum + calendarEventUsdValue(event),
    ),
  );
}

String calendarEventsTotalTokensFmt(
  List<Map<String, dynamic>> events,
  String symbol,
) {
  return formatTokens(
    events.fold<double>(
      0,
      (sum, event) => sum + calendarEventTokensValue(event),
    ),
    symbol,
  );
}

List<Map<String, dynamic>> calendarGroupEventsByDate(
  List<Map<String, dynamic>> events,
) {
  final grouped = <String, List<Map<String, dynamic>>>{};

  for (final event in events) {
    final date = formatDate(
      pickFirstValue([
        event['date'],
        event['unlock_date'],
        event['next_unlock_date'],
      ]),
    );

    grouped.putIfAbsent(date, () => <Map<String, dynamic>>[]).add(event);
  }

  final rows = <Map<String, dynamic>>[];

  for (final entry in grouped.entries) {
    final rowsForDay = entry.value;

    rows.add(
      <String, dynamic>{
        'date': entry.key,
        'count': rowsForDay.length,
        'events': rowsForDay,
        'total_tokens_usd_fmt': calendarEventsTotalUsdFmt(rowsForDay),
      },
    );
  }

  rows.sort(
    (a, b) => safeString(a['date']).compareTo(
      safeString(b['date']),
    ),
  );

  return rows;
}

// =====================================================
// SECTION C — CALENDAR PAGE
// Purpose: Unlock Calendar screen showing Today, 7D, and 30D unlock windows.
// Original class name: CalendarPage
// =====================================================

class CalendarPage extends StatefulWidget {
  const CalendarPage({
    super.key,
  });

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

// =====================================================
// SECTION D — CALENDAR PAGE STATE
// Purpose: Stores selected range, API data, merged events,
// pagination state, and retry flag.
// =====================================================

class _CalendarPageState extends State<CalendarPage> {
  int days = 0;

  bool loading = true;
  bool loadingMore = false;

  String error = '';

  Map<String, dynamic> data = <String, dynamic>{};
  List<Map<String, dynamic>> events = <Map<String, dynamic>>[];

  int currentPage = 0;
  bool hasMore = true;

  static const int pageLimit = 10;

  final ScrollController _calendarScrollController = ScrollController();

  bool _initialCalendarRetryDone = false;

  String get rangeKey {
    if (days == 0) return 'today';
    if (days == 7) return '7d';

    return '30d';
  }

  // =====================================================
  // SECTION E — LIFECYCLE
  // Purpose: Load calendar after first frame and clean scroll controller.
  // =====================================================

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        load(
          reset: true,
          force: true,
        );
      }
    });
  }

  @override
  void dispose() {
    _calendarScrollController.dispose();
    super.dispose();
  }

  // =====================================================
  // SECTION F — RANGE SELECTION
  // Purpose: Switch between Today, 7D, and 30D and reload from page 1.
  // =====================================================

  void _selectDays(int value) {
    if (days == value && !loading && !loadingMore) return;

    setState(() {
      days = value;
      events = <Map<String, dynamic>>[];
      data = <String, dynamic>{
        'calendar': <Map<String, dynamic>>[],
      };
      currentPage = 0;
      hasMore = true;
      _initialCalendarRetryDone = false;
    });

    load(
      reset: true,
      force: true,
    );
  }

  // =====================================================
  // SECTION G — LOAD CALENDAR DATA
  // Purpose: Loads unlock events for selected range with pagination.
  // Cold-start fix:
  // - If the first page returns empty, retry once after 900ms.
  // =====================================================

  Future<void> load({
    bool reset = true,
    bool force = false,
  }) async {
    if (loadingMore || (loading && !reset)) return;
    if (!reset && !hasMore) return;

    try {
      setState(() {
        error = '';

        if (reset) {
          loading = true;
          loadingMore = false;
          currentPage = 0;
          hasMore = true;
          events = <Map<String, dynamic>>[];
          data = <String, dynamic>{
            'calendar': <Map<String, dynamic>>[],
          };
        } else {
          loadingMore = true;
        }
      });

      final nextPage = reset ? 1 : currentPage + 1;
      final range = rangeKey;

      var unlockData = await ApiService.getUnlocksRange(
        range: range,
        page: nextPage,
        limit: pageLimit,
        force: reset || force,
      );

      var pageEvents = calendarNormalizeEventsFromEnvelope(unlockData);

      // On cold backend start, unlock indexes can finish a moment after the
      // Calendar page opens. If the first page comes back empty, retry once
      // instead of leaving the screen blank until manual refresh.
      if (reset &&
          nextPage == 1 &&
          pageEvents.isEmpty &&
          !_initialCalendarRetryDone) {
        _initialCalendarRetryDone = true;

        await Future<void>.delayed(
          const Duration(milliseconds: 900),
        );

        unlockData = await ApiService.getUnlocksRange(
          range: range,
          page: nextPage,
          limit: pageLimit,
          force: true,
        );

        pageEvents = calendarNormalizeEventsFromEnvelope(unlockData);
      }

      final merged = <Map<String, dynamic>>[];
      final seen = <String>{};

      if (!reset) {
        for (final event in events) {
          final key = calendarEventStableKey(event);

          if (seen.add(key)) merged.add(event);
        }
      }

      for (final event in pageEvents) {
        final key = calendarEventStableKey(event);

        if (seen.add(key)) merged.add(event);
      }

      if (!mounted) return;

      setState(() {
        events = merged;
        data = <String, dynamic>{
          'calendar': calendarGroupEventsByDate(events),
          'source': '/unlocks?range=$range&page=$nextPage&limit=$pageLimit',
          'total': unlockData['total'],
          'has_more': unlockData['has_more'],
        };
        currentPage = nextPage;
        hasMore = unlockData['has_more'] == true && pageEvents.isNotEmpty;
        loading = false;
        loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        error = e.toString();
        loading = false;
        loadingMore = false;
      });
    }
  }

  // =====================================================
  // SECTION H — REFRESH / LOAD MORE
  // Purpose: Pull-to-refresh and footer pagination actions.
  // =====================================================

  Future<void> _refresh() async {
    _initialCalendarRetryDone = false;

    await load(
      reset: true,
      force: true,
    );
  }

  Future<void> _loadMore() async {
    await load(
      reset: false,
    );
  }

  // =====================================================
  // SECTION I — BUILD METHOD
  // Purpose: Builds header, range tabs, loading state, empty state,
  // grouped day cards, error text, and load-more button.
  // =====================================================

  @override
  Widget build(BuildContext context) {
    if (error.isNotEmpty && events.isEmpty) {
      return Scaffold(
        backgroundColor: dashboardBackgroundColor(),
        body: ErrorState(
          title: 'Calendar failed',
          message: error,
          onRetry: () => load(
            reset: true,
            force: true,
          ),
        ),
      );
    }

    final rows = asList(data['calendar']);
    final total = safeNum(data['total']).toInt();

    return Scaffold(
      backgroundColor: dashboardBackgroundColor(),
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: AppColors.primary,
        backgroundColor:
            appIsDarkMode() ? const Color(0xFF1B1C22) : Colors.white,
        child: CustomScrollView(
          controller: _calendarScrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // =====================================================
            // SECTION I1 — PAGE HEADER
            // Purpose: Title, subtitle, and refresh button.
            // =====================================================

            SliverToBoxAdapter(
              child: AppHeader(
                title: 'Unlock Calendar',
                subtitle: 'Today, 7D and 30D unlock windows',
                trailing: IconButton(
                  onPressed: loading || loadingMore ? null : _refresh,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: Colors.white,
                  ),
                ),
              ),
            ),

            // =====================================================
            // SECTION I2 — RANGE TABS
            // Purpose: Switch between Today, 7D, and 30D.
            // =====================================================

            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  12,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      TinyTab(
                        label: 'Today',
                        active: days == 0,
                        onTap: () => _selectDays(0),
                      ),
                      const SizedBox(width: 8),
                      TinyTab(
                        label: '7D',
                        active: days == 7,
                        onTap: () => _selectDays(7),
                      ),
                      const SizedBox(width: 8),
                      TinyTab(
                        label: '30D',
                        active: days == 30,
                        onTap: () => _selectDays(30),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // =====================================================
            // SECTION I3 — CONTENT BODY
            // Purpose: Loading, empty, or day-grouped event cards.
            // =====================================================

            if (loading)
              SliverList.builder(
                itemCount: 2,
                itemBuilder: (context, i) {
                  return const Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      12,
                    ),
                    child: CalendarLoadingCard(),
                  );
                },
              )
            else if (rows.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: EmptyState(
                    message: 'No calendar events found.',
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      12,
                    ),
                    child: CalendarDayCard(
                      day: rows[i],
                    ),
                  );
                },
              ),

            // =====================================================
            // SECTION I4 — NON-BLOCKING ERROR TEXT
            // Purpose: Shows error only if some events are already loaded.
            // =====================================================

            if (!loading && error.isNotEmpty && events.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    12,
                  ),
                  child: Text(
                    error,
                    style: const TextStyle(
                      color: AppColors.red,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),

            // =====================================================
            // SECTION I5 — LOAD MORE FOOTER
            // Purpose: Manual pagination button.
            // =====================================================

            if (!loading && rows.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    14,
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed:
                              loadingMore || !hasMore ? null : _loadMore,
                          icon: loadingMore
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.expand_more_rounded,
                                ),
                          label: Text(
                            loadingMore
                                ? 'Loading more...'
                                : hasMore
                                    ? 'Load more events${total > 0 ? ' (${events.length}/$total)' : ''}'
                                    : 'You have reached the end',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            const SliverToBoxAdapter(
              child: SizedBox(
                height: 34,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION J — CALENDAR DAY CARD
// Purpose: One grouped date card containing all events for that day.
// Original class name: CalendarDayCard
// =====================================================

class CalendarDayCard extends StatelessWidget {
  final Map<String, dynamic> day;

  const CalendarDayCard({
    super.key,
    required this.day,
  });

  @override
  Widget build(BuildContext context) {
    final events = asList(day['events']);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // =====================================================
          // SECTION J1 — DAY HEADER
          // Purpose: Date, event count, and total USD unlock value.
          // =====================================================

          Row(
            children: [
              Expanded(
                child: Text(
                  formatDate(day['date']),
                  style: TextStyle(
                    color: dashboardTextColor(),
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${safeNum(day['count']).toInt()} events',
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w900,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  safeString(
                    day['total_tokens_usd_fmt'],
                    r'$0.00',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: AppColors.info,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // =====================================================
          // SECTION J2 — EVENT ROWS
          // Purpose: Displays each unlock event under the selected date.
          // =====================================================

          for (final event in events)
            Padding(
              padding: const EdgeInsets.only(
                bottom: 8,
              ),
              child: CalendarMiniEventRow(
                event: event,
              ),
            ),
        ],
      ),
    );
  }
}

// =====================================================
// SECTION K — CALENDAR MINI EVENT ROW
// Purpose: Small event row shown inside CalendarDayCard.
// It opens TokenDetailPage through openTokenDetail().
// =====================================================

class CalendarMiniEventRow extends StatelessWidget {
  final Map<String, dynamic> event;

  const CalendarMiniEventRow({
    super.key,
    required this.event,
  });

  @override
  Widget build(BuildContext context) {
    final symbol = safeString(event['symbol']).toUpperCase();

    final name = safeString(
      event['name'],
      safeString(
        event['token_name'],
        symbol.isEmpty ? 'Token' : symbol,
      ),
    );

    final logo = safeString(
      event['logo_url'],
      safeString(
        event['logo'],
        safeString(event['image']),
      ),
    );

    final type = unlockTypeLabel(event);
    final usd = calendarEventUsdFmt(event);
    final tokens = calendarEventsTotalTokensFmt(
      [event],
      symbol,
    );

    return InkWell(
      onTap: () {
        openTokenDetail(
          context,
          event,
        );
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: dashboardSoftCardColor(),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: dashboardBorderColor(),
          ),
        ),
        child: Row(
          children: [
            TokenLogo(
              url: logo,
              symbol: symbol,
              size: 36,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    symbol.isEmpty ? name : symbol,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dashboardTextColor(),
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$name · $tokens',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: dashboardMutedTextColor(),
                      fontSize: 11.3,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  usd,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.unlocked,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                AppChip(
                  label: type,
                  color: unlockTypeColor(type),
                  icon: Icons.lock_open_rounded,
                  compact: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// =====================================================
// SECTION L — CALENDAR LOADING CARD
// Purpose: Skeleton loading card while calendar data is loading.
// Original class name: _CalendarLoadingCard
// New public split-file name: CalendarLoadingCard
// =====================================================

class CalendarLoadingCard extends StatelessWidget {
  const CalendarLoadingCard({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(
            height: 18,
            width: 140,
          ),
          SizedBox(height: 14),
          SkeletonBox(
            height: 64,
          ),
          SizedBox(height: 10),
          SkeletonBox(
            height: 64,
          ),
        ],
      ),
    );
  }
}
// =====================================================
// SECTION Z1 — DASHBOARD CONTROLLER FALLBACK
// Purpose: Complete monolithic-main support. If your split project already
// has controllers/dashboard_controller.dart, this built-in version gives the
// same screens a working controller inside one file.
// =====================================================

class DashboardController extends ChangeNotifier {
  DashboardController._() {
    searchController.addListener(_onSearchChanged);
  }

  static final DashboardController instance = DashboardController._();

  final ScrollController scrollController = ScrollController();
  final TextEditingController searchController = TextEditingController();

  final List<Map<String, dynamic>> tokens = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> visibleTokens = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> news = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> topToday = <Map<String, dynamic>>[];
  final List<AlertRule> alerts = <AlertRule>[];

  Map<String, dynamic> fearGreed = <String, dynamic>{};

  bool loading = false;
  bool refreshing = false;
  bool loadingMoreTokens = false;
  bool searching = false;
  bool fearGreedLoading = false;
  bool newsLoading = false;
  bool hasMoreTokens = true;

  int currentPage = 0;
  int knownTokenTotal = 1000;
  int visibleNewsCount = 8;

  String error = '';
  String sort = 'rank';
  String selectedNewsCategory = 'all';
  String query = '';

  DateTime? fearGreedFetchedAt;
  DateTime? newsFetchedAt;

  Timer? _searchDebounce;

  bool get isSearchingActive => query.trim().isNotEmpty;

  Future<void> ensureLoaded() async {
    // Dashboard loads market data first, then refreshes Fear & Greed
    // and News in the background so the main table stays fast.
    if (tokens.isEmpty && !loading) {
      await loadInitial();
    }

    if (fearGreed.isEmpty && !fearGreedLoading) {
      unawaited(_loadFearGreed());
    }

    if (news.isEmpty && !newsLoading) {
      unawaited(loadNews(category: selectedNewsCategory));
    }
  }

  Future<void> loadInitial({bool force = false}) async {
    loading = true;
    error = '';
    currentPage = 0;
    hasMoreTokens = true;
    if (force) ApiService.clearMemoryCache();
    tokens.clear();
    visibleTokens.clear();
    notifyListeners();

    try {
      await _loadNextTokenPage(force: force);
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    refreshing = true;
    notifyListeners();

    try {
      await loadInitial(force: true);
      unawaited(_loadFearGreed(force: true));
      unawaited(loadNews(category: selectedNewsCategory, force: true));
    } finally {
      refreshing = false;
      notifyListeners();
    }
  }

  Future<void> _loadNextTokenPage({bool force = false}) async {
    if (loadingMoreTokens || !hasMoreTokens) return;

    loadingMoreTokens = currentPage > 0;
    if (loadingMoreTokens) notifyListeners();

    final nextPage = currentPage + 1;
    final data = await ApiService.getTokenPage(
      page: nextPage,
      pageSize: 10,
      sort: sort,
      force: force,
    );

    final rows = _rowsFromAnyEnvelope(data);

    if (rows.isEmpty) {
      hasMoreTokens = false;
    } else {
      final seen = tokens
          .map((row) => tokenIdentifier(row).toLowerCase())
          .where((id) => id.isNotEmpty)
          .toSet();

      for (final row in rows) {
        final id = tokenIdentifier(row).toLowerCase();
        if (id.isEmpty || seen.add(id)) tokens.add(row);
      }

      currentPage = nextPage;
      knownTokenTotal = safeNum(
        pickFirstValue([
          data['total'],
          data['total_count'],
          data['count'],
          knownTokenTotal,
        ]),
      ).toInt().clamp(tokens.length, 1000);

      hasMoreTokens = data['has_more'] == true ||
          data['has_next'] == true ||
          rows.length >= 10;
    }

    _applyVisibleTokens();
    loadingMoreTokens = false;
    notifyListeners();
  }

  void onScrollNearBottom() {
    if (!scrollController.hasClients) return;
    final position = scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 700) {
      if (!isSearchingActive && hasMoreTokens && !loadingMoreTokens && !loading) {
        unawaited(_loadNextTokenPage());
      }
    }
  }

  Future<void> setSort(String value) async {
    final normalized = sortApiValue(value);
    if (sort == normalized && tokens.isNotEmpty) return;
    sort = normalized;
    await loadInitial(force: true);
  }

  void _onSearchChanged() {
    final next = searchController.text.trim();
    if (query == next) return;

    query = next;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_runSearch());
    });
  }

  Future<void> _runSearch() async {
    final q = query.trim();

    if (q.isEmpty) {
      searching = false;
      _applyVisibleTokens();
      notifyListeners();
      return;
    }

    searching = true;
    notifyListeners();

    try {
      final data = await ApiService.searchCoins(q, limit: 50);
      final rows = _rowsFromAnyEnvelope(data);
      visibleTokens
        ..clear()
        ..addAll(rows);
    } catch (_) {
      final lower = q.toLowerCase();
      visibleTokens
        ..clear()
        ..addAll(
          tokens.where((row) {
            return [
              safeString(row['symbol']).toLowerCase(),
              safeString(row['name']).toLowerCase(),
              safeString(row['slug']).toLowerCase(),
              tokenIdentifier(row).toLowerCase(),
            ].any((part) => part.contains(lower));
          }),
        );
    } finally {
      searching = false;
      notifyListeners();
    }
  }

  Future<void> loadNews({
    String category = 'all',
    bool force = false,
  }) async {
    selectedNewsCategory = category;
    newsLoading = true;
    notifyListeners();

    try {
      final data = await ApiService.getNews(
        category: category,
        limit: 20,
        force: force,
      );
      news
        ..clear()
        ..addAll(_rowsFromAnyEnvelope(data));
      visibleNewsCount = math.min(8, news.length).toInt();
      newsFetchedAt = DateTime.now();
    } finally {
      newsLoading = false;
      notifyListeners();
    }
  }

  void loadMoreNews() {
    visibleNewsCount = math.min(news.length, visibleNewsCount + 8).toInt();
    notifyListeners();
  }

  Future<void> _loadFearGreed({bool force = false}) async {
    fearGreedLoading = true;
    notifyListeners();

    try {
      fearGreed = await ApiService.getFearGreed(force: force);
      fearGreedFetchedAt = DateTime.now();
    } finally {
      fearGreedLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadTopToday({bool force = false}) async {
    try {
      final data = await ApiService.getUnlocksRange(
        range: 'today',
        page: 1,
        limit: 10,
        force: force,
      );
      topToday
        ..clear()
        ..addAll(_rowsFromAnyEnvelope(data).take(10));
      notifyListeners();
    } catch (_) {}
  }

  Future<void> addAlert({
    required String tokenId,
    required String symbol,
    required String kind,
    required double threshold,
  }) async {
    alerts.add(
      AlertRule(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        symbol: symbol.toUpperCase(),
        tokenId: tokenId,
        kind: kind,
        threshold: threshold,
      ),
    );
    notifyListeners();
  }

  Future<void> deleteAlert(String id) async {
    alerts.removeWhere((alert) => alert.id == id);
    notifyListeners();
  }

  void _applyVisibleTokens() {
    visibleTokens
      ..clear()
      ..addAll(tokens);
    _sortRows(visibleTokens);
  }

  void _sortRows(List<Map<String, dynamic>> rows) {
    int byDouble(double a, double b) => b.compareTo(a);

    rows.sort((a, b) {
      switch (sortApiValue(sort)) {
        case 'price':
          return byDouble(coinPriceValue(a), coinPriceValue(b));
        case 'unlock_value':
          return byDouble(coinUnlockUsd(a), coinUnlockUsd(b));
        case 'next_unlock':
          return coinNextUnlockSortValue(a).compareTo(coinNextUnlockSortValue(b));
        case 'change_24h':
          return byDouble(coinChange24hValue(a), coinChange24hValue(b));
        case 'pct_unlocking':
          return byDouble(coinPctUnlocking(a), coinPctUnlocking(b));
        case 'rank':
        default:
          final ra = safeNum(a['rank']);
          final rb = safeNum(b['rank']);
          if (ra == 0 && rb == 0) return 0;
          if (ra == 0) return 1;
          if (rb == 0) return -1;
          return ra.compareTo(rb);
      }
    });
  }

  List<Map<String, dynamic>> _rowsFromAnyEnvelope(dynamic value) {
    if (value is List) return asList(value);
    if (value is! Map) return <Map<String, dynamic>>[];

    final map = Map<String, dynamic>.from(value);
    for (final key in [
      'tokens',
      'items',
      'data',
      'coins',
      'results',
      'events',
      'calendar',
      'news',
      'articles',
    ]) {
      final rows = asList(map[key]);
      if (rows.isNotEmpty) return rows;
    }

    return <Map<String, dynamic>>[];
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    searchController.dispose();
    scrollController.dispose();
    super.dispose();
  }
}
// =====================================================
// SECTION Z2 — BASIC FALLBACK PAGES
// Purpose: Keeps this complete main.dart self-contained if the split project
// pages are not present yet. Replace these with your full pages later if needed.
// =====================================================

class WatchlistPage extends StatelessWidget {
  const WatchlistPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _SimplePlaceholderPage(
      title: 'Watchlist',
      subtitle: 'Saved tokens will appear here.',
      icon: Icons.star_rounded,
    );
  }
}

class PortfolioPage extends StatelessWidget {
  const PortfolioPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _SimplePlaceholderPage(
      title: 'Portfolio',
      subtitle: 'Portfolio tracking screen placeholder.',
      icon: Icons.account_balance_wallet_rounded,
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return _SimplePlaceholderPage(
      title: 'Settings',
      subtitle: 'Theme and app preferences.',
      icon: Icons.settings_rounded,
    );
  }
}


// =====================================================
// SECTION TD0 — TOKEN DETAIL DATA HELPERS
// Purpose: Event and amount helpers used by the rich token detail page.
// =====================================================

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
  bool eventsRequested = false;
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
  String chartError = '';
  bool chartRetryExhausted = false;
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
      if (force) {
        await ApiService.refreshToken(widget.identifier);
      }
      setState(() {
        // On a forced refresh keep existing data visible so the screen does not
        // go blank. Only show a full spinner on the very first load when there
        // is nothing to display yet.
        if (!force) {
          loading = widget.initialToken.isEmpty;
          stage1Done = false;
          stage2Done = false;
          stage3Done = false;
          stage4Done = false;
          stage5Done = false;
          allocationsData = <String, dynamic>{};
          chartData = <String, dynamic>{};
          chartError = '';
          chartRetryExhausted = false;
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
          eventsRequested = false;
          futureLoadingMore = false;
          pastLoadingMore = false;
          pastLoaded = false;
        }
        // Always reset these regardless of force
        refreshing = force;
        error = '';
        if (!force) selectedChartRange = '7d';
        if (!force) selectedEventFilter = 'future';
        if (widget.initialToken.isNotEmpty && !force) {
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

  List<String> get _chartIdentifierCandidates {
    final seen = <String>{};
    final out = <String>[];

    void add(dynamic value) {
      final clean = safeString(value).trim();
      if (clean.isEmpty) return;
      final k = clean.toLowerCase();
      if (seen.add(k)) out.add(clean);
    }

    // Prefer the id/coingecko_id returned by the header/detail response. The
    // initial id passed from a list row may be a CMC slug, symbol, or old alias.
    add(token['coingecko_id']);
    add(liveMarketData['coingecko_id']);
    add(token['id']);
    add(liveMarketData['id']);
    add(token['slug']);
    add(liveMarketData['slug']);
    add(token['cmc_slug']);
    add(liveMarketData['cmc_slug']);
    add(widget.identifier);
    add(symbol.toLowerCase());
    add(token['name']);

    return out.isEmpty ? [widget.identifier] : out;
  }

  Future<Map<String, dynamic>> _fetchChartWithRetries(String range, {bool force = false}) async {
    final candidates = _chartIdentifierCandidates.take(6).toList();
    Map<String, dynamic> last = <String, dynamic>{};

    for (int i = 0; i < candidates.length; i++) {
      final id = candidates[i];
      final attempts = i == 0 ? 5 : 2;
      final data = await ApiService.getTokenChartWithRetry(id, range: range, force: force || i > 0, maxAttempts: attempts);
      last = <String, dynamic>{
        ...data,
        '_chart_identifier_used': id,
        '_chart_identifiers_tried': candidates.take(i + 1).toList(),
      };

      // Use real data immediately. If only a temporary fallback with prices is
      // available after retries, still show it instead of an empty error card.
      if (chartDataHasUsablePrices(last)) return last;
    }

    return <String, dynamic>{
      ...last,
      '_chart_retry_exhausted': true,
      '_chart_identifiers_tried': candidates,
      '_error': safeString(last['_error'], 'Chart data unavailable after retry.'),
    };
  }


  List<String> get _eventIdentifierCandidates {
    final seen = <String>{};
    final out = <String>[];

    void add(dynamic value) {
      final clean = safeString(value).trim();
      if (clean.isEmpty) return;
      final lower = clean.toLowerCase();
      if (seen.add(lower)) out.add(clean);

      final slug = lower
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+'), '')
          .replaceAll(RegExp(r'-+$'), '');
      if (slug.isNotEmpty && seen.add(slug)) out.add(slug);
    }

    // Prefer the canonical backend/CoinGecko id. This fixes cases like WLD:
    // /tokens/worldcoin/events has events, while /tokens/wld/events can be empty.
    add(token['coingecko_id']);
    add(liveMarketData['coingecko_id']);
    add(token['id']);
    add(liveMarketData['id']);
    add(token['slug']);
    add(liveMarketData['slug']);
    add(token['token_id']);
    add(liveMarketData['token_id']);
    add(widget.identifier);
    add(symbol.toLowerCase());
    add(token['name']);

    return out.isEmpty ? [widget.identifier] : out;
  }

  bool _eventMatchesCurrentToken(Map<String, dynamic> event) {
    final keys = _eventIdentifierCandidates.map((e) => e.toLowerCase()).toSet();
    keys.add(symbol.toLowerCase());

    final values = <String>[
      safeString(event['id']),
      safeString(event['slug']),
      safeString(event['token_id']),
      safeString(event['coin_id']),
      safeString(event['coingecko_id']),
      safeString(event['symbol']),
      safeString(event['token_symbol']),
      safeString(event['name']),
      safeString(event['coin_name']),
      safeString(event['token_name']),
      safeString(event['title']),
    ].map((e) => e.toLowerCase()).where((e) => e.isNotEmpty).toList();

    for (final value in values) {
      if (keys.contains(value)) return true;
    }

    final detailEndpoint = safeString(event['detail_endpoint']).toLowerCase();
    final eventsEndpoint = safeString(event['events_endpoint']).toLowerCase();
    for (final key in keys) {
      if (key.isEmpty) continue;
      if (detailEndpoint.contains('/tokens/$key') || eventsEndpoint.contains('/tokens/$key')) return true;
    }

    return false;
  }

  Future<Map<String, dynamic>> _fetchEventsEnvelope(
    String filter, {
    int page = 1,
    int limit = eventsPageSize,
    bool force = false,
  }) async {
    final cleanFilter = {'today', '7d', '30d', 'future', 'past', 'all'}.contains(filter) ? filter : 'future';
    final cleanPage = math.max(1, page).toInt();
    final cleanLimit = math.max(1, math.min(limit, 100)).toInt();
    Map<String, dynamic> last = <String, dynamic>{};
    final tried = <String>[];

    for (final rawId in _eventIdentifierCandidates.take(10)) {
      final id = Uri.encodeComponent(rawId);
      tried.add(rawId);
      final data = await ApiService.getJsonCachedOrEmpty(
        '/tokens/$id/events?filter=$cleanFilter&page=$cleanPage&limit=$cleanLimit',
        ttl: const Duration(minutes: 3),
        force: force,
      );
      final events = normalizeEventsFromEnvelope(data);
      last = <String, dynamic>{
        ...data,
        '_event_identifier_used': rawId,
        '_event_identifiers_tried': List<String>.from(tried),
      };

      if (events.isNotEmpty) return last;
    }

    // Final safety fallback: use the global unlock windows and filter locally.
    // This keeps token pages populated even if a token-specific alias endpoint is empty.
    if (cleanFilter == 'today' || cleanFilter == '7d' || cleanFilter == '30d' || cleanFilter == 'future') {
      final globalRange = cleanFilter == 'today' ? 'today' : cleanFilter == '7d' ? '7d' : '30d';
      final global = await ApiService.getJsonCachedOrEmpty(
        '/unlocks?range=$globalRange&page=1&limit=100',
        ttl: const Duration(minutes: 3),
        force: force,
      );
      var events = normalizeEventsFromEnvelope(global).where(_eventMatchesCurrentToken).toList();
      if (cleanFilter == 'future') {
        events = events.where((e) => daysFromToday(e['date']) >= 0).toList();
      }
      if (cleanFilter == '7d') events = eventsWithinDays(events, 7);
      if (cleanFilter == '30d') events = eventsWithinDays(events, 30);
      if (events.isNotEmpty) {
        return <String, dynamic>{
          ...global,
          'events': events,
          'data': events,
          'items': events,
          'has_next': false,
          '_event_identifier_used': 'global-$globalRange',
          '_event_identifiers_tried': tried,
        };
      }
    }

    return last.isNotEmpty
        ? last
        : <String, dynamic>{
            'events': <Map<String, dynamic>>[],
            'items': <Map<String, dynamic>>[],
            'data': <Map<String, dynamic>>[],
            'has_next': false,
            '_event_identifiers_tried': tried,
          };
  }

  Future<void> _loadStage2Chart() async {
    if (!mounted) return;
    setState(() {
      chartLoading = true;
      chartError = '';
      chartRetryExhausted = false;
    });

    final data = await _fetchChartWithRetries('7d', force: true);

    if (!mounted) return;
    setState(() {
      selectedChartRange = '7d';
      chartData = data;
      chartLoading = false;
      chartRetryExhausted = data['_chart_retry_exhausted'] == true && !chartDataHasUsablePrices(data);
      chartError = chartRetryExhausted ? safeString(data['_error'], 'Chart data unavailable after retry.') : '';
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
    // Unlock events are intentionally lazy-loaded.
    // They will load only when the user scrolls down near the Events section.
  }

  Future<void> _loadStage5Events() async {
    if (!mounted || eventsLoading || stage5Done) return;

    setState(() {
      eventsRequested = true;
      eventsLoading = true;
    });
    final todayRes = await _fetchEventsEnvelope('today', page: 1, limit: eventsPageSize);
    final futureRes = await _fetchEventsEnvelope('future', page: 1, limit: eventsPageSize);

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
      eventsLoading = false;
      stage5Done = true;
    });
  }


  void _requestLazyEvents() {
    if (stage5Done || eventsLoading || eventsRequested) return;
    eventsRequested = true;
    Future.microtask(_loadStage5Events);
  }

  bool _handleTokenDetailScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    final metrics = notification.metrics;
    final nearEventsSection = metrics.extentAfter < 900 ||
        metrics.pixels >= (metrics.maxScrollExtent * 0.45);

    if (nearEventsSection) {
      _requestLazyEvents();
    }

    return false;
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
        final todayRes = await _fetchEventsEnvelope('today', page: 1, limit: eventsPageSize);
        final futureRes = await _fetchEventsEnvelope('future', page: 1, limit: eventsPageSize);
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
    final cleanRange = {'1d', '7d', '30d', '90d'}.contains(range) ? range : '7d';
    if (cleanRange == selectedChartRange && chartIsRealCoinGecko(chartData)) return;

    setState(() {
      selectedChartRange = cleanRange;
      chartLoading = true;
      chartError = '';
      chartRetryExhausted = false;
    });

    final data = await _fetchChartWithRetries(cleanRange, force: true);

    if (!mounted) return;
    setState(() {
      chartData = data;
      chartLoading = false;
      chartRetryExhausted = data['_chart_retry_exhausted'] == true && !chartDataHasUsablePrices(data);
      chartError = chartRetryExhausted ? safeString(data['_error'], 'Chart data unavailable after retry.') : '';
    });
  }


  Future<void> refreshChart() async {
    if (chartLoading) return;

    setState(() {
      chartLoading = true;
      chartError = '';
      chartRetryExhausted = false;
    });

    final data = await _fetchChartWithRetries(selectedChartRange, force: true);

    if (!mounted) return;
    setState(() {
      chartData = data;
      chartLoading = false;
      chartRetryExhausted = data['_chart_retry_exhausted'] == true && !chartDataHasUsablePrices(data);
      chartError = chartRetryExhausted ? safeString(data['_error'], 'Chart data unavailable after retry.') : '';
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

    if (!stage5Done && !eventsLoading) {
      await _loadStage5Events();
    }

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
      final direct = await _fetchEventsEnvelope(filter, page: 1, limit: eventsPageSize);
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

    final data = await _fetchEventsEnvelope(filter, page: 1, limit: eventsPageSize);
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
    final data = await _fetchEventsEnvelope('future', page: nextPage, limit: eventsPageSize);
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
    final data = await _fetchEventsEnvelope('past', page: 1, limit: eventsPageSize);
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
    final data = await _fetchEventsEnvelope('past', page: nextPage, limit: eventsPageSize);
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
        backgroundColor: dashboardBackgroundColor(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Token not found or backend connection failed',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: dashboardTextColor(), fontSize: 20, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 10),
                Text(error, textAlign: TextAlign.center, style: TextStyle(color: dashboardMutedTextColor(), fontWeight: FontWeight.w700)),
                const SizedBox(height: 18),
                ElevatedButton(onPressed: () => loadDetail(force: true), child: const Text('Retry')),
              ],
            ),
          ),
        ),
      );
    }

    final unclassifiedInfo = asMap(detail['unclassified_info']);

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: refreshDetail,
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleTokenDetailScroll,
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
                            errorMessage: chartError,
                            retryExhausted: chartRetryExhausted,
                            onRangeChanged: loadChartRange,
                            onRefresh: refreshChart,
                          )
                        : const SkeletonBox(height: 260);

                    final supply = stage3Done
                        ? SupplyBreakdownCard(
                            symbol: symbol,
                            supplyStatus: supplyStatus,
                            pieBreakdown: pieBreakdown,
                            unclassifiedInfo: unclassifiedInfo,
                          )
                        : const SkeletonBox(height: 260);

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
                    : const SkeletonBox(height: 150),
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
                    : SkeletonBox(height: eventsRequested || eventsLoading ? 180 : 120),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: stage4Done
                    ? AllocationBreakdownSection(symbol: symbol, allocations: allocations)
                    : const SkeletonBox(height: 220),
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
          BoxShadow(color: AppColors.primary.withValues(alpha: 0.28), blurRadius: 28, offset: const Offset(0, 14)),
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
                style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.13)),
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
                style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.14)),
                icon: SpinRefresh(spinning: refreshing, color: Colors.white, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 18),
          PriceFlash(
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
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(15)),
            child: Pulse(icon: icon, color: color),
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
                  color: AppColors.unlocked.withValues(alpha: 0.12),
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
              const AppChip(label: 'TGE', color: AppColors.unlocked, icon: Icons.lock_open_rounded, compact: true),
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
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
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
                Text(cleanValue, maxLines: 4, overflow: TextOverflow.visible, softWrap: true, style: const TextStyle(color: Colors.white, fontSize: 13.2, fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


bool chartPricesAreEmpty(Map<String, dynamic> data) {
  final prices = data['prices'];
  if (prices is! List || prices.isEmpty) return true;
  for (final item in prices) {
    if (item is List && item.length >= 2 && safeNum(item[1]) > 0) return false;
  }
  return true;
}

bool chartDataHasUsablePrices(Map<String, dynamic> data) {
  if (data['_error'] != null && chartPricesAreEmpty(data)) return false;
  final source = safeString(data['source']).toLowerCase();
  return source != 'empty' && !chartPricesAreEmpty(data);
}

bool chartIsRealCoinGecko(Map<String, dynamic> data) {
  return safeString(data['source']).toLowerCase() == 'coingecko_market_chart' && !chartPricesAreEmpty(data);
}

bool chartIsTemporaryFallback(Map<String, dynamic> data) {
  final source = safeString(data['source']).toLowerCase();
  return source.contains('fallback') || source.contains('estimated') || source.contains('unavailable') || source == 'empty';
}

class PriceChartCard extends StatelessWidget {
  final String symbol;
  final Map<String, dynamic> chartData;
  final String selectedRange;
  final bool loading;
  final String errorMessage;
  final bool retryExhausted;
  final ValueChanged<String> onRangeChanged;
  final Future<void> Function() onRefresh;

  const PriceChartCard({
    super.key,
    required this.symbol,
    required this.chartData,
    required this.selectedRange,
    required this.loading,
    this.errorMessage = '',
    this.retryExhausted = false,
    required this.onRangeChanged,
    required this.onRefresh,
  });

  List<ChartPoint> get chartPoints {
    final rawPrices = chartData['prices'];
    final rawVolumes = chartData['total_volumes'];
    if (rawPrices is! List) return const <ChartPoint>[];

    final out = <ChartPoint>[];
    for (int i = 0; i < rawPrices.length; i++) {
      final item = rawPrices[i];
      if (item is! List || item.length < 2) continue;

      double volume = 0;
      if (rawVolumes is List && i < rawVolumes.length) {
        final vol = rawVolumes[i];
        if (vol is List && vol.length >= 2) volume = safeNum(vol[1]);
      }

      final timestamp = safeNum(item[0]).toInt();
      final price = safeNum(item[1]);
      if (timestamp > 0 && price > 0) {
        out.add(ChartPoint(timestampMs: timestamp, price: price, volume: volume));
      }
    }
    return out;
  }

  double get firstPrice => safeNum(chartData['first_price']) > 0 ? safeNum(chartData['first_price']) : (chartPoints.isNotEmpty ? chartPoints.first.price : 0);
  double get lastPrice => safeNum(chartData['last_price']) > 0 ? safeNum(chartData['last_price']) : (chartPoints.isNotEmpty ? chartPoints.last.price : 0);
  double get highPrice => safeNum(chartData['high']) > 0 ? safeNum(chartData['high']) : (chartPoints.isNotEmpty ? chartPoints.map((p) => p.price).reduce(math.max) : 0);
  double get lowPrice => safeNum(chartData['low']) > 0 ? safeNum(chartData['low']) : (chartPoints.isNotEmpty ? chartPoints.map((p) => p.price).reduce(math.min) : 0);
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
    ];

    final points = chartPoints;
    final source = safeString(chartData['source']);
    final hasData = points.length >= 2 && source.toLowerCase() != 'empty';
    final exhausted = retryExhausted || chartData['_chart_retry_exhausted'] == true || safeString(chartData['_error']).isNotEmpty;
    final emptyMessage = exhausted
        ? safeString(errorMessage, 'Chart data unavailable after retry.')
        : 'Preparing chart data...';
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
              IconButton(
                tooltip: 'Refresh chart',
                onPressed: loading ? null : () => onRefresh(),
                icon: loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
              ),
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
          if (chartIsTemporaryFallback(chartData)) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.35)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 13),
                  SizedBox(width: 5),
                  Text(
                    'Estimated data — real chart unavailable',
                    style: TextStyle(color: Colors.orange, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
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
                    ? InteractivePriceChart(
                        key: ValueKey('$selectedRange-${points.length}'),
                        points: points,
                        lineColor: chartColor,
                      )
                    : Center(
                        child: GestureDetector(
                          onTap: exhausted ? () => onRangeChanged(selectedRange) : null,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              exhausted ? '$emptyMessage\nTap to retry.' : emptyMessage,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
          ),
          if (lastUpdated.isNotEmpty)
            Text('Last updated: $lastUpdated', style: const TextStyle(color: AppColors.greyText, fontSize: 11.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class InteractivePriceChart extends StatefulWidget {
  final List<ChartPoint> points;
  final Color lineColor;

  const InteractivePriceChart({
    super.key,
    required this.points,
    required this.lineColor,
  });

  @override
  State<InteractivePriceChart> createState() => _InteractivePriceChartState();
}

class _InteractivePriceChartState extends State<InteractivePriceChart> {
  Offset? hoverPosition;
  double _zoom = 1.0;
  double _windowEnd = 1.0;
  double _scaleStartZoom = 1.0;

  void _setHover(Offset? value) {
    setState(() => hoverPosition = value);
  }

  List<ChartPoint> get _visiblePoints {
    final points = widget.points;
    if (points.length < 4 || _zoom <= 1.01) return points;
    final visibleCount = math.max(4, (points.length / _zoom).round()).toInt();
    final maxStart = math.max(0, points.length - visibleCount).toInt();
    final start = (maxStart * _windowEnd).round().clamp(0, maxStart).toInt();
    return points.sublist(start, math.min(points.length, start + visibleCount));
  }

  void _applyZoom(double nextZoom, {double? focalRatio}) {
    final oldZoom = _zoom;
    final clamped = nextZoom.clamp(1.0, 8.0).toDouble();
    if ((clamped - oldZoom).abs() < 0.01) return;
    setState(() {
      _zoom = clamped;
      if (focalRatio != null && widget.points.length > 4) {
        final ratio = focalRatio.clamp(0.0, 1.0).toDouble();
        _windowEnd = (_windowEnd + (ratio - 0.5) * 0.08).clamp(0.0, 1.0).toDouble();
      }
      if (_zoom <= 1.01) _windowEnd = 1.0;
    });
  }

  void _handlePointerSignal(dynamic event, BoxConstraints constraints) {
    Offset scrollDelta;
    Offset position;
    try {
      scrollDelta = event.scrollDelta as Offset;
      position = event.position as Offset;
    } catch (_) {
      return;
    }
    final direction = scrollDelta.dy > 0 ? -1 : 1;
    final box = context.findRenderObject() as RenderBox?;
    final local = box?.globalToLocal(position) ?? Offset.zero;
    final width = math.max(1.0, constraints.maxWidth);
    _applyZoom(_zoom + direction * 0.35, focalRatio: local.dx / width);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Listener(
          onPointerSignal: (event) => _handlePointerSignal(event, constraints),
          child: MouseRegion(
            onHover: (event) => _setHover(event.localPosition),
            onExit: (_) => _setHover(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) => _setHover(details.localPosition),
              onScaleStart: (details) {
                _scaleStartZoom = _zoom;
                _setHover(details.localFocalPoint);
              },
              onScaleUpdate: (details) {
                _setHover(details.localFocalPoint);
                if (details.scale != 1.0) {
                  _applyZoom(_scaleStartZoom * details.scale, focalRatio: details.localFocalPoint.dx / math.max(1.0, constraints.maxWidth));
                } else if (_zoom > 1.01 && constraints.maxWidth > 0) {
                  setState(() {
                    _windowEnd = (_windowEnd - details.focalPointDelta.dx / constraints.maxWidth).clamp(0.0, 1.0).toDouble();
                  });
                }
              },
              onScaleEnd: (_) => _setHover(null),
              child: CustomPaint(
                painter: InteractivePriceLinePainter(
                  points: _visiblePoints,
                  hoverPosition: hoverPosition,
                  lineColor: widget.lineColor,
                ),
                child: Container(),
              ),
            ),
          ),
        );
      },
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
                color: color.withValues(alpha: 0.12),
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
          color: AppColors.unclassified.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.unclassified.withValues(alpha: 0.20)),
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

    return FadeSlide(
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
                SkeletonBox(height: 72),
                SizedBox(height: 8),
                SkeletonBox(height: 72),
                SizedBox(height: 8),
                SkeletonBox(height: 72),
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
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(15)),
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


class _SimplePlaceholderPage extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;

  const _SimplePlaceholderPage({
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dashboardBackgroundColor(),
      body: Center(
        child: Container(
          width: 320,
          padding: const EdgeInsets.all(24),
          decoration: appCardDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: AppColors.primary, size: 42),
              const SizedBox(height: 14),
              Text(
                title,
                style: TextStyle(
                  color: dashboardTextColor(),
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: dashboardMutedTextColor(),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
