"""Render a GDSII file to PNG images with KLayout.

Inside the KLayout application (batch mode):
    klayout -zz -r render_gds.py -rd gds=<in.gds> -rd out=<full.png> \
            [-rd out_zoom=<zoom.png>] [-rd lyp=<layer properties>]
With the standalone Python package (pip install klayout):
    python render_gds.py --gds <in.gds> --out <full.png> [--out-zoom <zoom.png>] [--lyp <file>]
"""
import sys

if "--gds" not in sys.argv:             # KLayout application (-rd variables)
    import pya as lay                   # noqa: F401
    import pya as db
    _ARGS = {k: globals().get(k, "") for k in ("gds", "out", "out_zoom", "lyp")}
else:                                   # standalone pip package
    import argparse
    import klayout.db as db
    import klayout.lay as lay
    _ap = argparse.ArgumentParser()
    _ap.add_argument("--gds", required=True)
    _ap.add_argument("--out", required=True)
    _ap.add_argument("--out-zoom", dest="out_zoom", default="")
    _ap.add_argument("--lyp", default="")
    _ARGS = vars(_ap.parse_args())


import os  # noqa: E402


def render(gds, out, out_zoom="", lyp=""):
    view = lay.LayoutView()
    view.set_config("background-color", "#000000")
    view.set_config("grid-visible", "false")
    view.set_config("text-visible", "false")
    view.load_layout(os.path.abspath(gds))
    if lyp:
        view.load_layer_props(lyp)
    # hide marker layers that cover the whole die (prBoundary 235/4, area IDs 81/*)
    it = view.begin_layers()
    while not it.at_end():
        p = it.current()
        if p.source_layer in (235, 81):
            p.visible = False
            view.set_layer_properties(it, p)
        it.next()
    view.max_hier()
    view.zoom_fit()
    view.save_image(out, 2000, 2000)
    print(f"rendered {out}")
    if out_zoom:
        box = view.box()
        w, h, c = box.width(), box.height(), box.center()
        view.zoom_box(db.DBox(c.x - w * 0.04, c.y - h * 0.04, c.x + w * 0.04, c.y + h * 0.04))
        view.save_image(out_zoom, 2000, 2000)
        print(f"rendered {out_zoom}")


render(_ARGS["gds"], _ARGS["out"], _ARGS.get("out_zoom", ""), _ARGS.get("lyp", ""))
