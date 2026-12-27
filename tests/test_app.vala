/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// Monitor's window over the real processes of the test run. The only processes it signals are ones started here.

using Monitor;

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

MonitorApp app;

void spin_until (owned SourceFunc done) {
    var deadline = get_monotonic_time () + 30 * TimeSpan.SECOND;
    while (!done ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        MainContext.default ().iteration (false);
        Thread.usleep (1000);
    }
}

Gtk.Widget[] find (Gtk.Widget from, Type type) {
    Gtk.Widget[] found = {};
    if (from.get_type ().is_a (type)) {
        found += from;
    }
    for (var child = from.get_first_child (); child != null; child = child.get_next_sibling ()) {
        foreach (var widget in find (child, type)) {
            found += widget;
        }
    }
    return found;
}

void test_texts () {
    var settings = MonitorApp.settings;
    assert_cmpstr (Utils.Temperature.format (settings, 100.0), CompareOperator.EQ, "100\u00b0C");
    settings.set_string (Utils.Temperature.KEY, "fahrenheit");
    assert_cmpstr (Utils.Temperature.format (settings, 100.0, 1), CompareOperator.EQ, "212.0\u00b0F");
    settings.reset (Utils.Temperature.KEY);

    assert_cmpstr (Utils.Strings.format_frequency (800), CompareOperator.EQ, "800 Mhz");
    assert_cmpstr (Utils.Strings.format_frequency (3500), CompareOperator.EQ, "3.50 Ghz");
    assert_cmpstr (Utils.Strings.beautify (" Intel(R) Core(TM) <x> "), CompareOperator.EQ, "Intel® Core™ &lt;x&gt;");

    assert_cmpstr (ProcessUtils.sanitize_commandline ("/usr/bin/foo --bar"), CompareOperator.EQ, "/usr/bin/foo");
    assert_cmpstr (ProcessUtils.sanitize_commandline ("bash script.sh"), CompareOperator.EQ, "bash script.sh");
    assert_cmpstr (ProcessUtils.sanitize_commandline (null), CompareOperator.EQ, "");

    assert_null (ARMPartDecoder.decode_arm_model (null, 1));
    assert_null (ARMPartDecoder.decode_arm_model (0, 0));
    assert_true (ARMPartDecoder.decode_arm_model (0x41, 0xd03).contains ("Cortex-A53"));
}

// Which heading a process is listed under, from its control group
void test_groups () {
    var app = ProcessGroupInfo.parse ("0::/user.slice/app.slice/app-gnome-org.gnome.Maps-1234.scope\n");
    assert_cmpint (app.kind, CompareOperator.EQ, GroupKind.APP);
    assert_cmpstr (app.app_id, CompareOperator.EQ, "org.gnome.Maps");

    var id = string.nfill (64, 'a');
    var container = ProcessGroupInfo.parse ("0::/user.slice/libpod-" + id + ".scope\n");
    assert_cmpint (container.kind, CompareOperator.EQ, GroupKind.CONTAINER);
    assert_cmpstr (container.container_id, CompareOperator.EQ, id);

    var system = ProcessGroupInfo.parse ("0::/system.slice/sshd.service\n");
    assert_cmpint (system.kind, CompareOperator.EQ, GroupKind.BACKGROUND_SYSTEM);
    var mine = ProcessGroupInfo.parse ("0::/user.slice/user-%u.slice/session.scope\n".printf ((uint) Posix.getuid ()));
    assert_cmpint (mine.kind, CompareOperator.EQ, GroupKind.BACKGROUND_USER);
    assert_cmpstr (ProcessGroupInfo.unescape ("a\\x2db"), CompareOperator.EQ, "a-b");
}

ProcessRowData? row_of (ProcessView view, int pid) {
    var model = view.treeview_model.selection_model;
    for (uint i = 0; i < model.get_n_items (); i++) {
        var tree_row = (Gtk.TreeListRow) model.get_item (i);
        var data = (ProcessRowData) tree_row.item;
        if (data.is_group) {
            tree_row.expanded = true;
        } else if (data.pid == pid) {
            return data;
        }
    }
    return null;
}

uint position_of (ProcessView view, int pid) {
    var model = view.treeview_model.selection_model;
    for (uint i = 0; i < model.get_n_items (); i++) {
        var data = (ProcessRowData) ((Gtk.TreeListRow) model.get_item (i)).item;
        if (!data.is_group && data.pid == pid) {
            return i;
        }
    }
    assert_not_reached ();
}

void test_window () {
    MonitorApp.settings.set_int ("update-time", 1);
    Subprocess child;
    try {
        child = new Subprocess (SubprocessFlags.NONE, "sleep", "600");
    } catch (Error e) {
        error (e.message);
    }
    var pid = int.parse (child.get_identifier ());

    var window = new MainWindow (app);
    window.present ();
    var view = window.process_view;

    spin_until (() => row_of (view, pid) != null);
    assert_cmpstr (row_of (view, pid).cmd.strip (), CompareOperator.EQ, "sleep 600");

    // Search by PID leaves that process, under its heading
    view.treeview_model.filtered.needle = pid.to_string ();
    spin_until (() => row_of (view, pid) != null);
    assert_null (row_of (view, Posix.getpid ()));
    view.treeview_model.filtered.needle = "no such process";
    spin_until (() => view.treeview_model.selection_model.get_n_items () == 0);
    view.treeview_model.filtered.needle = "";
    spin_until (() => row_of (view, pid) != null);

    // The refresh timer fills in the system page and the status bar
    var stack = (Gtk.Stack) find (window, typeof (Gtk.Stack))[0];
    stack.visible_child_name = "system_view";
    var bar = (Statusbar) find (window, typeof (Statusbar))[0];
    spin_until (() => {
        foreach (var label in find (bar, typeof (Gtk.Label))) {
            if (((Gtk.Label) label).label.has_suffix ("%")) {
                return true;
            }
        }
        return false;
    });
    assert_cmpstr (MonitorApp.settings.get_string ("opened-view"), CompareOperator.EQ, "system_view");
    stack.visible_child_name = "process_view";

    // Shut Down asks first, and only then ends the process
    view.treeview_model.selection_model.selected = position_of (view, pid);
    view.activate_action ("process.end", null);
    var dialog = open_dialog ();
    assert_true ("sleep" in dialog.primary_text);
    assert_nonnull (view.treeview_model.process_manager.get_process (pid));
    dialog.response (Gtk.ResponseType.ACCEPT);
    var ended = false;
    child.wait_async.begin (null, () => ended = true);
    spin_until (() => ended);
    assert_true (child.get_if_signaled ());
    assert_cmpint (child.get_term_sig (), CompareOperator.EQ, Posix.Signal.TERM);

    // And it leaves the list
    spin_until (() => row_of (view, pid) == null);
    window.destroy ();
}

Granite.MessageDialog open_dialog () {
    Granite.MessageDialog? dialog = null;
    var toplevels = Gtk.Window.get_toplevels ();
    for (uint i = 0; i < toplevels.get_n_items (); i++) {
        var candidate = toplevels.get_item (i) as Granite.MessageDialog;
        if (candidate != null && candidate.visible) {
            dialog = candidate;
        }
    }
    assert_nonnull (dialog);
    return dialog;
}

// A sleep of the test's own, and whether it has exited
class Sleeper {
    public Subprocess process;
    public int pid;
    public bool exited = false;

    public Sleeper () {
        try {
            process = new Subprocess (SubprocessFlags.NONE, "sleep", "31417");
        } catch (Error e) {
            error (e.message);
        }
        pid = int.parse (process.get_identifier ());
        process.wait_async.begin (null, () => exited = true);
    }
}

void spin_for (TimeSpan span) {
    var deadline = get_monotonic_time () + span;
    spin_until (() => get_monotonic_time () >= deadline);
}

// The dialog acts on the process it names, whatever is selected by the time it is answered
void test_dialog_target () {
    var named = new Sleeper ();
    var other = new Sleeper ();

    var window = new MainWindow (app);
    window.present ();
    var view = window.process_view;
    // Nothing but these two is listed, so nothing else can be selected and signalled
    view.treeview_model.filtered.needle = "sleep 31417";
    spin_until (() => row_of (view, named.pid) != null && row_of (view, other.pid) != null);

    view.treeview_model.selection_model.selected = position_of (view, named.pid);
    view.activate_action ("process.kill", null);
    var dialog = open_dialog ();
    view.treeview_model.selection_model.selected = position_of (view, other.pid);
    dialog.response (Gtk.ResponseType.ACCEPT);

    spin_until (() => named.exited || other.exited);
    spin_for (TimeSpan.SECOND / 2);
    assert_false (other.exited);
    assert_true (named.exited);
    assert_cmpint (named.process.get_term_sig (), CompareOperator.EQ, Posix.Signal.KILL);

    // The named process exits while the dialog is open: accepting then does nothing
    named = new Sleeper ();
    spin_until (() => row_of (view, named.pid) != null);
    view.treeview_model.selection_model.selected = position_of (view, named.pid);
    view.activate_action ("process.end", null);
    dialog = open_dialog ();
    named.process.force_exit ();
    spin_until (() => named.exited && row_of (view, named.pid) == null);
    view.treeview_model.selection_model.selected = position_of (view, other.pid);
    dialog.response (Gtk.ResponseType.ACCEPT);
    spin_for (TimeSpan.SECOND / 2);
    assert_false (other.exited);

    other.process.force_exit ();
    spin_until (() => other.exited);
    window.destroy ();
}

int main (string[] args) {
    Test.init (ref args);
    // Criticals are not fatal here: the whole application runs where there is no journal, disk service or GPU
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR);
    if (Environment.find_program_in_path ("dbus-daemon") == null) {
        return 77;
    }

    // A session bus of the test's own, for the application to register on. Starting one forgets the display.
    var display = Environment.get_variable ("DISPLAY");
    var wayland = Environment.get_variable ("WAYLAND_DISPLAY");
    var runtime = Environment.get_variable ("XDG_RUNTIME_DIR");
    var bus = new TestDBus (TestDBusFlags.NONE);
    bus.up ();
    if (display != null) {
        Environment.set_variable ("DISPLAY", display, true);
    }
    if (wayland != null) {
        Environment.set_variable ("WAYLAND_DISPLAY", wayland, true);
    }
    if (runtime != null) {
        Environment.set_variable ("XDG_RUNTIME_DIR", runtime, true);
    }
    if (!Gtk.init_check ()) {
        bus.stop ();
        return 77;
    }

    app = new MonitorApp (false);
    try {
        app.register ();
    } catch (Error e) {
        error (e.message);
    }

    Test.add_func ("/texts", test_texts);
    Test.add_func ("/groups", test_groups);
    Test.add_func ("/window", test_window);
    Test.add_func ("/dialog-target", test_dialog_target);
    var status = Test.run ();
    // Not down(): that waits for the session connection, which the application keeps
    bus.stop ();
    return status;
}
