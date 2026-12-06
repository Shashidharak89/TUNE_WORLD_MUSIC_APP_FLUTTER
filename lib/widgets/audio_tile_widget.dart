import '../widgets/tune_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../views/playlist_details_screen.dart';

import 'package:flutter/material.dart';

import 'package:provider/provider.dart';
import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';

import '../models/audio_model.dart';
import '../providers/auth_provider.dart';
import '../providers/audio_provider.dart';
import '../providers/playlist_provider.dart';
import '../providers/download_provider.dart';
import '../services/audio_handler.dart';
import '../services/file_picker_service.dart';
import '../theme/app_theme.dart';
import 'platform_file_image.dart';

class AudioTileWidget extends StatelessWidget {
  final AudioModel audio;
  final TuneWorldAudioHandler audioHandler;
  final List<AudioModel> playlistQueue;
  final int? index;
  final Future<bool> Function()? onFetchMore;
  final String? playlistId;
  final String? playlistName;
  final String? playlistOwnerId;
  final bool? isPlaylistOwner;
  final bool isDownloadedScreen;
  final VoidCallback? onDeleteDownloaded;
  final bool isMultiSelectMode;
  final bool isMultiSelected;
  final VoidCallback? onToggleSelect;
  final VoidCallback? onLongPress;

  const AudioTileWidget({
    super.key,
    required this.audio,
    required this.audioHandler,
    this.playlistQueue = const [],
    this.index,
    this.onFetchMore,
    this.playlistId,
    this.playlistName,
    this.playlistOwnerId,
    this.isPlaylistOwner,
    this.isDownloadedScreen = false,
    this.onDeleteDownloaded,
    this.isMultiSelectMode = false,
    this.isMultiSelected = false,
    this.onToggleSelect,
    this.onLongPress,
  });

  void showOptionsMenu(BuildContext context, {bool fromPlayer = false}) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final isOwner = auth.isLoggedIn && auth.user?.id == audio.userId;

    final uid = auth.user?.id;
    final url = Uri.tryParse(audio.audioUrl);
    final cloudTrack =
        audio.id.isNotEmpty &&
        (url?.scheme == 'https' || url?.scheme == 'http');
    final messenger = ScaffoldMessenger.of(context);
    final likeState = uid != null && cloudTrack
        ? ApiService.isLiked(uid, audio.id)
        : null;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xff202020),
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        Widget action(IconData icon, String title, VoidCallback callback) =>
            ListTile(
              minTileHeight: 59,
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(icon, size: 25, color: const Color(0xffb3b3b3)),
              title: Text(
                title,
                style: const TextStyle(color: Colors.white, fontSize: 16),
              ),
              onTap: () {
                Navigator.pop(ctx);
                callback();
              },
            );
        return FractionallySizedBox(
          heightFactor: .90,
          child: SafeArea(
            top: false,
            child: ListView(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: SizedBox.square(
                    dimension: 52,
                    child: audio.thumbnailImageUrl.isEmpty
                        ? const Icon(Icons.music_note)
                        : Image.network(
                            audio.thumbnailImageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.music_note),
                          ),
                  ),
                  title: Text(audio.name, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(audio.userName ?? '', style: const TextStyle(color: Color(0xffb3b3b3))),
                ),
                const Divider(color: Colors.white12),
                if (cloudTrack && audio.visibility != 'private')
                  action(
                    Icons.share_outlined,
                    defaultTargetPlatform == TargetPlatform.android && !kIsWeb
                        ? 'Share'
                        : 'Copy share link',
                    () async {
                      if (!kIsWeb &&
                          defaultTargetPlatform == TargetPlatform.android) {
                        await const MethodChannel('tune_world/share')
                            .invokeMethod<void>('share', audio.audioUrl);
                      } else {
                        await Clipboard.setData(
                          ClipboardData(text: audio.audioUrl),
                        );
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Song link copied')),
                        );
                      }
                    },
                  ),
                if (likeState != null)
                  StreamBuilder<bool>(
                    stream: likeState,
                    builder: (context, snap) {
                      if (snap.hasError)
                        return const ListTile(title: Text('Likes unavailable'));
                      if (!snap.hasData)
                        return const SizedBox(
                          height: 59,
                          child: Center(child: LinearProgressIndicator()),
                        );
                      final liked = snap.data!;
                      return action(
                        liked ? Icons.favorite : Icons.favorite_outline,
                        liked ? 'Unlike' : 'Like',
                        () async {
                          try {
                            await ApiService.setLiked(uid!, audio.id, !liked);
                          } catch (_) {
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text('Could not update Liked Songs'),
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                if (uid != null && cloudTrack)
                  action(
                    Icons.playlist_add,
                    'Add to Playlist',
                    () => _showAddToPlaylistDialog(context),
                  ),
                if (playlistId != null &&
                    isPlaylistOwner == true &&
                    playlistId != ApiService.likedPlaylistId)
                  action(
                    Icons.playlist_remove,
                    'Remove from current playlist',
                    () => _confirmRemoveFromPlaylist(context),
                  ),
                action(
                  Icons.skip_next_outlined,
                  'Play next',
                  () => audioHandler.enqueue(audio, next: true),
                ),
                action(
                  Icons.queue_music,
                  'Add to queue',
                  () => audioHandler.enqueue(audio),
                ),
                if (fromPlayer && playlistId != null)
                  action(Icons.library_music_outlined, 'Go to playlist', () {
                    final navigator = Navigator.of(context);
                    navigator.popUntil((route) => route.isFirst);
                    navigator.push(
                      MaterialPageRoute(
                        builder: (_) => PlaylistDetailsScreen(
                          playlistId: playlistId!,
                          audioHandler: audioHandler,
                        ),
                      ),
                    );
                  }),
                if (fromPlayer)
                  action(Icons.bedtime_outlined, 'Sleep timer', () async {
                    final minutes = await showDialog<int>(
                      context: context,
                      builder: (dialog) => SimpleDialog(
                        title: const Text('Sleep timer'),
                        children: [
                          for (final min in [15, 30, 45, 60, 0])
                            SimpleDialogOption(
                              onPressed: () => Navigator.pop(dialog, min),
                              child: Text(
                                min == 0 ? 'Turn off' : '$min minutes',
                              ),
                            ),
                        ],
                      ),
                    );
                    if (minutes != null) {
                      audioHandler.setSleepTimer(minutes);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            minutes == 0
                                ? 'Sleep timer off'
                                : 'Playback will pause in $minutes minutes',
                          ),
                        ),
                      );
                    }
                  }),
                action(
                  Icons.info_outline,
                  'View song details',
                  () => showDialog(
                    context: context,
                    builder: (_) => TuneDialog(
                      title: Text(audio.name),
                      content: Text(
                        [
                          if (audio.userName != null) audio.userName!,
                          audio.visibility,
                          if (audio.mimeType != null) audio.mimeType!,
                          if (audio.duration != null)
                            '${audio.duration!.round()} seconds',
                          if (audio.bytes != null) '${audio.bytes} bytes',
                        ].join('\n'),
                      ),
                    ),
                  ),
                ),
                if (cloudTrack)
                  action(Icons.download_outlined, 'Download track', () async {
                    final downloads = context.read<DownloadProvider>();
                    final ok = await downloads.downloadTrack(audio);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          ok
                              ? 'Downloaded ${audio.name}'
                              : downloads.errorMessage ?? 'Download failed',
                        ),
                      ),
                    );
                  }),
                if (isOwner && cloudTrack)
                  action(
                    Icons.edit_outlined,
                    'Edit song',
                    () => _showEditAudioDialog(context),
                  ),
                if (isOwner && cloudTrack)
                  action(
                    Icons.delete_outline,
                    'Delete song',
                    () => _confirmDeleteAudio(context),
                  ),
                if (isDownloadedScreen && onDeleteDownloaded != null)
                  action(
                    Icons.delete_outline,
                    'Remove offline download',
                    onDeleteDownloaded!,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAddToPlaylistDialog(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final playlistProv = Provider.of<PlaylistProvider>(context, listen: false);

    if (!auth.isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please login to add songs to your playlist'),
        ),
      );
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final uid = auth.token!;
    playlistProv.fetchMyPlaylists(
      token: auth.token!,
      page: 1,
      pageSize: 100,
      search: '',
    );

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Consumer<PlaylistProvider>(
          builder: (context, pProv, child) {
            if (pProv.isLoadingMy) {
              return const SizedBox(
                height: 200,
                child: Center(
                  child: CircularProgressIndicator(
                    color: AppTheme.primaryAccent,
                  ),
                ),
              );
            }

            if (pProv.myPlaylists.isEmpty && pProv.errorMessage != null) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text(pProv.errorMessage!),
              );
            }
            if (pProv.myPlaylists.isEmpty) {
              return Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: const [
                    Icon(Icons.playlist_play, size: 48, color: Colors.grey),
                    SizedBox(height: 12),
                    Text(
                      'No playlists found. Create one first in the Playlists tab!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              );
            }

            return Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: Text(
                      'Add "${audio.name}" to Playlist',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const Divider(color: Colors.white12),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount:
                          pProv.myPlaylists.length +
                          (pProv.myPage < pProv.myTotalPages ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == pProv.myPlaylists.length) {
                          return TextButton(
                            onPressed: pProv.isLoadingMoreMy
                                ? null
                                : () => pProv.loadMoreMyPlaylists(uid),
                            child: const Text('More playlists'),
                          );
                        }
                        final pl = pProv.myPlaylists[index];
                        if (pl.id == playlistId) return const SizedBox.shrink();
                        return ListTile(
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: AppTheme.purpleAccent.withValues(
                                alpha: 0.3,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.queue_music,
                              color: AppTheme.primaryAccent,
                            ),
                          ),
                          title: Text(
                            pl.name,
                            style: const TextStyle(color: Colors.white),
                          ),
                          subtitle: Text(
                            'Visibility: ${pl.visibility}',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                            ),
                          ),
                          onTap: () async {
                            Navigator.pop(ctx);
                            final progress = messenger.showSnackBar(
                              const SnackBar(
                                duration: Duration(days: 1),
                                content: Row(
                                  children: [
                                    SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    SizedBox(width: 12),
                                    Text('Adding song…'),
                                  ],
                                ),
                              ),
                            );
                            final added = await pProv.addAudioToPlaylist(
                              token: uid,
                              playlistId: pl.id,
                              audioId: audio.id,
                            );
                            progress.close();
                            if (messenger.mounted) {
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(switch (added) {
                                    true => 'Added to "${pl.name}"',
                                    false => 'Already in "${pl.name}"',
                                    null =>
                                      pProv.errorMessage ??
                                          'Could not add song. Please retry.',
                                  }),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _confirmRemoveFromPlaylist(BuildContext context) {
    if (playlistId == null) return;
    showDialog(
      context: context,
      builder: (ctx) => TuneDialog(
        backgroundColor: AppTheme.cardBg,
        title: const Text(
          'Remove from Playlist',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Remove "${audio.name}" from this playlist?',
          style: const TextStyle(color: Colors.grey),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orangeAccent,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = Provider.of<AuthProvider>(context, listen: false);
              final pProv = Provider.of<PlaylistProvider>(
                context,
                listen: false,
              );
              final success = await pProv.removeAudioFromPlaylist(
                token: auth.token!,
                playlistId: playlistId!,
                audioId: audio.id,
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Removed from playlist'
                          : (pProv.errorMessage ??
                                'Failed to remove from playlist'),
                    ),
                  ),
                );
              }
            },
            child: const Text('Remove', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showEditAudioDialog(BuildContext context) {
    final nameController = TextEditingController(text: audio.name);
    String visibility = audio.visibility;
    PlatformFile? selectedThumbnail;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return TuneDialog(
            backgroundColor: AppTheme.cardBg,
            title: const Text(
              'Edit Audio Track',
              style: TextStyle(color: Colors.white),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Track Title',
                      labelStyle: const TextStyle(color: Colors.grey),
                      enabledBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: Colors.white24),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(
                          color: AppTheme.primaryAccent,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: visibility,
                    dropdownColor: AppTheme.cardBg,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Visibility',
                      labelStyle: const TextStyle(color: Colors.grey),
                      enabledBorder: OutlineInputBorder(
                        borderSide: const BorderSide(color: Colors.white24),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: const BorderSide(
                          color: AppTheme.primaryAccent,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'public', child: Text('Public')),
                      DropdownMenuItem(
                        value: 'private',
                        child: Text('Private'),
                      ),
                      DropdownMenuItem(
                        value: 'unlisted',
                        child: Text('Unlisted'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => visibility = val);
                    },
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final res = await FilePickerService.pickFiles(
                        type: FileType.image,
                      );
                      if (res.isNotEmpty) {
                        setState(() => selectedThumbnail = res.first);
                      }
                    },

                    icon: const Icon(
                      Icons.image,
                      color: AppTheme.primaryAccent,
                    ),
                    label: Text(
                      selectedThumbnail != null
                          ? selectedThumbnail!.name
                          : 'Change Cover Image',
                      style: const TextStyle(color: Colors.white70),
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white24),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  if (selectedThumbnail != null) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: AppTheme.primaryAccent,
                            width: 1.5,
                          ),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: PlatformFileImage(
                                file: selectedThumbnail!,
                              ),
                            ),

                            Positioned(
                              top: 2,
                              right: 2,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    selectedThumbnail = null;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: const BoxDecoration(
                                    color: Colors.redAccent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.close,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryAccent,
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final auth = Provider.of<AuthProvider>(
                    context,
                    listen: false,
                  );
                  final audioProv = Provider.of<AudioProvider>(
                    context,
                    listen: false,
                  );

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Updating audio...')),
                  );

                  final success = await audioProv.updateAudio(
                    token: auth.token!,
                    audioId: audio.id,
                    name: nameController.text.trim(),
                    visibility: visibility,
                    thumbnailFile: selectedThumbnail,
                  );

                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          success
                              ? 'Audio updated successfully!'
                              : (audioProv.errorMessage ??
                                    'Failed to update audio'),
                        ),
                      ),
                    );
                  }
                },
                child: const Text(
                  'Save Changes',
                  style: TextStyle(color: Colors.black),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmDeleteAudio(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => TuneDialog(
        backgroundColor: AppTheme.cardBg,
        title: const Text(
          'Delete Audio Track',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Are you sure you want to permanently delete "${audio.name}"? This action cannot be undone.',
          style: const TextStyle(color: Colors.grey),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = Provider.of<AuthProvider>(context, listen: false);
              final audioProv = Provider.of<AudioProvider>(
                context,
                listen: false,
              );

              final success = await audioProv.deleteAudio(
                token: auth.token!,
                audioId: audio.id,
              );

              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Audio deleted successfully!'
                          : (audioProv.errorMessage ??
                                'Failed to delete audio'),
                    ),
                  ),
                );
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      builder: (context, mediaSnap) {
        final currentMedia = mediaSnap.data;
        final isSelected =
            currentMedia != null &&
            ((currentMedia.id.isNotEmpty && currentMedia.id == audio.id) ||
                currentMedia.extras?['url'] == audio.audioUrl);

        return StreamBuilder<PlaybackState>(
          stream: audioHandler.playbackState,
          builder: (context, stateSnap) {
            final isPlaying = isSelected && (stateSnap.data?.playing ?? false);

            final tileSelected = isMultiSelectMode
                ? isMultiSelected
                : isSelected;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              color: tileSelected
                  ? AppTheme.primaryAccent.withValues(alpha: .10)
                  : Colors.transparent,
              child: ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: playlistId == null ? 4 : 0,
                ),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isMultiSelectMode)
                      Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: Checkbox(
                          value: isMultiSelected,
                          activeColor: AppTheme.primaryAccent,
                          checkColor: Colors.black,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                          onChanged: (_) => onToggleSelect?.call(),
                        ),
                      ),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 50,
                            height: 50,
                            color: AppTheme.purpleAccent.withValues(alpha: 0.2),
                            child: audio.thumbnailImageUrl.isNotEmpty
                                ? Image.network(
                                    audio.thumbnailImageUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => const Icon(
                                      Icons.music_note,
                                      color: AppTheme.primaryAccent,
                                    ),
                                  )
                                : const Icon(
                                    Icons.music_note,
                                    color: AppTheme.primaryAccent,
                                  ),
                          ),
                          if (isSelected)
                            Container(
                              width: 50,
                              height: 50,
                              color: Colors.black.withValues(alpha: 0.45),
                              child: Icon(
                                isPlaying
                                    ? Icons.graphic_eq_rounded
                                    : Icons.play_arrow_rounded,
                                color: AppTheme.primaryAccent,
                                size: 28,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        audio.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: tileSelected
                              ? FontWeight.bold
                              : FontWeight.w600,
                          fontSize: 15,
                          color: tileSelected
                              ? AppTheme.primaryAccent
                              : Colors.white,
                        ),
                      ),
                    ),
                    if (isSelected && !isMultiSelectMode)
                      Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryAccent,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isPlaying ? 'PLAYING' : 'PAUSED',
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
                subtitle: Row(
                  children: [
                    Expanded(
                      child: Text(
                        audio.userName ?? 'Tune World Artist',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: tileSelected ? Colors.white70 : Colors.white60,
                        ),
                      ),
                    ),
                    if (audio.visibility != 'public')
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        margin: const EdgeInsets.only(left: 6),
                        decoration: BoxDecoration(
                          color: audio.visibility == 'private'
                              ? Colors.red.withValues(alpha: 0.2)
                              : Colors.orange.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          audio.visibility,
                          style: TextStyle(
                            fontSize: 10,
                            color: audio.visibility == 'private'
                                ? Colors.redAccent
                                : Colors.orangeAccent,
                          ),
                        ),
                      ),
                  ],
                ),
                trailing: isMultiSelectMode
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (playlistId == null)
                            IconButton(
                              icon: Icon(
                                isSelected
                                    ? (isPlaying
                                          ? Icons.pause_circle_filled_rounded
                                          : Icons.play_circle_fill_rounded)
                                    : Icons.play_arrow_rounded,
                                color: isSelected
                                    ? AppTheme.primaryAccent
                                    : Colors.white70,
                                size: 28,
                              ),
                              onPressed: () {
                                if (isSelected) {
                                  if (isPlaying) {
                                    audioHandler.pause();
                                  } else {
                                    audioHandler.play();
                                  }
                                } else {
                                  audioHandler.playTrack(
                                    audio,
                                    source: playlistName,
                                    playlistId: playlistId,
                                    ownerId: playlistOwnerId,
                                    queueList: playlistQueue,
                                    index: index,
                                    fetchMoreCallback: onFetchMore != null
                                        ? () async {
                                            final success =
                                                await onFetchMore!();
                                            if (success) {
                                              audioHandler.appendQueue(
                                                playlistQueue,
                                              );
                                            }
                                            return success;
                                          }
                                        : null,
                                  );
                                }
                              },
                            ),
                          IconButton(
                            icon: const Icon(
                              Icons.more_vert,
                              color: Colors.white70,
                            ),
                            onPressed: () => showOptionsMenu(context),
                          ),
                        ],
                      ),
                onTap: () {
                  if (isMultiSelectMode) {
                    onToggleSelect?.call();
                  } else {
                    if (isSelected) {
                      if (isPlaying) {
                        audioHandler.pause();
                      } else {
                        audioHandler.play();
                      }
                    } else {
                      audioHandler.playTrack(
                        audio,
                        source: playlistName,
                        playlistId: playlistId,
                        ownerId: playlistOwnerId,
                        queueList: playlistQueue,
                        index: index,
                        fetchMoreCallback: onFetchMore != null
                            ? () async {
                                final success = await onFetchMore!();
                                if (success) {
                                  audioHandler.appendQueue(playlistQueue);
                                }
                                return success;
                              }
                            : null,
                      );
                    }
                  }
                },
                onLongPress: () {
                  if (onLongPress != null) {
                    onLongPress!();
                  } else if (isMultiSelectMode) {
                    onToggleSelect?.call();
                  }
                },
              ),
            );
          },
        );
      },
    );
  }
}
