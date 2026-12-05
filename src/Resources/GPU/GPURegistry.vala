/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 Oculus Desktop
 */

/**
 * The GPUs of this computer, and the per-process GPU numbers collected while the Processes tab refreshes.
 * Intel and AMD report GPU use per process through DRM fdinfo in /proc; NVIDIA through NVML (see GPUNvidia).
 */
public class Monitor.GPURegistry : Object {
    public static Gee.ArrayList<IGPU> gpus = new Gee.ArrayList<IGPU> ();

    private static GLib.Mutex mutex;
    private static Gee.HashMap<string, double?> cycle_totals = new Gee.HashMap<string, double?> ();
    private static Gee.HashMap<string, double?> published_totals = new Gee.HashMap<string, double?> ();

    public static IGPU? find (string pci_address) {
        foreach (var gpu in gpus) {
            if (gpu.pci_address == pci_address) {
                return gpu;
            }
        }

        return null;
    }

    /** Called before all processes are refreshed. */
    public static void begin_cycle () {
        mutex.lock ();
        cycle_totals.clear ();
        mutex.unlock ();
    }

    /** Adds one process's utilization of a GPU to this cycle's total for that GPU. */
    public static void add_process_percentage (string pci_address, double percentage) {
        mutex.lock ();
        double? current = cycle_totals.get (pci_address);
        cycle_totals.set (pci_address, (current ?? 0.0) + percentage);
        mutex.unlock ();
    }

    /** Called after all processes were refreshed: the totals become what the GPU views show. */
    public static void end_cycle () {
        mutex.lock ();
        published_totals.clear ();
        foreach (var entry in cycle_totals.entries) {
            published_totals.set (entry.key, entry.value);
        }
        mutex.unlock ();
    }

    public static int get_total_percentage (string pci_address) {
        mutex.lock ();
        double? total = published_totals.get (pci_address);
        mutex.unlock ();
        return (int) Math.round (double.min (100.0, total ?? 0.0));
    }
}
