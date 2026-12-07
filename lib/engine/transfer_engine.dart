import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

const int kUdpPort = 45454;
const int kHttpPort = 45455;
const int kIoBufferSize = 1024 * 1024; // 1MB 大块缓冲
const int kLargeFileThreshold = 50 * 1024 * 1024; // >50MB 独占高速通道
const int kSmallFileConcurrency = 3; // 小文件 3 并发队列
const int kUiThrottleMs = 100; // UI 刷新节流 100ms
const int kSpeedTestBytes = 16 * 1024 * 1024; // 16MB 内存测速包（不落盘）

enum FileCategory { all, image, video, document, archive, other }

class _NoDelayServerSocket extends StreamView<Socket> implements ServerSocket {
  final ServerSocket _inner;

  _NoDelayServerSocket(this._inner)
      : super(_inner.map((socket) {
          socket.setOption(SocketOption.tcpNoDelay, true);
          return socket;
        }));

  @override
  int get port => _inner.port;

  @override
  InternetAddress get address => _inner.address;

  @override
  Future<ServerSocket> close() => _inner.close();
}

class AndroidPerfLock {
  static const MethodChannel _channel = MethodChannel('lan_transfer/perf_lock');
  static int _activeCount = 0;

  static Future<void> acquire() async {
    _activeCount++;
    if (!Platform.isAndroid || _activeCount != 1) return;
    try {
      await _channel.invokeMethod('acquire');
    } catch (_) {}
  }

  static Future<void> release() async {
    if (_activeCount > 0) _activeCount--;
    if (!Platform.isAndroid || _activeCount != 0) return;
    try {
      await _channel.invokeMethod('release');
    } catch (_) {}
  }

  static Future<bool> openFile(String path) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _channel.invokeMethod<bool>('openFile', {'path': path});
      return res == true;
    } catch (_) {
      return false;
    }
  }

  static Future<String?> exportToPickedUri(
      String srcPath, String fileName) async {
    if (!Platform.isAndroid) return null;
    return _channel.invokeMethod<String>(
      'exportFile',
      {'srcPath': srcPath, 'fileName': fileName},
    );
  }
}

class PeerDevice {
  final String id;
  final String name;
  final String ip;
  final int port;
  bool isOnline;
  DateTime firstSeen;
  DateTime lastSeen;

  PeerDevice({
    required this.id,
    required this.name,
    required this.ip,
    required this.port,
    this.isOnline = true,
    required this.firstSeen,
    required this.lastSeen,
  });
}

class SavedFileEntry {
  final File file;
  final String name;
  final int size;
  final DateTime modified;
  final FileCategory category;

  SavedFileEntry({
    required this.file,
    required this.name,
    required this.size,
    required this.modified,
    required this.category,
  });
}

class TextMessageRecord {
  final String text;
  final String peerName;
  final bool isOutgoing;
  final DateTime timestamp;

  TextMessageRecord({
    required this.text,
    required this.peerName,
    required this.isOutgoing,
    required this.timestamp,
  });
}

class TransferTaskRecord {
  final String fileName;
  final int totalBytes;
  final bool isUpload;
  final bool success;
  final double durationSec;
  final double avgMBps;
  final DateTime timestamp;
  final String? error;

  TransferTaskRecord({
    required this.fileName,
    required this.totalBytes,
    required this.isUpload,
    required this.success,
    required this.durationSec,
    required this.avgMBps,
    required this.timestamp,
    this.error,
  });
}

class TransferEngine extends ChangeNotifier with WidgetsBindingObserver {
  final String deviceId =
      '${Platform.localHostname}-${Random().nextInt(999999)}';
  final Stopwatch _monoClock = Stopwatch()..start();

  ServerSocket? _rawServerSocket;
  HttpServer? _httpServer;
  HttpClient? _httpClient;
  RawDatagramSocket? _udpSocket;
  Timer? _discoveryTimer;
  Timer? _nicWatchTimer;
  Timer? _latencyTimer;
  bool _isProbing = false;

  // 配置项
  bool autoDiscoveryEnabled = true;
  bool highConcurrencyEnabled = true;
  ThemeMode themeMode = ThemeMode.system;

  // 网络与设备状态
  List<String> localIps = [];
  List<String> _broadcastIps = [];
  final Map<String, PeerDevice> peers = {};
  String? selectedIp;
  String saveDirPath = '初始化中...';
  List<SavedFileEntry> savedFiles = [];
  final List<TransferTaskRecord> transferHistory = [];
  final List<TextMessageRecord> textMessages = [];
  int receivedTextSeq = 0;

  // 实时传输与测速状态
  bool isSending = false;
  bool isSpeedTesting = false;
  int activeReceives = 0;
  String transferLabel = '空闲就绪';
  String currentFileName = '';
  int doneFiles = 0;
  int totalFiles = 0;
  int transferredBytes = 0;
  int totalBytes = 0;
  double speedMBps = 0.0;
  double uploadMBps = 0.0;
  double downloadMBps = 0.0;
  int? latencyMs;
  int packetLossPercent = 0;
  double lastDurationSec = 0.0;
  String etaText = '--';
  String statusLog = '正在自动搜索同一局域网/热点设备...';

  int _transferStartMs = 0;
  int _lastUiUpdateMs = 0;
  int _lastSpeedSampleMs = 0;
  int _lastSpeedSampleBytes = 0;
  bool _disposed = false;

  bool get isTransferring => isSending || activeReceives > 0 || isSpeedTesting;

  List<PeerDevice> get onlinePeers =>
      peers.values.where((p) => p.isOnline).toList();

  PeerDevice? get selectedPeer =>
      selectedIp != null ? peers[selectedIp] : null;

  String get displayTargetName {
    final p = selectedPeer;
    if (p != null) return p.name;
    if (selectedIp != null && selectedIp!.isNotEmpty) return selectedIp!;
    return '未连接设备';
  }

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    _safeNotify();
  }

  void setAutoDiscovery(bool enabled) {
    autoDiscoveryEnabled = enabled;
    if (enabled) {
      unawaited(triggerImmediateDiscovery());
    }
    _safeNotify();
  }

  void setHighConcurrency(bool enabled) {
    highConcurrencyEnabled = enabled;
    _safeNotify();
  }

  void clearHistory() {
    transferHistory.clear();
    _safeNotify();
  }

  void clearTextMessages() {
    textMessages.clear();
    _safeNotify();
  }

  static FileCategory classifyFile(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp') ||
        lower.endsWith('.heic')) {
      return FileCategory.image;
    }
    if (lower.endsWith('.mp4') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.flv') ||
        lower.endsWith('.webm')) {
      return FileCategory.video;
    }
    if (lower.endsWith('.pdf') ||
        lower.endsWith('.doc') ||
        lower.endsWith('.docx') ||
        lower.endsWith('.xls') ||
        lower.endsWith('.xlsx') ||
        lower.endsWith('.ppt') ||
        lower.endsWith('.pptx') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.md') ||
        lower.endsWith('.csv') ||
        lower.endsWith('.json') ||
        lower.endsWith('.log')) {
      return FileCategory.document;
    }
    if (lower.endsWith('.zip') ||
        lower.endsWith('.rar') ||
        lower.endsWith('.7z') ||
        lower.endsWith('.tar') ||
        lower.endsWith('.gz')) {
      return FileCategory.archive;
    }
    return FileCategory.other;
  }

  int countForCategory(FileCategory cat) => cat == FileCategory.all
      ? savedFiles.length
      : savedFiles.where((f) => f.category == cat).length;

  int bytesForCategory(FileCategory cat) => (cat == FileCategory.all
          ? savedFiles
          : savedFiles.where((f) => f.category == cat))
      .fold<int>(0, (sum, e) => sum + e.size);

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    await _resolveSaveDir();
    await loadSavedFiles();
    await refreshNetworkInterfaces();
    _initHttpClient();
    await _startHttpServer();
    await _startUdpDiscovery();

    Future.delayed(const Duration(milliseconds: 900), () {
      if (!_disposed &&
          autoDiscoveryEnabled &&
          onlinePeers.isEmpty &&
          !isTransferring) {
        probeSubnetPeers();
      }
    });

    _nicWatchTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (isTransferring || !autoDiscoveryEnabled) return;
      final changed = await refreshNetworkInterfaces();
      if (changed) {
        _sendBeaconBurst();
        probeSubnetPeers();
      } else if (onlinePeers.isEmpty && !_isProbing) {
        probeSubnetPeers();
      }
    });

    _latencyTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!isTransferring && selectedIp != null) {
        measureLatency(selectedIp!);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (autoDiscoveryEnabled) triggerImmediateDiscovery();
      loadSavedFiles();
    }
  }

  Future<void> triggerImmediateDiscovery() async {
    await refreshNetworkInterfaces();
    _sendBeaconBurst();
    if (!isTransferring) {
      unawaited(probeSubnetPeers());
    }
  }

  Future<void> _resolveSaveDir() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final target =
        Directory('${baseDir.path}${Platform.pathSeparator}HoverDropFiles');
    if (!await target.exists()) {
      await target.create(recursive: true);
    }
    saveDirPath = target.path;
    _safeNotify();
  }

  Future<void> loadSavedFiles() async {
    if (saveDirPath == '初始化中...') return;
    try {
      final dir = Directory(saveDirPath);
      if (!await dir.exists()) return;
      final entries = <SavedFileEntry>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        if (name.isEmpty || name.endsWith('.part')) continue;
        final stat = await entity.stat();
        entries.add(SavedFileEntry(
          file: entity,
          name: name,
          size: stat.size,
          modified: stat.modified,
          category: classifyFile(name),
        ));
      }
      entries.sort((a, b) => b.modified.compareTo(a.modified));
      savedFiles = entries;
      _safeNotify();
    } catch (_) {}
  }

  bool _isVpnOrVirtualInterface(String name, List<int> raw) {
    if (raw[0] == 169 && raw[1] == 254) return true;
    if (raw[0] == 198 && (raw[1] == 18 || raw[1] == 19)) return true;

    final lower = name.toLowerCase();
    const blockedKeywords = [
      'tun',
      'tap',
      'wintun',
      'clash',
      'mihomo',
      'sing-box',
      'v2ray',
      'neko',
      'wireguard',
      'tailscale',
      'zerotier',
      'openvpn',
      'vpn',
      'sangfor',
      'anyconnect',
      'vmnet',
      'vmware',
      'vbox',
      'vethernet',
      'hyper-v',
      'wsl',
      'teredo',
      'isatap',
      'rmnet',
      'ccmni',
      'pdp',
      'wwan',
    ];
    return blockedKeywords.any((kw) => lower.contains(kw));
  }

  Future<bool> refreshNetworkInterfaces() async {
    final ips = <String>[];
    final bcasts = <String>{};
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final nic in interfaces) {
        for (final addr in nic.addresses) {
          final raw = addr.rawAddress;
          if (raw.length != 4) continue;
          if (_isVpnOrVirtualInterface(nic.name, raw)) continue;
          ips.add(addr.address);
          bcasts.add('${raw[0]}.${raw[1]}.${raw[2]}.255');
        }
      }
    } catch (e) {
      statusLog = '读取网卡失败: $e';
    }
    if (bcasts.isEmpty) {
      bcasts.add('255.255.255.255');
    }
    final changed = ips.join(',') != localIps.join(',');
    localIps = ips;
    _broadcastIps = bcasts.toList();
    _safeNotify();
    return changed;
  }

  void _initHttpClient() {
    _httpClient = HttpClient()
      ..findProxy = ((Uri uri) => 'DIRECT')
      ..maxConnectionsPerHost = 4
      ..idleTimeout = const Duration(seconds: 20)
      ..connectionTimeout = const Duration(seconds: 8)
      ..connectionFactory = (Uri url, String? proxyHost, int? proxyPort) async {
        final task = await Socket.startConnect(url.host, url.port);
        return ConnectionTask.fromSocket(
          task.socket.then((socket) {
            socket.setOption(SocketOption.tcpNoDelay, true);
            return socket;
          }),
          task.cancel,
        );
      };
  }

  Future<void> _startHttpServer() async {
    try {
      final rawSocket = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        kHttpPort,
        shared: true,
      );
      _rawServerSocket = rawSocket;
      final server = HttpServer.listenOn(_NoDelayServerSocket(rawSocket));
      _httpServer = server;
      server.listen(_handleIncomingHttp, onError: (e) {
        statusLog = '接收服务异常: $e';
        _safeNotify();
      });
    } catch (e) {
      statusLog = '端口 $kHttpPort 启动失败: $e';
      _safeNotify();
    }
  }

  Future<void> _handleIncomingHttp(HttpRequest request) async {
    if (request.method == 'GET' && request.uri.path == '/ping') {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'id': deviceId,
          'name': Platform.localHostname,
          'port': kHttpPort,
        }));
      await request.response.close();
      return;
    }

    if (request.method == 'POST' && request.uri.path == '/speedtest') {
      await request.drain<void>();
      request.response
        ..statusCode = HttpStatus.ok
        ..write('OK');
      await request.response.close();
      return;
    }

    if (request.method == 'GET' && request.uri.path == '/speedtest') {
      request.response
        ..statusCode = HttpStatus.ok
        ..bufferOutput = false
        ..contentLength = kSpeedTestBytes;
      final chunk = Uint8List(kIoBufferSize);
      for (int sent = 0; sent < kSpeedTestBytes; sent += kIoBufferSize) {
        request.response.add(chunk);
      }
      await request.response.close();
      return;
    }

    if (request.method == 'POST' && request.uri.path == '/text') {
      try {
        final rawBody = await utf8.decoder.bind(request).join();
        String text = rawBody;
        String sender = request.connectionInfo?.remoteAddress.address ?? '对端设备';
        try {
          final map = jsonDecode(rawBody) as Map<String, dynamic>;
          text = (map['text'] as String?) ?? rawBody;
          sender = (map['sender'] as String?) ?? sender;
        } catch (_) {}

        if (text.isNotEmpty) {
          textMessages.insert(
            0,
            TextMessageRecord(
              text: text,
              peerName: sender,
              isOutgoing: false,
              timestamp: DateTime.now(),
            ),
          );
          transferHistory.insert(
            0,
            TransferTaskRecord(
              fileName: '纯文本 (${text.length} 字)',
              totalBytes: utf8.encode(text).length,
              isUpload: false,
              success: true,
              durationSec: 0.01,
              avgMBps: 0.0,
              timestamp: DateTime.now(),
            ),
          );
          receivedTextSeq++;
          statusLog = '收到来自 $sender 的纯文本 (${text.length} 字)';
          _safeNotify();
        }
        request.response
          ..statusCode = HttpStatus.ok
          ..write('OK');
        await request.response.close();
      } catch (e) {
        request.response
          ..statusCode = HttpStatus.badRequest
          ..write(e.toString());
        await request.response.close();
      }
      return;
    }

    if (request.method != 'POST' || request.uri.path != '/upload') {
      request.response
        ..statusCode = HttpStatus.notFound
        ..close();
      return;
    }

    final rawName = request.headers.value('x-file-name') ??
        'file_${DateTime.now().millisecondsSinceEpoch}';
    final fileName = _sanitizeFileName(Uri.decodeComponent(rawName));
    final expectedLen = request.contentLength;

    if (activeReceives == 0 && !isSending) {
      _resetSpeedMeters(
        label: '正在接收',
        totalFiles: 0,
        totalBytes: expectedLen > 0 ? expectedLen : 0,
      );
    } else if (expectedLen > 0) {
      totalBytes += expectedLen;
    }

    activeReceives++;
    currentFileName = fileName;
    await AndroidPerfLock.acquire();

    final finalPath = await _uniqueFilePath(saveDirPath, fileName);
    final partFile = File('$finalPath.part');
    RandomAccessFile? raf;
    final builder = BytesBuilder(copy: false);
    Future<RandomAccessFile>? pendingWrite;
    int fileReceived = 0;
    final fileStartMs = _monoClock.elapsedMilliseconds;

    try {
      raf = await partFile.open(mode: FileMode.write);
      await for (final chunk in request) {
        builder.add(chunk);
        fileReceived += chunk.length;
        transferredBytes += chunk.length;

        if (builder.length >= kIoBufferSize) {
          if (pendingWrite != null) await pendingWrite;
          pendingWrite = raf.writeFrom(builder.takeBytes());
        }
        _maybeUpdateProgressUi(force: false);
      }

      if (pendingWrite != null) await pendingWrite;
      if (builder.isNotEmpty) {
        await raf.writeFrom(builder.takeBytes());
      }
      await raf.close();
      raf = null;

      if (expectedLen >= 0 && fileReceived != expectedLen) {
        throw HttpException('长度校验失败: 期望 $expectedLen, 实收 $fileReceived');
      }

      await partFile.rename(finalPath);
      doneFiles++;
      final sec =
          max(0.01, (_monoClock.elapsedMilliseconds - fileStartMs) / 1000.0);
      final avg = (fileReceived / (1024 * 1024)) / sec;
      transferHistory.insert(
        0,
        TransferTaskRecord(
          fileName: fileName,
          totalBytes: fileReceived,
          isUpload: false,
          success: true,
          durationSec: sec,
          avgMBps: avg,
          timestamp: DateTime.now(),
        ),
      );
      statusLog = '已保存到 App 内: $fileName (${formatBytes(fileReceived)})';

      request.response
        ..statusCode = HttpStatus.ok
        ..write('OK');
      await request.response.close();
    } catch (e) {
      try {
        if (pendingWrite != null) await pendingWrite;
      } catch (_) {}
      await raf?.close();
      if (await partFile.exists()) {
        await partFile.delete();
      }
      transferHistory.insert(
        0,
        TransferTaskRecord(
          fileName: fileName,
          totalBytes: fileReceived,
          isUpload: false,
          success: false,
          durationSec: 0,
          avgMBps: 0,
          timestamp: DateTime.now(),
          error: e.toString(),
        ),
      );
      statusLog = '接收失败 ($fileName): $e';
      try {
        request.response
          ..statusCode = HttpStatus.internalServerError
          ..write(e.toString());
        await request.response.close();
      } catch (_) {}
    } finally {
      activeReceives--;
      await AndroidPerfLock.release();
      if (activeReceives == 0 && !isSending) {
        _finishTransferUi('已完成', isUpload: false);
        unawaited(loadSavedFiles());
      }
    }
  }

  Future<void> _startUdpDiscovery() async {
    try {
      final udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        kUdpPort,
        reuseAddress: true,
      );
      udp.broadcastEnabled = true;
      _udpSocket = udp;

      udp.listen((event) {
        if (event != RawSocketEvent.read || !autoDiscoveryEnabled) return;
        final dg = udp.receive();
        if (dg == null) return;
        try {
          final map = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
          final peerId = map['id'] as String?;
          if (peerId == null || peerId == deviceId) return;
          final peerIp = dg.address.address;
          final isNew = !peers.containsKey(peerIp) || !(peers[peerIp]!.isOnline);
          final isReply = map['reply'] == true;

          _upsertPeer(
            id: peerId,
            name: (map['name'] as String?) ?? peerIp,
            ip: peerIp,
            port: (map['port'] as int?) ?? kHttpPort,
          );

          if (!isReply || isNew) {
            _sendUnicastReply(dg.address);
          }
        } catch (_) {}
      });

      _sendBeaconBurst();
      _discoveryTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
        if (isTransferring || !autoDiscoveryEnabled) return;
        _sendBeacon();
        _markOfflinePeers();
      });
    } catch (e) {
      statusLog = 'UDP 发现启动失败: $e';
      _safeNotify();
    }
  }

  void _upsertPeer({
    required String id,
    required String name,
    required String ip,
    required int port,
  }) {
    final existing = peers[ip];
    final now = DateTime.now();
    final isNewOrRejoined = existing == null || !existing.isOnline;
    peers[ip] = PeerDevice(
      id: id,
      name: name,
      ip: ip,
      port: port,
      isOnline: true,
      firstSeen: existing?.firstSeen ?? now,
      lastSeen: now,
    );
    if (selectedIp == null || (peers[selectedIp]?.isOnline == false)) {
      selectedIp = ip;
      unawaited(measureLatency(ip));
    }
    if (isNewOrRejoined) {
      statusLog = '已自动发现设备: $name ($ip)';
    }
    _safeNotify();
  }

  void selectPeer(String ip) {
    selectedIp = ip;
    statusLog = '已切换目标设备: $ip';
    _safeNotify();
    unawaited(measureLatency(ip));
  }

  void _sendBeaconBurst() {
    if (!autoDiscoveryEnabled) return;
    _sendBeacon();
    Future.delayed(const Duration(milliseconds: 250), () {
      if (!_disposed && autoDiscoveryEnabled) _sendBeacon();
    });
  }

  void _sendBeacon() {
    final udp = _udpSocket;
    if (udp == null) return;
    final payload = utf8.encode(jsonEncode({
      'id': deviceId,
      'name': Platform.localHostname,
      'port': kHttpPort,
      'reply': false,
    }));
    for (final bcast in _broadcastIps) {
      try {
        udp.send(payload, InternetAddress(bcast), kUdpPort);
      } catch (_) {}
    }
  }

  void _sendUnicastReply(InternetAddress target) {
    final udp = _udpSocket;
    if (udp == null) return;
    final payload = utf8.encode(jsonEncode({
      'id': deviceId,
      'name': Platform.localHostname,
      'port': kHttpPort,
      'reply': true,
    }));
    try {
      udp.send(payload, target, kUdpPort);
    } catch (_) {}
  }

  Future<void> probeSubnetPeers() async {
    if (_isProbing || _disposed || isTransferring || !autoDiscoveryEnabled) {
      return;
    }
    _isProbing = true;
    try {
      final candidates = <String>{
        '192.168.137.1',
        '192.168.43.1',
        '192.168.49.1',
        '172.20.10.1',
        '127.0.0.1',
      };

      for (final ip in localIps) {
        final parts = ip.split('.');
        if (parts.length != 4) continue;
        final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
        for (int host = 1; host <= 254; host++) {
          candidates.add('$prefix.$host');
        }
      }
      candidates.removeAll(localIps);

      final list = candidates.toList();
      const batchSize = 48;
      for (int i = 0; i < list.length; i += batchSize) {
        if (_disposed || isTransferring) break;
        final end = min(i + batchSize, list.length);
        await Future.wait(
          List.generate(end - i, (offset) => _probeSingleHost(list[i + offset])),
        );
      }
    } finally {
      _isProbing = false;
    }
  }

  Future<void> _probeSingleHost(String ip) async {
    Socket? sock;
    try {
      sock = await Socket.connect(
        ip,
        kHttpPort,
        timeout: const Duration(milliseconds: 280),
      );
      sock.destroy();
      sock = null;

      final client = _httpClient;
      if (client == null) return;
      final req = await client
          .getUrl(Uri(scheme: 'http', host: ip, port: kHttpPort, path: '/ping'))
          .timeout(const Duration(milliseconds: 500));
      final resp = await req.close().timeout(const Duration(milliseconds: 500));
      if (resp.statusCode != HttpStatus.ok) return;
      final body = await resp.transform(utf8.decoder).join();
      final map = jsonDecode(body) as Map<String, dynamic>;
      final peerId = map['id'] as String?;
      if (peerId == null || peerId == deviceId) return;
      _upsertPeer(
        id: peerId,
        name: (map['name'] as String?) ?? ip,
        ip: ip,
        port: (map['port'] as int?) ?? kHttpPort,
      );
    } catch (_) {
      sock?.destroy();
    }
  }

  void _markOfflinePeers() {
    final now = DateTime.now();
    bool changed = false;
    for (final p in peers.values) {
      if (p.isOnline && now.difference(p.lastSeen).inSeconds > 10) {
        p.isOnline = false;
        changed = true;
      }
    }
    if (changed) {
      if (selectedIp != null && peers[selectedIp]?.isOnline == false) {
        final next = onlinePeers;
        selectedIp = next.isNotEmpty ? next.first.ip : null;
      }
      _safeNotify();
    }
  }

  Future<void> measureLatency(String targetIp) async {
    final client = _httpClient;
    if (client == null) return;
    final sw = Stopwatch()..start();
    try {
      final req = await client
          .getUrl(
              Uri(scheme: 'http', host: targetIp, port: kHttpPort, path: '/ping'))
          .timeout(const Duration(seconds: 2));
      final resp = await req.close().timeout(const Duration(seconds: 2));
      await resp.drain<void>();
      sw.stop();
      if (resp.statusCode == HttpStatus.ok) {
        latencyMs = max(1, sw.elapsedMilliseconds);
        _safeNotify();
      }
    } catch (_) {}
  }

  /// 真实双向测速与 5 次 Ping 丢包率探测（支持仅下载、仅上传或双向）
  Future<void> runNetworkSpeedTest({bool? downloadOnly}) async {
    final targetIp = selectedIp;
    if (targetIp == null || targetIp.isEmpty) {
      statusLog = '请先连接目标设备后再测速';
      _safeNotify();
      return;
    }
    if (isTransferring) return;

    isSpeedTesting = true;
    transferLabel = '正在测速';
    statusLog = '正在测试与 $targetIp 的往返延迟、丢包率与吞吐...';
    _safeNotify();
    await AndroidPerfLock.acquire();

    try {
      final client = _httpClient!;

      // 5 次连续 Ping 计算真实平均延迟与丢包率
      int failed = 0;
      int sumRtt = 0;
      for (int i = 0; i < 5; i++) {
        final sw = Stopwatch()..start();
        try {
          final r = await client
              .getUrl(Uri(
                  scheme: 'http', host: targetIp, port: kHttpPort, path: '/ping'))
              .timeout(const Duration(milliseconds: 1200));
          final resp = await r.close().timeout(const Duration(milliseconds: 1200));
          await resp.drain<void>();
          sw.stop();
          if (resp.statusCode == HttpStatus.ok) {
            sumRtt += max(1, sw.elapsedMilliseconds);
          } else {
            failed++;
          }
        } catch (_) {
          failed++;
        }
      }
      packetLossPercent = ((failed / 5.0) * 100).round();
      if (failed < 5) {
        latencyMs = max(1, (sumRtt / (5 - failed)).round());
      }
      _safeNotify();

      if (downloadOnly != true) {
        final payload = Uint8List(kIoBufferSize);
        final upSw = Stopwatch()..start();
        final upReq = await client.postUrl(Uri(
            scheme: 'http', host: targetIp, port: kHttpPort, path: '/speedtest'));
        upReq.bufferOutput = false;
        upReq.contentLength = kSpeedTestBytes;
        for (int sent = 0; sent < kSpeedTestBytes; sent += kIoBufferSize) {
          upReq.add(payload);
        }
        final upResp = await upReq.close();
        await upResp.drain<void>();
        upSw.stop();
        if (upResp.statusCode == HttpStatus.ok) {
          final sec = max(0.01, upSw.elapsedMilliseconds / 1000.0);
          uploadMBps = (kSpeedTestBytes / (1024 * 1024)) / sec;
          speedMBps = uploadMBps;
          _safeNotify();
        }
      }

      if (downloadOnly != false) {
        final dnSw = Stopwatch()..start();
        final dnReq = await client.getUrl(Uri(
            scheme: 'http', host: targetIp, port: kHttpPort, path: '/speedtest'));
        final dnResp = await dnReq.close();
        int recvd = 0;
        await for (final c in dnResp) {
          recvd += c.length;
        }
        dnSw.stop();
        if (dnResp.statusCode == HttpStatus.ok && recvd > 0) {
          final sec = max(0.01, dnSw.elapsedMilliseconds / 1000.0);
          downloadMBps = (recvd / (1024 * 1024)) / sec;
          speedMBps = downloadOnly == true
              ? downloadMBps
              : max(uploadMBps, downloadMBps);
        }
      }

      transferLabel = '测速完成';
      statusLog =
          '测速完成: 下载 ${downloadMBps.toStringAsFixed(1)} MB/s · 上传 ${uploadMBps.toStringAsFixed(1)} MB/s · Ping ${latencyMs ?? '--'}ms';
    } catch (e) {
      transferLabel = '测速失败';
      statusLog = '测速失败: $e';
    } finally {
      isSpeedTesting = false;
      await AndroidPerfLock.release();
      _safeNotify();
    }
  }

  Future<void> pickAndSendFiles() async {
    final targetIp = selectedIp;
    if (targetIp == null || targetIp.isEmpty) {
      statusLog = '未发现可用设备，请确认双端处于同一 Wi-Fi 或热点';
      _safeNotify();
      await triggerImmediateDiscovery();
      return;
    }
    if (isTransferring) return;

    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      allowMultiple: true,
      withData: false,
    );
    if (result == null || result.files.isEmpty) return;

    final files = result.files
        .where((f) => f.path != null)
        .map((f) => File(f.path!))
        .where((f) => f.existsSync())
        .toList();
    if (files.isEmpty) return;

    await sendFileList(targetIp, files);
  }

  /// 发送纯文本 / 剪贴板片段到对端
  Future<bool> sendText(String text, {String? targetIpOverride}) async {
    final trimmed = text;
    if (trimmed.isEmpty) return false;
    final targetIp = targetIpOverride ?? selectedIp;
    if (targetIp == null || targetIp.isEmpty) {
      statusLog = '未发现可用设备，请确认双端处于同一 Wi-Fi 或热点';
      _safeNotify();
      await triggerImmediateDiscovery();
      return false;
    }

    final client = _httpClient!;
    final bytes = utf8.encode(jsonEncode({
      'text': trimmed,
      'sender': Platform.localHostname,
      'ts': DateTime.now().millisecondsSinceEpoch,
    }));
    final sw = Stopwatch()..start();
    try {
      final uri =
          Uri(scheme: 'http', host: targetIp, port: kHttpPort, path: '/text');
      final req = await client.postUrl(uri);
      req.bufferOutput = false;
      req.contentLength = bytes.length;
      req.headers.contentType = ContentType.json;
      req.add(bytes);
      final resp = await req.close();
      final respBody = await resp.transform(utf8.decoder).join();
      sw.stop();
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('对端返回 ${resp.statusCode}: $respBody');
      }

      textMessages.insert(
        0,
        TextMessageRecord(
          text: trimmed,
          peerName: displayTargetName,
          isOutgoing: true,
          timestamp: DateTime.now(),
        ),
      );
      transferHistory.insert(
        0,
        TransferTaskRecord(
          fileName: '纯文本 (${trimmed.length} 字)',
          totalBytes: bytes.length,
          isUpload: true,
          success: true,
          durationSec: max(0.01, sw.elapsedMilliseconds / 1000.0),
          avgMBps: 0.0,
          timestamp: DateTime.now(),
        ),
      );
      statusLog = '已发送纯文本 (${trimmed.length} 字) 到 $displayTargetName';
      _safeNotify();
      return true;
    } catch (e) {
      statusLog = '发送文本失败: $e';
      _safeNotify();
      return false;
    }
  }

  /// 将纯文本直接保存为 .txt 文件存进 App 内文件库
  Future<SavedFileEntry> saveTextAsFile(String text) async {
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final path = await _uniqueFilePath(saveDirPath, 'text_$stamp.txt');
    final file = File(path);
    await file.writeAsString(text, flush: true);
    await loadSavedFiles();
    statusLog = '文本已保存为文件: ${file.uri.pathSegments.last}';
    _safeNotify();
    return savedFiles.firstWhere((e) => e.file.path == path);
  }

  Future<void> sendFileList(String targetIp, List<File> files) async {
    final sizes = <File, int>{};
    int batchBytes = 0;
    final smallFiles = <File>[];
    final largeFiles = <File>[];

    for (final file in files) {
      final len = await file.length();
      sizes[file] = len;
      batchBytes += len;
      if (highConcurrencyEnabled && len <= kLargeFileThreshold) {
        smallFiles.add(file);
      } else {
        largeFiles.add(file);
      }
    }

    isSending = true;
    _resetSpeedMeters(
      label: '正在发送',
      totalFiles: files.length,
      totalBytes: batchBytes,
    );
    await AndroidPerfLock.acquire();

    try {
      if (smallFiles.isNotEmpty) {
        int nextIdx = 0;
        final workers = min(kSmallFileConcurrency, smallFiles.length);
        await Future.wait(
          List.generate(workers, (_) async {
            while (nextIdx < smallFiles.length) {
              final f = smallFiles[nextIdx++];
              await _sendSingleFile(targetIp, f, sizes[f]!);
            }
          }),
        );
      }

      for (final f in largeFiles) {
        await _sendSingleFile(targetIp, f, sizes[f]!);
      }

      statusLog = '全部发送完成: ${files.length} 个文件 (${formatBytes(batchBytes)})';
      _finishTransferUi('已完成', isUpload: true);
    } catch (e) {
      statusLog = '发送失败: $e';
      _finishTransferUi('发送中断', isUpload: true);
    } finally {
      isSending = false;
      await AndroidPerfLock.release();
      _safeNotify();
    }
  }

  Future<void> _sendSingleFile(String targetIp, File file, int fileSize) async {
    final client = _httpClient!;
    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : 'file.bin';
    currentFileName = fileName;
    final fileStartMs = _monoClock.elapsedMilliseconds;

    final uri =
        Uri(scheme: 'http', host: targetIp, port: kHttpPort, path: '/upload');
    try {
      final request = await client.postUrl(uri);
      request.bufferOutput = false;
      request.contentLength = fileSize;
      request.headers
          .set(HttpHeaders.contentTypeHeader, 'application/octet-stream');
      request.headers.set('x-file-name', Uri.encodeComponent(fileName));

      await request.addStream(_openLargeFileStream(file));
      final response = await request.close();
      final respBody = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('对端返回 ${response.statusCode}: $respBody');
      }

      doneFiles++;
      final sec =
          max(0.01, (_monoClock.elapsedMilliseconds - fileStartMs) / 1000.0);
      final avg = (fileSize / (1024 * 1024)) / sec;
      transferHistory.insert(
        0,
        TransferTaskRecord(
          fileName: fileName,
          totalBytes: fileSize,
          isUpload: true,
          success: true,
          durationSec: sec,
          avgMBps: avg,
          timestamp: DateTime.now(),
        ),
      );
      _maybeUpdateProgressUi(force: false);
    } catch (e) {
      transferHistory.insert(
        0,
        TransferTaskRecord(
          fileName: fileName,
          totalBytes: fileSize,
          isUpload: true,
          success: false,
          durationSec: 0,
          avgMBps: 0,
          timestamp: DateTime.now(),
          error: e.toString(),
        ),
      );
      rethrow;
    }
  }

  Stream<Uint8List> _openLargeFileStream(File file) async* {
    final raf = await file.open(mode: FileMode.read);
    try {
      while (true) {
        final chunk = await raf.read(kIoBufferSize);
        if (chunk.isEmpty) break;
        transferredBytes += chunk.length;
        _maybeUpdateProgressUi(force: false);
        yield chunk;
      }
    } finally {
      await raf.close();
    }
  }

  void _resetSpeedMeters({
    required String label,
    required int totalFiles,
    required int totalBytes,
  }) {
    final now = _monoClock.elapsedMilliseconds;
    _transferStartMs = now;
    transferLabel = label;
    doneFiles = 0;
    this.totalFiles = totalFiles;
    transferredBytes = 0;
    this.totalBytes = totalBytes;
    speedMBps = 0.0;
    lastDurationSec = 0.0;
    etaText = '计算中...';
    _lastUiUpdateMs = 0;
    _lastSpeedSampleMs = now;
    _lastSpeedSampleBytes = 0;
    _maybeUpdateProgressUi(force: true);
  }

  void _finishTransferUi(String endLabel, {required bool isUpload}) {
    final elapsedMs = _monoClock.elapsedMilliseconds - _transferStartMs;
    lastDurationSec = max(0.01, elapsedMs / 1000.0);
    if (elapsedMs > 0 && transferredBytes > 0) {
      final avgMBps = (transferredBytes / (1024 * 1024)) / lastDurationSec;
      speedMBps = avgMBps;
      if (isUpload) {
        uploadMBps = avgMBps;
      } else {
        downloadMBps = avgMBps;
      }
    }
    transferLabel = endLabel;
    etaText = '0s';
    _lastUiUpdateMs = _monoClock.elapsedMilliseconds;
    _safeNotify();
  }

  void _maybeUpdateProgressUi({required bool force}) {
    final now = _monoClock.elapsedMilliseconds;
    if (!force && (now - _lastUiUpdateMs) < kUiThrottleMs) return;

    final dtMs = now - _lastSpeedSampleMs;
    if (dtMs >= kUiThrottleMs) {
      final deltaBytes = transferredBytes - _lastSpeedSampleBytes;
      final instantMBps = (deltaBytes * 1000.0 / dtMs) / (1024 * 1024);
      speedMBps = speedMBps == 0.0
          ? instantMBps
          : (speedMBps * 0.55 + instantMBps * 0.45);
      if (isSending) {
        uploadMBps = speedMBps;
      } else if (activeReceives > 0) {
        downloadMBps = speedMBps;
      }
      _lastSpeedSampleMs = now;
      _lastSpeedSampleBytes = transferredBytes;

      final remaining = totalBytes - transferredBytes;
      if (remaining <= 0) {
        etaText = '0s';
      } else if (speedMBps > 0.05) {
        final sec = (remaining / (speedMBps * 1024 * 1024)).ceil();
        etaText = formatDuration(sec);
      } else {
        etaText = '--';
      }
    }

    _lastUiUpdateMs = now;
    _safeNotify();
  }

  /// 导出到用户指定的任意目录（Windows 弹出另存为路径框，Android 弹出系统 SAF 目录选择器）
  Future<String?> exportSavedFile(SavedFileEntry entry) async {
    if (Platform.isWindows) {
      final outPath = await FilePicker.platform.saveFile(
        dialogTitle: '导出到指定目录',
        fileName: entry.name,
        type: FileType.any,
      );
      if (outPath == null || outPath.isEmpty) return null;
      await _streamCopyFile(entry.file, File(outPath));
      statusLog = '已导出到: $outPath';
      _safeNotify();
      return outPath;
    } else if (Platform.isAndroid) {
      final uri = await AndroidPerfLock.exportToPickedUri(
          entry.file.path, entry.name);
      if (uri == null || uri.isEmpty) return null;
      statusLog = '已导出到指定目录';
      _safeNotify();
      return uri;
    } else {
      final dir = await FilePicker.platform.getDirectoryPath(
        dialogTitle: '选择导出目录',
      );
      if (dir == null || dir.isEmpty) return null;
      final outPath = await _uniqueFilePath(dir, entry.name);
      await _streamCopyFile(entry.file, File(outPath));
      statusLog = '已导出到: $outPath';
      _safeNotify();
      return outPath;
    }
  }

  /// 调用系统原生预览/关联应用打开任意文件（如浏览器预览 PDF、播放器播视频）
  Future<bool> openFileExternally(SavedFileEntry entry) async {
    try {
      if (Platform.isWindows) {
        await Process.start('cmd', ['/c', 'start', '', entry.file.path]);
        return true;
      } else if (Platform.isAndroid) {
        return await AndroidPerfLock.openFile(entry.file.path);
      }
    } catch (_) {}
    return false;
  }

  Future<void> _streamCopyFile(File src, File dst) async {
    final inRaf = await src.open(mode: FileMode.read);
    final outRaf = await dst.open(mode: FileMode.write);
    try {
      while (true) {
        final chunk = await inRaf.read(kIoBufferSize);
        if (chunk.isEmpty) break;
        await outRaf.writeFrom(chunk);
      }
    } finally {
      await inRaf.close();
      await outRaf.close();
    }
  }

  Future<void> openWindowsSaveFolder() async {
    if (!Platform.isWindows) return;
    try {
      await Process.start('explorer.exe', [saveDirPath]);
    } catch (_) {}
  }

  Future<void> deleteSavedFile(SavedFileEntry entry) async {
    if (await entry.file.exists()) {
      await entry.file.delete();
    }
    await loadSavedFiles();
    statusLog = '已删除: ${entry.name}';
    _safeNotify();
  }

  String _sanitizeFileName(String name) {
    final base = name.split(RegExp(r'[/\\]')).last;
    final cleaned =
        base.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
    return cleaned.isEmpty
        ? 'file_${DateTime.now().millisecondsSinceEpoch}'
        : cleaned;
  }

  Future<String> _uniqueFilePath(String dir, String fileName) async {
    var candidate = '$dir${Platform.pathSeparator}$fileName';
    if (!await File(candidate).exists()) return candidate;
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot) : '';
    int idx = 1;
    while (await File(candidate).exists()) {
      candidate = '$dir${Platform.pathSeparator}$stem ($idx)$ext';
      idx++;
    }
    return candidate;
  }

  String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String formatDuration(int totalSeconds) {
    if (totalSeconds < 60) return '${totalSeconds}s';
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    if (m < 60) return '${m}m ${s.toString().padLeft(2, '0')}s';
    final h = m ~/ 60;
    return '${h}h ${(m % 60).toString().padLeft(2, '0')}m';
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _discoveryTimer?.cancel();
    _nicWatchTimer?.cancel();
    _latencyTimer?.cancel();
    _udpSocket?.close();
    _httpServer?.close(force: true);
    _rawServerSocket?.close();
    _httpClient?.close(force: true);
    super.dispose();
  }
}
