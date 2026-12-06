import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'about_screen.dart';
import 'backup.dart';
import 'core.dart';
import 'login_screen.dart';
import 'notifications.dart';
import 'settings.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _exportBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await BackupService.instance.shareBackup();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }

  Future<void> _importBackup() async {
    final messenger = ScaffoldMessenger.of(context);
    Uint8List? bytes;
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.any,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final f = result.files.first;
      if (f.bytes != null) {
        bytes = f.bytes;
      } else if (f.path != null) {
        bytes = await File(f.path!).readAsBytes();
      }
      if (bytes == null) {
        messenger.showSnackBar(const SnackBar(content: Text('读取文件失败')));
        return;
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('选择文件失败：$e')));
      return;
    }

    if (!mounted) return;
    final mode = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入备份'),
        content: const Text(
          '选择导入方式：\n\n'
          '· 合并：保留现有数据，同名单词按备份覆盖\n'
          '· 覆盖：清空现有生词本/已背本后再导入',
          style: TextStyle(fontSize: 13, height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('合并'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('覆盖'),
          ),
        ],
      ),
    );
    if (mode == null || !mounted) return;

    try {
      final r = await BackupService.instance.restore(bytes, replace: mode);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('导入完成'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('备份导出时间：${r.exportedAt.isEmpty ? '未知' : r.exportedAt}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              if (r.appVersion.isNotEmpty)
                Text('备份来自版本：${r.appVersion}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              const SizedBox(height: 12),
              Text('登录态：${r.accountRestored ? '已恢复' : '未包含'}'),
              Text('生词本/已背本：${r.builtinWords} 条记录'),
              Text('本地单词本：${r.localBooks} 本'),
              const SizedBox(height: 12),
              const Text(
                '设置与账号已立即生效，部分界面需要重启应用后完全刷新。',
                style: TextStyle(fontSize: 12, color: Colors.grey, height: 1.5),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('好')),
          ],
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('导入失败：$e')));
    }
  }

  Future<void> _pickReminderTime() async {
    final r = ReminderService.instance;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: r.hour, minute: r.minute),
    );
    if (picked == null) return;
    await r.setTime(picked.hour, picked.minute);
    if (mounted) setState(() {});
  }

  Future<void> _toggleReminder(bool value) async {
    final r = ReminderService.instance;
    await r.setEnabled(value);
    if (!mounted) return;
    setState(() {});
    if (value) {
      final ok = await r.canSchedule();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok
              ? '已开启，每天 ${r.timeLabel} 提醒你复习'
              : '通知权限未开启，请到系统设置里允许通知'),
        ),
      );
    }
  }

  Future<void> _showDebug(BuildContext context) async {
    final api = YoudaoApi();
    String text;
    try {
      text = await api.debugReport();
    } catch (e) {
      text = '采集失败：$e';
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('调试信息'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(text, style: const TextStyle(fontSize: 11, height: 1.4)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  Future<void> _logout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('会清除本机保存的 Cookie，重新登录后单词不受影响。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('退出')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await SessionStore.clear();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nick = SessionStore.nickname ?? '';

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _SectionTitle('复习提醒'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: const Text('每日背单词提醒'),
                  subtitle: Text(
                    ReminderService.instance.enabled
                        ? '每天 ${ReminderService.instance.timeLabel} 通知你复习生词本'
                        : '开启后每天固定时间提醒你背单词',
                  ),
                  value: ReminderService.instance.enabled,
                  onChanged: _toggleReminder,
                ),
                const Divider(height: 1),
                ListTile(
                  enabled: ReminderService.instance.enabled,
                  leading: const Icon(Icons.schedule),
                  title: const Text('提醒时间'),
                  trailing: Text(
                    ReminderService.instance.timeLabel,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: ReminderService.instance.enabled
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                    ),
                  ),
                  onTap: ReminderService.instance.enabled ? _pickReminderTime : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionTitle('外观'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.brightness_6_outlined),
                  title: const Text('主题模式'),
                  subtitle: Text(AppSettings.instance.themeModeLabel),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
                        ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                        ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                      ],
                      selected: {AppSettings.instance.themeMode},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) =>
                          AppSettings.instance.setThemeMode(s.first),
                    ),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('主题色'),
                  subtitle: const Text('选一个你喜欢的强调色'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 12,
                    children: [
                      for (final value in AppSettings.palette)
                        _ColorDot(
                          value: value,
                          selected: AppSettings.instance.seed == value,
                          onTap: () => AppSettings.instance.setSeed(value),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionTitle('账号'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    child: Icon(Icons.person_outline,
                        color: theme.colorScheme.onPrimaryContainer),
                  ),
                  title: Text(nick.isEmpty ? '已登录' : nick),
                  subtitle: const Text('有道账号'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: const Text('复制 Cookie'),
                  subtitle: const Text('复制到剪贴板，可用于调试或迁移登录态'),
                  onTap: () async {
                    final cookie = SessionStore.cookie ?? '';
                    if (cookie.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('当前没有保存 Cookie，请先登录')),
                      );
                      return;
                    }
                    await Clipboard.setData(ClipboardData(text: cookie));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Cookie 已复制到剪贴板')),
                    );
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.bug_report_outlined),
                  title: const Text('调试信息'),
                  subtitle: const Text('接口返回、Cookie 名称，排错用'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showDebug(context),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: Icon(Icons.logout, color: theme.colorScheme.error),
                  title: Text('退出登录 / 切换账号',
                      style: TextStyle(color: theme.colorScheme.error)),
                  onTap: () => _logout(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionTitle('数据备份'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: const Text('导出备份'),
                  subtitle: const Text('账号登录态、本地单词本、生词本/已背本、设置'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _exportBackup,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: const Text('导入备份'),
                  subtitle: const Text('从 .json 备份文件恢复（会先询问合并或覆盖）'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _importBackup,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _SectionTitle('关于'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('关于本应用'),
                  subtitle: Text('版本 $kAppVersion ｜ 作者 $kAppAuthor'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AboutScreen()),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.value, required this.selected, required this.onTap});

  final int value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: Color(value),
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.onSurface
                : Colors.transparent,
            width: 2.5,
          ),
        ),
        child: selected
            ? const Icon(Icons.check, color: Colors.white, size: 20)
            : null,
      ),
    );
  }
}
