import 'package:flutter/material.dart';
import '../core/design.dart';
import '../domain/models.dart';

class BrandMark extends StatelessWidget {
  final double height;
  const BrandMark({super.key,this.height=38});
  @override Widget build(BuildContext context)=>Row(mainAxisSize:MainAxisSize.min,children:[
    Image.asset('assets/brand/theme1-granary.png',height:height,width:height,fit:BoxFit.contain,
      errorBuilder:(_,__,___)=>Icon(Icons.home_work_outlined,color:LG.gold,size:height)),
    const SizedBox(width:8),Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
      RichText(text:TextSpan(children:[const TextSpan(text:'LONYO',style:TextStyle(color:LG.navy)),
        const TextSpan(text:'GANG',style:TextStyle(color:LG.gold))],
        style:TextStyle(fontSize:height*.46,fontFamily:'Roboto',fontWeight:FontWeight.w900,letterSpacing:-1.1))),
      Align(alignment:Alignment.centerRight,child:Text('H E R I T A G E',
        style:TextStyle(fontSize:height*.17,color:LG.navy,fontWeight:FontWeight.w800,letterSpacing:1.1))),
    ]),
  ]);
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
            borderRadius: BorderRadius.circular(16),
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
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color = LG.white,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final isDark = color == LG.navy || color == LG.navyDark;
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LG.r),
        side: isDark
            ? BorderSide.none
            : const BorderSide(color: LG.line, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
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
            Flexible(
              child: Text(
                title,
                style: const TextStyle(
                  color: LG.navy,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                ),
              ),
            ),
            if (hint != null && hint!.isNotEmpty) ...[
              const SizedBox(width: 4),
              InfoHint(title: title, message: hint!, size: 15),
            ],
            const Spacer(),
            if (action != null) action!,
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
          ],
        ),
      );
}

/// Institutional monochrome filter segment — crisp hairline border, sharp
/// 8px radius, no pastel fills or rounded pill gimmicks.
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
          borderRadius: BorderRadius.circular(8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? LG.navy : LG.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: selected ? LG.navy : LG.line, width: 1),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? LG.white : LG.navy,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
}

/// Restrained monochrome hairline label — never a colored pill.
class Pill extends StatelessWidget {
  final String label;
  final Color color;
  const Pill(this.label, {super.key, this.color = Colors.transparent});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: LG.white,
          border: Border.all(color: LG.line, width: 1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: LG.muted,
            fontWeight: FontWeight.w600,
            fontSize: 11,
          ),
        ),
      );
}

IconData assetIcon(AssetKind kind) => switch (kind) {
      AssetKind.investment => Icons.stacked_line_chart_rounded,
      AssetKind.property => Icons.home_outlined,
      AssetKind.savings => Icons.savings_outlined,
      AssetKind.other => Icons.inventory_2_outlined,
    };
String assetTitle(AssetKind kind) => switch (kind) {
      AssetKind.investment => 'Investments',
      AssetKind.property => 'Properties',
      AssetKind.savings => 'Savings',
      AssetKind.other => 'Other assets',
    };

class AssetTile extends StatelessWidget {
  final WealthAsset asset;
  final VoidCallback onTap;
  const AssetTile({super.key, required this.asset, required this.onTap});
  bool get _isStale => DateTime.now().difference(asset.valuedAt).inDays > 365;
  String get _semanticLabel {
    final parts = <String>[
      asset.name,
      assetTitle(asset.kind),
      'Attributable value ${LG.money(asset.attributableUgx)}',
      'Valued ${LG.date(asset.valuedAt)}',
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
    final meta = <String>[
      asset.category.isNotEmpty ? asset.category : assetTitle(asset.kind),
      LG.date(asset.valuedAt),
      if (_hasInterest) _interestLabel,
    ].join(' · ');
    return Semantics(
      container: true,
      button: true,
      label: _semanticLabel,
      child: SoftCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(children: [
          Icon(assetIcon(asset.kind), color: LG.navy, size: 20),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(
                      asset.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                  if (_isStale) ...[
                    const SizedBox(width: 8),
                    const Text(
                      'Stale',
                      style: TextStyle(
                        color: LG.negative,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ]),
                const SizedBox(height: 3),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: LG.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              LG.money(asset.attributableUgx, compact: true),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                letterSpacing: -0.2,
                fontFeatures: LG.tabular,
              ),
            ),
            if (asset.ownershipBps < 10000)
              Text(
                '${(asset.ownershipBps / 100).toStringAsFixed(0)}% share',
                style: const TextStyle(fontSize: 11, color: LG.muted),
              ),
          ]),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right_rounded, size: 18, color: LG.muted),
        ]),
      ),
    );
  }
}

class WealthBreakdown extends StatelessWidget {
  final Map<String, int> values;
  const WealthBreakdown({super.key, required this.values});
  @override
  Widget build(BuildContext context) {
    final colors = [
      LG.navy,
      LG.sage,
      LG.gold,
      const Color(0xFF9AA8AE),
    ];
    final total = values.values.fold<int>(0, (a, b) => a + b);
    return Column(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(3),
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
                borderRadius: BorderRadius.circular(2),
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

class PrivacyBanner extends StatelessWidget {
  const PrivacyBanner({super.key});
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.shield_outlined, color: LG.muted, size: 15),
            SizedBox(width: 6),
            Text(
              'AES-GCM local encryption',
              style: TextStyle(
                  fontSize: 12, color: LG.muted, fontWeight: FontWeight.w500),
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
