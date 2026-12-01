import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';

/// Fixed-height Google AdMob banner slot rendered directly beneath the app logo.
///
/// Reserves a constant 52px height on mobile runtimes (and when
/// [reserveSlotOverride] is true in tests) so the surrounding layout never shifts
/// when the ad loads or fails while offline.
class TopAdBanner extends StatefulWidget {
  final bool? reserveSlotOverride;

  const TopAdBanner({
    super.key,
    this.reserveSlotOverride,
  });

  @override
  State<TopAdBanner> createState() => _TopAdBannerState();
}

class _TopAdBannerState extends State<TopAdBanner> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;

  bool get _isNativeMobileAdsRuntime =>
      !kIsWeb &&
      (Platform.isAndroid || Platform.isIOS) &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  bool get _shouldRenderSlot =>
      widget.reserveSlotOverride ?? _isNativeMobileAdsRuntime;

  @override
  void initState() {
    super.initState();
    if (_isNativeMobileAdsRuntime) {
      _loadBanner();
    }
  }

  void _loadBanner() {
    final ad = BannerAd(
      adUnitId: AppConstants.admobBannerUnitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() => _isLoaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isLoaded = false;
            });
          } else {
            _bannerAd = null;
          }
        },
      ),
    );
    _bannerAd = ad;
    ad.load();
  }

  @override
  void dispose() {
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldRenderSlot) {
      return const SizedBox.shrink();
    }

    return Container(
      height: 52,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppTheme.washiSubtle.withValues(alpha: 0.65),
        border: const Border(
          bottom: BorderSide(color: AppTheme.lineSubtle, width: 1),
        ),
      ),
      child: _isLoaded && _bannerAd != null
          ? SizedBox(
              width: _bannerAd!.size.width.toDouble(),
              height: _bannerAd!.size.height.toDouble(),
              child: AdWidget(ad: _bannerAd!),
            )
          : const SizedBox.shrink(),
    );
  }
}
