@file:OptIn(ExperimentalMaterial3Api::class)

package dev.aibrief

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

private val dateFormat = DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)

@Composable
fun ReaderScreen(model: FeedModel, article: NewsArticle) {
    val uri = LocalUriHandler.current
    val open = { runCatching { uri.openUri(article.link) }; Unit } // no browser installed: nothing to do
    val doc = model.doc
    val brand = brandColor(model.sources.find { it.id == article.sourceId }?.brandHex, MaterialTheme.colorScheme.primary)
    val prose = model.readerFontSize.sp

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(article.sourceName, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                navigationIcon = {
                    IconButton(onClick = model::closeReader) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back to feed") }
                },
                actions = {
                    BookmarkButton(model, article)
                    ReadButton(model, article)
                    TextButton(
                        onClick = { model.setReaderFontSize(model.readerFontSize - 1) },
                        enabled = model.readerFontSize > MIN_READER_FONT_SIZE,
                        modifier = Modifier.semantics { contentDescription = "Smaller text" },
                    ) { Text("A-") }
                    TextButton(
                        onClick = { model.setReaderFontSize(model.readerFontSize + 1) },
                        enabled = model.readerFontSize < MAX_READER_FONT_SIZE,
                        modifier = Modifier.semantics { contentDescription = "Larger text" },
                    ) { Text("A+") }
                    IconButton(onClick = open) {
                        Icon(painterResource(R.drawable.ic_open_in_new), contentDescription = "Open original in browser")
                    }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 48.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier.fillMaxSize().padding(padding),
        ) {
            item(key = "meta") {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                    Box(Modifier.size(8.dp).clip(CircleShape).background(brand))
                    Text(article.sourceName, style = MaterialTheme.typography.labelLarge)
                    Text(CATEGORY_SHORT.getValue(article.category).uppercase(), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.weight(1f))
                    Text("${doc?.estimatedReadMinutes ?: article.estimatedReadMinutes} min read", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            item(key = "title") {
                Text(
                    article.title,
                    style = MaterialTheme.typography.headlineMedium,
                    fontFamily = FontFamily.Serif,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.semantics { heading() },
                )
            }
            item(key = "byline") {
                val by = doc?.byline ?: article.author
                val date = runCatching { dateFormat.format(Instant.parse(article.publishedAt).atZone(ZoneId.systemDefault())) }.getOrDefault("")
                Text(
                    listOfNotNull(by?.let { "By $it" }, date).joinToString(" · "),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            (article.imageUrl ?: doc?.heroImageUrl)?.let { hero ->
                item(key = "hero") { ProseImage(hero, null, Modifier.heightIn(max = 280.dp), ContentScale.Crop) }
            }
            item(key = "rule") { HorizontalDivider() }

            when {
                model.loadingReader -> items(listOf(0.9f, 1f, 0.75f, 0.95f, 0.6f)) { w ->
                    Box(Modifier.fillMaxWidth(w).height(14.dp).clip(RoundedCornerShape(6.dp)).background(MaterialTheme.colorScheme.surfaceVariant))
                }
                doc == null -> item(key = "failed") {
                    Notice("Couldn't load this story", article.summary.ifEmpty { "Open the original to read it." }, open)
                }
                else -> {
                    if (!doc.extractionSucceeded) {
                        item(key = "preview") {
                            Notice("Showing RSS Preview", "This publisher renders its full story dynamically, so only the summary is available here.", open)
                        }
                    }
                    val lead = doc.blocks.firstOrNull { it is ReaderBlock.Paragraph }?.id
                    items(doc.blocks, key = { "b-" + it.id }) { block -> Block(block, block.id == lead, prose, brand) }
                }
            }

            if (!model.loadingReader) {
                item(key = "end") {
                    Box(Modifier.fillMaxWidth().padding(top = 12.dp), contentAlignment = Alignment.Center) {
                        OutlinedButton(onClick = open) { Text("Open original") }
                    }
                }
            }
        }
    }
}

@Composable
private fun Block(block: ReaderBlock, lead: Boolean, prose: androidx.compose.ui.unit.TextUnit, brand: Color) {
    val body = MaterialTheme.typography.bodyLarge.copy(fontFamily = FontFamily.Serif, fontSize = prose, lineHeight = 1.65.em)
    when (block) {
        is ReaderBlock.Heading -> Text(
            block.text,
            style = body.copy(fontSize = listOf(26, 22, 19).getOrElse(block.level - 1) { 19 }.sp, lineHeight = 1.25.em, fontWeight = FontWeight.SemiBold),
            modifier = Modifier.padding(top = 8.dp).semantics { heading() },
        )
        is ReaderBlock.Paragraph -> Text(block.text, style = if (lead) body.copy(fontSize = prose * 1.1f) else body)
        is ReaderBlock.Quote -> Row(Modifier.height(IntrinsicSize.Min).clip(RoundedCornerShape(4.dp)).background(brand.copy(alpha = 0.08f))) {
            Box(Modifier.width(3.dp).fillMaxHeight().background(brand))
            Text(
                block.text,
                style = body.copy(fontStyle = FontStyle.Italic),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
            )
        }
        is ReaderBlock.Code -> Box(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(6.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant)
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 14.dp, vertical = 12.dp),
        ) {
            Text(block.text, fontFamily = FontFamily.Monospace, fontSize = 12.5.sp, lineHeight = 1.5.em, softWrap = false)
        }
        is ReaderBlock.BulletList -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            block.items.forEach { item ->
                Row {
                    Text("•  ", style = body, color = brand)
                    Text(item, style = body)
                }
            }
        }
        is ReaderBlock.Image -> Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            ProseImage(block.url, block.caption, Modifier, ContentScale.FillWidth)
            block.caption?.takeIf { it.isNotEmpty() }?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

/** Disappears when the image fails to load, like the desktop onerror handlers. */
@Composable
private fun ProseImage(url: String, description: String?, modifier: Modifier, scale: ContentScale) {
    var failed by remember(url) { mutableStateOf(false) }
    if (failed) return
    AsyncImage(
        model = url,
        contentDescription = description,
        contentScale = scale,
        onError = { failed = true },
        modifier = modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)),
    )
}

@Composable
private fun Notice(title: String, text: String, onOpen: () -> Unit) {
    OutlinedCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall)
            Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Button(onClick = onOpen) { Text("Open original") }
        }
    }
}
