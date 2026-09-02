from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
from typing import Final

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT: Final = Path(__file__).resolve().parents[1]
FONT_BOLD: Final = ROOT / "assets" / "fonts" / "SUIT-Bold.ttf"
FONT_SEMIBOLD: Final = ROOT / "assets" / "fonts" / "SUIT-SemiBold.ttf"


@dataclass(frozen=True, slots=True)
class CardPlacement:
    x: int
    y: int
    radius: int


def vertical_gradient(size: tuple[int, int]) -> Image.Image:
    """Create the shared Moyeo store-listing background."""
    width, height = size
    top = (235, 239, 255)
    bottom = (250, 251, 255)
    image = Image.new("RGB", size)
    draw = ImageDraw.Draw(image)
    for y in range(height):
        ratio = y / max(height - 1, 1)
        color = (
            round(top[0] + (bottom[0] - top[0]) * ratio),
            round(top[1] + (bottom[1] - top[1]) * ratio),
            round(top[2] + (bottom[2] - top[2]) * ratio),
        )
        draw.line((0, y, width, y), fill=color)
    return image


def rounded_screenshot(
    source: Image.Image,
    size: tuple[int, int],
    radius: int,
) -> Image.Image:
    """Resize a screenshot and clip it to a rounded opaque card."""
    source_ratio = source.width / source.height
    target_ratio = size[0] / size[1]
    if source_ratio > target_ratio:
        crop_width = round(source.height * target_ratio)
        left = (source.width - crop_width) // 2
        focused = source.crop((left, 0, left + crop_width, source.height))
    else:
        crop_height = round(source.width / target_ratio)
        top = (source.height - crop_height) // 2
        focused = source.crop((0, top, source.width, top + crop_height))
    resized = focused.resize(size, Image.Resampling.LANCZOS).convert("RGB")
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size[0] - 1, size[1] - 1),
        radius=radius,
        fill=255,
    )
    card = Image.new("RGBA", size, (255, 255, 255, 0))
    card.paste(resized, mask=mask)
    return card


def paste_card(
    canvas: Image.Image,
    card: Image.Image,
    placement: CardPlacement,
) -> None:
    """Paste a softly elevated screenshot card onto the canvas."""
    shadow_mask = Image.new("L", canvas.size, 0)
    ImageDraw.Draw(shadow_mask).rounded_rectangle(
        (
            placement.x,
            placement.y + 18,
            placement.x + card.width - 1,
            placement.y + card.height + 17,
        ),
        radius=placement.radius,
        fill=90,
    )
    shadow = Image.new("RGBA", canvas.size, (31, 41, 78, 0))
    shadow.putalpha(shadow_mask.filter(ImageFilter.GaussianBlur(radius=30)))
    canvas.paste(shadow, (0, 0), shadow)
    canvas.paste(
        card,
        (placement.x, placement.y),
        card if card.mode == "RGBA" else None,
    )


def draw_header(
    canvas: Image.Image,
    headline: str,
    headline_size: int,
) -> None:
    """Draw a consistent Korean marketing header."""
    draw = ImageDraw.Draw(canvas)
    label_font = ImageFont.truetype(str(FONT_SEMIBOLD), 30)
    headline_font = ImageFont.truetype(str(FONT_BOLD), headline_size)
    center_x = canvas.width // 2
    draw.multiline_text(
        (center_x, 38),
        "MOYEO",
        font=label_font,
        fill=(79, 70, 229),
        anchor="ma",
        align="center",
        spacing=6,
    )
    draw.multiline_text(
        (center_x, 112),
        headline,
        font=headline_font,
        fill=(16, 24, 40),
        anchor="ma",
        align="center",
        spacing=5,
    )


def save_rgb_png(image: Image.Image, path: Path) -> None:
    """Save an opaque optimized PNG."""
    path.parent.mkdir(parents=True, exist_ok=True)
    image.convert("RGB").save(path, format="PNG", optimize=True)
