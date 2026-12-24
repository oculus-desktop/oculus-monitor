/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 */

public interface Monitor.IGPU : Object {

    public abstract Gee.HashMap<string, HwmonTemperature> hwmon_temperatures { get; set; }

    public abstract string hwmon_module_name { get; protected set; }

    public abstract string driver_name { get; protected set; }

    public abstract string name { get; protected set; }

    /** "Intel", "NVIDIA" or "AMD" */
    public abstract string short_name { get; protected set; }

    /** PCI address like 0000:01:00.0, the same form the kernel uses in /sys/bus/pci/devices */
    public abstract string pci_address { get; protected set; }

    /** An integrated GPU shares system memory instead of having its own VRAM */
    public abstract bool has_dedicated_memory { get; protected set; }

    /** The GPU is asleep (runtime power management). It is not queried then, so looking at it never wakes it. */
    public abstract bool powered_off { get; protected set; }

    /** One line for the user, for example "Powered off to save energy" */
    public abstract string state_text { get; protected set; }

    public abstract int percentage { get; protected set; }

    public abstract int memory_percentage { get; protected set; }

    public abstract double memory_vram_used { get; protected set; }

    public abstract double memory_vram_total { get; protected set; }

    public abstract double temperature { get; protected set; }

    protected abstract string sysfs_path { get; protected set; }

    public abstract void update_temperature ();

    public abstract void update_memory_vram_used ();

    public abstract void update_memory_vram_total ();

    public abstract void update_memory_percentage ();

    public abstract void update_percentage ();

    public abstract void update ();

    protected virtual string pci_parse_name (Pci.Access pci_access, Pci.Dev pci_device) {
        char namebuf[256];
        return pci_access.lookup_name (namebuf, Pci.LookupMode.DEVICE, pci_device.vendor_id, pci_device.device_id);
    }

    protected virtual string pci_format_address (Pci.Dev pci_device) {
        return "%04x:%02x:%02x.%d".printf (pci_device.domain_16, pci_device.bus, pci_device.dev, pci_device.func);
    }

    public virtual string driver_description (string driver) {
        switch (driver) {
            case "nvidia":
                var version = get_sysfs_value ("/sys/module/nvidia/version").strip ();
                return version != "" && version != "0" ? _("NVIDIA %s (open kernel module)").printf (version) : _("NVIDIA (open kernel module)");
            case "nouveau":
                return _("Nouveau (open-source)");
            case "i915":
                return _("Intel (i915)");
            case "xe":
                return _("Intel (Xe)");
            case "amdgpu":
                return _("AMD (amdgpu)");
            case "radeon":
                return _("AMD (radeon)");
            case "":
                return _("No driver loaded");
            default:
                return driver;
        }
    }

    protected virtual string pci_parse_sysfs_path (Pci.Access pci_access, Pci.Dev pci_device) {
        string pci_path_domain_bus = "%04x:%02x".printf (pci_device.domain_16, pci_device.bus);
        string pci_path_dev_func = "%02x.%d".printf (pci_device.dev, pci_device.func);
        string path = "/sys/class/pci_bus/%s/device/%s:%s".printf (
            pci_path_domain_bus, pci_path_domain_bus, pci_path_dev_func);
        debug ("GPU path: %s", path);

        return path;
    }

    public virtual string get_sysfs_value (string path) {
        string content;
        try {
            FileUtils.get_contents (path, out content);
        } catch (Error e) {
            warning (e.message);
            content = "0";
        }
        return content;
    }

}
