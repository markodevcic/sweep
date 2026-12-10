# dmgbuild settings for the Sweep disk image, used by scripts/make-dmg.sh:
#   dmgbuild -s scripts/dmg-settings.py -D app=<Sweep.app> -D background=<tiff> -D icon=<icns> "<volume name>" <out.dmg>
# Icon centres match the drop target and arrow drawn by scripts/DMGBackground.swift.
import os.path

app = defines["app"]
appname = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
hide_extension = [appname]
icon = defines.get("icon")
background = defines["background"]

# Frame including the title bar; the background is 660 × 460.
window_rect = ((200, 200), (660, 488))
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = "icon-view"
show_icon_preview = False
include_icon_view_settings = True
arrange_by = None
icon_size = 128
text_size = 13
# Finder labels are black on picture backgrounds, so both fall into a dark shadow drawn
# under each icon: no names in the window, and the usual highlighted name when selected.
label_pos = "bottom"
icon_locations = {appname: (170, 210), "Applications": (490, 210)}
