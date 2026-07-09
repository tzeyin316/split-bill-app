import 'package:flutter/widgets.dart';
import '../../home/pages/home_page.dart';

/// Lets pages outside HomePage's own subtree — GroupDetailPage is several
/// Navigator pushes away — reach back into the bottom-nav shell to switch
/// tabs and resume the onboarding tour.
///
/// This is the same `GlobalKey<State>` hand-off idiom GroupDetailPage already
/// uses for its own three tabs (_homeKey, _activityKey, _analysisKey calling
/// .showCoachMarkTutorial() on each other), just one level higher up the
/// tree, where Tax Relief and Profile live as sibling bottom-nav tabs
/// instead of tabs within a single group.
class HomeShellController {
  HomeShellController._();
  static final HomeShellController instance = HomeShellController._();

  /// Attach this to HomePage's `key:` wherever it's instantiated (typically
  /// your router), e.g. `HomePage(key: HomeShellController.instance.homeKey)`.
  final GlobalKey<HomePageState> homeKey = GlobalKey<HomePageState>();
}
