"""KLayout batch script: render a GDSII file to PNG images.

klayout -zz -r render_gds.py -rd gds=<in.gds> -rd out=<full.png> \
        [-rd out_zoom=<zoom.png>] [-rd lyp=<layer properties>]
"""
import pya  # noqa: F401  (provided by KLayout)

gds = globals().get("gds")
out = globals().get("out")
out_zoom = globals().get("out_zoom", "")
lyp = globals().get("lyp", "")

view = pya.LayoutView()
view.set_config("background-color", "#000000")
view.set_config("grid-visible", "false")
view.set_config("text-visible", "false")
view.load_layout(gds, True)
if lyp:
    view.load_layer_props(lyp)
view.max_hier()
view.zoom_fit()
view.save_image(out, 2000, 2000)
print(f"rendered {out}")

if out_zoom:
    box = view.box()
    w, h = box.width(), box.height()
    c = box.center()
    zoom = pya.DBox(c.x - w * 0.06, c.y - h * 0.06, c.x + w * 0.06, c.y + h * 0.06)
    view.zoom_box(zoom)
    view.save_image(out_zoom, 2000, 2000)
    print(f"rendered {out_zoom}")
