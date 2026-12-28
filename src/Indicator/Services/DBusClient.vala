/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 */

[DBus (name = "com.oculusdesktop.monitor")]
public interface Monitor.DBusClientInterface : Object {
    public abstract async void quit_monitor () throws Error;
    public abstract async void show_monitor () throws Error;
    public signal void update (ResourcesSerialized data);
    public signal void indicator_state (bool state);
    public signal void indicator_cpu_state (bool state);
    public signal void indicator_cpu_frequency_state (bool state);
    public signal void indicator_cpu_temperature_state (bool state);
    public signal void indicator_memory_state (bool state);
    public signal void indicator_network_up_state (bool state);
    public signal void indicator_network_down_state (bool state);
    public signal void indicator_gpu_state (bool state);
    public signal void indicator_gpu_memory_state (bool state);
    public signal void indicator_gpu_temperature_state (bool state);

}

public class Monitor.DBusClient : Object {
    public DBusClientInterface ? interface = null;

    private static GLib.Once<DBusClient> instance;
    public static unowned DBusClient get_default () {
        return instance.once (() => { return new DBusClient (); });
    }

    public signal void monitor_vanished ();
    public signal void monitor_appeared ();
    // `interface` is there to be connected to; comes before the first monitor_appeared
    public signal void ready ();

    construct {
        follow.begin ();
    }

    private async void follow () {
        try {
            interface = yield Bus.get_proxy<DBusClientInterface> (
                BusType.SESSION,
                "com.oculusdesktop.monitor",
                "/com/oculusdesktop/monitor"
                );
        } catch (IOError e) {
            warning ("Monitor Indicator DBus: %s", e.message);
            return;
        }

        ready ();

        Bus.watch_name (
            BusType.SESSION,
            "com.oculusdesktop.monitor",
            BusNameWatcherFlags.NONE,
            () => monitor_appeared (),
            () => monitor_vanished ()
            );
    }
}
