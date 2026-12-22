/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 elementary, Inc. (https://elementary.io)
 */

/**
 * The search of the process list. A process matches by name, command or pid, and so does every process of a group
 * whose name matches; a group stays while it or any of its processes match.
 */
public class Monitor.TreeViewFilter : GLib.Object {
    private string _needle = "";
    public string needle {
        get {
            return _needle;
        }
        set {
            _needle = value ?? "";
            filter.changed (DIFFERENT);
        }
    }

    public Gtk.CustomFilter filter { get; private set; }

    construct {
        filter = new Gtk.CustomFilter ((obj) => matches ((ProcessRowData) obj));
    }

    /* Wraps a list of rows so that only the matching ones are left */
    public Gtk.FilterListModel apply (GLib.ListModel model) {
        return new Gtk.FilterListModel (model, filter);
    }

    public bool matches (ProcessRowData row) {
        if (_needle == "") {
            return true;
        }

        if (row.is_group) {
            if (contains (row.name)) {
                return true;
            }
            var store = row.children_store;
            for (uint i = 0; store != null && i < store.get_n_items (); i++) {
                if (matches_process ((ProcessRowData) store.get_item (i))) {
                    return true;
                }
            }
            return false;
        }

        return matches_process (row) || contains (row.group_name);
    }

    private bool matches_process (ProcessRowData row) {
        return contains (row.name) || contains (row.cmd) || row.pid.to_string ().contains (_needle);
    }

    private bool contains (string? text) {
        return text != null && text.casefold ().contains (_needle.casefold ());
    }
}
