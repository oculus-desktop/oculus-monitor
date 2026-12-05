/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 *                         2025 Oculus Desktop
 */

/**
 * NVIDIA GPU, read through NVML (see Nvml.vala), which works on Wayland. On laptops with Hybrid graphics the GPU
 * sleeps when no app uses it. Asking NVML wakes it and keeps it awake, so this class
 *   - never queries a GPU that is asleep, and
 *   - queries only briefly (a session is opened and closed each time), and backs off while the GPU is idle,
 * so that having the monitor open does not cost battery life.
 */
public class Monitor.GPUNvidia : IGPU, Object {
    // While the GPU is awake but nothing uses it, look only every this many refreshes
    private const int IDLE_BACKOFF = 8;

    public Gee.HashMap<string, HwmonTemperature> hwmon_temperatures { get; set; }

    public string hwmon_module_name { get; set; }

    public string driver_name { get; set; }

    public string name { get; set; }

    public string short_name { get; protected set; default = "NVIDIA"; }

    public string pci_address { get; protected set; }

    public bool has_dedicated_memory { get; protected set; default = true; }

    public bool powered_off { get; protected set; default = false; }

    public string state_text { get; protected set; default = ""; }

    public int percentage { get; protected set; }

    public int memory_percentage { get; protected set; }

    public double memory_vram_used { get; protected set; }

    public double memory_vram_total { get; set; }

    public double temperature { get; protected set; }

    protected string sysfs_path { get; set; }

    private int idle_ticks = 0;
    private bool was_idle = false;
    private uint64 last_sample_time = 0;

    private struct ProcessUse {
        public double utilization;
        public uint64 memory_bytes;
    }

    private GLib.Mutex process_mutex;
    private Gee.HashMap<int, ProcessUse?> process_uses = new Gee.HashMap<int, ProcessUse?> ();

    public GPUNvidia (Pci.Access pci_access, Pci.Dev pci_device) {
        name = pci_parse_name (pci_access, pci_device);
        name = "NVIDIA® " + name;

        sysfs_path = pci_parse_sysfs_path (pci_access, pci_device);
        driver_name = pci_device.get_string_property (Pci.FILL_DRIVER);
        pci_address = pci_format_address (pci_device);
    }

    /** What the last sample says this process does on the GPU; false when it is not using it. */
    public bool get_process_use (int pid, out double utilization, out uint64 memory_bytes) {
        utilization = 0;
        memory_bytes = 0;

        process_mutex.lock ();
        var use = process_uses.get (pid);
        process_mutex.unlock ();

        if (use == null) {
            return false;
        }

        utilization = use.utilization;
        memory_bytes = use.memory_bytes;
        return true;
    }

    public void update_temperature () {}

    public void update_memory_vram_used () {}

    public void update_memory_vram_total () {}

    public void update_memory_percentage () {
        memory_percentage = memory_vram_total > 0 ? (int) Math.round ((memory_vram_used / memory_vram_total) * 100) : 0;
    }

    public void update_percentage () {}

    public void update () {
        // Whether the GPU is asleep is read from sysfs, which does not wake it
        if (get_sysfs_value (sysfs_path + "/power/runtime_status").strip () == "suspended") {
            powered_off = true;
            state_text = _("Powered off to save energy");
            percentage = 0;
            was_idle = false;
            clear_process_uses ();
            return;
        }

        powered_off = false;

        var library = Nvml.Library.get_default ();
        if (library == null) {
            state_text = _("Active, details unavailable");
            return;
        }

        // Awake but idle: look rarely, so the monitor does not keep the GPU from going back to sleep
        if (was_idle && ++idle_ticks % IDLE_BACKOFF != 0) {
            return;
        }

        var session = new Nvml.Session (library);
        if (!session.start (pci_address)) {
            state_text = _("Active, details unavailable");
            return;
        }

        Nvml.Utilization utilization;
        if (session.get_utilization (out utilization)) {
            percentage = (int) utilization.gpu;
        }

        Nvml.Memory memory;
        if (session.get_memory (out memory)) {
            memory_vram_used = (double) memory.used;
            memory_vram_total = (double) memory.total;
            update_memory_percentage ();
        }

        uint temp;
        if (session.get_temperature (out temp)) {
            temperature = temp;
        }

        // Per-process numbers for the Processes tab
        var uses = new Gee.HashMap<int, ProcessUse?> ();
        foreach (var info in session.get_processes ()) {
            var use = uses.get ((int) info.pid) ?? ProcessUse ();
            use.memory_bytes += info.used_gpu_memory;
            uses.set ((int) info.pid, use);
        }

        foreach (var sample in session.get_process_samples (last_sample_time)) {
            var use = uses.get ((int) sample.pid) ?? ProcessUse ();
            use.utilization = double.max (use.utilization, (double) sample.sm_util);
            uses.set ((int) sample.pid, use);
            if (sample.time_stamp > last_sample_time) {
                last_sample_time = sample.time_stamp;
            }
        }

        session.close ();

        process_mutex.lock ();
        process_uses = uses;
        process_mutex.unlock ();

        was_idle = percentage == 0 && uses.size == 0;
        state_text = uses.size > 0 || percentage > 0 ? _("In use by apps") : _("On, ready for apps");
    }

    private void clear_process_uses () {
        process_mutex.lock ();
        process_uses.clear ();
        process_mutex.unlock ();
    }
}
