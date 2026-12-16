package com.animehub.nativeapp

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.text.Editable
import android.text.TextWatcher
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.ImageView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import coil.load
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import kotlin.concurrent.thread
import kotlin.math.log10
import kotlin.math.min

class MainActivity : AppCompatActivity() {

    private val client = OkHttpClient()
    private var allSeries: List<SeriesGroup> = emptyList()
    private var heroList: List<SeriesGroup> = emptyList()
    private var heroIndex = 0

    private lateinit var heroImage: ImageView
    private lateinit var heroTitle: TextView
    private lateinit var heroMeta: TextView
    private lateinit var heroWatchBtn: Button
    private lateinit var top10Recycler: RecyclerView
    private lateinit var catalogRecycler: RecyclerView
    private lateinit var catalogHeading: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        heroImage = findViewById(R.id.heroImage)
        heroTitle = findViewById(R.id.heroTitle)
        heroMeta = findViewById(R.id.heroMeta)
        heroWatchBtn = findViewById(R.id.heroWatchBtn)
        top10Recycler = findViewById(R.id.top10Recycler)
        catalogRecycler = findViewById(R.id.catalogRecycler)
        catalogHeading = findViewById(R.id.catalogHeading)

        top10Recycler.layoutManager = LinearLayoutManager(this, LinearLayoutManager.HORIZONTAL, false)
        catalogRecycler.layoutManager = GridLayoutManager(this, 2)

        findViewById<Button>(R.id.heroPrevBtn).setOnClickListener {
            if (heroList.isNotEmpty()) {
                heroIndex = (heroIndex - 1 + heroList.size) % heroList.size
                bindHero()
            }
        }

        findViewById<Button>(R.id.heroNextBtn).setOnClickListener {
            if (heroList.isNotEmpty()) {
                heroIndex = (heroIndex + 1) % heroList.size
                bindHero()
            }
        }

        findViewById<Button>(R.id.chipAll).setOnClickListener {
            catalogHeading.text = "ALL / ANIME"
            renderCatalog(allSeries.sortedBy { it.seriesTitle.lowercase() })
        }

        findViewById<Button>(R.id.chipTrending).setOnClickListener {
            catalogHeading.text = "TRENDING / POPULAR"
            renderCatalog(allSeries.sortedByDescending { it.totalViews })
        }

        findViewById<Button>(R.id.chipRecent).setOnClickListener {
            catalogHeading.text = "LATEST / POPULAR"
            renderCatalog(allSeries)
        }

        findViewById<Button>(R.id.chipMyList).setOnClickListener {
            val prefs = getSharedPreferences("animehub_prefs", Context.MODE_PRIVATE)
            val savedTitles = prefs.getStringSet("watched_titles", emptySet()) ?: emptySet()
            val lower = savedTitles.map { it.lowercase() }.toSet()
            catalogHeading.text = "MY WATCHLIST"
            renderCatalog(allSeries.filter { lower.contains(it.seriesTitle.lowercase()) })
        }

        findViewById<EditText>(R.id.searchInput).addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
            override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {
                val q = s?.toString()?.trim()?.lowercase().orEmpty()
                if (q.isEmpty()) {
                    catalogHeading.text = "LATEST / POPULAR"
                    renderCatalog(allSeries)
                } else {
                    catalogHeading.text = "SEARCH: $q"
                    renderCatalog(allSeries.filter { it.seriesTitle.lowercase().contains(q) })
                }
            }
            override fun afterTextChanged(s: Editable?) {}
        })

        fetchVideos()
    }

    private fun fetchVideos() {
        thread {
            try {
                val req = Request.Builder()
                    .url("${SupabaseConfig.SUPABASE_URL}/rest/v1/videos?select=*&order=created_at.desc&limit=1000")
                    .addHeader("apikey", SupabaseConfig.API_KEY)
                    .addHeader("Authorization", "Bearer ${SupabaseConfig.API_KEY}")
                    .build()

                client.newCall(req).execute().use { res ->
                    val body = res.body?.string() ?: "[]"
                    val arr = JSONArray(body)
                    val list = mutableListOf<VideoItem>()
                    for (i in 0 until arr.length()) {
                        val obj = arr.getJSONObject(i)
                        val title = obj.optString("title", "Untitled")
                        val series = obj.optString("series_title", "").ifBlank { title }
                        list.add(
                            VideoItem(
                                id = obj.optLong("id"),
                                title = title,
                                seriesTitle = series,
                                episodeNumber = obj.optInt("episode_number", 1),
                                thumbnail = obj.optString("thumbnail", SupabaseConfig.FALLBACK_THUMB),
                                videoLink = obj.optString("video_link", ""),
                                views = obj.optLong("views", 0L),
                                description = obj.optString("description", ""),
                                createdAt = obj.optString("created_at", "")
                            )
                        )
                    }
                    val grouped = groupSeries(list)
                    runOnUiThread {
                        allSeries = grouped
                        val trending = grouped.sortedByDescending { it.totalViews }
                        heroList = trending.take(6)
                        heroIndex = 0
                        bindHero()
                        top10Recycler.adapter = Top10Adapter(trending.take(10)) { openWatch(it.firstEpisode.id) }
                        renderCatalog(grouped)
                    }
                }
            } catch (e: Exception) {
                runOnUiThread {
                    heroTitle.text = "Unable to load"
                }
            }
        }
    }

    private fun groupSeries(videos: List<VideoItem>): List<SeriesGroup> {
        val map = LinkedHashMap<String, MutableList<VideoItem>>()
        for (v in videos) {
            val key = v.seriesTitle.trim()
            map.getOrPut(key) { mutableListOf() }.add(v)
        }
        return map.map { (name, eps) ->
            val sorted = eps.sortedBy { it.episodeNumber }
            val totalViews = sorted.sumOf { it.views }
            val score = if (totalViews <= 0) "8.5" else String.format("%.1f", min(9.7, 6.5 + log10(totalViews + 1.0) * 0.65))
            SeriesGroup(
                seriesTitle = name,
                episodes = sorted,
                totalViews = totalViews,
                firstEpisode = sorted.firstOrNull { it.episodeNumber == 1 } ?: sorted.first(),
                latestEpisode = sorted.last(),
                rating = score
            )
        }
    }

    private fun bindHero() {
        if (heroList.isEmpty()) return
        val item = heroList[heroIndex]
        val ep = item.firstEpisode
        heroTitle.text = item.seriesTitle
        heroMeta.text = "★ ${item.rating} • ${item.episodes.size} Episodes"
        heroImage.load(SupabaseConfig.normalizeMediaUrl(ep.thumbnail).ifBlank { SupabaseConfig.FALLBACK_THUMB })
        heroWatchBtn.setOnClickListener { openWatch(ep.id) }
    }

    private fun renderCatalog(items: List<SeriesGroup>) {
        catalogRecycler.adapter = CatalogAdapter(items) { openWatch(it.firstEpisode.id) }
    }

    private fun openWatch(videoId: Long) {
        val intent = Intent(this, WatchActivity::class.java)
        intent.putExtra("VIDEO_ID", videoId)
        startActivity(intent)
    }

    class Top10Adapter(
        private val items: List<SeriesGroup>,
        private val onClick: (SeriesGroup) -> Unit
    ) : RecyclerView.Adapter<Top10Adapter.VH>() {

        class VH(v: View) : RecyclerView.ViewHolder(v) {
            val poster: ImageView = v.findViewById(R.id.posterImg)
            val rank: TextView = v.findViewById(R.id.rankBadge)
            val views: TextView = v.findViewById(R.id.viewsBadge)
            val ep: TextView = v.findViewById(R.id.epBadge)
            val title: TextView = v.findViewById(R.id.seriesTitle)
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val v = LayoutInflater.from(parent.context).inflate(R.layout.item_top10, parent, false)
            return VH(v)
        }

        override fun getItemCount() = items.size

        override fun onBindViewHolder(holder: VH, position: Int) {
            val s = items[position]
            holder.rank.text = "#${position + 1}"
            holder.views.text = "👁 ${formatViews(s.totalViews)}"
            holder.ep.text = "${s.episodes.size} EPS"
            holder.title.text = s.seriesTitle
            holder.poster.load(SupabaseConfig.normalizeMediaUrl(s.firstEpisode.thumbnail).ifBlank { SupabaseConfig.FALLBACK_THUMB })
            holder.itemView.setOnClickListener { onClick(s) }
        }

        private fun formatViews(v: Long): String = when {
            v >= 1_000_000 -> String.format("%.1fM", v / 1_000_000.0)
            v >= 1_000 -> String.format("%.1fK", v / 1_000.0)
            else -> v.toString()
        }
    }

    class CatalogAdapter(
        private val items: List<SeriesGroup>,
        private val onClick: (SeriesGroup) -> Unit
    ) : RecyclerView.Adapter<CatalogAdapter.VH>() {

        class VH(v: View) : RecyclerView.ViewHolder(v) {
            val thumb: ImageView = v.findViewById(R.id.catalogThumb)
            val title: TextView = v.findViewById(R.id.catalogTitle)
        }

        override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
            val v = LayoutInflater.from(parent.context).inflate(R.layout.item_catalog, parent, false)
            return VH(v)
        }

        override fun getItemCount() = items.size

        override fun onBindViewHolder(holder: VH, position: Int) {
            val s = items[position]
            val epNum = s.latestEpisode.episodeNumber.toString().padStart(2, '0')
            holder.title.text = "${s.seriesTitle} [Ep$epNum Added]"
            holder.thumb.load(SupabaseConfig.normalizeMediaUrl(s.latestEpisode.thumbnail).ifBlank { SupabaseConfig.FALLBACK_THUMB })
            holder.itemView.setOnClickListener { onClick(s) }
        }
    }
}
