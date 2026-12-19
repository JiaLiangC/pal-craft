"""Select a GL renderer for the disposable Xvfb display, never a desktop X server."""
from pathlib import Path
import os
import re
import shutil
import subprocess


def software(renderer):
    return any(word in renderer.lower() for word in ("llvmpipe", "softpipe", "swrast", "software rasterizer"))


def from_log(path):
    with path.open(errors="replace") as stream:
        for line in stream:
            if "]: GL_RENDERER:" in line:
                return line.split("GL_RENDERER:", 1)[1].strip()
    raise RuntimeError(f"No GL_RENDERER in {path}")


def client_prefix(repo, env):
    """Return argv for runuser; GL settings apply to the game client alone."""
    mode = env.get("PALCRAFT_QA_RENDERER", "auto")
    if mode not in {"auto","gpu","software"}:
        raise ValueError("PALCRAFT_QA_RENDERER must be auto, gpu or software")
    base = ["runuser","-u","jialiang","--","env"]
    cpu = [*base, "LIBGL_ALWAYS_SOFTWARE=1"]
    if mode == "software":
        return cpu
    local = repo / ".tmp/virtualgl/opt/VirtualGL/bin/vglrun"
    runner = env.get("PALCRAFT_VGLRUN") or (str(local) if local.is_file() else shutil.which("vglrun"))
    device = env.get("PALCRAFT_QA_GPU", "egl0")
    if not re.fullmatch(r"egl[0-9]+",device):
        raise ValueError("GPU must be an offscreen EGL device, e.g. egl0")
    if runner and shutil.which("glxinfo"):
        path = Path(runner).resolve()
        options = ["-u","LIBGL_ALWAYS_SOFTWARE","VGL_LOGO=0","VGL_FPS=60"]
        if path.parts[-4:] == ("opt","VirtualGL","bin","vglrun"):
            # A locally extracted official deb does not register its shared libraries.
            lib = path.parents[3] / "usr/lib"
            if (lib/"libvglfaker.so").is_file():
                options.append(f"LD_LIBRARY_PATH={lib}:{env['LD_LIBRARY_PATH']}")
        gpu = [*base,*options,str(path),"-d",device,"-c","proxy"]
        try:
            probe = subprocess.run([*gpu, "glxinfo", "-B"], env=env, timeout=10,
                                   text=True, capture_output=True, check=True)
            match = re.search(r"OpenGL renderer string: (.+)",probe.stdout)
            if match and not software(match[1]):
                print(f"QA GL probe {device}: {match[1]}",flush=True)
                return gpu
        except (OSError, subprocess.SubprocessError) as error:
            print(f"Offscreen GL probe failed: {error}",flush=True)
    if mode == "gpu":
        raise RuntimeError("No usable VirtualGL/EGL renderer for QA")
    print("QA GL: using isolated software fallback",flush=True)
    return cpu
