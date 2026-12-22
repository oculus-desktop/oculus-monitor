/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 */

public class Monitor.IndicatorWidgetTemperature : Monitor.IndicatorWidget {
    private double celsius = 0;

    construct {
        label.width_chars = 5;
        Indicator.settings.changed[Utils.Temperature.KEY].connect (show);
    }

    public override void update_label (Value value) {
        // Kept as sent, in degrees Celsius with the decimals, so that Fahrenheit is converted from the precise value
        celsius = value.get_double ();
        show ();
    }

    private void show () {
        label.label = Utils.Temperature.format (Indicator.settings, celsius);
    }
}
