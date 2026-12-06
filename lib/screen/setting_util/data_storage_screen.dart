import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import 'package:love_in_chat/api/api.dart';
import 'package:love_in_chat/data/repositories/chat_repository.dart';
import 'package:love_in_chat/model/Response/MessageResponse.dart';
import 'package:love_in_chat/model/emun/ConversationType.dart';
import 'package:love_in_chat/model/emun/MessageType.dart';
import 'package:love_in_chat/provider/AuthProvider.dart';
import 'package:love_in_chat/provider/ConversationProvider.dart';
import 'package:love_in_chat/service/CacheService.dart';
import 'package:love_in_chat/service/storage_calculator.dart';
import 'package:love_in_chat/util/AppBarStyle.dart';

/// Color of every category in the donut chart and breakdown.
const Map<StorageCategory, Color> _categoryColors = {
  StorageCategory.images: Color(0xFFFF6B9D),
  StorageCategory.videos: Color(0xFF9C6BFF),
  StorageCategory.audio: Color(0xFF26C6DA),
  StorageCategory.files: Color(0xFFFFA14A),
  StorageCategory.database: Color(0xFF3D8BFF),
  StorageCategory.other: Color(0xFF9E9E9E),
};

IconData _iconFor(StorageCategory category) {
  switch (category) {
    case StorageCategory.images:
      return Icons.image_outlined;
    case StorageCategory.videos:
      return Icons.videocam_outlined;
    case StorageCategory.audio:
      return Icons.audiotrack_outlined;
    case StorageCategory.files:
      return Icons.insert_drive_file_outlined;
    case StorageCategory.database:
      return Icons.storage_outlined;
    case StorageCategory.other:
      return Icons.folder_outlined;
  }
}

String _khmerCategoryTitle(StorageCategory category) {
  switch (category) {
    case StorageCategory.images:
      return 'រូបភាព • Photos';
    case StorageCategory.videos:
      return 'វីដេអូ • Videos';
    case StorageCategory.audio:
      return 'សំឡេង • Voice & Audio';
    case StorageCategory.files:
      return 'ឯកសារ • Documents';
    case StorageCategory.database:
      return 'ទិន្នន័យសារ • Local DB';
    case StorageCategory.other:
      return 'ផ្សេងៗ • Other';
  }
}

/// Telegram-style "Data & Storage" screen with:
///   • Hero donut chart + animated total + primary Clear Cache + Auto-clear policy
///   • Segmented tabs: Chats | Media | Files | Audio
///   • Per-chat Telegram storage breakdown bottom sheet (ring avatar,
///     checkable category rows, Media/Files 3-column grid, Clear Cache button)
class DataStorageScreen extends StatefulWidget {
  const DataStorageScreen({super.key});

  @override
  State<DataStorageScreen> createState() => _DataStorageScreenState();
}

class _DataStorageScreenState extends State<DataStorageScreen>
    with SingleTickerProviderStateMixin {
  StorageReport? _report;
  CachePolicy _policy = const CachePolicy();
  List<CachedChatInfo> _chats = const [];
  bool _loading = true;
  bool _clearing = false;
  String? _error;

  int _activeTab = 0; // 0 = Chats, 1 = Media, 2 = Files, 3 = Audio
  int _mediaFilter = 0; // 0 = All, 1 = Photos, 2 = Videos
  final Set<String> _selectedMediaPaths = {};
  bool _showBreakdownDetails = false;

  static const Map<StorageCategory, Color> _colors = _categoryColors;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  Future<void> _scan() async {
    setState(() {
      _error = null;
      if (_report == null) _loading = true;
    });
    try {
      final policy = await StorageCalculator.loadPolicy();
      final report = await StorageCalculator.scan();
      final userId = context.read<AuthProvider>().currentUserId ?? '';
      final chats = userId.isNotEmpty
          ? await CacheService.listCachedChats(userId)
          : <CachedChatInfo>[];
      chats.sort((a, b) => b.sizeBytes.compareTo(a.sizeBytes));
      if (!mounted) return;
      setState(() {
        _policy = policy;
        _report = report;
        _chats = chats;
        _selectedMediaPaths.clear();
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'មិនអាចគណនាទំហំ Cache បានទេ • Could not scan storage';
      });
    }
  }

  int _clearableBytes(StorageReport report) =>
      report.totalBytes - report.usage(StorageCategory.database).bytes;

  // ---------------------------------------------------------------------------
  // Clearing
  // ---------------------------------------------------------------------------

  Future<void> _confirmAndClearAll() async {
    final report = _report;
    if (report == null || _clearing) return;
    final reclaimable = _clearableBytes(report);
    if (reclaimable <= 0) return;

    final scheme = Theme.of(context).colorScheme;
    final clearableCats = [
      StorageCategory.images,
      StorageCategory.videos,
      StorageCategory.audio,
      StorageCategory.files,
      StorageCategory.other,
    ].where((c) => report.usage(c).bytes > 0).toList();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      backgroundColor: scheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'សម្អាត Cache ទាំងអស់? • Clear Cache?',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.4,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                'អ្នកនឹងទទួលបានទំហំទំនេរមកវិញ ${StorageCalculator.formatBytes(reclaimable)}។ '
                'ការលុបនេះមិនលុបសារ (messages) ឬទិន្នន័យលើ Cloud ទេ។',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              ...clearableCats.map((cat) {
                final u = report.usage(cat);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(_iconFor(cat), size: 18, color: _colors[cat]),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _khmerCategoryTitle(cat),
                          style: const TextStyle(fontSize: 13.5, height: 1.4),
                        ),
                      ),
                      Text(
                        StorageCalculator.formatBytes(u.bytes),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('បោះបង់ • Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.pinkAccent,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(
                        'សម្អាត ${StorageCalculator.formatBytes(reclaimable)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _clearing = true);
    final freed = await StorageCalculator.clearAllSafeCache();
    await _scan();
    if (!mounted) return;
    setState(() => _clearing = false);

    final label = StorageCalculator.formatBytes(freed > 0 ? freed : reclaimable);
    _showClearedToast(label);
  }

  Future<void> _clearSelectedMedia(List<StorageEntry> entries) async {
    if (_selectedMediaPaths.isEmpty || _clearing) return;
    setState(() => _clearing = true);
    var freed = 0;
    for (final entry in entries) {
      if (!_selectedMediaPaths.contains(entry.file.path)) continue;
      try {
        if (await entry.file.exists()) {
          await entry.file.delete();
          freed += entry.bytes;
        }
      } catch (_) {}
    }
    await _scan();
    if (!mounted) return;
    setState(() => _clearing = false);
    _showClearedToast(StorageCalculator.formatBytes(freed));
  }

  Future<void> _clearCategory(StorageCategory category) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('សម្អាត ${_khmerCategoryTitle(category)}?'),
        content: Text(
          category == StorageCategory.database
              ? 'ទិន្នន័យសារក្នុងឧបករណ៍នឹងត្រូវលុប។ សារនៅលើ Cloud មិនបាត់បង់ទេ។'
              : 'ឯកសារ cache ទាំងអស់ក្នុងផ្នែកនេះនឹងត្រូវលុប ហើយអាចទាញយកវិញបានពេលត្រូវការ។',
          style: const TextStyle(height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('បោះបង់ • Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'សម្អាត • Clear',
              style: TextStyle(color: Colors.pinkAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _clearing = true);
    var freed = 0;
    if (category == StorageCategory.database) {
      freed = _report?.usage(category).bytes ?? 0;
      try {
        await context.read<ChatRepository>().clearLocalData();
      } catch (_) {}
      await CacheService.clearAll();
    } else {
      freed = await StorageCalculator.clearCategory(category);
    }

    await _scan();
    if (!mounted) return;
    setState(() => _clearing = false);
    _showClearedToast(StorageCalculator.formatBytes(freed));
  }

  void _showClearedToast(String sizeLabel) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.pinkAccent,
          content: Text(
            'បានសម្អាត $sizeLabel • Cleared $sizeLabel',
            style: const TextStyle(color: Colors.white, height: 1.4),
          ),
        ),
      );
  }

  Future<void> _updatePolicy(CachePolicy next) async {
    setState(() => _policy = next);
    await StorageCalculator.savePolicy(next);
    final freed = await StorageCalculator.enforcePolicy();
    await _scan();
    if (freed > 0 && mounted) {
      _showClearedToast(StorageCalculator.formatBytes(freed));
    }
  }

  Future<void> _openPerChatSheet(CachedChatInfo chat) async {
    final userId = context.read<AuthProvider>().currentUserId ?? '';
    if (userId.isEmpty || _report == null) return;

    final convos = context.read<ConversationProvider>().conversations;
    final convo = convos.where((c) => c.id == chat.conversationId).firstOrNull;
    final currentUserId = context.read<AuthProvider>().currentUserId?.trim() ?? '';

    String displayName = chat.name;
    String? avatarUrl;
    bool isGroup = false;
    if (convo != null) {
      isGroup = convo.type == ConversationType.GROUP;
      if (convo.name?.isNotEmpty == true) displayName = convo.name!;
      if (!isGroup) {
        final other = convo.members
            .where((m) => m.userId.trim() != currentUserId && m.leftAt == null)
            .firstOrNull;
        if (other != null) {
          if (other.username.isNotEmpty) displayName = other.username;
          avatarUrl = other.profileImageUrl;
        }
      }
    }

    final mediaMsgs =
        await CacheService.cachedMediaOfConversation(userId, chat.conversationId);
    if (!mounted) return;

    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PerChatStorageSheet(
        userId: userId,
        chat: chat,
        displayName: displayName,
        avatarUrl: avatarUrl,
        isGroup: isGroup,
        mediaMessages: mediaMsgs,
        report: _report!,
      ),
    );

    if (changed == true && mounted) {
      await _scan();
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBarStyle.build(title: 'Storage Usage'),
      body: _loading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: Colors.pinkAccent),
                  const SizedBox(height: 14),
                  Text(
                    'កំពុងគណនាទំហំ Cache... • Calculating...',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.error_outline_rounded,
                            size: 48, color: scheme.error),
                        const SizedBox(height: 12),
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(height: 1.45)),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _scan,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.pinkAccent,
                            minimumSize: const Size(140, 44),
                          ),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('ព្យាយាមម្ដងទៀត • Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: Colors.pinkAccent,
                  onRefresh: _scan,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeroCard(),
                              const SizedBox(height: 14),
                              _buildBreakdownSection(),
                              const SizedBox(height: 14),
                              _buildPolicyCard(),
                              const SizedBox(height: 18),
                              _buildSegmentedTabs(),
                              const SizedBox(height: 12),
                            ],
                          ),
                        ),
                      ),
                      ..._buildActiveTabSlivers(),
                      const SliverToBoxAdapter(child: SizedBox(height: 32)),
                    ],
                  ),
                ),
    );
  }

  Widget _buildHeroCard() {
    final report = _report!;
    final used = report.usedCategories;
    final clearable = _clearableBytes(report);
    final scheme = Theme.of(context).colorScheme;

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            SizedBox(
              height: 184,
              child: used.isEmpty
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.cleaning_services_rounded,
                          size: 42,
                          color: Colors.pinkAccent.withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '0 B',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: Colors.pinkAccent,
                          ),
                        ),
                        Text(
                          'ទំហំ Cache ស្អាតល្អហើយ • Empty',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    )
                  : Stack(
                      alignment: Alignment.center,
                      children: [
                        PieChart(
                          PieChartData(
                            sectionsSpace: 3,
                            centerSpaceRadius: 58,
                            startDegreeOffset: -90,
                            sections: used.map((category) {
                              final usage = report.usage(category);
                              final percentage = report.percentage(category);
                              return PieChartSectionData(
                                value: usage.bytes.toDouble(),
                                color: _colors[category],
                                radius: 28,
                                cornerRadius: 4,
                                showTitle: percentage >= 8,
                                title: '${percentage.toStringAsFixed(0)}%',
                                titleStyle: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                                titlePositionPercentageOffset: 0.55,
                              );
                            }).toList(),
                          ),
                          duration: const Duration(milliseconds: 450),
                          curve: Curves.easeOutCubic,
                        ),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: 0,
                            end: report.totalBytes.toDouble(),
                          ),
                          duration: const Duration(milliseconds: 500),
                          curve: Curves.easeOutCubic,
                          builder: (_, val, __) => Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                StorageCalculator.formatBytes(val.round()),
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.pinkAccent,
                                ),
                              ),
                              Text(
                                'សរុប • Total',
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: 11,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.pinkAccent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.verified_user_outlined,
                      size: 18, color: Colors.pinkAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'ការលុបនេះមិនលុប message ឬ cloud data ទេ • Cloud messages stay safe',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: (clearable <= 0 || _clearing)
                    ? null
                    : _confirmAndClearAll,
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.pinkAccent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: _clearing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.cleaning_services_rounded, size: 19),
                label: Text(
                  clearable > 0
                      ? 'សម្អាត Cache (${StorageCalculator.formatBytes(clearable)})'
                      : 'គ្មាន Cache ត្រូវសម្អាត (0 B)',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBreakdownSection() {
    final report = _report!;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          ListTile(
            onTap: () =>
                setState(() => _showBreakdownDetails = !_showBreakdownDetails),
            leading: const Icon(Icons.pie_chart_outline_rounded,
                color: Colors.pinkAccent),
            title: const Text(
              'បែងចែកតាមប្រភេទ • Breakdown by type',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            subtitle: Text(
              'ចុចដើម្បីមើល % ឬលុបតាមប្រភេទ',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            trailing: Icon(
              _showBreakdownDetails
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
            ),
          ),
          if (_showBreakdownDetails) ...[
            const Divider(height: 1),
            ...StorageCategory.values.map((category) {
              final usage = report.usage(category);
              final pct = report.percentage(category);
              final color = _colors[category] ?? Colors.grey;
              final canClear = usage.bytes > 0;
              return ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: color.withValues(alpha: 0.16),
                  child: Icon(_iconFor(category), color: color, size: 17),
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _khmerCategoryTitle(category),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                    ),
                    Text(
                      '${StorageCalculator.formatBytes(usage.bytes)} (${pct.toStringAsFixed(0)}%)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: canClear
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (pct / 100).clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: scheme.surfaceContainerHighest,
                      color: color,
                    ),
                  ),
                ),
                trailing: canClear
                    ? TextButton(
                        onPressed: () => _clearCategory(category),
                        child: const Text(
                          'Clear',
                          style: TextStyle(
                            color: Colors.pinkAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    : null,
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildPolicyCard() {
    final scheme = Theme.of(context).colorScheme;
    const sizeOptions = <({int mb, String label})>[
      (mb: 512, label: '512 MB'),
      (mb: 1024, label: '1 GB'),
      (mb: 2048, label: '2 GB'),
      (mb: 5120, label: '5 GB'),
      (mb: 0, label: '∞'),
    ];

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'រក្សាទុកមេឌៀ • Keep Media',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: CacheKeepDuration.values.map((d) {
                final selected = _policy.keepDuration == d;
                return ChoiceChip(
                  label: Text(d.khmerLabel, style: const TextStyle(height: 1.3)),
                  selected: selected,
                  selectedColor: Colors.pinkAccent.withValues(alpha: 0.18),
                  labelStyle: TextStyle(
                    color: selected ? Colors.pinkAccent : scheme.onSurface,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  onSelected: (_) => _updatePolicy(
                    CachePolicy(
                      keepDuration: d,
                      maxSizeMb: _policy.maxSizeMb,
                    ),
                  ),
                );
              }).toList(),
            ),
            const Divider(height: 22),
            const Text(
              'ទំហំ Cache អតិបរមា • Max Cache Size',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: sizeOptions.map((opt) {
                final selected = _policy.maxSizeMb == opt.mb;
                return ChoiceChip(
                  label: Text(opt.label, style: const TextStyle(height: 1.3)),
                  selected: selected,
                  selectedColor: Colors.pinkAccent.withValues(alpha: 0.18),
                  labelStyle: TextStyle(
                    color: selected ? Colors.pinkAccent : scheme.onSurface,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                  onSelected: (_) => _updatePolicy(
                    CachePolicy(
                      keepDuration: _policy.keepDuration,
                      maxSizeMb: opt.mb,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  /// Telegram-style segmented tabs: Chats | Media | Files | Audio
  Widget _buildSegmentedTabs() {
    final scheme = Theme.of(context).colorScheme;
    const tabs = ['Chats', 'Media', 'Files', 'Audio'];

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        children: List.generate(tabs.length, (i) {
          final selected = _activeTab == i;
          return Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _activeTab = i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: selected ? Colors.pinkAccent : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  tabs[i],
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  List<Widget> _buildActiveTabSlivers() {
    switch (_activeTab) {
      case 0:
        return _buildChatsSlivers();
      case 1:
        return _buildMediaSlivers();
      case 2:
        return _buildFileListSlivers(StorageCategory.files);
      default:
        return _buildFileListSlivers(StorageCategory.audio);
    }
  }

  List<Widget> _buildChatsSlivers() {
    final scheme = Theme.of(context).colorScheme;
    if (_chats.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
            child: Center(
              child: Text(
                'មិនទាន់មានទិន្នន័យសន្ទនាដែលបាន cache ទេ • No cached chats',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
              ),
            ),
          ),
        ),
      ];
    }

    final convos = context.read<ConversationProvider>().conversations;
    final currentUserId = context.read<AuthProvider>().currentUserId?.trim() ?? '';

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.separated(
          itemCount: _chats.length,
          separatorBuilder: (_, __) => const Divider(height: 1, indent: 68),
          itemBuilder: (context, index) {
            final chat = _chats[index];
            final convo = convos
                .where((c) => c.id == chat.conversationId)
                .firstOrNull;
            String title = chat.name;
            String? avatarUrl;
            bool isGroup = false;
            if (convo != null) {
              isGroup = convo.type == ConversationType.GROUP;
              if (convo.name?.isNotEmpty == true) title = convo.name!;
              if (!isGroup) {
                final other = convo.members
                    .where((m) =>
                        m.userId.trim() != currentUserId && m.leftAt == null)
                    .firstOrNull;
                if (other != null) {
                  if (other.username.isNotEmpty) title = other.username;
                  avatarUrl = other.profileImageUrl;
                }
              }
            }

            return ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              leading: _ChatAvatar(
                name: title,
                avatarUrl: avatarUrl,
                isGroup: isGroup,
              ),
              title: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${chat.messageCount} messages • ${chat.mediaCount} media',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              trailing: Text(
                StorageCalculator.formatBytes(chat.sizeBytes),
                style: const TextStyle(
                  color: Colors.pinkAccent,
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              onTap: () => _openPerChatSheet(chat),
            );
          },
        ),
      ),
    ];
  }

  List<Widget> _buildMediaSlivers() {
    final report = _report!;
    final imgs = report.usage(StorageCategory.images).entries;
    final vids = report.usage(StorageCategory.videos).entries;

    final List<StorageEntry> items;
    if (_mediaFilter == 1) {
      items = List<StorageEntry>.from(imgs);
    } else if (_mediaFilter == 2) {
      items = List<StorageEntry>.from(vids);
    } else {
      items = [...imgs, ...vids]..sort((a, b) => b.bytes.compareTo(a.bytes));
    }

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('All (${imgs.length + vids.length})'),
                      selected: _mediaFilter == 0,
                      onSelected: (_) => setState(() => _mediaFilter = 0),
                    ),
                    ChoiceChip(
                      label: Text('Photos (${imgs.length})'),
                      selected: _mediaFilter == 1,
                      onSelected: (_) => setState(() => _mediaFilter = 1),
                    ),
                    ChoiceChip(
                      label: Text('Videos (${vids.length})'),
                      selected: _mediaFilter == 2,
                      onSelected: (_) => setState(() => _mediaFilter = 2),
                    ),
                  ],
                ),
              ),
              if (_selectedMediaPaths.isNotEmpty)
                FilledButton.tonalIcon(
                  onPressed: () => _clearSelectedMedia(items),
                  icon: const Icon(Icons.delete_outline,
                      size: 16, color: Colors.pinkAccent),
                  label: Text(
                    'Delete (${_selectedMediaPaths.length})',
                    style: const TextStyle(
                      color: Colors.pinkAccent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (kIsWeb || items.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: Text(
                'គ្មានរូបភាព ឬវីដេអូក្នុង Cache ទេ • No cached media',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 4,
              mainAxisSpacing: 4,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final entry = items[i];
                final selected =
                    _selectedMediaPaths.contains(entry.file.path);
                return _MediaGridTile(
                  entry: entry,
                  selected: selected,
                  onToggleSelect: () => setState(() {
                    if (selected) {
                      _selectedMediaPaths.remove(entry.file.path);
                    } else {
                      _selectedMediaPaths.add(entry.file.path);
                    }
                  }),
                  onTap: () => _openMediaPreview(context, entry),
                );
              },
              childCount: items.length,
            ),
          ),
        ),
    ];
  }

  List<Widget> _buildFileListSlivers(StorageCategory category) {
    final usage = _report!.usage(category);
    final scheme = Theme.of(context).colorScheme;
    if (usage.entries.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: Text(
                'ទទេ • Nothing cached in ${_khmerCategoryTitle(category)}',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ];
    }

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${usage.fileCount} files • ${StorageCalculator.formatBytes(usage.bytes)}',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => _clearCategory(category),
                icon: const Icon(Icons.delete_sweep_outlined,
                    size: 18, color: Colors.pinkAccent),
                label: const Text('Clear all',
                    style: TextStyle(color: Colors.pinkAccent)),
              ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.separated(
          itemCount: usage.entries.length,
          separatorBuilder: (_, __) => const Divider(height: 1, indent: 52),
          itemBuilder: (context, i) {
            final entry = usage.entries[i];
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor:
                    (_colors[category] ?? Colors.grey).withValues(alpha: 0.16),
                child: Icon(_iconFor(category), color: _colors[category]),
              ),
              title: Text(
                entry.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                StorageCalculator.formatBytes(entry.bytes),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
              trailing: IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                onPressed: () async {
                  try {
                    if (await entry.file.exists()) await entry.file.delete();
                  } catch (_) {}
                  await _scan();
                },
              ),
            );
          },
        ),
      ),
    ];
  }
}

// =============================================================================
// Telegram Per-Chat Storage Breakdown Bottom Sheet (Screenshot 2 style)
// =============================================================================

class _PerChatStorageSheet extends StatefulWidget {
  final String userId;
  final CachedChatInfo chat;
  final String displayName;
  final String? avatarUrl;
  final bool isGroup;
  final List<MessageResponse> mediaMessages;
  final StorageReport report;

  const _PerChatStorageSheet({
    required this.userId,
    required this.chat,
    required this.displayName,
    required this.avatarUrl,
    required this.isGroup,
    required this.mediaMessages,
    required this.report,
  });

  @override
  State<_PerChatStorageSheet> createState() => _PerChatStorageSheetState();
}

class _PerChatStorageSheetState extends State<_PerChatStorageSheet> {
  bool _clearPhotos = true;
  bool _clearVideos = true;
  bool _clearDocs = true;
  bool _clearVoice = true;
  bool _clearMessagesCache = true;
  int _subTab = 0; // 0 = Media, 1 = Files
  bool _clearing = false;

  late final List<MessageResponse> _photos;
  late final List<MessageResponse> _videos;
  late final List<MessageResponse> _docs;
  late final List<MessageResponse> _voices;
  late final Map<String, StorageEntry> _localByName;

  @override
  void initState() {
    super.initState();
    _photos = widget.mediaMessages
        .where((m) => m.type == MessageType.IMAGE)
        .toList();
    _videos = widget.mediaMessages
        .where((m) => m.type == MessageType.VIDEO)
        .toList();
    _docs = widget.mediaMessages
        .where((m) => m.type == MessageType.FILE)
        .toList();
    _voices = widget.mediaMessages
        .where((m) => m.type == MessageType.VOICE)
        .toList();

    _localByName = {};
    for (final cat in [
      StorageCategory.images,
      StorageCategory.videos,
      StorageCategory.audio,
      StorageCategory.files,
    ]) {
      for (final e in widget.report.usage(cat).entries) {
        _localByName[e.name.toLowerCase()] = e;
      }
    }
  }

  int _bytesFor(List<MessageResponse> msgs) {
    var total = 0;
    for (final m in msgs) {
      final name = fileNameFromUrl(m.content).toLowerCase();
      final local = _localByName[name];
      if (local != null) total += local.bytes;
    }
    return total;
  }

  int get _selectedBytes {
    var sum = 0;
    if (_clearPhotos) sum += _bytesFor(_photos);
    if (_clearVideos) sum += _bytesFor(_videos);
    if (_clearDocs) sum += _bytesFor(_docs);
    if (_clearVoice) sum += _bytesFor(_voices);
    if (_clearMessagesCache) sum += widget.chat.sizeBytes;
    return sum;
  }

  Future<void> _clearSelected() async {
    if (_clearing) return;
    setState(() => _clearing = true);

    Future<void> deleteLocal(List<MessageResponse> list) async {
      for (final m in list) {
        final name = fileNameFromUrl(m.content).toLowerCase();
        final local = _localByName[name];
        if (local != null) {
          try {
            if (await local.file.exists()) await local.file.delete();
          } catch (_) {}
        }
      }
    }

    if (_clearPhotos) await deleteLocal(_photos);
    if (_clearVideos) await deleteLocal(_videos);
    if (_clearDocs) await deleteLocal(_docs);
    if (_clearVoice) await deleteLocal(_voices);
    if (_clearMessagesCache) {
      await CacheService.clearConversationCache(
          widget.userId, widget.chat.conversationId);
    }

    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final photoBytes = _bytesFor(_photos);
    final videoBytes = _bytesFor(_videos);
    final docBytes = _bytesFor(_docs);
    final voiceBytes = _bytesFor(_voices);
    final totalBytes = photoBytes +
        videoBytes +
        docBytes +
        voiceBytes +
        widget.chat.sizeBytes;

    final ringSections = <PieChartSectionData>[
      if (photoBytes > 0)
        PieChartSectionData(
            value: photoBytes.toDouble(),
            color: _categoryColors[StorageCategory.images],
            radius: 5,
            showTitle: false),
      if (videoBytes > 0)
        PieChartSectionData(
            value: videoBytes.toDouble(),
            color: _categoryColors[StorageCategory.videos],
            radius: 5,
            showTitle: false),
      if (docBytes > 0)
        PieChartSectionData(
            value: docBytes.toDouble(),
            color: _categoryColors[StorageCategory.files],
            radius: 5,
            showTitle: false),
      if (voiceBytes > 0)
        PieChartSectionData(
            value: voiceBytes.toDouble(),
            color: _categoryColors[StorageCategory.audio],
            radius: 5,
            showTitle: false),
      if (widget.chat.sizeBytes > 0)
        PieChartSectionData(
            value: widget.chat.sizeBytes.toDouble(),
            color: _categoryColors[StorageCategory.database],
            radius: 5,
            showTitle: false),
    ];

    final mediaList = [..._photos, ..._videos];
    final fileList = [..._docs, ..._voices];
    final maxH = MediaQuery.sizeOf(context).height * 0.85;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  // Avatar with segmented colored ring + total size + name
                  Center(
                    child: SizedBox(
                      width: 96,
                      height: 96,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (ringSections.isNotEmpty)
                            PieChart(
                              PieChartData(
                                sectionsSpace: 3,
                                centerSpaceRadius: 40,
                                startDegreeOffset: -90,
                                sections: ringSections,
                              ),
                            ),
                          _ChatAvatar(
                            name: widget.displayName,
                            avatarUrl: widget.avatarUrl,
                            isGroup: widget.isGroup,
                            radius: 36,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    StorageCalculator.formatBytes(totalBytes),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.displayName,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Checkable category rows
                  Card(
                    elevation: 0,
                    color: scheme.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        _buildCheckRow(
                          label: 'Photos (${_photos.length})',
                          size: StorageCalculator.formatBytes(photoBytes),
                          color: _categoryColors[StorageCategory.images]!,
                          checked: _clearPhotos,
                          onTap: () =>
                              setState(() => _clearPhotos = !_clearPhotos),
                        ),
                        const Divider(height: 1, indent: 52),
                        _buildCheckRow(
                          label: 'Videos (${_videos.length})',
                          size: StorageCalculator.formatBytes(videoBytes),
                          color: _categoryColors[StorageCategory.videos]!,
                          checked: _clearVideos,
                          onTap: () =>
                              setState(() => _clearVideos = !_clearVideos),
                        ),
                        const Divider(height: 1, indent: 52),
                        _buildCheckRow(
                          label: 'Documents (${_docs.length})',
                          size: StorageCalculator.formatBytes(docBytes),
                          color: _categoryColors[StorageCategory.files]!,
                          checked: _clearDocs,
                          onTap: () => setState(() => _clearDocs = !_clearDocs),
                        ),
                        const Divider(height: 1, indent: 52),
                        _buildCheckRow(
                          label: 'Voice messages (${_voices.length})',
                          size: StorageCalculator.formatBytes(voiceBytes),
                          color: _categoryColors[StorageCategory.audio]!,
                          checked: _clearVoice,
                          onTap: () =>
                              setState(() => _clearVoice = !_clearVoice),
                        ),
                        const Divider(height: 1, indent: 52),
                        _buildCheckRow(
                          label: 'Cached messages (${widget.chat.messageCount})',
                          size: StorageCalculator.formatBytes(
                              widget.chat.sizeBytes),
                          color: _categoryColors[StorageCategory.database]!,
                          checked: _clearMessagesCache,
                          onTap: () => setState(
                              () => _clearMessagesCache = !_clearMessagesCache),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Media | Files sub-tabs
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => setState(() => _subTab = 0),
                          child: Column(
                            children: [
                              Text(
                                'Media (${mediaList.length})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _subTab == 0
                                      ? Colors.pinkAccent
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: 2.5,
                                color: _subTab == 0
                                    ? Colors.pinkAccent
                                    : Colors.transparent,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Expanded(
                        child: TextButton(
                          onPressed: () => setState(() => _subTab = 1),
                          child: Column(
                            children: [
                              Text(
                                'Files (${fileList.length})',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _subTab == 1
                                      ? Colors.pinkAccent
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                height: 2.5,
                                color: _subTab == 1
                                    ? Colors.pinkAccent
                                    : Colors.transparent,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  if (_subTab == 0)
                    mediaList.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text('No cached media in this chat',
                                  style:
                                      TextStyle(color: scheme.onSurfaceVariant)),
                            ),
                          )
                        : GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: mediaList.length,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 4,
                              mainAxisSpacing: 4,
                            ),
                            itemBuilder: (context, i) {
                              final msg = mediaList[i];
                              final fileName =
                                  fileNameFromUrl(msg.content).toLowerCase();
                              final local = _localByName[fileName];
                              final isVid = msg.type == MessageType.VIDEO;
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Material(
                                  color: Colors.grey.shade900,
                                  child: InkWell(
                                    onTap: () {
                                      if (local != null) {
                                        _openMediaPreview(context, local);
                                      }
                                    },
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (!isVid && local != null)
                                          Image.file(local.file,
                                              fit: BoxFit.cover,
                                              cacheWidth: 300)
                                        else if (!isVid)
                                          Image.network(msg.mediaUrl,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  const Icon(
                                                      Icons.image_outlined,
                                                      color: Colors.white54))
                                        else
                                          const Center(
                                            child: Icon(
                                              Icons.play_circle_fill_rounded,
                                              color: Colors.white,
                                              size: 32,
                                            ),
                                          ),
                                        if (local != null)
                                          Positioned(
                                            left: 4,
                                            bottom: 4,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 5,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withValues(alpha: 0.65),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                StorageCalculator.formatBytes(
                                                    local.bytes),
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          )
                  else
                    fileList.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: Text('No cached files in this chat',
                                  style:
                                      TextStyle(color: scheme.onSurfaceVariant)),
                            ),
                          )
                        : Column(
                            children: fileList.map((m) {
                              final name = fileNameFromUrl(m.content);
                              return ListTile(
                                dense: true,
                                leading: Icon(
                                  m.type == MessageType.VOICE
                                      ? Icons.mic_rounded
                                      : Icons.insert_drive_file_outlined,
                                  color: Colors.pinkAccent,
                                ),
                                title: Text(
                                  name.isNotEmpty ? name : m.previewText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }).toList(),
                          ),
                ],
              ),
            ),

            // Sticky bottom CTA button
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.pinkAccent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed:
                      (_selectedBytes <= 0 || _clearing) ? null : _clearSelected,
                  child: _clearing
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          'Clear Cache ${StorageCalculator.formatBytes(_selectedBytes)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCheckRow({
    required String label,
    required String size,
    required Color color,
    required bool checked,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: checked ? color : Colors.transparent,
          border: Border.all(color: color, width: 2),
        ),
        child: checked
            ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
            : null,
      ),
      title: Text(label, style: const TextStyle(fontSize: 14)),
      trailing: Text(
        size,
        style: const TextStyle(
          color: Colors.pinkAccent,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
        ),
      ),
    );
  }
}

// =============================================================================
// Shared Media Grid Tile & Previewers
// =============================================================================

bool _isVideoEntry(StorageEntry entry) {
  if (entry.category == StorageCategory.videos) return true;
  final lower = entry.name.toLowerCase();
  return lower.endsWith('.mp4') ||
      lower.endsWith('.mov') ||
      lower.endsWith('.mkv') ||
      lower.endsWith('.webm') ||
      lower.endsWith('.avi') ||
      lower.endsWith('.3gp') ||
      lower.endsWith('.m4v');
}

bool _isImageEntry(StorageEntry entry) {
  if (entry.category == StorageCategory.images) return true;
  final lower = entry.name.toLowerCase();
  return lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.png') ||
      lower.endsWith('.gif') ||
      lower.endsWith('.webp');
}

void _openMediaPreview(BuildContext context, StorageEntry entry) {
  if (_isImageEntry(entry)) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black87,
        barrierDismissible: true,
        pageBuilder: (_, __, ___) => _CachedImageViewer(entry: entry),
      ),
    );
  } else if (_isVideoEntry(entry)) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _CachedVideoPlayer(entry: entry)),
    );
  }
}

class _MediaGridTile extends StatelessWidget {
  final StorageEntry entry;
  final bool selected;
  final VoidCallback onToggleSelect;
  final VoidCallback onTap;

  const _MediaGridTile({
    required this.entry,
    required this.selected,
    required this.onToggleSelect,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isImage = _isImageEntry(entry);
    final isVideo = _isVideoEntry(entry);

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Material(
        color: Colors.grey.shade900,
        child: InkWell(
          onTap: (isImage || isVideo) ? onTap : null,
          onLongPress: onToggleSelect,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (isImage)
                Image.file(
                  entry.file,
                  fit: BoxFit.cover,
                  cacheWidth: 320,
                  errorBuilder: (_, __, ___) => const Center(
                    child: Icon(Icons.broken_image_outlined,
                        color: Colors.white54),
                  ),
                )
              else
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF2B1A24), Color(0xFF141118)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.play_circle_fill_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          entry.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Positioned(
                top: 5,
                right: 5,
                child: GestureDetector(
                  onTap: onToggleSelect,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? Colors.pinkAccent
                          : Colors.black.withValues(alpha: 0.45),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: selected
                        ? const Icon(Icons.check_rounded,
                            size: 14, color: Colors.white)
                        : null,
                  ),
                ),
              ),
              Positioned(
                left: 4,
                bottom: 4,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    StorageCalculator.formatBytes(entry.bytes),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatAvatar extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final bool isGroup;
  final double radius;

  const _ChatAvatar({
    required this.name,
    required this.avatarUrl,
    required this.isGroup,
    this.radius = 22,
  });

  @override
  Widget build(BuildContext context) {
    final url = avatarUrl?.trim() ?? '';
    final fallback = isGroup
        ? Icon(Icons.group_rounded, color: Colors.white, size: radius)
        : Text(
            name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: radius * 0.78,
            ),
          );

    return CircleAvatar(
      radius: radius,
      backgroundColor: Colors.pinkAccent,
      child: url.isNotEmpty
          ? ClipOval(
              child: Image.network(
                url,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => fallback,
              ),
            )
          : fallback,
    );
  }
}

class _CachedImageViewer extends StatelessWidget {
  final StorageEntry entry;
  const _CachedImageViewer({required this.entry});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.pop(context),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image.file(entry.file, fit: BoxFit.contain),
              ),
            ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: IconButton(
                  color: Colors.white,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CachedVideoPlayer extends StatefulWidget {
  final StorageEntry entry;
  const _CachedVideoPlayer({required this.entry});

  @override
  State<_CachedVideoPlayer> createState() => _CachedVideoPlayerState();
}

class _CachedVideoPlayerState extends State<_CachedVideoPlayer> {
  late final VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.entry.file.path))
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _ready = true);
        _controller.play();
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          widget.entry.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: Center(
        child: _ready
            ? GestureDetector(
                onTap: () => setState(() {
                  _controller.value.isPlaying
                      ? _controller.pause()
                      : _controller.play();
                }),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AspectRatio(
                      aspectRatio: _controller.value.aspectRatio,
                      child: VideoPlayer(_controller),
                    ),
                    if (!_controller.value.isPlaying)
                      const Icon(
                        Icons.play_circle_fill_rounded,
                        color: Colors.white70,
                        size: 64,
                      ),
                  ],
                ),
              )
            : const CircularProgressIndicator(color: Colors.pinkAccent),
      ),
    );
  }
}
