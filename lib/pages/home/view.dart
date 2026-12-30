import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:PiliPlus/common/widgets/custom_height_widget.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/home/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:flutter/material.dart' show Colors, Icon, Icons;
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends CommonPageState<HomePage>
    with AutomaticKeepAliveClientMixin {
  late AppPalette _palette;
  final _homeController = Get.putOrFind(HomeController.new);
  final _mainController = Get.find<MainController>();

  @override
  bool get needsCorrection => _homeController.hideTopBar;

  @override
  bool get wantKeepAlive => true;


  @override
  Widget build(BuildContext context) {
    super.build(context);
    _palette = AppTheme.of(context);
    Widget tabBar;
    if (_homeController.tabs.length > 1) {
      tabBar = Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SizedBox(
          height: 44,
          width: double.infinity,
          child: Center(child: ListView.separated(
            shrinkWrap: true,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: _homeController.tabs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, index) {
              final tab = _homeController.tabs[index];
              return AnimatedBuilder(
                animation: _homeController.tabController,
                builder: (context, child) {
                  final selected = _homeController.tabController.index == index;
                  return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    feedBack();
                    if (!selected) {
                      _homeController.tabController.animateTo(index);
                    } else {
                      _homeController.animateToTop();
                    }
                  },
                  child: AnimatedContainer(
                    duration: AppDesign.motionFast,
                    alignment: Alignment.center,
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: selected ? _palette.primary : null,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: selected
                            ? _palette.divider
                            : Colors.transparent,
                      ),
                      boxShadow: selected ? AppDesign.cardShadow : null,
                    ),
                    child: Text(
                      tab.label,
                      style: TextStyle(
                        color: selected ? _palette.onPrimary : _palette.textSecondary,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                );
                },
              );
            },
          )),
        ),
      );
      if (_homeController.hideTopBar &&
          _mainController.barHideType == .instant) {
        tabBar = ColoredBox(
          color: _palette.background,
          child: tabBar,
        );
      }
    } else {
      tabBar = const SizedBox(height: 6);
    }
    return Column(
      children: [
        if (!_mainController.useSideBar && MediaQuery.isPortraitOf(context))
          customAppBar(),
        tabBar,
        Expanded(
          child: onBuild(
            tabBarView(
              controller: _homeController.tabController,
              children: _homeController.tabs.map((e) => e.page).toList(),
            ),
          ),
        ),
      ],
    );
  }

  Widget customAppBar() {
    const padding = EdgeInsets.fromLTRB(14, 6, 14, 0);
    final child = Row(
      children: [
        searchBar(),
        const SizedBox(width: 4),
        msgBadge(_mainController, _palette),
        const SizedBox(width: 8),
        userAvatar(palette: _palette, mainController: _mainController),
      ],
    );
    if (_homeController.hideTopBar) {
      if (_mainController.barOffset case final barOffset?) {
        return Obx(
          () {
            final offset = barOffset.value;
            return CustomHeightWidget(
              offset: Offset(0, -offset),
              height: Style.topBarHeight - offset,
              child: Padding(
                padding: padding,
                child: child,
              ),
            );
          },
        );
      }
      if (_homeController.showTopBar case final showTopBar?) {
        return Obx(() {
          final showSearchBar = showTopBar.value;
          return AnimatedOpacity(
            opacity: showSearchBar ? 1 : 0,
            duration: const Duration(milliseconds: 300),
            child: AnimatedContainer(
              curve: Curves.easeInOutCubicEmphasized,
              duration: const Duration(milliseconds: 500),
              height: showSearchBar ? Style.topBarHeight : 0,
              padding: padding,
              child: child,
            ),
          );
        });
      }
    }
    return Container(
      height: Style.topBarHeight,
      padding: padding,
      child: child,
    );
  }

  Widget searchBar() {
    return Expanded(
      child: SizedBox(
        height: 44,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Get.toNamed(
            '/search',
            parameters: _homeController.enableSearchWord
                ? {'hintText': _homeController.defaultSearch.value}
                : null,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _palette.surface,
              borderRadius: BorderRadius.circular(AppDesign.radiusMedium),
              border: Border.all(color: _palette.divider),
            ),
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(
                  Icons.search_outlined,
                  color: _palette.textSecondary,
                  semanticLabel: '搜索',
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Obx(
                    () => Text(
                      _homeController.defaultSearch.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _palette.textSecondary),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget userAvatar({
  required AppPalette palette,
  required MainController mainController,
}) {
  return Semantics(
    label: "我的",
    child: Obx(
      () {
        if (mainController.accountService.isLogin.value) {
          return Stack(
            clipBehavior: .none,
            children: [
              NetworkImgLayer(
                type: .avatar,
                width: 34,
                height: 34,
                src: mainController.accountService.face.value,
              ),
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: mainController.toMinePage,
                ),
              ),
              Positioned(
                right: -4,
                bottom: -4,
                child: Obx(
                  () => MineController.anonymity.value
                      ? IgnorePointer(
                          child: Container(
                            padding: const .all(2),
                            decoration: BoxDecoration(
                              shape: .circle,
                              color: palette.secondary.withValues(alpha: 0.16),
                            ),
                            child: Icon(
                              size: 14,
                              MdiIcons.incognito,
                              color: palette.secondary,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          );
        }
        return Tooltip(
          message: '点击登录',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: mainController.toMinePage,
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: palette.surfaceSunken,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.person_rounded,
                size: 22,
                color: palette.primary,
              ),
            ),
          ),
        );
      },
    ),
  );
}

Widget msgBadge(MainController mainController, AppPalette palette) {
  return Obx(
    () {
      if (mainController.accountService.isLogin.value) {
        final count = mainController.msgUnReadCount.value;
        final isNumBadge = mainController.msgBadgeMode == .number;
        return Tooltip(
          message: '消息',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              mainController
                ..clearUnreadMsg()
                ..lastCheckUnreadAt = DateTime.now().millisecondsSinceEpoch;
              Get.toNamed('/whisper');
            },
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(Icons.notifications_none, color: palette.textSecondary),
                    if (mainController.msgBadgeMode != .hidden && count != null)
                      Positioned(
                        right: -8,
                        top: -6,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 8, minHeight: 8),
                          padding: isNumBadge
                              ? const EdgeInsets.symmetric(horizontal: 4, vertical: 1)
                              : EdgeInsets.zero,
                          decoration: BoxDecoration(
                            color: palette.error,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: isNumBadge
                              ? Text(count, style: const TextStyle(color: Colors.white, fontSize: 9, height: 1.2))
                              : const SizedBox(width: 6, height: 6),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    },
  );
}
