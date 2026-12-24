package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.rememberScrollableState
import androidx.compose.foundation.gestures.scrollable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.time.temporal.ChronoUnit
import kotlin.math.floor
import local.stash.model.*

private val tickDate = DateTimeFormatter.ofPattern("d MMM", Locale.US)

/** Draw only the visible weeks. A library can contain dates centuries apart. */
@Composable
internal fun Timeline(app: AppState, state: LibraryState, today: LocalDate) {
    val colors = LocalStashColors.current
    val bounds = remember(state.projects, today) { ProjectTimeline.of(state.projects, today) }
    fun day(date: LocalDate) = ChronoUnit.DAYS.between(today, date).toFloat()
    BoxWithConstraints(Modifier.fillMaxSize().padding(horizontal = StashSize.pageInset).clipToBounds()) {
        // Eight weeks occupy 640 dp. Continue that scale for longer projects.
        val unit = (640f / 56).dp
        val px = with(LocalDensity.current) { unit.toPx() }
        val visible = maxWidth / unit
        val first = bounds?.let { day(it.start) } ?: -7f
        val last = maxOf(-7f, bounds?.let { maxOf(day(it.end) + 1, 49f) - visible } ?: -7f)
        var position by rememberSaveable { mutableFloatStateOf(-7f) }
        val start = position.coerceIn(first, last)
        fun scroll(amount: Float): Float {
            val current = position.coerceIn(first, last)
            position = (current + amount / px).coerceIn(first, last)
            return (position - current) * px
        }
        val horizontal = rememberScrollableState { scroll(it) }
        val tick = floor((start + 7) / 14).toInt() * 14 - 7
        val ticks = tick..(start + visible).toInt() + 14 step 14
        Box(Modifier.fillMaxSize().scrollable(horizontal, Orientation.Horizontal, reverseDirection = true,
            enabled = bounds != null).semantics {
            horizontalScrollAxisRange = ScrollAxisRange({ (start - first) * px }, { (last - first) * px })
            scrollBy { x, _ -> scroll(x) != 0f }
        }) {
            Column(Modifier.fillMaxWidth().drawBehind {
                for (d in ticks) {
                    val x = (d - start) * px
                    drawLine(colors.line, Offset(x, 0f), Offset(x, size.height), strokeWidth = 1.dp.toPx())
                }
                if (start <= 0 && start + visible >= 0) {
                    val x = -start * px
                    drawLine(colors.accent, Offset(x, 30.dp.toPx()), Offset(x, size.height), strokeWidth = 2.dp.toPx())
                }
            }) {
                Box(Modifier.fillMaxWidth().heightIn(min = 36.dp).padding(top = 4.dp)) {
                    for (d in ticks) BasicText(today.plusDays(d.toLong()).format(tickDate),
                        Modifier.offset(x = unit * (d - start) + 8.dp), StashType.small.copy(color = colors.secondary))
                }
                val list = rememberTabList()
                LazyColumn(Modifier.fillMaxWidth().weight(1f, fill = false), state = list, contentPadding = PaddingValues(bottom = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    items(state.projects, key = { it.id }) { project ->
                        val tint = (state.notebook(project.notebookId)?.tint ?: project.tint).shades
                        val from = project.start ?: project.end
                        val to = project.end ?: project.start
                        val left = if (from != null) day(from) - start else 0f
                        val right = if (to != null) day(to) + 1 - start else visible
                        val x = left.coerceIn(0f, visible)
                        val width = (right.coerceIn(0f, visible) - x).coerceAtLeast(0f)
                        val fill = if (colors.isDark) lerp(colors.background, tint.dark, .60f) else lerp(Color.White, tint.light, .62f)
                        val ink = if (colors.isDark) lerp(Color.White, tint.light, .40f) else tint.ink
                        ProjectTarget(app, state, project) {
                            Box(Modifier.fillMaxWidth().heightIn(min = 52.dp), contentAlignment = Alignment.CenterStart) {
                                if (width > 0) {
                                    Spacer(Modifier.offset(x = unit * x).width(unit * width).height(52.dp)
                                        .background(if (from == null) colors.fill else fill, RoundedCornerShape(14.dp)))
                                }
                                // Keep a readable label even for one-day projects and dates beyond the viewport.
                                val inside = width >= 8f
                                val label = when {
                                    from == null -> "${project.name} · No dates"
                                    right <= 0 -> "‹  ${project.name} · ${to?.projectDate(today)}"
                                    left >= visible -> "${project.name} · ${from.projectDate(today)}  ›"
                                    else -> project.name
                                }
                                val bounds = if (inside) Modifier.offset(x = unit * x).width(unit * width) else Modifier.fillMaxWidth()
                                BasicText(label, bounds.padding(horizontal = if (inside) 14.dp else 8.dp),
                                    StashType.medium.copy(color = if (inside && from != null) ink else colors.ink, fontWeight = FontWeight(650)),
                                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            }
        }
    }
}
