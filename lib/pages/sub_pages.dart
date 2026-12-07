import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/transfer_engine.dart';
import '../widgets/hover_widgets.dart';

IconData iconForFileName(String name) {
  switch (TransferEngine.classifyFile(name)) {
    case FileCategory.image:
      return Icons.image_rounded;
    case FileCategory.video:
      return Icons.movie_rounded;
    case FileCategory.document:
      return name.toLowerCase().endsWith('.pdf')
          ? Icons.picture_as_pdf_rounded
          : Icons.description_rounded;
    case FileCategory.archive:
      return Icons.folder_zip_rounded;
    case FileCategory.other:
      final l = name.toLowerCase();
      if (l.endsWith('.apk') || l.endsWith('.exe')) {
        return Icons.install_mobile_rounded;
      }
      return Icons.insert_drive_file_rounded;
    case FileCategory.all:
      return Icons.folder_rounded;
  }
}

Color badgeColorForFile(String name) {
  switch (TransferEngine.classifyFile(name)) {
    case FileCategory.image:
      return const Color(0xFF4C8DFF);
    case FileCategory.video:
      return const Color(0xFFFF8A3D);
    case FileCategory.document:
      return const Color(0xFFE5484D);
    case FileCategory.archive:
      return const Color(0xFFF5A623);
    case FileCategory.other:
      return const Color(0xFF8B5CF6);
    case FileCategory.all:
      return HoverColors.primary;
  }
}

Future<void> exportWithFeedback(
    BuildContext context, TransferEngine engine, SavedFileEntry entry) async {
  try {
    final dest = await engine.exportSavedFile(entry);
    if (dest == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已导出到指定位置: $dest')),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('导出失败: $e')),
    );
  }
}

Future<void> previewSavedFileDialog(
    BuildContext context, TransferEngine engine, SavedFileEntry entry) async {
  final lower = entry.name.toLowerCase();
  final isImage = entry.category == FileCategory.image;
  final isText = lower.endsWith('.txt') ||
      lower.endsWith('.json') ||
      lower.endsWith('.md') ||
      lower.endsWith('.log') ||
      lower.endsWith('.csv') ||
      lower.endsWith('.xml') ||
      lower.endsWith('.yaml') ||
      lower.endsWith('.yml') ||
      lower.endsWith('.dart') ||
      lower.endsWith('.py') ||
      lower.endsWith('.js') ||
      lower.endsWith('.html') ||
      lower.endsWith('.css') ||
      lower.endsWith('.ini');

  if (isImage && context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 460, maxWidth: 680),
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 5.0,
                child: Image.file(entry.file, fit: BoxFit.contain),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      exportWithFeedback(context, engine, entry);
                    },
                    icon: const Icon(Icons.save_alt_rounded, size: 18),
                    label: const Text('导出到指定目录'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return;
  }

  if (isText) {
    // 安全读取前 256KB，防止大日志文件卡顿
    final raf = await entry.file.open(mode: FileMode.read);
    final bytes = await raf.read(256 * 1024);
    await raf.close();
    final content = utf8.decode(bytes, allowMalformed: true);
    final truncated = entry.size > 256 * 1024;
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: SelectableText(
              truncated ? '$content\n\n...(仅预览前 256 KB)' : content,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: content));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制文本内容')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: const Text('复制'),
          ),
          TextButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              exportWithFeedback(context, engine, entry);
            },
            icon: const Icon(Icons.save_alt_rounded, size: 17),
            label: const Text('导出到指定目录'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    return;
  }

  // PDF / 视频 / 音频 / Office / APK 等其他格式：直接调用系统关联程序/浏览器预览打开
  final opened = await engine.openFileExternally(entry);
  if (opened || !context.mounted) return;

  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(entry.name),
      content: Text(
        '大小: ${engine.formatBytes(entry.size)}\n'
        '位置: ${entry.file.path}\n\n'
        '未找到可直接预览该格式的外部应用，可导出到指定目录后查看。',
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Navigator.pop(ctx);
            exportWithFeedback(context, engine, entry);
          },
          icon: const Icon(Icons.save_alt_rounded, size: 18),
          label: const Text('导出到指定目录'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}

Future<void> showSendTextDialog(BuildContext context, TransferEngine engine,
    {String? initialText}) async {
  final ctrl = TextEditingController(text: initialText ?? '');
  int charCount = ctrl.text.length;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.text_fields_rounded, color: HoverColors.primary),
            SizedBox(width: 8),
            Text('发送纯文本 / 剪贴板'),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '目标: ${engine.displayTargetName} (${engine.selectedIp ?? "未连接"})',
                style: TextStyle(
                  fontSize: 12,
                  color: HoverColors.mutedOf(ctx),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                maxLines: 6,
                minLines: 4,
                autofocus: true,
                onChanged: (v) => setDlgState(() => charCount = v.length),
                decoration: InputDecoration(
                  hintText: '输入或粘贴要发送的文字、链接、代码片段...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$charCount 字',
                    style: TextStyle(
                      fontSize: 12,
                      color: HoverColors.mutedOf(ctx),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          final data = await Clipboard.getData('text/plain');
                          final clip = data?.text ?? '';
                          if (clip.isNotEmpty) {
                            ctrl.text = clip;
                            ctrl.selection = TextSelection.collapsed(
                                offset: clip.length);
                            setDlgState(() => charCount = clip.length);
                          }
                        },
                        icon: const Icon(Icons.content_paste_rounded, size: 17),
                        label: const Text('粘贴剪贴板'),
                      ),
                      TextButton(
                        onPressed: () {
                          ctrl.clear();
                          setDlgState(() => charCount = 0);
                        },
                        child: const Text('清空'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton.icon(
            onPressed: charCount == 0
                ? null
                : () async {
                    final text = ctrl.text;
                    await engine.saveTextAsFile(text);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已保存为 .txt 文件到 App 内')),
                      );
                    }
                  },
            icon: const Icon(Icons.save_outlined, size: 17),
            label: const Text('存为 .txt'),
          ),
          FilledButton.icon(
            onPressed: charCount == 0
                ? null
                : () async {
                    final text = ctrl.text;
                    final ok = await engine.sendText(text);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(ok
                              ? '已极速发送文本 ($charCount 字)'
                              : engine.statusLog),
                        ),
                      );
                    }
                  },
            icon: const Icon(Icons.send_rounded, size: 17),
            label: const Text('立即发送'),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
}

// ============================================================================
// 1. 传输任务页（进行中 / 已完成 / 失败 / 纯文本）
// ============================================================================
class TransferTasksPage extends StatefulWidget {
  final TransferEngine engine;

  const TransferTasksPage({super.key, required this.engine});

  @override
  State<TransferTasksPage> createState() => _TransferTasksPageState();
}

class _TransferTasksPageState extends State<TransferTasksPage> {
  int _tab = 0; // 0: 进行中, 1: 已完成, 2: 失败, 3: 纯文本

  @override
  Widget build(BuildContext context) {
    final eng = widget.engine;
    final activeCount = (eng.isSending || eng.activeReceives > 0) ? 1 : 0;
    final doneList = eng.transferHistory.where((t) => t.success).toList();
    final failList = eng.transferHistory.where((t) => !t.success).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '传输任务',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: HoverColors.titleOf(context),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => showSendTextDialog(context, eng),
                        icon: const Icon(Icons.text_fields_rounded, size: 18),
                        label: const Text('发纯文本'),
                      ),
                      const SizedBox(width: 8),
                      GradientActionButton(
                        label: '发送文件',
                        icon: Icons.upload_rounded,
                        height: 38,
                        onPressed: eng.isSending ? null : eng.pickAndSendFiles,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _SegmentedTabBar(
                labels: [
                  '进行中 ($activeCount)',
                  '已完成 (${doneList.length})',
                  '失败 (${failList.length})',
                  '纯文本 (${eng.textMessages.length})',
                ],
                selectedIndex: _tab,
                onChanged: (i) => setState(() => _tab = i),
              ),
              const SizedBox(height: 14),
              if (_tab == 0)
                _buildOngoingSection(context, eng, activeCount)
              else if (_tab == 1)
                _buildHistoryList(context, eng, doneList, emptyText: '暂无已完成任务')
              else if (_tab == 2)
                _buildHistoryList(context, eng, failList, emptyText: '暂无失败记录')
              else
                _buildTextMessagesList(context, eng),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: _tab == 3
                        ? (eng.textMessages.isEmpty
                            ? null
                            : eng.clearTextMessages)
                        : (eng.transferHistory.isEmpty
                            ? null
                            : eng.clearHistory),
                    icon: const Icon(Icons.cleaning_services_outlined, size: 17),
                    label: Text(_tab == 3 ? '清空文本记录' : '全部清除'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTextMessagesList(BuildContext context, TransferEngine eng) {
    if (eng.textMessages.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            '暂无纯文本消息，点击右上角「发纯文本」即可互传文字',
            style: TextStyle(color: HoverColors.mutedOf(context)),
          ),
        ),
      );
    }
    return Column(
      children: [
        for (final msg in eng.textMessages)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: HoverColors.pillBlueBg(context).withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    StatusPill(
                      text: msg.isOutgoing
                          ? '发给 ${msg.peerName}'
                          : '来自 ${msg.peerName}',
                      bgColor: msg.isOutgoing
                          ? HoverColors.pillBlueBg(context)
                          : HoverColors.pillGreenBg(context),
                      fgColor: msg.isOutgoing
                          ? HoverColors.primary
                          : HoverColors.pillGreenFg(context),
                    ),
                    Text(
                      '${msg.timestamp.hour.toString().padLeft(2, '0')}:${msg.timestamp.minute.toString().padLeft(2, '0')}:${msg.timestamp.second.toString().padLeft(2, '0')}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: HoverColors.mutedOf(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SelectableText(
                  msg.text,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: HoverColors.titleOf(context),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: msg.text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制到剪贴板')),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('复制'),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final entry = await eng.saveTextAsFile(msg.text);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text('已保存到 App 内: ${entry.name}')),
                          );
                        }
                      },
                      icon: const Icon(Icons.save_alt_rounded, size: 16),
                      label: const Text('存为 .txt'),
                    ),
                    TextButton.icon(
                      onPressed: () => showSendTextDialog(context, eng,
                          initialText: msg.text),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: const Text('转发'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildOngoingSection(
      BuildContext context, TransferEngine eng, int activeCount) {
    if (activeCount == 0 && eng.currentFileName.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            '当前没有进行中的传输任务',
            style: TextStyle(color: HoverColors.mutedOf(context)),
          ),
        ),
      );
    }

    final progress = eng.totalBytes > 0
        ? (eng.transferredBytes / eng.totalBytes).clamp(0.0, 1.0)
        : 0.0;
    final name =
        eng.currentFileName.isEmpty ? '传输队列' : eng.currentFileName;
    final badgeColor = badgeColorForFile(name);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: HoverColors.pillBlueBg(context).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(iconForFileName(name), color: badgeColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: HoverColors.titleOf(context),
                      ),
                    ),
                    Text(
                      '${eng.formatBytes(eng.transferredBytes)} / ${eng.formatBytes(eng.totalBytes)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: HoverColors.mutedOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '${eng.speedMBps.toStringAsFixed(1)} MB/s',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: HoverColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(value: progress, minHeight: 7),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                eng.transferLabel,
                style: TextStyle(
                    fontSize: 12, color: HoverColors.mutedOf(context)),
              ),
              Text(
                '剩余 ${eng.etaText}',
                style: TextStyle(
                    fontSize: 12, color: HoverColors.mutedOf(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryList(
    BuildContext context,
    TransferEngine eng,
    List<TransferTaskRecord> items, {
    required String emptyText,
  }) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(emptyText,
              style: TextStyle(color: HoverColors.mutedOf(context))),
        ),
      );
    }
    return Column(
      children: [
        for (final rec in items)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: badgeColorForFile(rec.fileName).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                iconForFileName(rec.fileName),
                color: badgeColorForFile(rec.fileName),
                size: 19,
              ),
            ),
            title: Text(
              rec.fileName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: HoverColors.titleOf(context),
              ),
            ),
            subtitle: Text(
              '${rec.isUpload ? "发送" : "接收"} · ${eng.formatBytes(rec.totalBytes)} · '
              '${rec.avgMBps.toStringAsFixed(1)} MB/s · ${rec.durationSec.toStringAsFixed(1)}s',
              style:
                  TextStyle(fontSize: 11.5, color: HoverColors.mutedOf(context)),
            ),
            trailing: StatusPill(
              text: rec.success ? '已完成' : '失败',
              bgColor:
                  rec.success ? null : const Color(0xFFFFEBEE),
              fgColor: rec.success ? null : Colors.red,
            ),
          ),
      ],
    );
  }
}

// ============================================================================
// 2. 文件管理页（桌面左侧分类 + 右侧表格；移动端分类汇总卡 + 列表）
// ============================================================================
class FileManagerPage extends StatefulWidget {
  final TransferEngine engine;
  final bool isDesktop;

  const FileManagerPage(
      {super.key, required this.engine, required this.isDesktop});

  @override
  State<FileManagerPage> createState() => _FileManagerPageState();
}

class _FileManagerPageState extends State<FileManagerPage> {
  FileCategory _selectedCat = FileCategory.all;
  bool _mobileShowCategories = true;
  String _query = '';

  static const _categories = [
    (FileCategory.all, '全部文件', Icons.folder_copy_rounded, Color(0xFF5B7CFA)),
    (FileCategory.image, '图片', Icons.image_rounded, Color(0xFF4C8DFF)),
    (FileCategory.video, '视频', Icons.movie_rounded, Color(0xFFFF8A3D)),
    (FileCategory.document, '文档', Icons.description_rounded, Color(0xFFE5484D)),
    (FileCategory.archive, '压缩包', Icons.folder_zip_rounded, Color(0xFFF5A623)),
    (FileCategory.other, '其他', Icons.widgets_rounded, Color(0xFF8B5CF6)),
  ];

  List<SavedFileEntry> get _filteredFiles {
    final q = _query.trim().toLowerCase();
    return widget.engine.savedFiles.where((f) {
      if (_selectedCat != FileCategory.all && f.category != _selectedCat) {
        return false;
      }
      if (q.isNotEmpty && !f.name.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final eng = widget.engine;
    if (widget.isDesktop) {
      return _buildDesktopFiles(context, eng);
    }
    return _buildMobileFiles(context, eng);
  }

  Widget _buildDesktopFiles(BuildContext context, TransferEngine eng) {
    final list = _filteredFiles;
    return GlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                '文件管理',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: HoverColors.titleOf(context),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    hintText: '搜索 App 内文件...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (Platform.isWindows)
                IconButton(
                  icon: const Icon(Icons.folder_open_rounded),
                  tooltip: '在资源管理器中打开目录',
                  onPressed: eng.openWindowsSaveFolder,
                ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: '刷新',
                onPressed: eng.loadSavedFiles,
              ),
              const SizedBox(width: 6),
              GradientActionButton(
                label: '上传',
                icon: Icons.cloud_upload_rounded,
                height: 40,
                onPressed: eng.isSending ? null : eng.pickAndSendFiles,
              ),
            ],
          ),
          const Divider(height: 22),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 175,
                  child: ListView(
                    children: [
                      for (final (cat, label, icon, color) in _categories)
                        ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          selected: _selectedCat == cat,
                          selectedTileColor:
                              HoverColors.pillBlueBg(context),
                          leading: Icon(icon, size: 19, color: color),
                          title: Text(
                            label,
                            style: TextStyle(
                              fontWeight: _selectedCat == cat
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                          trailing: Text(
                            '${eng.countForCategory(cat)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: HoverColors.mutedOf(context),
                            ),
                          ),
                          onTap: () => setState(() => _selectedCat = cat),
                        ),
                    ],
                  ),
                ),
                const VerticalDivider(width: 24),
                Expanded(
                  child: list.isEmpty
                      ? Center(
                          child: Text(
                            '当前分类下暂无文件',
                            style:
                                TextStyle(color: HoverColors.mutedOf(context)),
                          ),
                        )
                      : ListView.builder(
                          itemCount: list.length,
                          itemBuilder: (ctx, i) =>
                              _FileRowTile(engine: eng, entry: list[i]),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileFiles(BuildContext context, TransferEngine eng) {
    final list = _filteredFiles;
    return ListView(
      padding: const EdgeInsets.only(bottom: 18),
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      if (!_mobileShowCategories)
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new_rounded,
                              size: 18),
                          onPressed: () => setState(() {
                            _mobileShowCategories = true;
                            _selectedCat = FileCategory.all;
                          }),
                        ),
                      Text(
                        _mobileShowCategories
                            ? '文件管理'
                            : _categories
                                .firstWhere((c) => c.$1 == _selectedCat)
                                .$2,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: HoverColors.titleOf(context),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => setState(() =>
                            _mobileShowCategories = !_mobileShowCategories),
                        child: Text(_mobileShowCategories ? '全部列表' : '分类视图'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_circle_rounded,
                            color: HoverColors.primary, size: 26),
                        tooltip: '发送任意文件',
                        onPressed: eng.isSending ? null : eng.pickAndSendFiles,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                onChanged: (v) => setState(() {
                  _query = v;
                  if (v.isNotEmpty) _mobileShowCategories = false;
                }),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: const Icon(Icons.search_rounded, size: 19),
                  hintText: '搜索文件...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (_mobileShowCategories) ...[
                for (final (cat, label, icon, color) in _categories.skip(1))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: color, size: 22),
                    ),
                    title: Text(
                      label,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: HoverColors.titleOf(context),
                      ),
                    ),
                    subtitle: Text('${eng.countForCategory(cat)} 个文件'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          eng.formatBytes(eng.bytesForCategory(cat)),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: HoverColors.mutedOf(context),
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    onTap: () => setState(() {
                      _selectedCat = cat;
                      _mobileShowCategories = false;
                    }),
                  ),
              ] else if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text('暂无文件',
                        style: TextStyle(color: HoverColors.mutedOf(context))),
                  ),
                )
              else
                for (final entry in list) _FileRowTile(engine: eng, entry: entry),
            ],
          ),
        ),
      ],
    );
  }
}

class _FileRowTile extends StatelessWidget {
  final TransferEngine engine;
  final SavedFileEntry entry;

  const _FileRowTile({required this.engine, required this.entry});

  @override
  Widget build(BuildContext context) {
    final dt = entry.modified;
    final timeStr =
        '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final color = badgeColorForFile(entry.name);

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(iconForFileName(entry.name), color: color, size: 20),
      ),
      title: Text(
        entry.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: HoverColors.titleOf(context),
        ),
      ),
      subtitle: Text(
        '${engine.formatBytes(entry.size)} · $timeStr',
        style: TextStyle(fontSize: 11.5, color: HoverColors.mutedOf(context)),
      ),
      onTap: () => previewSavedFileDialog(context, engine, entry),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.visibility_rounded, size: 19),
            tooltip: '在线预览 / 打开',
            onPressed: () => previewSavedFileDialog(context, engine, entry),
          ),
          IconButton(
            icon: const Icon(Icons.save_alt_rounded, size: 19),
            tooltip: '导出到指定目录',
            onPressed: () => exportWithFeedback(context, engine, entry),
          ),
          IconButton(
            icon: const Icon(Icons.send_rounded, size: 18),
            tooltip: '转发到当前设备',
            onPressed: engine.isSending || engine.selectedIp == null
                ? null
                : () => engine.sendFileList(engine.selectedIp!, [entry.file]),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, size: 19),
            tooltip: '删除',
            onPressed: () => engine.deleteSavedFile(entry),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. 网络测速页（下载测速 / 上传测速切换 + Ping 延迟 + 丢包率）
// ============================================================================
class SpeedTestPage extends StatefulWidget {
  final TransferEngine engine;

  const SpeedTestPage({super.key, required this.engine});

  @override
  State<SpeedTestPage> createState() => _SpeedTestPageState();
}

class _SpeedTestPageState extends State<SpeedTestPage> {
  int _mode = 0; // 0: 下载测速, 1: 上传测速

  @override
  Widget build(BuildContext context) {
    final eng = widget.engine;
    final displaySpeed = _mode == 0
        ? (eng.downloadMBps > 0 ? eng.downloadMBps : eng.speedMBps)
        : (eng.uploadMBps > 0 ? eng.uploadMBps : eng.speedMBps);

    return ListView(
      padding: const EdgeInsets.only(bottom: 18),
      children: [
        GlassCard(
          child: Column(
            children: [
              Text(
                '网络测速',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: HoverColors.titleOf(context),
                ),
              ),
              const SizedBox(height: 12),
              _SegmentedTabBar(
                labels: const ['下载测速', '上传测速'],
                selectedIndex: _mode,
                onChanged: (i) => setState(() => _mode = i),
              ),
              const SizedBox(height: 20),
              SpeedGaugeWidget(speedMBps: displaySpeed, size: 176),
              const SizedBox(height: 10),
              Text(
                'Ping ${eng.latencyMs ?? "--"}ms  |  丢包率 ${eng.packetLossPercent}%',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: HoverColors.mutedOf(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '目标: ${eng.displayTargetName} (${eng.selectedIp ?? "未连接"})',
                style: TextStyle(
                  fontSize: 12,
                  color: HoverColors.mutedOf(context),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: 220,
                child: GradientActionButton(
                  label: eng.isSpeedTesting ? '测速中...' : '开始测速',
                  icon: Icons.rocket_launch_rounded,
                  onPressed: eng.isTransferring
                      ? null
                      : () => eng.runNetworkSpeedTest(
                          downloadOnly: _mode == 0),
                ),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: eng.isTransferring
                    ? null
                    : () => eng.runNetworkSpeedTest(),
                child: const Text('一键双向全测（下载 + 上传）'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// 4. 设备管理页（在线/离线状态 + 手动连接弹窗 + 刷新）
// ============================================================================
class DevicesPage extends StatelessWidget {
  final TransferEngine engine;

  const DevicesPage({super.key, required this.engine});

  @override
  Widget build(BuildContext context) {
    final allPeers = engine.peers.values.toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));

    return ListView(
      padding: const EdgeInsets.only(bottom: 18),
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '设备管理',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: HoverColors.titleOf(context),
                    ),
                  ),
                  StatusPill(
                    text: engine.autoDiscoveryEnabled ? '自动发现已开启' : '自动发现已暂停',
                    showDot: true,
                    bgColor: engine.autoDiscoveryEnabled
                        ? null
                        : const Color(0xFFFFF3E0),
                    fgColor: engine.autoDiscoveryEnabled
                        ? null
                        : const Color(0xFFE65100),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '本机物理 IP: ${engine.localIps.isEmpty ? "无" : engine.localIps.join(" | ")}',
                style: TextStyle(
                  fontSize: 12,
                  color: HoverColors.mutedOf(context),
                ),
              ),
              const Divider(height: 20),
              if (allPeers.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      '暂未发现设备，请确保双端连在同一 Wi-Fi 或热点',
                      style: TextStyle(color: HoverColors.mutedOf(context)),
                    ),
                  ),
                )
              else
                for (final p in allPeers)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: HoverColors.pillBlueBg(context),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.devices_rounded,
                        color: p.isOnline
                            ? HoverColors.primary
                            : HoverColors.mutedOf(context),
                      ),
                    ),
                    title: Text(
                      p.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: HoverColors.titleOf(context),
                      ),
                    ),
                    subtitle: Text(
                      '${p.ip} · ${p.isOnline ? "在线" : "离线"}',
                      style: TextStyle(
                        fontSize: 12,
                        color: HoverColors.mutedOf(context),
                      ),
                    ),
                    trailing: engine.selectedIp == p.ip && p.isOnline
                        ? const StatusPill(text: '已连接', showDot: true)
                        : OutlinedButton(
                            onPressed: () => engine.selectPeer(p.ip),
                            child: const Text('连接'),
                          ),
                    onTap: () => engine.selectPeer(p.ip),
                  ),
              const Divider(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _showManualConnectDialog(context),
                      icon: const Icon(Icons.link_rounded, size: 18),
                      label: const Text('手动连接'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientActionButton(
                      label: '刷新设备',
                      icon: Icons.radar_rounded,
                      height: 42,
                      onPressed: engine.triggerImmediateDiscovery,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showManualConnectDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    final ip = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动输入对端 IP'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            hintText: '例如 192.168.137.1 或 10.170.98.186',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('连接'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (ip != null && ip.isNotEmpty) {
      engine.selectPeer(ip);
    }
  }
}

// ============================================================================
// 5. 设置与关于页（桌面分栏设置 + 移动端分组设置 + 主题切换）
// ============================================================================
class SettingsPage extends StatefulWidget {
  final TransferEngine engine;
  final bool isDesktop;
  final VoidCallback onShowWelcome;

  const SettingsPage({
    super.key,
    required this.engine,
    required this.isDesktop,
    required this.onShowWelcome,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _section = 0; // 0: 通用, 1: 传输设置, 2: 外观主题, 3: 关于

  @override
  Widget build(BuildContext context) {
    final eng = widget.engine;
    if (!widget.isDesktop) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 18),
        children: [
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '设置',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: HoverColors.titleOf(context),
                  ),
                ),
                const SizedBox(height: 10),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('App 内接收目录'),
                  subtitle: Text(eng.saveDirPath,
                      style: const TextStyle(fontSize: 12)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('自动发现设备'),
                  subtitle: const Text('UDP .255 广播 + TCP 快速探测'),
                  value: eng.autoDiscoveryEnabled,
                  onChanged: eng.setAutoDiscovery,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('小文件 3 并发极速队列'),
                  subtitle: const Text('≤50MB 并发发送，>50MB 独占通道'),
                  value: eng.highConcurrencyEnabled,
                  onChanged: eng.setHighConcurrency,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('主题模式'),
                  trailing: DropdownButton<ThemeMode>(
                    value: eng.themeMode,
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(
                          value: ThemeMode.system, child: Text('跟随系统')),
                      DropdownMenuItem(
                          value: ThemeMode.light, child: Text('浅色')),
                      DropdownMenuItem(
                          value: ThemeMode.dark, child: Text('深色')),
                    ],
                    onChanged: (m) {
                      if (m != null) eng.setThemeMode(m);
                    },
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('查看深色引导页'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: widget.onShowWelcome,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildAboutCard(context),
        ],
      );
    }

    const sections = [
      (0, Icons.tune_rounded, '通用与网络'),
      (1, Icons.bolt_rounded, '传输设置'),
      (2, Icons.palette_outlined, '外观主题'),
      (3, Icons.info_outline_rounded, '关于 HoverDrop'),
    ];

    return GlassCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 170,
            child: Column(
              children: [
                for (final (idx, icon, label) in sections)
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: _section == idx,
                    selectedTileColor: HoverColors.pillBlueBg(context),
                    leading: Icon(icon, size: 18),
                    title: Text(label),
                    onTap: () => setState(() => _section = idx),
                  ),
              ],
            ),
          ),
          const VerticalDivider(width: 24),
          Expanded(
            child: switch (_section) {
              0 => ListView(
                  shrinkWrap: true,
                  children: [
                    SwitchListTile(
                      title: const Text('自动发现同一局域网/热点设备'),
                      value: eng.autoDiscoveryEnabled,
                      onChanged: eng.setAutoDiscovery,
                    ),
                    ListTile(
                      title: const Text('接收路径'),
                      subtitle: Text(eng.saveDirPath),
                      trailing: OutlinedButton.icon(
                        onPressed: eng.openWindowsSaveFolder,
                        icon: const Icon(Icons.folder_open_rounded, size: 17),
                        label: const Text('打开文件夹'),
                      ),
                    ),
                    ListTile(
                      title: const Text('本机名称与 IPv4'),
                      subtitle: Text(
                        '${Platform.localHostname} · ${eng.localIps.join(" | ")}',
                      ),
                    ),
                  ],
                ),
              1 => ListView(
                  shrinkWrap: true,
                  children: [
                    SwitchListTile(
                      title: const Text('小文件 3 并发队列'),
                      subtitle: const Text('大幅提升多图/多文档批量互传速度'),
                      value: eng.highConcurrencyEnabled,
                      onChanged: eng.setHighConcurrency,
                    ),
                    const ListTile(
                      title: Text('缓冲区与协议调优'),
                      subtitle: Text(
                        '1 MB 双缓冲异步落盘 · TCP_NODELAY · Content-Length 直传 · DIRECT 绕过 VPN 代理',
                      ),
                    ),
                  ],
                ),
              2 => ListView(
                  shrinkWrap: true,
                  children: [
                    RadioGroup<ThemeMode>(
                      groupValue: eng.themeMode,
                      onChanged: (m) {
                        if (m != null) eng.setThemeMode(m);
                      },
                      child: const Column(
                        children: [
                          RadioListTile<ThemeMode>(
                            title: Text('跟随系统'),
                            value: ThemeMode.system,
                          ),
                          RadioListTile<ThemeMode>(
                            title: Text('浅色晴空主题'),
                            value: ThemeMode.light,
                          ),
                          RadioListTile<ThemeMode>(
                            title: Text('深色星夜主题'),
                            value: ThemeMode.dark,
                          ),
                        ],
                      ),
                    ),
                    ListTile(
                      title: const Text('预览深色启动引导页'),
                      trailing: FilledButton.tonal(
                        onPressed: widget.onShowWelcome,
                        child: const Text('立即预览'),
                      ),
                    ),
                  ],
                ),
              _ => _buildAboutCard(context),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAboutCard(BuildContext context) {
    return GlassCard(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            const HoverDropLogo(size: 64),
            const SizedBox(height: 12),
            Text(
              'HoverDrop',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: HoverColors.titleOf(context),
              ),
            ),
            Text(
              'v1.0.0 · 跨平台 · 极速传输 · 轻松分享',
              style: TextStyle(
                fontSize: 12.5,
                color: HoverColors.mutedOf(context),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Windows + Android 纯局域网与 5GHz 热点直传'),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

class _SegmentedTabBar extends StatelessWidget {
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _SegmentedTabBar({
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final dark = HoverColors.isDark(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF131838) : const Color(0xFFEDF1FF),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (int i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: selectedIndex == i
                        ? const LinearGradient(
                            colors: [
                              HoverColors.primary,
                              HoverColors.primaryPurple
                            ],
                          )
                        : null,
                  ),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selectedIndex == i
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: selectedIndex == i
                          ? Colors.white
                          : HoverColors.mutedOf(context),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
