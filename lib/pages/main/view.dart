import 'dart:io';

import 'package:PiliPlus/common/motion/app_motion.dart';
import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/main_layout.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/desktop/tray_controller.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;
import 'package:get/get.dart';
import 'package:flutter/material.dart'
    show Brightness, Colors, Icon, Icons, IconTheme, IconThemeData;
import 'package:nativeapi/nativeapi.dart' as nativeapi;

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends PopScopeState<MainApp>
    with RouteAware, RouteAwareMixin, WidgetsBindingObserver {
  final _mainController = Get.put(MainController());
  late EdgeInsets _padding;
  late AppPalette _palette;
  Brightness? _brightness;

  @override
  bool get initCanPop => false;

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.init();
      TrayController.instance.init();
    }
    if (!Platform.isMacOS) {
      PiliScheme.init();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _padding = MediaQuery.viewPaddingOf(context);
    _palette = AppTheme.of(context);
    final brightness = _palette.isDark ? Brightness.dark : Brightness.light;
    NetworkImgLayer.reduce =
        NetworkImgLayer.reduceLuxColor != null && brightness.isDark;
    if (PlatformUtils.isDesktop) {
      if (_brightness != brightness) {
        _brightness = brightness;
        nativeapi.Application.instance.setBrightness(
          brightness == .dark ? .dark : .light,
        );
      }
    }
    if (!_mainController.useSideBar) {
      _mainController.useBottomNav = MediaQuery.isPortraitOf(context);
    }
  }

  @override
  void didPopNext() {
    addObserverMobile(this);
    _mainController
      ..checkUnreadDynamic()
      ..checkDefaultSearch(true)
      ..checkUnread(_mainController.useBottomNav);
    super.didPopNext();
  }

  @override
  void didPushNext() {
    removeObserverMobile(this);
    super.didPushNext();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _mainController
        ..checkUnreadDynamic()
        ..checkDefaultSearch(true)
        ..checkUnread(_mainController.useBottomNav);
    }
  }

  @override
  void dispose() {
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.dispose();
      TrayController.instance.dispose();
    }
    removeObserverMobile(this);
    PiliScheme.listener?.cancel();
    GStorage.close();
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    return event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyR &&
        HardwareKeyboard.instance.isMetaPressed &&
        _mainController.refreshRecommendations();
  }

  @pragma('vm:prefer-inline')
  static void _onBack() {
    if (Platform.isAndroid) {
      AndroidHelper.back();
    }
  }

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (_mainController.directExitOnBack) {
      _onBack();
    } else {
      if (_mainController.selectedIndex.value != 0) {
        _mainController
          ..setIndex(0)
          ..barOffset?.value = 0.0
          ..showBottomBar?.value = true
          ..setSearchBar();
      } else {
        _onBack();
      }
    }
  }

  Widget? get _bottomNav {
    if (_mainController.navigationBars.length <= 1) return null;

    // Keep destinations stable while switching tabs. Selection is observed
    // by each item, so the dock surface and its layout are not rebuilt.
    final destinations = _mainController.navigationBars
        .map(
          (item) => _AppNavigationDestination(
            label: item.label,
            icon: _buildIcon(type: item),
            selectedIcon: _buildIcon(type: item, selected: true),
          ),
        )
        .toList(growable: false);
    Widget bottomNav = _AppBottomNavigationBar(
      selectedIndex: _mainController.selectedIndex,
      floating: _mainController.floatingNavBar,
      destinations: destinations,
      onSelected: _mainController.setIndex,
    );

    if (_mainController.hideBottomBar) {
      if (_mainController.barOffset case final barOffset?) {
        return Obx(
          () => FractionalTranslation(
            translation: Offset(0, barOffset.value / Style.topBarHeight),
            child: bottomNav,
          ),
        );
      }
      if (_mainController.showBottomBar case final showBottomBar?) {
        return Obx(
          () => AnimatedSlide(
            curve: AppMotion.enter,
            duration: AppMotion.emphasized,
            offset: Offset(0, showBottomBar.value ? 0 : 1),
            child: bottomNav,
          ),
        );
      }
    }
    return bottomNav;
  }

  Widget _sideBar() {
    final compact = _mainController.hideSideBarLabel;
    final width = (compact ? 76.0 : 184.0) + _padding.left;
    final navigationBars = _mainController.navigationBars;
    return SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.only(
          left: _padding.left,
          top: _padding.top + 12,
          bottom: _padding.bottom + 12,
          right: 8,
        ),
        child: Column(
          children: [
            if (!compact)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: userAndSearchVertical(),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  children: [
                    userAvatar(
                      palette: _palette,
                      mainController: _mainController,
                    ),
                    const SizedBox(height: 8),
                    _AppIconAction(
                      tooltip: '搜索',
                      icon: const Icon(Icons.search_outlined),
                      onPressed: () => Get.toNamed('/search'),
                    ),
                  ],
                ),
              ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < navigationBars.length; index++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Tooltip(
                      message: compact ? navigationBars[index].label : '',
                      child: Obx(() {
                        final item = navigationBars[index];
                        final selected =
                            index == _mainController.selectedIndex.value;
                        return Semantics(
                          button: true,
                          selected: selected,
                          label: item.label,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _mainController.setIndex(index),
                            child: AnimatedContainer(
                              duration: AppMotion.fast,
                              curve: AppMotion.enter,
                              height: 46,
                              padding: EdgeInsets.symmetric(
                                horizontal: compact ? 0 : 12,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? _palette.surfaceRaised
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: selected
                                      ? _palette.divider.withValues(alpha: 0.72)
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: compact
                                    ? MainAxisAlignment.center
                                    : MainAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 3,
                                    height: 18,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? _palette.primary
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconTheme(
                                    data: IconThemeData(
                                      color: selected
                                          ? _palette.primary
                                          : _palette.textSecondary,
                                      size: 20,
                                    ),
                                    child: _buildIcon(
                                      type: item,
                                      selected: selected,
                                    ),
                                  ),
                                  if (!compact) ...[
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        item.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: selected
                                              ? _palette.text
                                              : _palette.textSecondary,
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (_mainController.mainTabBarView) {
      child = PageView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        scrollDirection: _mainController.mainTabBarView &&
                !_mainController.useBottomNav
            ? Axis.vertical
            : Axis.horizontal,
        onPageChanged: _mainController.syncPageIndex,
        children: _mainController.navigationBars.map((i) => i.page).toList(),
      );
    } else {
      child = PageView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        children: _mainController.navigationBars.map((i) => i.page).toList(),
      );
    }

    Widget? sideBar;
    Widget? bottomNav;
    final EdgeInsets padding;
    if (_mainController.useBottomNav) {
      bottomNav = _bottomNav;
      if (bottomNav != null) {
        bottomNav = MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: bottomNav,
        );
      }
      padding = _padding.copyWith(bottom: 0);
    } else {
      sideBar = DecoratedBox(
        decoration: BoxDecoration(
          color: _palette.surfaceSunken,
          border: Border(
            right: BorderSide(
              color: _palette.divider.withValues(alpha: 0.72),
            ),
          ),
        ),
        child: _sideBar(),
      );
      padding = .only(top: _padding.top, right: _padding.right);
    }

    child = ColoredBox(
      color: _palette.background,
      child: MainLayout(
        sideBar: sideBar,
        bottomNav: bottomNav,
        body: Padding(padding: padding, child: child),
      ),
    );

    if (PlatformUtils.isMobile) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarBrightness: (_palette.isDark ? Brightness.dark : Brightness.light),
          statusBarIconBrightness: (_palette.isDark ? Brightness.light : Brightness.dark),
          systemStatusBarContrastEnforced: false,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: _palette.isDark ? Brightness.light : Brightness.dark,
        ),
        child: child,
      );
    }

    return child;
  }

  Widget _buildIcon({required NavigationBarType type, bool selected = false}) {
    final icon = selected ? type.selectIcon : type.icon;
    return type == .dynamics
        ? Obx(
            () {
              final dynCount = _mainController.dynCount.value;
              return _AppCountBadge(
                count: dynCount,
                showNumber: _mainController.dynamicBadgeMode == .number,
                child: icon,
              );
            },
          )
        : icon;
  }

  Widget userAndSearchVertical() {
    return Column(
      children: [
        userAvatar(palette: _palette, mainController: _mainController),
        const SizedBox(height: 8),
        msgBadge(_mainController, _palette),
        _AppIconAction(
          tooltip: '搜索',
          icon: const Icon(
            Icons.search_outlined,
            semanticLabel: '搜索',
          ),
          onPressed: () => Get.toNamed('/search'),
        ),
      ],
    );
  }
}


class _AppNavigationDestination {
  const _AppNavigationDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final Widget icon;
  final Widget selectedIcon;
}

class _AppBottomNavigationBar extends StatelessWidget {
  const _AppBottomNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.floating,
  });

  final List<_AppNavigationDestination> destinations;
  final RxInt selectedIndex;
  final ValueChanged<int> onSelected;
  final bool floating;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The available width comes from MainLayout, so the dock is centered
          // in its parent slot rather than against the physical screen.
          final horizontalInset = floating ? 24.0 : 16.0;
          final width = (constraints.maxWidth - horizontalInset)
              .clamp(0.0, 384.0)
              .toDouble();
          final horizontalItems =
              destinations.isNotEmpty && width / destinations.length >= 88;

          return Padding(
            padding: EdgeInsets.only(bottom: floating ? 5 : 0),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: width,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: floating ? 4 : 3,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        palette.surfaceRaised,
                        palette.surfaceSunken,
                      ],
                      stops: const [0.0, 1.0],
                    ),
                    borderRadius: BorderRadius.circular(floating ? 20 : 16),
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(
                          alpha: palette.isDark ? 0.10 : 0.72,
                        ),
                      ),
                      left: BorderSide(
                        color: palette.divider.withValues(alpha: 0.68),
                      ),
                      right: BorderSide(
                        color: palette.divider.withValues(alpha: 0.68),
                      ),
                      bottom: BorderSide(
                        color: palette.divider.withValues(alpha: 0.92),
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: palette.isDark ? 0.20 : 0.07,
                        ),
                        blurRadius: floating ? 15 : 9,
                        spreadRadius: -7,
                        offset: Offset(0, floating ? 5 : 2),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var index = 0; index < destinations.length; index++)
                        Expanded(
                          child: _AppBottomNavigationItem(
                            destination: destinations[index],
                            selectedIndex: selectedIndex,
                            index: index,
                            horizontal: horizontalItems,
                            onTap: () => onSelected(index),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AppBottomNavigationItem extends StatelessWidget {
  const _AppBottomNavigationItem({
    required this.destination,
    required this.selectedIndex,
    required this.index,
    required this.horizontal,
    required this.onTap,
  });

  final _AppNavigationDestination destination;
  final RxInt selectedIndex;
  final int index;
  final bool horizontal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return Obx(() {
      final selected = selectedIndex.value == index;
      final foreground = selected ? palette.primary : palette.textTertiary;
      final icon = IconTheme(
        data: IconThemeData(color: foreground, size: 19),
        child: selected ? destination.selectedIcon : destination.icon,
      );
      final label = AnimatedDefaultTextStyle(
        duration: AppMotion.fast,
        curve: AppMotion.enter,
        style: TextStyle(
          fontSize: AppDesign.textCaption,
          height: 1.05,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          letterSpacing: 0,
          color: foreground,
        ),
        child: Text(
          destination.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );

      return Semantics(
        button: true,
        selected: selected,
        label: destination.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: horizontal ? 38 : 46,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontal ? 5 : 2,
                vertical: 1,
              ),
              child: horizontal
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _NavigationGlyph(
                          selected: selected,
                          icon: icon,
                        ),
                        const SizedBox(width: 5),
                        Flexible(child: label),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _NavigationGlyph(
                          selected: selected,
                          icon: icon,
                        ),
                        const SizedBox(height: 2),
                        label,
                      ],
                    ),
            ),
          ),
        ),
      );
    });
  }
}

class _NavigationGlyph extends StatelessWidget {
  const _NavigationGlyph({
    required this.selected,
    required this.icon,
  });

  final bool selected;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return AnimatedContainer(
      duration: AppMotion.standard,
      curve: AppMotion.enter,
      width: 28,
      height: 26,
      decoration: BoxDecoration(
        gradient: selected
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  palette.primary.withValues(
                    alpha: palette.isDark ? 0.25 : 0.15,
                  ),
                  palette.primary.withValues(
                    alpha: palette.isDark ? 0.13 : 0.07,
                  ),
                ],
              )
            : null,
        color: selected ? null : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        border: Border(
          top: BorderSide(
            color: selected
                ? Colors.white.withValues(
                    alpha: palette.isDark ? 0.12 : 0.52,
                  )
                : Colors.transparent,
          ),
          left: BorderSide(
            color: selected
                ? palette.primary.withValues(alpha: 0.12)
                : Colors.transparent,
          ),
          right: BorderSide(
            color: selected
                ? palette.primary.withValues(alpha: 0.12)
                : Colors.transparent,
          ),
          bottom: BorderSide(
            color: selected
                ? palette.primary.withValues(alpha: 0.20)
                : Colors.transparent,
          ),
        ),
      ),
      child: Center(child: icon),
    );
  }
}

class _AppIconAction extends StatelessWidget {
  const _AppIconAction({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final Widget icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = AppTheme.of(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: IconTheme(
                data: IconThemeData(color: palette.textSecondary, size: 22),
                child: icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _AppCountBadge extends StatelessWidget {
  const _AppCountBadge({
    required this.count,
    required this.showNumber,
    required this.child,
  });

  final int count;
  final bool showNumber;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return child;
    final palette = AppTheme.of(context);
    final label = count > 99 ? '99+' : count.toString();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          top: -5,
          right: -7,
          child: Container(
            constraints: const BoxConstraints(minWidth: 8, minHeight: 8),
            padding: showNumber
                ? const EdgeInsets.symmetric(horizontal: 4, vertical: 1)
                : EdgeInsets.zero,
            decoration: BoxDecoration(
              color: palette.error,
              border: Border.all(color: palette.surface, width: 1.5),
              borderRadius: BorderRadius.circular(20),
            ),
            child: showNumber
                ? Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                : const SizedBox(width: 6, height: 6),
          ),
        ),
      ],
    );
  }
}
