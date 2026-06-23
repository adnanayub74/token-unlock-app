import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const TokenUnlockApp());
}

class AppConfig {
  static const String backendUrl = 'http://127.0.0.1:9000';
}

class AppColors {
  static const Color background = Color(0xFFF5F7FB);
  static const Color primary = Color(0xFF6D5EF6);
  static const Color headerDark = Color(0xFF17182F);
  static const Color headerMid = Color(0xFF352C73);
  static const Color unlocked = Color(0xFF2ED573);
  static const Color locked = Color(0xFFFFA502);
  static const Color unclassified = Color(0xFFFF7A00);
  static const Color info = Color(0xFF0984E3);
  static const Color greyText = Color(0xFF6B7280);
  static const Color darkText = Color(0xFF111827);
  static const Color border = Color(0xFFE5E7EB);
  static const Color card = Colors.white;
  static const Color red = Color(0xFFEF4444);
}

class TokenUnlockApp extends StatelessWidget {
  const TokenUnlockApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Token Unlock Tracker',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: AppColors.background,
        fontFamily: 'Roboto',
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.light,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          ),
        ),
      ),
      home: const TokenListPage(),
    );
  }
}

class ApiService {
  static Uri uri(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return Uri.parse(path);
    }
    return Uri.parse('${AppConfig.backendUrl}$path');
  }

  static Future<Map<String, dynamic>> getJson(String path) async {
    final res = await http.get(uri(path)).timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: $path');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {'data': decoded};
  }

  static Future<Map<String, dynamic>> getJsonOrEmpty(String path) async {
    try {
      return await getJson(path);
    } catch (e) {
      return {'_error': e.toString()};
    }
  }
}

Map<String, dynamic> asMap(dynamic value) {
  if (value == null) return <String, dynamic>{};
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> asList(dynamic value) {
  if (value is List) {
    return value
        .where((e) => e != null)
        .map((e) => e is Map ? Map<String, dynamic>.from(e) : <String, dynamic>{'value': e})
        .where((e) => e.isNotEmpty)
        .toList();
  }
  return <Map<String, dynamic>>[];
}

double safeNum(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  var s = value.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null' || s == '-') return 0;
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
  s = s.replaceAll(',', '').replaceAll('\$', '').replaceAll('%', '').trim();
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
  if (n.abs() >= 1000) return '${n.toStringAsFixed(0)}%';
  if (n.abs() >= 100) return '${n.toStringAsFixed(1)}%';
  if (n.abs() >= 1) return '${n.toStringAsFixed(2)}%';
  if (n == 0) return '0.00%';
  return '${n.toStringAsFixed(4)}%';
}

String formatDate(dynamic value) {
  final s = safeString(value);
  if (s.isEmpty) return 'N/A';
  if (s.length >= 10) return s.substring(0, 10);
  return s;
}

String tokenIdentifier(Map<String, dynamic> token) {
  return safeString(
    token['identifier'],
    safeString(token['id'], safeString(token['slug'], safeString(token['symbol']).toLowerCase())),
  );
}

String tokenSymbolFrom(Map<String, dynamic> token) {
  return safeString(token['symbol'], safeString(token['ticker'], '')).toUpperCase();
}

BoxDecoration appCardDecoration({double radius = 24}) {
  return BoxDecoration(
    color: AppColors.card,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: AppColors.border),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: 0.045),
        blurRadius: 20,
        offset: const Offset(0, 10),
      ),
    ],
  );
}

class TokenListPage extends StatefulWidget {
  const TokenListPage({super.key});

  @override
  State<TokenListPage> createState() => _TokenListPageState();
}

class _TokenListPageState extends State<TokenListPage> with SingleTickerProviderStateMixin {
  final TextEditingController searchController = TextEditingController();
  late AnimationController fadeController;
  late Animation<double> fadeAnimation;

  bool loading = true;
  bool refreshing = false;
  String error = '';
  String query = '';
  String selectedFilter = 'all';
  Map<String, dynamic> listMeta = {};
  List<Map<String, dynamic>> tokens = [];

  @override
  void initState() {
    super.initState();
    fadeController = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    fadeAnimation = CurvedAnimation(parent: fadeController, curve: Curves.easeOutCubic);
    searchController.addListener(() {
      setState(() => query = searchController.text.trim().toLowerCase());
    });
    loadTokens();
  }

  @override
  void dispose() {
    searchController.dispose();
    fadeController.dispose();
    super.dispose();
  }

  Future<void> loadTokens() async {
    try {
      setState(() {
        if (!refreshing) loading = true;
        error = '';
      });
      final data = await ApiService.getJson('/tokens?source=app1000&limit=1000');
      final tokenRows = asList(data['tokens']);
      setState(() {
        listMeta = data;
        tokens = tokenRows;
        loading = false;
        refreshing = false;
      });
      fadeController.forward(from: 0);
    } catch (e) {
      setState(() {
        error = e.toString();
        loading = false;
        refreshing = false;
      });
    }
  }

  Future<void> refreshTokens() async {
    setState(() => refreshing = true);
    await loadTokens();
  }

  List<Map<String, dynamic>> get filteredTokens {
    Iterable<Map<String, dynamic>> rows = tokens;

    if (query.isNotEmpty) {
      rows = rows.where((t) {
        final haystack = [
          t['name'],
          t['symbol'],
          t['slug'],
          t['coingecko_id'],
          t['identifier'],
          t['id'],
        ].map((e) => safeString(e).toLowerCase()).join(' ');
        return haystack.contains(query);
      });
    }

    rows = rows.where((t) {
      switch (selectedFilter) {
        case 'manual':
          return t['has_manual_data'] == true || safeString(t['data_source']).toLowerCase().contains('manual');
        case 'master':
          return t['has_master_backup_data'] == true || safeString(t['data_source']).toLowerCase().contains('master');
        case 'mechanism':
          return t['has_supply_mechanism'] == true;
        case 'unclassified':
          return t['has_unclassified'] == true || safeNum(t['unclassified_pct']) > 0;
        case 'upcoming':
          return safeString(t['next_unlock_date']).isNotEmpty || safeNum(t['next_unlock_amount']) > 0;
        case 'all':
        default:
          return true;
      }
    });

    return rows.toList();
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(
        body: LoadingState(message: 'Loading 1000 token list...'),
      );
    }

    if (error.isNotEmpty) {
      return Scaffold(
        body: ErrorState(
          title: 'Backend connection failed',
          message: error,
          onRetry: loadTokens,
        ),
      );
    }

    final visible = filteredTokens;

    return Scaffold(
      body: FadeTransition(
        opacity: fadeAnimation,
        child: RefreshIndicator(
          onRefresh: refreshTokens,
          child: CustomScrollView(
            slivers: [
              _buildHeader(),
              SliverToBoxAdapter(child: _buildOverviewStats()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: TokenSearchBar(
                    controller: searchController,
                    selectedFilter: selectedFilter,
                    onFilterChanged: (value) => setState(() => selectedFilter = value),
                    resultCount: visible.length,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.crossAxisExtent;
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
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        mainAxisExtent: 230,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final token = visible[index];
                          return TokenListCard(
                            token: token,
                            onTap: () {
                              final id = tokenIdentifier(token);
                              if (id.isEmpty) return;
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => TokenDetailPage(
                                    identifier: id,
                                    initialToken: token,
                                  ),
                                ),
                              );
                            },
                          );
                        },
                        childCount: visible.length,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  SliverAppBar _buildHeader() {
    return SliverAppBar(
      pinned: true,
      expandedHeight: 158,
      collapsedHeight: 82,
      toolbarHeight: 82,
      backgroundColor: AppColors.background,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      flexibleSpace: FlexibleSpaceBar(
        background: Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              colors: [AppColors.headerDark, AppColors.headerMid, AppColors.primary],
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
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                ),
                child: const Icon(Icons.lock_clock_rounded, color: Colors.white, size: 31),
              ),
              const SizedBox(width: 16),
              const Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Token Unlock Tracker',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w900),
                    ),
                    SizedBox(height: 7),
                    Text(
                      'Live market data • Unlock schedules • Supply mechanism explanations',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Color(0xDDEDF0FF), fontSize: 13.5, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Refresh token list',
                style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.16)),
                onPressed: refreshing ? null : refreshTokens,
                icon: refreshing
                    ? const SizedBox(
                        width: 21,
                        height: 21,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.refresh_rounded, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewStats() {
    final total = safeNum(listMeta['total']).toInt();
    final manual = safeNum(listMeta['manual_count'] ?? listMeta['manual_tokens_loaded']).toInt();
    final master = safeNum(listMeta['master_fallback_count'] ?? listMeta['master_tokens_loaded_as_source']).toInt();
    final mechanisms = safeNum(listMeta['mechanism_available_count'] ?? listMeta['mechanism_tokens_loaded']).toInt();
    final unclassified = safeNum(listMeta['tokens_with_unclassified_supply']).toInt();
    final ttl = safeNum(listMeta['price_cache_ttl_seconds']).toInt();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: LayoutBuilder(
        builder: (context, c) {
          final columns = c.maxWidth >= 1100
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
            childAspectRatio: c.maxWidth >= 760 ? 2.35 : 1.65,
            children: [
              StatCard(title: 'App Token List', value: total > 0 ? '$total tokens' : '${tokens.length} tokens', icon: Icons.apps_rounded, color: AppColors.primary),
              StatCard(title: 'Manual Files', value: '$manual', icon: Icons.verified_rounded, color: AppColors.unlocked),
              StatCard(title: 'Master Fallback', value: '$master', icon: Icons.storage_rounded, color: AppColors.locked),
              StatCard(title: 'Mechanisms', value: '$mechanisms', icon: Icons.auto_graph_rounded, color: AppColors.info),
              StatCard(title: 'Price Cache TTL', value: ttl > 0 ? '${ttl}s' : '60s', icon: Icons.cached_rounded, color: AppColors.primary),
              if (unclassified > 0)
                StatCard(title: 'Has Unclassified', value: '$unclassified', icon: Icons.info_outline_rounded, color: AppColors.unclassified),
            ],
          );
        },
      ),
    );
  }
}

class TokenSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String selectedFilter;
  final ValueChanged<String> onFilterChanged;
  final int resultCount;

  const TokenSearchBar({
    super.key,
    required this.controller,
    required this.selectedFilter,
    required this.onFilterChanged,
    required this.resultCount,
  });

  @override
  Widget build(BuildContext context) {
    const filters = [
      ('all', 'All'),
      ('manual', 'Manual'),
      ('master', 'Master'),
      ('mechanism', 'Has Mechanism'),
      ('unclassified', 'Has Unclassified'),
      ('upcoming', 'Upcoming Unlocks'),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: controller,
            decoration: InputDecoration(
              hintText: 'Search by name, symbol, slug, or CoinGecko ID...',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: controller.clear,
                      icon: const Icon(Icons.close_rounded),
                    ),
              filled: true,
              fillColor: AppColors.background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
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
                            selected: selectedFilter == f.$1,
                            label: Text(f.$2),
                            onSelected: (_) => onFilterChanged(f.$1),
                            selectedColor: AppColors.primary.withValues(alpha: 0.14),
                            checkmarkColor: AppColors.primary,
                            side: BorderSide(
                              color: selectedFilter == f.$1 ? AppColors.primary.withValues(alpha: 0.35) : AppColors.border,
                            ),
                            labelStyle: TextStyle(
                              color: selectedFilter == f.$1 ? AppColors.primary : AppColors.darkText,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text('$resultCount shown', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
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

  const TokenListCard({super.key, required this.token, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final name = safeString(token['name'], symbol.isEmpty ? 'Unknown Token' : symbol);
    final rank = safeNum(token['rank']).toInt();
    final price = token['price_raw'] ?? token['price'];
    final marketCap = token['market_cap_raw'] ?? token['market_cap'];
    final change = safeNum(token['change_24h']);
    final unlockedPct = safeNum(token['unlocked_pct']);
    final lockedPct = safeNum(token['locked_pct']);
    final unclassifiedPct = safeNum(token['unclassified_pct']);
    final nextUnlockDate = safeString(token['next_unlock_date']);
    final nextUnlockAmount = token['next_unlock_amount'];
    final hasMechanism = token['has_supply_mechanism'] == true;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: appCardDecoration(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                TokenLogo(url: safeString(token['logo']), symbol: symbol, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkText),
                            ),
                          ),
                          if (rank > 0) Text('#$rank', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800)),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(symbol.isEmpty ? safeString(token['coingecko_id']) : symbol,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    safeNum(price) > 0 ? formatPrice(price) : 'Price TBH',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkText),
                  ),
                ),
                ChangePill(change: change),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              safeNum(marketCap) > 0 ? 'Market cap ${formatMoney(marketCap)}' : 'Market cap TBH',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.greyText, fontSize: 12.5),
            ),
            const SizedBox(height: 11),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                DataSourceBadge(token: token),
                AppChip(
                  label: hasMechanism ? 'Mechanism available' : 'TBH',
                  color: hasMechanism ? AppColors.primary : AppColors.greyText,
                  icon: hasMechanism ? Icons.auto_graph_rounded : Icons.pending_outlined,
                ),
                if (unclassifiedPct > 0)
                  AppChip(label: 'Unclassified ${formatPercent(unclassifiedPct)}', color: AppColors.unclassified, icon: Icons.info_outline_rounded),
              ],
            ),
            const Spacer(),
            SupplyMiniBars(unlockedPct: unlockedPct, lockedPct: lockedPct, unclassifiedPct: unclassifiedPct),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.event_rounded, size: 16, color: AppColors.greyText),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    nextUnlockDate.isNotEmpty
                        ? 'Next: ${formatDate(nextUnlockDate)} • ${formatTokens(nextUnlockAmount, symbol)}'
                        : 'No upcoming unlock shown',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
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

  const TokenDetailPage({super.key, required this.identifier, this.initialToken = const {}});

  @override
  State<TokenDetailPage> createState() => _TokenDetailPageState();
}

class _TokenDetailPageState extends State<TokenDetailPage> with SingleTickerProviderStateMixin {
  late AnimationController fadeController;
  late Animation<double> fadeAnimation;

  bool loading = true;
  bool refreshing = false;
  bool chartLoading = false;
  bool eventsLoading = false;
  String error = '';
  String selectedChartRange = '7d';
  String selectedEventFilter = 'future';

  Map<String, dynamic> detail = {};
  Map<String, dynamic> allocationsData = {};
  Map<String, dynamic> chartData = {};
  Map<String, List<Map<String, dynamic>>> eventsByFilter = {
    'today': [],
    'future': [],
    'past': [],
    'all': [],
  };

  @override
  void initState() {
    super.initState();
    fadeController = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    fadeAnimation = CurvedAnimation(parent: fadeController, curve: Curves.easeOutCubic);
    loadDetail();
  }

  @override
  void dispose() {
    fadeController.dispose();
    super.dispose();
  }

  String get encodedId => Uri.encodeComponent(widget.identifier);

  Map<String, dynamic> get token {
    final t = asMap(detail['token']);
    if (t.isNotEmpty) return {...widget.initialToken, ...t};
    if (detail.isNotEmpty) return {...widget.initialToken, ...detail};
    return widget.initialToken;
  }

  String tokenSymbol() => tokenSymbolFrom(token);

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

  List<Map<String, dynamic>> get allocations => asList(allocationsData['allocations']);

  List<Map<String, dynamic>> get pieBreakdown {
    final p = asList(detail['pie_chart_breakdown']);
    if (p.isNotEmpty) return p;
    final ap = asList(allocationsData['pie_chart_breakdown']);
    if (ap.isNotEmpty) return ap;
    final symbol = tokenSymbol();
    return [
      {
        'label': 'Unlocked',
        'value_pct': supplyStatus['unlocked_pct'],
        'value_amt': supplyStatus['unlocked_total'],
        'value_amt_fmt': supplyStatus['unlocked_total_fmt'],
      },
      {
        'label': 'Locked',
        'value_pct': supplyStatus['locked_pct'],
        'value_amt': supplyStatus['locked_total'],
        'value_amt_fmt': supplyStatus['locked_total_fmt'],
      },
      {
        'label': 'Unclassified',
        'value_pct': supplyStatus['unclassified_pct'],
        'value_amt': supplyStatus['unclassified_total'],
        'value_amt_fmt': supplyStatus['unclassified_total_fmt'] ?? formatTokens(supplyStatus['unclassified_total'], symbol),
      },
    ];
  }

  Future<void> loadDetail() async {
    try {
      setState(() {
        loading = true;
        error = '';
      });

      final results = await Future.wait<Map<String, dynamic>>([
        ApiService.getJson('/tokens/$encodedId'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/allocations'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/events?filter=future'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/events?filter=past'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/events?filter=today'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/chart?range=7d'),
      ]);

      setState(() {
        detail = results[0];
        allocationsData = results[1];
        eventsByFilter['future'] = asList(results[2]['events']);
        eventsByFilter['past'] = asList(results[3]['events']);
        eventsByFilter['today'] = asList(results[4]['events']);
        chartData = results[5];
        selectedChartRange = '7d';
        selectedEventFilter = 'future';
        loading = false;
        refreshing = false;
      });
      fadeController.forward(from: 0);
    } catch (e) {
      setState(() {
        error = e.toString();
        loading = false;
        refreshing = false;
      });
    }
  }

  Future<void> refreshDetail() async {
    try {
      setState(() => refreshing = true);
      final results = await Future.wait<Map<String, dynamic>>([
        ApiService.getJson('/tokens/$encodedId'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/allocations'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/events?filter=$selectedEventFilter'),
        ApiService.getJsonOrEmpty('/tokens/$encodedId/chart?range=$selectedChartRange'),
      ]);
      setState(() {
        detail = results[0];
        allocationsData = results[1];
        eventsByFilter[selectedEventFilter] = asList(results[2]['events']);
        chartData = results[3];
        refreshing = false;
      });
    } catch (e) {
      setState(() {
        refreshing = false;
        error = e.toString();
      });
    }
  }

  Future<void> loadChartRange(String range) async {
    if (range == selectedChartRange && chartData.isNotEmpty) return;
    setState(() {
      selectedChartRange = range;
      chartLoading = true;
    });
    final data = await ApiService.getJsonOrEmpty('/tokens/$encodedId/chart?range=$range');
    if (!mounted) return;
    setState(() {
      chartData = data;
      chartLoading = false;
    });
  }

  Future<void> loadEventsFilter(String filter) async {
    setState(() {
      selectedEventFilter = filter;
      eventsLoading = true;
    });
    if (eventsByFilter[filter] == null || eventsByFilter[filter]!.isEmpty || filter == 'all') {
      final data = await ApiService.getJsonOrEmpty('/tokens/$encodedId/events?filter=$filter');
      if (!mounted) return;
      setState(() {
        eventsByFilter[filter] = asList(data['events']);
        eventsLoading = false;
      });
    } else {
      setState(() => eventsLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: LoadingState(message: 'Loading token detail...'));
    }

    if (error.isNotEmpty && detail.isEmpty) {
      return Scaffold(
        body: ErrorState(
          title: 'Token not found or backend connection failed',
          message: error,
          onRetry: loadDetail,
        ),
      );
    }

    final symbol = tokenSymbol();
    final liveValueRules = asMap(detail['live_value_rules']).isNotEmpty
        ? asMap(detail['live_value_rules'])
        : asMap(allocationsData['live_value_rules']);

    return Scaffold(
      body: FadeTransition(
        opacity: fadeAnimation,
        child: RefreshIndicator(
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
                      final left = PriceChartCard(
                        symbol: symbol,
                        chartData: chartData,
                        selectedRange: selectedChartRange,
                        loading: chartLoading,
                        onRangeChanged: loadChartRange,
                      );
                      final right = SupplyBreakdownCard(
                        symbol: symbol,
                        supplyStatus: supplyStatus,
                        pieBreakdown: pieBreakdown,
                        unclassifiedInfo: asMap(detail['unclassified_info']).isNotEmpty
                            ? asMap(detail['unclassified_info'])
                            : asMap(allocationsData['unclassified_info']),
                      );
                      if (!wide) {
                        return Column(children: [left, const SizedBox(height: 12), right]);
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 5, child: left),
                          const SizedBox(width: 12),
                          Expanded(flex: 5, child: right),
                        ],
                      );
                    },
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: CirculatingVsUnlockedWarningCard(symbol: symbol, supplyStatus: supplyStatus),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: MechanismGrid(
                    inflation: asMap(detail['inflation_mechanics']),
                    deflation: asMap(detail['deflation_mechanics']),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TokenUtilityCard(utility: asMap(detail['token_utility'])),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: AllocationBreakdownSection(symbol: symbol, allocations: allocations),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: EventsSection(
                    symbol: symbol,
                    selectedFilter: selectedEventFilter,
                    loading: eventsLoading,
                    events: eventsByFilter[selectedEventFilter] ?? [],
                    onFilterChanged: loadEventsFilter,
                    priceCacheTtlSeconds: safeNum(liveValueRules['price_cache_ttl_seconds']).toInt() == 0
                        ? 60
                        : safeNum(liveValueRules['price_cache_ttl_seconds']).toInt(),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final wide = c.maxWidth >= 900;
                      final quality = DataQualityCard(dataQuality: asMap(detail['data_quality']));
                      final rules = LiveValueRulesCard(liveValueRules: liveValueRules);
                      if (!wide) return Column(children: [quality, const SizedBox(height: 12), rules]);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Expanded(child: quality), const SizedBox(width: 12), Expanded(child: rules)],
                      );
                    },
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
    final name = safeString(token['name'], symbol.isEmpty ? 'Token' : symbol);
    final rank = safeNum(token['rank']).toInt();
    final price = liveMarketData['price_raw'] ?? liveMarketData['price'] ?? token['price_raw'] ?? token['price'];
    final change = liveMarketData['change_24h'] ?? liveMarketData['price_change_percentage_24h'] ?? token['change_24h'];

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
              TokenLogo(url: safeString(token['logo']), symbol: symbol, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900),
                          ),
                        ),
                        if (rank > 0) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(999)),
                            child: Text('#$rank', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(symbol, style: const TextStyle(color: Color(0xDDEDF0FF), fontWeight: FontWeight.w800)),
                        DataSourceBadge(token: token, onDark: true),
                        AppChip(
                          label: token['has_supply_mechanism'] == true ? 'Mechanism available' : 'TBH',
                          color: token['has_supply_mechanism'] == true ? AppColors.info : Colors.white70,
                          icon: token['has_supply_mechanism'] == true ? Icons.auto_graph_rounded : Icons.pending_outlined,
                          onDark: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh detail',
                onPressed: refreshing ? null : onRefresh,
                style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.14)),
                icon: refreshing
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.refresh_rounded, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatPrice(price), style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        ChangePill(change: safeNum(change), onDark: true),
                        const SizedBox(width: 10),
                        const Flexible(
                          child: Text(
                            'Live values update from backend price cache.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Color(0xCCE8EAFF), fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: const Row(
              children: [
                Icon(Icons.cached_rounded, size: 17, color: Color(0xFFE8EAFF)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Price cache refreshes every 60 seconds. Unlock dollar values update when live price refreshes.',
                    style: TextStyle(color: Color(0xFFE8EAFF), fontSize: 12.5, height: 1.35),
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

class MarketStatsGrid extends StatelessWidget {
  final Map<String, dynamic> token;
  final Map<String, dynamic> liveMarketData;

  const MarketStatsGrid({super.key, required this.token, required this.liveMarketData});

  @override
  Widget build(BuildContext context) {
    final symbol = tokenSymbolFrom(token);
    final marketCap = liveMarketData['market_cap_raw'] ?? liveMarketData['market_cap'] ?? token['market_cap_raw'] ?? token['market_cap'];
    final fdv = liveMarketData['fdv'] ?? liveMarketData['fully_diluted_valuation'] ?? liveMarketData['fully_diluted_market_cap'];
    final volume = liveMarketData['volume_24h'] ?? liveMarketData['total_volume'] ?? liveMarketData['volume'];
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
          childAspectRatio: c.maxWidth >= 900 ? 2.15 : 1.55,
          children: [
            StatCard(title: 'Market Cap', value: safeNum(marketCap) > 0 ? formatMoney(marketCap) : 'TBH', icon: Icons.account_balance_wallet_rounded, color: AppColors.primary),
            StatCard(title: 'FDV', value: safeNum(fdv) > 0 ? formatMoney(fdv) : 'TBH', icon: Icons.public_rounded, color: AppColors.info),
            StatCard(title: '24h Volume', value: safeNum(volume) > 0 ? formatMoney(volume) : 'TBH', icon: Icons.bar_chart_rounded, color: AppColors.primary),
            StatCard(title: 'Circulating', value: safeNum(circulating) > 0 ? formatTokens(circulating, symbol) : 'TBH', icon: Icons.sync_alt_rounded, color: AppColors.info),
            StatCard(title: 'Total Supply', value: safeNum(total) > 0 ? formatTokens(total, symbol) : 'TBH', icon: Icons.bubble_chart_rounded, color: AppColors.unlocked),
            StatCard(title: 'Max Supply', value: safeNum(maxSupply) > 0 ? formatTokens(maxSupply, symbol) : 'TBH', icon: Icons.all_inclusive_rounded, color: AppColors.locked),
          ],
        );
      },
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
    final list = <Offset>[];
    for (final item in raw) {
      if (item is List && item.length >= 2) {
        list.add(Offset(safeNum(item[0]), safeNum(item[1])));
      }
    }
    return list.where((p) => p.dy > 0).toList();
  }

  @override
  Widget build(BuildContext context) {
    const ranges = [('7d', '7D'), ('30d', '30D'), ('1y', '1Y'), ('all', 'ALL')];
    final source = safeString(chartData['source']);
    final hasData = points.length >= 2 && source.toLowerCase() != 'fallback';

    return Container(
      height: 390,
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Price Chart', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkText)),
              ),
              for (final r in ranges)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: TinyTab(
                    label: r.$2,
                    active: selectedRange == r.$1,
                    onTap: () => onRangeChanged(r.$1),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Backend chart endpoint • ${selectedRange.toUpperCase()} range • $symbol',
            style: const TextStyle(color: AppColors.greyText, fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: loading
                  ? const LoadingState(message: 'Loading chart...', compact: true)
                  : hasData
                      ? CustomPaint(
                          painter: PriceLinePainter(points: points),
                          child: Container(),
                        )
                      : const Center(
                          child: Text('Chart data not available.', style: TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
                        ),
            ),
          ),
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

  @override
  Widget build(BuildContext context) {
    final unclassifiedTotal = safeNum(supplyStatus['unclassified_total']);
    final showButton = unclassifiedInfo['show_info_button'] == true || safeNum(unclassifiedInfo['amount_tokens']) > 0 || unclassifiedTotal > 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Supply Breakdown', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkText))),
              if (showButton) UnclassifiedInfoButton(info: unclassifiedInfo, symbol: symbol),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 620;
              final chart = SupplyDonutChart(symbol: symbol, pieBreakdown: pieBreakdown, supplyStatus: supplyStatus);
              final rows = _rows(context);
              if (!wide) return Column(children: [chart, const SizedBox(height: 18), rows]);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [SizedBox(width: 230, height: 260, child: chart), const SizedBox(width: 18), Expanded(child: rows)],
              );
            },
          ),
          if (!showButton) ...[
            const SizedBox(height: 12),
            const Text(
              'No unclassified supply remains after unlocked and locked totals are reconciled.',
              style: TextStyle(color: AppColors.greyText, fontSize: 12.5, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rows(BuildContext context) {
    return Column(
      children: [
        SupplyInfoRow(
          title: 'Max Supply',
          value: safeString(supplyStatus['max_supply_fmt'], formatTokens(supplyStatus['max_supply'], symbol)),
          explanation: 'Maximum supply is the highest number of tokens that can exist, according to official tokenomics or the token contract.',
        ),
        SupplyInfoRow(
          title: 'Total Supply',
          value: safeString(supplyStatus['total_supply_fmt'], formatTokens(supplyStatus['total_supply'], symbol)),
          explanation: 'Total supply is the number of tokens currently existing. It may be lower than max supply if tokens were burned or not fully minted yet.',
        ),
        SupplyInfoRow(
          title: 'Circulating Supply',
          value: safeString(supplyStatus['circulating_supply_fmt'], formatTokens(supplyStatus['circulating_supply'], symbol)),
          explanation: 'Circulating supply is the amount of tokens considered available in the market by live market data providers such as CoinGecko. It may be different from tracked unlocked supply.',
        ),
        SupplyInfoRow(
          title: 'Unlocked Supply',
          value: safeString(supplyStatus['unlocked_total_fmt'], formatTokens(supplyStatus['unlocked_total'], symbol)),
          percent: supplyStatus['unlocked_pct'],
          color: AppColors.unlocked,
          explanation: safeString(
            supplyStatus['reason_for_unlocked_supply'],
            'Unlocked supply means tokens that have already passed their vesting or unlock schedule. These tokens may still be held by teams, foundations, treasuries, investors, or contracts, so unlocked does not always mean circulating.',
          ),
        ),
        SupplyInfoRow(
          title: 'Locked Supply',
          value: safeString(supplyStatus['locked_total_fmt'], formatTokens(supplyStatus['locked_total'], symbol)),
          percent: supplyStatus['locked_pct'],
          color: AppColors.locked,
          explanation: safeString(
            supplyStatus['reason_for_locked_supply'],
            'Locked supply means tokens that are still restricted by vesting, cliff, lockup, or scheduled unlock rules.',
          ),
        ),
        SupplyInfoRow(
          title: 'Unclassified Supply',
          value: safeString(supplyStatus['unclassified_total_fmt'], formatTokens(supplyStatus['unclassified_total'], symbol)),
          percent: supplyStatus['unclassified_pct'],
          color: AppColors.unclassified,
          explanation: safeString(
            supplyStatus['reason_for_unclassified_supply'],
            'Unclassified supply means tokens that are part of max supply but cannot be clearly mapped as locked or unlocked from available official schedules.',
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
  final String explanation;

  const SupplyInfoRow({super.key, required this.title, required this.value, this.percent, this.color = AppColors.primary, required this.explanation});

  @override
  Widget build(BuildContext context) {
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkText))),
                    const SizedBox(width: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => showInfoBottomSheet(context, title: title, body: explanation),
                      child: const Padding(
                        padding: EdgeInsets.all(3),
                        child: Icon(Icons.info_outline_rounded, size: 16, color: AppColors.greyText),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          if (percent != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
              child: Text(formatPercent(percent), style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}

class SupplyDonutChart extends StatelessWidget {
  final String symbol;
  final List<Map<String, dynamic>> pieBreakdown;
  final Map<String, dynamic> supplyStatus;

  const SupplyDonutChart({super.key, required this.symbol, required this.pieBreakdown, required this.supplyStatus});

  List<PieSegment> get segments {
    double valueFor(String label, String field) {
      for (final item in pieBreakdown) {
        if (safeString(item['label']).toLowerCase().contains(label.toLowerCase())) {
          final pct = safeNum(item['value_pct']);
          if (pct > 0) return pct;
        }
      }
      return safeNum(supplyStatus[field]);
    }

    return [
      PieSegment(label: 'Unlocked', pct: valueFor('unlocked', 'unlocked_pct'), color: AppColors.unlocked),
      PieSegment(label: 'Locked', pct: valueFor('locked', 'locked_pct'), color: AppColors.locked),
      PieSegment(label: 'Unclassified', pct: valueFor('unclassified', 'unclassified_pct'), color: AppColors.unclassified),
    ];
  }

  Map<String, dynamic> pieItem(String label) {
    for (final item in pieBreakdown) {
      if (safeString(item['label']).toLowerCase().contains(label.toLowerCase())) return item;
    }
    if (label == 'Unlocked') {
      return {'value_pct': supplyStatus['unlocked_pct'], 'value_amt': supplyStatus['unlocked_total'], 'value_amt_fmt': supplyStatus['unlocked_total_fmt']};
    }
    if (label == 'Locked') {
      return {'value_pct': supplyStatus['locked_pct'], 'value_amt': supplyStatus['locked_total'], 'value_amt_fmt': supplyStatus['locked_total_fmt']};
    }
    return {'value_pct': supplyStatus['unclassified_pct'], 'value_amt': supplyStatus['unclassified_total'], 'value_amt_fmt': supplyStatus['unclassified_total_fmt']};
  }

  @override
  Widget build(BuildContext context) {
    final unlockedPct = safeNum(pieItem('Unlocked')['value_pct']);
    final unclassifiedPct = safeNum(pieItem('Unclassified')['value_pct']);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 190,
          height: 190,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) {
              return CustomPaint(
                painter: SupplyDonutPainter(segments: segments, progress: value),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(unlockedPct > 0 ? '${unlockedPct.toStringAsFixed(1)}%' : 'Supply',
                          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: AppColors.darkText)),
                      Text(unlockedPct > 0 ? 'Unlocked' : 'Status', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        _legendRow('Unlocked', AppColors.unlocked),
        _legendRow('Locked', AppColors.locked),
        if (unclassifiedPct > 0) _legendRow('Unclassified', AppColors.unclassified),
        if (unclassifiedPct <= 0)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('No unclassified supply', style: TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
      ],
    );
  }

  Widget _legendRow(String label, Color color) {
    final item = pieItem(label);
    final amountFmt = safeString(item['value_amt_fmt'], formatTokens(item['value_amt'], symbol));
    final usdFmt = safeString(item['value_usd_fmt'], safeNum(item['value_usd']) > 0 ? formatMoney(item['value_usd']) : '');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.darkText))),
          Text('${formatPercent(item['value_pct'])} • $amountFmt${usdFmt.isNotEmpty ? ' • $usdFmt' : ''}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class UnclassifiedInfoButton extends StatelessWidget {
  final Map<String, dynamic> info;
  final String symbol;

  const UnclassifiedInfoButton({super.key, required this.info, required this.symbol});

  @override
  Widget build(BuildContext context) {
    final button = asMap(info['button']);
    final modal = asMap(info['modal']);
    final label = safeString(button['label'], 'Why is supply unclassified?');
    final title = safeString(button['title'], safeString(modal['title'], 'Unclassified Supply'));
    final amount = safeString(info['amount_tokens_fmt'], formatTokens(info['amount_tokens'], symbol));
    final pct = formatPercent(info['percentage_of_max_supply']);
    final reasonRaw = safeString(info['reason'], safeString(button['message'], safeString(modal['body'])));
    final reason = reasonRaw.toUpperCase().startsWith('TBH')
        ? 'TBH: To be added. This supply is currently unclassified because official documentation has not yet been mapped to locked or unlocked supply.'
        : safeString(reasonRaw, 'TBH: To be added. This supply is currently unclassified because official documentation has not yet been mapped to locked or unlocked supply.');

    return TextButton.icon(
      onPressed: () => showInfoBottomSheet(
        context,
        title: title,
        body: '$reason\n\nAmount: $amount\nPercentage of max supply: $pct',
      ),
      icon: const Icon(Icons.info_outline_rounded, size: 16),
      label: Text(label, overflow: TextOverflow.ellipsis),
      style: TextButton.styleFrom(foregroundColor: AppColors.unclassified),
    );
  }
}

class CirculatingVsUnlockedWarningCard extends StatelessWidget {
  final String symbol;
  final Map<String, dynamic> supplyStatus;

  const CirculatingVsUnlockedWarningCard({super.key, required this.symbol, required this.supplyStatus});

  @override
  Widget build(BuildContext context) {
    String warning = safeString(supplyStatus['circulating_supply_warning']);
    if (warning.isEmpty) {
      final circulating = safeNum(supplyStatus['circulating_supply']);
      final unlocked = safeNum(supplyStatus['unlocked_total']);
      if (circulating > unlocked && unlocked > 0) {
        warning = 'Circulating supply is higher than tracked unlocked supply. This may happen when dynamic emissions, node rewards, claim-based distributions, treasury releases, or unclassified allocations entered circulation but are not part of the static unlock calendar.';
      } else if (unlocked > circulating && circulating > 0) {
        warning = 'Unlocked supply is higher than circulating supply. Some unlocked tokens may still be held by teams, foundations, treasuries, investors, smart contracts, or wallets not counted as circulating by market data providers.';
      }
    }
    if (warning.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.unclassified.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.unclassified.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.unclassified),
          const SizedBox(width: 12),
          Expanded(
            child: Text(warning, style: const TextStyle(color: AppColors.darkText, height: 1.45, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class MechanismGrid extends StatelessWidget {
  final Map<String, dynamic> inflation;
  final Map<String, dynamic> deflation;

  const MechanismGrid({super.key, required this.inflation, required this.deflation});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 860;
        final a = InflationMechanismCard(inflation: inflation);
        final b = DeflationMechanismCard(deflation: deflation);
        if (!wide) return Column(children: [a, const SizedBox(height: 12), b]);
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
      },
    );
  }
}

class InflationMechanismCard extends StatelessWidget {
  final Map<String, dynamic> inflation;

  const InflationMechanismCard({super.key, required this.inflation});

  @override
  Widget build(BuildContext context) {
    final classification = safeString(inflation['classification'], 'TBH');
    final fallback = {
      'inflationary': 'This token can increase supply over time through new emissions or protocol-level minting.',
      'non_inflationary_fixed_supply': 'This token has a fixed supply cap. New tokens cannot be minted above the official maximum supply.',
      'emissions_from_fixed_pool_only': 'This token has emissions or rewards, but they come from pre-allocated pools inside the fixed max supply. Circulating supply may increase, but total max supply does not inflate.',
      'inflationary_plus_burn': 'This token has inflationary emissions, but also has burn mechanics that may reduce supply or offset emissions.',
      'official_source_not_found': 'Official documentation did not clearly confirm the inflation mechanism. Treat this field as unverified until official sources are added.',
      'TBH': 'TBH: To be added.',
    };
    final explanation = safeString(inflation['explanation'], fallback[classification] ?? fallback['TBH']!);
    return MechanismCard(
      title: 'Inflation Mechanism',
      icon: Icons.trending_up_rounded,
      color: AppColors.locked,
      classification: classification,
      explanation: explanation,
      sourceLinks: asList(inflation['source_links']),
    );
  }
}

class DeflationMechanismCard extends StatelessWidget {
  final Map<String, dynamic> deflation;

  const DeflationMechanismCard({super.key, required this.deflation});

  @override
  Widget build(BuildContext context) {
    final classification = safeString(deflation['classification'], 'TBH');
    final fallback = {
      'deflationary_burn': 'This token has a burn mechanism that permanently removes tokens from supply.',
      'deflationary_fee_burn': 'Part of network or protocol fees are burned, permanently reducing token supply.',
      'buyback_and_burn': 'The protocol may use revenue or treasury funds to buy tokens and burn them.',
      'lockup_sink_only_not_deflationary': 'This token has staking, locking, or escrow mechanisms that reduce active circulation temporarily, but they do not permanently reduce total supply.',
      'no_deflation': 'No official burn or deflationary mechanism was found.',
      'official_source_not_found': 'Official documentation did not clearly confirm whether the token has a burn or deflation mechanism.',
      'TBH': 'TBH: To be added.',
    };
    final explanation = safeString(deflation['explanation'], fallback[classification] ?? fallback['TBH']!);
    return MechanismCard(
      title: 'Deflation / Burn Mechanism',
      icon: Icons.local_fire_department_rounded,
      color: AppColors.unclassified,
      classification: classification,
      explanation: explanation,
      sourceLinks: asList(deflation['source_links']),
    );
  }
}

class MechanismCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final String classification;
  final String explanation;
  final List<Map<String, dynamic>> sourceLinks;

  const MechanismCard({super.key, required this.title, required this.icon, required this.color, required this.classification, required this.explanation, this.sourceLinks = const []});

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
              Container(width: 44, height: 44, decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: color)),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.darkText))),
            ],
          ),
          const SizedBox(height: 13),
          AppChip(label: classification, color: color, icon: Icons.label_rounded),
          const SizedBox(height: 12),
          Text(explanation, style: const TextStyle(color: AppColors.greyText, height: 1.45, fontWeight: FontWeight.w600)),
          if (sourceLinks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('${sourceLinks.length} source link(s) available in backend data.', style: const TextStyle(color: AppColors.greyText, fontSize: 12.5)),
          ],
        ],
      ),
    );
  }
}

class TokenUtilityCard extends StatelessWidget {
  final Map<String, dynamic> utility;

  const TokenUtilityCard({super.key, required this.utility});

  @override
  Widget build(BuildContext context) {
    final rows = [
      ('Gas / Network Fee', 'gas_use'),
      ('Governance', 'governance'),
      ('Staking / Lockup', 'staking'),
      ('Node Operation', 'node_operation'),
      ('Liquidity Incentives', 'liquidity_incentives'),
      ('Ecosystem Use', 'ecosystem_use'),
      ('Gaming Use', 'gaming_use'),
      ('Fee Sharing', 'fee_sharing'),
      ('Token Sink', 'token_sink'),
      ('Burn or Temporary Lock', 'permanent_burn_or_temporary_lock'),
    ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.hub_rounded, color: AppColors.primary)),
              const SizedBox(width: 12),
              const Expanded(child: Text('Token Utility and Supply Sink', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.darkText))),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Token utility explains why the token is used. A token sink explains whether tokens are temporarily locked, removed from circulation, or permanently burned.',
            style: TextStyle(color: AppColors.greyText, height: 1.45, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final twoCols = c.maxWidth >= 800;
              if (!twoCols) {
                return Column(children: rows.map((r) => UtilityRow(title: r.$1, value: safeString(utility[r.$2], 'TBH: To be added.'))).toList());
              }
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: rows
                    .map((r) => SizedBox(width: (c.maxWidth - 12) / 2, child: UtilityRow(title: r.$1, value: safeString(utility[r.$2], 'TBH: To be added.'))))
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class UtilityRow extends StatelessWidget {
  final String title;
  final String value;

  const UtilityRow({super.key, required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkText))),
          const SizedBox(width: 10),
          Expanded(flex: 5, child: Text(value, style: const TextStyle(color: AppColors.greyText, height: 1.35, fontWeight: FontWeight.w600))),
        ],
      ),
    );
  }
}

class AllocationBreakdownSection extends StatelessWidget {
  final String symbol;
  final List<Map<String, dynamic>> allocations;

  const AllocationBreakdownSection({super.key, required this.symbol, required this.allocations});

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
              const Expanded(child: Text('Allocation Breakdown', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkText))),
              AppChip(label: '${allocations.length} rows', color: AppColors.primary, icon: Icons.list_alt_rounded),
            ],
          ),
          const SizedBox(height: 14),
          if (allocations.isEmpty)
            const EmptyState(message: 'No allocation data available.')
          else
            LayoutBuilder(
              builder: (context, c) {
                final columns = c.maxWidth >= 1180
                    ? 3
                    : c.maxWidth >= 760
                        ? 2
                        : 1;
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: allocations.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: 278,
                  ),
                  itemBuilder: (context, index) => AllocationCard(allocation: allocations[index], symbol: symbol),
                );
              },
            ),
        ],
      ),
    );
  }
}

class AllocationCard extends StatelessWidget {
  final Map<String, dynamic> allocation;
  final String symbol;

  const AllocationCard({super.key, required this.allocation, required this.symbol});

  Color statusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('fully_unlocked') || s.contains('fully unlocked')) return AppColors.unlocked;
    if (s.contains('partially')) return AppColors.info;
    if (s.contains('fully_locked') || s.contains('fully locked')) return AppColors.locked;
    if (s.contains('unclassified')) return AppColors.unclassified;
    if (s.contains('reference')) return AppColors.greyText;
    if (s.contains('verification')) return AppColors.red;
    return AppColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    final name = safeString(allocation['name'], 'Allocation');
    final status = safeString(allocation['display_status'], safeString(allocation['status'], 'status'));
    final color = statusColor(status);
    final isReference = allocation['is_reference'] == true || status.toLowerCase().contains('reference');
    final reason = safeString(allocation['reason']);

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.darkText))),
              AppChip(label: status, color: color, icon: Icons.circle, compact: true),
            ],
          ),
          const SizedBox(height: 11),
          _metricLine('Allocated', safeString(allocation['allocated_amt_fmt'], formatTokens(allocation['allocated_amt'], symbol)), formatPercent(allocation['allocated_pct'])),
          _metricLine('Unlocked', safeString(allocation['unlocked_amt_fmt'], formatTokens(allocation['unlocked_amt'], symbol)), formatPercent(allocation['unlocked_pct']), color: AppColors.unlocked),
          _metricLine('Locked', safeString(allocation['locked_amt_fmt'], formatTokens(allocation['locked_amt'], symbol)), formatPercent(allocation['locked_pct']), color: AppColors.locked),
          _metricLine('Unclassified', safeString(allocation['unclassified_amt_fmt'], formatTokens(allocation['unclassified_amt'], symbol)), formatPercent(allocation['unclassified_pct']), color: AppColors.unclassified),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 10,
              child: Builder(
                builder: (context) {
                  final unlockedFlex = math.max(0, (safeNum(allocation['unlocked_pct']) * 100).round());
                  final lockedFlex = math.max(0, (safeNum(allocation['locked_pct']) * 100).round());
                  final unclassifiedFlex = math.max(0, (safeNum(allocation['unclassified_pct']) * 100).round());
                  final hasAny = unlockedFlex + lockedFlex + unclassifiedFlex > 0;
                  return Row(
                    children: [
                      if (unlockedFlex > 0) Expanded(flex: unlockedFlex, child: Container(color: AppColors.unlocked)),
                      if (lockedFlex > 0) Expanded(flex: lockedFlex, child: Container(color: AppColors.locked)),
                      if (unclassifiedFlex > 0) Expanded(flex: unclassifiedFlex, child: Container(color: AppColors.unclassified)),
                      if (!hasAny) Expanded(child: Container(color: AppColors.border)),
                    ],
                  );
                },
              ),
            ),
          ),
          const Spacer(),
          Text(
            safeString(allocation['allocated_usd_fmt'], safeNum(allocation['allocated_usd']) > 0 ? formatMoney(allocation['allocated_usd']) : 'USD value updates from backend'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.w900),
          ),
          if (isReference) ...[
            const SizedBox(height: 5),
            const Text('This row is treated as reference only and is excluded from supply math and pie chart.', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppColors.greyText, fontSize: 12)),
          ] else if (reason.isNotEmpty) ...[
            const SizedBox(height: 5),
            InkWell(
              onTap: () => showInfoBottomSheet(context, title: name, body: reason),
              child: const Text('View reason', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w900, fontSize: 12.5)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metricLine(String label, String value, String pct, {Color color = AppColors.primary}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700))),
          Flexible(flex: 2, child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: const TextStyle(color: AppColors.darkText, fontSize: 12.5, fontWeight: FontWeight.w900))),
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
  final ValueChanged<String> onFilterChanged;
  final int priceCacheTtlSeconds;

  const EventsSection({
    super.key,
    required this.symbol,
    required this.selectedFilter,
    required this.loading,
    required this.events,
    required this.onFilterChanged,
    required this.priceCacheTtlSeconds,
  });

  @override
  Widget build(BuildContext context) {
    const tabs = [('today', 'Today'), ('future', 'Future'), ('past', 'Past'), ('all', 'All')];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Unlock Events (${events.length})', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkText))),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final t in tabs)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: TinyTab(label: t.$2, active: selectedFilter == t.$1, onTap: () => onFilterChanged(t.$1)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.info.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.info.withValues(alpha: 0.18))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.price_change_rounded, size: 18, color: AppColors.info),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Unlock USD values use live token price from backend. Values update after price refresh. Backend price cache TTL is $priceCacheTtlSeconds seconds.',
                    style: const TextStyle(color: AppColors.darkText, height: 1.4, fontWeight: FontWeight.w600, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (loading)
            const LoadingState(message: 'Loading events...', compact: true)
          else if (events.isEmpty)
            const EmptyState(message: 'No events available for this tab.')
          else
            Column(children: events.map((e) => EventCard(event: e, symbol: symbol)).toList()),
        ],
      ),
    );
  }
}

class EventCard extends StatelessWidget {
  final Map<String, dynamic> event;
  final String symbol;

  const EventCard({super.key, required this.event, required this.symbol});

  @override
  Widget build(BuildContext context) {
    final allocationRows = asList(event['allocations']);
    final allocationNames = safeString(event['allocation_names'], allocationRows.map((e) => safeString(e['name'])).where((e) => e.isNotEmpty).join(', '));
    final totalTokens = event['total_tokens'] ?? event['tokens'] ?? event['amount'];
    final totalTokensFmt = safeString(event['total_tokens_fmt'], formatTokens(totalTokens, symbol));
    final totalUsdFmt = safeString(
      event['total_usd_fmt'],
      safeString(event['unlock_day_dollar_value_fmt'], safeString(event['current_value_usd_fmt'], safeNum(event['total_usd']) > 0 ? formatMoney(event['total_usd']) : 'USD value TBH')),
    );
    final livePrice = event['live_price_used'] ?? event['price_used'];
    final livePriceFmt = safeString(event['live_price_used_fmt'], safeNum(livePrice) > 0 ? formatPrice(livePrice) : 'Price TBH');
    final daysLeft = safeString(event['days_left'], safeString(event['days_until'], ''));
    final date = safeString(event['date_formatted'], formatDate(event['date']));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(15)),
          child: const Icon(Icons.event_available_rounded, color: AppColors.primary),
        ),
        title: Text('$date • $totalTokensFmt', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkText)),
        subtitle: Text(
          '$totalUsdFmt • Live price $livePriceFmt${daysLeft.isNotEmpty ? ' • $daysLeft days' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppColors.greyText, fontSize: 12.5),
        ),
        children: [
          Row(
            children: [
              Expanded(child: _eventMetric('Supply %', safeNum(event['supply_pct']) > 0 ? formatPercent(event['supply_pct']) : 'N/A')),
              const SizedBox(width: 8),
              Expanded(child: _eventMetric('Live price used', livePriceFmt)),
              const SizedBox(width: 8),
              Expanded(child: _eventMetric('USD value', totalUsdFmt)),
            ],
          ),
          if (allocationNames.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Allocations: $allocationNames', style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w700, height: 1.35)),
            ),
          ],
          if (safeString(event['usd_formula']).isNotEmpty || safeString(event['valuation_note']).isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                safeString(event['valuation_note'], safeString(event['usd_formula'])),
                style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, height: 1.35),
              ),
            ),
          ],
          if (allocationRows.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final a in allocationRows)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
                child: Row(
                  children: [
                    Expanded(child: Text(safeString(a['name'], 'Allocation'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.darkText))),
                    const SizedBox(width: 8),
                    Text(safeString(a['tokens_fmt'], formatTokens(a['tokens'], symbol)), style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800, fontSize: 12.5)),
                    const SizedBox(width: 8),
                    Text(safeString(a['usd_value_fmt'], safeNum(a['usd_value']) > 0 ? formatMoney(a['usd_value']) : ''), style: const TextStyle(color: AppColors.info, fontWeight: FontWeight.w900, fontSize: 12.5)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _eventMetric(String title, String value) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.greyText, fontSize: 11.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 3),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.darkText, fontWeight: FontWeight.w900, fontSize: 12.5)),
        ],
      ),
    );
  }
}

class DataQualityCard extends StatelessWidget {
  final Map<String, dynamic> dataQuality;

  const DataQualityCard({super.key, required this.dataQuality});

  @override
  Widget build(BuildContext context) {
    final sourceType = safeString(dataQuality['source_type'], 'unknown');
    final confidence = safeString(dataQuality['confidence'], 'unknown');
    final requiresVerification = dataQuality['requires_official_verification'] == true;
    final missingMechanism = dataQuality['missing_supply_mechanism'] == true;
    final issues = asList(dataQuality['issues']);
    final warnings = asList(dataQuality['warnings']);

    String sourceMessage;
    if (sourceType == 'manual_corrected') {
      sourceMessage = 'Manual corrected tokenomics file is used.';
    } else if (sourceType == 'master_backup') {
      sourceMessage = 'MASTER_BACKUP fallback data is used. This token may need manual correction later.';
    } else {
      sourceMessage = 'Backend data source: $sourceType.';
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: AppColors.info.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.fact_check_rounded, color: AppColors.info)),
              const SizedBox(width: 12),
              const Expanded(child: Text('Data Quality', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.darkText))),
            ],
          ),
          const SizedBox(height: 12),
          AppChip(label: 'Confidence: $confidence', color: confidence.toLowerCase().contains('low') ? AppColors.red : AppColors.info, icon: Icons.verified_user_rounded),
          const SizedBox(height: 12),
          Text(sourceMessage, style: const TextStyle(color: AppColors.greyText, height: 1.45, fontWeight: FontWeight.w600)),
          if (missingMechanism) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Supply mechanism explanation is TBH and can be added later.', style: TextStyle(color: AppColors.greyText, height: 1.45, fontWeight: FontWeight.w600))),
          if (requiresVerification) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Some tokenomics fields require official verification.', style: TextStyle(color: AppColors.red, height: 1.45, fontWeight: FontWeight.w700))),
          if (issues.isNotEmpty || warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('${issues.length + warnings.length} issue/warning item(s) available in backend.', style: const TextStyle(color: AppColors.greyText, fontSize: 12.5)),
          ],
        ],
      ),
    );
  }
}

class LiveValueRulesCard extends StatelessWidget {
  final Map<String, dynamic> liveValueRules;

  const LiveValueRulesCard({super.key, required this.liveValueRules});

  @override
  Widget build(BuildContext context) {
    final ttl = safeNum(liveValueRules['price_cache_ttl_seconds']).toInt();
    final futureFormula = safeString(liveValueRules['future_unlock_usd_formula'], 'Future unlock USD = sum allocation tokens on unlock day × live token price');
    final pastFormula = safeString(liveValueRules['past_unlock_current_usd_formula'], 'Past unlock current value also updates with live price');
    final refresh = safeString(liveValueRules['refresh_behavior'], '/refresh clears backend cache immediately');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: appCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 44, height: 44, decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.currency_exchange_rounded, color: AppColors.primary)),
              const SizedBox(width: 12),
              const Expanded(child: Text('Live Value Rules', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.darkText))),
            ],
          ),
          const SizedBox(height: 12),
          RuleLine(label: 'Price cache TTL', value: ttl > 0 ? '$ttl seconds' : '60 seconds'),
          RuleLine(label: 'Future unlock USD', value: futureFormula),
          RuleLine(label: 'Past unlock USD', value: pastFormula),
          RuleLine(label: 'Refresh behavior', value: refresh),
        ],
      ),
    );
  }
}

class RuleLine extends StatelessWidget {
  final String label;
  final String value;

  const RuleLine({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 128, child: Text(label, style: const TextStyle(color: AppColors.greyText, fontWeight: FontWeight.w800))),
          Expanded(child: Text(value, style: const TextStyle(color: AppColors.darkText, height: 1.35, fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;

  const StatCard({super.key, required this.title, required this.value, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: appCardDecoration(),
      child: Row(
        children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: color)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.greyText, fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: AppColors.darkText)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class DataSourceBadge extends StatelessWidget {
  final Map<String, dynamic> token;
  final bool onDark;

  const DataSourceBadge({super.key, required this.token, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final source = safeString(token['data_source']).toLowerCase();
    final hasManual = token['has_manual_data'] == true || source.contains('manual');
    final hasMaster = token['has_master_backup_data'] == true || source.contains('master');
    String label = 'CoinGecko only';
    Color color = AppColors.greyText;
    IconData icon = Icons.public_rounded;
    if (hasManual) {
      label = 'Manual';
      color = AppColors.unlocked;
      icon = Icons.verified_rounded;
    } else if (hasMaster) {
      label = 'Master';
      color = AppColors.locked;
      icon = Icons.storage_rounded;
    }
    return AppChip(label: label, color: color, icon: icon, onDark: onDark, compact: true);
  }
}

class AppChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  final bool onDark;
  final bool compact;

  const AppChip({super.key, required this.label, required this.color, required this.icon, this.onDark = false, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final bg = onDark ? Colors.white.withValues(alpha: 0.14) : color.withValues(alpha: 0.11);
    final fg = onDark ? Colors.white : color;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 5 : 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: onDark ? Colors.white.withValues(alpha: 0.16) : color.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 11 : 14, color: fg),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: compact ? 135 : 190),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: compact ? 11 : 12, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
  }
}

class ChangePill extends StatelessWidget {
  final double change;
  final bool onDark;

  const ChangePill({super.key, required this.change, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final positive = change >= 0;
    final color = positive ? AppColors.unlocked : AppColors.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withValues(alpha: 0.14) : color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(positive ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 13, color: onDark ? Colors.white : color),
          const SizedBox(width: 3),
          Text('${change.toStringAsFixed(2)}%', style: TextStyle(color: onDark ? Colors.white : color, fontSize: 12, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

class SupplyMiniBars extends StatelessWidget {
  final double unlockedPct;
  final double lockedPct;
  final double unclassifiedPct;

  const SupplyMiniBars({super.key, required this.unlockedPct, required this.lockedPct, required this.unclassifiedPct});

  @override
  Widget build(BuildContext context) {
    int flex(double value) => math.max(0, (value * 100).round());
    final hasAny = unlockedPct + lockedPct + unclassifiedPct > 0;
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 9,
            child: Row(
              children: [
                if (hasAny && flex(unlockedPct) > 0) Expanded(flex: flex(unlockedPct), child: Container(color: AppColors.unlocked)),
                if (hasAny && flex(lockedPct) > 0) Expanded(flex: flex(lockedPct), child: Container(color: AppColors.locked)),
                if (hasAny && flex(unclassifiedPct) > 0) Expanded(flex: flex(unclassifiedPct), child: Container(color: AppColors.unclassified)),
                if (!hasAny || (hasAny && flex(unlockedPct) + flex(lockedPct) + flex(unclassifiedPct) == 0)) Expanded(child: Container(color: AppColors.border)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(child: Text('Unlocked ${formatPercent(unlockedPct)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.unlocked, fontSize: 11.5, fontWeight: FontWeight.w900))),
            Expanded(child: Text('Locked ${formatPercent(lockedPct)}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.locked, fontSize: 11.5, fontWeight: FontWeight.w900))),
            if (unclassifiedPct > 0)
              Expanded(child: Text('Unclass ${formatPercent(unclassifiedPct)}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: const TextStyle(color: AppColors.unclassified, fontSize: 11.5, fontWeight: FontWeight.w900))),
          ],
        ),
      ],
    );
  }
}

class TokenLogo extends StatelessWidget {
  final String url;
  final String symbol;
  final double size;

  const TokenLogo({super.key, required this.url, required this.symbol, this.size = 44});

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
    if (url.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.35),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}

class TinyTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const TinyTab({super.key, required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.background,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? AppColors.primary : AppColors.border),
        ),
        child: Text(label, style: TextStyle(color: active ? Colors.white : AppColors.darkText, fontSize: 12, fontWeight: FontWeight.w900)),
      ),
    );
  }
}

class LoadingState extends StatelessWidget {
  final String message;
  final bool compact;

  const LoadingState({super.key, required this.message, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final child = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 14),
        Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.darkText, fontWeight: FontWeight.w900)),
      ],
    );
    if (compact) return Center(child: child);
    return Center(
      child: Container(width: 420, padding: const EdgeInsets.all(24), decoration: appCardDecoration(), child: child),
    );
  }
}

class ErrorState extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onRetry;

  const ErrorState({super.key, required this.title, required this.message, required this.onRetry});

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
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.darkText)),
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
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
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
      final sweep = (2 * math.pi * (segment.pct / total) * progress).clamp(0.0, 2 * math.pi);
      final paint = Paint()
        ..color = segment.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, start, sweep - 0.035, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant SupplyDonutPainter oldDelegate) => oldDelegate.progress != progress || oldDelegate.segments != segments;
}

class PriceLinePainter extends CustomPainter {
  final List<Offset> points;

  PriceLinePainter({required this.points});

  @override
  void paint(Canvas canvas, Size size) {
    const padding = EdgeInsets.fromLTRB(8, 16, 12, 28);
    final chart = Rect.fromLTWH(padding.left, padding.top, size.width - padding.horizontal, size.height - padding.vertical);
    if (points.length < 2 || chart.width <= 0 || chart.height <= 0) return;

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
    final first = mapPoint(points.first);
    path.moveTo(first.dx, first.dy);
    for (final p in points.skip(1)) {
      final mp = mapPoint(p);
      path.lineTo(mp.dx, mp.dy);
    }

    final fillPath = Path.from(path)
      ..lineTo(chart.right, chart.bottom)
      ..lineTo(chart.left, chart.bottom)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.primary.withValues(alpha: 0.22), AppColors.primary.withValues(alpha: 0.02)],
      ).createShader(chart);
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..shader = const LinearGradient(colors: [AppColors.info, AppColors.primary]).createShader(chart)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final dotPaint = Paint()..color = AppColors.primary;
    canvas.drawCircle(mapPoint(points.last), 4, dotPaint);

    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    void label(String text, Offset position) {
      textPainter.text = TextSpan(text: text, style: const TextStyle(color: AppColors.greyText, fontSize: 11, fontWeight: FontWeight.w700));
      textPainter.layout();
      textPainter.paint(canvas, position);
    }

    label(formatPrice(maxY), Offset(chart.left, chart.top - 14));
    label(formatPrice(minY), Offset(chart.left, chart.bottom + 6));
    label(formatPrice(points.last.dy), Offset(math.max(chart.left, chart.right - 86), chart.top - 14));
  }

  @override
  bool shouldRepaint(covariant PriceLinePainter oldDelegate) => oldDelegate.points != points;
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.darkText))),
                  IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
              const SizedBox(height: 10),
              Text(body, style: const TextStyle(color: AppColors.greyText, height: 1.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
    },
  );
}
