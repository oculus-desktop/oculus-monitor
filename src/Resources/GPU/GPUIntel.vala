/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 *                         2025 Oculus Desktop
 */

public class Monitor.GPUIntel : IGPU, Object {

    public Gee.HashMap<string, HwmonTemperature> hwmon_temperatures { get; set; }

    public string hwmon_module_name { get; set; }

    public string driver_name { get; set; }

    public string name { get; set; }

    public string short_name { get; protected set; default = "Intel"; }

    public string pci_address { get; protected set; }

    // Integrated Intel graphics share system memory; discrete Arc cards are not told apart here
    public bool has_dedicated_memory { get; protected set; default = false; }

    public bool powered_off { get; protected set; default = false; }

    public string state_text { get; protected set; default = ""; }

    public int percentage { get; protected set; }

    public int memory_percentage { get; protected set; }

    public double memory_vram_used { get; protected set; }

    public double memory_vram_total { get; set; }

    public double temperature { get; protected set; }

    protected string sysfs_path { get; set; }

    public GPUIntel (Pci.Access pci_access, Pci.Dev pci_device) {
        name = pci_parse_name (pci_access, pci_device);
        name = "Intel® " + name;

        sysfs_path = pci_parse_sysfs_path (pci_access, pci_device);
        driver_name = pci_device.get_string_property (Pci.FILL_DRIVER);
        pci_address = pci_format_address (pci_device);
    }

    public void update_temperature () {
        // Integrated graphics have no sensor of their own on most systems; the CPU package sensor covers them
        temperature = 0;
    }

    public void update_memory_vram_used () {
        memory_vram_used = 0;
    }

    public void update_memory_vram_total () {
        memory_vram_total = 0;
    }

    public void update_memory_percentage () {
        memory_percentage = 0;
    }

    // Intel exposes no system-wide busy counter without privileges. The per-process DRM statistics gathered for
    // the Processes tab are summed instead (see GPURegistry), so this is the load caused by your own apps.
    public void update_percentage () {
        percentage = GPURegistry.get_total_percentage (pci_address);
    }

    public void update () {
        powered_off = get_sysfs_value (sysfs_path + "/power/runtime_status").strip () == "suspended";
        state_text = powered_off ? _("Powered off to save energy") : _("Active");
        update_temperature ();
        update_memory_vram_used ();
        update_memory_vram_total ();
        update_memory_percentage ();
        update_percentage ();
    }
}
