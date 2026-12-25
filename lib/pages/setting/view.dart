import 'package:PiliPlus/common/motion/app_motion.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/flutter/list_tile.dart';
import 'package:PiliPlus/common/widgets/press_scale.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/http/login.dart';
import 'package:PiliPlus/models/common/setting_type.dart';
import 'package:PiliPlus/pages/about/view.dart';
import 'package:PiliPlus/pages/login/controller.dart';
import 'package:PiliPlus/pages/setting/common_setting.dart';
import 'package:PiliPlus/pages/setting/widgets/multi_select_dialog.dart';
import 'package:PiliPlus/pages/webdav/view.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/accounts/account.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide ListTile;

class _SettingsModel {
  final SettingType type;
  final String? subtitle;
  final Icon icon;

  const _SettingsModel({required this.type, this.subtitle, required this.icon});
}

class SettingPage extends StatefulWidget {
  const SettingPage({super.key});

  @override
  State<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends State<SettingPage> {
  late SettingType _type = .privacySetting;
  final RxBool _noAccount = Accounts.account.isEmpty.obs;
  late bool _isCompact;
  late ThemeData theme;

  static const List<_SettingsModel> _items = [
    _SettingsModel(
      type: .privacySetting,
      subtitle: '账号、黑名单',
      icon: Icon(Icons.privacy_tip_outlined),
    ),
    _SettingsModel(
      type: .recommendSetting,
      subtitle: '推荐来源（web/app）、刷新保留内容、过滤器',
      icon: Icon(Icons.explore_outlined),
    ),
    _SettingsModel(
      type: .videoSetting,
      subtitle: '画质、音质、解码、缓冲、音频输出等',
      icon: Icon(Icons.video_settings_outlined),
    ),
    _SettingsModel(
      type: .playSetting,
      subtitle: '双击/长按、全屏、后台播放、弹幕、字幕、底部进度条等',
      icon: Icon(Icons.touch_app_outlined),
    ),
    _SettingsModel(
      type: .dmSetting,
      subtitle: '点击弹幕、弹幕行高、彩色弹幕、合并弹幕',
      icon: Icon(CustomIcons.dm_settings),
    ),
    _SettingsModel(
      type: .replySetting,
      subtitle: '过滤、屏蔽、记录、默认展示等',
      icon: Icon(Icons.comment_outlined),
    ),
    _SettingsModel(
      type: .dynSetting,
      subtitle: '过滤、屏蔽、默认展示等',
      icon: Icon(CustomIcons.motion_photos_on_outlined),
    ),
    _SettingsModel(
      type: .styleSetting,
      subtitle: '横屏适配（平板）、侧栏、列宽、首页、动态红点、主题、字号、图片、帧率等',
      icon: Icon(Icons.style_outlined),
    ),
    _SettingsModel(
      type: .extraSetting,
      subtitle: '震动、搜索、收藏、ai、评论、动态、代理、更新检查等',
      icon: Icon(Icons.extension_outlined),
    ),
    _SettingsModel(
      type: .webdavSetting,
      icon: Icon(MdiIcons.databaseCogOutline),
    ),
    _SettingsModel(type: .about, icon: Icon(Icons.info_outline)),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
    _isCompact = MediaQuery.sizeOf(context).width < 840;
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(title: _isCompact ? const Text('设置') : Text(_type.title)),
      body: ViewSafeArea(
        child: _isCompact
            ? _buildList(theme)
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 360, child: _buildList(theme)),
                      VerticalDivider(
                        width: 1,
                        color: theme.colorScheme.outline.withValues(alpha: 0.1),
                      ),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: AppMotion.standard,
                          switchInCurve: AppMotion.enter,
                          switchOutCurve: AppMotion.exit,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(0.02, 0),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: KeyedSubtree(
                            key: ValueKey(_type),
                            child: switch (_type) {
                              .webdavSetting => const WebDavSettingPage(
                                showAppBar: false,
                              ),
                              .about => const AboutPage(showAppBar: false),
                              _ => CommonSetting(
                                settingType: _type,
                                showAppBar: false,
                              ),
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  @override
  void dispose() {
    _noAccount.close();
    super.dispose();
  }

  void _toPage(SettingType type) {
    if (_isCompact) {
      Get.to(
        () => switch (type) {
          .webdavSetting => const WebDavSettingPage(),
          .about => const AboutPage(),
          _ => CommonSetting(settingType: type),
        },
      );
    } else {
      _type = type;
      setState(() {});
    }
  }

  bool _isSelected(SettingType type) => !_isCompact && type == _type;

  Color? _getTileColor(ThemeData theme, SettingType type) {
    return _isSelected(type)
        ? theme.colorScheme.primary.withValues(alpha: 0.08)
        : null;
  }

  Widget _buildList(ThemeData theme) {
    final padding = MediaQuery.viewPaddingOf(context);
    final colorScheme = theme.colorScheme;
    final TextStyle titleStyle = theme.textTheme.titleMedium!.copyWith(
      fontWeight: FontWeight.w500,
    );
    final TextStyle subTitleStyle = theme.textTheme.labelMedium!.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    Widget buildItem(_SettingsModel item) {
      final selected = _isSelected(item.type);
      final selectedColor = colorScheme.primary;
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Style.pageHorizontal,
          vertical: 2,
        ),
        child: ListTile(
          tileColor: _getTileColor(theme, item.type),
          onTap: () => _toPage(item.type),
          shape: const RoundedRectangleBorder(
            borderRadius: Style.controlBorderRadius,
          ),
          leading: AnimatedContainer(
            duration: AppMotion.fast,
            curve: AppMotion.enter,
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: selected
                  ? colorScheme.primary.withValues(alpha: 0.14)
                  : colorScheme.surfaceContainerHigh,
              borderRadius: Style.controlBorderRadius,
            ),
            alignment: Alignment.center,
            child: IconTheme(
              data: IconThemeData(
                size: 20,
                color: selected ? selectedColor : colorScheme.onSurfaceVariant,
              ),
              child: item.icon,
            ),
          ),
          title: Text(
            item.type.title,
            style: titleStyle.copyWith(
              color: selected ? selectedColor : null,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          subtitle: item.subtitle == null
              ? null
              : Text(
                  item.subtitle!,
                  style: subTitleStyle.copyWith(
                    color: selected
                        ? selectedColor.withValues(alpha: 0.78)
                        : null,
                  ),
                ),
          trailing: _isCompact
              ? Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                )
              : null,
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.only(bottom: padding.bottom + 100),
      children: [
        _buildSearchItem(theme),
        ..._items.take(_items.length - 1).map(buildItem),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Style.pageHorizontal),
          child: Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(
              alpha: Style.cardBorderAlpha,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Style.pageHorizontal,
            vertical: 2,
          ),
          child: ListTile(
            onTap: () => LoginPageController.switchAccountDialog(context),
            shape: const RoundedRectangleBorder(
              borderRadius: Style.controlBorderRadius,
            ),
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh,
                borderRadius: Style.controlBorderRadius,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.switch_account_outlined,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            title: Text('切换账号', style: titleStyle),
          ),
        ),
        Obx(
          () => _noAccount.value
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Style.pageHorizontal,
                    vertical: 2,
                  ),
                  child: ListTile(
                    shape: const RoundedRectangleBorder(
                      borderRadius: Style.controlBorderRadius,
                    ),
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colorScheme.errorContainer.withValues(
                          alpha: 0.5,
                        ),
                        borderRadius: Style.controlBorderRadius,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.logout_outlined,
                        size: 20,
                        color: colorScheme.error,
                      ),
                    ),
                    onTap: () => _logoutDialog(context),
                    title: Text(
                      '退出登录',
                      style: titleStyle.copyWith(color: colorScheme.error),
                    ),
                  ),
                ),
        ),
        buildItem(_items.last),
      ],
    );
  }

  Future<void> _removeAccounts(Set<LoginAccount> accounts) async {
    await Accounts.deleteAll(accounts);
    if (mounted) _noAccount.value = Accounts.account.isEmpty;
  }

  static Future<LoginAccount?> _logoutWrapper(LoginAccount account) async {
    try {
      final res = await LoginHttp.logout(account);
      return res.isSuccess ? account : null;
    } catch (e, s) {
      Utils.reportError(e, s);
      return null;
    }
  }

  Future<void> _logoutDialog(BuildContext context) async {
    final result = await showDialog<Set<LoginAccount>>(
      context: context,
      builder: (context) => MultiSelectDialog<LoginAccount>(
        title: '选择要登出的账号uid',
        initValues: const Iterable.empty(),
        values: {for (final i in Accounts.account.values) i: i.mid.toString()},
      ),
    );
    if (!context.mounted || result == null || result.isEmpty) return;

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('提示'),
          content: Text(
            "确认要退出以下账号登录吗\n\n${result.map((i) => i.mid).join('\n')}",
          ),
          actions: [
            TextButton(
              onPressed: Get.back,
              child: Text(
                '点错了',
                style: TextStyle(color: theme.colorScheme.outline),
              ),
            ),
            TextButton(
              onPressed: () {
                Get.back();
                _removeAccounts(result);
              },
              child: Text(
                '仅登出',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
            TextButton(
              onPressed: () async {
                SmartDialog.showLoading();
                final res = await Future.wait(result.map(_logoutWrapper));
                SmartDialog.dismiss();
                final logoutAccounts = res.nonNulls.toSet();
                if (logoutAccounts.isEmpty) {
                  SmartDialog.showToast('所选账号均退出登录失败');
                } else {
                  Get.back();
                  _removeAccounts(logoutAccounts);
                  if (logoutAccounts.length != result.length) {
                    result.removeWhere(logoutAccounts.contains);
                    SmartDialog.showToast(
                      '账号 ${result.map((i) => i.mid).join(",")} 退出登录失败',
                    );
                  }
                }
              },
              child: const Text('确认'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSearchItem(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: Style.pillBorderRadius,
      side: BorderSide(
        color: colorScheme.outlineVariant.withValues(
          alpha: Style.hairlineAlpha,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Style.pageHorizontal,
        8,
        Style.pageHorizontal,
        14,
      ),
      child: PressScale(
        scale: 0.985,
        child: Material(
          color: colorScheme.surfaceContainer,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Get.toNamed('/settingsSearch'),
            customBorder: shape,
            child: SizedBox(
              height: Style.controlHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '搜索设置',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.7,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
