class Video {
  final int id;
  final String seriesTitle;
  final String title;
  final String? description;
  final String? thumbnail;
  final String? videoUrl;
  final String? language;
  final int? episodeNumber;
  final int views;
  final DateTime? createdAt;

  Video({
    required this.id,
    required this.seriesTitle,
    required this.title,
    this.description,
    this.thumbnail,
    this.videoUrl,
    this.language,
    this.episodeNumber,
    required this.views,
    this.createdAt,
  });

  factory Video.fromJson(Map<String, dynamic> json) {
    return Video(
      id: json['id'] ?? 0,
      seriesTitle: json['series_title'] ?? json['title'] ?? 'Untitled',
      title: json['title'] ?? json['series_title'] ?? 'Untitled',
      description: json['description'],
      thumbnail: json['thumbnail'],
      videoUrl: json['video_url'] ?? json['url'] ?? json['embed_url'],
      language: json['language'],
      episodeNumber: json['episode_number'] != null
          ? int.tryParse(json['episode_number'].toString())
          : null,
      views: int.tryParse(json['views']?.toString() ?? '0') ?? 0,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}
