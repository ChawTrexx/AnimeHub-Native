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
    final rawEp = json['episode_number'];
    int? ep;
    if (rawEp is int) ep = rawEp;
    if (rawEp is String) ep = int.tryParse(rawEp);

    return Video(
      id: int.tryParse('${json['id']}') ?? 0,
      seriesTitle: (json['series_title'] ?? json['title'] ?? 'Untitled').toString(),
      title: (json['title'] ?? json['series_title'] ?? 'Untitled').toString(),
      description: json['description']?.toString(),
      thumbnail: json['thumbnail']?.toString(),
      // ✅ Supabase column is video_link!
      videoUrl: (json['video_link'] ??
              json['video_url'] ??
              json['url'] ??
              json['embed_url'])
          ?.toString(),
      language: json['language']?.toString() ?? json['lang']?.toString(),
      episodeNumber: ep,
      views: int.tryParse('${json['views'] ?? 0}') ?? 0,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}
