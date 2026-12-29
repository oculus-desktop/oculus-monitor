
Name:           oculus-monitor
Version:        27.0
Release:        %autorelease -b 11
Summary:        System monitor and its panel indicator
License:        GPL-3.0-or-later AND LGPL-3.0-or-later AND MIT
URL:            https://github.com/oculus-desktop/oculus-monitor
# This spec lives in the source repository; the archive is "git archive" of the released commit
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  meson
BuildRequires:  xorg-x11-server-Xvfb
BuildRequires:  dbus-daemon
BuildRequires:  gcc
BuildRequires:  vala
BuildRequires:  gettext
BuildRequires:  desktop-file-utils
BuildRequires:  libappstream-glib
BuildRequires:  sassc
BuildRequires:  git
BuildRequires:  pkgconfig(flatpak)
BuildRequires:  pkgconfig(gee-0.8)
BuildRequires:  pkgconfig(gio-2.0)
BuildRequires:  pkgconfig(glib-2.0)
BuildRequires:  pkgconfig(gobject-2.0)
# the window is built on Granite 9, the panel indicator still on 7 like the panel itself
BuildRequires:  pkgconfig(granite-9)
BuildRequires:  pkgconfig(granite-9)
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(gtk4-x11)
BuildRequires:  pkgconfig(json-glib-1.0)
BuildRequires:  pkgconfig(libadwaita-1)
BuildRequires:  pkgconfig(libgtop-2.0)
BuildRequires:  pkgconfig(libsystemd)
BuildRequires:  pkgconfig(udisks2)
BuildRequires:  pkgconfig(orbylispanel)
BuildRequires:  pkgconfig(gmodule-2.0)
BuildRequires:  pciutils-devel
BuildRequires:  libXext-devel
BuildRequires:  libX11-devel
Requires:       udisks2

# Its sources are in subprojects/live-chart (elementary/live-chart at 1cdb953) and are linked statically
Provides:       bundled(live-chart) = 2.0.0

%description
Shows what is using the processor, memory, disks and network, and lets you end
processes. An optional panel indicator shows the load at a glance.

It originated at elementary OS (https://github.com/elementary/monitor) and is
now maintained by Oculus Desktop.

%prep
%autosetup

%build
%meson -Dindicator-wingpanel=enabled
%meson_build

%install
%meson_install
%find_lang com.oculusdesktop.monitor

%check
# as the repositories' CI runs them: a virtual X display, no accessibility bus, software rendering
export LANG=C.UTF-8 NO_AT_BRIDGE=1 GTK_A11Y=none GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GDK_BACKEND=x11
export XDG_RUNTIME_DIR="$(mktemp -d)"
xvfb-run -a -s '-screen 0 1280x800x24' dbus-run-session -- meson test -C %{_vpath_builddir} --print-errorlogs --timeout-multiplier 3

%files -f com.oculusdesktop.monitor.lang
%license LICENSE
%{_bindir}/com.oculusdesktop.monitor
%{_libdir}/orbylispanel/
%{_datadir}/applications/com.oculusdesktop.monitor.desktop
%{_datadir}/com.oculusdesktop.monitor/
%{_datadir}/glib-2.0/schemas/com.oculusdesktop.monitor.gschema.xml
%{_datadir}/icons/hicolor/128x128/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/128x128@2/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/16x16/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/16x16@2/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/24x24/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/24x24@2/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/32x32/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/32x32@2/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/48x48/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/48x48@2/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/64x64/apps/com.oculusdesktop.monitor.svg
%{_datadir}/icons/hicolor/64x64@2/apps/com.oculusdesktop.monitor.svg
%{_metainfodir}/com.oculusdesktop.monitor.metainfo.xml

%changelog
%autochangelog
