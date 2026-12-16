package com.animehub.nativeapp

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.ima.ImaAdsLoader
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import kotlin.concurrent.thread

class WatchActivity : AppCompatActivity() {

    private val client = OkHttpClient()
    private var videoId: Long = -1L
    private var currentVideo: VideoItem? = null
    private var episodes: List<VideoItem> = emptyList()
    private var showEpisodeNames = false
    private var commentsExpanded = false

    private var player: ExoPlayer? = null
    private var adsLoader: ImaAdsLoader? = null

    private lateinit var playerView: PlayerView
    private lateinit var playerCoverMask: View
    private lateinit var seriesHeading: TextView
    private lateinit var episodeSubheading: TextView
    private lateinit var vbadge: TextView
    private lateinit var viewsText: TextView
    private lateinit var episodeGrid: RecyclerView
    private lateinit var commentsRecycler: RecyclerView
    private lateinit var recommendedRecycler: RecyclerView
    private lateinit var commentHeaderLabel: TextView
    private lateinit var commentCountBadge: TextView
    private lateinit var commentsContainer: View
    private lateinit var commentChevron: TextView
    private lateinit var editNameBtn: TextView
    private lateinit var charCountText: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            setContentView(R.layout.activity_watch)
        } catch (e: Exception) {
            Toast.makeText(this, "Layout error: ${e.message}", Toast.LENGTH_LONG).show()
            finish()
            return
        }

        videoId = intent.getLongExtra("VIDEO_ID", -1L)

        playerView = findViewById(R.id.playerView)
        playerCoverMask = findViewById(R.id.playerCoverMask)
        seriesHeading = findViewById(R.id.seriesHeading)
        episodeSubheading = findViewById(R.id.episodeSubheading)
        vbadge = findViewById(R.id.vbadge)
        viewsText = findViewById(R.id.viewsText)
        episodeGrid = findViewById(R.id.episodeGrid)
        commentsRecycler = findViewById(R.id.commentsRecycler)
        recommendedRecycler = findViewById(R.id.recommendedRecycler)
        commentHeaderLabel = findViewById(R.id.commentHeaderLabel)
        commentCountBadge = findViewById(R.id.commentCountBadge)
        commentsContainer = findViewById(R.id.commentsContainer)
        commentChevron = findViewById(R.id.commentChevron)
        editNameBtn = findViewById(R.id.editNameBtn)
        charCountText = findViewById(R.id.charCountText)

        commentsRecycler.layoutManager = LinearLayoutManager(this)
        recommendedRecycler.layoutManager = LinearLayoutManager(this, LinearLayoutManager.HORIZONTAL, false)

        val prefs = getSharedPreferences("animehub_prefs", Context.MODE_PRIVATE)
        val savedName = prefs.getString("user_name", null) ?: "User${(1000..9999).random()}".also {
            prefs.edit().putString("user_name", it).apply()
        }
        editNameBtn.text = savedName

        editNameBtn.setOnClickListener {
            val input = EditText(this).apply {
                setText(editNameBtn.text.toString())
                setTextColor(ContextCompat.getColor(context, R.color.text_white))
            }
            AlertDialog.Builder(this)
                .setTitle("Display Name")
                .setView(input)
                .setPositiveButton("Save") { _, _ ->
                    val name = input.text.toString().trim().take(24)
                    if (name.isNotEmpty()) {
                        prefs.edit().putString("user_name", name).apply()
                        editNameBtn.text = name
                    }
                }
                .setNegativeButton("Cancel", null)
                .show()
        }

        val commentInput = findViewById<EditText>(R.id.commentInput)
        commentInput.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                charCountText.text = "${s?.length ?: 0}/500"
            }
            override fun afterTextChanged(s: Editable?) {}
        })

        findViewById<View>(R.id.toggleCommentsBtn).setOnClickListener {
            commentsExpanded = !commentsExpanded
            commentsContainer.visibility = if (commentsExpanded) View.VISIBLE else View.GONE
            commentChevron.text = if (commentsExpanded) "▴" else "▾"
        }

        showCover()

        findViewById<View>(R.id.backBtn).setOnClickListener { finish() }

        findViewById<Button>(R.id.shareBtn).setOnClickListener {
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, "${seriesHeading.text} — ${episodeSubheading.text}")
            }
            startActivity(Intent.createChooser(shareIntent, "Share Episode"))
        }

        findViewById<Button>(R.id.toggleNamesBtn).setOnClickListener {
            showEpisodeNames = !showEpisodeNames
            (it as Button).text = if (showEpisodeNames) "Numbers" else "Names"
            renderEpisodes()
        }

        findViewById<Button>(R.id.postCommentBtn).setOnClickListener {
            val msg = commentInput.text.toString().trim()
            if (msg.isNotEmpty() && videoId > 0) {
                commentInput.setText("")
                postComment(editNameBtn.text.toString(), msg)
            }
        }

        if (videoId > 0) {
            loadVideoData()
            loadComments()
            loadRecommended()
        } else {
            hideCover()
            seriesHeading.text = "No video selected"
        }
    }

    private fun showCover() {
        playerCoverMask.visibility = View.VISIBLE
    }

    private fun hideCover() {
        playerCoverMask.visibility = View.GONE
    }

    private fun loadVideoData() {
        thread {
            try {
                val req = Request.Builder()
                    .url("${SupabaseConfig.SUPABASE_URL}/rest/v1/videos?id=eq.$videoId&select=*")
                    .addHeader("apikey", SupabaseConfig.API_KEY)
                    .addHeader("Authorization", "Bearer ${SupabaseConfig.API_KEY}")
                    .build()

                client.newCall(req).execute().use { res ->
                    val arr = JSONArray(res.body?.string() ?: "[]")
                    if (arr.length() == 0) {
                        runOnUiThread {
                            hideCover()
                            seriesHeading.text = "Video not found"
                        }
                        return@use
                    }
                    val obj = arr.getJSONObject(0)
                    val title = obj.optString("title", "Episode")
                    val series = obj.optString("series_title", "").ifBlank { title }
                    val item = VideoItem(
                        id = obj.optLong("id"),
                        title = title,
                        seriesTitle = series,
                        episodeNumber = obj.optInt("episode_number", 1),
                        thumbnail = obj.optString("thumbnail", ""),
                        videoLink = obj.optString("video_link", ""),
                        views = obj.optLong("views", 0L),
                        description = obj.optString("description", ""),
                        createdAt = obj.optString("created_at", "")
                    )
                    currentVideo = item
                    saveWatched(series)
                    incrementViews(item.id)

                    runOnUiThread {
                        seriesHeading.text = item.seriesTitle
                        episodeSubheading.text = "Episode ${item.episodeNumber}: ${item.title}"
                        vbadge.text = "EP ${item.episodeNumber}"
                        commentHeaderLabel.text = "Episode ${item.episodeNumber} Comments"
                        viewsText.text = "👁 ${(item.views + 1)}"
                        startNativePlayerWithVast(item.videoLink)
                    }
                    loadSeriesEpisodes(item.seriesTitle)
                }
            } catch (e: Exception) {
                runOnUiThread {
                    hideCover()
                    seriesHeading.text = "Unable to load video"
                }
            }
        }
    }

    private fun startNativePlayerWithVast(rawUrl: String) {
        val streamUrl = SupabaseConfig.normalizeMediaUrl(rawUrl)
        if (streamUrl.isEmpty()) {
            hideCover()
            Toast.makeText(this, "Direct media stream URL (.mp4/.m3u8) required", Toast.LENGTH_LONG).show()
            return
        }

        releasePlayer()
        showCover()

        val dataSourceFactory = DefaultHttpDataSource.Factory().setAllowCrossProtocolRedirects(true)
        var mediaSourceFactory = DefaultMediaSourceFactory(this)
            .setDataSourceFactory(dataSourceFactory)

        try {
            val loader = ImaAdsLoader.Builder(this).build()
            adsLoader = loader
            mediaSourceFactory = mediaSourceFactory.setLocalAdInsertionComponents({ loader }, playerView)
        } catch (_: Throwable) {
            adsLoader = null
        }

        try {
            player = ExoPlayer.Builder(this)
                .setMediaSourceFactory(mediaSourceFactory)
                .build()
                .also { exo ->
                    adsLoader?.setPlayer(exo)
                    playerView.player = exo
                    exo.playWhenReady = true

                    val itemBuilder = MediaItem.Builder().setUri(Uri.parse(streamUrl))
                    if (adsLoader != null && SupabaseConfig.VAST_AD_TAG_URL.isNotBlank()) {
                        itemBuilder.setAdsConfiguration(
                            MediaItem.AdsConfiguration.Builder(Uri.parse(SupabaseConfig.VAST_AD_TAG_URL)).build()
                        )
                    }

                    exo.setMediaItem(itemBuilder.build())
                    exo.prepare()

                    exo.addListener(object : Player.Listener {
                        override fun onPlaybackStateChanged(playbackState: Int) {
                            if (playbackState == Player.STATE_READY) {
                                hideCover()
                            }
                        }

                        override fun onIsPlayingChanged(isPlaying: Boolean) {
                            if (isPlaying) {
                                hideCover()
                            }
                        }

                        override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                            hideCover()
                        }
                    })
                }
        } catch (_: Throwable) {
            hideCover()
            Toast.makeText(this, "Player initialization error", Toast.LENGTH_SHORT).show()
        }
    }

    private fun loadSeriesEpisodes(seriesTitle: String) {
        thread {
            try {
                val encoded = URLEncoder.encode(seriesTitle, "UTF-8")
                val url = "${SupabaseConfig.SUPABASE_URL}/rest/v1/videos?select=id,title,series_title,episode_number,views,thumbnail,video_link,description,created_at&series_title=eq.$encoded&order=episode_number.asc"
                val req = Request.Builder()
                    .url(url)
                    .addHeader("apikey", SupabaseConfig.API_KEY)
                    .addHeader("Authorization", "Bearer ${SupabaseConfig.API_KEY}")
                    .build()

                client.newCall(req).execute().use { res ->
                    val arr = JSONArray(res.body?.string() ?: "[]")
                    val list = mutableListOf<VideoItem>()
                    for (i in 0 until arr.length()) {
                        val o = arr.getJSONObject(i)
                        list.add(
                            VideoItem(
                                id = o.optLong("id"),
                                title = o.optString("title", "Episode"),
                                seriesTitle = o.optString("series_title", seriesTitle),
                                episodeNumber = o.optInt("episode_number", i + 1),
                                thumbnail = o.optString("thumbnail", ""),
                                videoLink = o.optString("video_link", ""),
                                views = o.optLong("views", 0L),
                                description = o.optString("description", ""),
                                createdAt = o.optString("created_at", "")
                            )
                        )
                    }
                    episodes = if (list.isEmpty()) listOfNotNull(currentVideo) else list
                    runOnUiThread {
                        findViewById<TextView>(R.id.episodeCount).text = "${episodes.size} aired"
                        renderEpisodes()
                        setupPrevNext()
                    }
                }
            } catch (_: Exception) {}
        }
    }

    private fun renderEpisodes() {
        episodeGrid.layoutManager = GridLayoutManager(this, if (showEpisodeNames) 2 else 6)
        episodeGrid.adapter = EpisodeAdapter(episodes, videoId, showEpisodeNames) { ep ->
            if (ep.id != videoId) {
                val i = Intent(this, WatchActivity::class.java)
                i.putExtra("VIDEO_ID", ep.id)
                startActivity(i)
                finish()
            }
        }
    }

    private fun setupPrevNext() {
        val idx = episodes.indexOfFirst { it.id == videoId }
        val prevBtn = findViewById<Button>(R.id.prevEpisode)
        val nextBtn = findViewById<Button>(R.id.nextEpisode)

        prevBtn.isEnabled = idx > 0
        nextBtn.isEnabled = idx != -1 && idx < episodes.size - 1

        prevBtn.setOnClickListener {
            if (idx > 0) openEpisode(episodes[idx - 1].id)
        }
        nextBtn.setOnClickListener {
            if (idx != -1 && idx < episodes.size - 1) openEpisode(episodes[idx + 1].id)
        }
    }

    private fun openEpisode(id: Long) {
        val i = Intent(this, WatchActivity::class.java)
        i.putExtra("VIDEO_ID", id)
        startActivity(i)
        finish()
    }

    private fun loadComments() {
        thread {
            try {
                val req = Request.Builder()
                    .url("${SupabaseConfig.SUPABASE_URL}/rest/v1/comments?video_id=eq.$videoId&select=*&order=created_at.desc&limit=200")
                    .addHeader("apikey", SupabaseConfig.API_KEY)
                    .addHeader("Authorization", "Bearer ${SupabaseConfig.API_KEY}")
                    .build()

                client.newCall(req).execute().use { res ->
                    val arr = JSONArray(res.body?.string() ?: "[]")
                    val list = mutableListOf<CommentItem>()
                    for (i in 0 until arr.length()) {
                        val o = arr.getJSONObject(i)
                        list.add(CommentItem(o.optString("user_name", "Guest"), o.optString("content", "")))
                    }
                    runOnUiThread {
                        commentCountBadge.text = list.size.toString()
                        commentsRecycler.adapter = CommentAdapter(list)
                    }
                }
            } catch (_: Exception) {}
        }
    }

    private fun postComment(userName: String, content: String) {
        thread {
            try {
                val payload = JSONObject().apply {
                    put("video_id", videoId)
                    put("user_name", userName)
                    put("content", content)
                }.toString()

                val req = Request.Builder()
                    .url("${SupabaseConfig.SUPABASE_URL}/rest/v1/comments")
                    .post(payload.toRequestBody("application/json".toMediaType()))
                    .addHeader("apikey", SupabaseConfig.API_KEY)
                    .addHeader("Authorization", "Bearer ${SupabaseConfig.API_KEY}")
                    .addHeader("Prefer", "return=minimal")
                    .build()

                client.newCall(req).execute().close()
                loadComments()
            } catch (_: Exception) {}
        }
    }

    private fun loadRecommended() {
        thread {
            try {
                val req = Request.Builder()
                    .url("${SupabaseConfig.SUPABASE_URL}/rest/v1/videos?select=id,title,series_title,episode_number,thumbnail,views,created_at&order=views.desc&limit=100")
                    .addHeader("apikey", SupabaseConfig.API_KEY)
                    .addHeader("Authorization", "Bearer ${SupabaseConfig.API_KEY}")
                    .build()

                client.newCall(req).execute().use { res ->
                    val arr = JSONArray(res.body?.string() ?: "[]")
                    val seen = HashSet<String>()
                    val groups = mutableListOf<SeriesGroup>()
                    for (i in 0 until arr.length()) {
                        val o = arr.getJSONObject(i)
                        val title = o.optString("title", "Untitled")
                        val series = o.optString("series_title", "").ifBlank { title }
                        if (seen.add(series.lowercase())) {
                            val ep = VideoItem(
                                id = o.optLong("id"),
                                title = title,
                                seriesTitle = series,
                                episodeNumber = o.optInt("episode_number", 1),
                                thumbnail = o.optString("thumbnail", ""),
                                videoLink = "",
                                views = o.optLong("views", 0L),
                                description = "",
                                createdAt = ""
                            )
                            groups.add(SeriesGroup(series, listOf(ep), ep.views, ep, ep, "8.8"))
                        }
                        if (groups.size >= 10) break
                    }
                    runOnUiThread {
                        recommendedRecycler.adapter = MainActivity.Top10Adapter(groups) { openEpisode(it.firstEpisode.id) }
                    }
                }
            } catch (_: Exception) {}
        }
    }

    private fun incrementViews(id: Long) {
        thread {
            try {
                val body = JSONObject().put("video_id", id).toString()
                    .toRequestBody("application/json".toMediaType())
                val req = Request.Builder()
                    .url("${SupabaseConfig.SUPABASE_URL}/rest/v1/rpc/increment_video_views")
                    .post(body)
                    .addHeader("apikey", SupabaseConfig.API_KEY)
                    .addHeader("Authorization", "Bearer ${SupabaseConfig.API_KEY}")
                    .build()
                client.newCall(req).execute().close()
            } catch (_: Exception) {}
        }
    }

    private fun saveWatched(seriesTitle: String) {
        val prefs = getSharedPreferences("animehub_prefs", Context.MODE_PRIVATE)
        val set = HashSet(prefs.getStringSet("watched_titles", emptySet()) ?: emptySet())
        set.add(seriesTitle)
        prefs.edit().putStringSet("watched_titles", set).apply()
    }

    private fun releasePlayer() {
        try {
            playerView.player = null
            player?.release()
            player = null
            adsLoader?.setPlayer(null)
            adsLoader?.release()
            adsLoader = null
        } catch (_: Throwable) {}
    }

    override fun onStop() {
        super.onStop()
        releasePlayer()
    }

    class EpisodeAdapter(
        private val items: List<VideoItem>,
        private val activeId: Long,
        private val showNames: Boolean,
        private val onClick: (VideoItem) -> Unit
    ) : RecyclerView.Adapter<EpisodeAdapter.VH>() {

        class VH(v: View) : RecyclerView.ViewHolder(v) {
            val btn: TextView = v.findViewById(R.id.epBtnText)
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val v = LayoutInflater.from(parent.context).inflate(R.layout.item_episode, parent, false)
            return VH(v)
        }

        override fun getItemCount() = items.size

        override fun onBindViewHolder(holder: VH, position: Int) {
            val ep = items[position]
            val isActive = ep.id == activeId
            holder.btn.text = if (showNames) "${ep.episodeNumber}. ${ep.title}" else ep.episodeNumber.toString()
            if (isActive) {
                holder.btn.setBackgroundColor(ContextCompat.getColor(holder.itemView.context, R.color.gold))
                holder.btn.setTextColor(ContextCompat.getColor(holder.itemView.context, R.color.player_bg))
            } else {
                holder.btn.setBackgroundColor(ContextCompat.getColor(holder.itemView.context, R.color.surface_light))
                holder.btn.setTextColor(ContextCompat.getColor(holder.itemView.context, R.color.text_white))
            }
            holder.itemView.setOnClickListener { onClick(ep) }
        }
    }

    class CommentAdapter(private val items: List<CommentItem>) : RecyclerView.Adapter<CommentAdapter.VH>() {
        class VH(v: View) : RecyclerView.ViewHolder(v) {
            val user: TextView = v.findViewById(R.id.commentUser)
            val body: TextView = v.findViewById(R.id.commentBody)
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val v = LayoutInflater.from(parent.context).inflate(R.layout.item_comment, parent, false)
            return VH(v)
        }

        override fun getItemCount() = items.size

        override fun onBindViewHolder(holder: VH, position: Int) {
            val c = items[position]
            holder.user.text = c.userName
            holder.body.text = c.content
        }
    }
}
