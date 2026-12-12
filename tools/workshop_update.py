"""Update this mod's existing Workshop content using the logged-in Steam client."""
import ctypes as c
import os
from pathlib import Path
import re
import sys
import time

content = Path(sys.argv[1]).resolve()
install = Path(os.environ["DST_INSTALL_DIRECTORY"])
metadata = (content / "modinfo.lua").read_text()
version = re.search(r'^version\s*=\s*"([0-9.]+)"', metadata, re.M).group(1)
assert (content / "modmain.lua").is_file()
for name in ("pc_pal_sphere", "pc_ancient_sphere", "pc_pal_ration", "pc_pal_toolkit", "pc_pal_spiritfeed"):
    assert (content / "anim" / (name + ".zip")).is_file(), name
item = 3854783159
lib = c.CDLL(str(install / "bin64/lib64/libsteam_api.so"))
ptr, ui, ul, boolean, chars = c.c_void_p, c.c_uint32, c.c_uint64, c.c_bool, c.c_char_p


def fn(name, result, *types):
    function = getattr(lib, "SteamAPI_" + name)
    function.restype, function.argtypes = result, list(types)
    return function


class Submitted(c.Structure):
    _pack_ = 4
    _fields_ = [("code", ui), ("legal", boolean), ("id", ul)]


assert fn("Init", boolean)(), "Steam client unavailable"
try:
    utils = fn("SteamUtils_v010", ptr)()
    ugc = fn("SteamUGC_v016", ptr)()
    user = fn("SteamUser_v021", ptr)()
    assert utils and ugc and user
    assert fn("ISteamUtils_GetAppID", ui, ptr)(utils) == 322330
    assert fn("ISteamUser_BLoggedOn", boolean, ptr)(user), "Steam is offline"
    update = fn("ISteamUGC_StartItemUpdate", ul, ptr, ui, ul)(ugc, 322330, item)
    assert update and update != 2**64 - 1
    assert fn("ISteamUGC_SetItemContent", boolean, ptr, ul, chars)(ugc, update, os.fsencode(content))
    note = ("0.5.1：直接分配工种、岗位范围与禁伐区、木材目标与补种、伙伴定位、独立落地模型。\n"
            "Direct job assignment, work areas and protected trees, wood targets and replanting, companion locator, custom ground models.")
    call = fn("ISteamUGC_SubmitItemUpdate", ul, ptr, ul, chars)(ugc, update, note.encode())
    assert call
    failed, result = boolean(), Submitted()
    done = fn("ISteamUtils_IsAPICallCompleted", boolean, ptr, ul, ptr)
    deadline = time.monotonic() + 180
    while not done(utils, call, c.byref(failed)):
        assert time.monotonic() < deadline, "Workshop upload timed out"
        time.sleep(.2)
    assert not failed.value, "Steam API call failed"
    assert fn("ISteamUtils_GetAPICallResult", boolean, ptr, ul, ptr, c.c_int, c.c_int, ptr)(
        utils, call, c.byref(result), c.sizeof(result), 3404, c.byref(failed))
    assert not failed.value and result.code == 1 and result.id == item, (result.code, result.id)
    assert not result.legal, "Steam Workshop agreement requires acceptance"
    print("Workshop updated:", item, "version", version, flush=True)
finally:
    fn("Shutdown", None)()
