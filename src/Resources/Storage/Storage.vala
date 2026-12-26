/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2021 Dirli <litandrej85@gmail.com>
 *                         2021 stsdc
 */

 public class Monitor.Storage : GLib.Object {

    public int bytes_write;
    private ulong sectors_write_old;

    public int bytes_read;
    private ulong sectors_read_old;

    // flag first run
    // bc first calculasion is wrong
    private bool dumb_flag;

    private UDisks.Client? udisks_client;
    private GLib.List<GLib.DBusObject> obj_proxies;

    private Gee.HashMap<string, Disk?> disks = new Gee.HashMap<string, Disk?> ();

    private Gee.HashMap<string, Volume?> logical_volumes = new Gee.HashMap<string, Volume?> ();

    // Oculus Desktop: volumes (e.g. the LUKS home) that live inside a file on another disk.
    private Gee.ArrayList<Volume> loop_volumes = new Gee.ArrayList<Volume> ();

    StorageParser storage_parser = new StorageParser ();


    construct {
        bytes_write = 0;
        sectors_write_old = 0;
        bytes_read = 0;
        sectors_read_old = 0;
        dumb_flag = true;

        try {
            udisks_client = new UDisks.Client.sync ();
            var dbus_obj_manager = udisks_client.get_object_manager ();
            obj_proxies = dbus_obj_manager.get_objects ();

            init_drives ();
            init_volumes ();
            attribute_loop_volumes ();

        } catch (Error e) {
            warning (e.message);
            udisks_client = null;
        }
    }

    private void init_drives () {
        obj_proxies.foreach ((iter) => {
            var udisks_obj = udisks_client.peek_object (iter.get_object_path ());
            if (udisks_obj != null) {
                var p_table = udisks_obj.get_partition_table ();
                if (p_table != null) {
                    var p_type_display = udisks_client.get_partition_table_type_for_display (p_table.type);

                    var block_device = udisks_obj.get_block ();
                    if (block_device != null) {
                        var obj_icon = udisks_client.get_object_info (udisks_obj).get_icon ();

                        var drive_dev = udisks_client.get_drive_for_block (block_device);
                        if (drive_dev != null) {

                            var current_drive = new Disk (drive_dev);
                            current_drive.device = block_device.device;

                            current_drive.partition = p_type_display != null ? p_type_display : "Unknown";

                            debug ("Found drive: " + current_drive.model + " " + current_drive.revision + " " + current_drive.id + " " + current_drive.device);

                            if (obj_icon != null) {
                                current_drive.drive_icon = obj_icon;
                            }

                            disks.set (current_drive.device, current_drive);
                        }
                    }
                }
            }
        });
    }

    private void init_volumes () {
        obj_proxies.foreach ((iter) => {

            var udisks_obj = udisks_client.peek_object (iter.get_object_path ());

            var p_table = udisks_obj.get_partition_table ();
            if (p_table == null) {


                var block_device = udisks_obj.get_block ();

                if (block_device != null && block_device.id_uuid != "") {

                    debug ("path: " + iter.get_object_path ());

                    Volume current_volume = new Volume (block_device);
                    debug ("device: " + current_volume.device);

                    var partition = udisks_obj.get_partition ();
                    if (partition != null) {
                        current_volume.offset = partition.offset;
                    }

                    var block_fs = udisks_obj.get_filesystem ();
                    if (block_fs != null && block_fs.mount_points[0] != null) {
                        current_volume.mount_point = block_fs.mount_points[0];
                        current_volume.mount_points = block_fs.mount_points;
                        Posix.statvfs buf;
                        Posix.statvfs_exec (block_fs.mount_points[0], out buf);
                        current_volume.free = (uint64) buf.f_bfree * (uint64) buf.f_bsize;

                    // } else {
                    //     current_volume.mount_point = "";
                    }




                    if (current_volume.device.has_prefix ("/dev/dm")) {
                        debug ("Found logical volume: " + current_volume.device);

                        // getting names of slave volumes on which this volume is based
                        var slaves_names = storage_parser.get_slaves_names (current_volume.device.split ("/")[2]);

                        foreach (var slave_name in slaves_names) {
                            current_volume.add_slave (slave_name);
                        }
                        logical_volumes.set (current_volume.device, current_volume);

                        // if all slave volumes are coming from a single drive,
                        // then we can calculate free space on this drive
                        if (current_volume.strict_affiliation) {
                            string affiliated_disk_device = current_volume.slaves[0][0:-1];

                            var affiliated_disk = disks.get ("/dev/" + affiliated_disk_device);
                            if (affiliated_disk != null) {
                                affiliated_disk.free = affiliated_disk.free + current_volume.free;
                            } else if (current_volume.slaves[0].has_prefix ("loop")) {
                                loop_volumes.add (current_volume);
                            }
                        }
                    } else {
                        foreach (var disk in disks) {
                            if (current_volume.device.contains (disk.key)) {
                                disk.value.add_volume (current_volume);
                                debug ("Adding volume %s to %s", current_volume.device, disk.key);
                                //  debug ("  - block device: " + block_device.device);
                                //  debug ("  - drive: " + block_device.drive);
                                //  debug ("  - uuid: " + block_device.id_uuid);
                                //  debug ("  - crypto_backing_device: " + block_device.crypto_backing_device);
                                //  debug ("  - id: " + block_device.id);
                                //  debug ("  - id_usage: " + block_device.id_usage);
                                //  debug ("  - id_type: " + block_device.id_type);
                                //  debug ("  - id_label: " + block_device.id_label);
                                //  debug ("  - id_version: " + block_device.id_version);
                            }
                        }
                    }

                }
            }
        });
    }


    /*
     * Oculus Desktop: on the bootc image the home volume is a LUKS volume inside a loop-mounted file
     * stored on the system disk. That file is fully allocated, so the host disk looked ~85% full on a
     * clean install. Count the free space of such a volume towards the disk that hosts its backing file.
     * Removal condition: upstream handles loop-backed volumes, or the image stops using a loop home.
     */
    private void attribute_loop_volumes () {
        foreach (var vol in loop_volumes) {
            var host = find_loop_host (vol.slaves[0]);
            if (host != null) {
                debug ("Counting free space of %s towards %s", vol.device, host.device);
                host.free = host.free + vol.free;
            }
        }
    }

    private Disk? find_loop_host (string loop_name) {
        string backing;
        try {
            FileUtils.get_contents (Path.build_filename ("/sys/block", loop_name, "loop", "backing_file"), out backing);
        } catch (Error e) {
            debug ("No backing file for %s: %s", loop_name, e.message);
            return null;
        }
        backing = backing.strip ();

        Posix.Stat backing_stat;
        bool have_stat = Posix.stat (backing, out backing_stat) == 0;

        Disk? best = null;
        int best_prefix = -1;
        foreach (var disk in disks.values) {
            foreach (var vol in disk.get_volumes ()) {
                foreach (var mp in vol.mount_points) {
                    Posix.Stat mp_stat;
                    bool mp_ok = Posix.stat (mp, out mp_stat) == 0;
                    if (have_stat && mp_ok && mp_stat.st_dev == backing_stat.st_dev) {
                        return disk;
                    }

                    // Fallback when the backing file is not readable by this user: longest mount path prefix.
                    if (backing.has_prefix (mp) && mp.length > best_prefix) {
                        best = disk;
                        best_prefix = mp.length;
                    }
                }
            }
        }

        return best;
    }

    public Disk? get_drive (string did) {
        if (disks.has_key (did)) {
            return disks[did];
        }

        return null;
    }

    public Gee.ArrayList<Disk?> get_drives () {
        var drives_arr = new Gee.ArrayList<Disk?> ();
        disks.values.foreach ((d) => {
            drives_arr.add (d);
            return true;
        });

        drives_arr.sort (compare_drives);

        return drives_arr;
    }

    public Gee.ArrayList<Volume?> get_drive_volumes (string dev_id) {
        var volumes_arr = new Gee.ArrayList<Volume?> ();

        if (disks.has_key (dev_id)) {
            disks[dev_id].get_volumes ().foreach ((vol) => {
                volumes_arr.add (vol);

                return true;
            });
        }

        volumes_arr.sort (compare_volumes);

        return volumes_arr;
    }

    public string size_to_display (uint64 size_to_fmt) {
        return udisks_client.get_size_for_display (size_to_fmt, false, false);
    }

    private int compare_drives (Disk? drive1, Disk? drive2) {
        if (drive1 == null) {
            return (drive2 == null) ? 0 : -1;
        }

        if (drive2 == null) {
            return 1;
        }

        return GLib.strcmp (drive1.device, drive2.device);
    }

    private int compare_volumes (Volume? vol1, Volume? vol2) {
        if (vol1 == null) {
            return (vol2 == null) ? 0 : -1;
        }

        if (vol2 == null) {
            return 1;
        }

        return GLib.strcmp (vol1.device, vol2.device);
    }

    public void update () {
        ulong sectors_read_new = 0;
        ulong sectors_write_new = 0;

        try {
            string content = null;
            FileUtils.get_contents ("/proc/diskstats", out content);
            InputStream input_stream = new MemoryInputStream.from_data (content.data, GLib.g_free);
            DataInputStream dis = new DataInputStream (input_stream);
            string line;

            while ((line = dis.read_line ()) != null) {
                string[] reg_split = Regex.split_simple ("[ ]+", line);
                if ((reg_split[1] == "8" | reg_split[1] == "252" | reg_split[1] == "259") &&
                Regex.match_simple ("((sd|vd)[a-z]{1}|nvme[0-9]{1}n[0-9]{1})$", reg_split[3])) {
                    sectors_read_new += ulong.parse (reg_split[6]);
                    sectors_write_new += ulong.parse (reg_split[10]);
                }
            }
        } catch (Error e) {
            warning ("Unable to retrieve storage data.");
        }

        // bc 2 sec updates
        if (!dumb_flag) {
            bytes_read = (int) ((sectors_read_new - sectors_read_old) * 512 / MonitorApp.settings.get_int ("update-time"));
            bytes_write = (int) ((sectors_write_new - sectors_write_old) * 512 / MonitorApp.settings.get_int ("update-time"));
        }
        dumb_flag = false;

        sectors_read_old = sectors_read_new;
        sectors_write_old = sectors_write_new;
    }
}
