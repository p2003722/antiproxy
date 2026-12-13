package top.pengyg.antiproxy.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

@Immutable
data class AgyPalette(
    val isDark: Boolean,
    val pageBackground: Color,
    val sheetBackground: Color,
    val surfaceGroup: Color,
    val surfaceMaterial: Color,
    val pillBackground: Color,
    val primaryText: Color,
    val secondaryText: Color,
    val tertiaryText: Color,
    val accentFill: Color,
    val onAccentText: Color,
    val divider: Color,
    val border: Color,
    val statusGreen: Color,
    val statusOrange: Color,
    val statusRed: Color
)

private val LightAgyPalette = AgyPalette(
    isDark = false,
    pageBackground = Color(0xFFFFFFFF),
    sheetBackground = Color(0xFFF6F6F7),
    surfaceGroup = Color(0xFFFFFFFF),
    surfaceMaterial = Color(0xF5F8F8FA),
    pillBackground = Color(0x0F000000),
    primaryText = Color(0xFF111111),
    secondaryText = Color(0xFF66666B),
    tertiaryText = Color(0xFF99999F),
    accentFill = Color(0xFF111111),
    onAccentText = Color(0xFFFFFFFF),
    divider = Color(0x14000000),
    border = Color(0x1A000000),
    statusGreen = Color(0xFF34C759),
    statusOrange = Color(0xFFFF9500),
    statusRed = Color(0xFFFF3B30)
)

private val DarkAgyPalette = AgyPalette(
    isDark = true,
    pageBackground = Color(0xFF0A0A0A),
    sheetBackground = Color(0xFF141416),
    surfaceGroup = Color(0xFF1E1E21),
    surfaceMaterial = Color(0xF51F1F23),
    pillBackground = Color(0x1FFFFFFF),
    primaryText = Color(0xFFF5F5F7),
    secondaryText = Color(0xFFA8A8AF),
    tertiaryText = Color(0xFF6E6E74),
    accentFill = Color(0xFFFFFFFF),
    onAccentText = Color(0xFF111111),
    divider = Color(0x1FFFFFFF),
    border = Color(0x26FFFFFF),
    statusGreen = Color(0xFF30D158),
    statusOrange = Color(0xFFFF9F0A),
    statusRed = Color(0xFFFF453A)
)

val LocalAgyPalette = staticCompositionLocalOf { LightAgyPalette }

@Composable
fun AgyRemoteTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit
) {
    val palette = if (darkTheme) DarkAgyPalette else LightAgyPalette
    val colorScheme = if (darkTheme) {
        darkColorScheme(
            primary = palette.accentFill,
            onPrimary = palette.onAccentText,
            background = palette.pageBackground,
            onBackground = palette.primaryText,
            surface = palette.sheetBackground,
            onSurface = palette.primaryText,
            surfaceVariant = palette.surfaceGroup,
            onSurfaceVariant = palette.secondaryText,
            error = palette.statusRed
        )
    } else {
        lightColorScheme(
            primary = palette.accentFill,
            onPrimary = palette.onAccentText,
            background = palette.pageBackground,
            onBackground = palette.primaryText,
            surface = palette.sheetBackground,
            onSurface = palette.primaryText,
            surfaceVariant = palette.surfaceGroup,
            onSurfaceVariant = palette.secondaryText,
            error = palette.statusRed
        )
    }

    CompositionLocalProvider(LocalAgyPalette provides palette) {
        MaterialTheme(
            colorScheme = colorScheme,
            content = content
        )
    }
}
