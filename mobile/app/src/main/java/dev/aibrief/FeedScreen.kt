@file:OptIn(ExperimentalMaterial3Api::class)

package dev.aibrief

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MailOutline
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage

fun brandColor(hex: String?, fallback: Color): Color =
    runCatching { Color(android.graphics.Color.parseColor(hex)) }.getOrDefault(fallback)

/** Desktop sidebar badge: "unread/total" when partly read, else "total". */
fun badge(c: Count?): String = when {
    c == null || c.total == 0 -> ""
    c.unread in 1 until c.total -> "${c.unread}/${c.total}"
    else -> "${c.total}"
}

@Composable
fun FeedScreen(model: FeedModel, listState: LazyListState) {
    val snackbar = remember { SnackbarHostState() }
    var searching by rememberSaveable { mutableStateOf(false) }
    var sourcesOpen by rememberSaveable { mutableStateOf(false) }
    val sync = model.sync
    BackHandler(searching) { model.setSearch(""); searching = false }

    LaunchedEffect(model.newStories) {
        val n = model.newStories ?: return@LaunchedEffect
        snackbar.showSnackbar(if (n == 1) "1 new story" else "$n new stories")
    }
    LaunchedEffect(model.undoIds) {
        val ids = model.undoIds ?: return@LaunchedEffect // null after 4.5 s cancels this effect, which dismisses the snackbar
        snackbar.currentSnackbarData?.dismiss()
        val r = snackbar.showSnackbar("Marked ${ids.size} as read", actionLabel = "Undo", duration = SnackbarDuration.Indefinite)
        if (r == SnackbarResult.ActionPerformed) model.undoMarkAllRead() else model.dismissUndo()
    }
    // Navigation changes start at the top of the feed (desktop's scroll reset).
    LaunchedEffect(model.category, model.sourceId, model.sortOrder) { listState.scrollToItem(0) }

    Scaffold(
        topBar = {
            Column {
                TopAppBar(
                    title = {
                        if (searching) {
                            SearchField(model.searchInput, model::setSearch)
                        } else {
                            Column {
                                Text("AI Brief", fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold)
                                Text(
                                    syncLine(model),
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    },
                    actions = {
                        if (searching) {
                            IconButton(onClick = { model.setSearch(""); searching = false }) {
                                Icon(Icons.Default.Close, contentDescription = "Close search")
                            }
                        } else {
                            IconButton(onClick = { searching = true }) { Icon(Icons.Default.Search, contentDescription = "Search") }
                            if (model.unreadInView.isNotEmpty()) {
                                IconButton(onClick = model::markAllRead) {
                                    Icon(painterResource(R.drawable.ic_done_all), contentDescription = "Mark all as read")
                                }
                            }
                            IconButton(onClick = model::refresh, enabled = sync?.syncing != true) {
                                Icon(Icons.Default.Refresh, contentDescription = "Refresh feeds")
                            }
                            IconButton(onClick = model::openSettings) {
                                Icon(Icons.Default.Settings, contentDescription = "Settings")
                            }
                        }
                    },
                )
                if (sync?.syncing == true) {
                    LinearProgressIndicator(
                        progress = { sync.completed.toFloat() / maxOf(sync.total, 1) },
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        PullToRefreshBox(
            isRefreshing = false, // progress is the bar under the app bar; a spinner here would sit on the chips for the whole sync
            onRefresh = model::refresh,
            modifier = Modifier.fillMaxSize().padding(padding),
        ) {
            LazyColumn(
                state = listState,
                contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.fillMaxSize(),
            ) {
                item(key = "filters") { Filters(model, onOpenSources = { sourcesOpen = true }) }
                when {
                    model.coldStart -> {
                        item(key = "gathering") {
                            Text(
                                "Gathering today's stories" + (sync?.let { " ${it.completed}/${maxOf(it.total, 1)}" } ?: "…"),
                                style = MaterialTheme.typography.bodyMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        items(4) { SkeletonCard() }
                    }
                    model.filtered.isEmpty() -> item(key = "empty") { EmptyState(model) }
                    else -> items(model.filtered, key = { it.id }) { article ->
                        ArticleCard(article, model, onClick = { model.select(article) })
                    }
                }
            }
        }
    }

    if (sourcesOpen) SourceSheet(model, onDismiss = { sourcesOpen = false })
}

@Composable
private fun SearchField(value: String, onChange: (String) -> Unit) {
    val focus = remember { FocusRequester() }
    TextField(
        value = value,
        onValueChange = onChange,
        placeholder = { Text("Search AI news…") },
        singleLine = true,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        colors = TextFieldDefaults.colors(
            focusedContainerColor = Color.Transparent,
            unfocusedContainerColor = Color.Transparent,
        ),
        modifier = Modifier.fillMaxWidth().focusRequester(focus),
    )
    LaunchedEffect(Unit) { focus.requestFocus() }
}

private fun syncLine(model: FeedModel): String {
    val s = model.sync
    return when {
        s?.syncing == true -> "Syncing ${s.completed}/${maxOf(s.total, 1)}" + (if (s.activeSourceName.isNotEmpty()) " · ${s.activeSourceName}" else "")
        s?.finishedAt != null -> "Updated ${relativeTime(s.finishedAt * 1000, model.now)}" +
            (if (s.errors.isNotEmpty()) " · ${s.errors.size} failed" else "")
        else -> "${model.enabledSources.size} RSS feeds"
    }
}

@Composable
private fun Filters(model: FeedModel, onOpenSources: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(CATEGORY_ORDER) { cat ->
                val count = badge(model.counts.categories[cat])
                FilterChip(
                    selected = model.category == cat && model.sourceId == null,
                    onClick = { model.selectFilter(cat) },
                    label = { Text(CATEGORY_SHORT.getValue(cat) + if (count.isNotEmpty()) "  $count" else "") },
                )
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            val source = model.sources.find { it.id == model.sourceId }
            FilterChip(
                selected = source != null,
                onClick = onOpenSources,
                label = { Text(source?.name ?: "All sources", maxLines = 1, overflow = TextOverflow.Ellipsis) },
                trailingIcon = { Icon(Icons.Default.ArrowDropDown, contentDescription = null) },
            )
            Box {
                var open by remember { mutableStateOf(false) }
                FilterChip(
                    selected = false,
                    onClick = { open = true },
                    label = { Text(model.sortOrder.label) },
                    trailingIcon = { Icon(Icons.Default.ArrowDropDown, contentDescription = null) },
                    modifier = Modifier.semantics { stateDescription = "Sort order" },
                )
                DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
                    SortOrder.entries.forEach { order ->
                        DropdownMenuItem(text = { Text(order.label) }, onClick = { model.setSortOrder(order); open = false })
                    }
                }
            }
            Text(
                "${model.filtered.size} stories",
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.End,
                maxLines = 1,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

@Composable
private fun SourceSheet(model: FeedModel, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss) {
        LazyColumn(contentPadding = PaddingValues(bottom = 24.dp)) {
            item {
                ListItem(
                    headlineContent = { Text("All sources", fontWeight = if (model.sourceId == null) FontWeight.SemiBold else null) },
                    modifier = Modifier.clickable { model.selectFilter(model.category); onDismiss() },
                )
            }
            items(model.enabledSources, key = { it.id }) { src ->
                val error = model.sync?.errors?.get(src.id)
                ListItem(
                    leadingContent = { Box(Modifier.size(10.dp).clip(CircleShape).background(brandColor(src.brandHex, Color.Gray))) },
                    headlineContent = { Text(src.name, fontWeight = if (model.sourceId == src.id) FontWeight.SemiBold else null) },
                    supportingContent = error?.let { { Text("Feed error: $it", maxLines = 2, overflow = TextOverflow.Ellipsis) } },
                    trailingContent = {
                        if (error != null) Icon(Icons.Default.Warning, contentDescription = "Feed error", tint = MaterialTheme.colorScheme.error)
                        else Text(badge(model.counts.sources[src.id]), style = MaterialTheme.typography.labelMedium)
                    },
                    modifier = Modifier.clickable { model.selectFilter(NewsCategory.All, src.id); onDismiss() },
                )
            }
            item(key = "manage-sources") {
                HorizontalDivider()
                ListItem(
                    leadingContent = { Icon(Icons.Default.Settings, contentDescription = null) },
                    headlineContent = { Text("Manage sources") },
                    modifier = Modifier.clickable {
                        onDismiss()
                        model.openSettings()
                    },
                )
            }
        }
    }
}

@Composable
private fun ArticleCard(article: NewsArticle, model: FeedModel, onClick: () -> Unit) {
    val isRead = article.id in model.readIds
    val brand = brandColor(model.sources.find { it.id == article.sourceId }?.brandHex, MaterialTheme.colorScheme.primary)
    OutlinedCard(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth().semantics { stateDescription = if (isRead) "Read" else "Unread" },
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(if (article.imageUrl != null) 16f / 9f else 4f) // imageless (e.g. arXiv): a brand band, not a blank 16:9
                .background(Brush.linearGradient(listOf(brand.copy(alpha = 0.55f), MaterialTheme.colorScheme.surfaceVariant))),
        ) {
            if (article.imageUrl != null) {
                AsyncImage(model = article.imageUrl, contentDescription = null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            }
            Row(
                Modifier
                    .align(Alignment.BottomStart)
                    .padding(10.dp)
                    .clip(RoundedCornerShape(50))
                    .background(Color.Black.copy(alpha = 0.55f))
                    .padding(horizontal = 9.dp, vertical = 3.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(Modifier.size(7.dp).clip(CircleShape).background(brand))
                Text(article.sourceName, color = Color.White, style = MaterialTheme.typography.labelMedium)
            }
        }
        Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                if (!isRead) Box(Modifier.size(7.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary))
                Text(
                    CATEGORY_SHORT.getValue(article.category).uppercase(),
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.primary,
                )
                Spacer(Modifier.weight(1f))
                Text(
                    "${relativeTime(article.publishedAt, model.now)} · ${article.estimatedReadMinutes} min read",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                ReadButton(model, article)
                BookmarkButton(model, article)
            }
            Text(
                article.title,
                style = MaterialTheme.typography.titleMedium,
                fontFamily = FontFamily.Serif,
                fontWeight = FontWeight.SemiBold,
                maxLines = 3,
                overflow = TextOverflow.Ellipsis,
                color = if (isRead) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface,
            )
            if (article.summary.isNotEmpty()) {
                Text(
                    article.summary,
                    style = MaterialTheme.typography.bodyMedium,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

/** Shared by the card meta row and the reader top bar. */
@Composable
fun ReadButton(model: FeedModel, article: NewsArticle) {
    val isRead = article.id in model.readIds
    IconButton(onClick = { model.setRead(listOf(article.id), !isRead) }) {
        Icon(
            if (isRead) Icons.Default.MailOutline else Icons.Default.Check,
            contentDescription = if (isRead) "Mark as unread" else "Mark as read",
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
fun BookmarkButton(model: FeedModel, article: NewsArticle) {
    val saved = article.id in model.bookmarks.bookmarkedIds
    IconButton(onClick = { model.toggleBookmark(article) }) {
        Icon(
            painterResource(if (saved) R.drawable.ic_bookmark else R.drawable.ic_bookmark_border),
            contentDescription = if (saved) "Remove bookmark" else "Bookmark",
            tint = if (saved) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun SkeletonCard() {
    val shade = MaterialTheme.colorScheme.surfaceVariant
    OutlinedCard(Modifier.fillMaxWidth().semantics { stateDescription = "Loading" }) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(shade))
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            listOf(0.4f, 1f, 0.7f).forEach { w ->
                Box(Modifier.fillMaxWidth(w).height(12.dp).clip(RoundedCornerShape(6.dp)).background(shade))
            }
        }
    }
}

@Composable
private fun EmptyState(model: FeedModel) {
    val saved = model.category == NewsCategory.Saved
    val allOff = !saved && model.enabledSources.isEmpty()
    Column(
        Modifier.fillMaxWidth().padding(vertical = 48.dp, horizontal = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            when {
                saved -> "No saved stories yet"
                allOff -> "All sources are off"
                else -> "Nothing matches"
            },
            style = MaterialTheme.typography.titleLarge,
            fontFamily = FontFamily.Serif,
        )
        Text(
            when {
                saved -> "Bookmark articles from the feed to build your personal AI reading list."
                allOff -> "Enable at least one RSS feed in Settings to see stories here."
                else -> "Try clearing your search query or refreshing the RSS feeds."
            },
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (allOff) {
                Button(onClick = model::openSettings) { Text("Open Settings") }
            } else {
                if (model.searchInput.isNotEmpty() || model.category != NewsCategory.All || model.sourceId != null) {
                    Button(onClick = model::clearFilters) { Text("Clear Filters") }
                }
                OutlinedButton(onClick = model::refresh) { Text("Refresh RSS") }
            }
        }
    }
}
