import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'engine/transfer_engine.dart';
import 'pages/sub_pages.dart';
import 'widgets/hover_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HoverDropApp());
}

class HoverDropApp extends StatefulWidget {
  const HoverDropApp({super.key});

  @override
  State<HoverDropApp> createState() => _HoverDropAppState();
}

class _HoverDropAppState extends State<HoverDropApp> {
  final TransferEngine _engine = TransferEngine();
  bool _showWelcome = false;

  @override
  void initState() {
    super.initState();
    // 后台立即启动自动发现与接收服务，不阻塞任何自动配对
    unawaited(_engine.init());
  }

  @override
  void dispose() {
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _engine,
      builder: (context, _) {
        return MaterialApp(
          title: 'HoverDrop 极速局域网 · 热点互传',
          debugShowCheckedModeBanner: false,
          themeMode: _engine.themeMode,
          theme: ThemeData(
            brightness: Brightness.light,
            colorSchemeSeed: HoverColors.primary,
            useMaterial3: true,
            scaffoldBackgroundColor: HoverColors.bgTop,
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            colorSchemeSeed: HoverColors.primary,
            useMaterial3: true,
            scaffoldBackgroundColor: HoverColors.darkBgTop,
          ),
          home: _showWelcome
              ? WelcomeSplashView(
                  onStart: () => setState(() => _showWelcome = false),
                )
              : HoverDropShell(
                  engine: _engine,
                  onShowWelcome: () => setState(() => _showWelcome = true),
                ),
        );
      },
    );
  }
}

class HoverDropShell extends StatefulWidget {
  final TransferEngine engine;
  final VoidCallback onShowWelcome;

  const HoverDropShell({
    super.key,
    required this.engine,
    required this.onShowWelcome,
  });

  @override
  State<HoverDropShell> createState() => _HoverDropShellState();
}

class _HoverDropShellState extends State<HoverDropShell> {
  // 0: 首页, 1: 传输任务, 2: 文件管理, 3: 网络测速, 4: 设备管理, 5: 设置
  int _activeIndex = 0;
  int _lastSeenTextSeq = 0;

  @override
  void initState() {
    super.initState();
    _lastSeenTextSeq = widget.engine.receivedTextSeq;
    widget.engine.addListener(_onEngineChanged);
  }

  @override
  void dispose() {
    widget.engine.removeListener(_onEngineChanged);
    super.dispose();
  }

  void _onEngineChanged() {
    if (!mounted) return;
    final seq = widget.engine.receivedTextSeq;
    if (seq > _lastSeenTextSeq) {
      _lastSeenTextSeq = seq;
      final latest = widget.engine.textMessages.isNotEmpty
          ? widget.engine.textMessages.first
          : null;
      if (latest != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 5),
            content: Text(
              '收到文本 (${latest.peerName}): ${latest.text}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            action: SnackBarAction(
              label: '复制',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: latest.text));
              },
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = HoverColors.isDark(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 840;
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? const [
                      Color(0xFF0E122B),
                      Color(0xFF161B3E),
                      Color(0xFF1E1F4B),
                    ]
                  : const [
                      Color(0xFFF3F6FF),
                      Color(0xFFE7EDFF),
                      Color(0xFFECE9FF),
                    ],
            ),
          ),
          child: isDesktop ? _buildDesktopShell() : _buildMobileShell(),
        );
      },
    );
  }

  Widget _buildDesktopShell() {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Row(
        children: [
          _buildDesktopSidebar(),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 22, 20),
              child: _buildPageContent(isDesktop: true),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopSidebar() {
    final dark = HoverColors.isDark(context);
    const items = [
      (0, Icons.home_rounded, '首页'),
      (1, Icons.send_rounded, '传输任务'),
      (2, Icons.folder_copy_rounded, '文件管理'),
      (3, Icons.speed_rounded, '网络测速'),
      (4, Icons.devices_rounded, '设备管理'),
      (5, Icons.settings_rounded, '设置'),
    ];

    return Container(
      width: 210,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF141838), Color(0xFF1B214C)]
              : const [Color(0xFFF7F9FF), Color(0xFFDDE5FF)],
        ),
        border: Border(
          right: BorderSide(
            color: (dark ? HoverColors.darkCardBorder : HoverColors.cardBorder)
                .withValues(alpha: 0.9),
          ),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                const HoverDropLogo(size: 36),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'HoverDrop',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: HoverColors.titleOf(context),
                      ),
                    ),
                    Text(
                      '极速传输 · 分享',
                      style: TextStyle(
                        fontSize: 11,
                        color: HoverColors.mutedOf(context),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final (idx, icon, label) in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _SidebarNavItem(
                      icon: icon,
                      label: label,
                      selected: _activeIndex == idx,
                      onTap: () => setState(() => _activeIndex = idx),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  'v1.0.0',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: HoverColors.mutedOf(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '让文件传输更简单',
                  style: TextStyle(
                    fontSize: 11,
                    color: HoverColors.mutedOf(context).withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileShell() {
    final dark = HoverColors.isDark(context);
    final bottomIdx = switch (_activeIndex) {
      0 => 0,
      1 => 1,
      2 => 2,
      5 => 3,
      _ => 0,
    };

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: _buildPageContent(isDesktop: false),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: (dark ? const Color(0xFF141838) : Colors.white)
            .withValues(alpha: 0.94),
        elevation: 6,
        selectedIndex: bottomIdx,
        indicatorColor: HoverColors.primary.withValues(alpha: 0.16),
        onDestinationSelected: (idx) {
          setState(() {
            _activeIndex = switch (idx) {
              0 => 0,
              1 => 1,
              2 => 2,
              _ => 5,
            };
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: HoverColors.primary),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.swap_vert_rounded),
            selectedIcon:
                Icon(Icons.swap_vert_rounded, color: HoverColors.primary),
            label: '传输',
          ),
          NavigationDestination(
            icon: Icon(Icons.folder_outlined),
            selectedIcon:
                Icon(Icons.folder_rounded, color: HoverColors.primary),
            label: '文件',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon:
                Icon(Icons.settings_rounded, color: HoverColors.primary),
            label: '设置',
          ),
        ],
      ),
    );
  }

  Widget _buildPageContent({required bool isDesktop}) {
    final eng = widget.engine;
    return switch (_activeIndex) {
      0 => isDesktop ? _buildDesktopHome() : _buildMobileHome(),
      1 => TransferTasksPage(engine: eng),
      2 => FileManagerPage(engine: eng, isDesktop: isDesktop),
      3 => SpeedTestPage(engine: eng),
      4 => DevicesPage(engine: eng),
      _ => SettingsPage(
          engine: eng,
          isDesktop: isDesktop,
          onShowWelcome: widget.onShowWelcome,
        ),
    };
  }

  Widget _buildDesktopHome() {
    final eng = widget.engine;
    return ListView(
      children: [
        _buildHeroBanner(isDesktop: true),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                icon: Icons.computer_rounded,
                iconColor: HoverColors.primary,
                value: '${eng.onlinePeers.length}',
                label: '在线设备',
                onTap: () => setState(() => _activeIndex = 4),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricTile(
                icon: Icons.bolt_rounded,
                iconColor: HoverColors.primaryPurple,
                value: '${eng.speedMBps.toStringAsFixed(1)} MB/s',
                label: '传输速度',
                onTap: () => setState(() => _activeIndex = 3),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricTile(
                icon: Icons.folder_rounded,
                iconColor: const Color(0xFF4C6EF5),
                value: '${eng.savedFiles.length}',
                label: '已接收文件',
                onTap: () => setState(() => _activeIndex = 2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 6,
              child: Column(
                children: [
                  _buildDeviceConnectCard(isDesktop: true),
                  const SizedBox(height: 14),
                  _buildCurrentTransferCard(),
                  const SizedBox(height: 14),
                  _buildRecentFilesCard(),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  _buildNetworkGaugeCard(isDesktop: true),
                  const SizedBox(height: 14),
                  GradientActionButton(
                    label: eng.isSending ? '高速传输中...' : '发送文件',
                    icon: Icons.send_rounded,
                    height: 50,
                    onPressed: eng.isSending ? null : eng.pickAndSendFiles,
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => showSendTextDialog(context, eng),
                      icon: const Icon(Icons.text_fields_rounded),
                      label: const Text('发送纯文本 / 剪贴板',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: HoverColors.isDark(context)
                              ? HoverColors.darkCardBorder
                              : HoverColors.cardBorder,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: eng.isTransferring
                          ? null
                          : () => eng.runNetworkSpeedTest(),
                      icon: const Icon(Icons.speed_rounded),
                      label: Text(eng.isSpeedTesting ? '测速中...' : '网络测速'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMobileHome() {
    final eng = widget.engine;
    return ListView(
      padding: const EdgeInsets.only(bottom: 18),
      children: [
        _buildHeroBanner(isDesktop: false),
        const SizedBox(height: 12),
        _buildDeviceConnectCard(isDesktop: false),
        const SizedBox(height: 12),
        _buildNetworkGaugeCard(isDesktop: false),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: GradientActionButton(
                label: eng.isSending ? '传输中...' : '发文件',
                icon: Icons.send_rounded,
                height: 46,
                onPressed: eng.isSending ? null : eng.pickAndSendFiles,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 46,
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () => showSendTextDialog(context, eng),
                  icon: const Icon(Icons.text_fields_rounded, size: 19),
                  label: const Text('发文本'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 46,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: eng.isTransferring
                    ? null
                    : () => eng.runNetworkSpeedTest(),
                child: Icon(
                  eng.isSpeedTesting
                      ? Icons.hourglass_top_rounded
                      : Icons.speed_rounded,
                  size: 20,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildCurrentTransferCard(),
        const SizedBox(height: 12),
        _buildRecentFilesCard(),
      ],
    );
  }

  Widget _buildHeroBanner({required bool isDesktop}) {
    final eng = widget.engine;
    return GlassCard(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 20 : 14,
        vertical: isDesktop ? 16 : 12,
      ),
      child: Row(
        children: [
          HoverDropLogo(size: isDesktop ? 50 : 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'HoverDrop',
                  style: TextStyle(
                    fontSize: isDesktop ? 22 : 18,
                    fontWeight: FontWeight.w800,
                    color: HoverColors.titleOf(context),
                  ),
                ),
                Text(
                  '跨设备 · 极速传输 · 轻松分享',
                  style: TextStyle(
                    fontSize: 12,
                    color: HoverColors.mutedOf(context),
                  ),
                ),
                const SizedBox(height: 6),
                StatusPill(
                  text: eng.localIps.isEmpty ? '等待联网' : '服务运行中',
                  showDot: true,
                  bgColor: eng.localIps.isEmpty
                      ? const Color(0xFFFFF3E0)
                      : null,
                  fgColor: eng.localIps.isEmpty
                      ? const Color(0xFFE65100)
                      : null,
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.radar_rounded, color: HoverColors.primary),
            tooltip: '重新扫描设备',
            onPressed: eng.triggerImmediateDiscovery,
          ),
          IconButton(
            icon: Icon(Icons.dark_mode_outlined,
                color: HoverColors.mutedOf(context)),
            tooltip: '切换深浅色',
            onPressed: () {
              final next = HoverColors.isDark(context)
                  ? ThemeMode.light
                  : ThemeMode.dark;
              eng.setThemeMode(next);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceConnectCard({required bool isDesktop}) {
    final eng = widget.engine;
    final peer = eng.selectedPeer;
    final hasPeer = (peer != null && peer.isOnline) || eng.selectedIp != null;
    final ipText = peer?.ip ?? eng.selectedIp ?? '等待自动发现...';

    return GlassCard(
      onTap: isDesktop ? null : () => setState(() => _activeIndex = 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.devices_rounded,
                      size: 18, color: HoverColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    '当前设备',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: HoverColors.titleOf(context),
                    ),
                  ),
                ],
              ),
              StatusPill(
                text: hasPeer ? '同一局域网 ›' : '搜索中 ›',
                icon: Icons.wifi_rounded,
                bgColor: hasPeer ? null : HoverColors.pillBlueBg(context),
                fgColor: hasPeer ? null : HoverColors.primary,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: HoverColors.pillBlueBg(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  hasPeer ? Icons.laptop_mac_rounded : Icons.wifi_find_rounded,
                  color: HoverColors.primary,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            eng.displayTargetName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: HoverColors.titleOf(context),
                            ),
                          ),
                        ),
                        if (hasPeer) ...[
                          const SizedBox(width: 6),
                          const StatusPill(text: '已连接', showDot: true),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      ipText,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: HoverColors.mutedOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (isDesktop)
                FilledButton.tonalIcon(
                  onPressed: () => setState(() => _activeIndex = 4),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                  label: const Text('切换设备'),
                )
              else
                Icon(Icons.chevron_right_rounded,
                    color: HoverColors.mutedOf(context)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNetworkGaugeCard({required bool isDesktop}) {
    final eng = widget.engine;
    final latency = eng.latencyMs;

    return GlassCard(
      onTap: () => setState(() => _activeIndex = 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.speed_rounded,
                      size: 18, color: HoverColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    '网络测速',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: HoverColors.titleOf(context),
                    ),
                  ),
                ],
              ),
              const Text(
                '详情 ›',
                style: TextStyle(
                  fontSize: 12.5,
                  color: HoverColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(child: SpeedGaugeWidget(speedMBps: eng.speedMBps, size: 132)),
          const SizedBox(height: 8),
          Center(
            child: Text(
              'Ping ${latency ?? "--"}ms  |  丢包率 ${eng.packetLossPercent}%',
              style: TextStyle(
                fontSize: 12.5,
                color: HoverColors.mutedOf(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentTransferCard() {
    final eng = widget.engine;
    final progress = eng.totalBytes > 0
        ? (eng.transferredBytes / eng.totalBytes).clamp(0.0, 1.0)
        : 0.0;
    final hasTask = eng.currentFileName.isNotEmpty || eng.totalBytes > 0;
    final isDone = eng.transferLabel == '已完成';

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.bolt_rounded,
                      size: 18, color: HoverColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    '正在传输',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: HoverColors.titleOf(context),
                    ),
                  ),
                ],
              ),
              if (hasTask)
                StatusPill(
                  text: eng.transferLabel,
                  bgColor: isDone ? null : HoverColors.pillBlueBg(context),
                  fgColor: isDone ? null : HoverColors.primary,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!hasTask)
            Text(
              eng.statusLog,
              style: TextStyle(
                  fontSize: 13, color: HoverColors.mutedOf(context)),
            )
          else ...[
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: badgeColorForFile(eng.currentFileName)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    iconForFileName(eng.currentFileName),
                    color: badgeColorForFile(eng.currentFileName),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eng.currentFileName.isEmpty
                            ? '传输任务'
                            : eng.currentFileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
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
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: HoverColors.titleOf(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(value: progress, minHeight: 7),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRecentFilesCard() {
    final eng = widget.engine;
    final previewList = eng.savedFiles.take(3).toList();

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.access_time_filled_rounded,
                      size: 18, color: HoverColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    '最近接收',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: HoverColors.titleOf(context),
                    ),
                  ),
                ],
              ),
              InkWell(
                onTap: () => setState(() => _activeIndex = 2),
                child: const Text(
                  '全部文件 ›',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: HoverColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (previewList.isEmpty)
            Text(
              '暂无已保存文件，接收任意文件后会自动保存在 App 内',
              style:
                  TextStyle(fontSize: 13, color: HoverColors.mutedOf(context)),
            )
          else
            for (final entry in previewList)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: badgeColorForFile(entry.name).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    iconForFileName(entry.name),
                    color: badgeColorForFile(entry.name),
                    size: 18,
                  ),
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
                  eng.formatBytes(entry.size),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: HoverColors.mutedOf(context),
                  ),
                ),
                onTap: () => previewSavedFileDialog(context, eng, entry),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.visibility_rounded, size: 18),
                      tooltip: '在线预览 / 打开',
                      onPressed: () =>
                          previewSavedFileDialog(context, eng, entry),
                    ),
                    IconButton(
                      icon: const Icon(Icons.save_alt_rounded, size: 18),
                      tooltip: '导出到指定目录',
                      onPressed: () =>
                          exportWithFeedback(context, eng, entry),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: selected
            ? const LinearGradient(
                colors: [HoverColors.primary, HoverColors.primaryPurple],
              )
            : null,
        boxShadow: selected
            ? [
                BoxShadow(
                  color: HoverColors.primary.withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected ? Colors.white : HoverColors.mutedOf(context),
                ),
                const SizedBox(width: 11),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? Colors.white
                        : HoverColors.titleOf(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final String label;
  final VoidCallback onTap;

  const _MetricTile({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 21, color: iconColor),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: HoverColors.titleOf(context),
                ),
              ),
              Text(
                label,
                style: TextStyle(
                    fontSize: 12, color: HoverColors.mutedOf(context)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
