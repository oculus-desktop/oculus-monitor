/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * The panel indicator against a fake Monitor on a session bus of the test's own.
 */

[CCode (cname = "g_assert_cmpint", cheader_filename = "glib.h")]
extern void assert_cmpint64 (int64 n1, CompareOperator cmp, int64 n2);

[DBus (name = "com.oculusdesktop.monitor")]
public class FakeMonitor : Object {
    [DBus (visible = false)]
    public int delay_ms = 0;
    [DBus (visible = false)]
    public int shown = 0;
    [DBus (visible = false)]
    public int quits = 0;

    public signal void update (ResourcesSerialized data);
    public signal void indicator_state (bool state);

    public void show_monitor () throws Error {
        Thread.usleep (delay_ms * 1000);
        AtomicInt.inc (ref shown);
    }

    public void quit_monitor () throws Error {
        Thread.usleep (delay_ms * 1000);
        AtomicInt.inc (ref quits);
    }
}

delegate bool Condition ();

void wait_for (Condition condition) {
    var deadline = get_monotonic_time () + 5 * TimeSpan.SECOND;
    while (!condition ()) {
        assert_cmpint64 (get_monotonic_time (), CompareOperator.LT, deadline);
        if (!MainContext.default ().iteration (false)) {
            Thread.usleep (1000);
        }
    }
}

void find_all (Gtk.Widget root, Type type, GenericArray<Gtk.Widget> found) {
    if (root.get_type ().is_a (type)) {
        found.add (root);
    }

    for (var child = root.get_first_child (); child != null; child = child.get_next_sibling ()) {
        find_all (child, type, found);
    }
}

/* Updates that leave a figure in the same range leave its style alone */
void test_percentage_style () {
    var widget = new Monitor.IndicatorWidgetPercentage ();
    var label = (Gtk.Label) widget.get_first_child ();
    int restyles = 0;
    label.notify["css-classes"].connect (() => restyles++);

    uint[] figures = { 10, 20, 85, 86, 95, 96, 30 };
    int[] changes = { 0, 0, 1, 0, 1, 0, 1 };
    for (int i = 0; i < figures.length; i++) {
        restyles = 0;
        var value = Value (typeof (uint));
        value.set_uint (figures[i]);
        widget.update_label (value);
        assert_cmpint (restyles.clamp (0, 1), CompareOperator.EQ, changes[i]);
        assert_cmpstr (label.label, CompareOperator.EQ, "%u%%".printf (figures[i]));
        assert_true (label.has_css_class (Granite.CssClass.NUMERIC));
        assert_true (label.has_css_class (Granite.CssClass.WARNING) == (figures[i] > 80 && figures[i] <= 90));
        assert_true (label.has_css_class (Granite.CssClass.ERROR) == (figures[i] > 90));
    }
}

/* A Monitor that is busy never holds up the panel: not at sign-in, not on its buttons */
void test_slow_monitor () {
    var settings = new Settings ("io.elementary.monitor.settings");
    settings.set_boolean ("indicator-state", true);
    settings.set_boolean ("indicator-cpu-state", true);

    var fake = new FakeMonitor ();
    var context = new MainContext ();
    var loop = new MainLoop (context);
    DBusConnection? bus = null;
    var ready = new AsyncQueue<string> ();
    var thread = new Thread<void> ("monitor", () => {
        context.push_thread_default ();
        try {
            bus = new DBusConnection.for_address_sync (BusType.SESSION.get_address_sync (),
                DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION);
            bus.register_object ("/com/oculusdesktop/monitor", fake);
            bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                new Variant ("(su)", "com.oculusdesktop.monitor", 0), null, DBusCallFlags.NONE, -1);
        } catch (Error e) {
            error (e.message);
        }
        ready.push ("ready");
        loop.run ();
    });
    ready.pop ();

    // Busy while the indicator sets itself up
    var busy = new IdleSource ();
    busy.set_callback (() => {
        ready.push ("busy");
        Thread.usleep (400 * 1000);
        return Source.REMOVE;
    });
    busy.attach (context);
    ready.pop ();

    var stall = new Test.Stall ();
    var indicator = new Monitor.Indicator ();
    wait_for (() => indicator.visible);
    assert_cmpint64 (stall.finish (50), CompareOperator.LT, Test.Stall.LIMIT_MS);

    var labels = new GenericArray<Gtk.Widget> ();
    find_all (indicator.get_display_widget (), typeof (Gtk.Label), labels);
    fake.update (ResourcesSerialized () { cpu_percentage = 42 });
    wait_for (() => ((Gtk.Label) labels[0]).label == "42%");

    var buttons = new GenericArray<Gtk.Widget> ();
    find_all (indicator.get_widget (), typeof (Wingpanel.PopoverMenuItem), buttons);
    fake.delay_ms = 400;
    stall = new Test.Stall ();
    ((Gtk.Button) buttons[0]).clicked ();
    wait_for (() => AtomicInt.get (ref fake.shown) == 1);
    ((Gtk.Button) buttons[1]).clicked ();
    wait_for (() => !indicator.visible);
    assert_cmpint (AtomicInt.get (ref fake.quits), CompareOperator.EQ, 1);
    assert_cmpint64 (stall.finish (50), CompareOperator.LT, Test.Stall.LIMIT_MS);

    fake.indicator_state (true);
    wait_for (() => indicator.visible);
    try {
        bus.close_sync ();
    } catch (Error e) {
        error (e.message);
    }
    wait_for (() => !indicator.visible);
    loop.quit ();
    thread.join ();
}

// Kept until the process ends: disposing of it waits half a minute for the shared connections
TestDBus test_bus;

int main (string[] args) {
    string[] kept = { "DISPLAY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR" };
    string?[] values = {};
    foreach (unowned var name in kept) {
        values += Environment.get_variable (name);
    }
    test_bus = new TestDBus (TestDBusFlags.NONE);
    test_bus.up ();
    for (var i = 0; i < kept.length; i++) {
        if (values[i] != null) {
            Environment.set_variable (kept[i], values[i], true);
        }
    }
    if (!Gtk.init_check ()) {
        test_bus.stop ();
        return 77;
    }
    /* Before warnings are fatal: Granite's style setup logs a deprecation warning of its own */
    Granite.init ();
    GLib.Test.init (ref args);
    Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);

    GLib.Test.add_func ("/indicator/percentage-style", test_percentage_style);
    GLib.Test.add_func ("/indicator/slow-monitor", test_slow_monitor);
    var status = GLib.Test.run ();

    try {
        Bus.get_sync (BusType.SESSION).exit_on_close = false;
    } catch (IOError e) {
        error (e.message);
    }
    test_bus.stop ();
    return status;
}
