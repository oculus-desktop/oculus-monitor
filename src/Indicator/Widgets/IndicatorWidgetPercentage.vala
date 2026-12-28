/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 */

public class Monitor.IndicatorWidgetPercentage : Monitor.IndicatorWidget {
    construct {
        label.width_chars = 4;
    }

    public override void update_label (Value value) {
        uint percentage = value.get_uint ();

        label.label = "%u%%".printf (percentage);

        // Adding or removing a class the label already has, or lacks, changes nothing and restyles nothing
        set_level (Granite.CssClass.ERROR, percentage > 90);
        set_level (Granite.CssClass.WARNING, percentage > 80 && percentage <= 90);
    }

    private void set_level (string css_class, bool on) {
        if (on) {
            label.add_css_class (css_class);
        } else {
            label.remove_css_class (css_class);
        }
    }
}
