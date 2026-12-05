class AudioModel {
  final String id;
  final String name;
  final String userId;
  final String? userName;
  final String audioUrl;
  final String thumbnailImageUrl;
  final String visibility;
  final DateTime? createdAt;
  final String mediaType;
  final String? mimeType;
  final String? cloudinaryPublicId;
  final String? cloudinaryResourceType;
  final int? bytes;
  final double? duration;

  AudioModel({
    required this.id,
    required this.name,
    required this.userId,
    this.userName,
    required this.audioUrl,
    required this.thumbnailImageUrl,
    required this.visibility,
    this.createdAt,
    this.mediaType = 'audio',
    this.mimeType,
    this.cloudinaryPublicId,
    this.cloudinaryResourceType,
    this.bytes,
    this.duration,
  });

  factory AudioModel.fromJson(Map<String, dynamic> json) {
    String uName = json['userName'] as String? ?? 'Unknown Artist';
    String uId = '';

    if (json['userId'] is Map) {
      uId = json['userId']['_id'] ?? json['userId']['id'] ?? '';
      uName = json['userId']['name'] ?? 'Unknown Artist';
    } else if (json['userId'] is String) {
      uId = json['userId'];
    }

    return AudioModel(
      id: json['_id'] ?? json['id'] ?? '',
      name: json['name'] ?? 'Untitled Audio',
      userId: uId,
      userName: uName,
      audioUrl: json['audioUrl'] ?? '',
      thumbnailImageUrl: json['thumbnailImageUrl'] ?? '',
      visibility: json['visibility'] ?? 'public',
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'])
          : null,
      mediaType: json['mediaType'] ?? 'audio',
      mimeType: json['mimeType'],
      cloudinaryPublicId: json['cloudinaryPublicId'],
      cloudinaryResourceType: json['cloudinaryResourceType'],
      bytes: json['bytes'] is num ? (json['bytes'] as num).toInt() : null,
      duration: json['duration'] is num
          ? (json['duration'] as num).toDouble()
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'userId': userId,
      'userName': userName,
      'audioUrl': audioUrl,
      'thumbnailImageUrl': thumbnailImageUrl,
      'visibility': visibility,
      'createdAt': createdAt?.toIso8601String(),
      'mediaType': mediaType,
      if (mimeType != null) 'mimeType': mimeType,
      if (cloudinaryPublicId != null) 'cloudinaryPublicId': cloudinaryPublicId,
      if (cloudinaryResourceType != null)
        'cloudinaryResourceType': cloudinaryResourceType,
      if (bytes != null) 'bytes': bytes,
      if (duration != null) 'duration': duration,
    };
  }
}
