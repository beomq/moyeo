# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow>=11,<13"]
# ///
#
# ─── How to run ───
# uv run --with "pillow>=11,<13" -m tool.generate_store_screenshots

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Final

from PIL import Image

from tool.store_feature_graphic import render_feature_graphic
from tool.store_graphics import (
    CardPlacement,
    draw_header,
    paste_card,
    rounded_screenshot,
    save_rgb_png,
    vertical_gradient,
)


@dataclass(frozen=True, slots=True)
class ScreenshotSpec:
    source_name: str
    output_name: str
    headline: str
    alt_text: str
    capture_bottom: int = 2868


ROOT: Final = Path(__file__).resolve().parents[1]
SOURCE_DIR: Final = ROOT / "portfolio" / "screens"
OUTPUT_DIR: Final = ROOT / "store-assets"

SPECS: Final = (
    ScreenshotSpec(
        "01-trip-list.png",
        "01-all-trips.png",
        "여행의 시작부터\n추억까지 한곳에",
        "진행 중인 도쿄 여행과 지난 여행을 함께 보여주는 여행 목록",
    ),
    ScreenshotSpec(
        "02-dashboard.png",
        "02-trip-dashboard.png",
        "여행 정보를\n한눈에 확인하세요",
        "날씨와 환율, 멤버, 공금 현황을 보여주는 여행 대시보드",
    ),
    ScreenshotSpec(
        "03-schedule.png",
        "03-schedule.png",
        "시간별 일정으로\n동선을 놓치지 않게",
        "사진과 이동 시간을 포함한 도쿄 여행 일정 타임라인",
        2400,
    ),
    ScreenshotSpec(
        "04-wishlist.png",
        "04-wishlist.png",
        "위시리스트로\n준비물도 빠짐없이",
        "선물과 여행 준비물을 정리한 여행 위시리스트",
    ),
    ScreenshotSpec(
        "05-expenses.png",
        "05-expenses.png",
        "복잡한 여행 경비도\n정산까지 한눈에",
        "실시간 환율과 멤버별 받을 금액을 보여주는 경비 정산",
    ),
    ScreenshotSpec(
        "07-member-permissions.png",
        "06-member-permissions.png",
        "멤버별 권한으로\n여행 정보를 안전하게",
        "여행장과 메이트, 게스트 권한을 관리하는 멤버 화면",
    ),
)


def render_app_store(spec: ScreenshotSpec) -> Image.Image:
    """Render one 6.9-inch App Store screenshot."""
    source = Image.open(SOURCE_DIR / spec.source_name).crop(
        (0, 0, 1320, spec.capture_bottom)
    )
    canvas = vertical_gradient((1320, 2868))
    draw_header(canvas, spec.headline, 64)
    card_height = round(1140 * source.height / source.width)
    card_y = max(391, (360 + 2868 - card_height) // 2)
    card = rounded_screenshot(source, (1140, card_height), 52)
    paste_card(canvas, card, CardPlacement(x=90, y=card_y, radius=52))
    return canvas


def render_google_play(spec: ScreenshotSpec) -> Image.Image:
    """Render one 9:16 Google Play phone screenshot."""
    source = Image.open(SOURCE_DIR / spec.source_name).crop(
        (0, 190, 1320, spec.capture_bottom)
    )
    canvas = vertical_gradient((1080, 1920))
    draw_header(canvas, spec.headline, 50)
    card_height = round(740 * source.height / source.width)
    card_y = max(400, (330 + 1920 - card_height) // 2)
    card = rounded_screenshot(source, (740, card_height), 38)
    paste_card(canvas, card, CardPlacement(x=170, y=card_y, radius=38))
    return canvas


def main() -> None:
    """Generate both localized store screenshot sets and their alt text."""
    app_store_dir = OUTPUT_DIR / "app-store" / "ko-KR"
    google_play_dir = OUTPUT_DIR / "google-play" / "ko-KR"
    for directory in (app_store_dir, google_play_dir):
        directory.mkdir(parents=True, exist_ok=True)
        for stale in directory.glob("*.png"):
            stale.unlink()
    manifest: list[dict[str, str]] = []
    for spec in SPECS:
        app_store_path = app_store_dir / spec.output_name
        google_play_path = google_play_dir / spec.output_name
        save_rgb_png(render_app_store(spec), app_store_path)
        save_rgb_png(render_google_play(spec), google_play_path)
        manifest.append(
            {
                "file": spec.output_name,
                "headline": spec.headline.replace("\n", " "),
                "altText": spec.alt_text,
            }
        )
    manifest_path = OUTPUT_DIR / "ko-KR-manifest.json"
    _ = manifest_path.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    save_rgb_png(
        render_feature_graphic(),
        OUTPUT_DIR / "google-play" / "feature-graphic.png",
    )
    _ = (OUTPUT_DIR / "google-play" / "feature-graphic-alt.txt").write_text(
        "Moyeo 앱 아이콘과 일정 관리, 경비 정산, 사진 공유 기능 소개\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
