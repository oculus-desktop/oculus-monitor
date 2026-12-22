/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 elementary, Inc. (https://elementary.io)
 */

/* This class holds data from Process class to use in the ColumnView. A row is a process, or a group of processes */
public class Monitor.ProcessRowData : GLib.Object {
    public Icon icon { get; set; }
    public string name { get; set; }
    public int cpu { get; set; }
    public int gpu { get; set; }
    public string gpu_summary { get; set; default = ""; }
    public string gpu_tooltip { get; set; default = ""; }
    public uint64 memory { get; set; }
    public int pid { get; set; }
    public string cmd { get; set; }
    public string tooltip { get; set; default = ""; }
    public Gee.HashMap<string, Binding> bindings = new Gee.HashMap<string, Binding> ();

    // A group row holds the processes of one app, container or background group
    public bool is_group { get; set; }
    // The group a process row is in
    public string group_key { get; set; default = ""; }
    public string group_name { get; set; default = ""; }
    public GLib.ListStore? children_store;
    public Gtk.FilterListModel? children_filtered;
}
