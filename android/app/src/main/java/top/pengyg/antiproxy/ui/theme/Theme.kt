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
    val surfaceElevated: Color,
    val pillBackground: Color,
    val primaryText: Color,
    val secondaryText: Color,
    val tertiaryText: Color,
    val accentFill: Color,
    val onAccentText: Color,
    val brandAccent: Color,
    val brandAccentSoft: Color,
    val userBubbleBg: Color,
    val userBubbleText: Color,
    val divider: Color,
    val border: Color,
    val statusGreen: Color,
    val statusOrange: Color,
    val statusRed: Color
)

private val LightAgyPalette = AgyPalette(
    isDark = false,
    pageBackground = Color(0xFFFFFFFF),
    sheetBackground = Color(0xFFF5F6F8),
    surfaceGroup = Color(0xFFFFFFFF),
    surfaceMaterial = Color(0xFFF3F4F6),
    surfaceElevated = Color(0xFFF3F4F6),
    pillBackground = Color(0xFFF1F2F5),
    primaryText = Color(0xFF111318),
    secondaryText = Color(0xFF59606E),
    tertiaryText = Color(0xFF8C93A1),
    accentFill = Color(0xFF111318),
    onAccentText = Color(0xFFFFFFFF),
    brandAccent = Color(0xFF2563EB),
    brandAccentSoft = Color(0x162563EB),
    userBubbleBg = Color(0xFFF0F2F5),
    userBubbleText = Color(0xFF111318),
    divider = Color(0x12111318),
    border = Color(0x1A111318),
    statusGreen = Color(0xFF16A34A),
    statusOrange = Color(0xFFD97706),
    statusRed = Color(0xFFDC2626)
)

private val DarkAgyPalette = AgyPalette(
    isDark = true,
    pageBackground = Color(0xFF111113),
    sheetBackground = Color(0xFF17171A),
    surfaceGroup = Color(0xFF202024),
    surfaceMaterial = Color(0xFF1C1C1F),
    surfaceElevated = Color(0xFF232327),
    pillBackground = Color(0xFF222226),
    primaryText = Color(0xFFF2F2F4),
    secondaryText = Color(0xFF98989F),
    tertiaryText = Color(0xFF68686F),
    accentFill = Color(0xFFF2F2F4),
    onAccentText = Color(0xFF111113),
    brandAccent = Color(0xFF4F8BFF),
    brandAccentSoft = Color(0x244F8BFF),
    userBubbleBg = Color(0xFF2B2B2F),
    userBubbleText = Color(0xFFF2F2F4),
    divider = Color(0xFF27272B),
    border = Color(0xFF323237),
    statusGreen = Color(0xFF22C55E),
    statusOrange = Color(0xFFF59E0B),
    statusRed = Color(0xFFEF4444)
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
            primary = palette.brandAccent,
            onPrimary = Color.White,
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
            primary = palette.brandAccent,
            onPrimary = Color.White,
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
