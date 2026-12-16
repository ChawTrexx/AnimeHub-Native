package com.animehub.nativeapp

object SupabaseConfig {
    const val SUPABASE_URL = "https://lwrijyzrkrplpnyjoljh.supabase.co"
    const val API_KEY = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imx3cmlqeXpya3JwbHBueWpvbGpoIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY4OTk0NTcsImV4cCI6MjExMjQ3NTQ1N30.NQWq1QrPaE99snPB-miIDw3yAnti6XR_NKEzN-jdLdI"
    const val VAST_AD_TAG_URL = "https://s.magsrv.com/v1/vast.php?idzone=6138502"
    const val FALLBACK_THUMB = "https://via.placeholder.com/600x400/141923/f4b41a?text=Anime+Hub"

    fun normalizeMediaUrl(raw: String?): String {
        val trimmed = raw?.trim().orEmpty()
        if (!trimmed.startsWith("http://") && !trimmed.startsWith("https://")) return ""
        return if (trimmed.contains("dropbox.com")) {
            trimmed.replace("?dl=0", "?raw=1").replace("&dl=0", "&raw=1")
        } else {
            trimmed
        }
    }
}

data class VideoItem(
    val id: Long,
    val title: String,
    val seriesTitle: String,
    val episodeNumber: Int,
    val thumbnail: String,
    val videoLink: String,
    val views: Long,
    val description: String,
    val createdAt: String
)

data class SeriesGroup(
    val seriesTitle: String,
    val episodes: List<VideoItem>,
    val totalViews: Long,
    val firstEpisode: VideoItem,
    val latestEpisode: VideoItem,
    val rating: String
)

data class CommentItem(
    val userName: String,
    val content: String
)
