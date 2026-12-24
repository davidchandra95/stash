package local.stash.app

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.cos
import kotlin.math.sin
import local.stash.model.TaskStage

internal fun TaskStage.color(dark: Boolean): Color = when (this) {
    TaskStage.TO_DO -> if (dark) Color(0xFFBCC1C9) else Color(0xFF5C626C)
    TaskStage.DOING -> if (dark) Color(0xFF72B7FF) else Color(0xFF0862BF)
    TaskStage.DONE -> if (dark) Color(0xFF61D493) else Color(0xFF0F703B)
    TaskStage.CANCELLED -> if (dark) Color(0xFFFF8786) else Color(0xFFB92D30)
}

@Composable
internal fun TaskStageIcon(stage: TaskStage, size: Dp = StashSize.menuIcon, color: Color = stage.color(LocalStashColors.current.isDark)) {
    when (stage) {
        TaskStage.TO_DO -> Canvas(Modifier.size(size)) {
            val unit = this.size.minDimension / 24
            repeat(16) { index ->
                val angle = index * Math.PI / 8
                val radius = 9.6f * unit
                drawCircle(color, 1.14f * unit, center + Offset(cos(angle).toFloat(), sin(angle).toFloat()) * radius)
            }
        }
        TaskStage.DOING -> Icon(R.drawable.ic_circle_play, size, color)
        TaskStage.DONE -> Icon(R.drawable.ic_circle_check, size, color)
        TaskStage.CANCELLED -> Icon(R.drawable.ic_circle_x, size, color)
    }
}

@Composable
internal fun TaskStageBadge(stage: TaskStage, modifier: Modifier = Modifier, compact: Boolean = false) {
    val color = stage.color(LocalStashColors.current.isDark)
    Row(modifier.background(color.copy(alpha = .13f), RoundedCornerShape(if (compact) 6.dp else 9.dp))
        .padding(horizontal = if (compact) 7.dp else 9.dp, vertical = if (compact) 4.dp else 6.dp),
        Arrangement.spacedBy(if (compact) 6.dp else 10.dp), Alignment.CenterVertically) {
        TaskStageIcon(stage, if (compact) 16.dp else StashSize.menuIcon, color)
        BasicText(stage.label, style = (if (compact) StashType.label else StashType.medium).copy(color = color))
    }
}

@Composable
internal fun TaskStageMark(stage: TaskStage, size: Dp, modifier: Modifier = Modifier) {
    val color = stage.color(LocalStashColors.current.isDark)
    Box(modifier.semantics { contentDescription = stage.label }
        .background(color.copy(alpha = .13f), RoundedCornerShape(30)).padding(3.dp), Alignment.Center) {
        TaskStageIcon(stage, size, color)
    }
}
