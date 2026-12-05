/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/** One row per GPU the selected process is using; hidden when it uses none. */
public class Monitor.ProcessInfoGPU : Gtk.Box {
    private Gtk.Box rows;

    construct {
        orientation = Gtk.Orientation.VERTICAL;
        spacing = 6;
        margin_top = 12;
        visible = false;

        var title = new Gtk.Label (_("Graphics")) {
            halign = Gtk.Align.START
        };
        title.add_css_class (Granite.STYLE_CLASS_H4_LABEL);

        rows = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);

        append (title);
        append (rows);
    }

    public void update (Process process) {
        Gtk.Widget? child;
        while ((child = rows.get_first_child ()) != null) {
            rows.remove (child);
        }

        if (process.gpu_usages.size == 0) {
            visible = false;
            return;
        }

        foreach (var usage in process.gpu_usages) {
            var name_label = new Gtk.Label (usage.gpu_name) {
                halign = Gtk.Align.START,
                hexpand = true,
                ellipsize = Pango.EllipsizeMode.END
            };

            var detail_label = new Gtk.Label (
                _("%.0f%% busy · %s").printf (usage.utilization, format_size (usage.memory_bytes, FormatSizeFlags.IEC_UNITS))
            ) {
                halign = Gtk.Align.END
            };
            detail_label.add_css_class (Granite.CssClass.DIM);

            var bar = new Gtk.LevelBar.for_interval (0, 100) {
                value = usage.utilization.clamp (0, 100)
            };

            var row = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
            var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            line.append (name_label);
            line.append (detail_label);
            row.append (line);
            row.append (bar);
            rows.append (row);
        }

        visible = true;
    }
}
