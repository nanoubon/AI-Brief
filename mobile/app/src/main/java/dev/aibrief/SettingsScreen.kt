@file:OptIn(ExperimentalMaterial3Api::class)

package dev.aibrief

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import kotlin.math.roundToInt

@Composable
fun SettingsScreen(model: FeedModel) {
    val snackbar = remember { SnackbarHostState() }
    var pendingRemoval by remember { mutableStateOf<NewsSource?>(null) }

    val customSources = remember(model.sources) { model.sources.filter { it.isCustom } }
    val builtInGroups = remember(model.sources) {
        val builtIn = model.sources.filterNot { it.isCustom }
        FEED_CATEGORIES.mapNotNull { cat ->
            builtIn.filter { it.category == cat }.takeIf { it.isNotEmpty() }?.let { cat to it }
        }
    }

    LaunchedEffect(model.settingsNotice) {
        val notice = model.settingsNotice ?: return@LaunchedEffect
        model.consumeSettingsNotice()
        snackbar.showSnackbar(notice)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Settings", fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold) },
                navigationIcon = {
                    IconButton(onClick = model::closeSettings) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back to feed")
                    }
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        LazyColumn(
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .consumeWindowInsets(padding)
                .imePadding(),
        ) {
            item(key = "appearance-header") {
                SectionHeader("Appearance & Reading")
            }
            item(key = "appearance-card") {
                AppearanceCard(model)
            }

            item(key = "add-source-header") {
                SectionHeader("Add Custom Source")
            }
            item(key = "add-source-card") {
                AddCustomSourceCard(model)
            }

            if (customSources.isNotEmpty()) {
                item(key = "custom-sources-header") {
                    SectionHeader(
                        title = "Custom Sources",
                        detail = "${customSources.count { it.isEnabled }}/${customSources.size} enabled",
                    )
                }
                item(key = "custom-sources-card") {
                    SourceGroupCard(
                        sources = customSources,
                        syncErrors = model.sync?.errors.orEmpty(),
                        onToggle = model::setSourceEnabled,
                        onRequestDelete = { pendingRemoval = it },
                    )
                }
            }

            item(key = "builtin-sources-header") {
                SectionHeader(
                    title = "News Sources",
                    detail = "${model.enabledSources.size}/${model.sources.size} enabled",
                )
            }
            items(builtInGroups, key = { (cat, _) -> "group-${cat.name}" }) { (category, group) ->
                val enabledCount = group.count { it.isEnabled }
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            CATEGORY_NAMES.getValue(category),
                            style = MaterialTheme.typography.titleSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text(
                            "$enabledCount/${group.size}",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    SourceGroupCard(
                        sources = group,
                        syncErrors = model.sync?.errors.orEmpty(),
                        onToggle = model::setSourceEnabled,
                    )
                }
            }
        }
    }

    pendingRemoval?.let { source ->
        AlertDialog(
            onDismissRequest = { pendingRemoval = null },
            title = { Text("Remove custom source?") },
            text = {
                Text("\"${source.name}\" (${feedHost(source.feedUrl)}) will be removed from your sources list.")
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        pendingRemoval = null
                        model.removeCustomSource(source)
                    },
                ) {
                    Text("Remove", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingRemoval = null }) {
                    Text("Cancel")
                }
            },
        )
    }
}

@Composable
private fun SectionHeader(title: String, detail: String? = null) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(top = 4.dp, start = 4.dp, end = 4.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            title,
            style = MaterialTheme.typography.titleMedium,
            fontFamily = FontFamily.Serif,
            fontWeight = FontWeight.SemiBold,
        )
        if (detail != null) {
            Text(
                detail,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun AppearanceCard(model: FeedModel) {
    OutlinedCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Theme", style = MaterialTheme.typography.titleSmall)
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    AppTheme.entries.forEachIndexed { index, option ->
                        SegmentedButton(
                            selected = model.theme == option,
                            onClick = { model.setTheme(option) },
                            shape = SegmentedButtonDefaults.itemShape(index = index, count = AppTheme.entries.size),
                            label = { Text(option.label) },
                        )
                    }
                }
            }

            HorizontalDivider()

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Sort order", style = MaterialTheme.typography.titleSmall)
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    SortOrder.entries.forEachIndexed { index, option ->
                        SegmentedButton(
                            selected = model.sortOrder == option,
                            onClick = { model.setSortOrder(option) },
                            shape = SegmentedButtonDefaults.itemShape(index = index, count = SortOrder.entries.size),
                            label = { Text(option.label) },
                        )
                    }
                }
                Text(
                    when (model.sortOrder) {
                        SortOrder.Latest -> "Newest stories appear first across your feed."
                        SortOrder.LabsFirst -> "Models & Labs announcements appear first, then newest."
                    },
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }

            HorizontalDivider()

            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("Reader font size", style = MaterialTheme.typography.titleSmall)
                    Text(
                        "${model.readerFontSize} sp",
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.primary,
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    TextButton(
                        onClick = { model.setReaderFontSize(model.readerFontSize - 1) },
                        enabled = model.readerFontSize > MIN_READER_FONT_SIZE,
                        modifier = Modifier.semantics { contentDescription = "Decrease reader font size" },
                    ) { Text("A-") }
                    Slider(
                        value = model.readerFontSize.toFloat(),
                        onValueChange = { model.setReaderFontSize(it.roundToInt()) },
                        valueRange = MIN_READER_FONT_SIZE.toFloat()..MAX_READER_FONT_SIZE.toFloat(),
                        steps = MAX_READER_FONT_SIZE - MIN_READER_FONT_SIZE - 1,
                        modifier = Modifier
                            .weight(1f)
                            .semantics { contentDescription = "Reader font size" },
                    )
                    TextButton(
                        onClick = { model.setReaderFontSize(model.readerFontSize + 1) },
                        enabled = model.readerFontSize < MAX_READER_FONT_SIZE,
                        modifier = Modifier.semantics { contentDescription = "Increase reader font size" },
                    ) { Text("A+") }
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.55f))
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                ) {
                    Text(
                        "Reader preview: Frontier models and open research, formatted for comfortable reading.",
                        style = MaterialTheme.typography.bodyLarge.copy(
                            fontFamily = FontFamily.Serif,
                            fontSize = model.readerFontSize.sp,
                            lineHeight = 1.65.em,
                        ),
                    )
                }
            }
        }
    }
}

@Composable
private fun AddCustomSourceCard(model: FeedModel) {
    OutlinedCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedTextField(
                value = model.customSourceUrl,
                onValueChange = model::setCustomSourceUrl,
                label = { Text("RSS or Atom feed URL") },
                placeholder = { Text("https://example.com/feed.xml") },
                singleLine = true,
                enabled = !model.addingSource,
                isError = model.addSourceError != null,
                supportingText = model.addSourceError?.let { err -> { Text(err) } },
                keyboardOptions = KeyboardOptions(
                    keyboardType = KeyboardType.Uri,
                    imeAction = ImeAction.Done,
                ),
                keyboardActions = KeyboardActions(onDone = { model.addCustomSource() }),
                modifier = Modifier.fillMaxWidth(),
            )
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    "Category",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(FEED_CATEGORIES) { category ->
                        FilterChip(
                            selected = model.customSourceCategory == category,
                            onClick = { model.setCustomSourceCategory(category) },
                            enabled = !model.addingSource,
                            label = { Text(CATEGORY_SHORT.getValue(category)) },
                        )
                    }
                }
            }
            Button(
                onClick = model::addCustomSource,
                enabled = model.customSourceUrl.isNotBlank() && !model.addingSource,
                modifier = Modifier.fillMaxWidth(),
            ) {
                if (model.addingSource) {
                    CircularProgressIndicator(
                        strokeWidth = 2.dp,
                        modifier = Modifier.size(18.dp),
                    )
                    Spacer(Modifier.width(8.dp))
                    Text("Validating feed…")
                } else {
                    Icon(Icons.Default.Add, contentDescription = null)
                    Spacer(Modifier.width(8.dp))
                    Text("Add source")
                }
            }
        }
    }
}

@Composable
private fun SourceGroupCard(
    sources: List<NewsSource>,
    syncErrors: Map<String, String>,
    onToggle: (String, Boolean) -> Unit,
    onRequestDelete: ((NewsSource) -> Unit)? = null,
) {
    OutlinedCard(Modifier.fillMaxWidth()) {
        Column {
            sources.forEachIndexed { index, source ->
                if (index > 0) HorizontalDivider()
                SourceRow(
                    source = source,
                    error = syncErrors[source.id],
                    onToggle = { enabled -> onToggle(source.id, enabled) },
                    onRequestDelete = onRequestDelete?.let { { it(source) } },
                )
            }
        }
    }
}

@Composable
private fun SourceRow(
    source: NewsSource,
    error: String?,
    onToggle: (Boolean) -> Unit,
    onRequestDelete: (() -> Unit)?,
) {
    val dotColor = brandColor(source.brandHex, Color.Gray)
    val subtitle = buildString {
        if (source.isCustom) {
            append(CATEGORY_SHORT.getValue(source.category))
            append(" · ")
        }
        append(feedHost(source.feedUrl))
    }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier
                .size(10.dp)
                .clip(CircleShape)
                .background(dotColor),
        )
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                source.name,
                style = MaterialTheme.typography.bodyLarge,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (error != null) {
                Text(
                    "Feed error: $error",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (onRequestDelete != null) {
            IconButton(onClick = onRequestDelete) {
                Icon(
                    Icons.Default.Delete,
                    contentDescription = "Remove ${source.name}",
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Switch(
            checked = source.isEnabled,
            onCheckedChange = onToggle,
            modifier = Modifier.semantics { contentDescription = "Enable ${source.name}" },
        )
    }
}
