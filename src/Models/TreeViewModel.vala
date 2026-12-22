/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 */

/**
 * The rows of the process list: one row for every group (an app, a container, background work), each with the
 * processes of that group beneath it. The rows of the list model are Gtk.TreeListRows of ProcessRowData.
 */
public class Monitor.TreeViewModel : GLib.Object {

    public ProcessManager process_manager;

    public TreeViewFilter filtered { get; private set; }
    public Gtk.SingleSelection selection_model { get; private set; }

    public signal void added_first_row ();
    public signal void process_selected (Process process);
    // A group row was selected: there is no process to show or act on
    public signal void group_selected ();

    public Gtk.Sorter sorter {
        get {
            return sorted.sorter;
        }
        set {
            // each level, the groups and the processes in a group, is sorted by itself
            sorted.sorter = new Gtk.TreeListRowSorter (value);
        }
    }

    private GLib.ListStore groups_store;
    private Gtk.TreeListModel tree_model;
    private Gtk.SortListModel sorted;

    private Gee.Map<int, ProcessRowData> process_rows;
    private Gee.Map<string, ProcessRowData> group_rows;
    private ProcessGroupResolver resolver;

    construct {
        process_rows = new Gee.HashMap<int, ProcessRowData> ();
        group_rows = new Gee.HashMap<string, ProcessRowData> ();
        resolver = ProcessGroupResolver.get_default ();
        resolver.display_changed.connect (on_display_changed);

        filtered = new TreeViewFilter ();

        groups_store = new GLib.ListStore (typeof (ProcessRowData));
        tree_model = new Gtk.TreeListModel (filtered.apply (groups_store), false, false, (item) => {
            var row = (ProcessRowData) item;
            return row.is_group ? row.children_filtered : null;
        });
        sorted = new Gtk.SortListModel (tree_model, null);

        selection_model = new Gtk.SingleSelection (sorted) {
            autoselect = true
        };

        selection_model.notify["selected-item"].connect ((sender, property) => {
            var list_row = (Gtk.TreeListRow?) selection_model.get_selected_item ();
            // prevent passing null when there is no more processes left after filtering
            if (list_row == null) {
                return;
            }

            var row_data = (ProcessRowData) list_row.item;
            if (row_data.is_group) {
                group_selected ();
                return;
            }

            Process? process = process_manager.get_process (row_data.pid);
            if (process != null) {
                process_selected (process);
            }
        });

        process_manager = ProcessManager.get_default ();
        process_manager.process_added.connect ((process) => add_process (process));
        process_manager.process_removed.connect ((pid) => remove_process (pid));
        process_manager.updated.connect (update_model);

        Idle.add (() => { add_running_processes (); return false; });
    }

    public Gtk.StringSorter str_sorter (string column_name) {
        return new Gtk.StringSorter (new Gtk.PropertyExpression (typeof (ProcessRowData), null, column_name));
    }

    public Gtk.NumericSorter num_sorter (string column_name) {
        return new Gtk.NumericSorter (new Gtk.PropertyExpression (typeof (ProcessRowData), null, column_name)) {
            sort_order = Gtk.SortType.DESCENDING
        };
    }

    private void add_running_processes () {
        debug ("add_running_processes");
        var running_processes = process_manager.get_process_list ();
        foreach (var process in running_processes.values) {
            add_process (process);
        }
    }

    private ProcessRowData get_group_row (ProcessGroupInfo info) {
        var group = group_rows[info.key];
        if (group != null) {
            return group;
        }

        var display = resolver.display_for (info);
        group = new ProcessRowData () {
            is_group = true,
            icon = display.icon,
            name = display.name,
            tooltip = display.tooltip,
            group_key = info.key,
            cmd = "",
            children_store = new GLib.ListStore (typeof (ProcessRowData))
        };
        group.children_filtered = filtered.apply (group.children_store);

        groups_store.append (group);
        group_rows[info.key] = group;
        return group;
    }

    private void remove_from_group (ProcessRowData row) {
        var group = group_rows[row.group_key];
        if (group == null) {
            return;
        }

        uint pos;
        if (group.children_store.find (row, out pos)) {
            group.children_store.remove (pos);
        }

        if (group.children_store.get_n_items () == 0) {
            if (groups_store.find (group, out pos)) {
                groups_store.remove (pos);
            }
            group_rows.unset (row.group_key);
        }
    }

    private void put_in_group (ProcessRowData row, ProcessGroupInfo info) {
        var group = get_group_row (info);
        row.group_key = info.key;
        row.group_name = group.name;
        group.children_store.append (row);
    }

    private bool add_process (Process process) {
        if (process != null && !process_rows.has_key (process.stat.pid)) {
            debug ("Add process %d Parent PID: %d", process.stat.pid, process.stat.ppid);
            // add the process to the model
            var row = new ProcessRowData () {
                icon = process.icon,
                name = process.application_name,
                cpu = (int) process.cpu_percentage,
                gpu = (int) process.gpu_percentage,
                gpu_summary = process.gpu_summary,
                gpu_tooltip = process.gpu_tooltip,
                memory = process.mem_usage,
                pid = process.stat.pid,
                cmd = process.command
            };

            put_in_group (row, process.group_info);

            if (process_rows.size < 1) {
                added_first_row ();
            }
            // add the process to our cache of process_rows
            process_rows.set (process.stat.pid, row);
            return true;
        }
        return false;
    }

    private void update_model () {
        var cpu = new Gee.HashMap<string, double? > ();
        var memory = new Gee.HashMap<string, uint64? > ();
        var gpu = new Gee.HashMap<string, ProcessRowData> ();

        foreach (int pid in process_rows.keys.to_array ()) {
            Process? process = process_manager.get_process (pid);
            if (process == null) {
                continue;
            }
            var item = process_rows.get (pid);

            // moved to another cgroup since the last time
            if (process.group_info.key != item.group_key) {
                remove_from_group (item);
                put_in_group (item, process.group_info);
            }

            item.cpu = (int) process.cpu_percentage;
            item.gpu = (int) process.gpu_percentage;
            item.gpu_summary = process.gpu_summary;
            item.gpu_tooltip = process.gpu_tooltip;
            item.memory = process.mem_usage;

            // a group adds up what its processes use
            cpu[item.group_key] = (cpu[item.group_key] ?? 0) + process.cpu_percentage;
            memory[item.group_key] = (memory[item.group_key] ?? 0) + process.mem_usage;
            var busiest = gpu[item.group_key];
            if (item.gpu > 0 && (busiest == null || item.gpu > busiest.gpu)) {
                gpu[item.group_key] = item;
            }
        }

        foreach (var entry in group_rows.entries) {
            var group = entry.value;
            group.cpu = (int) (cpu[entry.key] ?? 0);
            group.memory = memory[entry.key] ?? 0;
            var busiest = gpu[entry.key];
            group.gpu = busiest != null ? busiest.gpu : 0;
            group.gpu_summary = busiest != null ? busiest.gpu_summary : "";
            group.gpu_tooltip = busiest != null ? busiest.gpu_tooltip : "";
        }

        // Searching: a group may have begun or stopped matching
        if (filtered.needle != "") {
            filtered.filter.changed (DIFFERENT);
        }
        sorted.sorter.changed (DIFFERENT);
    }

    private void on_display_changed (string key, GroupDisplay display) {
        // Every group that looks like this one, as instances of an app do
        foreach (var entry in group_rows.entries) {
            if (entry.key == key) {
                var group = entry.value;
                group.name = display.name;
                group.tooltip = display.tooltip;
                group.icon = display.icon;
                for (uint i = 0; i < group.children_store.get_n_items (); i++) {
                    ((ProcessRowData) group.children_store.get_item (i)).group_name = display.name;
                }
            }
        }
    }

    private void remove_process (int pid) {
        debug ("remove process %d from model".printf (pid));
        // if process rows has pid
        if (process_rows.has_key (pid)) {
            remove_from_group (process_rows.get (pid));
            process_rows.unset (pid);
        }
    }

    public void kill_process (int pid) {
        if (pid > 0) {
            var process = process_manager.get_process (pid);
            process.kill ();
            info ("Kill:%d", process.stat.pid);
        }
    }

    public void end_process (int pid) {
        if (pid > 0) {
            var process = process_manager.get_process (pid);
            process.end ();
            info ("End:%d", process.stat.pid);
        }
    }

}
