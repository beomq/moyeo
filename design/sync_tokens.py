#!/usr/bin/env python3
"""
Moyeo Design Token Synchronizer
Bidirectional pipeline between Flutter/Web Codebase and pen.dev (.pen) design system.

Usage:
  python3 design/sync_tokens.py check      # Compare code tokens vs pen.dev tokens
  python3 design/sync_tokens.py pen2code   # Apply pen.dev tokens into Flutter AppTheme
  python3 design/sync_tokens.py code2pen   # Reverse-extract Flutter tokens into pen.dev
"""

import sys
import json
import re
import os

PEN_PATH = "/Users/beomseok/Desktop/프로젝트/trip/design/moyeo_design_system.pen"
FLUTTER_THEME_PATH = "/Users/beomseok/Desktop/프로젝트/trip/apps/mobile/lib/core/theme/app_theme.dart"
FLUTTER_SPACING_PATH = "/Users/beomseok/Desktop/프로젝트/trip/apps/mobile/lib/core/theme/app_spacing.dart"

def load_pen_variables():
    with open(PEN_PATH, "r", encoding="utf-8") as f:
        doc = json.load(f)
    return doc.get("variables", {})

def extract_flutter_colors():
    colors = {}
    with open(FLUTTER_THEME_PATH, "r", encoding="utf-8") as f:
        content = f.read()

    matches = re.findall(r"static const Color (\w+) = Color\(0xFF([0-9A-Fa-f]{6})\);", content)
    for name, hex_val in matches:
        colors[name] = f"#{hex_val.upper()}"
    return colors

def extract_flutter_spacings():
    spacings = {}
    with open(FLUTTER_SPACING_PATH, "r", encoding="utf-8") as f:
        content = f.read()
    matches = re.findall(r"static const double (\w+) = (\d+);", content)
    for name, val in matches:
        spacings[name] = int(val)
    return spacings

def check_sync():
    print("=== [Moyeo Design System Token Sync Status] ===")
    pen_vars = load_pen_variables()
    flutter_colors = extract_flutter_colors()
    flutter_spacings = extract_flutter_spacings()

    token_mapping = {
        "--primary": "primary",
        "--secondary": "secondary",
        "--background": "background",
        "--surface": "surface",
        "--text-primary": "textPrimary",
        "--text-secondary": "textSecondary",
        "--text-light": "textLight",
        "--border": "border",
        "--border-dark": "borderDark",
        "--primary-light": "primaryLight",
        "--cat-background": "catBackground",
        "--danger": "danger",
        "--warning": "warning",
        "--info": "info",
        "--success": "success",
        "--danger-light": "dangerLight",
        "--warning-light": "warningLight",
        "--info-light": "infoLight",
        "--success-light": "successLight",
        "--kakao-yellow": "kakaoYellow",
        "--kakao-text": "kakaoText",
        "--live": "live",
        "--upcoming": "upcoming",
    }

    print("\n[Color Tokens Check]")
    all_matched = True
    for pen_k, flutter_k in token_mapping.items():
        pen_entry = pen_vars.get(pen_k, {})
        pen_val = pen_entry.get("value", "N/A") if isinstance(pen_entry, dict) else pen_entry
        flutter_val = flutter_colors.get(flutter_k, "N/A")

        status = "✅ MATCH" if str(pen_val).upper() == str(flutter_val).upper() else "❌ DIFF"
        if status == "❌ DIFF":
            all_matched = False
        print(f"{status:8} | {pen_k:18} (pen: {pen_val}) <---> {flutter_k:16} (flutter: {flutter_val})")

    print("\n[Spacing Tokens Check (4px Grid)]")
    spacing_keys = ["s2", "s4", "s6", "s8", "s10", "s12", "s14", "s16", "s20", "s24", "s32"]
    for sp in spacing_keys:
        pen_k = f"--spacing-{sp}"
        pen_entry = pen_vars.get(pen_k, {})
        pen_val = pen_entry.get("value", "N/A") if isinstance(pen_entry, dict) else pen_entry
        flutter_val = flutter_spacings.get(sp, "N/A")
        status = "✅ MATCH" if str(pen_val) == str(flutter_val) else "❌ DIFF"
        if status == "❌ DIFF":
            all_matched = False
        print(f"{status:8} | {pen_k:18} (pen: {pen_val}) <---> AppSpacing.{sp:8} (flutter: {flutter_val})")

    if all_matched:
        print("\n🎉 100% PERFECT FIDELITY: All design tokens are strictly synchronized between Flutter and pen.dev!")
    else:
        print("\n⚠️ Tokens have differences.")
    return all_matched

def pen_to_code():
    print("=== [Applying pen.dev tokens into Flutter Codebase] ===")
    pen_vars = load_pen_variables()
    with open(FLUTTER_THEME_PATH, "r", encoding="utf-8") as f:
        content = f.read()

    token_mapping = {
        "primary": "--primary",
        "secondary": "--secondary",
        "background": "--background",
        "surface": "--surface",
        "textPrimary": "--text-primary",
        "textSecondary": "--text-secondary",
        "textLight": "--text-light",
        "border": "--border",
        "borderDark": "--border-dark",
        "primaryLight": "--primary-light",
        "catBackground": "--cat-background",
        "danger": "--danger",
        "warning": "--warning",
        "info": "--info",
        "success": "--success",
        "dangerLight": "--danger-light",
        "warningLight": "--warning-light",
        "infoLight": "--info-light",
        "successLight": "--success-light",
        "kakaoYellow": "--kakao-yellow",
        "kakaoText": "--kakao-text",
        "live": "--live",
        "upcoming": "--upcoming",
    }

    updated_count = 0
    for flutter_k, pen_k in token_mapping.items():
        if pen_k in pen_vars:
            val = pen_vars[pen_k].get("value", "") if isinstance(pen_vars[pen_k], dict) else pen_vars[pen_k]
            hex_val = str(val).lstrip("#").upper()
            if len(hex_val) == 6:
                pattern = rf"(static const Color {flutter_k} = Color\(0xFF)[0-9A-Fa-f]{{6}}(\);)"
                replacement = rf"\g<1>{hex_val}\g<2>"
                new_content = re.sub(pattern, replacement, content)
                if new_content != content:
                    content = new_content
                    updated_count += 1
                    print(f"Updated Flutter {flutter_k} -> #{hex_val}")

    with open(FLUTTER_THEME_PATH, "w", encoding="utf-8") as f:
        f.write(content)
    print(f"\nDone! {updated_count} tokens synced into Flutter codebase.")

if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "check"
    if cmd == "check":
        check_sync()
    elif cmd == "pen2code":
        pen_to_code()
    else:
        print(f"Unknown command: {cmd}")
