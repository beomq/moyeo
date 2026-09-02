from __future__ import annotations

from pathlib import Path
from typing import Final

from PIL import Image, ImageDraw, ImageFont

from tool.store_graphics import (
    CardPlacement,
    paste_card,
    rounded_screenshot,
    vertical_gradient,
)

ROOT: Final = Path(__file__).resolve().parents[1]
FONT_BOLD: Final = ROOT / "assets" / "fonts" / "SUIT-Bold.ttf"
FONT_SEMIBOLD: Final = ROOT / "assets" / "fonts" / "SUIT-SemiBold.ttf"
PLAY_STORE_ICON: Final = ROOT / "AppIcons" / "playstore.png"


def render_feature_graphic() -> Image.Image:
    """Render the required 1024x500 Google Play feature graphic."""
    canvas = vertical_gradient((1024, 500))
    draw = ImageDraw.Draw(canvas)
    draw.ellipse((700, -170, 1040, 170), fill=(218, 224, 255))
    draw.ellipse((360, 350, 600, 590), fill=(229, 233, 255))

    icon_card = Image.new("RGB", (300, 300), "white")
    icon = (
        Image.open(PLAY_STORE_ICON)
        .convert("RGBA")
        .resize((236, 236), Image.Resampling.LANCZOS)
    )
    icon_card.paste(icon, (32, 32), icon)
    icon_card = rounded_screenshot(icon_card, (300, 300), 68)
    paste_card(canvas, icon_card, CardPlacement(x=72, y=100, radius=68))

    headline_font = ImageFont.truetype(str(FONT_BOLD), 42)
    body_font = ImageFont.truetype(str(FONT_SEMIBOLD), 23)
    chip_font = ImageFont.truetype(str(FONT_SEMIBOLD), 18)
    draw.multiline_text(
        (430, 105),
        "여행의 모든 순간을\n한곳에",
        font=headline_font,
        fill=(16, 24, 40),
        spacing=4,
    )
    draw.multiline_text(
        (430, 235),
        "일정부터 경비·사진·멤버 관리까지",
        font=body_font,
        fill=(82, 92, 116),
    )
    chip_x = 430
    for label, width in (("일정 관리", 112), ("경비 정산", 112), ("사진 공유", 112)):
        draw.rounded_rectangle(
            (chip_x, 305, chip_x + width, 351),
            radius=23,
            fill=(248, 249, 255),
            outline=(79, 70, 229),
            width=2,
        )
        draw.multiline_text(
            (chip_x + width // 2, 328),
            label,
            font=chip_font,
            fill=(79, 70, 229),
            anchor="mm",
            align="center",
        )
        chip_x += width + 14
    return canvas
