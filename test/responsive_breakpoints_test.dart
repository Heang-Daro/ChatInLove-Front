import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:love_in_chat/util/responsive_breakpoints.dart';

void main() {
  Future<DeviceLayoutType> pumpAndGetLayout(
    WidgetTester tester, {
    required Size size,
    required TargetPlatform platform,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    late DeviceLayoutType result;

    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(size: size),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              result = ResponsiveBreakpoints.getLayoutType(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    debugDefaultTargetPlatformOverride = null;
    return result;
  }

  group('ResponsiveBreakpoints.getLayoutType', () {
    testWidgets('phone portrait stays phone on Android', (tester) async {
      final layout = await pumpAndGetLayout(
        tester,
        size: const Size(390, 844),
        platform: TargetPlatform.android,
      );
      expect(layout, DeviceLayoutType.phone);
    });

    testWidgets('phone rotated landscape stays phone on Android',
        (tester) async {
      final layout = await pumpAndGetLayout(
        tester,
        size: const Size(844, 390),
        platform: TargetPlatform.android,
      );
      expect(layout, DeviceLayoutType.phone);
    });

    testWidgets('large phone rotated landscape (>= 900w) stays phone on iOS',
        (tester) async {
      final layout = await pumpAndGetLayout(
        tester,
        size: const Size(915, 412),
        platform: TargetPlatform.iOS,
      );
      expect(layout, DeviceLayoutType.phone);
    });

    testWidgets('tablet portrait uses tabletPortrait layout', (tester) async {
      final layout = await pumpAndGetLayout(
        tester,
        size: const Size(768, 1024),
        platform: TargetPlatform.android,
      );
      expect(layout, DeviceLayoutType.tabletPortrait);
    });

    testWidgets('tablet landscape uses desktop split layout', (tester) async {
      final layout = await pumpAndGetLayout(
        tester,
        size: const Size(1024, 768),
        platform: TargetPlatform.iOS,
      );
      expect(layout, DeviceLayoutType.desktop);
    });

    testWidgets('PC desktop wide window uses desktop layout even when short',
        (tester) async {
      final layout = await pumpAndGetLayout(
        tester,
        size: const Size(1280, 520),
        platform: TargetPlatform.windows,
      );
      expect(layout, DeviceLayoutType.desktop);
    });

    testWidgets('PC desktop narrow window (<768) uses phone layout',
        (tester) async {
      final layout = await pumpAndGetLayout(
        tester,
        size: const Size(700, 800),
        platform: TargetPlatform.windows,
      );
      expect(layout, DeviceLayoutType.phone);
    });

    testWidgets('isExpandedRail is false at 1024 and true at 1440',
        (tester) async {
      late bool expanded1024;
      late bool expanded1440;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(1024, 768)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                expanded1024 = ResponsiveBreakpoints.isExpandedRail(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(1440, 900)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Builder(
              builder: (context) {
                expanded1440 = ResponsiveBreakpoints.isExpandedRail(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(expanded1024, isFalse);
      expect(expanded1440, isTrue);
    });
  });
}
