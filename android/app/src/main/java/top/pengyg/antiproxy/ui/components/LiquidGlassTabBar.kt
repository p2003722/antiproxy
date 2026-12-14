package top.pengyg.antiproxy.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.EaseOut
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ChatBubbleOutline
import androidx.compose.material.icons.outlined.PersonOutline
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.rounded.ChatBubble
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.util.fastCoerceIn
import androidx.compose.ui.util.fastFirstOrNull
import androidx.compose.ui.util.lerp
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.backdrops.layerBackdrop
import com.kyant.backdrop.backdrops.rememberCombinedBackdrop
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
import kotlin.math.sign

enum class MainTab(
    val title: String,
    val selectedIcon: ImageVector,
    val unselectedIcon: ImageVector
) {
    TASKS(
        title = "任务",
        selectedIcon = Icons.Rounded.ChatBubble,
        unselectedIcon = Icons.Outlined.ChatBubbleOutline
    ),
    SETTINGS(
        title = "设置",
        selectedIcon = Icons.Rounded.Settings,
        unselectedIcon = Icons.Outlined.Settings
    ),
    PROFILE(
        title = "我的",
        selectedIcon = Icons.Rounded.Person,
        unselectedIcon = Icons.Outlined.PersonOutline
    )
}

private val LocalLiquidBottomTabScale = staticCompositionLocalOf { { 1f } }

@Composable
private fun RowScope.LiquidBottomTab(
    label: String,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit
) {
    val scale = LocalLiquidBottomTabScale.current
    Column(
        modifier
            .clip(Capsule())
            .semantics(mergeDescendants = true) {
                role = Role.Tab
                contentDescription = label
            }
            .fillMaxHeight()
            .weight(1f)
            .graphicsLayer {
                val factor = scale()
                scaleX = factor
                scaleY = factor
            },
        verticalArrangement = Arrangement.spacedBy(2f.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
        content = content
    )
}

/**
 * 基于开源库 Kyant0/AndroidLiquidGlass（io.github.kyant0:backdrop）构建的紧凑型 iOS 26 液态玻璃三栏底部 TabBar：
 * 支持轻点切页、横向滑动以及在任意槽位长按直接召唤悬浮色散棱镜飞抵指尖位置，同时完全吞掉水平触摸事件杜绝侧边栏误触。
 */
@Composable
fun LiquidGlassTabBar(
    selectedTab: MainTab,
    backdrop: Backdrop,
    hasTaskBadge: Boolean,
    onSelectTab: (MainTab) -> Unit,
    onReselectTab: (MainTab) -> Unit = {},
    onInteractingChange: (Boolean) -> Unit = {},
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current
    val context = LocalContext.current
    val isLightTheme = !palette.isDark
    val accentColor = palette.brandAccent
    val baseContentColor = if (isLightTheme) Color(0xFF1A1C22) else Color(0xFFF3F4F6)
    val containerColor =
        if (isLightTheme) Color(0xFFFAFAFA).copy(alpha = 0.42f)
        else Color(0xFF14161C).copy(alpha = 0.46f)

    val tabs = remember { MainTab.entries }
    val selectedIdx = tabs.indexOf(selectedTab).coerceAtLeast(0)
    val latestSelectedIdx by rememberUpdatedState(selectedIdx)
    val latestOnSelectTab by rememberUpdatedState(onSelectTab)
    val latestOnReselectTab by rememberUpdatedState(onReselectTab)
    val latestOnInteractingChange by rememberUpdatedState(onInteractingChange)

    val tabsBackdrop = rememberLayerBackdrop()

    DisposableEffect(Unit) {
        onDispose {
            latestOnInteractingChange(false)
        }
    }

    Box(
        modifier = modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = 42.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center
    ) {
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxWidth()
                .widthIn(max = 256.dp),
            contentAlignment = Alignment.CenterStart
        ) {
            val density = LocalDensity.current
            val tabsCount = tabs.size
            val innerPadPx = with(density) { 3f.dp.toPx() }
            val tabWidth = with(density) {
                ((constraints.maxWidth.toFloat() - 6f.dp.toPx()) / tabsCount).coerceAtLeast(1f)
            }

            val offsetAnimation = remember { Animatable(0f) }
            val panelOffset by remember(density, constraints.maxWidth) {
                derivedStateOf {
                    val maxW = constraints.maxWidth.toFloat().coerceAtLeast(1f)
                    val fraction = (offsetAnimation.value / maxW).fastCoerceIn(-1f, 1f)
                    with(density) {
                        3f.dp.toPx() * fraction.sign * EaseOut.transform(abs(fraction))
                    }
                }
            }

            val isLtr = LocalLayoutDirection.current == LayoutDirection.Ltr
            val animationScope = rememberCoroutineScope()

            val dampedDragAnimation = remember(animationScope, tabsCount) {
                DampedDragAnimation(
                    animationScope = animationScope,
                    initialValue = selectedIdx.toFloat(),
                    valueRange = 0f..(tabsCount - 1).toFloat(),
                    visibilityThreshold = 0.001f,
                    initialScale = 1f,
                    pressedScale = 64f / 48f
                )
            }

            LaunchedEffect(selectedIdx) {
                if (abs(dampedDragAnimation.pendingTargetValue - selectedIdx.toFloat()) > 0.01f) {
                    dampedDragAnimation.animateToValue(selectedIdx.toFloat())
                }
            }

            val interactiveHighlight = remember(animationScope, tabWidth, isLtr) {
                InteractiveHighlight(
                    animationScope = animationScope,
                    position = { size, _ ->
                        Offset(
                            if (isLtr) (dampedDragAnimation.value + 0.5f) * tabWidth + panelOffset
                            else size.width - (dampedDragAnimation.value + 0.5f) * tabWidth + panelOffset,
                            size.height / 2f
                        )
                    }
                )
            }

            fun xToContinuousValue(x: Float): Float {
                val localX = (x - innerPadPx).fastCoerceIn(0f, tabWidth * tabsCount)
                val slotFraction = localX / tabWidth
                val raw = if (isLtr) slotFraction - 0.5f else (tabsCount - 1) - (slotFraction - 0.5f)
                return raw.fastCoerceIn(0f, (tabsCount - 1).toFloat())
            }

            fun xToDiscreteIndex(x: Float): Int {
                val localX = (x - innerPadPx).fastCoerceIn(0f, tabWidth * tabsCount)
                val rawIndex = floor(localX / tabWidth).toInt().fastCoerceIn(0, tabsCount - 1)
                return if (isLtr) rawIndex else (tabsCount - 1) - rawIndex
            }

            val unifiedGestureModifier = Modifier.pointerInput(tabsCount, tabWidth, isLtr) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    latestOnInteractingChange(true)

                    var currentPos = down.position
                    var grabbed = false
                    var cancelled = false
                    val dragSlop = viewConfiguration.touchSlop * 0.45f

                    fun activateLensAt(pos: Offset) {
                        if (grabbed) return
                        grabbed = true
                        Haptics.impact(context)
                        interactiveHighlight.press(pos)
                        dampedDragAnimation.press()
                        dampedDragAnimation.updateValue(xToContinuousValue(pos.x))
                    }

                    val longPressJob = animationScope.launch {
                        delay(110L)
                        activateLensAt(currentPos)
                    }

                    try {
                        while (true) {
                            val event = awaitPointerEvent(PointerEventPass.Main)
                            val change = event.changes.fastFirstOrNull { it.id == down.id }
                            if (change == null) {
                                cancelled = true
                                break
                            }
                            change.consume()
                            currentPos = change.position
                            if (!change.pressed) {
                                break
                            }
                            if (!grabbed && (currentPos - down.position).getDistance() > dragSlop) {
                                longPressJob.cancel()
                                activateLensAt(currentPos)
                            }
                            if (grabbed) {
                                dampedDragAnimation.updateValue(xToContinuousValue(currentPos.x))
                                interactiveHighlight.move(currentPos)
                                val deltaX = currentPos.x - down.position.x
                                animationScope.launch {
                                    offsetAnimation.snapTo(deltaX.fastCoerceIn(-tabWidth, tabWidth))
                                }
                            }
                        }
                    } catch (t: Throwable) {
                        cancelled = true
                        if (t is CancellationException) throw t
                    } finally {
                        longPressJob.cancel()
                        latestOnInteractingChange(false)
                        if (grabbed) {
                            val targetIdx = xToDiscreteIndex(currentPos.x)
                            dampedDragAnimation.settleToValue(targetIdx.toFloat())
                            interactiveHighlight.release()
                            animationScope.launch {
                                offsetAnimation.animateTo(
                                    0f,
                                    spring(1f, 300f, 0.5f)
                                )
                            }
                            if (!cancelled && targetIdx != latestSelectedIdx) {
                                Haptics.impact(context)
                                latestOnSelectTab(tabs[targetIdx])
                            }
                        } else if (!cancelled) {
                            val tapIdx = xToDiscreteIndex(down.position.x)
                            if (tapIdx != latestSelectedIdx) {
                                Haptics.impact(context)
                                latestOnSelectTab(tabs[tapIdx])
                            } else {
                                latestOnReselectTab(tabs[tapIdx])
                            }
                        }
                    }
                }
            }

            val tabsRowContent: @Composable RowScope.() -> Unit = {
                tabs.forEach { tab ->
                    val isSelected = tab == selectedTab
                    LiquidBottomTab(label = tab.title) {
                        Box(contentAlignment = Alignment.TopEnd) {
                            Icon(
                                imageVector = if (isSelected) tab.selectedIcon else tab.unselectedIcon,
                                contentDescription = tab.title,
                                tint = baseContentColor,
                                modifier = Modifier.size(18.dp)
                            )
                            if (tab == MainTab.TASKS && hasTaskBadge) {
                                Box(
                                    modifier = Modifier
                                        .offset(x = 3.dp, y = (-1).dp)
                                        .size(5.dp)
                                        .clip(CircleShape)
                                        .background(palette.statusOrange)
                                )
                            }
                        }
                        Text(
                            text = tab.title,
                            color = baseContentColor,
                            maxLines = 1,
                            style = TextStyle(
                                fontSize = 10.sp,
                                lineHeight = 12.sp,
                                fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Medium,
                                platformStyle = PlatformTextStyle(includeFontPadding = false),
                                lineHeightStyle = LineHeightStyle(
                                    alignment = LineHeightStyle.Alignment.Center,
                                    trim = LineHeightStyle.Trim.Both
                                )
                            )
                        )
                    }
                }
            }

            // 统一手势外框，确保坐标对齐静态胶囊边界且垂直居中三层光学渲染
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(unifiedGestureModifier),
                contentAlignment = Alignment.CenterStart
            ) {
            // 第一层：主悬浮紧凑型液态玻璃胶囊（采样底层工作台/列表画面并施加高饱和透亮、模糊与圆周折射）
            Row(
                modifier = Modifier
                    .graphicsLayer {
                        translationX = panelOffset
                    }
                    .drawBackdrop(
                        backdrop = backdrop,
                        shape = { Capsule() },
                        effects = {
                            vibrancy()
                            blur(8f.dp.toPx())
                            lens(18f.dp.toPx(), 18f.dp.toPx())
                        },
                        highlight = { Highlight.Default },
                        shadow = {
                            Shadow(
                                radius = if (isLightTheme) 16.dp else 20.dp,
                                color = Color.Black.copy(alpha = if (isLightTheme) 0.14f else 0.42f)
                            )
                        },
                        layerBlock = {
                            val progress = dampedDragAnimation.pressProgress
                            val scale = lerp(1f, 1f + 12f.dp.toPx() / size.width, progress)
                            scaleX = scale
                            scaleY = scale
                        },
                        onDrawSurface = { drawRect(containerColor) }
                    )
                    .then(interactiveHighlight.modifier)
                    .height(54f.dp)
                    .fillMaxWidth()
                    .padding(3f.dp),
                verticalAlignment = Alignment.CenterVertically,
                content = tabsRowContent
            )

            // 第二层：隐藏的高亮着色镜像层（专供上方移动玻璃透镜采样放大后的高亮主题蓝内容）
            CompositionLocalProvider(
                LocalLiquidBottomTabScale provides {
                    lerp(1f, 1.18f, dampedDragAnimation.pressProgress)
                }
            ) {
                Row(
                    modifier = Modifier
                        .clearAndSetSemantics {}
                        .alpha(0f)
                        .layerBackdrop(tabsBackdrop)
                        .graphicsLayer {
                            translationX = panelOffset
                        }
                        .drawBackdrop(
                            backdrop = backdrop,
                            shape = { Capsule() },
                            effects = {
                                val progress = dampedDragAnimation.pressProgress
                                vibrancy()
                                blur(8f.dp.toPx())
                                lens(
                                    18f.dp.toPx() * progress,
                                    18f.dp.toPx() * progress
                                )
                            },
                            highlight = {
                                val progress = dampedDragAnimation.pressProgress
                                Highlight.Default.copy(alpha = progress)
                            },
                            onDrawSurface = { drawRect(containerColor) }
                        )
                        .then(interactiveHighlight.modifier)
                        .height(48f.dp)
                        .fillMaxWidth()
                        .padding(horizontal = 3f.dp)
                        .graphicsLayer(colorFilter = ColorFilter.tint(accentColor)),
                    verticalAlignment = Alignment.CenterVertically,
                    content = tabsRowContent
                )
            }

            // 第三层：悬浮色散液态放大镜胶囊（纯视觉与形变渲染层，手势由外层全宽统一捕获）
            Box(
                modifier = Modifier
                    .padding(horizontal = 3f.dp)
                    .graphicsLayer {
                        translationX =
                            if (isLtr) dampedDragAnimation.value * tabWidth + panelOffset
                            else size.width - (dampedDragAnimation.value + 1f) * tabWidth + panelOffset
                    }
                    .drawBackdrop(
                        backdrop = rememberCombinedBackdrop(backdrop, tabsBackdrop),
                        shape = { Capsule() },
                        effects = {
                            val progress = dampedDragAnimation.pressProgress
                            lens(
                                9f.dp.toPx() * progress,
                                13f.dp.toPx() * progress,
                                chromaticAberration = true
                            )
                        },
                        highlight = {
                            val progress = dampedDragAnimation.pressProgress
                            Highlight.Default.copy(alpha = progress)
                        },
                        shadow = {
                            val progress = dampedDragAnimation.pressProgress
                            Shadow(alpha = progress)
                        },
                        innerShadow = {
                            val progress = dampedDragAnimation.pressProgress
                            InnerShadow(
                                radius = 7f.dp * progress,
                                alpha = progress
                            )
                        },
                        layerBlock = {
                            scaleX = dampedDragAnimation.scaleX
                            scaleY = dampedDragAnimation.scaleY
                            val velocity = dampedDragAnimation.velocity / 10f
                            scaleX /= 1f - (velocity * 0.75f).fastCoerceIn(-0.2f, 0.2f)
                            scaleY *= 1f - (velocity * 0.25f).fastCoerceIn(-0.2f, 0.2f)
                        },
                        onDrawSurface = {
                            val progress = dampedDragAnimation.pressProgress
                            drawRect(
                                if (isLightTheme) Color.Black.copy(alpha = 0.08f)
                                else Color.White.copy(alpha = 0.11f),
                                alpha = 1f - progress
                            )
                            drawRect(Color.Black.copy(alpha = 0.03f * progress))
                        }
                    )
                    .height(48f.dp)
                    .fillMaxWidth(1f / tabsCount)
            )
            }
        }
    }
}
