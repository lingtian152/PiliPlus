import 'package:PiliPlus/common/theme/app_theme.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/dialog/app_dialog.dart';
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
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Icon, Icons;

class _SettingsModel {
  final SettingType type;
  final String? subtitle;
  final Icon icon;

  const _SettingsModel({
    required this.type,
    this.subtitle,
    required this.icon,
  });
}

class SettingPage extends StatefulWidget {
  const SettingPage({super.key});

  @override
  State<SettingPage> createState() => _SettingPageState();
}

class _SettingPageState extends State<SettingPage> {
  late SettingType _type = .privacySetting;
  final RxBool _noAccount = Accounts.account.isEmpty.obs;
  late bool _isPortrait;
  late AppPalette palette;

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
    _SettingsModel(
      type: .about,
      icon: Icon(Icons.info_outline),
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    palette = AppTheme.of(context);
    _isPortrait = MediaQuery.isPortraitOf(context);
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: Container(
        height: 56,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(bottom: BorderSide(color: palette.divider)),
        ),
        child: Text(
          _isPortrait ? '设置' : _type.title,
          style: TextStyle(color: palette.text, fontSize: 18, fontWeight: FontWeight.w600),
        ),
      ),
      body: ViewSafeArea(
        child: _isPortrait
            ? _buildList(palette)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: _buildList(palette),
                  ),
                  Container(width: 1, color: palette.divider),
                  Expanded(
                    flex: 6,
                    child: switch (_type) {
                      .webdavSetting => const WebDavSettingPage(
                        showAppBar: false,
                      ),
                      .about => const AboutPage(showAppBar: false),
                      _ => CommonSetting(settingType: _type, showAppBar: false),
                    },
                  ),
                ],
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
    if (_isPortrait) {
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

  Widget _buildList(AppPalette palette) {
    final padding = MediaQuery.viewPaddingOf(context);
    return ListView(
      padding: EdgeInsets.only(bottom: padding.bottom + 100),
      children: [
        _buildSearchItem(palette),
        ..._items
            .take(_items.length - 1)
            .map(
              (item) => _settingRow(
                palette: palette,
                icon: item.icon,
                title: item.type.title,
                subtitle: item.subtitle,
                selected: item.type == _type && !_isPortrait,
                onTap: () => _toPage(item.type),
              ),
            ),
        _settingRow(
          palette: palette,
          icon: const Icon(Icons.switch_account_outlined),
          title: '切换账号',
          onTap: () => LoginPageController.switchAccountDialog(context),
        ),
        Obx(
          () => _noAccount.value
              ? const SizedBox.shrink()
              : _settingRow(
                  palette: palette,
                  icon: const Icon(Icons.logout_outlined),
                  title: '退出登录',
                  onTap: () => _logoutDialog(context),
                ),
        ),
        _settingRow(
          palette: palette,
          icon: _items.last.icon,
          title: _items.last.type.title,
          selected: _items.last.type == _type && !_isPortrait,
          onTap: () => _toPage(_items.last.type),
        ),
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
    final result = await showAppDialog<Set<LoginAccount>>(
      context: context,
      builder: (context) => MultiSelectDialog<LoginAccount>(
        title: '选择要登出的账号uid',
        initValues: const Iterable.empty(),
        values: {
          for (final i in Accounts.account.values) i: i.mid.toString(),
        },
      ),
    );
    if (!context.mounted || result == null || result.isEmpty) return;

    showAppDialog<void>(
      context: context,
      builder: (context) => AppDialog(
        title: const Text('提示'),
        content: Text(
          "确认要退出以下账号登录吗\n\n${result.map((i) => i.mid).join('\n')}",
        ),
        actions: [
          AppDialogAction(label: '点错了', onPressed: Get.back),
          AppDialogAction(
            label: '仅登出',
            color: palette.error,
            onPressed: () {
              Get.back();
              _removeAccounts(result);
            },
          ),
          AppDialogAction(
            label: '确认',
            isPrimary: true,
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
          ),
        ],
      ),
    );
  }

  Widget _settingRow({
    required AppPalette palette,
    required Widget icon,
    required String title,
    String? subtitle,
    bool selected = false,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: subtitle == null ? title : '$title，$subtitle',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            color: selected ? palette.primary.withValues(alpha: 0.08) : null,
            border: Border(
              left: BorderSide(
                color: selected ? palette.primary : const Color(0x00000000),
                width: 3,
              ),
              bottom: BorderSide(color: palette.divider, width: 0.6),
            ),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppDesign.space5,
            vertical: AppDesign.space4,
          ),
          child: Row(
            children: [
              IconTheme(
                data: IconThemeData(
                  color: selected ? palette.primary : palette.textSecondary,
                  size: 21,
                ),
                child: icon,
              ),
              const SizedBox(width: AppDesign.space5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: palette.text,
                        fontSize: AppDesign.textBody,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: AppDesign.space2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: AppDesign.textSmall,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: palette.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchItem(AppPalette palette) => Padding(
    padding: const EdgeInsets.only(
      left: 16,
      right: 16,
      bottom: 8,
    ),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Get.toNamed('/settingsSearch'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.surfaceSunken,
          borderRadius: BorderRadius.circular(AppDesign.radiusSmall),
          border: Border.all(color: palette.border),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppDesign.space3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.search, size: 18, color: palette.textSecondary),
              Text(' 搜索', style: TextStyle(color: palette.textSecondary, height: 1)),
            ],
          ),
        ),
      ),
    ),
  );
}
