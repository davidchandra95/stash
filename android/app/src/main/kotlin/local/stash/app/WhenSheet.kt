package local.stash.app

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import local.stash.model.Schedule
import local.stash.model.label

/** Keep the keyboard attached when the sheet closes in one step (Close, Save, outside tap). */
@Composable
internal fun SheetDialog(dismiss: () -> Unit, content: @Composable () -> Unit) {
    Dialog(onDismissRequest = dismiss, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        val animation = if (motionEnabled() && keyboardOpen()) R.style.SheetWithKeyboard else 0
        SideEffect { if (window != null && window.attributes.windowAnimations != animation) window.setWindowAnimations(animation) }
        content()
    }
}

/** Task changes take effect immediately. Done closes the entire sheet, Back retreats one page. */
@Composable
internal fun TaskSheet(
    title: String, close: () -> Unit, back: (() -> Unit)? = null, done: () -> Unit = close,
    form: Boolean = false, scrollBody: Boolean = true, body: @Composable ColumnScope.() -> Unit,
) {
    SheetDialog(back ?: close) { SheetContent(title, close, back, done, form, scrollBody, body) }
}

@Composable
private fun SheetContent(
    title: String, close: () -> Unit, back: (() -> Unit)?, done: () -> Unit = close,
    form: Boolean = false, scrollBody: Boolean = true, body: @Composable ColumnScope.() -> Unit,
) {
    val colors = LocalStashColors.current
    val flick = with(LocalDensity.current) { 900.dp.toPx() }
    val animate = motionEnabled()
    BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing), Alignment.BottomCenter) {
        val short = maxHeight < 205.dp
        Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null, onClick = close).clearAndSetSemantics {})
        var height by remember { mutableIntStateOf(0) }
        var drag by remember { mutableFloatStateOf(0f) }
        var dragging by remember { mutableStateOf(false) }
        var dismissing by remember { mutableStateOf(false) }
        val offset by animateFloatAsState(drag, tween(if (dragging || !animate) 0 else if (dismissing) 160 else 200),
            finishedListener = { if (dismissing) close() })
        Column(Modifier.padding(top = if (short) 0.dp else 10.dp).widthIn(max = 560.dp).fillMaxWidth().riseOnOpen().onSizeChanged { height = it.height }
            .graphicsLayer { translationY = offset }.clip(RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp))
            // Taps in the sheet's padding must not reach the dismiss area behind it.
            .background(colors.raised).pointerInput(Unit) {}.semantics { paneTitle = title }) {
            Column(Modifier.fillMaxWidth().draggable(rememberDraggableState { drag = (drag + it).coerceAtLeast(0f) },
                Orientation.Vertical, enabled = !dismissing, onDragStarted = { dragging = true },
                onDragStopped = { velocity ->
                    dragging = false
                    dismissing = drag > height * .3f || velocity > flick
                    drag = if (dismissing) height.toFloat() else 0f
                })) {
                if (!short) Spacer(Modifier.align(Alignment.CenterHorizontally).padding(top = 7.dp)
                    .size(36.dp, 4.dp).background(colors.pressed, RoundedCornerShape(2.dp)))
                Row(Modifier.fillMaxWidth().padding(start = if (back == null) 20.dp else 6.dp, end = 16.dp,
                        top = if (short) 0.dp else 10.dp, bottom = if (short) 0.dp else 6.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    if (back != null) IconButton(R.drawable.ic_arrow_left, "Back", onClick = back)
                    BasicText(title, Modifier.weight(1f).semantics { heading() }, StashType.section.copy(color = colors.ink),
                        maxLines = if (short) 1 else 2, overflow = TextOverflow.Ellipsis)
                    if (form) IconButton(R.drawable.ic_x, "Close", onClick = close) else Pill("Done", true, onClick = done)
                }
            }
            key(title) {
                val scroll = if (scrollBody) Modifier.verticalScroll(rememberScrollState()) else Modifier
                Column(Modifier.weight(1f, fill = false).fillMaxWidth().then(scroll)
                    .padding(start = 18.dp, end = 18.dp, bottom = 16.dp), content = body)
            }
        }
    }
}

@Composable
internal fun WhenSheetContent(
    app: AppState, initial: WhenPage, schedule: Schedule, reminders: List<Int>?, close: () -> Unit,
    change: (Schedule) -> Unit, remind: (List<Int>?) -> Unit, extraSchedule: Boolean = false,
) {
    val today = LocalDate.now()
    var page by rememberSaveable { mutableStateOf(initial) }
    var month by rememberSaveable { mutableStateOf(YearMonth.from(schedule.day ?: today)) }
    var warning by rememberSaveable { mutableStateOf<WhenPage?>(null) }
    val parent: (() -> Unit)? = when {
        warning != null -> ({ warning = null })
        page != WhenPage.DATE -> ({ page = WhenPage.DATE })
        else -> null
    }
    fun editTime() {
        change(schedule.startTime(today, app.taskLength))
        page = WhenPage.TIME
    }
    fun day(value: LocalDate) {
        month = YearMonth.from(value)
        change(schedule.onDay(value))
    }
    BackHandler(enabled = parent != null) { parent?.invoke() }
    SheetContent(page.title, close, parent) {
        if (warning != null) {
            val remove = warning == WhenPage.DATE
            BasicText("This task has a separate or multi-day schedule. " +
                if (remove) "Removing the date will also remove that schedule." else "Setting a new time will replace that schedule.",
                Modifier.padding(vertical = 12.dp), StashType.body.copy(color = LocalStashColors.current.ink))
            MenuItem(if (remove) "Remove date and schedule" else "Continue to time", isDanger = true) {
                warning = null
                if (remove) change(Schedule.of()) else editTime()
            }
            MenuItem("Cancel") { warning = null }
            return@SheetContent
        }
        when (page) {
            WhenPage.DATE -> {
                QuickDates(today, schedule.day, ::day)
                MonthGrid(month, schedule.day, today, app.sundayFirst, { month = it }, ::day)
                Spacer(Modifier.height(8.dp))
                val range = schedule.time?.label?.let { start -> start + (schedule.endTime?.let { " to ${it.label}" } ?: "") }
                TaskProperty(R.drawable.ic_clock, "Time", range ?: "None", arrow = true) {
                    if (extraSchedule) warning = WhenPage.TIME else editTime()
                }
                TaskProperty(R.drawable.ic_repeat, "Repeat", schedule.repeats.display, arrow = true) { page = WhenPage.REPEAT }
                TaskProperty(R.drawable.ic_bell, "Reminder", reminders.reminderLabel, arrow = true) { page = WhenPage.REMINDER }
                if (schedule.day != null) MenuItem("Remove date", R.drawable.ic_x, isDanger = true) {
                    if (extraSchedule) warning = WhenPage.DATE else change(Schedule.of())
                }
            }
            WhenPage.TIME -> TimePage(schedule, today, app.taskLength, change) {
                change(schedule.atTime(null, today))
                page = WhenPage.DATE
            }
            WhenPage.REPEAT -> {
                if (repeatChoices.none { it.first == schedule.repeats }) MenuItem(schedule.repeats.display, isChosen = true) { page = WhenPage.DATE }
                for ((rule, label) in repeatChoices) {
                    MenuItem(label, isChosen = schedule.repeats == rule) {
                        val next = schedule.repeating(rule, today)
                        if (schedule.day == null) month = YearMonth.from(today)
                        change(next)
                        page = WhenPage.DATE
                    }
                    Line()
                }
            }
            WhenPage.REMINDER -> {
                val options = listOf(null to "Default") + reminderChoices
                if (options.none { it.first == reminders }) MenuItem(reminders.reminderLabel, isChosen = true) { page = WhenPage.DATE }
                for ((value, label) in options) {
                    MenuItem(label, isChosen = reminders == value) {
                        remind(value)
                        if (value?.isNotEmpty() == true && app.reminders.permission == Permission.ASK) app.reminders.enable(true)
                        page = WhenPage.DATE
                    }
                    Line()
                }
                ReminderPermission(app)
            }
        }
    }
}

@Composable
private fun QuickDates(today: LocalDate, day: LocalDate?, choose: (LocalDate) -> Unit) {
    val colors = LocalStashColors.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val wide = maxWidth / LocalDensity.current.fontScale >= 346.dp
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            for (group in datePresets(today).chunked(if (wide) 4 else 2)) {
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp)) {
                    for ((label, date) in group) {
                        val active = date == day
                        val text = if (active) colors.background else colors.ink
                        Column(Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) colors.ink else colors.fill)
                            .clickable(role = Role.Button) { choose(date) }.semantics { selected = active }.padding(vertical = 9.dp),
                            horizontalAlignment = Alignment.CenterHorizontally) {
                            BasicText(label, style = StashType.label.copy(fontSize = 14.sp, color = text))
                            BasicText(date.dayOfWeek.getDisplayName(TextStyle.SHORT, Locale.US),
                                style = StashType.label.copy(color = if (active) text.copy(alpha = .8f) else colors.secondary))
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun MonthGrid(
    month: YearMonth, day: LocalDate?, today: LocalDate, sunday: Boolean,
    move: (YearMonth) -> Unit, choose: (LocalDate) -> Unit,
) {
    val colors = LocalStashColors.current
    val weeks = remember(month, sunday) { monthWeeks(month, if (sunday) DayOfWeek.SUNDAY else DayOfWeek.MONDAY) }
    Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        BasicText(month.format(DateTimeFormatter.ofPattern("MMMM yyyy", Locale.US)),
            Modifier.weight(1f).semantics { heading() }, StashType.button.copy(fontSize = 17.sp, color = colors.ink))
        if (month.minusMonths(1).year > 0) IconButton(R.drawable.ic_chevron_left, "Earlier month") { move(month.minusMonths(1)) }
        if (month.plusMonths(1).year < 10000) IconButton(R.drawable.ic_chevron_right, "Later month") { move(month.plusMonths(1)) }
    }
    Row {
        for (date in weeks.first()) BasicText(date.dayOfWeek.getDisplayName(TextStyle.NARROW, Locale.US),
            Modifier.weight(1f).padding(vertical = 5.dp), StashType.label.copy(color = colors.secondary, textAlign = TextAlign.Center))
    }
    for (week in weeks) Row {
        for (date in week) {
            val active = date == day
            val ink = when {
                active -> colors.background
                date == today -> colors.accent
                date.month != month.month -> colors.secondary
                else -> colors.ink
            }
            Box(Modifier.weight(1f).heightIn(min = 42.dp).clip(RoundedCornerShape(22.dp))
                .background(if (active) colors.ink else Color.Transparent)
                .clickable(enabled = date.year in 1..9999, role = Role.Button) { choose(date) }
                .semantics { selected = active; contentDescription = date.calendarLabel(today) }, Alignment.Center) {
                BasicText(date.dayOfMonth.toString(), Modifier.clearAndSetSemantics {}, StashType.body.copy(color = ink,
                    fontWeight = if (date == today || active) FontWeight.Bold else FontWeight.Medium))
            }
        }
    }
}

@Composable
private fun TimePage(schedule: Schedule, today: LocalDate, length: Int, change: (Schedule) -> Unit, remove: () -> Unit) {
    val colors = LocalStashColors.current
    val time = schedule.time ?: return
    // Preserve an exact minute from a typed time until the user changes it.
    val minutes = rememberSaveable { ((0..55 step 5).toList() + time.minute).distinct().sorted() }
    val style = StashType.section.copy(fontSize = 24.sp, lineHeight = 30.sp, color = colors.ink)
    Box(Modifier.fillMaxWidth(), Alignment.Center) {
        Spacer(Modifier.fillMaxWidth().height(48.dp).background(if (colors.isDark) colors.pressed else colors.fill, RoundedCornerShape(14.dp)))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            TimeWheel("Hour", (0..23).toList(), time.hour) {
                change(schedule.atTime(time.withHour(it), today).withLengthIfMissing(length))
            }
            BasicText(":", style = style)
            TimeWheel("Minute", minutes, time.minute) {
                change(schedule.atTime(time.withMinute(it), today).withLengthIfMissing(length))
            }
        }
    }
    BasicText("Length", Modifier.padding(top = 14.dp, bottom = 8.dp), StashType.button.copy(color = colors.ink))
    Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(7.dp)) {
        for (value in listOf(15, 30, 45, 60, 90, 120, 180)) {
            Pill(lengthLabel(value), schedule.minutes == value) { change(schedule.endingAt(time.plusMinutes(value.toLong()))) }
        }
    }
    Box(Modifier.padding(top = 14.dp).fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.fill)
        .clickable(role = Role.Button, onClick = remove).heightIn(min = 48.dp), Alignment.Center) {
        BasicText("Remove time", style = StashType.button.copy(color = colors.ink))
    }
}

@Composable
private fun TimeWheel(label: String, values: List<Int>, value: Int, change: (Int) -> Unit) {
    val colors = LocalStashColors.current
    val state = rememberLazyListState(values.indexOf(value))
    val scope = rememberCoroutineScope()
    val current by rememberUpdatedState(change)
    val step = with(LocalDensity.current) { 48.dp.roundToPx() }
    val centered by remember(state, step) { derivedStateOf {
        (state.firstVisibleItemIndex + if (state.firstVisibleItemScrollOffset * 2 >= step) 1 else 0).coerceIn(values.indices)
    } }
    LaunchedEffect(state) {
        snapshotFlow { centered }.drop(1).collect { current(values[it]) }
    }
    LazyColumn(Modifier.width(80.dp).height(208.dp).semantics {
        contentDescription = label
        stateDescription = value.toString()
    }, state = state, contentPadding = PaddingValues(vertical = 80.dp), flingBehavior = rememberSnapFlingBehavior(state)) {
        items(values.size) { index ->
            val distance = kotlin.math.abs(centered - index)
            Box(Modifier.fillMaxWidth().height(48.dp).clickable(role = Role.Button) { scope.launch { state.scrollToItem(index) } }
                .semantics { selected = distance == 0 }, Alignment.Center) {
                BasicText(values[index].toString().padStart(2, '0'), style = StashType.section.copy(fontSize = 24.sp, lineHeight = 30.sp,
                    color = colors.ink.copy(alpha = when (distance) { 0 -> 1f; 1 -> .5f; else -> .16f })))
            }
        }
    }
}
