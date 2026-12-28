import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/custom_icon.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/badge_type.dart';
import 'package:PiliPlus/models_new/download/download_info.dart';
import 'package:PiliPlus/models_new/fav/fav_folder/list.dart';
import 'package:PiliPlus/grpc/bilibili/app/listener/v1.pbenum.dart' show PlaylistSource;
import 'package:PiliPlus/models_new/fav/fav_detail/media.dart';
import 'package:PiliPlus/pages/audio/view.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/models_new/history/list.dart';
import 'package:PiliPlus/models_new/later/list.dart';
import 'package:PiliPlus/models_new/sub/sub/list.dart';
import 'package:PiliPlus/pages/history/widgets/item.dart' show onPushHistory;
import 'package:PiliPlus/pages/later/widgets/video_card_h_later.dart' show onPushLater;
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/subscription/widgets/item.dart' show onPushSub;
import 'package:PiliPlus/services/download/download_library_service.dart';
import 'package:PiliPlus/utils/bili_utils.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class MineSubSection extends StatelessWidget {
  const MineSubSection({super.key, required this.controller});
  final MineController controller;

  static const _tabs = <({IconData icon, String title})>[
    (icon: CustomIcons.history, title: '观看记录'),
    (icon: CustomIcons.folderDownloadOutline, title: '离线缓存'),
    (icon: CustomIcons.watch_later_outlined, title: '稍后再看'),
    (icon: CustomIcons.subscriptions_outlined, title: '我的订阅'),
    (icon: Icons.star_border_rounded, title: '我的收藏'),
  ];

  void _onTapTab(int index) {
    controller.activeSubTab.value = index;
    MineRefreshMixin? ctr = switch (index) {
      0 => controller.historyCtr,
      2 => controller.laterCtr,
      3 => controller.subCtr,
      4 => controller.favVideoCtr,
      _ => null,
    };
    if (ctr != null && ctr.loadingState.value is! Success) {
      ctr.queryData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      final activeIndex = controller.activeSubTab.value;
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: List.generate(_tabs.length, (index) {
                final item = _tabs[index];
                final selected = activeIndex == index;
                final color = selected ? theme.colorScheme.primary : theme.colorScheme.secondary;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _onTapTab(index),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: selected
                          ? BoxDecoration(
                              color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.45),
                              borderRadius: Style.mdRadius,
                            )
                          : null,
                      child: Column(
                        spacing: 5,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(item.icon, color: color, size: 22),
                          Text(
                            item.title,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                              color: selected ? theme.colorScheme.primary : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
          Divider(height: 16, color: theme.colorScheme.outline.withValues(alpha: 0.12)),
          _buildActiveList(theme, activeIndex),
        ],
      );
    });
  }
  Widget _buildActiveList(ThemeData theme, int index) {
    return switch (index) {
      0 => Obx(() => _buildRemoteList<HistoryItemModel>(
            theme,
            controller.historyCtr!,
            (item) {
              final cover = item.cover?.isNotEmpty == true ? item.cover : item.covers?.firstOrNull ?? '';
              final badgeText = item.hasDuration
                  ? (item.progress == -1
                      ? '已看完'
                      : '${DurationUtils.formatDuration(item.progress)}/${DurationUtils.formatDuration(item.duration)}')
                  : item.badge;
              return _rowCard(
                theme,
                cover: cover,
                title: item.title ?? '',
                subTitle: item.authorName ?? item.showTitle ?? '',
                badge: badgeText,
                onTap: () => onPushHistory(item).whenComplete(() => controller.historyCtr!.onRefresh(isManual: false)),
              );
            },
          )),
      1 => _buildDownloadList(theme),
      2 => Obx(() => _buildRemoteList<LaterItemModel>(
            theme,
            controller.laterCtr!,
            (item) {
              final badgeText = (item.duration != null && item.duration != 0)
                  ? (item.progress == -1 ? '已看完' : DurationUtils.formatDuration(item.duration))
                  : null;
              return _rowCard(
                theme,
                cover: item.pic,
                title: item.title ?? '',
                subTitle: item.owner?.name ?? '',
                badge: badgeText,
                onTap: () => onPushLater(item).whenComplete(() => controller.laterCtr!.onRefresh(isManual: false)),
              );
            },
          )),
      3 => Obx(() => _buildRemoteList<SubItemModel>(
            theme,
            controller.subCtr!,
            (item) => _rowCard(
              theme,
              cover: item.cover,
              title: item.title ?? '',
              subTitle: '${item.upper?.name ?? ''} · ${item.mediaCount ?? 0}个内容',
              badge: item.type2Label,
              onTap: () => onPushSub(item.type2Label, Utils.makeHeroTag(item.id), item)
                  ?.whenComplete(() => controller.subCtr!.onRefresh(isManual: false)),
            ),
          )),
      _ => Obx(() => _buildRemoteList<FavDetailItemModel>(
            theme,
            controller.favVideoCtr!,
            (item) {
              final badgeText = (item.duration != null && item.duration! > 0)
                  ? DurationUtils.formatDuration(item.duration)
                  : null;
              return _rowCard(
                theme,
                cover: item.cover,
                title: item.title ?? '',
                subTitle: item.upper?.name ?? '',
                badge: badgeText,
                onTap: () {
                  if (const [1, 9].contains(item.attr)) {
                    Get.toNamed('/member?mid=${item.upper?.mid}');
                    return;
                  }
                  if (item.type == 12 && item.id != null) {
                    AudioPage.toAudioPage(oid: item.id!, itemType: 3, from: PlaylistSource.AUDIO_CARD);
                  } else if (item.type == 24 && item.ogv?.seasonId != null) {
                    PageUtils.viewPgc(seasonId: item.ogv!.seasonId, epId: item.id);
                  } else if (item.bvid != null && item.ugc?.firstCid != null) {
                    PageUtils.toVideoPage(
                      bvid: item.bvid!,
                      cid: item.ugc!.firstCid!,
                      cover: item.cover,
                      title: item.title,
                    );
                  }
                },
              );
            },
          )),
    };
  }

  Widget _buildDownloadList(ThemeData theme) {
    if (!Get.isRegistered<DownloadLibraryService>()) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: Text('暂无离线缓存')));
    }
    final lib = Get.find<DownloadLibraryService>();
    return Obx(() {
      final List<DownloadSeasonInfo> seasons = lib.seasons;
      if (seasons.isEmpty) {
        return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: Text('暂无离线缓存')));
      }
      return ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        itemCount: seasons.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final s = seasons[i];
          final firstEntry = s.pages.firstOrNull?.entries.firstOrNull;
          final cover = s.seasonInfo?.cover ?? firstEntry?.cover ?? '';
          final videoCount = s.pages.fold(0, (a, b) => a + b.entries.length);
          return _rowCard(
            theme,
            cover: cover,
            title: s.seasonInfo?.title ?? firstEntry?.title ?? '缓存合集',
            subTitle: '${s.seasonInfo?.uname ?? firstEntry?.ownerName ?? '本地缓存'} · 共$videoCount个视频',
            badge: '${videoCount}P',
            onTap: () => Get.toNamed('/download'),
          );
        },
      );
    });
  }

  Widget _buildRemoteList<T>(ThemeData theme, MineRefreshMixin<dynamic, T> tabCtr, Widget Function(T item) builder) {
    return switch (tabCtr.loadingState.value) {
      Loading() => const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: CircularProgressIndicator())),
      Success(:final response) => (response == null || response.isEmpty)
          ? const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: Text('暂无内容')))
          : ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              itemCount: response.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                if (i == response.length - 1) tabCtr.onLoadMore();
                return builder(response[i]);
              },
            ),
      Error(:final errMsg) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Center(child: TextButton(onPressed: tabCtr.onRefresh, child: Text(errMsg ?? '加载失败，点击重试'))),
        ),
    };
  }

  Widget _rowCard(ThemeData theme, {required String? cover, required String title, required String subTitle, String? badge, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 86,
        child: Row(
          spacing: 12,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 138,
                height: 86,
                child: Stack(
                  children: [
                    NetworkImgLayer(src: cover, width: 138, height: 86),
                    if (badge != null && badge.isNotEmpty) PBadge(text: badge, right: 5, bottom: 5, type: PBadgeType.gray),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.35)),
                  Text(subTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: theme.colorScheme.outline)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}