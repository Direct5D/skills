#!/usr/bin/env python3
"""Non-installing, non-executing capability inventory; selected routes need smoke tests."""
import argparse
import importlib.util
import json
import os
import platform
import shutil
from pathlib import Path

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--workspace", default=".")
    a = p.parse_args()
    workspace = Path(a.workspace).expanduser().resolve()
    commands = ["python3", "python", "node", "npm", "blender", "inkscape", "potrace", "gimp", "krita", "chromium", "google-chrome", "firefox", "magick", "ffmpeg"]
    executables = {name: shutil.which(name) for name in commands}
    app_names = ["Blender", "Inkscape", "GIMP", "Krita", "Figma", "Google Chrome", "Firefox"]
    app_paths = {}
    if platform.system() == "Darwin":
        for name in app_names:
            app_paths[name] = [str(x) for base in [Path("/Applications"), Path.home()/ "Applications"] if (x := base / (name + ".app")).is_dir()]
    if platform.system() == "Windows":
        paths = {"Blender": "Blender Foundation", "Inkscape": "Inkscape", "GIMP": "GIMP 3", "Krita": "Krita (x64)", "Figma": "Figma"}
        for app, directory in paths.items():
            app_paths[app] = [str(x) for var in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA") if os.environ.get(var) and (x := Path(os.environ[var])/directory).is_dir()]
    modules = {}
    for name in ["PIL", "cv2", "svgwrite", "svgpathtools", "cairosvg", "playwright", "numpy"]:
        try:
            modules[name] = importlib.util.find_spec(name) is not None
        except (ImportError, ValueError):
            modules[name] = False
    js = {}
    for name in ["p5", "three", "playwright", "puppeteer"]:
        js[name] = next((str(x) for parent in (workspace, *workspace.parents) if (x := parent/"node_modules"/name/"package.json").is_file()), None)
    print(json.dumps({
        "platform": platform.system(), "workspace": str(workspace), "executables": executables,
        "app_paths": app_paths, "python_modules": modules, "js_local_packages": js,
        "note": "Presence signals only. Verify relevant rendering and inspection paths. Discover native image generation, browser tools, connected skills/MCPs and authorized external services separately through the actual host. No credentials checked."
    }, indent=2))
if __name__ == "__main__":
    main()
