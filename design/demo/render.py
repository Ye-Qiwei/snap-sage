"""Renders the mock demo video (docs/media/demo.mp4) by stepping the page's clock frame by frame.

  pip install playwright pillow && playwright install chromium   # ffmpeg must be on PATH
  python3 design/demo/render.py stills 7 13 18.5   -> design/demo/stills/*.jpg, to check single frames
  python3 design/demo/render.py video              -> docs/media/demo.mp4 and demo.gif

The picture is an illustration, not camera footage: the video shows how the app behaves.
Set CHROME_PATH to use an installed Chrome instead of Playwright's Chromium.
"""
import base64
import io
import os
import subprocess
import sys

from PIL import Image

from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
ICON = os.path.join(REPO, "ComposeCoach", "Assets.xcassets", "AppIcon.appiconset", "AppIcon.png")
MEDIA = os.path.join(REPO, "docs", "media")
W, H, FPS = 720, 1280, 30
SCENES = [("intro", 0.0, 2.6), ("main", 2.6, 25.6), ("outro", 25.6, 28.5)]


def build_page():
    html = open(os.path.join(HERE, "mock.template.html")).read()
    buf = io.BytesIO()
    Image.open(ICON).resize((256, 256), Image.LANCZOS).save(buf, "PNG")
    html = html.replace("__ICON__", base64.b64encode(buf.getvalue()).decode())
    path = os.path.join(HERE, "mock.html")
    with open(path, "w") as f:
        f.write(html)
    return path


def open_page(p):
    chrome = os.environ.get("CHROME_PATH")
    browser = p.chromium.launch(executable_path=chrome or None, args=["--force-color-profile=srgb"])
    page = browser.new_page(viewport={"width": W, "height": H}, device_scale_factor=1)
    page.goto("file://" + build_page())
    page.wait_for_timeout(500)
    return browser, page


def frame(page, t):
    page.evaluate(f"window.render({t:.4f})")
    return page.screenshot(type="jpeg", quality=92)


def stills(times):
    os.makedirs(os.path.join(HERE, "stills"), exist_ok=True)
    with sync_playwright() as p:
        browser, page = open_page(p)
        for t in times:
            with open(os.path.join(HERE, "stills", f"t{t:05.1f}.jpg"), "wb") as f:
                f.write(frame(page, t))
        browser.close()


def video():
    parts = []
    with sync_playwright() as p:
        browser, page = open_page(p)
        for name, start, end in SCENES:
            out = os.path.join(HERE, f"part_{name}.mp4")
            tmp = os.path.join(HERE, f"part_{name}.tmp.mp4")
            cmd = ["ffmpeg", "-y", "-loglevel", "error", "-f", "image2pipe", "-framerate", str(FPS), "-c:v", "mjpeg",
                   "-i", "-", "-c:v", "libx264", "-crf", "20", "-preset", "veryfast", "-pix_fmt", "yuv420p",
                   "-r", str(FPS), tmp]
            proc = subprocess.Popen(cmd, stdin=subprocess.PIPE)
            n = int(round((end - start) * FPS))
            for i in range(n):
                proc.stdin.write(frame(page, start + i / FPS))
            proc.stdin.close()
            if proc.wait() != 0:
                raise SystemExit(f"ffmpeg failed on {name}")
            os.replace(tmp, out)
            parts.append(out)
            print(name, n, "frames")
        browser.close()
    listing = os.path.join(HERE, "parts.txt")
    with open(listing, "w") as f:
        for part in parts:
            f.write(f"file '{part}'\n")
    os.makedirs(MEDIA, exist_ok=True)
    mp4 = os.path.join(MEDIA, "demo.mp4")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0", "-i", listing,
                    "-c", "copy", "-movflags", "+faststart", mp4], check=True)
    for part in parts + [listing]:
        os.remove(part)
    gif_filter = ("fps=12,scale=360:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];"
                  "[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", mp4, "-vf", gif_filter,
                    os.path.join(MEDIA, "demo.gif")], check=True)
    print("docs/media/demo.mp4 and demo.gif done")


if __name__ == "__main__":
    if sys.argv[1] == "stills":
        stills([float(x) for x in sys.argv[2:]])
    else:
        video()
