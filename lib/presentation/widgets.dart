import 'package:flutter/material.dart';
import '../core/design.dart';
import '../data/portfolio_store.dart';
import '../domain/models.dart';
import '../domain/social_security.dart';
import 'form_options.dart';
import 'provider_logos.dart';

/// Responsive layout breakpoints used across LonyoGang Heritage screens so
/// compact phones (<360dp), standard phones, foldables, and tablets (>=600dp)
/// all maintain calm visual balance with zero clipping or awkward stretching.
class LGLayout {
  LGLayout._();

  static const double compactMax = 360;
  static const double tabletMin = 600;
  static const double wideMin = 920;

  static double horizontalPadding(double width) {
    if (width < compactMax) return 16;
    if (width < tabletMin) return 20;
    if (width < wideMin) return 28;
    return 32;
  }

  static double maxContentWidth(double width) {
    if (width < tabletMin) return double.infinity;
    if (width < wideMin) return 760;
    return 940;
  }

  static int gridColumns(double width, {int maxColumns = 2}) {
    if (width >= 640 && maxColumns >= 2) return 2;
    return 1;
  }
}

/// Centers page content within a readable maximum width on tablets and wide
/// viewports while applying adaptive horizontal gutters on every screen size.
class ResponsiveContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? maxWidth;
  const ResponsiveContainer({
    super.key,
    required this.child,
    this.padding,
    this.maxWidth,
  });

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final hPad = LGLayout.horizontalPadding(screenWidth);
    final effectiveMax = maxWidth ?? LGLayout.maxContentWidth(screenWidth);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: effectiveMax),
        child: Padding(
          padding: padding ?? EdgeInsets.symmetric(horizontal: hPad),
          child: child,
        ),
      ),
    );
  }
}

/// Responsive multi-column layout safe inside [ListView] and
/// [SingleChildScrollView] (no nested scrollables). Renders 1 column on phones
/// and 2 equal-width columns on tablets/landscape viewports.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final double spacing;
  final double runSpacing;
  final double minColumnWidth;
  final int maxColumns;
  const ResponsiveGrid({
    super.key,
    required this.children,
    this.spacing = 12,
    this.runSpacing = 12,
    this.minColumnWidth = 310,
    this.maxColumns = 2,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final avail = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final cols = (avail / (minColumnWidth + spacing))
            .floor()
            .clamp(1, maxColumns);
        if (cols <= 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i < children.length - 1) SizedBox(height: runSpacing),
              ],
            ],
          );
        }
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          final rowItems = <Widget>[];
          for (var c = 0; c < cols; c++) {
            final idx = i + c;
            if (idx < children.length) {
              rowItems.add(Expanded(child: children[idx]));
            } else {
              rowItems.add(const Expanded(child: SizedBox.shrink()));
            }
            if (c < cols - 1) rowItems.add(SizedBox(width: spacing));
          }
          rows.add(Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rowItems,
          ));
          if (i + cols < children.length) {
            rows.add(SizedBox(height: runSpacing));
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

/// Pairs two form controls side-by-side on standard/wide screens and stacks
/// them vertically on narrow (<350dp) screens so labels never clip.
class ResponsiveFormRow extends StatelessWidget {
  final Widget first;
  final Widget second;
  final double spacing;
  final double stackBelow;
  const ResponsiveFormRow({
    super.key,
    required this.first,
    required this.second,
    this.spacing = 12,
    this.stackBelow = 350,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < stackBelow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, second],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: first),
              SizedBox(width: spacing),
              Expanded(child: second),
            ],
          );
        },
      );
}

/// Architectural vector Granary emblem rendered at crisp native resolution on
/// every DPI without raster aliasing or cartoony clipart.
class GranaryEmblem extends StatelessWidget {
  final double size;
  final bool onDark;
  const GranaryEmblem({super.key, this.size = 32, this.onDark = false});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _GranaryEmblemPainter(onDark: onDark)),
      );
}

class _GranaryEmblemPainter extends CustomPainter {
  final bool onDark;
  const _GranaryEmblemPainter({required this.onDark});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final pad = w * 0.06;
    final uw = w - pad * 2;
    final uh = h - pad * 2;
    double x(double u) => pad + u * uw;
    double y(double v) => pad + v * uh;

    final roofColor = LG.gold;
    final bodyColor = onDark ? LG.onDark : LG.navy;
    final weaveColor = onDark ? LG.navy : LG.white;

    // 1. Symmetrical apex diamond finial
    final crown = Path()
      ..moveTo(x(0.50), y(0.04))
      ..lineTo(x(0.56), y(0.135))
      ..lineTo(x(0.50), y(0.185))
      ..lineTo(x(0.44), y(0.135))
      ..close();
    canvas.drawPath(crown, Paint()..color = roofColor);

    // 2. Architectural conical roof silhouette
    final roof = Path()
      ..moveTo(x(0.50), y(0.195))
      ..lineTo(x(0.92), y(0.465))
      ..lineTo(x(0.84), y(0.495))
      ..lineTo(x(0.16), y(0.495))
      ..lineTo(x(0.08), y(0.465))
      ..close();
    canvas.drawPath(roof, Paint()..color = roofColor);

    // Inner recessed roof chevron
    final chevron = Path()
      ..moveTo(x(0.24), y(0.435))
      ..lineTo(x(0.50), y(0.275))
      ..lineTo(x(0.76), y(0.435));
    canvas.drawPath(
      chevron,
      Paint()
        ..color = weaveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = (w * 0.032).clamp(1.0, 2.5)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.miter,
    );

    // 3. Tapered storage vault chamber
    final body = Path()
      ..moveTo(x(0.21), y(0.53))
      ..lineTo(x(0.79), y(0.53))
      ..lineTo(x(0.745), y(0.815))
      ..lineTo(x(0.255), y(0.815))
      ..close();
    canvas.drawPath(body, Paint()..color = bodyColor);

    // 3 horizontal architectural weave bands
    final weavePaint = Paint()
      ..color = weaveColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = (w * 0.034).clamp(1.1, 2.8)
      ..strokeCap = StrokeCap.round;
    for (final band in const [(0.61, 0.27), (0.685, 0.285), (0.76, 0.30)]) {
      canvas.drawLine(
        Offset(x(band.$2), y(band.$1)),
        Offset(x(1 - band.$2), y(band.$1)),
        weavePaint,
      );
    }

    // 4. Twin foundation stilts + grounded plinth bar
    final pillarW = uw * 0.095;
    final pillarRadius = Radius.circular(pillarW * 0.28);
    final pillarPaint = Paint()..color = bodyColor;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x(0.32), y(0.835), pillarW, y(0.92) - y(0.835)),
        pillarRadius,
      ),
      pillarPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x(0.68) - pillarW, y(0.835), pillarW, y(0.92) - y(0.835)),
        pillarRadius,
      ),
      pillarPaint,
    );

    final baseH = (uh * 0.042).clamp(1.4, 3.2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x(0.18), y(0.935), x(0.82) - x(0.18), baseH),
        Radius.circular(baseH / 2),
      ),
      Paint()..color = roofColor,
    );
  }

  @override
  bool shouldRepaint(covariant _GranaryEmblemPainter old) =>
      old.onDark != onDark;
}

/// Standardized LonyoGang Heritage wordmark + crisp vector granary emblem.
/// The `HERITAGE` subtitle is aligned cleanly beneath `GANG` with explicit
/// Manrope/Inter typography across compact, standard, and hero placements.
class BrandMark extends StatelessWidget {
  final double height;
  final bool onDark;
  const BrandMark({super.key, this.height = 34, this.onDark = false});
  const BrandMark.compact({super.key, this.onDark = false}) : height = 26;
  const BrandMark.standard({super.key, this.onDark = false}) : height = 34;
  const BrandMark.hero({super.key, this.onDark = false}) : height = 44;

  @override
  Widget build(BuildContext context) {
    final wordSize = (height * 0.48).clamp(13.0, 24.0);
    final subSize = (height * 0.22).clamp(7.5, 11.0);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GranaryEmblem(size: height, onDark: onDark),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            RichText(
              text: TextSpan(
                children: [
                  TextSpan(
                    text: 'LONYO',
                    style: TextStyle(color: onDark ? LG.onDark : LG.navy),
                  ),
                  const TextSpan(text: 'GANG', style: TextStyle(color: LG.gold)),
                ],
                style: TextStyle(
                  fontSize: wordSize,
                  fontFamily: LG.displayFont,
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'HERITAGE',
              style: TextStyle(
                fontFamily: LG.uiFont,
                fontSize: subSize,
                color: onDark ? LG.onDarkMuted : LG.muted,
                fontWeight: FontWeight.w600,
                height: 1.0,
                letterSpacing: 1.5,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Subtle inline info trigger that keeps screens clean and free of verbose
/// explanatory paragraphs. Tapping opens a concise institutional bottom sheet
/// with the contextual guidance or disclosure.
class InfoHint extends StatelessWidget {
  final String message;
  final String? title;
  final Color color;
  final double size;
  const InfoHint({
    super.key,
    required this.message,
    this.title,
    this.color = LG.muted,
    this.size = 16,
  });

  void _open(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: LG.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null && title!.isNotEmpty) ...[
                Text(title!, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
              ],
              Text(
                message,
                style: const TextStyle(
                    color: LG.muted, fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: title != null ? 'Info about $title' : 'More information',
        child: Tooltip(
          message: message,
          child: InkWell(
            onTap: () => _open(context),
            borderRadius: BorderRadius.zero,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(Icons.info_outline_rounded, size: size, color: color),
            ),
          ),
        ),
      );
}

class PageHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? hint;
  final bool showSubtitleInline;
  final Widget? trailing;
  const PageHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.hint,
    this.showSubtitleInline = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveHint = hint ?? (!showSubtitleInline ? subtitle : null);
    final inlineSub = showSubtitleInline ? subtitle : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(title,
                          style: Theme.of(context).textTheme.headlineMedium),
                    ),
                    if (effectiveHint != null && effectiveHint.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      InfoHint(title: title, message: effectiveHint),
                    ],
                  ],
                ),
                if (inlineSub != null && inlineSub.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(inlineSub,
                      style: const TextStyle(
                          color: LG.muted, fontSize: 13.5, height: 1.4)),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class SoftCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  final VoidCallback? onTap;
  final bool bordered;
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color = LG.white,
    this.onTap,
    this.bordered = false,
  });
  @override
  Widget build(BuildContext context) {
    final isDark = color == LG.navy || color == LG.navyDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.zero,
        border: bordered && !isDark
            ? Border.all(color: LG.line, width: 0.9)
            : null,
        boxShadow: isDark ? null : LG.cardShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Branded tonal rounded-square icon badge used across asset rows, SACCO
/// holdings, sub-accounts, and navigation actions for a calm private-banking
/// visual rhythm.
class LGIconBadge extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color background;
  final double size;
  final double iconSize;
  const LGIconBadge({
    super.key,
    required this.icon,
    this.iconColor = LG.navy,
    this.background = LG.canvas,
    this.size = 40,
    this.iconSize = 20,
  });

  factory LGIconBadge.forAsset(WealthAsset asset, {double size = 42}) {
    if (asset.isChildAccount && asset.isSubAccount) {
      return LGIconBadge(
        icon: Icons.child_care_rounded,
        iconColor: asset.isDueForGraduation() ? LG.goldDeep : LG.navy,
        background: LG.canvas,
        size: size,
      );
    }
    if (asset.isSubAccount) {
      return LGIconBadge(
        icon: Icons.account_tree_outlined,
        iconColor: LG.goldDeep,
        background: LG.canvas,
        size: size,
      );
    }
    return switch (asset.kind) {
      AssetKind.investment => LGIconBadge(
          icon: Icons.stacked_line_chart_rounded,
          iconColor: LG.navy,
          background: LG.canvas,
          size: size,
        ),
      AssetKind.property => LGIconBadge(
          icon: Icons.home_work_outlined,
          iconColor: LG.goldDeep,
          background: LG.canvas,
          size: size,
        ),
      AssetKind.savings => LGIconBadge(
          icon: Icons.savings_outlined,
          iconColor: LG.navy,
          background: LG.canvas,
          size: size,
        ),
      AssetKind.socialSecurity => LGIconBadge(
          icon: Icons.verified_user_outlined,
          iconColor: LG.navy,
          background: LG.canvas,
          size: size,
        ),
      AssetKind.other => LGIconBadge(
          icon: Icons.inventory_2_outlined,
          iconColor: LG.muted,
          background: LG.canvas,
          size: size,
        ),
    };
  }

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.zero,
          border: Border.all(color: LG.line, width: 0.8),
        ),
        child: Icon(icon, color: iconColor, size: iconSize),
      );
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget? action;
  const SectionTitle(this.title, {super.key, this.hint, this.action});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 8),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontFamily: LG.displayFont,
                        color: LG.navy,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.15,
                      ),
                    ),
                  ),
                  if (hint != null && hint!.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    InfoHint(title: title, message: hint!, size: 15),
                  ],
                ],
              ),
            ),
            if (action != null) ...[
              const SizedBox(width: 8),
              action!,
            ],
          ],
        ),
      );
}

class InfoLabel extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final String? hint;
  const InfoLabel({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.hint,
  });
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(label,
                        style: const TextStyle(
                            color: LG.muted, fontSize: 13.5, height: 1.3)),
                  ),
                  if (hint != null && hint!.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    InfoHint(title: label, message: hint!, size: 14),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  value,
                  style: TextStyle(
                    color: valueColor ?? LG.navy,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    fontFeatures: LG.tabular,
                  ),
                  textAlign: TextAlign.end,
                ),
              ),
            ),
          ],
        ),
      );
}

/// Soft tonal filter pill — borderless mist fill when unselected, deep brand
/// navy when selected for a calm modern interface.
class LGFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const LGFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.zero,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? LG.navy : LG.surfaceSubtle,
              borderRadius: BorderRadius.zero,
            ),
            child: Center(
              widthFactor: 1.0,
              heightFactor: 1.0,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: selected ? LG.white : LG.navy,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Minimal monochrome outline label — crisp white/transparent surface with
/// hairline border and zero pastel color-filled AI chip backgrounds.
class Pill extends StatelessWidget {
  final String label;
  final Color color;
  final Color? textColor;
  const Pill(
    this.label, {
    super.key,
    this.color = LG.white,
    this.textColor,
  });
  @override
  Widget build(BuildContext context) {
    final isOnDark = color != LG.white &&
        color != LG.canvas &&
        color != LG.surfaceSubtle &&
        color != Colors.transparent &&
        color.a < 0.5;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isOnDark ? color : LG.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(
          color: isOnDark ? LG.white.withValues(alpha: 0.25) : LG.line,
          width: 0.9,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor ?? LG.navy,
          fontWeight: FontWeight.w600,
          fontSize: 11,
        ),
      ),
    );
  }
}

IconData assetIcon(AssetKind kind) => switch (kind) {
      AssetKind.investment => Icons.stacked_line_chart_rounded,
      AssetKind.property => Icons.home_outlined,
      AssetKind.savings => Icons.savings_outlined,
      AssetKind.socialSecurity => Icons.verified_user_outlined,
      AssetKind.other => Icons.inventory_2_outlined,
    };
Color assetIconColor(AssetKind kind) => switch (kind) {
      AssetKind.investment => LG.navy,
      AssetKind.property => LG.goldDeep,
      AssetKind.savings => LG.sage,
      AssetKind.socialSecurity => LG.navy,
      AssetKind.other => LG.muted,
    };
String assetTitle(AssetKind kind) => switch (kind) {
      AssetKind.investment => 'Investments',
      AssetKind.property => 'Properties',
      AssetKind.savings => 'Savings',
      AssetKind.socialSecurity => 'Social security',
      AssetKind.other => 'Other assets',
    };

class AssetTile extends StatelessWidget {
  final WealthAsset asset;
  final VoidCallback onTap;
  final PortfolioStore? store;
  final int subAccountCount;
  final String? parentName;
  const AssetTile({
    super.key,
    required this.asset,
    required this.onTap,
    this.store,
    this.subAccountCount = 0,
    this.parentName,
  });

  bool get _isStale => DateTime.now().difference(asset.valuedAt).inDays > 365;

  /// Displays the holding's Portfolio / Account Number (or property title /
  /// instrument reference) in place of valuation dates.
  String get _portfolioRefLabel {
    final acct = asset.accountNumber.trim();
    if (acct.isNotEmpty) {
      if (asset.kind == AssetKind.socialSecurity) {
        final isNssf = asset.institution.toLowerCase().contains('nssf') ||
            asset.socialSecurityScheme.startsWith('nssf');
        return isNssf ? 'NSSF # $acct' : 'Member # $acct';
      }
      return 'Portfolio # $acct';
    }
    final primary = asset.primaryIdentifier;
    if (primary.isNotEmpty) {
      return switch (asset.kind) {
        AssetKind.property => 'Title # $primary',
        AssetKind.socialSecurity => 'Member # $primary',
        AssetKind.other => 'Ref # $primary',
        _ => 'Portfolio # $primary',
      };
    }
    if (asset.accountLabel.trim().isNotEmpty) return asset.accountLabel.trim();
    if (asset.institution.trim().isNotEmpty) return asset.institution.trim();
    return asset.category.isNotEmpty ? asset.category : assetTitle(asset.kind);
  }

  /// Concise provider / hierarchy line shown underneath the portfolio number
  /// only when it adds new information not already in [_portfolioRefLabel].
  String get _providerLine {
    final parts = <String>[];
    final refLower = _portfolioRefLabel.toLowerCase();
    if (asset.institution.trim().isNotEmpty &&
        !refLower.contains(asset.institution.trim().toLowerCase())) {
      parts.add(asset.institution.trim());
    }
    if (asset.accountDisplayTag.isNotEmpty &&
        !refLower.contains(asset.accountDisplayTag.toLowerCase())) {
      parts.add(asset.accountDisplayTag);
    } else if (parentName != null && parentName!.isNotEmpty) {
      parts.add('Under $parentName');
    }
    if (parts.isEmpty) {
      final cat =
          asset.category.isNotEmpty ? asset.category : assetTitle(asset.kind);
      if (!refLower.contains(cat.toLowerCase())) {
        parts.add(cat);
      }
    }
    return parts.join(' · ');
  }

  String get _semanticLabel {
    final parts = <String>[
      asset.name,
      _portfolioRefLabel,
      if (asset.institution.isNotEmpty) asset.institution,
      assetTitle(asset.kind),
      'Attributable value ${LG.money(asset.attributableUgx)}',
      if (asset.ownershipBps < 10000)
        '${(asset.ownershipBps / 100).toStringAsFixed(0)} percent ownership',
      if (_isStale) 'Valuation is stale',
    ];
    return parts.join('. ');
  }

  bool get _hasInterest =>
      asset.interestFrequency != InterestFrequency.none &&
      asset.interestRateBps > 0;

  String get _interestLabel {
    if (!_hasInterest) return '';
    final rate = (asset.interestRateBps / 100).toStringAsFixed(2);
    if (asset.interestRateIsAnnual) {
      return '$rate% p.a.';
    }
    final freq = switch (asset.interestFrequency) {
      InterestFrequency.daily => '/day',
      InterestFrequency.weekly => '/week',
      InterestFrequency.monthly => '/mo',
      InterestFrequency.quarterly => '/qtr',
      InterestFrequency.semiAnnual => '/half',
      InterestFrequency.annual => '/yr',
      InterestFrequency.none => '',
    };
    return '$rate%$freq';
  }

  @override
  Widget build(BuildContext context) {
    final childAge = asset.holderAgeYears();
    final providerLine = _providerLine;
    final ssAccess = asset.kind == AssetKind.socialSecurity
        ? evaluateSocialSecurityAccess(asset)
        : null;
    final metaEntries = <(String, Color)>[
      if (ssAccess != null) ...[
        (
          'Available ${LG.moneyIn(ssAccess.availableUgx, asset.currency, true)}',
          ssAccess.availableUgx > 0 ? LG.positive : LG.muted,
        ),
        (
          'Restricted ${LG.moneyIn(ssAccess.restrictedUgx, asset.currency, true)}',
          ssAccess.restrictedUgx > 0 ? LG.goldDeep : LG.muted,
        ),
      ],
      if (asset.isDueForGraduation())
        ('Graduate', LG.goldDeep)
      else if (asset.isChildAccount && childAge != null)
        ('Child · Age $childAge/${asset.effectiveGraduationAge}', LG.goldDeep),
      if (subAccountCount > 0)
        (
          '$subAccountCount ${subAccountCount == 1 ? 'sub-account' : 'sub-accounts'}',
          LG.navy,
        ),
      if (asset.hasSaccoBreakdown)
        (
          (asset.retainedInterestUgx ?? 0) > 0
              ? 'Savings + Shares + Interest'
              : 'Savings + Shares',
          LG.navy,
        ),
      if (_hasInterest)
        (
          asset.rateDeclaredByBoard
              ? (asset.kind == AssetKind.socialSecurity
                  ? 'Declared $_interestLabel'
                  : 'Board $_interestLabel')
              : _interestLabel,
          LG.goldDeep,
        ),
      if (_isStale) ('Stale', LG.negative),
    ];

    return Semantics(
      container: true,
      button: true,
      label: _semanticLabel,
      child: SoftCard(
        onTap: onTap,
        bordered: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isVeryNarrow = constraints.maxWidth < 290;
            final valueBlock = Column(
              crossAxisAlignment: isVeryNarrow
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                Text(
                  LG.moneyIn(asset.attributableUgx, asset.currency, true),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                    letterSpacing: -0.25,
                    color: LG.navy,
                    fontFeatures: LG.tabular,
                  ),
                ),
                if (ssAccess != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    ssAccess.isFullyAccessible
                        ? 'Fully accessible'
                        : (ssAccess.isPartiallyAccessible
                            ? '${(ssAccess.availableRatio * 100).round()}% accessible'
                            : 'Restricted access'),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: ssAccess.isFullyAccessible
                          ? LG.positive
                          : (ssAccess.isPartiallyAccessible
                              ? LG.goldDeep
                              : LG.negative),
                      fontWeight: FontWeight.w600,
                      fontFeatures: LG.tabular,
                    ),
                  ),
                ] else if (asset.projectedAnnualIncomeUgx > 0) ...[
                  const SizedBox(height: 2),
                  Text(
                    '+${LG.moneyIn(asset.projectedAnnualIncomeUgx, asset.currency, true)}/yr',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: LG.goldDeep,
                      fontWeight: FontWeight.w600,
                      fontFeatures: LG.tabular,
                    ),
                  ),
                ] else if (asset.ownershipBps < 10000) ...[
                  const SizedBox(height: 2),
                  Text(
                    '${(asset.ownershipBps / 100).toStringAsFixed(0)}% share',
                    style: const TextStyle(fontSize: 11.5, color: LG.muted),
                  ),
                ],
              ],
            );

            final portfolioInfo = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _portfolioRefLabel,
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: LG.goldDeep,
                    fontFeatures: LG.tabular,
                    height: 1.3,
                  ),
                ),
                if (providerLine.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    providerLine,
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 12,
                      color: LG.muted,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Balanced 2-column executive holding row: Logo left, full title + aligned ledger right
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: ProviderLogoAvatar(
                        asset: asset,
                        store: store,
                        size: 42,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  asset.name,
                                  softWrap: true,
                                  style: const TextStyle(
                                    fontFamily: LG.displayFont,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.15,
                                    height: 1.26,
                                    color: LG.navy,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Padding(
                                padding: EdgeInsets.only(top: 1),
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: LG.subtle,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          if (isVeryNarrow) ...[
                            portfolioInfo,
                            const SizedBox(height: 6),
                            valueBlock,
                          ] else
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(child: portfolioInfo),
                                const SizedBox(width: 12),
                                valueBlock,
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (metaEntries.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(height: 1, color: LG.line),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (var i = 0; i < metaEntries.length; i++) ...[
                        Text(
                          metaEntries[i].$1,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: metaEntries[i].$2,
                            fontFeatures: LG.tabular,
                          ),
                        ),
                        if (i < metaEntries.length - 1)
                          const Text(
                            '·',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: LG.subtle,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class WealthBreakdown extends StatelessWidget {
  final Map<String, int> values;
  const WealthBreakdown({super.key, required this.values});
  @override
  Widget build(BuildContext context) {
    final colors = LG.chartPalette;
    final total = values.values.fold<int>(0, (a, b) => a + b);
    return Column(children: [
      ClipRRect(
        borderRadius: BorderRadius.zero,
        child: Row(children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              flex: total == 0
                  ? 1
                  : ((values.values.elementAt(i) / total * 1000)
                      .round()
                      .clamp(1, 1000)
                      .toInt()),
              child: Container(height: 6, color: colors[i % colors.length]),
            ),
        ]),
      ),
      const SizedBox(height: 14),
      for (var i = 0; i < values.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: colors[i % colors.length],
                borderRadius: BorderRadius.zero,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(values.keys.elementAt(i),
                  style: const TextStyle(color: LG.muted, fontSize: 13)),
            ),
            Text(
              LG.money(values.values.elementAt(i), compact: true),
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                fontFeatures: LG.tabular,
              ),
            ),
          ]),
        ),
    ]);
  }
}

class EmptySection extends StatelessWidget {
  final String title;
  final String detail;
  final IconData icon;
  final VoidCallback? onAdd;
  const EmptySection({
    super.key,
    required this.title,
    required this.detail,
    this.icon = Icons.layers_outlined,
    this.onAdd,
  });
  @override
  Widget build(BuildContext context) => SoftCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(children: [
            Icon(icon, size: 26, color: LG.muted),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(title,
                      style: Theme.of(context).textTheme.titleSmall,
                      textAlign: TextAlign.center),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  InfoHint(title: title, message: detail, size: 15),
                ],
              ],
            ),
            if (onAdd != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add entry'),
              ),
            ],
          ]),
        ),
      );
}

class FormFieldBlock extends StatelessWidget {
  final String title;
  final Widget child;
  final String? help;
  final bool required;
  const FormFieldBlock({
    super.key,
    required this.title,
    required this.child,
    this.help,
    this.required = false,
  });
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          color: LG.navy)),
                ),
                if (required) ...[
                  const SizedBox(width: 4),
                  const Text('*',
                      style: TextStyle(
                          color: LG.negative,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700)),
                ],
                if (help != null && help!.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  InfoHint(title: title, message: help!, size: 15),
                ],
              ],
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      );
}

/// Option descriptor for [LGSelectField]. Supports optional subtitle and
/// leading icon/logo (for example [ProviderBrandIcon] in institution pickers).
class LGSelectOption<T> {
  final T value;
  final String label;
  final String? subtitle;
  final Widget? leading;
  const LGSelectOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.leading,
  });
}

/// Modern Material 3 searchable bottom-sheet selector that replaces cramped
/// native dropdown overlays and integrates cleanly with [Form] validation.
class LGSelectField<T> extends StatelessWidget {
  final T? value;
  final List<LGSelectOption<T>> options;
  final ValueChanged<T?> onChanged;
  final String sheetTitle;
  final String hint;
  final String? Function(T?)? validator;
  final bool? searchable;
  final bool allowClear;
  final String clearLabel;

  const LGSelectField({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.sheetTitle,
    this.hint = 'Select an option',
    this.validator,
    this.searchable,
    this.allowClear = false,
    this.clearLabel = 'None / Clear selection',
  });

  Future<void> _openPicker(
    BuildContext context,
    FormFieldState<T> state,
  ) async {
    final enableSearch = searchable ?? options.length >= 8;
    final picked = await showModalBottomSheet<({bool cleared, T? value})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: LG.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
      ),
      builder: (ctx) => _SelectSheet<T>(
        title: sheetTitle,
        options: options,
        currentValue: state.value,
        searchable: enableSearch,
        allowClear: allowClear,
        clearLabel: clearLabel,
      ),
    );
    if (picked == null) return;
    if (picked.cleared) {
      state.didChange(null);
      onChanged(null);
    } else {
      state.didChange(picked.value);
      onChanged(picked.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected =
        options.where((o) => o.value == value).firstOrNull;
    return FormField<T>(
      key: ValueKey('lg-select-$sheetTitle-$value'),
      initialValue: value,
      validator: validator,
      builder: (state) {
        final hasError = state.hasError;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => _openPicker(context, state),
              borderRadius: BorderRadius.zero,
              child: InputDecorator(
                isEmpty: selected == null,
                decoration: InputDecoration(
                  errorText: state.errorText,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  suffixIcon: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: hasError ? LG.negative : LG.muted,
                  ),
                ),
                child: selected == null
                    ? Text(
                        hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: LG.muted,
                          fontSize: 14.5,
                        ),
                      )
                    : Row(
                        children: [
                          if (selected.leading != null) ...[
                            selected.leading!,
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Text(
                              selected.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: LG.navy,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SelectSheet<T> extends StatefulWidget {
  final String title;
  final List<LGSelectOption<T>> options;
  final T? currentValue;
  final bool searchable;
  final bool allowClear;
  final String clearLabel;

  const _SelectSheet({
    required this.title,
    required this.options,
    required this.currentValue,
    required this.searchable,
    required this.allowClear,
    required this.clearLabel,
  });

  @override
  State<_SelectSheet<T>> createState() => _SelectSheetState<T>();
}

class _SelectSheetState<T> extends State<_SelectSheet<T>> {
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.options
        : widget.options
            .where((o) =>
                o.label.toLowerCase().contains(q) ||
                (o.subtitle?.toLowerCase().contains(q) ?? false))
            .toList();
    final maxH = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                child: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (widget.searchable)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search ${widget.title.toLowerCase()}…',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                      isDense: true,
                    ),
                  ),
                ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  children: [
                    if (widget.allowClear && q.isEmpty)
                      ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                        title: Text(
                          widget.clearLabel,
                          style: const TextStyle(
                            color: LG.muted,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        trailing: widget.currentValue == null
                            ? const Icon(Icons.check_rounded,
                                color: LG.navy, size: 20)
                            : null,
                        onTap: () => Navigator.pop(
                            context, (cleared: true, value: null)),
                      ),
                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'No matching options',
                            style: TextStyle(color: LG.muted, fontSize: 13.5),
                          ),
                        ),
                      )
                    else
                      for (final opt in filtered)
                        ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.zero,
                          ),
                          selected: opt.value == widget.currentValue,
                          selectedTileColor: LG.canvas,
                          leading: opt.leading,
                          title: Text(
                            opt.label,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: opt.value == widget.currentValue
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: LG.navy,
                            ),
                          ),
                          subtitle: opt.subtitle != null &&
                                  opt.subtitle!.isNotEmpty
                              ? Text(
                                  opt.subtitle!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: LG.muted,
                                  ),
                                )
                              : null,
                          trailing: opt.value == widget.currentValue
                              ? const Icon(Icons.check_rounded,
                                  color: LG.navy, size: 20)
                              : null,
                          onTap: () => Navigator.pop(
                              context, (cleared: false, value: opt.value)),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// String select field with built-in `"Other…"` option and validated inline
/// custom text input. Eliminates hand-rolled sentinel boilerplate across forms.
class LGSelectWithOtherField extends StatelessWidget {
  final String title;
  final String? help;
  final bool required;
  final String selectedValue;
  final List<LGSelectOption<String>> options;
  final TextEditingController customController;
  final ValueChanged<String> onSelectedChanged;
  final ValueChanged<String>? onCustomChanged;
  final String hint;
  final String otherLabel;
  final String customTitle;
  final String customHint;
  final String? Function(String?)? customValidator;
  final bool? searchable;
  final bool allowClear;
  final TextCapitalization customCapitalization;

  const LGSelectWithOtherField({
    super.key,
    required this.title,
    this.help,
    this.required = false,
    required this.selectedValue,
    required this.options,
    required this.customController,
    required this.onSelectedChanged,
    this.onCustomChanged,
    this.hint = 'Select an option',
    this.otherLabel = 'Other…',
    this.customTitle = 'Specify other',
    this.customHint = 'Enter custom value',
    this.customValidator,
    this.searchable,
    this.allowClear = false,
    this.customCapitalization = TextCapitalization.sentences,
  });

  @override
  Widget build(BuildContext context) {
    final allOptions = <LGSelectOption<String>>[
      ...options,
      LGSelectOption<String>(
        value: kOtherOptionValue,
        label: otherLabel,
        leading: const Icon(Icons.edit_outlined, size: 18, color: LG.muted),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FormFieldBlock(
          title: title,
          help: help,
          required: required,
          child: LGSelectField<String>(
            value: selectedValue.isEmpty ? null : selectedValue,
            options: allOptions,
            sheetTitle: title,
            hint: hint,
            searchable: searchable,
            allowClear: allowClear && !required,
            onChanged: (v) => onSelectedChanged(v ?? ''),
            validator: required
                ? (v) => v == null || v.isEmpty ? 'Select $title' : null
                : null,
          ),
        ),
        if (selectedValue == kOtherOptionValue)
          FormFieldBlock(
            title: customTitle,
            required: required,
            child: TextFormField(
              controller: customController,
              textCapitalization: customCapitalization,
              onChanged: onCustomChanged,
              decoration: InputDecoration(hintText: customHint),
              validator: customValidator ??
                  (v) => v == null || v.trim().isEmpty
                      ? 'Please specify'
                      : null,
            ),
          ),
      ],
    );
  }
}

/// Calm expandable section container for optional/advanced form groups so core
/// fields remain fast and uncluttered while full institutional attributes stay
/// one tap away.
class LGCollapsibleSection extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData icon;
  final bool initiallyExpanded;
  final List<Widget> children;

  const LGCollapsibleSection({
    super.key,
    required this.title,
    this.subtitle,
    this.icon = Icons.tune_rounded,
    this.initiallyExpanded = false,
    required this.children,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SoftCard(
          padding: EdgeInsets.zero,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: initiallyExpanded,
              tilePadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              leading: LGIconBadge(
                icon: icon,
                size: 36,
                iconSize: 18,
              ),
              title: Text(
                title,
                style: const TextStyle(
                  fontFamily: LG.displayFont,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: LG.navy,
                ),
              ),
              subtitle: subtitle != null && subtitle!.isNotEmpty
                  ? Text(
                      subtitle!,
                      style: const TextStyle(color: LG.muted, fontSize: 12),
                    )
                  : null,
              children: children,
            ),
          ),
        ),
      );
}

class PrivacyBanner extends StatelessWidget {
  const PrivacyBanner({super.key});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: LG.white,
          border: Border.all(color: LG.line, width: 1),
          borderRadius: BorderRadius.zero,
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.shield_outlined, color: LG.navy, size: 15),
            SizedBox(width: 6),
            Text(
              'AES-GCM local encryption',
              style: TextStyle(
                  fontSize: 12, color: LG.navy, fontWeight: FontWeight.w600),
            ),
            SizedBox(width: 4),
            InfoHint(
              title: 'Data & privacy',
              message:
                  'Optional AES-GCM encryption protects data on this device. Export a JSON backup regularly or sign in for end-to-end encrypted sync.',
              size: 14,
            ),
          ],
        ),
      );
}
