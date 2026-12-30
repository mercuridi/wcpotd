#!/usr/bin/env python3
"""Download Wikimedia Commons' Picture of the Day and apply it in Cinnamon."""

from __future__ import annotations

import datetime as dt
import fcntl
import html
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request

API = "https://commons.wikimedia.org/w/api.php"
USER_AGENT = "wcpotd/1.0 (personal wallpaper updater; contact via GitHub)"
WALLPAPER_DIR = Path("/usr/share/backgrounds/iotd")
LOGIN_WALLPAPER = Path("/usr/share/backgrounds/iotd/.current")
API_TIMEOUT = float(os.environ.get("WCPOTD_API_TIMEOUT", "30"))
DOWNLOAD_TIMEOUT = float(os.environ.get("WCPOTD_DOWNLOAD_TIMEOUT", "60"))


def request_json(params: dict[str, str]) -> dict:
    url = API + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=API_TIMEOUT) as response:
        return json.load(response)


def screen_width() -> int:
    override = os.environ.get("WCPOTD_WIDTH")
    if override:
        return max(1, int(override))
    try:
        result = subprocess.run(["xrandr", "--query"], capture_output=True, text=True, check=True)
    except (FileNotFoundError, subprocess.CalledProcessError) as exc:
        raise RuntimeError("Could not detect screen resolution (install x11-xserver-utils or set WCPOTD_WIDTH).") from exc
    displays = []
    for line in result.stdout.splitlines():
        if " connected" not in line:
            continue
        match = re.search(r"\b(\d+)x(\d+)\+(-?\d+)\+(-?\d+)", line)
        if match:
            width, height, x, y = map(int, match.groups())
            displays.append((x, y, width, height))
    if not displays:
        raise RuntimeError("No active display resolution found from xrandr.")
    left = min(x for x, _, _, _ in displays)
    right = max(x + width for x, _, width, _ in displays)
    return right - left


def potd_file(day: dt.date) -> str:
    page = f"Template:Potd/{day:%Y-%m-%d}"
    data = request_json({
        "action": "query", "format": "json", "prop": "images", "titles": page,
        "imlimit": "max", "redirects": "1",
    })
    pages = data.get("query", {}).get("pages", {})
    files = [image for p in pages.values() for image in p.get("images", [])
             if image.get("title", "").startswith("File:")]
    if not files:
        raise RuntimeError(f"Commons has no image listed for {day:%Y-%m-%d} yet.")
    # POTD templates can contain decorative images; prefer the first usable image.
    return files[0]["title"]


def clean_metadata(value: dict | None) -> str:
    if not value:
        return ""
    return html.unescape(re.sub(r"<[^>]*>", "", str(value.get("value", "")))).strip()


def publish_login_wallpaper(image_path: Path) -> None:
    """Publish a greeter-readable copy when the installer created its shared dir."""
    if not LOGIN_WALLPAPER.parent.is_dir():
        return
    if not os.access(LOGIN_WALLPAPER.parent, os.W_OK):
        raise RuntimeError(f"Cannot update LightDM wallpaper at {LOGIN_WALLPAPER}; rerun the installer.")
    fd, temp_name = tempfile.mkstemp(prefix=".wcpotd-current-", dir=LOGIN_WALLPAPER.parent)
    try:
        with os.fdopen(fd, "wb") as out, image_path.open("rb") as source:
            shutil.copyfileobj(source, out)
        os.chmod(temp_name, 0o644)
        os.replace(temp_name, LOGIN_WALLPAPER)
    finally:
        if os.path.exists(temp_name):
            os.unlink(temp_name)


def _update_locked(day: dt.date, apply_wallpaper: bool = True) -> Path:
    WALLPAPER_DIR.mkdir(parents=True, exist_ok=True)
    metadata_path = WALLPAPER_DIR / f"{day:%Y-%m-%d}.json"
    if metadata_path.is_file():
        try:
            saved = json.loads(metadata_path.read_text())
            cached_image = WALLPAPER_DIR / saved["image"]
            if cached_image.is_file():
                publish_login_wallpaper(cached_image)
                if apply_wallpaper:
                    subprocess.run(["gsettings", "set", "org.cinnamon.desktop.background", "picture-uri", cached_image.resolve().as_uri()], check=True)
                    subprocess.run(["gsettings", "set", "org.cinnamon.desktop.background", "picture-options", "zoom"], check=True)
                return cached_image
        except (KeyError, OSError, json.JSONDecodeError):
            pass
    file_title = potd_file(day)
    data = request_json({
        "action": "query", "format": "json", "prop": "imageinfo",
        "titles": file_title, "iiprop": "url|extmetadata", "iiurlwidth": str(screen_width()),
    })
    pages = data.get("query", {}).get("pages", {})
    page = next(iter(pages.values()), {})
    info = (page.get("imageinfo") or [{}])[0]
    image_url = info.get("thumburl") or info.get("url")
    if not image_url:
        raise RuntimeError(f"Commons did not return an image URL for {file_title}.")
    suffix = Path(urllib.parse.urlparse(image_url).path).suffix or ".jpg"
    image_path = WALLPAPER_DIR / f"{day:%Y-%m-%d}{suffix.lower()}"
    if not image_path.exists():
        req = urllib.request.Request(image_url, headers={"User-Agent": USER_AGENT})
        with urllib.request.urlopen(req, timeout=DOWNLOAD_TIMEOUT) as response:
            content = response.read()
        if not content:
            raise RuntimeError("Wikimedia returned an empty image.")
        fd, temp_name = tempfile.mkstemp(prefix=".wcpotd-", dir=WALLPAPER_DIR)
        try:
            with os.fdopen(fd, "wb") as out:
                out.write(content)
            os.chmod(temp_name, 0o644)
            os.replace(temp_name, image_path)
        finally:
            if os.path.exists(temp_name):
                os.unlink(temp_name)

    meta = info.get("extmetadata", {})
    record = {
        "date": day.isoformat(), "file": file_title,
        "commons_page": "https://commons.wikimedia.org/wiki/" + urllib.parse.quote(file_title.replace(" ", "_")),
        "artist": clean_metadata(meta.get("Artist")),
        "license": clean_metadata(meta.get("LicenseShortName")),
        "license_url": clean_metadata(meta.get("LicenseUrl")),
        "description": clean_metadata(meta.get("ImageDescription")),
        "image": image_path.name,
    }
    metadata_path.write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n")
    publish_login_wallpaper(image_path)
    if apply_wallpaper:
        uri = image_path.resolve().as_uri()
        subprocess.run(["gsettings", "set", "org.cinnamon.desktop.background", "picture-uri", uri], check=True)
        subprocess.run(["gsettings", "set", "org.cinnamon.desktop.background", "picture-options", "zoom"], check=True)
    return image_path


def update(day: dt.date, apply_wallpaper: bool = True) -> Path:
    WALLPAPER_DIR.mkdir(parents=True, exist_ok=True)
    lock_path = WALLPAPER_DIR / ".wcpotd.lock"
    with lock_path.open("a+") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        return _update_locked(day, apply_wallpaper)


def main() -> int:
    if sys.argv[1:] == ["--screen-width"]:
        try:
            print(screen_width())
            return 0
        except Exception as exc:
            print(f"wcpotd: {exc}", file=sys.stderr)
            return 1
    download_only = sys.argv[1:] == ["--download-only"]
    if sys.argv[1:] and not download_only:
        print("Usage: wcpotd.py [--download-only|--screen-width]", file=sys.stderr)
        return 2
    if download_only:
        try:
            image = update(dt.date.today(), apply_wallpaper=False)
        except Exception as exc:
            print(f"wcpotd: {exc}", file=sys.stderr)
            return 1
        print(f"wcpotd: prepared {image}")
        return 0
    if os.environ.get("XDG_CURRENT_DESKTOP", "").lower().find("cinnamon") < 0:
        print("wcpotd: Cinnamon session not detected; refusing to change the wallpaper.", file=sys.stderr)
        return 1
    try:
        image = update(dt.date.today())
    except Exception as exc:
        print(f"wcpotd: {exc}", file=sys.stderr)
        return 1
    print(f"wcpotd: set {image}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
