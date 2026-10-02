#!/usr/bin/env python3
import os
from PIL import Image, ImageDraw

SOURCE_IMAGE = "/home/rameshx99/.gemini/antigravity-ide/brain/90fb0533-fb96-4c18-9d10-11612929c30a/admin_full_icon_1790798215328.jpg"
WORKSPACE = "/home/rameshx99/ramesh/pixel_art_admin"

def make_rounded(im, radius_ratio=0.2):
    w, h = im.size
    radius = int(min(w, h) * radius_ratio)
    mask = Image.new("L", (w * 4, h * 4), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, w * 4 - 1, h * 4 - 1), radius=radius * 4, fill=255)
    mask = mask.resize((w, h), Image.Resampling.LANCZOS)
    
    result = im.convert("RGBA").copy()
    result.putalpha(mask)
    return result

def main():
    src = Image.open(SOURCE_IMAGE).convert("RGBA")
    print(f"Loaded source image {src.size}")

    # 1. Master asset
    assets_dir = os.path.join(WORKSPACE, "assets/icons")
    os.makedirs(assets_dir, exist_ok=True)
    master_path = os.path.join(assets_dir, "app_icon.png")
    src.resize((1024, 1024), Image.Resampling.LANCZOS).save(master_path, "PNG")
    print(f"Saved {master_path}")

    # 2. Web icons
    web_icons_dir = os.path.join(WORKSPACE, "web/icons")
    os.makedirs(web_icons_dir, exist_ok=True)
    
    src.resize((512, 512), Image.Resampling.LANCZOS).convert("RGB").save(
        os.path.join(web_icons_dir, "Icon-512.png"), "PNG"
    )
    src.resize((192, 192), Image.Resampling.LANCZOS).convert("RGB").save(
        os.path.join(web_icons_dir, "Icon-192.png"), "PNG"
    )

    # Maskable icons (standard with 10% safe zone padding)
    for size, name in [(512, "Icon-maskable-512.png"), (192, "Icon-maskable-192.png")]:
        canvas = Image.new("RGBA", (size, size), (17, 19, 24, 255))
        inner_size = int(size * 0.82)
        offset = (size - inner_size) // 2
        inner = src.resize((inner_size, inner_size), Image.Resampling.LANCZOS)
        canvas.paste(inner, (offset, offset), inner)
        canvas.save(os.path.join(web_icons_dir, name), "PNG")
        print(f"Saved {name}")

    # 3. Web favicon
    # 48x48 rounded favicon for crisp look in browser tabs
    fav = make_rounded(src.resize((64, 64), Image.Resampling.LANCZOS), radius_ratio=0.22)
    fav_path = os.path.join(WORKSPACE, "web/favicon.png")
    fav.save(fav_path, "PNG")
    print(f"Saved {fav_path}")

    # 4. Android mipmap icons
    android_res = os.path.join(WORKSPACE, "android/app/src/main/res")
    mipmap_sizes = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, size in mipmap_sizes.items():
        target_dir = os.path.join(android_res, folder)
        os.makedirs(target_dir, exist_ok=True)
        # Rounded launcher icon
        icon = make_rounded(src.resize((size, size), Image.Resampling.LANCZOS), radius_ratio=0.18)
        target_file = os.path.join(target_dir, "ic_launcher.png")
        icon.save(target_file, "PNG")
        print(f"Saved {target_file} ({size}x{size})")

    print("All icons successfully generated!")

if __name__ == "__main__":
    main()
