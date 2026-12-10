import 'animated_hearts_background_style.dart';
import 'app_background_style.dart';
import 'aurora_waves_background_style.dart';
import 'blossom_meadow_background_style.dart';
import 'bubble_float_background_style.dart';
import 'custom_color_background_style.dart';
import 'minimal_background_style.dart';
import 'sakura_blossom_background_style.dart';
import 'sakura_closeup_background_style.dart';
import 'sakura_lake_background_style.dart';
import 'sakura_tree_background_style.dart';
import 'sakura_valley_background_style.dart';
import 'starry_night_background_style.dart';
import 'water_droplets_background_style.dart';

/// Central Registry of all available background strategies.
class BackgroundStyleRegistry {
  BackgroundStyleRegistry._();

  static final List<AppBackgroundStyle> styles = [
    AnimatedHeartsBackgroundStyle(),
    SakuraValleyBackgroundStyle(),
    SakuraLakeBackgroundStyle(),
    SakuraCloseUpBackgroundStyle(),
    BlossomMeadowBackgroundStyle(),
    SakuraTreeBackgroundStyle(),
    SakuraBlossomBackgroundStyle(),
    StarryNightBackgroundStyle(),
    BubbleFloatBackgroundStyle(),
    AuroraWavesBackgroundStyle(),
    WaterDropletsBackgroundStyle(),
    MinimalBackgroundStyle(),
    CustomColorBackgroundStyle(),
  ];

  static AppBackgroundStyle findStyle(String id) {
    return styles.firstWhere(
      (s) => s.id == id,
      orElse: () => styles.first,
    );
  }
}
