/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 */

public class Monitor.Appearance : Object {
    private static Gtk.CssProvider provider;

    public static void set_prefered_style () {
        provider = new Gtk.CssProvider ();
        provider.load_from_resource ("/com/oculusdesktop/monitor/application.css");

        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);

        var settings = Gtk.Settings.get_default ();
        update_style_provider (settings.gtk_interface_color_scheme);

        // The app's own styles follow the system between light and dark, as Granite's do
        settings.notify["gtk-interface-color-scheme"].connect (() => {
            update_style_provider (settings.gtk_interface_color_scheme);
        });
    }

    private static void update_style_provider (Gtk.InterfaceColorScheme color_scheme) {
        if (color_scheme == DARK) {
            provider.prefers_color_scheme = DARK;
        } else {
            provider.prefers_color_scheme = DEFAULT;
        }
    }
}
