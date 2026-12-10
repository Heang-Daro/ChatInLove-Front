import 'package:flutter/material.dart';

/// Provider for managing screen navigation, [PageController] ownership,
/// and continuous real-time fractional [pageOffset] syncing with bottom nav bars.
class NavigationProvider extends ChangeNotifier {
  late final PageController _pageController;
  int _currentIndex = 0;
  double _pageOffset = 0.0;
  int _itemCount = 4;

  NavigationProvider({int initialIndex = 0, int itemCount = 4}) {
    _currentIndex = initialIndex;
    _pageOffset = initialIndex.toDouble();
    _itemCount = itemCount;
    _pageController = PageController(initialPage: initialIndex);
    _pageController.addListener(_onPageControllerScroll);
  }

  PageController get pageController => _pageController;
  int get currentIndex => _currentIndex;
  double get pageOffset => _pageOffset;
  int get itemCount => _itemCount;

  void updateItemCount(int count) {
    if (_itemCount != count) {
      _itemCount = count;
      notifyListeners();
    }
  }

  void _onPageControllerScroll() {
    if (_pageController.hasClients &&
        _pageController.position.hasContentDimensions) {
      final double? page = _pageController.page;
      if (page != null) {
        _pageOffset = page;
        final int rounded = page.round();
        if (_currentIndex != rounded) {
          _currentIndex = rounded;
        }
        notifyListeners();
      }
    }
  }

  /// Scrubs the PageView in real time based on a fractional index [0.0 ... itemCount - 1].
  void scrubToFraction(double fraction, double viewportWidth) {
    if (!_pageController.hasClients || viewportWidth <= 0) return;
    final double maxScroll = _pageController.position.maxScrollExtent;
    final double denominator = (_itemCount - 1).clamp(1, 99).toDouble();
    final double targetScroll = (fraction / denominator) * maxScroll;
    _pageController.jumpTo(targetScroll.clamp(0.0, maxScroll));
    _pageOffset = fraction.clamp(0.0, denominator);
    _currentIndex = fraction.round().clamp(0, _itemCount - 1);
    notifyListeners();
  }

  /// Snaps cleanly to a target page index.
  void animateToPage(
    int targetIndex, {
    Duration duration = const Duration(milliseconds: 280),
    Curve curve = Curves.easeOutCubic,
  }) {
    final int clamped = targetIndex.clamp(0, _itemCount - 1);
    _currentIndex = clamped;
    _pageOffset = clamped.toDouble();
    notifyListeners();
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        clamped,
        duration: duration,
        curve: curve,
      );
    }
  }

  @override
  void dispose() {
    _pageController.removeListener(_onPageControllerScroll);
    _pageController.dispose();
    super.dispose();
  }
}
