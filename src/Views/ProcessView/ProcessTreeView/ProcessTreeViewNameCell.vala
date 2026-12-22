/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 elementary, Inc. (https://elementary.io)
 */

public class Monitor.ProcessTreeViewNameCell : Granite.Box {
    private Gtk.TreeExpander expander;
    private Gtk.Image icon;
    private Gtk.Label label;
    private ProcessRowData? row_data;
    private Binding[] bindings = {};

    public ProcessTreeViewNameCell () {
        Object (
            orientation: Gtk.Orientation.HORIZONTAL,
            child_spacing: Granite.Box.Spacing.HALF
        );
    }

    construct {
        icon = new Gtk.Image.from_icon_name ("application-x-executable") {
            pixel_size = 16
        };

        label = new Gtk.Label (Utils.NO_DATA);

        var content = new Granite.Box (HORIZONTAL, Granite.Box.Spacing.HALF);
        content.append (icon);
        content.append (label);

        expander = new Gtk.TreeExpander () {
            child = content
        };

        append (expander);
    }

    public void bind (Gtk.TreeListRow list_row) {
        expander.list_row = list_row;
        row_data = (ProcessRowData) list_row.item;

        // groups are renamed when Podman answers, so follow the row
        bindings = {
            row_data.bind_property ("name", label, "label", SYNC_CREATE),
            row_data.bind_property ("icon", icon, "gicon", SYNC_CREATE),
            row_data.bind_property ("tooltip", this, "tooltip-text", SYNC_CREATE)
        };
        if (row_data.is_group) {
            label.add_css_class ("heading");
        }
    }

    public void unbind () {
        foreach (var binding in bindings) {
            binding.unbind ();
        }
        bindings = {};
        expander.list_row = null;
        label.remove_css_class ("heading");
        row_data = null;
    }
}
