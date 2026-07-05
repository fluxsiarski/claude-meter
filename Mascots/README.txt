CLAUDE METER — MASCOTS DROP FOLDER
==================================

Put your mascot images here, then they'll show in the widget (and rotate over time).

HOW TO USE
1) Drop one or more PNG files into this folder.
   - Transparent background works best.
   - Pixel-art is fine — it's kept crisp (no blurring).
   - Any number of images is OK (up to 12).
2) Tell Claude "import the mascots" (or run the script yourself):
      cd path/to/claude-meter
      bash import_mascots.sh
3) Rebuild / re-run the widget.

WHAT HAPPENS
- The script copies each image into the widget's asset library as
  mascot1, mascot2, mascot3, ...
- The widget randomly shows one, changing about every 20 minutes.
- If this folder is empty, the widget draws a little pixel robot instead.

NOTE
- File names here don't matter; the script numbers them in alphabetical order.
- Re-running the script replaces the previous set (old mascotN are cleared first).
