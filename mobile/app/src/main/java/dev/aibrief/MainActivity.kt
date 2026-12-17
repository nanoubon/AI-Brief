package dev.aibrief

import android.app.Application
import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import uniffi.aibrief_bridge.Bridge
import uniffi.aibrief_bridge.SyncListener
import java.io.File

private const val TAG = "AIBrief"

/** Owns the Rust bridge so it survives rotation; shapes are desktop/app/src/lib/types.ts. */
class FeedModel(app: Application) : AndroidViewModel(app) {
    var count by mutableStateOf(0)
        private set
    var titles by mutableStateOf(emptyList<String>())
        private set
    var status by mutableStateOf("Loading…")
        private set

    private val bridge: Bridge

    init {
        TlsInit.init(app)
        bridge = Bridge(File(app.filesDir, "AIBrief").absolutePath)
        bridge.setListener(object : SyncListener {
            override fun onArticles(json: String) = showArticles(JSONArray(json))
            override fun onSync(json: String) {
                val s = JSONObject(json)
                val errors = s.getJSONObject("errors").length()
                val text = if (s.getBoolean("syncing")) {
                    "Syncing ${s.getInt("completed")}/${s.getInt("total")} ${s.optString("activeSourceName")}"
                } else {
                    "Synced ${s.getInt("total")} sources, $errors failed"
                }
                Log.i(TAG, "sync: $text")
                viewModelScope.launch { status = text }
            }
        })
        viewModelScope.launch(Dispatchers.IO) {
            // bootstrap() loads the store and starts the first refresh itself.
            showArticles(JSONObject(bridge.bootstrap()).getJSONArray("articles"))
        }
    }

    private fun showArticles(articles: JSONArray) {
        val first = (0 until minOf(20, articles.length())).map { articles.getJSONObject(it).getString("title") }
        Log.i(TAG, "articles: ${articles.length()}")
        viewModelScope.launch {
            count = articles.length()
            titles = first
        }
    }

    override fun onCleared() = bridge.close()
}

class MainActivity : ComponentActivity() {
    private val model: FeedModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                Scaffold(Modifier.fillMaxSize()) { padding ->
                    LazyColumn(Modifier.padding(padding)) {
                        item {
                            Text("${model.count} articles", Modifier.padding(16.dp), style = MaterialTheme.typography.headlineSmall)
                            Text(model.status, Modifier.padding(horizontal = 16.dp), style = MaterialTheme.typography.bodyMedium)
                        }
                        items(model.titles) { title ->
                            Text(title, Modifier.padding(16.dp), style = MaterialTheme.typography.bodyLarge)
                            HorizontalDivider()
                        }
                    }
                }
            }
        }
    }
}
