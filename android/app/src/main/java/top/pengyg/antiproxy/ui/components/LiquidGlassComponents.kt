package top.pengyg.antiproxy.ui.components

import android.content.Context
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp as lerpColor
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.util.fastCoerceIn
import androidx.compose.ui.util.fastFirstOrNull
import androidx.compose.ui.util.lerp
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberLayerBackdrop
import com.kyant.backdrop.drawBackdrop
import com.kyant.backdrop.effects.blur
import com.kyant.backdrop.effects.lens
import com.kyant.backdrop.effects.vibrancy
import com.kyant.backdrop.highlight.Highlight
import com.kyant.backdrop.shadow.InnerShadow
import com.kyant.backdrop.shadow.Shadow
import com.kyant.shapes.Capsule
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette
import top.pengyg.antiproxy.util.Haptics
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * 渐隐雾幕方向：用于顶栏与底部输入区边缘的柔雾过渡。
 */
enum class EdgeMistDirection {
    TOP,
    BOTTOM
}

/**
 * 根据横向触摸坐标与轨道总宽计算对应的分段索引（兼容 LTR / RTL 与越界输入）。
 */
internal fun computeSegmentIndexFromX(
    x: Float,
    trackWidth: Float,
    count: Int,
    isLtr: Boolean = true
): Int {
    if (count <= 1 || trackWidth <= 0f) return 0
    val clampedX = x.coerceIn(0f, trackWidth)
    val slotWidth = trackWidth / count.toFloat()
    val rawIdx = floor((clampedX / slotWidth).coerceIn(0f, (count - 1).toFloat()))
        .toInt()
        .coerceIn(0, count - 1)
    return if (isLtr) rawIdx else (count - 1) - rawIdx
}

/**
 * 根据横向触摸坐标计算分段滑块的连续浮点坐标 `[0f, count - 1]`（用于长按/拖选跟手插值）。
 */
internal fun computeSegmentContinuousFromX(
    x: Float,
    trackWidth: Float,
    count: Int,
    isLtr: Boolean = true
): Float {
    if (count <= 1 || trackWidth <= 0f) return 0f
    val slotWidth = trackWidth / count.toFloat()
    val localX = x.coerceIn(0f, trackWidth)
    val slotPos = (localX / slotWidth) - 0.5f
    val raw = if (isLtr) slotPos else (count - 1) - slotPos
    return raw.coerceIn(0f, (count - 1).toFloat())
}

/**
 * 根据横向触摸坐标与滑块有效行程计算开关归一化进度 `[0f, 1f]`。
 */
internal fun computeSwitchFractionFromX(
    x: Float,
    trackWidth: Float,
    thumbWidth: Float,
    isLtr: Boolean = true
): Float {
    val travel = (trackWidth - thumbWidth).coerceAtLeast(1f)
    val raw = ((x - thumbWidth / 2f) / travel).coerceIn(0f, 1f)
    return if (isLtr) raw else 1f - raw
}

/**
 * iOS 26/27 柔雾边缘渐隐护盾：防止底层滚动正文穿过玻璃空隙造成文字视觉干扰。
 */
@Composable
fun ProgressiveScrollEdgeMist(
    direction: EdgeMistDirection,
    edgeColor: Color = LocalAgyPalette.current.pageBackground,
    modifier: Modifier = Modifier
) {
    val brush = remember(direction, edgeColor) {
        when (direction) {
            EdgeMistDirection.TOP -> Brush.verticalGradient(
                0f to edgeColor,
                0.56f to edgeColor.copy(alpha = 0.97f),
                0.82f to edgeColor.copy(alpha = 0.82f),
                1f to Color.Transparent
            )
            EdgeMistDirection.BOTTOM -> Brush.verticalGradient(
                0f to Color.Transparent,
                0.38f to edgeColor.copy(alpha = 0.72f),
                1f to edgeColor.copy(alpha = 0.98f)
            )
        }
    }
    Box(modifier = modifier.background(brush))
}

/**
 * 为组件统一挂载液态玻璃材质：传入 [backdrop] 时启用物理折射与磨砂透镜，
 * 未传入时则退化为轻量镜面高光玻璃材质（适配弹窗内部等零离屏场景）。
 */
@Composable
fun Modifier.applyLiquidGlassSurface(
    shape: () -> Shape,
    backdrop: Backdrop? = null,
    tintColor: Color? = null,
    prominent: Boolean = false,
    enabled: Boolean = true,
    blurRadius: Dp = 12.dp,
    refractionHeight: Dp = 10.dp,
    refractionAmount: Dp = 14.dp,
    shadowRadius: Dp = 14.dp
): Modifier {
    val palette = LocalAgyPalette.current
    val isLight = !palette.isDark

    if (prominent) {
        val baseTint = tintColor ?: palette.brandAccent
        val resolvedShape = shape()
        val effectiveAlpha = if (enabled) 1f else 0.42f
        val topGloss = lerpColor(baseTint, Color.White, 0.18f).copy(alpha = 0.95f * effectiveAlpha)
        val bottomFill = baseTint.copy(alpha = 0.96f * effectiveAlpha)
        val borderColor = Color.White.copy(alpha = if (enabled) 0.48f else 0.18f)
        val shadowAlpha = if (enabled) (if (isLight) 0.24f else 0.42f) else 0f

        return this
            .then(
                if (enabled) {
                    Modifier.shadow(
                        elevation = 7.dp,
                        shape = resolvedShape,
                        ambientColor = baseTint.copy(alpha = shadowAlpha),
                        spotColor = baseTint.copy(alpha = shadowAlpha)
                    )
                } else {
                    Modifier
                }
            )
            .clip(resolvedShape)
            .background(Brush.verticalGradient(listOf(topGloss, bottomFill)))
            .border(
                width = 0.8.dp,
                brush = Brush.verticalGradient(
                    listOf(borderColor, borderColor.copy(alpha = borderColor.alpha * 0.28f))
                ),
                shape = resolvedShape
            )
    }

    val surfaceTint = tintColor ?: if (backdrop != null) {
        if (isLight) Color(0xFFFBFBFD).copy(alpha = 0.52f)
        else Color(0xFF1D1F27).copy(alpha = 0.56f)
    } else {
        if (isLight) Color(0xFFF6F7FA).copy(alpha = 0.88f)
        else Color(0xFF23252D).copy(alpha = 0.86f)
    }

    if (backdrop != null) {
        val shadowAlpha = if (isLight) 0.11f else 0.36f
        return this.drawBackdrop(
            backdrop = backdrop,
            shape = shape,
            effects = {
                vibrancy()
                blur(blurRadius.toPx())
                lens(refractionHeight.toPx(), refractionAmount.toPx())
            },
            highlight = { Highlight.Default },
            shadow = {
                Shadow(
                    radius = shadowRadius,
                    color = Color.Black.copy(alpha = shadowAlpha)
                )
            },
            innerShadow = {
                InnerShadow(
                    radius = 2.5.dp,
                    alpha = if (isLight) 0.14f else 0.20f
                )
            },
            onDrawSurface = { drawRect(surfaceTint) }
        )
    }

    val resolvedShape = shape()
    val borderTop = if (isLight) Color.White.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.22f)
    val borderMid = palette.border
    val borderBottom = if (isLight) Color.Black.copy(alpha = 0.06f) else Color.White.copy(alpha = 0.06f)
    return this
        .shadow(
            elevation = if (isLight) 3.dp else 5.dp,
            shape = resolvedShape,
            ambientColor = Color.Black.copy(alpha = if (isLight) 0.08f else 0.30f),
            spotColor = Color.Black.copy(alpha = if (isLight) 0.09f else 0.32f)
        )
        .clip(resolvedShape)
        .background(surfaceTint)
        .border(
            width = 0.75.dp,
            brush = Brush.verticalGradient(listOf(borderTop, borderMid, borderBottom)),
            shape = resolvedShape
        )
}

/**
 * 关联 PressInteraction 的指纹光斑与按压缩放状态，不抢占父容器垂直滚动手势。
 */
@Composable
private fun rememberLiquidPressHighlight(
    interactionSource: MutableInteractionSource,
    enabled: Boolean,
    pressedScale: Float
): Pair<Float, Modifier> {
    val scope = rememberCoroutineScope()
    val highlight = remember(scope) { InteractiveHighlight(animationScope = scope) }
    var isPressed by remember { mutableStateOf(false) }

    LaunchedEffect(interactionSource, enabled) {
        if (!enabled) {
            isPressed = false
            highlight.release()
            return@LaunchedEffect
        }
        interactionSource.interactions.collect { interaction ->
            when (interaction) {
                is PressInteraction.Press -> {
                    isPressed = true
                    highlight.press(interaction.pressPosition)
                }
                is PressInteraction.Release,
                is PressInteraction.Cancel -> {
                    isPressed = false
                    highlight.release()
                }
            }
        }
    }

    val scale by animateFloatAsState(
        targetValue = if (isPressed && enabled) pressedScale else 1f,
        animationSpec = spring(dampingRatio = 0.65f, stiffness = 540f),
        label = "liquid_press_scale"
    )
    return scale to highlight.modifier
}

/**
 * iOS 26/27 悬浮圆形液态玻璃图标按钮：支持真机实时折射（传入 [backdrop]）及强调光泽模式。
 */
@Composable
fun LiquidGlassIconButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 40.dp,
    backdrop: Backdrop? = null,
    tintColor: Color? = null,
    prominent: Boolean = false,
    enabled: Boolean = true,
    content: @Composable BoxScope.() -> Unit
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val interactionSource = remember { MutableInteractionSource() }
    val (scale, highlightModifier) = rememberLiquidPressHighlight(
        interactionSource = interactionSource,
        enabled = enabled,
        pressedScale = if (prominent) 0.94f else 1.07f
    )
    val defaultContentColor = if (prominent) Color.White else palette.primaryText

    Box(
        modifier = modifier
            .size(size)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .applyLiquidGlassSurface(
                shape = { Capsule() },
                backdrop = backdrop,
                tintColor = tintColor,
                prominent = prominent,
                enabled = enabled,
                blurRadius = 10.dp,
                refractionHeight = 10.dp,
                refractionAmount = 14.dp,
                shadowRadius = 14.dp
            )
            .then(highlightModifier)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                enabled = enabled
            ) {
                Haptics.impact(context)
                onClick()
            },
        contentAlignment = Alignment.Center
    ) {
        CompositionLocalProvider(LocalContentColor provides defaultContentColor) {
            content()
        }
    }
}

/**
 * iOS 26/27 融合液态玻璃胶囊容器：适用于顶栏合并双控胶囊、Toast 提示条及顶部加载胶囊。
 */
@Composable
fun LiquidGlassCapsule(
    modifier: Modifier = Modifier,
    backdrop: Backdrop? = null,
    tintColor: Color? = null,
    height: Dp? = null,
    contentPaddingHorizontal: Dp = 6.dp,
    contentPaddingVertical: Dp = 0.dp,
    horizontalArrangement: Arrangement.Horizontal = Arrangement.Center,
    content: @Composable RowScope.() -> Unit
) {
    val palette = LocalAgyPalette.current
    Row(
        modifier = modifier
            .then(if (height != null) Modifier.height(height) else Modifier)
            .applyLiquidGlassSurface(
                shape = { Capsule() },
                backdrop = backdrop,
                tintColor = tintColor,
                prominent = false,
                blurRadius = 10.dp,
                refractionHeight = 10.dp,
                refractionAmount = 14.dp,
                shadowRadius = 14.dp
            )
            .padding(horizontal = contentPaddingHorizontal, vertical = contentPaddingVertical),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = horizontalArrangement
    ) {
        CompositionLocalProvider(LocalContentColor provides palette.primaryText) {
            content()
        }
    }
}

/**
 * iOS 26/27 常规（.glass）与强调（.glassProminent）液态玻璃交互按钮。
 */
@Composable
fun LiquidGlassButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    prominent: Boolean = false,
    tintColor: Color? = null,
    backdrop: Backdrop? = null,
    shape: Shape = Capsule(),
    height: Dp = 42.dp,
    enabled: Boolean = true,
    horizontalPadding: Dp = 16.dp,
    content: @Composable RowScope.() -> Unit
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val interactionSource = remember { MutableInteractionSource() }
    val (scale, highlightModifier) = rememberLiquidPressHighlight(
        interactionSource = interactionSource,
        enabled = enabled,
        pressedScale = 0.97f
    )
    val contentColor = if (prominent) {
        if (enabled) Color.White else Color.White.copy(alpha = 0.72f)
    } else {
        if (enabled) palette.primaryText else palette.tertiaryText
    }

    Row(
        modifier = modifier
            .height(height)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .applyLiquidGlassSurface(
                shape = { shape },
                backdrop = backdrop,
                tintColor = tintColor,
                prominent = prominent,
                enabled = enabled,
                blurRadius = 10.dp,
                refractionHeight = 9.dp,
                refractionAmount = 12.dp,
                shadowRadius = 12.dp
            )
            .then(highlightModifier)
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                enabled = enabled
            ) {
                Haptics.impact(context)
                onClick()
            }
            .padding(horizontal = horizontalPadding),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally)
    ) {
        CompositionLocalProvider(LocalContentColor provides contentColor) {
            content()
        }
    }
}

/**
 * 1:1 复刻 iOS 26/27 液态玻璃水滴开关：
 * 静止时呈现饱满高光白胶囊，按住拖动瞬间膨胀化作通透色散折射水滴透镜并跟手滑移。
 */
@Composable
fun LiquidGlassSwitch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val view = LocalView.current
    val density = LocalDensity.current
    val isLtr = LocalLayoutDirection.current == LayoutDirection.Ltr
    val scope = rememberCoroutineScope()

    val latestChecked by rememberUpdatedState(checked)
    val latestOnCheckedChange by rememberUpdatedState(onCheckedChange)

    val trackBackdrop = rememberLayerBackdrop()
    val dragAnimation = remember(scope) {
        DampedDragAnimation(
            animationScope = scope,
            initialValue = if (checked) 1f else 0f,
            valueRange = 0f..1f,
            visibilityThreshold = 0.001f,
            initialScale = 1f,
            pressedScale = 1.24f
        )
    }

    LaunchedEffect(checked) {
        val target = if (checked) 1f else 0f
        if (abs(dragAnimation.pendingTargetValue - target) > 0.01f) {
            dragAnimation.animateToValue(target)
        }
    }

    val offTrackColor = if (palette.isDark) Color(0xFF333640) else Color(0xFFDADEE6)
    val onTrackColor = if (palette.isDark) Color(0xFF30D158) else Color(0xFF34C759)
    val trackWidthDp = 56.dp
    val trackHeightDp = 32.dp
    val thumbWidthDp = 32.dp
    val thumbHeightDp = 24.dp
    val trackWidthPx = with(density) { trackWidthDp.toPx() }
    val thumbWidthPx = with(density) { thumbWidthDp.toPx() }
    val innerPadPx = with(density) { 4.dp.toPx() }
    val travelPx = with(density) { 16.dp.toPx() }

    val animatedTrackColor by animateColorAsState(
        targetValue = if (dragAnimation.value >= 0.5f) onTrackColor else offTrackColor,
        animationSpec = spring(dampingRatio = 0.85f, stiffness = 420f),
        label = "switch_track_color"
    )

    Box(
        modifier = modifier
            .size(width = trackWidthDp, height = trackHeightDp)
            .semantics { role = Role.Switch }
            .pointerInput(enabled, isLtr) {
                if (!enabled) return@pointerInput
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    var currentX = down.position.x
                    var grabbed = false
                    var abortedVerticalScroll = false
                    var finished = false
                    var toggled = false
                    val slop = viewConfiguration.touchSlop * 0.55f

                    fun activateGrabAt(x: Float) {
                        if (grabbed || abortedVerticalScroll || finished) return
                        grabbed = true
                        Haptics.impact(context)
                        dragAnimation.press()
                        val frac = computeSwitchFractionFromX(
                            x = (x - innerPadPx).coerceIn(0f, trackWidthPx - innerPadPx * 2f),
                            trackWidth = trackWidthPx - innerPadPx * 2f,
                            thumbWidth = thumbWidthPx,
                            isLtr = isLtr
                        )
                        if ((frac >= 0.5f) != latestChecked && !toggled) {
                            toggled = true
                            performTickHaptic(context, view)
                        }
                        dragAnimation.updateValue(frac)
                    }

                    val longPressJob = scope.launch {
                        delay(110L)
                        activateGrabAt(currentX)
                    }

                    try {
                        while (true) {
                            val event = awaitPointerEvent(PointerEventPass.Main)
                            val change = event.changes.fastFirstOrNull { it.id == down.id } ?: break
                            currentX = change.position.x
                            val dx = currentX - down.position.x
                            val dy = change.position.y - down.position.y

                            if (!change.pressed) {
                                down.consume()
                                change.consume()
                                break
                            }

                            if (!grabbed && !abortedVerticalScroll) {
                                if (abs(dy) > slop && abs(dy) > abs(dx) * 1.15f) {
                                    longPressJob.cancel()
                                    abortedVerticalScroll = true
                                    dragAnimation.release()
                                    break
                                }
                                if (abs(dx) > slop) {
                                    longPressJob.cancel()
                                    down.consume()
                                    change.consume()
                                    activateGrabAt(currentX)
                                }
                            } else if (grabbed) {
                                change.consume()
                                val frac = computeSwitchFractionFromX(
                                    x = (currentX - innerPadPx).coerceIn(0f, trackWidthPx - innerPadPx * 2f),
                                    trackWidth = trackWidthPx - innerPadPx * 2f,
                                    thumbWidth = thumbWidthPx,
                                    isLtr = isLtr
                                )
                                val crossedHalf = (frac >= 0.5f) != latestChecked
                                if (crossedHalf && !toggled) {
                                    toggled = true
                                    performTickHaptic(context, view)
                                }
                                dragAnimation.updateValue(frac)
                            }
                        }
                    } catch (t: Throwable) {
                        dragAnimation.release()
                        if (t is CancellationException) throw t
                    } finally {
                        finished = true
                        longPressJob.cancel()
                        if (!abortedVerticalScroll) {
                            val targetChecked = if (grabbed) {
                                dragAnimation.value >= 0.5f
                            } else {
                                !latestChecked
                            }
                            dragAnimation.settleToValue(if (targetChecked) 1f else 0f)
                            if (targetChecked != latestChecked) {
                                Haptics.impact(context)
                                latestOnCheckedChange(targetChecked)
                            }
                        }
                    }
                }
            },
        contentAlignment = Alignment.CenterStart
    ) {
        // 底层开关轨道：作为水滴滑块的 Backdrop 采样源
        Box(
            modifier = Modifier
                .size(width = trackWidthDp, height = trackHeightDp)
                .layerBackdrop(trackBackdrop)
                .clip(Capsule())
                .background(
                    if (enabled) animatedTrackColor else animatedTrackColor.copy(alpha = 0.45f)
                )
                .border(
                    width = 0.6.dp,
                    color = Color.Black.copy(alpha = if (palette.isDark) 0.25f else 0.06f),
                    shape = Capsule()
                )
        )

        // 上层液态水滴滑块
        Box(
            modifier = Modifier
                .padding(horizontal = 4.dp)
                .graphicsLayer {
                    val v = dragAnimation.value
                    translationX = if (isLtr) v * travelPx else (1f - v) * travelPx
                    val stretch = (dragAnimation.velocity / 12f).fastCoerceIn(-0.14f, 0.14f)
                    scaleX = dragAnimation.scaleX * (1f + abs(stretch) * 0.45f)
                    scaleY = dragAnimation.scaleY * (1f - abs(stretch) * 0.18f)
                }
                .drawBackdrop(
                    backdrop = trackBackdrop,
                    shape = { Capsule() },
                    effects = {
                        val p = dragAnimation.pressProgress
                        if (p > 0.02f) {
                            lens(
                                refractionHeight = 5.dp.toPx() * p,
                                refractionAmount = 9.dp.toPx() * p,
                                chromaticAberration = true
                            )
                        }
                    },
                    highlight = {
                        val p = dragAnimation.pressProgress
                        Highlight.Default.copy(alpha = 0.45f + 0.55f * p)
                    },
                    shadow = {
                        Shadow(
                            radius = if (palette.isDark) 7.dp else 5.dp,
                            color = Color.Black.copy(alpha = if (palette.isDark) 0.42f else 0.18f)
                        )
                    },
                    innerShadow = {
                        val p = dragAnimation.pressProgress
                        InnerShadow(
                            radius = 4.dp * p,
                            alpha = p
                        )
                    },
                    onDrawSurface = {
                        val p = dragAnimation.pressProgress
                        val fillAlpha = lerp(if (enabled) 0.98f else 0.72f, 0.30f, p)
                        drawRect(Color.White.copy(alpha = fillAlpha))
                    }
                )
                .size(width = thumbWidthDp, height = thumbHeightDp)
        )
    }
}

/**
 * iOS 26/27 滑动液态玻璃分段控制器：
 * 支持轻点切换、横向拖选，以及在任意选项槽位长按 110ms 直接召唤悬浮色散折射棱镜飞抵指尖位置。
 */
@Composable
fun <T> LiquidGlassSegmentedControl(
    options: List<Pair<T, String>>,
    selectedKey: T,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 38.dp
) {
    if (options.isEmpty()) return

    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val view = LocalView.current
    val density = LocalDensity.current
    val isLtr = LocalLayoutDirection.current == LayoutDirection.Ltr
    val scope = rememberCoroutineScope()

    val selectedIdx = options.indexOfFirst { it.first == selectedKey }.coerceAtLeast(0)
    val latestSelectedIdx by rememberUpdatedState(selectedIdx)
    val latestOnSelect by rememberUpdatedState(onSelect)

    val trackBackdrop = rememberLayerBackdrop()
    val dragAnimation = remember(scope, options.size) {
        DampedDragAnimation(
            animationScope = scope,
            initialValue = selectedIdx.toFloat(),
            valueRange = 0f..(options.size - 1).coerceAtLeast(0).toFloat(),
            visibilityThreshold = 0.001f,
            initialScale = 1f,
            pressedScale = 1.16f
        )
    }

    LaunchedEffect(selectedIdx) {
        val target = selectedIdx.toFloat()
        if (abs(dragAnimation.pendingTargetValue - target) > 0.01f) {
            dragAnimation.animateToValue(target)
        }
    }

    val trackBg = if (palette.isDark) {
        Color(0xFF14161B).copy(alpha = 0.85f)
    } else {
        Color(0xFFEBEEF3).copy(alpha = 0.92f)
    }
    val thumbBg = if (palette.isDark) {
        Color(0xFF2D313B)
    } else {
        Color(0xFFFFFFFF)
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
    ) {
        val count = options.size
        val padDp = 3.dp
        val padPx = with(density) { padDp.toPx() }
        val innerWidthPx = (constraints.maxWidth.toFloat() - padPx * 2f).coerceAtLeast(1f)
        val slotWidthPx = (innerWidthPx / count.toFloat()).coerceAtLeast(1f)
        val thumbHeight = height - padDp * 2f

        val interactiveHighlight = remember(scope) { InteractiveHighlight(animationScope = scope) }

        val gestureModifier = Modifier.pointerInput(count, slotWidthPx, isLtr) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                var currentPos = down.position
                var grabbed = false
                var abortedVerticalScroll = false
                var finished = false
                var lastHapticIdx = latestSelectedIdx
                val dragSlop = viewConfiguration.touchSlop * 0.50f

                fun activateLensAt(pos: androidx.compose.ui.geometry.Offset) {
                    if (grabbed || abortedVerticalScroll || finished) return
                    grabbed = true
                    Haptics.impact(context)
                    interactiveHighlight.press(pos)
                    dragAnimation.press()
                    val continuous = computeSegmentContinuousFromX(
                        x = pos.x - padPx,
                        trackWidth = innerWidthPx,
                        count = count,
                        isLtr = isLtr
                    )
                    dragAnimation.updateValue(continuous)
                    val idx = computeSegmentIndexFromX(
                        x = pos.x - padPx,
                        trackWidth = innerWidthPx,
                        count = count,
                        isLtr = isLtr
                    )
                    lastHapticIdx = idx
                }

                val longPressJob = scope.launch {
                    delay(110L)
                    activateLensAt(currentPos)
                }

                try {
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Main)
                        val change = event.changes.fastFirstOrNull { it.id == down.id } ?: break
                        currentPos = change.position
                        val dx = currentPos.x - down.position.x
                        val dy = currentPos.y - down.position.y

                        if (!change.pressed) {
                            down.consume()
                            change.consume()
                            break
                        }

                        if (!grabbed && !abortedVerticalScroll) {
                            if (abs(dy) > dragSlop && abs(dy) > abs(dx) * 1.15f) {
                                longPressJob.cancel()
                                abortedVerticalScroll = true
                                interactiveHighlight.release()
                                dragAnimation.release()
                                break
                            }
                            if (abs(dx) > dragSlop) {
                                longPressJob.cancel()
                                down.consume()
                                change.consume()
                                activateLensAt(currentPos)
                            }
                        } else if (grabbed) {
                            change.consume()
                            interactiveHighlight.move(currentPos)
                            val continuous = computeSegmentContinuousFromX(
                                x = currentPos.x - padPx,
                                trackWidth = innerWidthPx,
                                count = count,
                                isLtr = isLtr
                            )
                            dragAnimation.updateValue(continuous)
                            val hoverIdx = computeSegmentIndexFromX(
                                x = currentPos.x - padPx,
                                trackWidth = innerWidthPx,
                                count = count,
                                isLtr = isLtr
                            )
                            if (hoverIdx != lastHapticIdx) {
                                lastHapticIdx = hoverIdx
                                performTickHaptic(context, view)
                            }
                        }
                    }
                } catch (t: Throwable) {
                    interactiveHighlight.release()
                    dragAnimation.release()
                    if (t is CancellationException) throw t
                } finally {
                    finished = true
                    longPressJob.cancel()
                    if (!abortedVerticalScroll) {
                        val targetIdx = computeSegmentIndexFromX(
                            x = (if (grabbed) currentPos.x else down.position.x) - padPx,
                            trackWidth = innerWidthPx,
                            count = count,
                            isLtr = isLtr
                        )
                        interactiveHighlight.release()
                        dragAnimation.settleToValue(targetIdx.toFloat())
                        if (targetIdx != latestSelectedIdx) {
                            Haptics.impact(context)
                            latestOnSelect(options[targetIdx].first)
                        }
                    }
                }
            }
        }

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(height)
                .then(gestureModifier),
            contentAlignment = Alignment.CenterStart
        ) {
            // 1-3 层统一放入 trackBackdrop 采样源：包含凹槽底座、静止滑块（长按时淡出）及清晰选项文字，供第 4 层色散透镜折射放大
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(height)
                    .layerBackdrop(trackBackdrop)
                    .clip(Capsule())
                    .background(trackBg)
                    .border(
                        width = 0.6.dp,
                        color = palette.border,
                        shape = Capsule()
                    ),
                contentAlignment = Alignment.CenterStart
            ) {
                // 第 2 层：静止态实色胶囊滑块（静止时清晰托住选中文字，长按召唤透镜时随 pressProgress 淡出）
                Box(
                    modifier = Modifier
                        .padding(horizontal = padDp)
                        .graphicsLayer {
                            val v = dragAnimation.value
                            translationX = if (isLtr) v * slotWidthPx else ((count - 1) - v) * slotWidthPx
                            alpha = (1f - dragAnimation.pressProgress).coerceIn(0f, 1f)
                        }
                        .shadow(
                            elevation = if (palette.isDark) 4.dp else 2.5.dp,
                            shape = Capsule(),
                            ambientColor = Color.Black.copy(alpha = if (palette.isDark) 0.34f else 0.10f),
                            spotColor = Color.Black.copy(alpha = if (palette.isDark) 0.34f else 0.10f)
                        )
                        .clip(Capsule())
                        .background(thumbBg)
                        .height(thumbHeight)
                        .fillMaxWidth(1f / count.toFloat())
                )

                // 第 3 层：选项文字行（始终在底层内清晰渲染，长按时被第 4 层色散玻璃透镜实时折射放大）
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(height)
                        .padding(padDp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    options.forEachIndexed { idx, (_, label) ->
                        val isPressing = dragAnimation.pressProgress > 0.05f
                        val hoverIdx = dragAnimation.value.roundToInt().coerceIn(0, count - 1)
                        val active = if (isPressing) idx == hoverIdx else idx == selectedIdx
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .padding(horizontal = 4.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = label,
                                fontSize = 12.sp,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                                color = when {
                                    isPressing && active -> palette.brandAccent
                                    active -> palette.primaryText
                                    else -> palette.secondaryText
                                },
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }
            }

            // 第 4 层（独立于 trackBackdrop 之外的前景层，杜绝自采样环）：悬浮色散折射棱镜
            Box(
                modifier = Modifier
                    .padding(horizontal = padDp)
                    .graphicsLayer {
                        val v = dragAnimation.value
                        translationX = if (isLtr) v * slotWidthPx else ((count - 1) - v) * slotWidthPx
                        alpha = (dragAnimation.pressProgress * 3.5f).coerceIn(0f, 1f)
                    }
                    .drawBackdrop(
                        backdrop = trackBackdrop,
                        shape = { Capsule() },
                        effects = {
                            val p = dragAnimation.pressProgress
                            if (p > 0.01f) {
                                lens(
                                    refractionHeight = 5.dp.toPx() * p,
                                    refractionAmount = 10.dp.toPx() * p,
                                    chromaticAberration = true
                                )
                            }
                        },
                        highlight = {
                            val p = dragAnimation.pressProgress
                            Highlight.Default.copy(alpha = p)
                        },
                        shadow = {
                            val p = dragAnimation.pressProgress
                            Shadow(
                                radius = if (palette.isDark) 10.dp else 8.dp,
                                color = Color.Black.copy(alpha = (if (palette.isDark) 0.42f else 0.14f) * p)
                            )
                        },
                        innerShadow = {
                            val p = dragAnimation.pressProgress
                            InnerShadow(
                                radius = 4.dp * p,
                                alpha = p
                            )
                        },
                        layerBlock = {
                            scaleX = dragAnimation.scaleX
                            scaleY = dragAnimation.scaleY
                            val vel = (dragAnimation.velocity / 12f).fastCoerceIn(-0.14f, 0.14f)
                            scaleX /= 1f - (vel * 0.65f)
                            scaleY *= 1f - (vel * 0.22f)
                        },
                        onDrawSurface = {
                            val p = dragAnimation.pressProgress
                            val tint = if (palette.isDark) {
                                Color.White.copy(alpha = 0.08f * p)
                            } else {
                                Color.White.copy(alpha = 0.16f * p)
                            }
                            drawRect(tint)
                        }
                    )
                    .then(interactiveHighlight.modifier)
                    .height(thumbHeight)
                    .fillMaxWidth(1f / count.toFloat())
            )
        }
    }
}

private fun performTickHaptic(context: Context, view: View) {
    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
        view.performHapticFeedback(HapticFeedbackConstants.TEXT_HANDLE_MOVE)
    } else {
        Haptics.impact(context)
    }
}
