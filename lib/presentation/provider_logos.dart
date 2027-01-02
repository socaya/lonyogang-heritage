import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/design.dart';
import '../data/portfolio_store.dart';
import '../domain/models.dart';
import 'widgets.dart';

/// Sector grouping for national & regional financial providers.
enum ProviderSector {
  bank,
  unitTrust,
  insurance,
  sacco,
  mobileMoney,
  sovereignExchange,
}

/// Geometric vector mark style rendered inside a provider's icon-only emblem.
enum ProviderBrandGlyph {
  shieldChevron,
  sunburstArch,
  emeraldFacet,
  crimsonRing,
  twinRibbon,
  houseRoof,
  lionCrest,
  globeArc,
  pillarRoof,
  hornShield,
  prismBars,
  diamondFacet,
  twinPillars,
  risingSun,
  trustLeaf,
  pyramidArch,
  doorArch,
  wingGlobe,
  palmArc,
  crownStripe,
  sanlamArc,
  threeAnchors,
  maneCrest,
  horizonArc,
  xenoMark,
  marketBars,
  craneCrest,
  familyShield,
  risingArc,
  sovereignPillar,
  exchangeCandles,
  starCrest,
  prudenceMark,
  torchFlame,
  leafShield,
  coopRing,
  crossShield,
  geometricG,
  momoOval,
  airtelWave,
  saccoStar,
  saccoBadge,
}

/// Immutable descriptor for a nationally recognized financial provider's
/// icon-only brand mark (colors + geometric emblem + matching keywords).
class ProviderBrandSpec {
  final String id;
  final String displayName;
  final ProviderSector sector;
  final Color primary;
  final Color accent;
  final Color? onPrimary;
  final List<String> matchTokens;
  final ProviderBrandGlyph _glyph;

  const ProviderBrandSpec({
    required this.id,
    required this.displayName,
    required this.sector,
    required this.primary,
    required this.accent,
    this.onPrimary,
    required this.matchTokens,
    required ProviderBrandGlyph glyph,
  }) : _glyph = glyph;
}

/// Comprehensive catalog of Uganda & East Africa commercial banks, unit trusts,
/// asset managers, retirement funds, insurance companies, SACCOs, mobile money
/// operators, and sovereign/securities exchanges — rendered as crisp icon-only
/// vector marks (no cluttered text inside icons, resolution-independent).
class ProviderBrandCatalog {
  ProviderBrandCatalog._();

  static const List<ProviderBrandSpec> all = [
    // ── Commercial Banks (Uganda & East Africa) ──────────────────────────────
    ProviderBrandSpec(
      id: 'stanbic',
      displayName: 'Stanbic Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF0033A1),
      accent: Color(0xFF00A1E0),
      matchTokens: ['stanbic bank', 'stanbic'],
      glyph: ProviderBrandGlyph.shieldChevron,
    ),
    ProviderBrandSpec(
      id: 'centenary',
      displayName: 'Centenary Bank',
      sector: ProviderSector.bank,
      primary: Color(0xFF00529B),
      accent: Color(0xFFF2A900),
      matchTokens: ['centenary bank', 'centenary'],
      glyph: ProviderBrandGlyph.sunburstArch,
    ),
    ProviderBrandSpec(
      id: 'dfcu',
      displayName: 'dfcu Bank',
      sector: ProviderSector.bank,
      primary: Color(0xFF007A3D),
      accent: Color(0xFFC8102E),
      matchTokens: ['dfcu bank', 'dfcu'],
      glyph: ProviderBrandGlyph.emeraldFacet,
    ),
    ProviderBrandSpec(
      id: 'absa',
      displayName: 'Absa Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFFAF144B),
      accent: Color(0xFFFF5A5F),
      matchTokens: ['absa bank', 'absa', 'barclays'],
      glyph: ProviderBrandGlyph.crimsonRing,
    ),
    ProviderBrandSpec(
      id: 'stanchart',
      displayName: 'Standard Chartered Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF0072AA),
      accent: Color(0xFF21AA47),
      matchTokens: ['standard chartered', 'stanchart', 'scb'],
      glyph: ProviderBrandGlyph.twinRibbon,
    ),
    ProviderBrandSpec(
      id: 'equity',
      displayName: 'Equity Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF8B2332),
      accent: Color(0xFFD4A03C),
      matchTokens: ['equity bank', 'equity'],
      glyph: ProviderBrandGlyph.houseRoof,
    ),
    ProviderBrandSpec(
      id: 'kcb',
      displayName: 'KCB Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF005832),
      accent: Color(0xFF78BE20),
      matchTokens: ['kcb bank', 'kcb'],
      glyph: ProviderBrandGlyph.lionCrest,
    ),
    ProviderBrandSpec(
      id: 'boa',
      displayName: 'Bank of Africa Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF006B3F),
      accent: Color(0xFF00A88F),
      matchTokens: ['bank of africa', 'boa'],
      glyph: ProviderBrandGlyph.globeArc,
    ),
    ProviderBrandSpec(
      id: 'hfb',
      displayName: 'Housing Finance Bank',
      sector: ProviderSector.bank,
      primary: Color(0xFF003B71),
      accent: Color(0xFFE0A526),
      matchTokens: ['housing finance', 'hfb'],
      glyph: ProviderBrandGlyph.pillarRoof,
    ),
    ProviderBrandSpec(
      id: 'postbank',
      displayName: 'PostBank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF003087),
      accent: Color(0xFFF5A623),
      matchTokens: ['post bank', 'postbank'],
      glyph: ProviderBrandGlyph.hornShield,
    ),
    ProviderBrandSpec(
      id: 'ncba',
      displayName: 'NCBA Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF1E252B),
      accent: Color(0xFF00A4E4),
      matchTokens: ['ncba bank', 'ncba'],
      glyph: ProviderBrandGlyph.prismBars,
    ),
    ProviderBrandSpec(
      id: 'dtb',
      displayName: 'Diamond Trust Bank (DTB)',
      sector: ProviderSector.bank,
      primary: Color(0xFFC8102E),
      accent: Color(0xFFD9A441),
      matchTokens: ['diamond trust', 'dtb'],
      glyph: ProviderBrandGlyph.diamondFacet,
    ),
    ProviderBrandSpec(
      id: 'imbank',
      displayName: 'I&M Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF002F6C),
      accent: Color(0xFF00B2E3),
      matchTokens: ['i&m bank', 'i&m', 'orient bank'],
      glyph: ProviderBrandGlyph.twinPillars,
    ),
    ProviderBrandSpec(
      id: 'baroda',
      displayName: 'Bank of Baroda Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFFF26522),
      accent: Color(0xFFFFC107),
      matchTokens: ['bank of baroda', 'baroda'],
      glyph: ProviderBrandGlyph.risingSun,
    ),
    ProviderBrandSpec(
      id: 'financetrust',
      displayName: 'Finance Trust Bank',
      sector: ProviderSector.bank,
      primary: Color(0xFF5C2D91),
      accent: Color(0xFFD9A441),
      matchTokens: ['finance trust'],
      glyph: ProviderBrandGlyph.trustLeaf,
    ),
    ProviderBrandSpec(
      id: 'cairo',
      displayName: 'Cairo Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF005A70),
      accent: Color(0xFFD9A441),
      matchTokens: ['cairo bank', 'cairo'],
      glyph: ProviderBrandGlyph.pyramidArch,
    ),
    ProviderBrandSpec(
      id: 'opportunity',
      displayName: 'Opportunity Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFFE87722),
      accent: Color(0xFF102D3F),
      matchTokens: ['opportunity bank', 'opportunity'],
      glyph: ProviderBrandGlyph.doorArch,
    ),
    ProviderBrandSpec(
      id: 'exim',
      displayName: 'Exim Bank Uganda',
      sector: ProviderSector.bank,
      primary: Color(0xFF004B87),
      accent: Color(0xFFF37021),
      matchTokens: ['exim bank', 'exim'],
      glyph: ProviderBrandGlyph.wingGlobe,
    ),
    ProviderBrandSpec(
      id: 'tropical',
      displayName: 'Tropical Bank',
      sector: ProviderSector.bank,
      primary: Color(0xFF1B5E20),
      accent: Color(0xFFE2B13C),
      matchTokens: ['tropical bank', 'tropical'],
      glyph: ProviderBrandGlyph.palmArc,
    ),
    ProviderBrandSpec(
      id: 'pride',
      displayName: 'Pride Microfinance / Pride Bank',
      sector: ProviderSector.bank,
      primary: Color(0xFF7B1E3C),
      accent: Color(0xFFE0A526),
      matchTokens: ['pride microfinance', 'pride bank', 'pride'],
      glyph: ProviderBrandGlyph.crownStripe,
    ),

    // ── Unit Trusts, Asset Managers & Retirement Funds ───────────────────────
    ProviderBrandSpec(
      id: 'sanlam',
      displayName: 'Sanlam Investments',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF0075C9),
      accent: Color(0xFF66B5E8),
      matchTokens: ['sanlam'],
      glyph: ProviderBrandGlyph.sanlamArc,
    ),
    ProviderBrandSpec(
      id: 'oldmutual',
      displayName: 'Old Mutual / UAP Investment Group',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF007A33),
      accent: Color(0xFF8CC63F),
      matchTokens: ['old mutual', 'uap old mutual', 'uap'],
      glyph: ProviderBrandGlyph.threeAnchors,
    ),
    ProviderBrandSpec(
      id: 'icealion',
      displayName: 'ICEA Lion Asset Management',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF13294B),
      accent: Color(0xFFC89B3C),
      matchTokens: ['icea lion', 'icea'],
      glyph: ProviderBrandGlyph.maneCrest,
    ),
    ProviderBrandSpec(
      id: 'britam',
      displayName: 'Britam Asset Managers',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF005DAA),
      accent: Color(0xFFD22630),
      matchTokens: ['britam'],
      glyph: ProviderBrandGlyph.horizonArc,
    ),
    ProviderBrandSpec(
      id: 'xeno',
      displayName: 'Xeno Investment Management',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF2B2D6E),
      accent: Color(0xFF00C49A),
      matchTokens: ['xeno'],
      glyph: ProviderBrandGlyph.xenoMark,
    ),
    ProviderBrandSpec(
      id: 'sbg',
      displayName: 'SBG Securities Uganda',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF0033A1),
      accent: Color(0xFF00B5E2),
      matchTokens: ['sbg securities', 'sbg'],
      glyph: ProviderBrandGlyph.marketBars,
    ),
    ProviderBrandSpec(
      id: 'crested',
      displayName: 'Crested Capital',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF13294B),
      accent: Color(0xFFD4A03C),
      matchTokens: ['crested capital', 'crested'],
      glyph: ProviderBrandGlyph.craneCrest,
    ),
    ProviderBrandSpec(
      id: 'nssf',
      displayName: 'NSSF Uganda',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF004A99),
      accent: Color(0xFFF2A900),
      matchTokens: ['nssf', 'national social security fund', 'smartlife'],
      glyph: ProviderBrandGlyph.familyShield,
    ),
    ProviderBrandSpec(
      id: 'mazima',
      displayName: 'Mazima Retirement Plan',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF006D77),
      accent: Color(0xFFD9A441),
      matchTokens: ['mazima'],
      glyph: ProviderBrandGlyph.risingArc,
    ),
    ProviderBrandSpec(
      id: 'urbra',
      displayName: 'URBRA Licensed Pension Scheme',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF102D3F),
      accent: Color(0xFFB58A3A),
      matchTokens: ['urbra', 'occupational pension', 'retirement benefits'],
      glyph: ProviderBrandGlyph.sovereignPillar,
    ),
    ProviderBrandSpec(
      id: 'zamara',
      displayName: 'Zamara Retirement Fund',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF003B73),
      accent: Color(0xFFE07A2E),
      matchTokens: ['zamara'],
      glyph: ProviderBrandGlyph.horizonArc,
    ),
    ProviderBrandSpec(
      id: 'octagon',
      displayName: 'Octagon Pension Services',
      sector: ProviderSector.unitTrust,
      primary: Color(0xFF1D4E4E),
      accent: Color(0xFFC89B3C),
      matchTokens: ['octagon'],
      glyph: ProviderBrandGlyph.emeraldFacet,
    ),
    ProviderBrandSpec(
      id: 'public_service_pension',
      displayName: 'Uganda Public Service Pension',
      sector: ProviderSector.sovereignExchange,
      primary: Color(0xFF1C1C1E),
      accent: Color(0xFFD9A441),
      matchTokens: ['public service pension', 'government pension', 'civil service pension'],
      glyph: ProviderBrandGlyph.craneCrest,
    ),

    // ── Sovereign & Exchange ─────────────────────────────────────────────────
    ProviderBrandSpec(
      id: 'bou',
      displayName: 'Bank of Uganda (Treasuries)',
      sector: ProviderSector.sovereignExchange,
      primary: Color(0xFF1C1C1E),
      accent: Color(0xFFFCDC04),
      matchTokens: ['bank of uganda', 'treasury', 'treasuries', 'bou'],
      glyph: ProviderBrandGlyph.sovereignPillar,
    ),
    ProviderBrandSpec(
      id: 'use',
      displayName: 'Uganda Securities Exchange',
      sector: ProviderSector.sovereignExchange,
      primary: Color(0xFF0A2E5C),
      accent: Color(0xFFD9A441),
      matchTokens: ['uganda securities exchange', 'use securities', 'nse'],
      glyph: ProviderBrandGlyph.exchangeCandles,
    ),

    // ── Insurance Companies (Uganda & East Africa) ───────────────────────────
    ProviderBrandSpec(
      id: 'jubilee',
      displayName: 'Jubilee Insurance Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFFBA0C2F),
      accent: Color(0xFFFFD166),
      matchTokens: ['jubilee insurance', 'jubilee life', 'jubilee'],
      glyph: ProviderBrandGlyph.starCrest,
    ),
    ProviderBrandSpec(
      id: 'prudential',
      displayName: 'Prudential Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFFED1B2E),
      accent: Color(0xFFFFB4B4),
      matchTokens: ['prudential'],
      glyph: ProviderBrandGlyph.prudenceMark,
    ),
    ProviderBrandSpec(
      id: 'liberty',
      displayName: 'Liberty Life Assurance Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFF0033A0),
      accent: Color(0xFF56CCF2),
      matchTokens: ['liberty life', 'liberty insurance', 'liberty'],
      glyph: ProviderBrandGlyph.torchFlame,
    ),
    ProviderBrandSpec(
      id: 'apa',
      displayName: 'APA Insurance Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFF00539F),
      accent: Color(0xFF2E9A4E),
      matchTokens: ['apa insurance', 'apa'],
      glyph: ProviderBrandGlyph.leafShield,
    ),
    ProviderBrandSpec(
      id: 'cic',
      displayName: 'CIC Insurance Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFF8C1D40),
      accent: Color(0xFFE0A526),
      matchTokens: ['cic insurance', 'cic'],
      glyph: ProviderBrandGlyph.coopRing,
    ),
    ProviderBrandSpec(
      id: 'nic',
      displayName: 'NIC Holdings (National Insurance)',
      sector: ProviderSector.insurance,
      primary: Color(0xFF003A70),
      accent: Color(0xFFD9A441),
      matchTokens: [
        'nic holdings',
        'nic general',
        'nic life',
        'national insurance',
        'nic insurance',
      ],
      glyph: ProviderBrandGlyph.shieldChevron,
    ),
    ProviderBrandSpec(
      id: 'aar',
      displayName: 'AAR Insurance Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFFC8102E),
      accent: Color(0xFFFFFFFF),
      matchTokens: ['aar insurance', 'aar'],
      glyph: ProviderBrandGlyph.crossShield,
    ),
    ProviderBrandSpec(
      id: 'ga',
      displayName: 'GA Insurance Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFF0F2C59),
      accent: Color(0xFF00A896),
      matchTokens: ['ga insurance'],
      glyph: ProviderBrandGlyph.geometricG,
    ),
    ProviderBrandSpec(
      id: 'alliance',
      displayName: 'Alliance Africa General Insurance',
      sector: ProviderSector.insurance,
      primary: Color(0xFF00467F),
      accent: Color(0xFFF2994A),
      matchTokens: ['alliance africa', 'alliance insurance'],
      glyph: ProviderBrandGlyph.horizonArc,
    ),
    ProviderBrandSpec(
      id: 'swico',
      displayName: 'SWICO (Statewide Insurance)',
      sector: ProviderSector.insurance,
      primary: Color(0xFF1E6B3B),
      accent: Color(0xFFD9A441),
      matchTokens: ['swico', 'statewide insurance'],
      glyph: ProviderBrandGlyph.starCrest,
    ),
    ProviderBrandSpec(
      id: 'mua',
      displayName: 'MUA Insurance Uganda',
      sector: ProviderSector.insurance,
      primary: Color(0xFF0066B3),
      accent: Color(0xFF00B4D8),
      matchTokens: ['mua insurance', 'mua'],
      glyph: ProviderBrandGlyph.wingGlobe,
    ),

    // ── Mobile Money & Major SACCOs ──────────────────────────────────────────
    ProviderBrandSpec(
      id: 'mtn',
      displayName: 'MTN MoMo',
      sector: ProviderSector.mobileMoney,
      primary: Color(0xFFFFCC00),
      accent: Color(0xFF003057),
      onPrimary: Color(0xFF003057),
      matchTokens: ['mtn momo', 'mtn mobile money', 'mtn'],
      glyph: ProviderBrandGlyph.momoOval,
    ),
    ProviderBrandSpec(
      id: 'airtel',
      displayName: 'Airtel Money',
      sector: ProviderSector.mobileMoney,
      primary: Color(0xFFE40000),
      accent: Color(0xFFFFFFFF),
      matchTokens: ['airtel money', 'airtel'],
      glyph: ProviderBrandGlyph.airtelWave,
    ),
    ProviderBrandSpec(
      id: 'wazalendo',
      displayName: 'Wazalendo SACCO',
      sector: ProviderSector.sacco,
      primary: Color(0xFF2E5A36),
      accent: Color(0xFFD9A441),
      matchTokens: ['wazalendo'],
      glyph: ProviderBrandGlyph.saccoStar,
    ),
    ProviderBrandSpec(
      id: 'exodus',
      displayName: 'Exodus SACCO',
      sector: ProviderSector.sacco,
      primary: Color(0xFF1B365D),
      accent: Color(0xFFD9A441),
      matchTokens: ['exodus sacco', 'exodus'],
      glyph: ProviderBrandGlyph.saccoStar,
    ),
    ProviderBrandSpec(
      id: 'sacco_generic',
      displayName: 'SACCO / Cooperative',
      sector: ProviderSector.sacco,
      primary: Color(0xFF2E6F4E),
      accent: Color(0xFFD8B064),
      matchTokens: ['sacco', 'cooperative', 'credit union'],
      glyph: ProviderBrandGlyph.saccoBadge,
    ),
  ];

  /// Full sorted list of canonical provider names for form dropdowns.
  static List<String> get institutionNames => all
      .where((p) => p.id != 'sacco_generic')
      .map((p) => p.displayName)
      .toList();

  /// Matches an institution name (or fallback asset name/category) to a known
  /// national provider brand mark. Returns `null` for unrecognized providers.
  static ProviderBrandSpec? match(
    String institution, {
    String? assetName,
    String? category,
  }) {
    final hay = institution.trim().toLowerCase();
    if (hay.isNotEmpty) {
      final hit = _matchString(hay);
      if (hit != null) return hit;
    }
    final fallback =
        '${assetName ?? ''} ${category ?? ''}'.trim().toLowerCase();
    if (fallback.isNotEmpty) {
      return _matchString(fallback);
    }
    return null;
  }

  static ProviderBrandSpec? _matchString(String lower) {
    // Check specific named providers first; keep generic SACCO last.
    ProviderBrandSpec? genericMatch;
    for (final spec in all) {
      for (final token in spec.matchTokens) {
        if (lower.contains(token)) {
          if (spec.id == 'sacco_generic') {
            genericMatch ??= spec;
          } else {
            return spec;
          }
        }
      }
    }
    return genericMatch;
  }
}

/// Renders an icon-only vector brand emblem for a known national provider.
class ProviderBrandIcon extends StatelessWidget {
  final ProviderBrandSpec spec;
  final double size;
  const ProviderBrandIcon({
    super.key,
    required this.spec,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: spec.primary,
          borderRadius: BorderRadius.zero,
        ),
        child: CustomPaint(
          painter: _ProviderGlyphPainter(spec: spec),
        ),
      );
}

/// In-memory LRU-like cache of decrypted custom provider logos keyed by SHA-256
/// so scrolling holdings lists stay 60 FPS with zero flicker.
final Map<String, Uint8List> _customLogoCache = <String, Uint8List>{};

/// Smart icon-only provider avatar for any [WealthAsset]:
/// 1. User-uploaded custom encrypted [WealthAsset.providerLogo] (when present)
/// 2. Matched national provider icon-only brand mark ([ProviderBrandCatalog])
/// 3. Branded [LGIconBadge] fallback by asset class / sub-account role.
class ProviderLogoAvatar extends StatefulWidget {
  final WealthAsset asset;
  final PortfolioStore? store;
  final double size;

  const ProviderLogoAvatar({
    super.key,
    required this.asset,
    this.store,
    this.size = 44,
  });

  @override
  State<ProviderLogoAvatar> createState() => _ProviderLogoAvatarState();
}

class _ProviderLogoAvatarState extends State<ProviderLogoAvatar> {
  Uint8List? _customBytes;

  @override
  void initState() {
    super.initState();
    _loadCustomLogo();
  }

  @override
  void didUpdateWidget(covariant ProviderLogoAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.providerLogo?.sha256Hex !=
        widget.asset.providerLogo?.sha256Hex) {
      _loadCustomLogo();
    }
  }

  Future<void> _loadCustomLogo() async {
    final ref = widget.asset.providerLogo;
    final store = widget.store;
    if (ref == null || store == null) {
      if (_customBytes != null && mounted) {
        setState(() => _customBytes = null);
      }
      return;
    }
    final cached = _customLogoCache[ref.sha256Hex];
    if (cached != null) {
      if (mounted) setState(() => _customBytes = cached);
      return;
    }
    try {
      final bytes = await store.attachments.read(
        ref,
        key: store.attachmentKey,
        fallbackKey: store.vault.activeKey,
      );
      if (_customLogoCache.length > 64) {
        _customLogoCache.remove(_customLogoCache.keys.first);
      }
      _customLogoCache[ref.sha256Hex] = bytes;
      if (mounted) setState(() => _customBytes = bytes);
    } catch (_) {
      // File may not be materialized yet; gracefully fall back to catalog mark.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_customBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.zero,
        child: Container(
          width: widget.size,
          height: widget.size,
          color: LG.surfaceSubtle,
          child: Image.memory(
            _customBytes!,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _catalogOrFallback(),
          ),
        ),
      );
    }
    return _catalogOrFallback();
  }

  Widget _catalogOrFallback() {
    final matched = ProviderBrandCatalog.match(
      widget.asset.institution,
      assetName: widget.asset.name,
      category: widget.asset.category,
    );
    if (matched != null) {
      return ProviderBrandIcon(spec: matched, size: widget.size);
    }
    return LGIconBadge.forAsset(widget.asset, size: widget.size);
  }
}

class _ProviderGlyphPainter extends CustomPainter {
  final ProviderBrandSpec spec;
  const _ProviderGlyphPainter({required this.spec});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final fg = spec.onPrimary ?? Colors.white;
    final ac = spec.accent;
    final strokeW = (w * 0.085).clamp(2.0, 4.2);

    final fgFill = Paint()..color = fg;
    final acFill = Paint()..color = ac;
    final fgStroke = Paint()
      ..color = fg
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final acStroke = Paint()
      ..color = ac
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    switch (spec._glyph) {
      case ProviderBrandGlyph.shieldChevron:
        final shield = Path()
          ..moveTo(cx, h * 0.20)
          ..lineTo(w * 0.76, h * 0.30)
          ..lineTo(w * 0.72, h * 0.62)
          ..quadraticBezierTo(cx, h * 0.82, cx, h * 0.82)
          ..quadraticBezierTo(cx, h * 0.82, w * 0.28, h * 0.62)
          ..lineTo(w * 0.24, h * 0.30)
          ..close();
        canvas.drawPath(shield, fgStroke);
        final chev = Path()
          ..moveTo(w * 0.37, h * 0.50)
          ..lineTo(cx, h * 0.39)
          ..lineTo(w * 0.63, h * 0.50);
        canvas.drawPath(chev, acStroke);
        break;

      case ProviderBrandGlyph.sunburstArch:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, h * 0.66), width: w * 0.54, height: h * 0.54),
          math.pi,
          math.pi,
          false,
          acStroke,
        );
        canvas.drawCircle(Offset(cx, h * 0.64), w * 0.11, fgFill);
        for (final angle in [-2.6, -2.1, -1.57, -1.04, -0.54]) {
          canvas.drawLine(
            Offset(cx + math.cos(angle) * w * 0.17, h * 0.64 + math.sin(angle) * h * 0.17),
            Offset(cx + math.cos(angle) * w * 0.26, h * 0.64 + math.sin(angle) * h * 0.26),
            fgStroke..strokeWidth = strokeW * 0.75,
          );
        }
        break;

      case ProviderBrandGlyph.emeraldFacet:
        final facet = Path()
          ..moveTo(w * 0.30, h * 0.24)
          ..lineTo(w * 0.56, h * 0.24)
          ..quadraticBezierTo(w * 0.76, h * 0.24, w * 0.76, cy)
          ..quadraticBezierTo(w * 0.76, h * 0.76, w * 0.56, h * 0.76)
          ..lineTo(w * 0.30, h * 0.76)
          ..close();
        canvas.drawPath(facet, fgStroke);
        canvas.drawCircle(Offset(w * 0.52, cy), w * 0.10, acFill);
        break;

      case ProviderBrandGlyph.crimsonRing:
        canvas.drawCircle(Offset(cx, cy), w * 0.26, fgStroke);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy), width: w * 0.26, height: h * 0.26),
          -math.pi * 0.75,
          math.pi * 1.4,
          false,
          acStroke,
        );
        break;

      case ProviderBrandGlyph.twinRibbon:
        final p1 = Path()
          ..moveTo(w * 0.66, h * 0.26)
          ..cubicTo(w * 0.30, h * 0.26, w * 0.30, cy, cx, cy)
          ..cubicTo(w * 0.70, cy, w * 0.70, h * 0.74, w * 0.34, h * 0.74);
        canvas.drawPath(p1, fgStroke);
        canvas.drawLine(
          Offset(w * 0.32, h * 0.34),
          Offset(w * 0.68, h * 0.66),
          acStroke..strokeWidth = strokeW * 0.75,
        );
        break;

      case ProviderBrandGlyph.houseRoof:
      case ProviderBrandGlyph.pillarRoof:
        final roof = Path()
          ..moveTo(w * 0.20, h * 0.50)
          ..lineTo(cx, h * 0.22)
          ..lineTo(w * 0.80, h * 0.50);
        canvas.drawPath(roof, acStroke);
        for (final x in [0.32, 0.50, 0.68]) {
          canvas.drawLine(
            Offset(w * x, h * 0.54),
            Offset(w * x, h * 0.74),
            fgStroke,
          );
        }
        canvas.drawLine(
          Offset(w * 0.22, h * 0.77),
          Offset(w * 0.78, h * 0.77),
          fgStroke,
        );
        break;

      case ProviderBrandGlyph.lionCrest:
      case ProviderBrandGlyph.maneCrest:
        canvas.drawCircle(Offset(cx, cy), w * 0.24, acStroke);
        final crown = Path()
          ..moveTo(w * 0.34, h * 0.56)
          ..lineTo(w * 0.38, h * 0.38)
          ..lineTo(cx, h * 0.48)
          ..lineTo(w * 0.62, h * 0.38)
          ..lineTo(w * 0.66, h * 0.56)
          ..close();
        canvas.drawPath(crown, fgFill);
        break;

      case ProviderBrandGlyph.globeArc:
      case ProviderBrandGlyph.wingGlobe:
        canvas.drawCircle(Offset(cx, cy), w * 0.26, fgStroke);
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy), width: w * 0.26, height: h * 0.52),
          -math.pi / 2,
          math.pi,
          false,
          acStroke..strokeWidth = strokeW * 0.75,
        );
        canvas.drawLine(
          Offset(w * 0.24, cy),
          Offset(w * 0.76, cy),
          acStroke..strokeWidth = strokeW * 0.75,
        );
        break;

      case ProviderBrandGlyph.hornShield:
      case ProviderBrandGlyph.familyShield:
        final shield = Path()
          ..moveTo(cx, h * 0.19)
          ..lineTo(w * 0.76, h * 0.30)
          ..lineTo(w * 0.72, h * 0.64)
          ..lineTo(cx, h * 0.82)
          ..lineTo(w * 0.28, h * 0.64)
          ..lineTo(w * 0.24, h * 0.30)
          ..close();
        canvas.drawPath(shield, fgStroke);
        canvas.drawCircle(Offset(cx, h * 0.48), w * 0.10, acFill);
        break;

      case ProviderBrandGlyph.prismBars:
      case ProviderBrandGlyph.marketBars:
        final bars = [(0.28, 0.58), (0.46, 0.42), (0.64, 0.28)];
        for (var i = 0; i < bars.length; i++) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(
                w * bars[i].$1,
                h * bars[i].$2,
                w * (bars[i].$1 + 0.12),
                h * 0.76,
              ),
              const Radius.circular(3),
            ),
            i == 2 ? acFill : fgFill,
          );
        }
        break;

      case ProviderBrandGlyph.diamondFacet:
        final dia = Path()
          ..moveTo(cx, h * 0.18)
          ..lineTo(w * 0.78, cy)
          ..lineTo(cx, h * 0.82)
          ..lineTo(w * 0.22, cy)
          ..close();
        canvas.drawPath(dia, fgStroke);
        final inner = Path()
          ..moveTo(cx, h * 0.33)
          ..lineTo(w * 0.64, cy)
          ..lineTo(cx, h * 0.67)
          ..lineTo(w * 0.36, cy)
          ..close();
        canvas.drawPath(inner, acFill);
        break;

      case ProviderBrandGlyph.twinPillars:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(w * 0.28, h * 0.25, w * 0.15, h * 0.50),
              const Radius.circular(3)),
          fgFill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(w * 0.57, h * 0.25, w * 0.15, h * 0.50),
              const Radius.circular(3)),
          acFill,
        );
        break;

      case ProviderBrandGlyph.risingSun:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, h * 0.68), width: w * 0.44, height: h * 0.44),
          math.pi,
          math.pi,
          true,
          fgFill,
        );
        canvas.drawLine(
          Offset(w * 0.22, h * 0.72),
          Offset(w * 0.78, h * 0.72),
          acStroke,
        );
        break;

      case ProviderBrandGlyph.trustLeaf:
      case ProviderBrandGlyph.leafShield:
        final leaf = Path()
          ..moveTo(w * 0.28, h * 0.72)
          ..quadraticBezierTo(w * 0.24, h * 0.26, w * 0.74, h * 0.24)
          ..quadraticBezierTo(w * 0.72, h * 0.74, w * 0.28, h * 0.72)
          ..close();
        canvas.drawPath(leaf, fgStroke);
        canvas.drawLine(
          Offset(w * 0.32, h * 0.68),
          Offset(w * 0.64, h * 0.36),
          acStroke,
        );
        break;

      case ProviderBrandGlyph.pyramidArch:
        final pyr = Path()
          ..moveTo(cx, h * 0.22)
          ..lineTo(w * 0.78, h * 0.74)
          ..lineTo(w * 0.22, h * 0.74)
          ..close();
        canvas.drawPath(pyr, fgStroke);
        canvas.drawLine(Offset(w * 0.36, h * 0.56), Offset(w * 0.64, h * 0.56), acStroke);
        break;

      case ProviderBrandGlyph.doorArch:
        final arch = Path()
          ..moveTo(w * 0.30, h * 0.76)
          ..lineTo(w * 0.30, h * 0.44)
          ..arcToPoint(Offset(w * 0.70, h * 0.44), radius: Radius.circular(w * 0.20))
          ..lineTo(w * 0.70, h * 0.76);
        canvas.drawPath(arch, fgStroke);
        canvas.drawCircle(Offset(cx, h * 0.46), w * 0.08, acFill);
        break;

      case ProviderBrandGlyph.palmArc:
      case ProviderBrandGlyph.risingArc:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, h * 0.62), width: w * 0.56, height: h * 0.48),
          math.pi * 1.1,
          math.pi * 0.8,
          false,
          acStroke,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, h * 0.74), width: w * 0.40, height: h * 0.34),
          math.pi * 1.1,
          math.pi * 0.8,
          false,
          fgStroke,
        );
        break;

      case ProviderBrandGlyph.crownStripe:
        final crown = Path()
          ..moveTo(w * 0.24, h * 0.66)
          ..lineTo(w * 0.28, h * 0.36)
          ..lineTo(cx, h * 0.50)
          ..lineTo(w * 0.72, h * 0.36)
          ..lineTo(w * 0.76, h * 0.66)
          ..close();
        canvas.drawPath(crown, fgStroke);
        canvas.drawLine(Offset(w * 0.24, h * 0.76), Offset(w * 0.76, h * 0.76), acStroke);
        break;

      case ProviderBrandGlyph.sanlamArc:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy), width: w * 0.54, height: h * 0.54),
          -math.pi * 0.85,
          math.pi * 1.15,
          false,
          fgStroke,
        );
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy), width: w * 0.34, height: h * 0.34),
          math.pi * 0.15,
          math.pi * 1.15,
          false,
          acStroke,
        );
        break;

      case ProviderBrandGlyph.threeAnchors:
        for (final dx in [-0.18, 0.0, 0.18]) {
          canvas.drawLine(
            Offset(cx + w * dx, h * 0.26),
            Offset(cx + w * dx, h * 0.66),
            dx == 0 ? acStroke : fgStroke,
          );
        }
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, h * 0.58), width: w * 0.44, height: h * 0.30),
          0,
          math.pi,
          false,
          fgStroke,
        );
        break;

      case ProviderBrandGlyph.horizonArc:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, h * 0.62), width: w * 0.56, height: h * 0.44),
          math.pi,
          math.pi,
          false,
          fgStroke,
        );
        canvas.drawLine(Offset(w * 0.22, h * 0.66), Offset(w * 0.78, h * 0.66), acStroke);
        break;

      case ProviderBrandGlyph.xenoMark:
        canvas.drawLine(Offset(w * 0.30, h * 0.28), Offset(w * 0.70, h * 0.72), fgStroke);
        canvas.drawLine(Offset(w * 0.70, h * 0.28), Offset(w * 0.30, h * 0.72), acStroke);
        break;

      case ProviderBrandGlyph.craneCrest:
        final wing = Path()
          ..moveTo(w * 0.24, h * 0.64)
          ..quadraticBezierTo(w * 0.42, h * 0.24, w * 0.78, h * 0.30)
          ..quadraticBezierTo(w * 0.56, h * 0.48, w * 0.46, h * 0.74)
          ..close();
        canvas.drawPath(wing, acFill);
        canvas.drawCircle(Offset(w * 0.64, h * 0.32), w * 0.06, fgFill);
        break;

      case ProviderBrandGlyph.sovereignPillar:
        canvas.drawLine(Offset(w * 0.24, h * 0.30), Offset(w * 0.76, h * 0.30), acStroke);
        for (final x in [0.34, 0.50, 0.66]) {
          canvas.drawLine(Offset(w * x, h * 0.38), Offset(w * x, h * 0.68), fgStroke);
        }
        canvas.drawLine(Offset(w * 0.24, h * 0.74), Offset(w * 0.76, h * 0.74), acStroke);
        break;

      case ProviderBrandGlyph.exchangeCandles:
        final path = Path()
          ..moveTo(w * 0.22, h * 0.68)
          ..lineTo(w * 0.42, h * 0.50)
          ..lineTo(w * 0.56, h * 0.58)
          ..lineTo(w * 0.78, h * 0.30);
        canvas.drawPath(path, acStroke);
        canvas.drawCircle(Offset(w * 0.78, h * 0.30), w * 0.065, fgFill);
        break;

      case ProviderBrandGlyph.starCrest:
      case ProviderBrandGlyph.saccoStar:
        final star = Path();
        for (var i = 0; i < 10; i++) {
          final r = i.isEven ? w * 0.28 : w * 0.13;
          final a = -math.pi / 2 + i * math.pi / 5;
          final pt = Offset(cx + math.cos(a) * r, cy + math.sin(a) * r);
          if (i == 0) {
            star.moveTo(pt.dx, pt.dy);
          } else {
            star.lineTo(pt.dx, pt.dy);
          }
        }
        star.close();
        canvas.drawPath(star, acFill);
        canvas.drawCircle(Offset(cx, cy), w * 0.07, fgFill);
        break;

      case ProviderBrandGlyph.prudenceMark:
        canvas.drawCircle(Offset(cx, h * 0.36), w * 0.12, fgFill);
        final arc = Path()
          ..moveTo(w * 0.28, h * 0.74)
          ..quadraticBezierTo(cx, h * 0.46, w * 0.72, h * 0.74);
        canvas.drawPath(arc, fgStroke);
        break;

      case ProviderBrandGlyph.torchFlame:
        final flame = Path()
          ..moveTo(cx, h * 0.20)
          ..quadraticBezierTo(w * 0.68, h * 0.36, cx, h * 0.56)
          ..quadraticBezierTo(w * 0.32, h * 0.36, cx, h * 0.20)
          ..close();
        canvas.drawPath(flame, acFill);
        canvas.drawLine(Offset(cx, h * 0.58), Offset(cx, h * 0.78), fgStroke);
        canvas.drawLine(Offset(w * 0.36, h * 0.60), Offset(w * 0.64, h * 0.60), fgStroke);
        break;

      case ProviderBrandGlyph.coopRing:
      case ProviderBrandGlyph.saccoBadge:
        canvas.drawCircle(Offset(cx - w * 0.10, cy), w * 0.17, fgStroke);
        canvas.drawCircle(Offset(cx + w * 0.10, cy), w * 0.17, acStroke);
        break;

      case ProviderBrandGlyph.crossShield:
        canvas.drawLine(Offset(cx, h * 0.26), Offset(cx, h * 0.74), fgStroke);
        canvas.drawLine(Offset(w * 0.26, cy), Offset(w * 0.74, cy), fgStroke);
        break;

      case ProviderBrandGlyph.geometricG:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(cx, cy), width: w * 0.50, height: h * 0.50),
          -math.pi * 0.25,
          -math.pi * 1.5,
          false,
          fgStroke,
        );
        canvas.drawLine(Offset(cx, cy), Offset(w * 0.74, cy), acStroke);
        break;

      case ProviderBrandGlyph.momoOval:
        canvas.drawOval(
          Rect.fromCenter(center: Offset(cx, cy), width: w * 0.68, height: h * 0.42),
          acStroke,
        );
        canvas.drawCircle(Offset(cx, cy), w * 0.08, acFill);
        break;

      case ProviderBrandGlyph.airtelWave:
        final wave = Path()
          ..moveTo(w * 0.24, h * 0.64)
          ..cubicTo(w * 0.30, h * 0.24, w * 0.72, h * 0.24, w * 0.74, h * 0.56)
          ..cubicTo(w * 0.74, h * 0.72, w * 0.52, h * 0.74, w * 0.46, h * 0.58);
        canvas.drawPath(wave, fgStroke);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _ProviderGlyphPainter old) =>
      old.spec.id != spec.id;
}
