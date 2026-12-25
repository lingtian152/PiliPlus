import 'dart:async';

import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/motion/app_motion.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/player_bar.dart';
import 'package:PiliPlus/common/widgets/press_scale.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/mine_tab_type.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/widgets/fav_item.dart';
import 'package:PiliPlus/pages/mine/widgets/history_item.dart';
import 'package:PiliPlus/pages/mine/widgets/later_item.dart';
import 'package:PiliPlus/pages/mine/widgets/sub_item.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class MinePage extends StatefulWidget {
  const MinePage({super.key, this.showBackBtn = false});

  final bool showBackBtn;

  @override
  State<MinePage> createState() => _MediaPageState();
}

class _MediaPageState extends CommonPageState<MinePage>
    with AutomaticKeepAliveClientMixin {
  final MineController controller = Get.putOrFind(MineController.new);
  late final MainController _mainController = Get.find<MainController>();
  late ThemeData theme;

  @override
  bool get wantKeepAlive => true;

  bool get checkPage =>
      _mainController.navigationBars[0] != NavigationBarType.mine &&
      _mainController.selectedIndex.value == 0;

  @override
  bool onNotificationType1(UserScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType1(notification);
  }

  @override
  bool onNotificationType2(ScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType2(notification);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final secondary = theme.colorScheme.secondary;
    return Column(
      children: [
        Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Padding(
              padding: const .symmetric(vertical: 10),
              child: _buildHeaderActions,
            ),
          ),
        ),
        Expanded(
          child: Material(
            type: .transparency,
            child: refreshIndicator(
              onRefresh: controller.onRefresh,
              child: onBuild(
                Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: ListView(
                      padding: const .only(bottom: 150),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        _buildUserInfo(theme, secondary),
                        _buildActions(secondary),
                        for (final tab in controller.mineTabs)
                          switch (tab) {
                            .favorite => Obx(_buildFav),
                            .history => Obx(_buildHistory),
                            .later => Obx(_buildLater),
                            .sub => Obx(_buildSub),
                          },
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActions(Color primary) {
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Style.pageHorizontal,
        vertical: 10,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: Style.cardBorderRadius,
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(
              alpha: Style.cardBorderAlpha,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: controller.list
              .map(
                (e) => Expanded(
                  child: PressScale(
                    scale: 0.95,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: e.onTap,
                        borderRadius: Style.controlBorderRadius,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: colorScheme.surfaceContainerHigh,
                                  borderRadius: Style.controlBorderRadius,
                                ),
                                alignment: Alignment.center,
                                child: Icon(e.icon, color: primary, size: 21),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                e.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget get _buildHeaderActions {
    const iconSize = 22.0;
    const padding = EdgeInsets.all(8);
    const style = ButtonStyle(tapTargetSize: .shrinkWrap);
    return PlayerBar(
      left: widget.showBackBtn
          ? const Padding(
              padding: EdgeInsets.only(left: 8),
              child: BackButton(),
            )
          : const SizedBox.shrink(),
      right: Row(
        spacing: 5,
        mainAxisSize: .min,
        children: [
          if (!_mainController.hasHome) ...[
            IconButton(
              iconSize: iconSize,
              padding: padding,
              style: style,
              tooltip: '搜索',
              onPressed: () => Get.toNamed('/search'),
              icon: const Icon(Icons.search),
            ),
            msgBadge(_mainController),
          ],
          if (GStorage.reply != null)
            IconButton(
              iconSize: iconSize,
              padding: padding,
              style: style,
              tooltip: '评论记录',
              onPressed: () => Get.toNamed('/myReply'),
              icon: const Icon(Icons.message_outlined),
            ),
          Obx(() {
            final anonymity = MineController.anonymity.value;
            return IconButton(
              iconSize: iconSize,
              padding: padding,
              style: style,
              tooltip: "${anonymity ? '退出' : '进入'}无痕模式",
              onPressed: MineController.onChangeAnonymity,
              icon: anonymity
                  ? const Icon(MdiIcons.incognito)
                  : const Icon(MdiIcons.incognitoOff),
            );
          }),
          IconButton(
            iconSize: iconSize,
            padding: padding,
            style: style,
            tooltip: '切换账号',
            onPressed: () => LoginPageController.switchAccountDialog(context),
            icon: const Icon(Icons.switch_account_outlined),
          ),
          Obx(
            () => IconButton(
              iconSize: iconSize,
              padding: padding,
              style: style,
              tooltip: '切换至${controller.nextThemeType.label}主题',
              onPressed: controller.onChangeTheme,
              icon: controller.themeType.value.icon,
            ),
          ),
          IconButton(
            iconSize: iconSize,
            padding: padding,
            style: style,
            tooltip: '设置',
            onPressed: () => Get.toNamed('/setting', preventDuplicates: false),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 16),
        ],
      ),
    );
  }

  Widget _buildUserInfo(ThemeData theme, Color secondary) {
    final style = TextStyle(
      fontSize: theme.textTheme.titleMedium!.fontSize,
      fontWeight: FontWeight.w600,
    );
    final labelStyle = theme.textTheme.labelMedium!.copyWith(
      color: theme.colorScheme.outline,
    );
    final coinLabelStyle = TextStyle(
      fontSize: theme.textTheme.labelMedium!.fontSize,
      color: theme.colorScheme.outline,
    );
    final coinValStyle = TextStyle(
      fontSize: theme.textTheme.labelMedium!.fontSize,
      fontWeight: FontWeight.bold,
      color: secondary,
    );
    return Obx(() {
      final userInfo = controller.userInfo.value;
      final levelInfo = userInfo.levelInfo;
      final hasLevel = levelInfo != null;
      final isVip = userInfo.vipStatus != null && userInfo.vipStatus! > 0;
      final userStat = controller.userStat.value;
      final colorScheme = theme.colorScheme;
      return Container(
        margin: const EdgeInsets.fromLTRB(
          Style.pageHorizontal,
          4,
          Style.pageHorizontal,
          6,
        ),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: Style.cardBorderRadius,
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(
              alpha: Style.cardBorderAlpha,
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: .opaque,
              onTap: controller.onLogin,
              onLongPress: () {
                Feedback.forLongPress(context);
                controller.onLogin(true);
              },
              onSecondaryTap: PlatformUtils.isMobile
                  ? null
                  : () => controller.onLogin(true),
              child: Row(
                mainAxisSize: .min,
                children: [
                  userInfo.face != null
                      ? Stack(
                          clipBehavior: .none,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: .circle,
                                border: Border.all(
                                  color: colorScheme.outlineVariant.withValues(
                                    alpha: Style.hairlineAlpha,
                                  ),
                                ),
                              ),
                              child: NetworkImgLayer(
                                src: userInfo.face,
                                type: .avatar,
                                width: 58,
                                height: 58,
                              ),
                            ),
                            if (isVip)
                              Positioned(
                                right: -1,
                                bottom: -2,
                                child: SvgPicture.asset(
                                  Assets.vipIcon,
                                  height: 19,
                                  semanticsLabel: "大会员",
                                ),
                              ),
                          ],
                        )
                      : ClipOval(
                          child: Image.asset(
                            width: 58,
                            height: 58,
                            cacheHeight: 58.cacheSize(context),
                            Assets.avatarPlaceHolder,
                            semanticLabel: "默认头像",
                          ),
                        ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: .min,
                      mainAxisAlignment: .center,
                      crossAxisAlignment: .start,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            Flexible(
                              child: Text(
                                userInfo.uname ?? '点击登录',
                                style: theme.textTheme.titleMedium!.copyWith(
                                  height: 1.2,
                                  fontWeight: FontWeight.w600,
                                  color: isVip && userInfo.vipType == 2
                                      ? colorScheme.vipColor
                                      : null,
                                ),
                                maxLines: 1,
                                overflow: .ellipsis,
                              ),
                            ),
                            BiliUtils.levelPicture(
                              levelInfo?.currentLevel ?? 0,
                              isSeniorMember: userInfo.isSeniorMember == 1,
                              height: 11,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(text: '硬币 ', style: coinLabelStyle),
                              TextSpan(
                                text: userInfo.money?.toString() ?? '-',
                                style: coinValStyle,
                              ),
                              TextSpan(text: "    经验 ", style: coinLabelStyle),
                              TextSpan(
                                text: levelInfo?.currentExp?.toString() ?? '-',
                                style: coinValStyle,
                              ),
                              TextSpan(
                                text: "/${levelInfo?.nextExp ?? '-'}",
                                style: coinLabelStyle,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: ClipRRect(
                            borderRadius: Style.pillBorderRadius,
                            child: TweenAnimationBuilder<double>(
                              duration: AppMotion.emphasized,
                              curve: AppMotion.enter,
                              tween: Tween<double>(
                                end: hasLevel
                                    ? levelInfo.currentExp! / levelInfo.nextExp!
                                    : 0,
                              ),
                              builder: (context, value, _) =>
                                  LinearProgressIndicator(
                                    minHeight: 4,
                                    value: value,
                                    backgroundColor: colorScheme.outlineVariant
                                        .withValues(alpha: 0.35),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      secondary,
                                    ),
                                    stopIndicatorColor: Colors.transparent,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Divider(
              height: 1,
              color: colorScheme.outlineVariant.withValues(
                alpha: Style.cardBorderAlpha,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: .spaceEvenly,
              children: [
                _btn(
                  count: userStat.dynamicCount,
                  countStyle: style,
                  name: '动态',
                  labelStyle: labelStyle,
                  onTap: () => controller.push('memberDynamics'),
                ),
                _btn(
                  count: userStat.following,
                  countStyle: style,
                  name: '关注',
                  labelStyle: labelStyle,
                  onTap: () => controller.push('follow'),
                ),
                _btn(
                  count: userStat.follower,
                  countStyle: style,
                  name: '粉丝',
                  labelStyle: labelStyle,
                  onTap: () => controller.push('fan'),
                ),
              ],
            ),
          ],
        ),
      );
    });
  }

  Widget _btn({
    required int? count,
    required TextStyle countStyle,
    required String name,
    required TextStyle? labelStyle,
    required VoidCallback onTap,
  }) {
    return Flexible(
      child: PressScale(
        scale: 0.94,
        child: InkWell(
          onTap: onTap,
          borderRadius: Style.mdRadius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 80),
            child: AspectRatio(
              aspectRatio: 1,
              child: Column(
                spacing: 4,
                mainAxisSize: .min,
                mainAxisAlignment: .center,
                children: [
                  Text(count?.toString() ?? '-', style: countStyle),
                  Text(name, style: labelStyle),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _autoRefresh(MineRefreshMixin tabCtr) => Timer(
    const Duration(milliseconds: 150),
    () => tabCtr.onRefresh(isManual: false),
  );

  Widget _buildFav() {
    return _buildTab(
      .favorite,
      controller.favCtr!,
      itemBuilder: (element) => FavFolderItem(
        item: element,
        onPop: () => _autoRefresh(controller.favCtr!),
      ),
      onPushDetail: () =>
          Get.toNamed('/fav')
              ?.whenComplete(() => _autoRefresh(controller.favCtr!)),
    );
  }

  Widget _buildHistory() {
    return _buildTab(
      .history,
      controller.historyCtr!,
      itemBuilder: (element) => MineHistoryItem(
        item: element,
        onPop: () => _autoRefresh(controller.historyCtr!),
      ),
      onPushDetail: () =>
          Get.toNamed('/history')
              ?.whenComplete(() => _autoRefresh(controller.historyCtr!)),
    );
  }

  Widget _buildLater() {
    return _buildTab(
      .later,
      controller.laterCtr!,
      itemBuilder: (element) => MineLaterItem(
        item: element,
        onPop: () => _autoRefresh(controller.laterCtr!),
      ),
      onPushDetail: () =>
          Get.toNamed('/later')
              ?.whenComplete(() => _autoRefresh(controller.laterCtr!)),
    );
  }

  Widget _buildSub() {
    return _buildTab(
      .sub,
      controller.subCtr!,
      itemBuilder: (element) => MineSubItem(
        item: element,
        onPop: () => _autoRefresh(controller.subCtr!),
      ),
      onPushDetail: () =>
          Get.toNamed('/subscription')
              ?.whenComplete(() => _autoRefresh(controller.subCtr!)),
    );
  }

  Widget _buildTab<R, T>(
    MineTabType tab,
    MineRefreshMixin<R, T> tabCtr, {
    required Widget Function(T element) itemBuilder,
    required VoidCallback onPushDetail,
  }) {
    final Widget child;
    switch (tabCtr.loadingState.value) {
      case Loading():
        return const SizedBox.shrink();
      case Success(:final response):
        if (response == null || response.isEmpty) {
          return const SizedBox.shrink();
        }
        child = SizedBox(
          height: 180,
          child: ListView.separated(
            itemCount: response.length,
            controller: tabCtr.scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const .only(left: 20, top: 10, right: 20),
            itemBuilder: (context, index) {
              if (index == response.length - 1) {
                tabCtr.onLoadMore();
              }
              return SizedBox(width: 180, child: itemBuilder(response[index]));
            },
            scrollDirection: .horizontal,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
          ),
        );
      case Error(:final errMsg):
        if (errMsg == null) return const SizedBox.shrink();
        child = SizedBox(
          height: 160,
          child: Center(child: Text(errMsg, textAlign: .center)),
        );
    }
    final colorScheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: .start,
      children: [
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(Style.pageHorizontal, 0, 8, 4),
          child: Row(
            children: [
              InkWell(
                onTap: onPushDetail,
                borderRadius: Style.controlBorderRadius,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tab.label,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (tabCtr.count != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.secondaryContainer.withValues(
                              alpha: 0.72,
                            ),
                            borderRadius: Style.pillBorderRadius,
                          ),
                          child: Text(
                            tabCtr.count.toString(),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSecondaryContainer,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '刷新',
                onPressed: tabCtr.onRefresh,
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 20,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        child,
      ],
    );
  }
}
