import '../widgets/desktop_queue.dart';
import 'catalog_search.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';

import '../providers/auth_provider.dart';
import '../providers/audio_provider.dart';
import '../providers/playlist_provider.dart';
import '../services/audio_handler.dart';
import '../services/file_picker_service.dart';
import '../theme/app_theme.dart';
import '../widgets/audio_tile_widget.dart';
import '../widgets/playlist_card_widget.dart';
import '../widgets/mini_player_widget.dart';
import '../widgets/platform_file_image.dart';
import 'auth_screen.dart';
import 'playlist_details_screen.dart';
import 'downloads_screen.dart';

class UploadQueueItem {
  final PlatformFile audioFile;
  final TextEditingController titleController;
  String visibility;
  PlatformFile? thumbnailFile;
  bool isUploading;
  double progress;
  int progressPercentage;
  String? error;

  UploadQueueItem({
    required this.audioFile,
    required String defaultTitle,
    this.visibility = 'public',
    this.thumbnailFile,
    this.isUploading = false,
    this.progress = 0.0,
    this.progressPercentage = 0,
    this.error,
  }) : titleController = TextEditingController(text: defaultTitle);

  void dispose() {
    titleController.dispose();
  }
}

class HomeScreen extends StatefulWidget {
  final TuneWorldAudioHandler audioHandler;

  const HomeScreen({super.key, required this.audioHandler});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  String _feedFilter = 'All';
  bool _isMultiSelectMode = false;
  final Set<String> _selectedAudioIds = {};

  // Controllers & Inputs
  String _uploadVisibility = 'public';

  // Multi-file batch upload queue state
  final List<UploadQueueItem> _uploadQueue = [];
  bool _isBatchUploading = false;
  String? _batchStatusMessage;

  final _playlistNameController = TextEditingController();
  String _playlistVisibility = 'public';
  PlatformFile? _selectedPlaylistCover;

  void _showBulkAddToPlaylistDialog(List<String> audioIds) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final pProv = Provider.of<PlaylistProvider>(context, listen: false);

    if (!auth.isLoggedIn) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AuthScreen()),
      );
      return;
    }

    pProv.fetchMyPlaylists(token: auth.token!, page: 1, pageSize: 100);

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Consumer<PlaylistProvider>(
          builder: (context, pProvider, _) {
            return SafeArea(
              child: Container(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Add ${audioIds.length} Song(s) to Playlist',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (pProvider.isLoadingMy)
                      const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryAccent,
                        ),
                      )
                    else if (pProvider.myPlaylists.isEmpty)
                      const Center(
                        child: Text(
                          'No personal playlists found. Create one first!',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    else
                      Expanded(
                        child: ListView.builder(
                          itemCount: pProvider.myPlaylists.length,
                          itemBuilder: (context, index) {
                            final pl = pProvider.myPlaylists[index];
                            return ListTile(
                              leading: const Icon(
                                Icons.playlist_add,
                                color: AppTheme.primaryAccent,
                              ),
                              title: Text(
                                pl.name,
                                style: const TextStyle(color: Colors.white),
                              ),
                              subtitle: Text(
                                'Visibility: ${pl.visibility.toUpperCase()}',
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                              onTap: () async {
                                Navigator.pop(ctx);
                                final success = await pProvider
                                    .bulkAddAudioToPlaylist(
                                      token: auth.token!,
                                      playlistId: pl.id,
                                      audioIds: audioIds,
                                    );
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        success
                                            ? 'Added ${audioIds.length} track(s) to "${pl.name}"'
                                            : (pProvider.errorMessage ??
                                                  'Failed to add tracks to playlist'),
                                      ),
                                    ),
                                  );
                                  setState(() {
                                    _isMultiSelectMode = false;
                                    _selectedAudioIds.clear();
                                  });
                                }
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _confirmBulkDelete(List<String> audioIds) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final audioProv = Provider.of<AudioProvider>(context, listen: false);

    if (!auth.isLoggedIn) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardBg,
        title: const Text(
          'Bulk Delete Audios',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Are you sure you want to delete ${audioIds.length} track(s)? Only audios uploaded by you will be deleted. This action cannot be undone.',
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
              final success = await audioProv.bulkDeleteAudios(
                token: auth.token!,
                audioIds: audioIds,
              );
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      success
                          ? 'Deleted ${audioIds.length} audio(s) successfully'
                          : (audioProv.errorMessage ??
                                'Failed to delete audios'),
                    ),
                  ),
                );
                setState(() {
                  _isMultiSelectMode = false;
                  _selectedAudioIds.clear();
                });
              }
            },
            child: const Text(
              'Delete All',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchInitialData();
    });
  }

  void _fetchInitialData() {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final audioProv = Provider.of<AudioProvider>(context, listen: false);
    final playlistProv = Provider.of<PlaylistProvider>(context, listen: false);

    audioProv.fetchPublicAudios(page: 1, pageSize: 50);
    playlistProv.fetchPublicPlaylists(page: 1, pageSize: 50);
    if (auth.isLoggedIn && auth.token != null) {
      audioProv.fetchMyAudios(token: auth.token!, page: 1, pageSize: 50);
    }
  }

  // File Picker Helpers (Multi-file audio selection support)
  Future<void> _pickAudioFiles() async {
    final result = await FilePickerService.pickFiles(
      type: FileType.audio,
      allowMultiple: true,
    );
    if (result.isNotEmpty) {
      setState(() {
        for (final picked in result) {
          String autoTitle = picked.name;
          if (autoTitle.contains('.')) {
            autoTitle = autoTitle.substring(0, autoTitle.lastIndexOf('.'));
          }
          autoTitle = autoTitle
              .replaceAll('_', ' ')
              .replaceAll('-', ' ')
              .trim();

          _uploadQueue.add(
            UploadQueueItem(
              audioFile: picked,
              defaultTitle: autoTitle,
              visibility: _uploadVisibility,
            ),
          );
        }
      });
    }
  }

  Future<void> _pickQueueItemCover(UploadQueueItem item) async {
    final result = await FilePickerService.pickFiles(type: FileType.image);
    if (result.isNotEmpty) {
      setState(() {
        item.thumbnailFile = result.first;
      });
    }
  }

  Future<void> _startBatchUpload() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final audioProv = Provider.of<AudioProvider>(context, listen: false);

    if (!auth.isLoggedIn) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AuthScreen()),
      );
      return;
    }

    if (_uploadQueue.isEmpty) return;

    setState(() {
      _isBatchUploading = true;
    });

    while (_uploadQueue.isNotEmpty) {
      final item = _uploadQueue.first;
      final title = item.titleController.text.trim();
      if (title.isEmpty) {
        setState(() {
          item.error = 'Title cannot be empty';
          _isBatchUploading = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Please enter a title for all queued tracks.'),
            ),
          );
        }
        return;
      }

      setState(() {
        item.isUploading = true;
        item.progress = 0.0;
        item.progressPercentage = 0;
        item.error = null;
        _batchStatusMessage =
            'Uploading (${_uploadQueue.length} remaining): $title (0%)';
      });

      final success = await audioProv.uploadAudio(
        token: auth.token!,
        name: title,
        visibility: item.visibility,
        audioFile: item.audioFile,
        thumbnailFile: item.thumbnailFile,
        onProgress: (bytesSent, totalBytes) {
          if (totalBytes > 0) {
            final double p = (bytesSent / totalBytes).clamp(0.0, 1.0);
            final int pct = (p * 100).toInt();
            if (mounted) {
              setState(() {
                item.progress = p;
                item.progressPercentage = pct;
                _batchStatusMessage =
                    'Uploading (${_uploadQueue.length} remaining): $title ($pct%)';
              });
            }
          }
        },
      );

      if (success) {
        item.dispose();
        setState(() {
          _uploadQueue.removeAt(0);
        });
        // Refresh user uploaded records immediately so it stays up-to-date!
        audioProv.fetchMyAudios(token: auth.token!, page: 1, pageSize: 50);
        audioProv.fetchPublicAudios(page: 1, pageSize: 50);
      } else {
        setState(() {
          item.isUploading = false;
          item.error = audioProv.errorMessage ?? 'Upload failed';
          _isBatchUploading = false;
          _batchStatusMessage = null;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Upload failed for "$title": ${audioProv.errorMessage}',
              ),
            ),
          );
        }
        break;
      }
    }

    setState(() {
      _isBatchUploading = false;
      _batchStatusMessage = null;
    });

    if (_uploadQueue.isEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All queued uploads completed successfully!'),
        ),
      );
    }
  }

  Future<void> _pickPlaylistCover() async {
    final result = await FilePickerService.pickFiles(type: FileType.image);
    if (result.isNotEmpty) {
      setState(() {
        _selectedPlaylistCover = result.first;
      });
    }
  }

  void _showCreatePlaylistDialog() {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    if (!auth.isLoggedIn) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AuthScreen()),
      );
      return;
    }

    _playlistNameController.clear();
    _playlistVisibility = 'public';
    _selectedPlaylistCover = null;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final playlistProv = Provider.of<PlaylistProvider>(context);

            return AlertDialog(
              backgroundColor: AppTheme.cardBg,
              title: const Text(
                'Create New Playlist',
                style: TextStyle(color: Colors.white),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: _playlistNameController,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'Playlist Name',
                        filled: true,
                        fillColor: AppTheme.background,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _playlistVisibility,
                      dropdownColor: AppTheme.cardBg,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'Visibility',
                        filled: true,
                        fillColor: AppTheme.background,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'public',
                          child: Text('Public'),
                        ),
                        DropdownMenuItem(
                          value: 'unlisted',
                          child: Text('Unlisted'),
                        ),
                        DropdownMenuItem(
                          value: 'private',
                          child: Text('Private'),
                        ),
                      ],
                      onChanged: (val) {
                        if (val != null)
                          setDialogState(() => _playlistVisibility = val);
                      },
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () async {
                        await _pickPlaylistCover();
                        setDialogState(() {});
                      },
                      icon: const Icon(Icons.image),
                      label: Text(
                        _selectedPlaylistCover != null
                            ? 'Cover Selected'
                            : 'Pick Cover Image',
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.cardBgLight,
                      ),
                    ),
                    if (_selectedPlaylistCover != null) ...[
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
                                  file: _selectedPlaylistCover!,
                                ),
                              ),

                              Positioned(
                                top: 2,
                                right: 2,
                                child: GestureDetector(
                                  onTap: () {
                                    setDialogState(() {
                                      _selectedPlaylistCover = null;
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
                  onPressed: playlistProv.isCreating
                      ? null
                      : () async {
                          if (_playlistNameController.text.trim().isEmpty)
                            return;
                          final success = await playlistProv.createPlaylist(
                            token: auth.token!,
                            name: _playlistNameController.text.trim(),
                            visibility: _playlistVisibility,
                            imageFile: _selectedPlaylistCover,
                          );
                          if (ctx.mounted && success) {
                            Navigator.pop(ctx);
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryAccent,
                  ),
                  child: playlistProv.isCreating
                      ? const CircularProgressIndicator(color: Colors.black)
                      : const Text(
                          'Create',
                          style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --- TAB BUILDERS ---

  Widget _buildDiscoverTab() {
    return Consumer2<AudioProvider, PlaylistProvider>(
      builder: (context, audioProv, playlistProv, child) {
        return RefreshIndicator(
          onRefresh: () async => _fetchInitialData(),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final label in ['All', 'Songs', 'Playlists'])
                        ChoiceChip(
                          label: Text(label),
                          selected: _feedFilter == label,
                          onSelected: (_) =>
                              setState(() => _feedFilter = label),
                        ),
                    ],
                  ),
                ),
                if (_feedFilter == 'All' && audioProv.publicAudios.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisExtent: 58,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                      itemCount: audioProv.publicAudios.take(8).length,
                      itemBuilder: (context, index) {
                        final track = audioProv.publicAudios[index];
                        return Material(
                          color: AppTheme.cardBgLight,
                          borderRadius: BorderRadius.circular(6),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => widget.audioHandler.playTrack(
                              track,
                              queueList: audioProv.publicAudios,
                              index: index,
                            ),
                            child: Row(
                              children: [
                                SizedBox.square(
                                  dimension: 56,
                                  child: track.thumbnailImageUrl.isEmpty
                                      ? const Icon(Icons.album)
                                      : Image.network(
                                          track.thumbnailImageUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const Icon(Icons.album),
                                        ),
                                ),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    child: Text(
                                      track.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (_feedFilter != 'Songs') ...[
                  // Public Playlists Horizontal Carousel
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: const [
                        Text(
                          'Explore playlists',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 170,
                    child: playlistProv.isLoadingPublic
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: AppTheme.primaryAccent,
                            ),
                          )
                        : playlistProv.publicPlaylists.isEmpty
                        ? const Center(
                            child: Text(
                              'No playlists found',
                              style: TextStyle(color: Colors.grey),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            scrollDirection: Axis.horizontal,
                            itemCount: playlistProv.publicPlaylists.length,
                            itemBuilder: (context, index) {
                              return PlaylistCardWidget(
                                playlist: playlistProv.publicPlaylists[index],
                                audioHandler: widget.audioHandler,
                              );
                            },
                          ),
                  ),

                  const SizedBox(height: 24),
                ],
                if (_feedFilter != 'Playlists') ...[
                  // Public Songs Section
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Recently added',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Page ${audioProv.publicPage} of ${audioProv.publicTotalPages}',
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  audioProv.isLoadingPublic
                      ? const SizedBox(
                          height: 200,
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppTheme.primaryAccent,
                            ),
                          ),
                        )
                      : audioProv.publicAudios.isEmpty
                      ? const SizedBox(
                          height: 150,
                          child: Center(
                            child: Text(
                              'No public songs available',
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: audioProv.publicAudios.length,
                          itemBuilder: (context, index) {
                            final song = audioProv.publicAudios[index];
                            return AudioTileWidget(
                              audio: song,
                              audioHandler: widget.audioHandler,
                              playlistQueue: audioProv.publicAudios,
                              index: index,
                              onFetchMore: () =>
                                  audioProv.loadMorePublicAudios(),
                              isMultiSelectMode: _isMultiSelectMode,
                              isMultiSelected: _selectedAudioIds.contains(
                                song.id,
                              ),
                              onToggleSelect: () {
                                setState(() {
                                  if (_selectedAudioIds.contains(song.id)) {
                                    _selectedAudioIds.remove(song.id);
                                    if (_selectedAudioIds.isEmpty) {
                                      _isMultiSelectMode = false;
                                    }
                                  } else {
                                    _selectedAudioIds.add(song.id);
                                  }
                                });
                              },
                              onLongPress: () {
                                setState(() {
                                  _isMultiSelectMode = true;
                                  _selectedAudioIds.add(song.id);
                                });
                              },
                            );
                          },
                        ),

                  // View More Songs Button
                  if (audioProv.publicPage < audioProv.publicTotalPages)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: audioProv.isLoadingMorePublic
                            ? const CircularProgressIndicator(
                                color: AppTheme.primaryAccent,
                              )
                            : ElevatedButton.icon(
                                onPressed: () =>
                                    audioProv.loadMorePublicAudios(),
                                icon: const Icon(
                                  Icons.expand_more,
                                  color: Colors.black,
                                ),
                                label: const Text(
                                  'View More Songs',
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primaryAccent,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                      ),
                    ),
                ],
                SizedBox(height: _isMultiSelectMode ? 160 : 80),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlaylistsTab() {
    final auth = Provider.of<AuthProvider>(context);

    return DefaultTabController(
      length: auth.isLoggedIn ? 2 : 1,
      child: Column(
        children: [
          TabBar(
            indicatorColor: AppTheme.primaryAccent,
            labelColor: AppTheme.primaryAccent,
            unselectedLabelColor: Colors.grey,
            tabs: [
              const Tab(text: 'Public Playlists'),
              if (auth.isLoggedIn) const Tab(text: 'My Playlists'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                // Public Playlists Tab
                Consumer<PlaylistProvider>(
                  builder: (context, pProv, child) {
                    if (pProv.isLoadingPublic) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryAccent,
                        ),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount:
                          pProv.publicPlaylists.length +
                          (pProv.publicPage < pProv.publicTotalPages ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == pProv.publicPlaylists.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: pProv.isLoadingMorePublic
                                  ? const CircularProgressIndicator(
                                      color: AppTheme.primaryAccent,
                                    )
                                  : ElevatedButton.icon(
                                      onPressed: () =>
                                          pProv.loadMorePublicPlaylists(),
                                      icon: const Icon(
                                        Icons.expand_more,
                                        color: Colors.black,
                                      ),
                                      label: const Text(
                                        'View More Playlists',
                                        style: TextStyle(
                                          color: Colors.black,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.primaryAccent,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 24,
                                          vertical: 12,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                          );
                        }
                        final pl = pProv.publicPlaylists[index];
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 12,
                          ),
                          tileColor: AppTheme.cardBg,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: 50,
                              height: 50,
                              color: AppTheme.purpleAccent.withOpacity(0.3),
                              child: pl.imageUrl.isNotEmpty
                                  ? Image.network(
                                      pl.imageUrl,
                                      fit: BoxFit.cover,
                                    )
                                  : const Icon(
                                      Icons.queue_music,
                                      color: AppTheme.primaryAccent,
                                    ),
                            ),
                          ),
                          title: Text(
                            pl.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            'By ${pl.userName ?? "User"}',
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.chevron_right,
                            color: Colors.white70,
                          ),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => PlaylistDetailsScreen(
                                  playlistId: pl.id,
                                  audioHandler: widget.audioHandler,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    );
                  },
                ),

                // My Playlists Tab (Logged in only)
                if (auth.isLoggedIn)
                  Consumer<PlaylistProvider>(
                    builder: (context, pProv, child) {
                      if (pProv.isLoadingMy) {
                        return const Center(
                          child: CircularProgressIndicator(
                            color: AppTheme.primaryAccent,
                          ),
                        );
                      }
                      if (pProv.myPlaylists.isEmpty) {
                        return Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.playlist_play,
                                size: 64,
                                color: Colors.grey,
                              ),
                              const SizedBox(height: 12),
                              const Text(
                                'No personal playlists created yet',
                                style: TextStyle(color: Colors.grey),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: _showCreatePlaylistDialog,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primaryAccent,
                                ),
                                child: const Text(
                                  'Create Playlist',
                                  style: TextStyle(color: Colors.black),
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      return ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount:
                            pProv.myPlaylists.length +
                            (pProv.myPage < pProv.myTotalPages ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index == pProv.myPlaylists.length) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: pProv.isLoadingMoreMy
                                    ? const CircularProgressIndicator(
                                        color: AppTheme.primaryAccent,
                                      )
                                    : ElevatedButton.icon(
                                        onPressed: () => pProv
                                            .loadMoreMyPlaylists(auth.token!),
                                        icon: const Icon(
                                          Icons.expand_more,
                                          color: Colors.black,
                                        ),
                                        label: const Text(
                                          'View More Playlists',
                                          style: TextStyle(
                                            color: Colors.black,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              AppTheme.primaryAccent,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 24,
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                        ),
                                      ),
                              ),
                            );
                          }
                          final pl = pProv.myPlaylists[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: ListTile(
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  width: 50,
                                  height: 50,
                                  color: AppTheme.purpleAccent.withOpacity(0.3),
                                  child: pl.imageUrl.isNotEmpty
                                      ? Image.network(
                                          pl.imageUrl,
                                          fit: BoxFit.cover,
                                        )
                                      : const Icon(
                                          Icons.queue_music,
                                          color: AppTheme.primaryAccent,
                                        ),
                                ),
                              ),
                              title: Text(
                                pl.name,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                'Visibility: ${pl.visibility.toUpperCase()}',
                                style: const TextStyle(
                                  color: AppTheme.primaryAccent,
                                  fontSize: 12,
                                ),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right,
                                color: Colors.white70,
                              ),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PlaylistDetailsScreen(
                                      playlistId: pl.id,
                                      audioHandler: widget.audioHandler,
                                    ),
                                  ),
                                );
                              },
                            ),
                          );
                        },
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUploadTab() {
    final auth = Provider.of<AuthProvider>(context);
    final audioProv = Provider.of<AudioProvider>(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final cardWidth = screenWidth * 0.97;

    if (!auth.isLoggedIn) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.cloud_upload_outlined,
                size: 80,
                color: AppTheme.primaryAccent,
              ),
              const SizedBox(height: 16),
              const Text(
                'Upload Music & Audio',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Please log in or register to upload your tracks to Cloudinary and manage your music library.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AuthScreen()),
                  );
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryAccent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 32,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Login / Register',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      child: Center(
        child: SizedBox(
          width: cardWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Upload Music & Audio Queue',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Select multiple audio files at once to configure titles, cover images, and upload in sequence.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 16),

                // Batch Selection Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isBatchUploading ? null : _pickAudioFiles,
                        icon: const Icon(
                          Icons.library_add,
                          color: Colors.black,
                        ),
                        label: Text(
                          _uploadQueue.isEmpty
                              ? 'Select Audio Files'
                              : 'Add More Files (${_uploadQueue.length})',
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryAccent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    if (_uploadQueue.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isBatchUploading
                              ? null
                              : _startBatchUpload,
                          icon: _isBatchUploading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.cloud_upload,
                                  color: Colors.white,
                                ),
                          label: Text(
                            _isBatchUploading
                                ? 'Uploading...'
                                : 'Upload All (${_uploadQueue.length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),

                // Batch Progress Banner
                if (_isBatchUploading && _batchStatusMessage != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.primaryAccent.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppTheme.primaryAccent,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _batchStatusMessage!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const LinearProgressIndicator(
                          color: AppTheme.primaryAccent,
                          backgroundColor: Colors.white12,
                        ),
                      ],
                    ),
                  ),
                ],

                // Queued Upload Cards List
                if (_uploadQueue.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Queued Files (${_uploadQueue.length})',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _isBatchUploading
                            ? null
                            : () {
                                setState(() {
                                  for (final item in _uploadQueue) {
                                    item.dispose();
                                  }
                                  _uploadQueue.clear();
                                });
                              },
                        icon: const Icon(
                          Icons.clear_all,
                          color: Colors.redAccent,
                          size: 18,
                        ),
                        label: const Text(
                          'Clear Queue',
                          style: TextStyle(color: Colors.redAccent),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _uploadQueue.length,
                    itemBuilder: (context, index) {
                      final item = _uploadQueue[index];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppTheme.cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: item.isUploading
                                ? AppTheme.primaryAccent
                                : item.error != null
                                ? Colors.redAccent
                                : Colors.white12,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Header Row: File Name & Delete Icon
                            Row(
                              children: [
                                const Icon(
                                  Icons.audio_file,
                                  color: AppTheme.primaryAccent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    item.audioFile.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.close,
                                    color: Colors.redAccent,
                                  ),
                                  onPressed:
                                      _isBatchUploading && item.isUploading
                                      ? null
                                      : () {
                                          setState(() {
                                            item.dispose();
                                            _uploadQueue.removeAt(index);
                                          });
                                        },
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            // Editable Track Title Input
                            TextField(
                              controller: item.titleController,
                              enabled: !_isBatchUploading,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                labelText: 'Track Title',
                                filled: true,
                                fillColor: AppTheme.background,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),

                            // Visibility Selector Dropdown
                            DropdownButtonFormField<String>(
                              value: item.visibility,
                              dropdownColor: AppTheme.cardBg,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                labelText: 'Visibility',
                                filled: true,
                                fillColor: AppTheme.background,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'public',
                                  child: Text('Public (Visible to everyone)'),
                                ),
                                DropdownMenuItem(
                                  value: 'unlisted',
                                  child: Text('Unlisted (Accessible by link)'),
                                ),
                                DropdownMenuItem(
                                  value: 'private',
                                  child: Text('Private (Only me)'),
                                ),
                              ],
                              onChanged: _isBatchUploading
                                  ? null
                                  : (val) {
                                      if (val != null)
                                        setState(() => item.visibility = val);
                                    },
                            ),
                            const SizedBox(height: 10),

                            // Cover Image Picker & Thumbnail Preview
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _isBatchUploading
                                      ? null
                                      : () => _pickQueueItemCover(item),
                                  icon: const Icon(
                                    Icons.image,
                                    size: 18,
                                    color: AppTheme.primaryAccent,
                                  ),
                                  label: Text(
                                    item.thumbnailFile != null
                                        ? 'Change Cover'
                                        : 'Select Cover Image',
                                    style: const TextStyle(
                                      color: AppTheme.primaryAccent,
                                      fontSize: 12,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(
                                      color: AppTheme.primaryAccent,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                                if (item.thumbnailFile != null) ...[
                                  const SizedBox(width: 12),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      color: AppTheme.purpleAccent.withValues(
                                        alpha: 0.3,
                                      ),
                                      child: PlatformFileImage(
                                        file: item.thumbnailFile!,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.cancel,
                                      color: Colors.grey,
                                      size: 18,
                                    ),
                                    onPressed: _isBatchUploading
                                        ? null
                                        : () {
                                            setState(() {
                                              item.thumbnailFile = null;
                                            });
                                          },
                                  ),
                                ],
                              ],
                            ),

                            if (item.isUploading) ...[
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '${item.progressPercentage}% uploaded',
                                    style: const TextStyle(
                                      color: AppTheme.primaryAccent,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              LinearProgressIndicator(
                                value: item.progress > 0 ? item.progress : null,
                                color: AppTheme.primaryAccent,
                                backgroundColor: Colors.white12,
                              ),
                            ],

                            if (item.error != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                item.error!,
                                style: const TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],

                const SizedBox(height: 32),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'My Uploads',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.refresh,
                        color: AppTheme.primaryAccent,
                      ),
                      onPressed: () {
                        audioProv.fetchMyAudios(
                          token: auth.token!,
                          page: 1,
                          pageSize: 50,
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // User Uploaded Records List (Responsive 97% Screen Width)
                audioProv.isLoadingMy
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppTheme.primaryAccent,
                        ),
                      )
                    : audioProv.myAudios.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            'No uploaded tracks found yet.',
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: audioProv.myAudios.length,
                            itemBuilder: (context, index) {
                              final audioItem = audioProv.myAudios[index];
                              return AudioTileWidget(
                                audio: audioItem,
                                audioHandler: widget.audioHandler,
                                playlistQueue: audioProv.myAudios,
                                index: index,
                                onFetchMore: () =>
                                    audioProv.loadMoreMyAudios(auth.token!),
                                isMultiSelectMode: _isMultiSelectMode,
                                isMultiSelected: _selectedAudioIds.contains(
                                  audioItem.id,
                                ),
                                onToggleSelect: () {
                                  setState(() {
                                    if (_selectedAudioIds.contains(
                                      audioItem.id,
                                    )) {
                                      _selectedAudioIds.remove(audioItem.id);
                                      if (_selectedAudioIds.isEmpty) {
                                        _isMultiSelectMode = false;
                                      }
                                    } else {
                                      _selectedAudioIds.add(audioItem.id);
                                    }
                                  });
                                },
                                onLongPress: () {
                                  setState(() {
                                    _isMultiSelectMode = true;
                                    _selectedAudioIds.add(audioItem.id);
                                  });
                                },
                              );
                            },
                          ),
                          if (audioProv.myPage < audioProv.myTotalPages)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Center(
                                child: audioProv.isLoadingMoreMy
                                    ? const CircularProgressIndicator(
                                        color: AppTheme.primaryAccent,
                                      )
                                    : ElevatedButton.icon(
                                        onPressed: () => audioProv
                                            .loadMoreMyAudios(auth.token!),
                                        icon: const Icon(
                                          Icons.expand_more,
                                          color: Colors.black,
                                        ),
                                        label: const Text(
                                          'View More Uploads',
                                          style: TextStyle(
                                            color: Colors.black,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              AppTheme.primaryAccent,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 24,
                                            vertical: 12,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                        ],
                      ),
                SizedBox(height: _isMultiSelectMode ? 160 : 80),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProfileTab() {
    return Consumer<AuthProvider>(
      builder: (context, auth, child) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const SizedBox(height: 32),
              const CircleAvatar(
                radius: 54,
                backgroundColor: AppTheme.purpleAccent,
                child: Icon(Icons.person, size: 60, color: Colors.white),
              ),
              const SizedBox(height: 20),
              Text(
                auth.isLoggedIn ? auth.user!.name : 'Guest User',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                auth.isLoggedIn ? auth.user!.email : 'Browsing in Guest Mode',
                style: const TextStyle(color: Colors.grey, fontSize: 15),
              ),
              const SizedBox(height: 48),
              if (!auth.isLoggedIn)
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AuthScreen()),
                    );
                  },
                  icon: const Icon(Icons.login, color: Colors.black),
                  label: const Text(
                    'Login / Register',
                    style: TextStyle(
                      color: Colors.black,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryAccent,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                )
              else
                ElevatedButton.icon(
                  onPressed: () => auth.logout(),
                  icon: const Icon(Icons.logout, color: Colors.white),
                  label: const Text(
                    'Logout Account',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent.withValues(alpha: 0.8),
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);

    final wide = MediaQuery.sizeOf(context).width >= 800;
    final destination = _currentIndex == 0
        ? 0
        : _currentIndex == 5
        ? 1
        : 2;
    const destinations = [
      NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: 'Home',
      ),
      NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
      NavigationDestination(
        icon: Icon(Icons.library_music_outlined),
        selectedIcon: Icon(Icons.library_music),
        label: 'Your Library',
      ),
    ];
    final name = auth.user?.name.trim() ?? '';
    final initial = name.isEmpty ? '♪' : name.characters.first.toUpperCase();
    void select(int index) {
      setState(() {
        _currentIndex = index;
        _isMultiSelectMode = false;
        _selectedAudioIds.clear();
      });
      if (auth.isLoggedIn && index == 1)
        context.read<PlaylistProvider>().fetchMyPlaylists(
          token: auth.token!,
          page: 1,
          pageSize: 50,
        );
      if (auth.isLoggedIn && index == 3)
        context.read<AudioProvider>().fetchMyAudios(
          token: auth.token!,
          page: 1,
          pageSize: 50,
        );
    }

    void navigate(int index) => select([0, 5, 1][index]);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, dynamic result) async {
        if (didPop) return;
        if (_isMultiSelectMode) {
          setState(() {
            _isMultiSelectMode = false;
            _selectedAudioIds.clear();
          });
          return;
        }

        if (_currentIndex != 0) {
          select(0);
          return;
        }
        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: AppTheme.cardBg,
            title: const Text(
              'Exit TuneWorld?',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            content: const Text(
              'Are you sure you want to exit the application?',
              style: TextStyle(color: Colors.grey),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'Cancel',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryAccent,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'Exit',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        );

        if (shouldExit == true && !kIsWeb) {
          await widget.audioHandler.stop();
          await SystemNavigator.pop();
        }
      },
      child: Scaffold(
        drawer: Drawer(
          backgroundColor: AppTheme.cardBg,
          child: SafeArea(
            child: Builder(
              builder: (drawerContext) => ListView(
                children: [
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppTheme.primaryAccent,
                      child: Text(initial),
                    ),
                    title: Text(auth.isLoggedIn ? name : 'Tune World'),
                    subtitle: Text(auth.isLoggedIn ? 'View profile' : 'Log in'),
                    onTap: () {
                      Navigator.pop(drawerContext);
                      if (auth.isLoggedIn) {
                        select(4);
                      } else {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const AuthScreen()),
                        );
                      }
                    },
                  ),
                  const Divider(),
                  for (final entry in {
                    1: 'Your Library',
                    2: 'Downloads',
                  }.entries)
                    ListTile(
                      leading: Icon(
                        entry.key == 1 ? Icons.library_music : Icons.download,
                      ),
                      title: Text(entry.value),
                      onTap: () {
                        Navigator.pop(drawerContext);
                        select(entry.key);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
        backgroundColor: AppTheme.background,
        appBar: _isMultiSelectMode
            ? AppBar(
                backgroundColor: AppTheme.cardBg,
                leading: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () {
                    setState(() {
                      _isMultiSelectMode = false;
                      _selectedAudioIds.clear();
                    });
                  },
                ),
                title: Text(
                  '${_selectedAudioIds.length} Selected',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      final audioProv = Provider.of<AudioProvider>(
                        context,
                        listen: false,
                      );
                      final currentList = _currentIndex == 0
                          ? audioProv.publicAudios
                          : audioProv.myAudios;
                      setState(() {
                        _selectedAudioIds.addAll(currentList.map((a) => a.id));
                      });
                    },
                    child: const Text(
                      'Select All',
                      style: TextStyle(color: AppTheme.primaryAccent),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _selectedAudioIds.clear();
                      });
                    },
                    child: const Text(
                      'Deselect All',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                ],
              )
            : AppBar(
                leading: Builder(
                  builder: (ctx) => IconButton(
                    tooltip: 'Account menu',
                    onPressed: () => Scaffold.of(ctx).openDrawer(),
                    icon: CircleAvatar(
                      backgroundColor: AppTheme.primaryAccent,
                      child: Text(
                        initial,
                        style: const TextStyle(
                          color: Colors.black,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                title: Text(
                  _currentIndex == 4
                      ? 'Profile'
                      : destination == 2
                      ? 'Your Library'
                      : destination == 1
                      ? 'Search'
                      : 'Tune World',
                ),
                actions: [
                  if (!auth.isLoggedIn && !auth.isVerifying)
                    TextButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const AuthScreen()),
                        );
                      },
                      icon: const Icon(
                        Icons.login,
                        color: AppTheme.primaryAccent,
                        size: 18,
                      ),
                      label: const Text(
                        'Login',
                        style: TextStyle(color: AppTheme.primaryAccent),
                      ),
                    ),
                ],
              ),
        body: Row(
          children: [
            if (wide)
              NavigationRail(
                extended: MediaQuery.sizeOf(context).width >= 1024,
                selectedIndex: destination,
                onDestinationSelected: navigate,
                destinations: [
                  for (final d in destinations)
                    NavigationRailDestination(
                      icon: d.icon,
                      selectedIcon: d.selectedIcon,
                      label: Text(d.label),
                    ),
                ],
              ),
            Expanded(
              child: Column(
                children: [
                  if (destination == 2)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final entry in {
                            1: 'Playlists',
                            3: 'Uploads',
                            2: 'Downloads',
                            4: 'Profile',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.all(4),
                              child: ChoiceChip(
                                label: Text(entry.value),
                                selected: _currentIndex == entry.key,
                                onSelected: (_) => select(entry.key),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Stack(
                      children: [
                        IndexedStack(
                          index: _currentIndex,
                          children: [
                            _buildDiscoverTab(),
                            _buildPlaylistsTab(),
                            DownloadsScreen(audioHandler: widget.audioHandler),
                            _buildUploadTab(),
                            _buildProfileTab(),
                            CatalogSearch(handler: widget.audioHandler),
                          ],
                        ),
                        if (_isMultiSelectMode)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 65,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.cardBg,
                                border: const Border(
                                  top: BorderSide(color: Colors.white12),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.5),
                                    blurRadius: 10,
                                    offset: const Offset(0, -2),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: _selectedAudioIds.isEmpty
                                          ? null
                                          : () => _showBulkAddToPlaylistDialog(
                                              _selectedAudioIds.toList(),
                                            ),
                                      icon: const Icon(
                                        Icons.playlist_add,
                                        color: Colors.black,
                                      ),
                                      label: const Text(
                                        'Add to Playlist',
                                        style: TextStyle(
                                          color: Colors.black,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: AppTheme.primaryAccent,
                                      ),
                                    ),
                                  ),
                                  if (auth.isLoggedIn) ...[
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: ElevatedButton.icon(
                                        onPressed: _selectedAudioIds.isEmpty
                                            ? null
                                            : () => _confirmBulkDelete(
                                                _selectedAudioIds.toList(),
                                              ),
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Colors.white,
                                        ),
                                        label: const Text(
                                          'Bulk Delete',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: Colors.redAccent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        // Floating Mini Player Widget at the bottom
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: MiniPlayerWidget(
                            audioHandler: widget.audioHandler,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (MediaQuery.sizeOf(context).width >= 1160)
              DesktopQueue(handler: widget.audioHandler),
          ],
        ),
        floatingActionButton:
            _currentIndex == 1 && auth.isLoggedIn && !_isMultiSelectMode
            ? FloatingActionButton.extended(
                onPressed: _showCreatePlaylistDialog,
                backgroundColor: AppTheme.primaryAccent,
                icon: const Icon(Icons.add, color: Colors.black),
                label: const Text(
                  'Playlist',
                  style: TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              )
            : null,
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: destination,
                onDestinationSelected: navigate,
                destinations: destinations,
              ),
      ),
    );
  }
}
