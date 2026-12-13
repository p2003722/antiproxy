package top.pengyg.antiproxy.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import top.pengyg.antiproxy.model.ProxyProtocolType
import top.pengyg.antiproxy.ui.theme.LocalAgyPalette

/**
 * 断网或代理隧道异常卡片（中性排版 + 单色主行动按钮）
 */
@Composable
fun LoadErrorCard(
    errorText: String,
    protocolType: ProxyProtocolType,
    onOpenSettings: () -> Unit,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier
) {
    val palette = LocalAgyPalette.current

    Column(
        modifier = modifier
            .padding(horizontal = 24.dp)
            .widthIn(max = 328.dp)
            .shadow(elevation = 16.dp, shape = RoundedCornerShape(22.dp), ambientColor = Color.Black.copy(alpha = 0.14f))
            .clip(RoundedCornerShape(22.dp))
            .background(palette.surfaceMaterial)
            .border(0.75.dp, palette.border, RoundedCornerShape(22.dp))
            .padding(22.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(7.dp)
                    .clip(CircleShape)
                    .background(palette.statusRed)
            )
            Text(
                text = "连接受阻",
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                letterSpacing = 1.0.sp,
                color = palette.secondaryText
            )
        }

        Text(
            text = "无法连接至远程工作台",
            fontSize = 17.sp,
            fontWeight = FontWeight.SemiBold,
            color = palette.primaryText
        )

        Text(
            text = errorText,
            fontSize = 12.5.sp,
            lineHeight = 18.sp,
            color = palette.secondaryText
        )

        if (protocolType == ProxyProtocolType.Direct) {
            Text(
                text = "当前处于系统直连模式。若本机未开启全局代理，请导入机场节点后重试。",
                fontSize = 12.sp,
                lineHeight = 17.sp,
                color = palette.tertiaryText
            )
        }

        Row(
            modifier = Modifier.padding(top = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(
                text = "配置代理节点",
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                color = palette.onAccentText,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.accentFill)
                    .clickable { onOpenSettings() }
                    .padding(horizontal = 16.dp, vertical = 9.dp)
            )

            Text(
                text = "重试",
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = palette.primaryText,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(palette.pillBackground)
                    .clickable { onRetry() }
                    .padding(horizontal = 16.dp, vertical = 9.dp)
            )
        }
    }
}
